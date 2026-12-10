--!strict
-- The round minimap: bottom-left on a computer; on a phone smaller and bottom-left above the move
-- joystick, shrunk to fit under the folded task panel (user, 2026-12-08), without the status plate
-- and in line with the task panel's left edge (user, 2026-12-09). Draws the plan from ReplicatedStorage.MinimapLayout (made by
-- MinimapServer) for the level the player is on, turned so the way the camera looks is up; the
-- arrow in the middle never moves. Room names stay upright. The map sits in a steel rim with a
-- yellow status plate above it ("MAP · MAIN", "ALL SYSTEMS OK" / "1 BREAKDOWN"); during a
-- breakdown the rim glows red. Markers: a small yellow diamond for every task not done yet
-- (DayState.Tasks; a chevron on the edge when off the map), a blinking red warning triangle with
-- a pulse ring at every emergency (FacilityState). While watching CCTV the map follows the
-- watched camera.
-- Decides nothing; only shows.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local DayCycle = require(ReplicatedStorage.Shared.DayCycle)
local Minimap = require(ReplicatedStorage.Shared.Minimap)
local Palette = require(ReplicatedStorage.Shared.Palette)

local BACKGROUND = Palette.Screen
local FLOOR = Palette.PanelDark
local WALL = Palette.SteelGray
local RIM = Palette.SteelGray
local MARKER_SIZE = 24 -- the box each marker sits in
local EDGE_INSET = 9 -- markers on the edge stay this many pixels inside the circle
local PLATE_MIN_WIDTH = 196 -- the status plate is never narrower
local PLATE_TEXT_SIZE = 11
local PLATE_TEXT_GAP = 10 -- pixels at least between the level and the state on the plate
local PLATE_SCREEN_INSET = 4 -- the plate's dark screen sits this far inside the yellow edge
local PLATE_PADDING = 7 -- the texts sit this far inside the dark screen
local MOST_BREAKDOWNS = 99 -- the plate is wide enough for "▲ 99 BREAKDOWNS"
local TICKS = 12
local MIN_WALL = 1.5 -- pixels, so thin walls never vanish
local FONT = Enum.Font.GothamBold

local MinimapController = {}

local function textWidth(text: string): number
	return TextService:GetTextSize(text, PLATE_TEXT_SIZE, FONT, Vector2.new(10000, 10000)).X
end

-- Pixels wide the status plate must be so the longest level name and the longest state never
-- draw over each other (in the basement "MAP · BASEMENT" and "ALL SYSTEMS OK" did).
local function plateWidth(levels: { any }): number
	local longestLevel = 0
	for index in levels do
		longestLevel = math.max(longestLevel, textWidth(Minimap.levelText(index, levels)))
	end
	local longestState = math.max(textWidth(Minimap.statusText(0)), textWidth("▲ " .. Minimap.statusText(MOST_BREAKDOWNS)))
	local inside = 2 * (PLATE_SCREEN_INSET + PLATE_PADDING)
	return Minimap.plateWidth(longestLevel, longestState, PLATE_TEXT_GAP, inside, PLATE_MIN_WIDTH)
end

MinimapController.PLAN_Y = 0 -- height of the plan's floors inside the viewport
local WALL_LIFT = 0.5 -- walls lie this much above the floors
local FIELD_OF_VIEW = 20 -- degrees; a narrow view from high up looks flat
local LABEL_EDGE = 14 -- pixels: room names this close to the edge are hidden

export type Ui = {
	Gui: ScreenGui,
	Frame: Frame, -- holds it all, in the screen corner
	Rim: Frame, -- the round steel rim (glows red during a breakdown)
	Plate: Frame, -- the yellow status plate above the rim
	LevelText: TextLabel, -- "MAP · MAIN"
	StatusText: TextLabel, -- "ALL SYSTEMS OK" / "▲ 1 BREAKDOWN"
	Map: ViewportFrame, -- round (UICorner): the plan is clipped to the circle
	Camera: Camera, -- straight above the player, the look direction up
	Plan: Model, -- Floors and Walls folders of flat parts, in world studs
	Labels: Frame, -- room names over the map (in the middle, offsets in pixels)
	Arrow: TextLabel,
	Markers: Frame,
	Radius: number, -- pixels from the middle where markers stop (the edge)
	LabelSpots: { [TextLabel]: Vector2 }, -- room name -> world X, Z
}

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local object = Instance.new(className)
	for key, value in props do
		(object :: any)[key] = value
	end
	if parent then
		object.Parent = parent
	end
	return object
