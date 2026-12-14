--!strict
-- The pieces of the HUD, drawn from plain UI shapes (no uploaded images), in the art brief's
-- palette: the task panel (a yellow hazard plate with striped edges, screws and side brackets
-- around a dark screen), the health / RAD / sleep bars with round icons, and the team money plate.
-- What the pieces say comes from Shared.Hud; the controllers (DayController, StatusController,
-- MoneyController) put them on screen and feed them.

local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hud = require(ReplicatedStorage.Shared.Hud)
local Config = require(ReplicatedStorage.Shared.Config)
local Palette = require(ReplicatedStorage.Shared.Palette)

local FONT = Enum.Font.GothamBold
local NUMBER_FONT = Enum.Font.FredokaOne
local PANEL_WIDTH = 400
local BAR_WIDTH = 330
-- phones: icon (48) + paddings (12) + the longest text ("RAD: 100%", 88 px at size 20) + a little
local COMPACT_BAR_WIDTH = 152
local BAR_HEIGHT = 48
local ICON_SIZE = 48
local STRIPE_SPACING = 22
local GOLD = Palette.HazardYellow
local GOLD_DARK = Palette.CrateWood

local HudKit = {}

HudKit.PANEL_WIDTH = PANEL_WIDTH

export type TaskPanel = {
	Holder: Frame, -- sits in the left column
	Body: Frame, -- slides in at the start of a day
	Plate: Frame, -- the yellow hazard plate (flashes)
	Screen: Frame, -- the dark screen inside
	Rows: Frame, -- the rows (day, headings, tasks)
	Stripes: { Frame },
	Pop: UIScale,
	Summary: TextLabel, -- the one line shown while folded
	Hint: TextLabel, -- "[T] Hide" / "[T] Show", top right of the screen
	Toggle: TextButton, -- see-through, over the whole panel: a tap folds / opens it
	Backgrounds: { GuiObject }, -- plate, screen, stripe tiles, screws, brackets (setPanelTransparency)
}

export type Bar = { Frame: Frame, Fill: Frame, Text: TextLabel, Icon: Frame }
-- Distance: "EARTH 1.23M km" under the money line; OutOfFuel: the red countdown under it (hidden)
-- Next: the next planet on the route under the distance (hidden past the last; user, 2026-12-10)
export type Money = { Frame: Frame, Amount: TextLabel, Today: TextLabel, Distance: TextLabel, Next: TextLabel, OutOfFuel: TextLabel }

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

local function round(parent: Instance, radius: UDim)
	new("UICorner", { CornerRadius = radius }, parent)
end

local function outline(parent: Instance, thickness: number, color: Color3?): UIStroke
	return new("UIStroke", {
		Color = color or Palette.Outline,
		Thickness = thickness,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- a light top and a darker bottom on a coloured shape
local function shade(parent: Instance, dark: number)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(dark, dark, dark)),
	}, parent)
end

local function circle(name: string, size: number, color: Color3, parent: Instance, z: number): Frame
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = color,
		ZIndex = z,
	}, parent)
	round(frame, UDim.new(1, 0))
	return frame
end

-- A label with the dark outline round its letters (readable over anything).
local function label(name: string, text: string, size: number, font: Enum.Font, color: Color3, parent: Instance?): TextLabel
	local text_ = new("TextLabel", {
		Name = name,
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size,
		Font = font,
		TextColor3 = color,
	}, parent)
	new("UIStroke", { Color = Palette.Outline, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, text_)
	return text_
end

-- The ScreenGui "HudGui" (made once) and its left column: the task panel on top, the bars under
-- it, stacked, so the bars move down as the task list grows. Its UIScale shrinks it on small screens.
function HudKit.leftColumn(parent: Instance): Frame
	local gui = parent:FindFirstChild("HudGui")
	if gui == nil then
		gui = new("ScreenGui", { Name = "HudGui", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 10 }, parent)
	end
	local column = (gui :: Instance):FindFirstChild("LeftColumn")
	if column and column:IsA("Frame") then
		return column
	end
	local made = new("Frame", {
		Name = "LeftColumn",
		Position = UDim2.fromOffset(16, 64),
		Size = UDim2.fromOffset(PANEL_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, gui)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, made)
	new("UIScale", { Name = "HudScale" }, made)
	return made
end

-- The right column of the same HudGui, in the top-right corner: the team money on top and, on a
-- phone, the health / RAD / sleep bars under it (user, 2026-12-08: the minimap takes the
-- bottom-left corner there). Right-aligned; its UIScale (HudScale) shrinks it on small screens.
function HudKit.rightColumn(parent: Instance): Frame
	local gui = HudKit.leftColumn(parent).Parent :: Instance
	local column = gui:FindFirstChild("RightColumn")
	if column and column:IsA("Frame") then
		return column
	end
	local made = new("Frame", {
		Name = "RightColumn",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 12),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
	}, gui)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 10),
	}, made)
	new("UIScale", { Name = "HudScale" }, made)
	return made
