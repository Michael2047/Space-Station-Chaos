--!strict
-- The end-of-cycle screen (user's design, 2026-12-02; the space look, 2026-12-10). When the cycle ends
-- (DayEvent "DayEnd") the screen goes black and a big low-poly 3D porthole pops up with "CYCLE N COMPLETE"
-- above it (ReplicatedStorage.CyclePorthole in a ViewportFrame, a still camera; the code calls it the
-- clock, after the old day clock it replaced): a disc of space behind a hull plate with a round window.
-- The window shows Earth close by, the disc turns half a circle and a small, far Earth comes round: one
-- more cycle away from home. Behind it all: our ship among the stars, its windows dark (the crew asleep),
-- lighting up with the turn (dimmed, darker edges). Then a panel slides up over the porthole's lower
-- half (its top edge at the porthole's centre, it keeps its size) and its rows pop in one by one:
-- mandatory tasks (tick / cross), optional tasks (pips, n/total), the distance quota (bar, tick /
-- cross), the MVP (avatar face in a circle; no row when playing alone) and the day's earnings with a
-- breakdown. "DayStart" (the next morning) or "RoundOver" (the end-of-shift screen takes over) ends it:
-- the clock and the panel go, then the black fades. No CanvasGroup: it blurred all the text.
-- What the rows say: Shared.DaySummary; timings, the model and the camera: Config.DaySummary.
-- Shows only what the server sent; decides nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local DaySummary = require(ReplicatedStorage.Shared.DaySummary)
local Flight = require(ReplicatedStorage.Shared.Flight)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local BankruptController = require(script.Parent.BankruptController)
local PanelKit = require(script.Parent.PanelKit)

local Palette = PanelKit.Palette

local DaySummaryController = {}

DaySummaryController.MAX_PIPS = 10

local PANEL_WIDTH = 560
local CLOCK_WIDTH = PANEL_WIDTH -- the clock is as wide as the panel (user); the panel covers its lower half
local TITLE_HEIGHT = 56 -- "DAY N COMPLETE" above the clock
local ROW_HEIGHT = 58
local ROW_GAP = 8
local ICON = 40
local FACE = 46
local NIGHT_BLACK = Color3.fromHex("0E1116") -- darker than the outline, so the panel's edge shows
local KINDS = { "Mandatory", "Optional", "Quota", "Route", "Mvp", "Earnings" }
local LOBBY_ANSWER_SECONDS = 15 -- BACK TO LOBBY pressed and still here after this: it works again
local LABELS = {
	Mandatory = "Mandatory tasks",
	Optional = "Optional tasks",
	Quota = "Distance quota",
	Route = "Route", -- the planets passed this cycle and the next one (user, 2026-12-10)
	Mvp = "MVP of the cycle",
	Earnings = "Earnings",
}

export type Screen = {
	Gui: ScreenGui,
	Back: Frame,
	NightTiles: { ImageLabel }, -- the background at "night" (the ship's windows dark), 2 x 2 tiles
	MorningTiles: { ImageLabel }, -- and in the "morning" (windows lit), over it
	Dim: Frame, -- darkens the background
	Shown: NumberValue, -- 0 hidden .. 1 fully shown (tweened when the screen comes and goes)
	Clock: Frame,
	ClockScale: UIScale,
	View: ViewportFrame,
	Camera: Camera,
	Clock3D: Model?, -- the copy of the clock model (nil when the model is missing)
	DiscParts: { BasePart }, -- the disc and its outline: they turn
	DiscRest: { CFrame }, -- their night pose
	Radius: number, -- the clock's radius (studs), for the camera distance
	Headline: TextLabel, -- "DAY N COMPLETE" above the clock
	Window: Frame,
	WindowTitle: TextLabel,
	WindowScale: UIScale,
	Rows: { [string]: Frame },
	Token: number, -- a newer play / hide cancels what an older one still has scheduled
	Tweens: { Tween }, -- running tweens; a new play or hide cancels them
	Loop: RBXScriptConnection?, -- the per-frame update while the screen is up (disc, background)
	Lobby: TextButton, -- BACK TO LOBBY under the panel (training only: showLobby)
	LobbyStatus: TextLabel, -- under it: what pressing it did (lobbyResult)
	Stay: boolean, -- training: the screen stays up after the rows (no next morning comes)
}

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3?)
	local s = Instance.new("UIStroke")
	s.Name = "Outline"
	s.Thickness = thickness
	s.Color = color or Palette.Outline
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function label(parent: Instance, name: string, role: string, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.TextSize = size
	l.Text = ""
	PanelKit.text(l, role)
	l.Parent = parent
	return l
end

local function icon(parent: Instance): ImageLabel
	local i = Instance.new("ImageLabel")
	i.Name = "Icon"
	i.AnchorPoint = Vector2.new(1, 0.5)
	i.Position = UDim2.new(1, -10, 0.5, 0)
	i.Size = UDim2.fromOffset(ICON, ICON)
	i.BackgroundTransparency = 1
	i.Parent = parent
	return i
end

-- The avatar headshot of a user (a thumbnail the engine loads by itself, no web request here).
function DaySummaryController.faceImage(userId: number): string
	return string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", userId)
end

-- One row: a dark plate with the name on the left. What goes on the right depends on the kind.
local function makeRow(parent: Instance, kind: string): Frame
	local row = Instance.new("Frame")
	row.Name = kind
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundColor3 = Palette.PanelDark
	row.BorderSizePixel = 0
	row.Visible = false
	corner(row, UDim.new(0, 5))
	stroke(row, 3)
	local pop = Instance.new("UIScale") -- rows pop in from 0 like a stamp
	pop.Name = "Pop"
	pop.Parent = row
	row.Parent = parent

	local name = label(row, "Label", "body", 20)
	name.Position = UDim2.fromOffset(14, 0)
	name.Size = UDim2.new(0.5, 0, 1, 0)
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.Text = LABELS[kind]

	if kind == "Mandatory" then
		icon(row)
	elseif kind == "Optional" then
		local value = label(row, "Value", "num", 22)
		value.AnchorPoint = Vector2.new(1, 0.5)
		value.Position = UDim2.new(1, -12, 0.5, 0)
		value.Size = UDim2.fromOffset(60, 30)
		value.TextXAlignment = Enum.TextXAlignment.Right
		local pips = Instance.new("Frame")
		pips.Name = "Pips"
		pips.AnchorPoint = Vector2.new(1, 0.5)
		pips.Position = UDim2.new(1, -80, 0.5, 0)
		pips.Size = UDim2.fromOffset(220, 22)
		pips.BackgroundTransparency = 1
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.HorizontalAlignment = Enum.HorizontalAlignment.Right
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.Padding = UDim.new(0, 6)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Parent = pips
		pips.Parent = row
	elseif kind == "Quota" then
		name.Size = UDim2.new(0.5, 0, 0, 34)
		local detail = label(row, "Detail", "hint", 14)
		detail.Position = UDim2.fromOffset(14, 30)
		detail.Size = UDim2.new(0.6, 0, 0, 22)
		detail.TextXAlignment = Enum.TextXAlignment.Left
		local bar = Instance.new("Frame")
		bar.Name = "Bar"
		bar.AnchorPoint = Vector2.new(1, 0.5)
		bar.Position = UDim2.new(1, -(ICON + 22), 0.5, 0)
		bar.Size = UDim2.fromOffset(170, 18)
		PanelKit.screen(bar)
		bar.ClipsDescendants = true
		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.Size = UDim2.fromScale(0, 1)
		fill.BorderSizePixel = 0
		fill.Parent = bar
		bar.Parent = row
		icon(row)
	elseif kind == "Route" then
		name.Size = UDim2.new(0.5, 0, 0, 34)
		local detail = label(row, "Detail", "hint", 14)
		detail.Position = UDim2.fromOffset(14, 30)
		detail.Size = UDim2.new(1, -28, 0, 22)
		detail.TextXAlignment = Enum.TextXAlignment.Left
		detail.TextTruncate = Enum.TextTruncate.AtEnd
	elseif kind == "Mvp" then
		local face = Instance.new("ImageLabel")
		face.Name = "Face"
		face.AnchorPoint = Vector2.new(1, 0.5)
		face.Position = UDim2.new(1, -10, 0.5, 0)
		face.Size = UDim2.fromOffset(FACE, FACE)
		face.BackgroundColor3 = Palette.Screen
		corner(face, UDim.new(0.5, 0))
		stroke(face, 3, Palette.HazardYellow) -- a gold ring, like the MVP's crown
		face.Parent = row
		local value = label(row, "Value", "title", 22)
		value.AnchorPoint = Vector2.new(1, 0)
		value.Position = UDim2.new(1, -(FACE + 22), 0, 4)
		value.Size = UDim2.new(0.45, 0, 0, 30)
		value.TextXAlignment = Enum.TextXAlignment.Right
		value.TextTruncate = Enum.TextTruncate.AtEnd
		value.TextColor3 = Palette.HazardYellow
		local points = label(row, "Detail", "hint", 14)
		points.AnchorPoint = Vector2.new(1, 0)
		points.Position = UDim2.new(1, -(FACE + 22), 0, 32)
		points.Size = UDim2.new(0.45, 0, 0, 20)
		points.TextXAlignment = Enum.TextXAlignment.Right
	elseif kind == "Earnings" then
		name.Size = UDim2.new(0.5, 0, 0, 34)
		local detail = label(row, "Detail", "hint", 14)
		detail.Position = UDim2.fromOffset(14, 30)
		detail.Size = UDim2.new(0.7, 0, 0, 22)
		detail.TextXAlignment = Enum.TextXAlignment.Left
		local value = label(row, "Value", "title", 32)
		value.AnchorPoint = Vector2.new(1, 0.5)
		value.Position = UDim2.new(1, -60, 0.5, 0)
		value.Size = UDim2.fromOffset(180, 40)
		value.TextXAlignment = Enum.TextXAlignment.Right
		local unit = label(row, "Unit", "hint", 16)
		unit.AnchorPoint = Vector2.new(1, 0.5)
		unit.Position = UDim2.new(1, -12, 0.5, 2)
		unit.Size = UDim2.fromOffset(44, 30)
		unit.TextXAlignment = Enum.TextXAlignment.Left
		unit.Text = "CR"
	end
	return row
end

-- The disc's pose after turning `degrees` from its night pose `rest`: about the face axis (Z),
-- clockwise as the camera in front of the face (at -Z) sees it.
function DaySummaryController.discCFrame(rest: CFrame, degrees: number): CFrame
	return rest * CFrame.Angles(0, 0, math.rad(degrees))
end

-- Where the camera stands for a clock of `radius` at the origin, face to -Z: straight in front, a
-- little above (TiltDegrees). It stays still (no side to side sway: user, 2026-12-02).
function DaySummaryController.cameraCFrame(cfg: any, radius: number?): CFrame
	local distance = cfg.CameraDistance * (radius or 1)
	local pitch = math.rad(cfg.TiltDegrees)
	local offset = CFrame.Angles(pitch, 0, 0) * Vector3.new(0, 0, -distance)
	return CFrame.lookAt(offset, Vector3.zero)
end

-- Turns the disc (and its outline) `degrees` from the night pose. Nothing without the model.
-- The black, the background and its dim. shown: 0 (gone, the game shows) .. 1 (fully on);
-- morning: 0 (the night picture) .. 1 (the morning picture over it).
function DaySummaryController.applyBackdrop(screen: Screen, shown: number, morning: number)
	local cfg = Config.DaySummary
	screen.Back.BackgroundTransparency = 1 - shown
	for _, tile in screen.NightTiles do
		tile.ImageTransparency = 1 - shown
	end
	for _, tile in screen.MorningTiles do
		tile.ImageTransparency = 1 - shown * morning
	end
	screen.Dim.BackgroundTransparency = 1 - shown * cfg.BackdropDim
end

function DaySummaryController.setDisc(screen: Screen, degrees: number)
	for i, part in screen.DiscParts do
		part.CFrame = DaySummaryController.discCFrame(screen.DiscRest[i], degrees)
	end
end

-- Copies the clock model into the ViewportFrame: the body at the origin with no rotation, so the
-- face looks to -Z whatever pose the model was saved in.
local function placeClock(template: Model, view: ViewportFrame): (Model?, { BasePart }, { CFrame }, number)
	local copy = template:Clone()
	local body = copy:FindFirstChild("ClockBody", true)
	if body == nil or not body:IsA("BasePart") then
		copy:Destroy()
		warn("[DaySummary] the clock model has no ClockBody part, no clock on the screen")
		return nil, {}, {}, 1
	end
	local toOrigin = body.CFrame:Inverse()
	local discs: { BasePart } = {}
	local rests: { CFrame } = {}
	for _, part in copy:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CFrame = toOrigin * part.CFrame
			if part.Name == "ClockDisc" or part.Name == "ClockDiscOutline" then
				table.insert(discs, part)
				table.insert(rests, part.CFrame)
			end
		end
	end
	copy.Parent = view
	return copy, discs, rests, math.max(body.Size.X, body.Size.Y) / 2
end

-- Builds the hidden screen (one per player, kept for every evening). clockTemplate: the clock model
-- (ReplicatedStorage.CyclePorthole); nil = no clock.
function DaySummaryController.makeScreen(clockTemplate: Model?): Screen
	local cfg = Config.DaySummary
	local gui = Instance.new("ScreenGui")
	gui.Name = "DaySummaryGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Enabled = false
	gui.DisplayOrder = 35 -- above the HUD and the item windows (30), under the dead player's screen (40)
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- children always over their parent (the place's default is Global)
	local root = gui

	local back = Instance.new("Frame")
	back.Name = "Back"
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = NIGHT_BLACK
	back.BorderSizePixel = 0
	back.ZIndex = 0
	back.Parent = root

	-- the background: night tiles, morning tiles over them, a dim and darker edges on top
	local function tiles(name: string, images: { string }, z: number): { ImageLabel }
		local list: { ImageLabel } = {}
		for i, id in images do
			local tile = Instance.new("ImageLabel")
			tile.Name = name .. i
			tile.Position = UDim2.fromScale(if i % 2 == 0 then 0.5 else 0, if i > 2 then 0.5 else 0)
			tile.Size = UDim2.fromScale(0.5, 0.5)
			tile.BackgroundTransparency = 1
			tile.BorderSizePixel = 0
			tile.Image = id
			tile.ScaleType = Enum.ScaleType.Stretch
			tile.ZIndex = z
			tile.Parent = root
			table.insert(list, tile)
		end
		return list
	end
	local nightTiles = tiles("Night", cfg.NightImages, 1)
	local morningTiles = tiles("Morning", cfg.MorningImages, 2)

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = NIGHT_BLACK
	dim.BorderSizePixel = 0
	dim.ZIndex = 3
	dim.Parent = root

	-- The darker edges are baked into the pictures: full-screen UIGradient frames over the clock
	-- stopped its ViewportFrame from drawing at all.

	local shown = Instance.new("NumberValue")
	shown.Name = "Shown"
	shown.Parent = gui

	local clock = Instance.new("Frame")
	clock.Name = "Clock"
	clock.AnchorPoint = Vector2.new(0.5, 0.5)
	local frameSize = DaySummary.clockFrameSize(CLOCK_WIDTH, cfg) -- the frame has the camera's margin
	clock.Size = UDim2.fromOffset(frameSize, frameSize)
	clock.BackgroundTransparency = 1
	clock.ZIndex = 5
	clock.Parent = root
	local clockScale = Instance.new("UIScale")
	clockScale.Parent = clock

	local view = Instance.new("ViewportFrame")
	view.Name = "View"
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(150, 155, 170)
	view.LightColor = Color3.fromRGB(255, 248, 230)
	view.LightDirection = Vector3.new(-0.6, -1, 0.9) -- from the upper left, into the face
	view.ZIndex = 2
	view.Parent = clock
	local camera = Instance.new("Camera")
	camera.FieldOfView = cfg.CameraFov
	camera.Parent = view
	view.CurrentCamera = camera

	local clock3D, discParts, discRest, radius = nil, {}, {}, 1
	if clockTemplate then
		clock3D, discParts, discRest, radius = placeClock(clockTemplate, view)
	end
	camera.CFrame = DaySummaryController.cameraCFrame(cfg, radius)

	-- just above the clock's top edge (the panel covers what is below its centre); scaled with it
	local title = label(clock, "Headline", "title", 44)
	title.AnchorPoint = Vector2.new(0.5, 1)
	title.Position = UDim2.new(0.5, 0, 0.5, -CLOCK_WIDTH / 2 - 14) -- clear of the yellow marker
	title.Size = UDim2.new(2, 0, 0, TITLE_HEIGHT)
	title.TextColor3 = Palette.HazardYellow
	title.TextStrokeColor3 = Palette.Outline
	title.TextStrokeTransparency = 0
	title.ZIndex = 3

	local made = PanelKit.makeWindow({ GuiName = "DaySummaryPanel", Size = Vector2.new(PANEL_WIDTH, 200), Title = "Mission report", Fit = false })
	local window = made.Window
	made.Close:Destroy() -- nothing to close: the next morning ends the screen
	window.AnchorPoint = Vector2.new(0.5, 0)
	window.ZIndex = 6 -- over the clock's lower half
	window.Parent = root
	made.Gui:Destroy()
	local windowScale = Instance.new("UIScale")
	windowScale.Parent = window

	local list = Instance.new("Frame")
	list.Name = "Rows"
	list.Position = UDim2.fromOffset(12, PanelKit.TOP + 6)
	list.Size = UDim2.new(1, -24, 1, -(PanelKit.TOP + 18))
	list.BackgroundTransparency = 1
	list.Parent = window
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, ROW_GAP)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = list

	local rows: { [string]: Frame } = {}
	for i, kind in KINDS do
		local row = makeRow(list, kind)
		row.LayoutOrder = i
		rows[kind] = row
	end

	-- training: BACK TO LOBBY just under the panel (the day's end is the end of the training)
	local lobby = Instance.new("TextButton")
	lobby.Name = "Lobby"
	lobby.AnchorPoint = Vector2.new(0.5, 0)
	lobby.Position = UDim2.new(0.5, 0, 1, 14)
	lobby.Size = UDim2.fromOffset(240, 50)
	lobby.TextSize = 22
	lobby.Text = "Back to lobby"
	PanelKit.button(lobby)
	lobby.Modal = true -- frees the first-person mouse
	lobby.Visible = false
	lobby.ZIndex = 7
	lobby.Parent = window
	-- what pressing it did (lobbyResult), under the button
	local lobbyStatus = Instance.new("TextLabel")
	lobbyStatus.Name = "LobbyStatus"
	lobbyStatus.AnchorPoint = Vector2.new(0.5, 0)
	lobbyStatus.Position = UDim2.new(0.5, 0, 1, 72)
	lobbyStatus.Size = UDim2.new(1, 0, 0, 24)
	lobbyStatus.BackgroundTransparency = 1
	lobbyStatus.Font = Enum.Font.GothamBold
	lobbyStatus.TextSize = 18
	lobbyStatus.TextColor3 = Palette.PaperCream
	lobbyStatus.TextStrokeTransparency = 0.4
	lobbyStatus.Visible = false
	lobbyStatus.ZIndex = 7
	lobbyStatus.Parent = window

	local screen: Screen = {
		Gui = gui,
		Back = back,
		NightTiles = nightTiles,
		MorningTiles = morningTiles,
		Dim = dim,
		Shown = shown,
		Clock = clock,
		ClockScale = clockScale,
		View = view,
		Camera = camera,
		Clock3D = clock3D,
		DiscParts = discParts,
		DiscRest = discRest,
		Radius = radius,
		Headline = title,
		Window = window,
		WindowTitle = made.Title,
		WindowScale = windowScale,
		Rows = rows,
		Token = 0,
		Tweens = {},
		Loop = nil,
		Lobby = lobby,
		LobbyStatus = lobbyStatus,
		Stay = false,
	}
	DaySummaryController.applyBackdrop(screen, 0, 0)
	return screen
end

-- BACK TO LOBBY (training: when every row is shown), with the mouse arrow: the game hides it (first
-- person: the crosshair dot is the cursor) and Modal only frees the mouse. The cursor changes only when
-- the button does (hiding a hidden button, every morning in the real game, leaves it alone).
-- input: UserInputService (or a stand-in with MouseIconEnabled in tests).
function DaySummaryController.showLobby(screen: Screen, on: boolean, input: { MouseIconEnabled: boolean }?)
	if screen.Lobby.Visible == on then
		return
	end
	screen.Lobby.Visible = on
	screen.Lobby.Active = true
	screen.LobbyStatus.Visible = false
	local target: any = input or UserInputService
	target.MouseIconEnabled = on
end

-- What BACK TO LOBBY did (the server's TutorialEvent "LobbyResult", TutorialServer.lobbyResult), in a
-- line under the button. Leaving: the button rests until the teleport is done or fails.
local LOBBY_TEXTS = {
	Leaving = "Going back to the lobby...",
	Studio = "No teleports in Studio: back to the lobby works only in the live game",
	Failed = "Could not reach the lobby. Try again",
}
function DaySummaryController.lobbyResult(screen: Screen, result: string)
	local text = LOBBY_TEXTS[result]
	if text == nil then
		return
	end
	screen.LobbyStatus.Text = text
	screen.LobbyStatus.Visible = true
	screen.Lobby.Active = result ~= "Leaving"
end

local function setPips(pips: Instance, done: number, total: number)
	for _, child in pips:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local n = math.min(total, DaySummaryController.MAX_PIPS)
	local lit = if total <= DaySummaryController.MAX_PIPS then done else math.floor(done / total * n + 0.5)
	for i = 1, n do
		local on = i <= lit
		local pip = Instance.new("Frame")
		pip.Name = "Pip"
		pip.LayoutOrder = i
		pip.Size = UDim2.fromOffset(18, 18)
		pip.BackgroundColor3 = if on then Palette.HazardYellow else Palette.Screen
		pip.BorderSizePixel = 0
		pip:SetAttribute("Lit", on)
		corner(pip, UDim.new(0, 3))
		stroke(pip, 2)
		pip.Parent = pips
	end
end

local function find(row: Instance, name: string): any
	return row:FindFirstChild(name, true)
end

-- Puts the day into the rows. Returns the rows to show, in order; the others are hidden.
function DaySummaryController.fill(screen: Screen, view: DaySummary.View): { Frame }
	local cfg = Config.DaySummary
	local rows = screen.Rows
	screen.Headline.Text = DaySummary.titleText(view.Day)
	screen.WindowTitle.Text = if view.Day ~= nil
		then string.format("MISSION REPORT · CYCLE %d", view.Day)
		else "MISSION REPORT"

	find(rows.Mandatory, "Icon").Image = if view.MandatoryOk then cfg.CheckImage else cfg.CrossImage

	find(rows.Optional, "Value").Text = DaySummary.countText(view.OptionalDone, view.OptionalTotal)
	setPips(find(rows.Optional, "Pips"), view.OptionalDone, view.OptionalTotal)

	if view.Energy ~= nil and view.Quota ~= nil then
		find(rows.Quota, "Icon").Image = if view.QuotaOk then cfg.CheckImage else cfg.CrossImage
		local planKm, flownKm = DaySummary.quotaKm(view, Config.Flight)
		find(rows.Quota, "Detail").Text = DaySummary.quotaText(planKm, flownKm)
		local fill = find(rows.Quota, "Fill")
		fill.Size = UDim2.fromScale(DaySummary.quotaShare(flownKm, planKm), 1)
		fill.BackgroundColor3 = if view.QuotaOk then Palette.StatusGreen else Palette.AlarmRed
	end

	if view.Distance ~= nil then
		find(rows.Route, "Detail").Text = Flight.routeText(view.Distance, view.CycleDistance, Config.Flight) or ""
	end

	local mvp = view.Mvp
	if mvp ~= nil then
		find(rows.Mvp, "Face").Image = DaySummaryController.faceImage(mvp.UserId)
		find(rows.Mvp, "Value").Text = mvp.Name
		find(rows.Mvp, "Detail").Text = DaySummary.mvpPointsText(mvp.Points)
	end

	local e = view.Earnings
	local value = find(rows.Earnings, "Value")
	value.Text = DaySummary.signedMoney(e.Total)
	value.TextColor3 = if e.Total > 0 then Palette.StatusGreen elseif e.Total < 0 then Palette.AlarmRed else Palette.PaperCream
	find(rows.Earnings, "Detail").Text = DaySummary.breakdownText(e)

	local shown: { Frame } = {}
	local wanted: { [string]: boolean } = {}
	for _, kind in DaySummary.rows(view) do
		wanted[kind] = true
		table.insert(shown, rows[kind])
	end
	for kind, row in rows do
		row.Visible = wanted[kind] == true
	end
	local height = PanelKit.TOP + 18 + #shown * ROW_HEIGHT + math.max(0, #shown - 1) * ROW_GAP
	screen.Window.Size = UDim2.fromOffset(PANEL_WIDTH, height)
	return shown
end

-- How big the screen draws on this display: 1 on a 900 px high screen, smaller on phones.
local function displayScale(stackHeight: number): number
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else Config.DaySummary.DesignHeight
	return DaySummary.displayScale(height, stackHeight, Config.DaySummary)
end

-- Starts a tween and remembers it, so a newer play / hide can stop it.
local function tween(screen: Screen, object: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out)
	local tw = TweenService:Create(object, info, goal)
	table.insert(screen.Tweens, tw)
	tw:Play()
end

local function stopTweens(screen: Screen)
	for _, tw in screen.Tweens do
		tw:Cancel()
	end
	table.clear(screen.Tweens)
end

local function stopLoop(screen: Screen)
	local loop = screen.Loop
	if loop then
		loop:Disconnect()
		screen.Loop = nil
	end
end

-- Shows the whole screen for one evening. stay (training): it stays up after the rows and shows
-- BACK TO LOBBY instead of waiting for the next morning.
function DaySummaryController.play(screen: Screen, view: DaySummary.View, stay: boolean?)
	local cfg = Config.DaySummary
	screen.Token += 1
	local token = screen.Token
	local function current(): boolean
		return screen.Token == token
	end
	stopTweens(screen) -- an old fade-out must not hide the new evening
	stopLoop(screen)
	screen.Stay = stay == true
	DaySummaryController.showLobby(screen, false)

	local shown = DaySummaryController.fill(screen, view)
	local tl = DaySummary.timeline(#shown, cfg)
	-- the clock stays where it pops up, at full size; the panel will cover its lower half
	local spot = DaySummary.layout(CLOCK_WIDTH, screen.Window.Size.Y.Offset, TITLE_HEIGHT)
	local s = displayScale(TITLE_HEIGHT + CLOCK_WIDTH / 2 + screen.Window.Size.Y.Offset)

	-- start: black fading in, the clock popping up at night with the title above, the panel below
	-- the screen
	screen.Shown.Value = 0
	DaySummaryController.applyBackdrop(screen, 0, 0)
	screen.Clock.Position = UDim2.new(0.5, 0, 0.5, spot.ClockCenter * s)
	screen.ClockScale.Scale = s * 0.6
	DaySummaryController.setDisc(screen, 0)
	screen.Headline.TextTransparency = 1
	screen.Headline.TextStrokeTransparency = 1
	screen.Window.Position = UDim2.fromScale(0.5, 1.1)
	screen.WindowScale.Scale = s
	for _, row in shown do
		(row:FindFirstChild("Pop") :: UIScale).Scale = 0
	end
	screen.Gui.Enabled = true

	tween(screen, screen.Shown, cfg.ClockInSeconds, { Value = 1 })
	tween(screen, screen.ClockScale, cfg.ClockInSeconds, { Scale = s }, Enum.EasingStyle.Back)
	tween(screen, screen.Headline, cfg.ClockInSeconds, { TextTransparency = 0, TextStrokeTransparency = 0 })

	-- every frame while the screen is up: the disc turns (on time) and the background goes from
	-- night to morning with it
	local started = os.clock()
	screen.Loop = RunService.Heartbeat:Connect(function()
		local t = os.clock() - started
		DaySummaryController.setDisc(screen, DaySummary.discRotation(t, cfg)) -- 180 once the turn is over
		DaySummaryController.applyBackdrop(screen, screen.Shown.Value, DaySummary.morningShare(t, cfg))
	end)
	task.delay(tl.SpinEnd, function()
		if current() then
			PanelKit.play(screen.Window, "Click") -- the dial clicks into place
		end
	end)

	-- the panel slides up over the clock's lower half: its top edge stops at the clock's centre
	task.delay(tl.ClockEnd, function()
		if not current() then
			return
		end
		tween(screen, screen.Window, cfg.RowStepSeconds, { Position = UDim2.new(0.5, 0, 0.5, spot.PanelTop * s) }, Enum.EasingStyle.Back)
	end)

	for i, row in shown do
		task.delay(tl.RowAt[i], function()
			if not current() then
				return
			end
			tween(screen, row:FindFirstChild("Pop") :: UIScale, cfg.RowStepSeconds * 0.8, { Scale = 1 }, Enum.EasingStyle.Back)
			PanelKit.play(screen.Window, if i == #shown then "Done" else "Click")
		end)
	end

	if screen.Stay then
		-- training: no next morning; first the demo STATION BANKRUPT window (user, 2026-12-07), then
		-- the way out is BACK TO LOBBY
		task.delay(tl.End, function()
			if current() then
				BankruptController.demo(function()
					if current() then
						DaySummaryController.showLobby(screen, true)
					end
				end)
			end
		end)
		return
	end
	-- never stay black if DayStart got lost
	task.delay(tl.End + 5, function()
		if current() then
			DaySummaryController.hide(screen)
		end
	end)
end

local HIDE_SECONDS = 0.3 -- the clock shrinks away and the panel drops
local FADE_SECONDS = 0.5 -- then the black fades to the game

-- Ends the screen (the next morning, or the end-of-shift screen takes over): the clock shrinks, the
-- panel drops out of sight and the title fades, then the black fades away.
function DaySummaryController.hide(screen: Screen)
	screen.Token += 1
	local token = screen.Token
	screen.Stay = false
	DaySummaryController.showLobby(screen, false)
	if not screen.Gui.Enabled then
		return
	end
	stopTweens(screen)
	tween(screen, screen.ClockScale, HIDE_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	tween(screen, screen.Window, HIDE_SECONDS, { Position = UDim2.fromScale(0.5, 1.1) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(screen, screen.Headline, HIDE_SECONDS, { TextTransparency = 1, TextStrokeTransparency = 1 })
	task.delay(HIDE_SECONDS, function()
		if screen.Token == token then
			tween(screen, screen.Shown, FADE_SECONDS, { Value = 0 }) -- the black and the background fade together
		end
	end)
	task.delay(HIDE_SECONDS + FADE_SECONDS, function()
		if screen.Token == token then
			stopLoop(screen)
			screen.Gui.Enabled = false
		end
	end)
end

-- Preview for testing (Config.DaySummary.PreviewSeconds): only in Studio, only with a positive delay.
function DaySummaryController.shouldPreview(isStudio: boolean, seconds: any): boolean
	return isStudio and type(seconds) == "number" and seconds == seconds and seconds > 0
end

-- Sample numbers for the preview: every row shows, the player is the MVP.
function DaySummaryController.previewSummary(player: Player): { [string]: any }
	return {
		MandatoryDone = 2,
		MandatoryTotal = 2,
		OptionalDone = 2,
		OptionalTotal = 3,
		Energy = 41200,
		Quota = 44500,
		Earned = 412,
		Sales = 150,
		Fine = 66,
		Mvp = player.DisplayName,
		MvpUserId = player.UserId,
		MvpPoints = 11,
		Distance = 1000000, -- past the Moon this cycle
		CycleDistance = 700000,
		PlanDistance = 2680000, -- + the missing 3,300 MJ at the Moon's speed
	}
end

function DaySummaryController.start()
	local player = Players.LocalPlayer
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent
	local found = ReplicatedStorage:WaitForChild(Config.DaySummary.ClockModel, 10)
	local template: Model? = if found and found:IsA("Model") then found else nil
	if template == nil then
		warn("[DaySummary] no " .. Config.DaySummary.ClockModel .. " model in ReplicatedStorage, the end-of-cycle screen has no clock")
	end
	local screen = DaySummaryController.makeScreen(template)
	screen.Gui.Parent = player:WaitForChild("PlayerGui")

	local previewSeconds = Config.DaySummary.PreviewSeconds
	if DaySummaryController.shouldPreview(RunService:IsStudio(), previewSeconds) then
		local function preview()
			task.delay(previewSeconds, function()
				local day = ReplicatedStorage:FindFirstChild("DayState") and ReplicatedStorage.DayState:GetAttribute("Day")
				DaySummaryController.play(screen, DaySummary.view(day or 1, DaySummaryController.previewSummary(player)))
			end)
		end
		player.CharacterAdded:Connect(preview)
		if player.Character then
			preview()
		end
	end

	-- training: the day's end is the end of the training; BACK TO LOBBY asks the server to send us
	local training = GameMode.tutorial()
	if training then
		local tutorialEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TutorialEvent") :: RemoteEvent
		screen.Lobby.Activated:Connect(function()
			if not screen.Lobby.Active then
				return -- already on the way
			end
			PanelKit.play(screen.Window, "Click")
			DaySummaryController.lobbyResult(screen, "Leaving")
			tutorialEvent:FireServer("Lobby")
			task.delay(LOBBY_ANSWER_SECONDS, function()
				if screen.Lobby.Visible and not screen.Lobby.Active then
					DaySummaryController.lobbyResult(screen, "Failed") -- no answer, still here: try again
				end
			end)
		end)
		tutorialEvent.OnClientEvent:Connect(function(kind: any, result: any)
			if kind == "LobbyResult" and type(result) == "string" then
				DaySummaryController.lobbyResult(screen, result)
			end
		end)
	end

	dayEvent.OnClientEvent:Connect(function(kind: any, day: any, summary: any)
		if kind == "DayEnd" then
			local view = DaySummary.view(day, summary)
			if DaySummary.skipScreen(view) then
				DaySummaryController.hide(screen) -- bankrupt: no screen, no lullaby (the bail-out window comes)
			else
				DaySummaryController.play(screen, view, training)
			end
		elseif kind == "DayStart" or kind == "RoundOver" then
			DaySummaryController.hide(screen)
		end
	end)
end

return DaySummaryController