end

local function outline(parent: Instance, thickness: number, mode: Enum.ApplyStrokeMode?)
	new("UIStroke", {
		Color = Palette.Outline,
		Thickness = thickness,
		ApplyStrokeMode = mode or Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function round(parent: Instance, radius: UDim)
	new("UICorner", { CornerRadius = radius }, parent)
end

local function overlay(name: string, parent: Instance, zIndex: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(0, 0)
	frame.ZIndex = zIndex
	frame.Parent = parent
	return frame
end

function MinimapController.makeGui(touch: boolean): Ui
	local cfg = Config.Minimap
	local size = if touch then cfg.TouchSize else cfg.Size
	local rimSize = size + 2 * cfg.RimWidth
	-- a phone has no status plate (user, 2026-12-09): the frame is just the rim, so its left edge is
	-- the rim's and lines up with the task panel
	local width = if touch then rimSize else math.max(rimSize, plateWidth(cfg.Levels))
	local plateHalf = if touch then 0 else math.ceil(cfg.StatusHeight / 2)

	-- Sibling: what is inside the map (room names, markers) always draws over the map itself
	local gui = new("ScreenGui", {
		Name = "MinimapGui",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})

	local frame = new("Frame", {
		Name = "Minimap",
		Size = UDim2.fromOffset(width, rimSize + plateHalf),
		BackgroundTransparency = 1,
	}, gui)
	frame:SetAttribute("TourArea", "Minimap") -- the training's HUD tour lights it up (TutorialController)
	frame.AnchorPoint = Vector2.new(0, 1)
	if touch then
		-- a phone: above the joystick (user, 2026-12-08), shrunk to fit under the folded task panel
		-- (FitScale, kept up to date by start). In the HUD's screen space (HudKit.leftColumn: no
		-- inset), Margin from the left like the task panel (user, 2026-12-09: in line with it)
		gui.IgnoreGuiInset = true
		frame.Position = UDim2.new(0, cfg.Margin, 1, -cfg.TouchBottom)
		new("UIScale", { Name = "FitScale" }, frame)
	else
		frame.Position = UDim2.new(0, cfg.Margin, 1, -cfg.Margin)
	end

	-- the yellow status plate with a dark screen, on the rim's bottom edge: the level on the left,
	-- the state on the right
	local plate = new("Frame", {
		Name = "Plate",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, rimSize),
		Size = UDim2.fromOffset(width, cfg.StatusHeight),
		BackgroundColor3 = Palette.HazardYellow,
		ZIndex = 3,
	}, frame)
	plate.Visible = not touch -- no "MAP · MAIN / ALL SYSTEMS OK" on a phone (user, 2026-12-09)
	round(plate, UDim.new(0, 8))
	outline(plate, 3)
	local screen = new("Frame", {
		Name = "Screen",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -2 * PLATE_SCREEN_INSET, 1, -2 * PLATE_SCREEN_INSET),
		BackgroundColor3 = Palette.Screen,
	}, plate)
	round(screen, UDim.new(0, 5))
	outline(screen, 2)
	new("UIPadding", { PaddingLeft = UDim.new(0, PLATE_PADDING), PaddingRight = UDim.new(0, PLATE_PADDING) }, screen)
	local function plateText(name: string, align: Enum.TextXAlignment, color: Color3): TextLabel
		return new("TextLabel", {
			Name = name,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			Font = FONT,
			TextSize = PLATE_TEXT_SIZE,
			TextColor3 = color,
			TextXAlignment = align,
		}, screen)
	end
	local levelText = plateText("LevelText", Enum.TextXAlignment.Left, Palette.HazardYellow)
	local statusText = plateText("StatusText", Enum.TextXAlignment.Right, Palette.Muted)

	-- the steel rim with ticks, the map set into it
	local rim = new("Frame", {
		Name = "Rim",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.fromOffset(rimSize, rimSize),
		BackgroundColor3 = RIM,
	}, frame)
	round(rim, UDim.new(0.5, 0))
	outline(rim, 3)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(0.55, 0.55, 0.55)) }, rim)
	local tickRadius = rimSize / 2 - cfg.RimWidth / 2
	for i = 0, TICKS - 1 do
		local angle = math.rad(i * 360 / TICKS)
		new("Frame", {
			Name = "Tick",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, math.sin(angle) * tickRadius, 0.5, -math.cos(angle) * tickRadius),
			Size = UDim2.fromOffset(3, math.max(4, cfg.RimWidth - 3)),
			Rotation = i * 360 / TICKS,
			BackgroundColor3 = Palette.Outline,
			BorderSizePixel = 0,
		}, rim)
	end

	local map = new("ViewportFrame", {
		Name = "Map",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = BACKGROUND,
		Ambient = Color3.new(1, 1, 1), -- flat colours, no shading
		LightColor = Color3.new(0, 0, 0),
		ZIndex = 2,
	}, rim)
	round(map, UDim.new(0.5, 0))
	outline(map, 3)

	local camera = new("Camera", { FieldOfView = FIELD_OF_VIEW }, map)
	map.CurrentCamera = camera

	local plan = new("Model", { Name = "Plan" })
	for _, name in { "Floors", "Walls" } do
		new("Folder", { Name = name }, plan)
	end
	plan.Parent = map

	local labels = overlay("Labels", map, 2)
	local markers = overlay("Markers", map, 3)

	local arrow = new("TextLabel", {
		Name = "Arrow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Text = "▲",
		TextColor3 = Palette.CoreGlow,
		TextScaled = true,
		Font = FONT,
		ZIndex = 4,
	}, map)
	outline(arrow, 2, Enum.ApplyStrokeMode.Contextual)

	return {
		Gui = gui,
		Frame = frame,
		Rim = rim,
		Plate = plate,
		LevelText = levelText,
		StatusText = statusText,
		Map = map,
		Camera = camera,
		Plan = plan,
		Labels = labels,
		Arrow = arrow,
		Markers = markers,
		Radius = size / 2 - EDGE_INSET,
		LabelSpots = {},
	}