end

-- Where the health / RAD / sleep bars go: under the task panel on a computer, under the money on
-- a phone.
function HudKit.statusColumn(parent: Instance, phone: boolean): Frame
	return if phone then HudKit.rightColumn(parent) else HudKit.leftColumn(parent)
end

-- Keeps `scale` at Shared.Hud.scale for the camera's screen height.
function HudKit.autoScale(scale: UIScale, cfg: any)
	local camera = workspace.CurrentCamera
	local function update()
		scale.Scale = Hud.scale(camera.ViewportSize.Y, cfg)
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	update()
end

-- task panel --------------------------------------------------------------------------------

local EPS = 0.001

-- Hard colour steps: { {from, color}, ... } -> a ColorSequence with sharp edges between them.
local function steps(list: { { any } }): ColorSequence
	local points = {}
	for i, step in list do
		local from: number, color: Color3 = step[1], step[2]
		local to = if list[i + 1] then list[i + 1][1] - EPS else 1
		table.insert(points, ColorSequenceKeypoint.new(from, color))
		table.insert(points, ColorSequenceKeypoint.new(to, color))
	end
	return ColorSequence.new(points)
end

-- One period of the hazard pattern in a square tile: a 45 degree gradient with hard steps, so
-- side-by-side tiles join into slanted black bars on yellow. (Rotated bars are not clipped by
-- ClipsDescendants, and a CanvasGroup did not clip on the test machine: tiles stay unrotated.)
local STRIPE_COLORS = steps({ { 0, Palette.Outline }, { 0.25, GOLD }, { 0.5, Palette.Outline }, { 0.75, GOLD } })

local function stripes(name: string, order: number, parent: Instance, width: number): Frame
	local strip = new("Frame", {
		Name = name,
		LayoutOrder = order,
		Size = UDim2.new(1, -28, 0, 12),
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 1, -- fully covered by its tiles (no second layer when see-through)
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, parent)
	for i = 0, math.ceil(width / STRIPE_SPACING) do
		local tile = new("Frame", {
			Name = "Tile",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, i * STRIPE_SPACING, 0.5, 0),
			Size = UDim2.fromOffset(STRIPE_SPACING, STRIPE_SPACING),
			BackgroundColor3 = Color3.new(1, 1, 1), -- fully covered by the gradient's colours
			BorderSizePixel = 0,
		}, strip)
		new("UIGradient", { Rotation = 45, Color = STRIPE_COLORS }, tile)
	end
	return strip
end

local function screw(position: UDim2, parent: Instance): Frame
	local s = new("Frame", {
		Name = "Screw",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = UDim2.fromOffset(9, 9),
		BackgroundColor3 = Palette.Graphite,
		ZIndex = 3,
	}, parent)
	round(s, UDim.new(1, 0))
	outline(s, 2)
	return s
end

local function bracket(left: boolean, parent: Instance): Frame
	local tab = new("Frame", {
		Name = if left then "BracketLeft" else "BracketRight",
		AnchorPoint = Vector2.new(if left then 1 else 0, 0.5),
		Position = UDim2.new(if left then 0 else 1, if left then 5 else -5, 0.5, 0),
		Size = UDim2.new(0, 14, 0.42, 0),
		BackgroundColor3 = Palette.SteelGray,
		ZIndex = 0,
	}, parent)
	round(tab, UDim.new(0, 3))
	outline(tab, 2)
	shade(tab, 0.7)
	return tab
end

-- Backgrounds: every shape that can go see-through (plate, screen, stripe tiles, screws, brackets)
export type HazardPlate = { Plate: Frame, Screen: Frame, Stripes: { Frame }, Backgrounds: { GuiObject } }