end

local function rectPart(rect: Minimap.Rect, y: number, thickness: number, color: Color3, minSize: number, parent: Instance)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = Vector3.new(math.max(rect.W, minSize), thickness, math.max(rect.H, minSize))
	-- R turns the width clockwise on screen from +X toward +Z: RightVector = (cos R, 0, sin R)
	part.CFrame = CFrame.new(rect.X, y, rect.Z) * CFrame.Angles(0, math.rad(-rect.R), 0)
	part.Parent = parent
end

-- Draws one level's floors, walls and room names (the old drawing goes away).
function MinimapController.drawLevel(ui: Ui, layout: Minimap.Layout, levelIndex: number, scale: number)
	local floors = ui.Plan:FindFirstChild("Floors") :: Folder
	local walls = ui.Plan:FindFirstChild("Walls") :: Folder
	floors:ClearAllChildren()
	walls:ClearAllChildren()
	ui.Labels:ClearAllChildren()
	table.clear(ui.LabelSpots)
	local minWall = MIN_WALL / scale -- studs, so a wall is never thinner than MIN_WALL pixels
	local level = layout.Levels[levelIndex]
	if level then
		for _, rect in level.Floors do
			rectPart(rect, MinimapController.PLAN_Y, 0.1, FLOOR, 0, floors)
		end
		for _, rect in level.Walls do
			rectPart(rect, MinimapController.PLAN_Y + WALL_LIFT, 0.1, WALL, minWall, walls)
		end
	end
	for _, room in layout.Rooms do
		if room.Level == levelIndex then
			local label = Instance.new("TextLabel")
			label.Name = room.Label
			label.AnchorPoint = Vector2.new(0.5, 0.5)
			label.Size = UDim2.fromOffset(90, 14)
			label.BackgroundTransparency = 1
			label.Text = room.Label
			label.TextColor3 = Palette.PaperCream
			label.TextStrokeColor3 = Palette.Outline
			label.TextStrokeTransparency = 0.2
			label.Font = Enum.Font.GothamBold
			label.TextSize = 10
			label.ZIndex = 2
			label.Parent = ui.Labels
			ui.LabelSpots[label] = Vector2.new(room.X, room.Z)
		end
	end
end

-- Moves and turns the view: the camera straight above the player (x, z studs), turned by
-- rotation degrees (Minimap.rotationFor); room names follow, upright; far ones are hidden.
function MinimapController.setView(ui: Ui, x: number, z: number, rotation: number, scale: number)
	local half = (ui.Map.Size.X.Offset / 2) / scale -- studs from the middle to the edge
	local height = half / math.tan(math.rad(ui.Camera.FieldOfView / 2))
	local r = math.rad(rotation)
	local up = Vector3.new(-math.sin(r), 0, -math.cos(r)) -- the world direction shown at the top
	local target = Vector3.new(x, MinimapController.PLAN_Y, z)
	ui.Camera.CFrame = CFrame.lookAt(target + Vector3.new(0, height, 0), target, up)
	local radius = ui.Map.Size.X.Offset / 2 - LABEL_EDGE
	for label, spot in ui.LabelSpots do
		local px, py, clamped = Minimap.toScreen(spot.X - x, spot.Y - z, rotation, scale, radius)
		label.Position = UDim2.fromOffset(px, py)
		label.Visible = not clamped
	end
end

-- One marker's pieces, all hidden; showMarkers shows the ones its kind needs.
local function makeMarker(parent: Instance): Frame
	local box = new("Frame", {
		Name = "Marker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(MARKER_SIZE, MARKER_SIZE),
		BackgroundTransparency = 1,
	})
	-- a task: a small yellow diamond
	local diamond = new("Frame", {
		Name = "Diamond",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(9, 9),
		Rotation = 45,
		BackgroundColor3 = Palette.HazardYellow,
		Visible = false,
	}, box)
	round(diamond, UDim.new(0, 2))
	outline(diamond, 2)
	-- a task off the map: a yellow chevron on the edge, pointing out
	local chevron = new("TextLabel", {
		Name = "Chevron",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
		Text = "▲",
		TextSize = 16,
		Font = FONT,
		TextColor3 = Palette.HazardYellow,
		Visible = false,
	}, box)
	outline(chevron, 2, Enum.ApplyStrokeMode.Contextual)
	-- an emergency: a pulse ring under a red warning triangle with a "!"
	local pulse = new("Frame", {
		Name = "Pulse",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		Visible = false,
	}, box)
	round(pulse, UDim.new(0.5, 0))
	new("UIStroke", { Name = "Ring", Color = Palette.AlarmRed, Thickness = 3 }, pulse)
	local triangle = new("TextLabel", {
		Name = "Triangle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(MARKER_SIZE, MARKER_SIZE),
		BackgroundTransparency = 1,
		Text = "▲",
		TextSize = 24,
		Font = FONT,
		TextColor3 = Palette.AlarmRed,
		ZIndex = 2,
		Visible = false,
	}, box)
	outline(triangle, 2, Enum.ApplyStrokeMode.Contextual)
	new("TextLabel", {
		Name = "Mark",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 3),
		Size = UDim2.fromOffset(10, 12),
		BackgroundTransparency = 1,
		Text = "!",
		TextSize = 12,
		Font = Enum.Font.GothamBlack,
		TextColor3 = Palette.PaperCream,
		ZIndex = 3,
	}, triangle)
	box.Parent = parent
	return box
end

-- Shows the markers around the player (x, z) on the turned plan; far ones on the edge. A marker
-- on another level is dimmer. time drives the emergency blinking and pulse rings.
function MinimapController.showMarkers(
	ui: Ui,
	markers: { Minimap.Marker },
	x: number,
	z: number,
	rotation: number,
	scale: number,
	levelIndex: number,
	time: number
)
	local cfg = Config.Minimap
	local shown = ui.Markers:GetChildren()
	for i = #markers + 1, #shown do
		shown[i]:Destroy()
	end
	local blinkOn = math.floor(time / cfg.MarkerBlinkSeconds) % 2 == 0
	local grow = Minimap.pulse(time, cfg.PulseRingSeconds)
	for i, marker in markers do
		local box = (shown[i] or makeMarker(ui.Markers)) :: Frame
		local px, py, clamped = Minimap.toScreen(marker.X - x, marker.Z - z, rotation, scale, ui.Radius)
		box.Position = UDim2.fromOffset(px, py)
		local incident = marker.Kind == "Incident"
		local faded = if marker.Level ~= levelIndex then 0.45 else 0

		local diamond = box:FindFirstChild("Diamond") :: Frame
		diamond.Visible = not incident and not clamped
		diamond.BackgroundTransparency = faded
		local chevron = box:FindFirstChild("Chevron") :: TextLabel
		chevron.Visible = not incident and clamped
		chevron.Rotation = Minimap.edgeRotation(px, py)
		chevron.TextTransparency = faded

		-- a fire is orange, a breakdown red
		local alarm = if marker.Fire then Palette.RustOrange else Palette.AlarmRed
		local triangle = box:FindFirstChild("Triangle") :: TextLabel
		triangle.Visible = incident
		triangle.TextColor3 = alarm
		triangle.TextTransparency = if blinkOn then faded else math.max(faded, 0.5)
		local pulse = box:FindFirstChild("Pulse") :: Frame
		pulse.Visible = incident
		local ring = 14 + grow * 26
		pulse.Size = UDim2.fromOffset(ring, ring)
		local stroke = pulse:FindFirstChild("Ring") :: UIStroke
		stroke.Color = alarm
		stroke.Transparency = math.max(faded, grow)
	end