-- The yellow hazard plate inside `body` (a frame `width` wide that grows to fit): striped edges top
-- and bottom around a dark screen, screws in the corners, steel brackets on the sides. Used by the
-- task panel and the reactor warning pop-up. Put the content in Screen.
function HudKit.hazardPlate(body: Frame, width: number): HazardPlate
	local plate = new("Frame", {
		Name = "Plate",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = GOLD,
		ZIndex = 1,
	}, body)
	round(plate, UDim.new(0, 14))
	outline(plate, 3)
	shade(plate, 0.85)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 7),
		PaddingBottom = UDim.new(0, 7),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, plate)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, plate)

	local top = stripes("StripesTop", 1, plate, width)
	local screen = new("Frame", {
		Name = "Screen",
		LayoutOrder = 2,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Palette.Screen,
	}, plate)
	round(screen, UDim.new(0, 8))
	outline(screen, 3)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, screen)
	local bottom = stripes("StripesBottom", 3, plate, width)

	-- screws in the corners, brackets on the sides
	local backgrounds: { GuiObject } = {
		plate,
		screen,
		screw(UDim2.fromOffset(9, 9), body),
		screw(UDim2.new(1, -9, 0, 9), body),
		screw(UDim2.new(0, 9, 1, -9), body),
		screw(UDim2.new(1, -9, 1, -9), body),
		bracket(true, body),
		bracket(false, body),
	}
	for _, strip in { top, bottom } do
		for _, tile in strip:GetChildren() do
			if tile:IsA("GuiObject") then
				table.insert(backgrounds, tile)
			end
		end
	end

	return { Plate = plate, Screen = screen, Stripes = { top, bottom }, Backgrounds = backgrounds }
end