end

-- The status plate and the rim: the level, OK or how many breakdowns; the rim glows red and the
-- state blinks while something is broken.
function MinimapController.showStatus(ui: Ui, levelText: string, incidents: number, time: number, fires: number?)
	local cfg = Config.Minimap
	local broken = incidents > 0
	ui.LevelText.Text = levelText
	ui.StatusText.Text = (if broken then "▲ " else "") .. Minimap.statusText(incidents, fires)
	ui.StatusText.TextColor3 = if broken then Palette.AlarmRed else Palette.Muted
	local blinkOn = math.floor(time / cfg.MarkerBlinkSeconds) % 2 == 0
	ui.StatusText.TextTransparency = if broken and not blinkOn then 0.4 else 0
	ui.Rim.BackgroundColor3 = RIM:Lerp(Palette.AlarmRed, Minimap.rimRed(time, cfg.RimPulseSeconds, broken))
end

function MinimapController.start()
	local cfg = Config.Minimap
	local player = Players.LocalPlayer
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local ui = MinimapController.makeGui(touch)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	local fitScale = ui.Frame:FindFirstChild("FitScale") :: UIScale?
	if fitScale then
		-- a phone: as big as fits between the joystick and the folded task panel
		local function fit()
			local camera = workspace.CurrentCamera
			if camera then
				fitScale.Scale = Minimap.touchScale(camera.ViewportSize.Y, ui.Frame.Size.Y.Offset, cfg)
			end
		end
		local watched: RBXScriptConnection? = nil
		local function watchCamera()
			if watched then
				watched:Disconnect()
			end
			local camera = workspace.CurrentCamera
			watched = if camera then camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) else nil
			fit()
		end
		workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
		watchCamera()
	end

	local layoutValue = ReplicatedStorage:WaitForChild("MinimapLayout") :: StringValue
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local layout = Minimap.decodeLayout(layoutValue.Value)
	local tasks = DayCycle.decodeTasks(dayState:GetAttribute("Tasks"))
	local drawnLevel = 0

	layoutValue.Changed:Connect(function()
		layout = Minimap.decodeLayout(layoutValue.Value)
		drawnLevel = 0 -- redraw
	end)
	dayState:GetAttributeChangedSignal("Tasks"):Connect(function()
		tasks = DayCycle.decodeTasks(dayState:GetAttribute("Tasks"))
	end)

	RunService.RenderStepped:Connect(function()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local camera = workspace.CurrentCamera
		if camera == nil then
			return
		end
		-- watching CCTV: the map shows where the watched camera is
		local position = Minimap.viewPoint(camera.CameraType, camera.CFrame, root and root.Position)
		if position == nil then
			return
		end
		local level = Minimap.levelForY(position.Y, cfg.Levels)
		if level ~= drawnLevel then
			drawnLevel = level
			MinimapController.drawLevel(ui, layout, level, cfg.PixelsPerStud)
		end
		local rotation = Minimap.rotationFor(camera.CFrame.LookVector)
		MinimapController.setView(ui, position.X, position.Z, rotation, cfg.PixelsPerStud)
		local markers = Minimap.markers(tasks, facility:GetAttributes(), layout)
		local now = os.clock()
		MinimapController.showMarkers(ui, markers, position.X, position.Z, rotation, cfg.PixelsPerStud, level, now)
		MinimapController.showStatus(ui, Minimap.levelText(level, cfg.Levels), Minimap.countIncidents(markers), now, Minimap.countFires(markers))
	end)
end

return MinimapController