function HudKit.makeTaskPanel(): TaskPanel
	local holder = new("Frame", {
		Name = "TaskPanel",
		Size = UDim2.fromOffset(PANEL_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	local body = new("Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, holder)
	local pop = new("UIScale", { Name = "Pop" }, body)
	local hazard = HudKit.hazardPlate(body, PANEL_WIDTH)

	local rows = new("Frame", {
		Name = "Rows",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, hazard.Screen)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, rows)

	-- folded: only this line shows in the screen (setTasksCollapsed)
	local summary = label("Summary", "", 19, FONT, Palette.PaperCream, hazard.Screen)
	summary.Size = UDim2.new(1, 0, 0, 22)
	summary.TextXAlignment = Enum.TextXAlignment.Left
	summary.Visible = false
	local hint = label("Hint", "", 14, FONT, Palette.Muted, hazard.Screen)
	hint.AnchorPoint = Vector2.new(1, 0)
	hint.Position = UDim2.fromScale(1, 0)
	hint.Size = UDim2.fromOffset(80, 22)
	hint.TextXAlignment = Enum.TextXAlignment.Right
	hint.ZIndex = 2
	local toggle = new("TextButton", {
		Name = "Toggle",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 10,
	}, holder)

	return {
		Holder = holder,
		Body = body,
		Plate = hazard.Plate,
		Screen = hazard.Screen,
		Rows = rows,
		Stripes = hazard.Stripes,
		Pop = pop,
		Summary = summary,
		Hint = hint,
		Toggle = toggle,
		Backgrounds = hazard.Backgrounds,
	}
end

-- How see-through the task panel's backgrounds are (0 solid .. 1 invisible); the text stays solid.
function HudKit.setPanelTransparency(panel: TaskPanel, transparency: number)
	local value = math.clamp(transparency, 0, 1)
	for _, part in panel.Backgrounds do
		part.BackgroundTransparency = value
	end
end

-- A green check mark drawn from two bars.
local function makeCheck(parent: Instance): Frame
	local box = new("Frame", {
		Name = "Check",
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, parent)
	new("UIScale", { Name = "Pop" }, box)
	local function leg(name: string, x: number, y: number, length: number, rotation: number)
		local bar = new("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(4, length),
			Rotation = rotation,
			BackgroundColor3 = Palette.StatusGreen,
			BorderSizePixel = 0,
		}, box)
		round(bar, UDim.new(0, 2))
		outline(bar, 1)
	end
	leg("Short", 4.5, 11.5, 9, -45)
	leg("Long", 11.5, 8.5, 17, 40)
	return box
end

local function makeRow(kind: string): GuiObject
	if kind == "Task" then
		local row = new("Frame", {
			Name = "Task",
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Palette.StatusGreen,
			BackgroundTransparency = 1,
		})
		round(row, UDim.new(0, 4))
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
		}, row)
		local text = label("Text", "", 16, FONT, Palette.PaperCream, row)
		text.LayoutOrder = 1
		text.RichText = true
		text.TextWrapped = true
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.AutomaticSize = Enum.AutomaticSize.XY
		text.Size = UDim2.fromOffset(0, 19)
		new("UISizeConstraint", { MaxSize = Vector2.new(PANEL_WIDTH - 24 - 24 - 30, math.huge) }, text)
		makeCheck(row).Visible = false
		return row
	end
	local isDay = kind == "Day"
	local text = label(
		kind,
		"",
		if isDay then 19 elseif kind == "Header" then 17 else 15,
		FONT,
		if kind == "Header" then GOLD elseif kind == "None" then Palette.Muted else Palette.PaperCream
	)
	text.Size = UDim2.new(1, 0, 0, if isDay then 22 else 20)
	text.TextXAlignment = Enum.TextXAlignment.Left
	return text
end

-- Shows the rows (Shared.Hud.taskRows) in the panel. Rows are kept and updated where they can be
-- (a row that is flashing keeps flashing while its progress ticks). Returns the task rows by key.
function HudKit.showTasks(panel: TaskPanel, rows: { Hud.Row }): { [string]: Frame }
	local old: { [string]: GuiObject } = {}
	for _, child in panel.Rows:GetChildren() do
		if child:IsA("GuiObject") then
			local key = child:GetAttribute("RowKey")
			if type(key) == "string" then
				old[key] = child
			end
		end
	end
	local byKey: { [string]: Frame } = {}
	local counts: { [string]: number } = {}
	local kept: { [GuiObject]: true } = {}
	for index, row in rows do
		counts[row.Kind] = (counts[row.Kind] or 0) + 1
		local key = if row.Kind == "Task" and row.Key then "Task:" .. row.Key else row.Kind .. counts[row.Kind]
		local object = old[key]
		if object == nil or kept[object] then
			object = makeRow(row.Kind)
			object:SetAttribute("RowKey", key)
			object.Parent = panel.Rows
		end
		kept[object :: GuiObject] = true
		local frame = object :: GuiObject
		frame.LayoutOrder = index
		if row.Kind == "Task" then
			local text = frame:FindFirstChild("Text") :: TextLabel
			text.Text = row.Text
			local check = frame:FindFirstChild("Check") :: Frame
			check.Visible = row.Done == true
			byKey[row.Key :: string] = frame :: Frame
		else
			(frame :: TextLabel).Text = row.Text
		end
	end
	for _, object in old do
		if not kept[object] then
			object:Destroy()
		end
	end
	return byKey
end

-- the folded panel: the padding round its line (plate 12 + 12, screen 12 + 12) and the gap
-- between the line and the hint
local FOLDED_PADDING = 48
local FOLDED_GAP = 12

local function textWidth(label: TextLabel, text: string): number
	return TextService:GetTextSize(text, label.TextSize, label.Font, Vector2.new(10000, 10000)).X
end

-- Folds the task panel to its one `summary` line, or opens the full list again. The rows stay
-- (showTasks keeps updating them while folded). `hint` goes in the top right corner. Folded, the
-- panel is only as wide as the line and the hint (user, 2026-12-08: no wasted room, no cut words).
function HudKit.setTasksCollapsed(panel: TaskPanel, collapsed: boolean, summary: string, hint: string)
	panel.Rows.Visible = not collapsed
	panel.Summary.Visible = collapsed
	panel.Summary.Text = summary
	panel.Hint.Text = hint
	panel.Hint.Visible = true
	local width = PANEL_WIDTH
	if collapsed then
		local hintWidth = textWidth(panel.Hint, hint)
		width = Hud.foldedWidth(textWidth(panel.Summary, summary), hintWidth, FOLDED_GAP, FOLDED_PADDING, PANEL_WIDTH)
		panel.Hint.Size = UDim2.fromOffset(math.ceil(hintWidth), 22)
	else
		panel.Hint.Size = UDim2.fromOffset(80, 22)
	end
	panel.Holder.Size = UDim2.fromOffset(width, 0)
end

-- A task just got done: its row lights up green and fades, the check mark pops in.
function HudKit.flashRow(row: Frame, cfg: any)
	local info = TweenInfo.new(cfg.DoneFlashSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	row.BackgroundTransparency = 0.35
	TweenService:Create(row, info, { BackgroundTransparency = 1 }):Play()
	local check = row:FindFirstChild("Check")
	local pop = check and check:FindFirstChild("Pop")
	if pop and pop:IsA("UIScale") then
		pop.Scale = 0.2
		TweenService:Create(pop, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

-- the latest playDayStart per panel and its fade tweens (an older run must not fade a newer one)
local dayStartRuns: { [TaskPanel]: { Fades: { Tween } } } = setmetatable({}, { __mode = "k" }) :: any

-- A new day: the panel slides in from the left solid, its hazard plate flashes and pops, then the
-- backgrounds fade back to cfg.TaskPanelTransparency.
function HudKit.playDayStart(panel: TaskPanel, cfg: any)
	local previous = dayStartRuns[panel]
	if previous then
		for _, fade in previous.Fades do
			fade:Cancel()
		end
	end
	local run = { Fades = {} :: { Tween } }
	dayStartRuns[panel] = run
	HudKit.setPanelTransparency(panel, 0)

	local body = panel.Body
	body.Position = UDim2.fromOffset(-(PANEL_WIDTH + 40), 0)
	local slide = TweenService:Create(
		body,
		TweenInfo.new(cfg.SlideSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Position = UDim2.fromOffset(0, 0) }
	)
	slide:Play()
	task.spawn(function()
		task.wait(cfg.SlideSeconds)
		local half = TweenInfo.new(cfg.FlashSeconds / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		for _ = 1, cfg.FlashCount do
			if panel.Body.Parent == nil or dayStartRuns[panel] ~= run then
				return
			end
			TweenService:Create(panel.Plate, half, { BackgroundColor3 = Palette.PaperCream }):Play()
			TweenService:Create(panel.Pop, half, { Scale = 1.04 }):Play()
			task.wait(cfg.FlashSeconds / 2)
			TweenService:Create(panel.Plate, half, { BackgroundColor3 = GOLD }):Play()
			TweenService:Create(panel.Pop, half, { Scale = 1 }):Play()
			task.wait(cfg.FlashSeconds / 2)
		end
		if panel.Body.Parent == nil or dayStartRuns[panel] ~= run then
			return -- removed, or a newer day start took over
		end
		local fade = TweenInfo.new(cfg.TaskPanelFadeSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		local target = math.clamp(cfg.TaskPanelTransparency, 0, 1)
		for _, part in panel.Backgrounds do
			local tween = TweenService:Create(part, fade, { BackgroundTransparency = target })
			table.insert(run.Fades, tween)
			tween:Play()
		end
	end)
end

-- bars --------------------------------------------------------------------------------------

local function healthIcon(icon: Frame)
	local inner = circle("Inner", ICON_SIZE - 12, Palette.AlarmRed, icon, 4)
	outline(inner, 2)
	shade(inner, 0.8)
	for _, size in { Vector2.new(8, 22), Vector2.new(22, 8) } do
		local arm = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(size.X, size.Y),
			BackgroundColor3 = Palette.PaperCream,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, inner)
		round(arm, UDim.new(0, 2))
	end
end

local function radiationIcon(icon: Frame)
	local inner = circle("Inner", ICON_SIZE - 12, GOLD, icon, 4)
	outline(inner, 2)
	-- three 60 degree blades round a dot, 120 degrees apart. Each blade is two right triangles:
	-- a rectangle along the blade with a hard-step gradient that keeps the half on one side of
	-- its diagonal.
	local length = 14
	local half = length * math.tan(math.rad(30))
	for i = 0, 2 do
		local phi = -90 + i * 120
		local along = Vector2.new(math.cos(math.rad(phi)), math.sin(math.rad(phi)))
		local across = Vector2.new(-along.Y, along.X) -- 90 degrees clockwise on screen
		-- covers the seam where the two halves meet
		local middle = along * (length / 2)
		new("Frame", {
			Name = "Seam",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, middle.X, 0.5, middle.Y),
			Size = UDim2.fromOffset(length, 2),
			Rotation = phi,
			BackgroundColor3 = Palette.Outline,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, inner)
		for _, side in { 1, -1 } do
			local center = along * (length / 2) + across * (half / 2 * side)
			local piece = new("Frame", {
				Name = "Blade",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, center.X, 0.5, center.Y),
				Size = UDim2.fromOffset(length, half),
				Rotation = phi,
				BackgroundColor3 = Palette.Outline,
				BorderSizePixel = 0,
				ZIndex = 5,
			}, inner)
			new("UIGradient", {
				Rotation = if side == 1 then -45 else 45,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.5 - EPS, 1),
					NumberSequenceKeypoint.new(0.5, 0),
					NumberSequenceKeypoint.new(1, 0),
				}),
			}, piece)
		end
	end
	circle("Gap", 11, GOLD, inner, 6)
	circle("Dot", 7, Palette.Outline, inner, 7)
end

local function sleepIcon(icon: Frame)
	local night = Color3.fromHex("2A3A6E")
	local inner = circle("Inner", ICON_SIZE - 12, night, icon, 4)
	outline(inner, 2)
	-- a crescent: a pale disc with a night-coloured disc over its upper right
	local moon = circle("Moon", 22, Palette.CoreGlow, inner, 5)
	moon.Position = UDim2.new(0.5, -3, 0.5, 2)
	local bite = circle("Bite", 18, night, inner, 6)
	bite.Position = UDim2.new(0.5, 3, 0.5, -2)
	-- two z's in the dark of the crescent, centred on their spots, inside the circle
	-- (the first z's top is level with the moon's top edge)
	for i, spot in { { 9, Vector2.new(1, -6.5) }, { 7, Vector2.new(7, -9.5) } } do
		local size: number, at: Vector2 = spot[1], spot[2]
		local z = label("Z" .. i, "z", size, FONT, Palette.PaperCream, inner)
		z.AnchorPoint = Vector2.new(0.5, 0.5)
		z.Size = UDim2.fromOffset(size, size)
		z.Position = UDim2.new(0.5, at.X, 0.5, at.Y)
		z.ZIndex = 7
	end
end

-- The RAD icon while a hazmat suit is worn: a yellow helmet with a visor and a filter, on dark.
local function helmetIcon(icon: Frame)
	local back = circle("Helmet", ICON_SIZE - 12, Palette.Screen, icon, 4)
	outline(back, 2)
	back.Visible = false
	local hood = new("Frame", {
		Name = "Hood",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 1),
		Size = UDim2.fromOffset(24, 26),
		BackgroundColor3 = GOLD,
		ZIndex = 5,
	}, back)
	round(hood, UDim.new(0, 11))
	outline(hood, 2)
	shade(hood, 0.8)
	local visor = new("Frame", {
		Name = "Visor",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -2),
		Size = UDim2.fromOffset(17, 10),
		BackgroundColor3 = Palette.CoreGlow,
		ZIndex = 6,
	}, back)
	round(visor, UDim.new(0, 4))
	outline(visor, 2)
	new("Frame", {
		Name = "Glint",
		Position = UDim2.fromOffset(3, 2),
		Size = UDim2.fromOffset(5, 2),
		BackgroundColor3 = Palette.PaperCream,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, visor)
	local filter = circle("Filter", 7, Palette.Graphite, back, 6)
	filter.Position = UDim2.new(0.5, 0, 0.5, 8)
	outline(filter, 1.5)
end

local ICONS = { Health = healthIcon, Radiation = radiationIcon, Sleep = sleepIcon }

-- A status bar. `compact` (phones, user 2026-12-08): as narrow as it can be and still read: the
-- same icon, height and text size, only as wide as its longest text ("RAD: 100%").
function HudKit.makeBar(icon: "Health" | "Radiation" | "Sleep", compact: boolean?): Bar
	local frame = new("Frame", {
		Name = icon .. "Bar",
		Size = UDim2.fromOffset(if compact then COMPACT_BAR_WIDTH else BAR_WIDTH, BAR_HEIGHT),
		BackgroundTransparency = 1,
	})
	local track = new("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, ICON_SIZE / 2, 0.5, 0),
		Size = UDim2.new(1, -ICON_SIZE / 2, 0, 36),
		BackgroundColor3 = Palette.PanelDark,
		ZIndex = 1,
	}, frame)
	round(track, UDim.new(0.5, 0))
	outline(track, 3)
	shade(track, 0.8)
	local area = new("Frame", {
		Name = "FillArea",
		Position = UDim2.fromOffset(ICON_SIZE / 2 + 6, 5),
		Size = UDim2.new(1, -(ICON_SIZE / 2 + 12), 1, -10),
		BackgroundColor3 = Palette.Screen,
		ZIndex = 2,
	}, track)
	round(area, UDim.new(0.5, 0))
	local fill = new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Palette.StatusGreen,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, area)
	round(fill, UDim.new(0.5, 0))
	shade(fill, 0.72)
	local text = label("Text", "", 20, NUMBER_FONT, Palette.PaperCream, area)
	text.Size = UDim2.fromScale(1, 1)
	text.ZIndex = 4
	local stroke = text:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Thickness = 2
	end

	local icon_ = new("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(ICON_SIZE, ICON_SIZE),
		BackgroundColor3 = Palette.SteelGray,
		ZIndex = 3,
	}, frame)
	round(icon_, UDim.new(1, 0))
	outline(icon_, 3)
	shade(icon_, 0.65)
	ICONS[icon](icon_)
	if icon == "Radiation" then
		helmetIcon(icon_) -- hidden until a suit is worn (setRadiationIcon)
	end
	return { Frame = frame, Fill = fill, Text = text, Icon = icon_ }
end

-- The RAD bar's icon: a helmet while wearing a hazmat suit, the trefoil otherwise.
function HudKit.setRadiationIcon(bar: Bar, wearing: boolean)
	local trefoil = bar.Icon:FindFirstChild("Inner")
	local helmet = bar.Icon:FindFirstChild("Helmet")
	if trefoil and trefoil:IsA("GuiObject") then
		trefoil.Visible = not wearing
	end
	if helmet and helmet:IsA("GuiObject") then
		helmet.Visible = wearing
	end
end

function HudKit.setBar(bar: Bar, share: number, text: string, color: Color3)
	local s = if share == share then math.clamp(share, 0, 1) else 0
	bar.Fill.Size = UDim2.fromScale(s, 1)
	bar.Fill.Visible = s > 0
	bar.Fill.BackgroundColor3 = color
	bar.Text.Text = text
end

-- The bar's outline pulses from dark to Config.Radiation.BarAlarmColor and back while `on` (the RAD bar
-- of a sick body); off: the dark outline again. Calling it again with the same value changes nothing.
local alarms: { [Frame]: Tween } = setmetatable({}, { __mode = "k" }) :: any
function HudKit.setBarAlarm(bar: Bar, on: boolean)
	local track = bar.Frame:FindFirstChild("Track")
	local stroke = track and track:FindFirstChildOfClass("UIStroke")
	if stroke == nil then
		return
	end
	local running = alarms[bar.Frame]
	if on and running == nil then
		local cfg = Config.Radiation
		local info = TweenInfo.new(cfg.BarAlarmPulseSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local tween = TweenService:Create(stroke, info, { Color = cfg.BarAlarmColor })
		alarms[bar.Frame] = tween
		tween:Play()
	elseif not on and running then
		running:Cancel()
		alarms[bar.Frame] = nil
		stroke.Color = Palette.Outline
	end
	bar.Frame:SetAttribute("Alarm", on)
end

-- money -------------------------------------------------------------------------------------

local MONEY_WIDTH = 270 -- the plate's least width (it grows with a long amount)
local MONEY_HEIGHT = 64
local BADGE_SIZE = 80 -- sticks out above and below the plate
local COIN_COUNT = 4
local COIN_WIDTH = 46
local COIN_FACE = 18 -- the top of a coin, seen from above at an angle
local COIN_EDGE = 7 -- the coin's thickness showing under its face
local COIN_STEP = 8 -- how much higher each coin of the stack sits
local COIN_SHIFT = { 0, 2, -1, 1 } -- the stack is a little uneven
local GOLD_EDGE = GOLD:Lerp(GOLD_DARK, 0.55)

-- A stack of round gold coins seen from the front and a little above, a $ on the top one.
-- Each coin is its edge (Side) with its face on top.
local function makeCoins(parent: Instance): Frame
	local icon = new("Frame", {
		Name = "CoinIcon",
		Size = UDim2.fromOffset(COIN_WIDTH + 8, COIN_FACE + COIN_EDGE + (COIN_COUNT - 1) * COIN_STEP),
		BackgroundTransparency = 1,
		ZIndex = 4,
	}, parent)
	for i = 1, COIN_COUNT do
		local z = 4 + 2 * i
		local coin = new("Frame", {
			Name = "Coin" .. i,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, COIN_SHIFT[(i - 1) % #COIN_SHIFT + 1], 1, -(i - 1) * COIN_STEP),
			Size = UDim2.fromOffset(COIN_WIDTH, COIN_FACE + COIN_EDGE),
			BackgroundTransparency = 1,
			ZIndex = z,
		}, icon)
		local side = new("Frame", {
			Name = "Side",
			Size = UDim2.fromOffset(COIN_WIDTH, COIN_FACE + COIN_EDGE),
			BackgroundColor3 = GOLD_EDGE,
			ZIndex = z,
		}, coin)
		round(side, UDim.new(0.5, 0))
		outline(side, 2, Palette.Outline)
		local face = new("Frame", {
			Name = "Face",
			Size = UDim2.fromOffset(COIN_WIDTH, COIN_FACE),
			BackgroundColor3 = GOLD,
			ZIndex = z + 1,
		}, coin)
		round(face, UDim.new(0.5, 0))
		outline(face, 1.5, GOLD_DARK)
		shade(face, 0.8)
		if i == COIN_COUNT then
			-- the raised rim of the top coin and its $
			local rim = new("Frame", {
				Name = "Rim",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(COIN_WIDTH - 12, COIN_FACE - 6),
				BackgroundTransparency = 1,
				ZIndex = z + 1,
			}, face)
			round(rim, UDim.new(0.5, 0))
			outline(rim, 1.5, GOLD_DARK)
			local sign = new("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "$",
				TextColor3 = GOLD_DARK,
				Font = NUMBER_FONT,
				TextSize = 15,
				ZIndex = z + 2,
			}, face)
			sign.Name = "Sign"
		end
	end
	return icon
end

function HudKit.makeMoneyPanel(): Money
	local frame = new("Frame", {
		Name = "MoneyPanel",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
	})
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 6),
	}, frame)

	-- a steel plate with a darker screen set into it, the round badge over its left end
	local plate = new("Frame", {
		Name = "Plate",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(MONEY_WIDTH, MONEY_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X, -- Size is the least: a long amount widens it
		BackgroundColor3 = Palette.PanelDark,
	}, frame)
	round(plate, UDim.new(0, 16))
	outline(plate, 3)
	shade(plate, 0.75)
	new("UIPadding", { PaddingRight = UDim.new(0, 22) }, plate)
	local screen = new("Frame", {
		Name = "Screen",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, BADGE_SIZE / 2, 0.5, 0),
		Size = UDim2.new(1, -BADGE_SIZE / 2 - 6, 1, -12),
		BackgroundColor3 = Palette.Screen,
		BackgroundTransparency = 0.25,
	}, plate)
	round(screen, UDim.new(0, 10))

	local badgeTop = (MONEY_HEIGHT - BADGE_SIZE) / 2
	local badge = new("Frame", {
		Name = "Badge",
		Position = UDim2.fromOffset(-8, badgeTop),
		Size = UDim2.fromOffset(BADGE_SIZE, BADGE_SIZE),
		BackgroundColor3 = Palette.Graphite,
		ZIndex = 2,
	}, plate)
	round(badge, UDim.new(1, 0))
	outline(badge, 3)
	shade(badge, 0.7)
	local well = circle("Well", BADGE_SIZE - 14, Palette.Screen, badge, 3)
	outline(well, 2)
	local coins = makeCoins(well)
	coins.AnchorPoint = Vector2.new(0.5, 0.5)
	coins.Position = UDim2.new(0.5, 0, 0.5, 2)

	local team = label("Team", "TEAM", 12, Enum.Font.GothamBlack, Palette.PaperCream, plate)
	team.AnchorPoint = Vector2.new(1, 0)
	team.Position = UDim2.new(1, 8, 0, 10)
	team.Size = UDim2.fromOffset(40, 14)
	team.TextXAlignment = Enum.TextXAlignment.Right
	team.ZIndex = 2

	local amount = label("Amount", "", 40, NUMBER_FONT, GOLD, plate)
	amount.AnchorPoint = Vector2.new(0, 0.5)
	amount.Position = UDim2.new(0, -8 + BADGE_SIZE + 14, 0.5, 4)
	amount.Size = UDim2.fromOffset(0, 44)
	amount.AutomaticSize = Enum.AutomaticSize.X
	amount.TextXAlignment = Enum.TextXAlignment.Left
	amount.ZIndex = 2
	local amountStroke = amount:FindFirstChildOfClass("UIStroke")
	if amountStroke then
		amountStroke.Thickness = 3
	end

	local today = label("EarnedToday", "", 15, FONT, Palette.PaperCream, frame)
	today.LayoutOrder = 2
	today.Size = UDim2.fromOffset(0, 18)
	today.AutomaticSize = Enum.AutomaticSize.X

	-- the distance from Earth and the out-of-fuel countdown (user, 2026-12-10)
	local distance = label("Distance", "", 15, FONT, Palette.PaperCream, frame)
	distance.LayoutOrder = 3
	distance.Size = UDim2.fromOffset(0, 18)
	distance.AutomaticSize = Enum.AutomaticSize.X
	local nextPlanet = label("Next", "", 13, FONT, Palette.PaperCream, frame)
	nextPlanet.LayoutOrder = 4
	nextPlanet.Size = UDim2.fromOffset(0, 16)
	nextPlanet.AutomaticSize = Enum.AutomaticSize.X
	nextPlanet.Visible = false
	local outOfFuel = label("OutOfFuel", "", 17, Enum.Font.GothamBlack, Palette.AlarmRed, frame)
	outOfFuel.LayoutOrder = 5
	outOfFuel.Size = UDim2.fromOffset(0, 20)
	outOfFuel.AutomaticSize = Enum.AutomaticSize.X
	outOfFuel.Visible = false

	return { Frame = frame, Amount = amount, Today = today, Distance = distance, Next = nextPlanet, OutOfFuel = outOfFuel }
end

-- Shows Flight.hudView: the distance always, the next planet while there is one, the countdown only
-- while it runs.
function HudKit.setFlight(money: Money, view: { Distance: string, Warning: string?, Next: string? })
	money.Distance.Text = view.Distance
	money.Next.Visible = view.Next ~= nil
	money.Next.Text = view.Next or ""
	money.OutOfFuel.Visible = view.Warning ~= nil
	money.OutOfFuel.Text = view.Warning or ""
end

local FORECAST_BLINK = 1.2 -- seconds per blink of a bankrupt forecast

-- The forecast line under the money (Economy.forecastText's mood); t: a clock for the blink.
function HudKit.setForecastMood(label: TextLabel, mood: string, t: number)
	label.TextColor3 = if mood == "Bankrupt" then Palette.AlarmRed elseif mood == "Fine" then Palette.StatusGreen else Palette.PaperCream
	if mood == "Bankrupt" then
		label.TextTransparency = 0.6 * (0.5 + 0.5 * math.cos(t / FORECAST_BLINK * 2 * math.pi + math.pi))
	else
		label.TextTransparency = 0
	end
end

return HudKit
