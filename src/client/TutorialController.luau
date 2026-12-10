--!strict
-- The training shift on the client (rules: Shared.Tutorial, numbers: Config.Tutorial).
-- Only on a training server (Shared.GameMode). Shows the step from the player attribute
-- TutorialStep in a panel at the bottom; NEXT / SKIP TRAINING (only on steps that wait for NEXT:
-- elsewhere the first-person mouse stays locked) go to the server (TutorialEvent).
-- Glowing arrows on the floor lead to the player attribute TutorialTarget along the path the server
-- sends (TutorialEvent "Path", TutorialServer: no path found means no arrows, never a straight line
-- through walls; a path goes through closed doors).
-- The HUD tour (user, 2026-12-07; steps with Areas): the player stands still, the mouse is free, the
-- HUD parts with those TourArea attributes are lit up (a dark see-through layer over the rest of the
-- screen, a yellow frame round them; the math: Shared.TutorialTour) and a text window next to them
-- has BACK / NEXT. A step's Look outlines the map object to use, only while that step is on (the
-- visible model dressed over an invisible old part: lookAt).

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Tutorial = require(ReplicatedStorage.Shared.Tutorial)
local TutorialPath = require(ReplicatedStorage.Shared.TutorialPath)
local TutorialTour = require(ReplicatedStorage.Shared.TutorialTour)
local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)

local ARROW_COLOR = Color3.fromRGB(255, 210, 60)
local TOUR_TEXT_SIZE = 17
local TOUR_TOP = 44 -- the window's title line
local TOUR_BUTTONS = 44 -- the button row (with its gap above)
local TOUR_REDRAW = 0.1 -- seconds: the lit parts move (HUD animations, a resized window)

local TutorialController = {}
TutorialController.TOUR_TOP = TOUR_TOP
TutorialController.TOUR_BUTTONS = TOUR_BUTTONS

export type Ui = {
	Gui: ScreenGui,
	Panel: Frame,
	Step: TextLabel,
	Text: TextLabel,
	Next: TextButton,
	Skip: TextButton,
	-- phones only (Config.Tutorial.PhonePanel): the header is a button that folds the panel
	Phone: boolean,
	Toggle: TextButton?,
	Collapsed: boolean,
	Shown: number?, -- the step drawn last: a new one opens the folded panel again
}

export type Tour = {
	Gui: ScreenGui,
	Dims: { Frame }, -- the dark layer: up to 4 pieces round the hole
	Frame: Frame, -- the yellow frame round the lit part
	Window: Frame,
	Title: TextLabel,
	Page: TextLabel,
	Text: TextLabel,
	Back: TextButton,
	Next: TextButton, -- no SKIP TRAINING on the tour (user, 2026-12-07)
	Cfg: any, -- Config.Tutorial: TourDim, TourPadding, TourGap, TourWidth
}

local function button(parent: Instance, name: string, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = UDim2.fromOffset(150, 36)
	b.BackgroundColor3 = color
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = b
	b.Parent = parent
	return b
end

-- phone: the narrow panel of Config.Tutorial.PhonePanel (draw sets its height); nil = a computer.
function TutorialController.makeGui(phone: boolean?): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 15 -- above the HUD, under windows and black screens
	gui.Enabled = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 1)
	panel.Position = UDim2.new(0.5, 0, 0.97, 0)
	panel.Size = UDim2.fromOffset(640, 130)
	panel.BackgroundColor3 = Color3.fromRGB(20, 24, 30)
	panel.BackgroundTransparency = 0.15
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = ARROW_COLOR
	stroke.Thickness = 2
	stroke.Parent = panel

	local step = Instance.new("TextLabel")
	step.Name = "Step"
	step.Position = UDim2.fromOffset(16, 8)
	step.Size = UDim2.new(1, -32, 0, 20)
	step.BackgroundTransparency = 1
	step.Font = Enum.Font.GothamBold
	step.TextSize = 14
	step.TextColor3 = ARROW_COLOR
	step.TextXAlignment = Enum.TextXAlignment.Left
	step.Parent = panel

	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Position = UDim2.fromOffset(16, 30)
	text.Size = UDim2.new(1, -32, 0, 50)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.Gotham
	text.TextSize = 18
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextWrapped = true
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Parent = panel

	local nextButton = button(panel, "Next", "NEXT", Color3.fromRGB(40, 140, 70))
	nextButton.AnchorPoint = Vector2.new(1, 1)
	nextButton.Position = UDim2.new(1, -16, 1, -10)
	nextButton.Modal = true -- frees the first-person mouse while it is shown
	local skip = button(panel, "Skip", "SKIP TRAINING", Color3.fromRGB(70, 70, 80))
	skip.AnchorPoint = Vector2.new(0, 1)
	skip.Position = UDim2.new(0, 16, 1, -10)

	local toggle: TextButton? = nil
	if phone then
		-- between the joystick and the jump button, above the item slots; smaller text
		local cfg = Config.Tutorial.PhonePanel
		panel.Position = UDim2.new(0.5, 0, 1, -cfg.Bottom)
		panel.Size = UDim2.fromOffset(cfg.Width, 60)
		step.Position = UDim2.fromOffset(cfg.Padding, 6)
		step.Size = UDim2.new(1, -2 * cfg.Padding, 0, cfg.HeaderHeight)
		step.TextSize = cfg.HeaderSize
		text.Position = UDim2.fromOffset(cfg.Padding, 6 + cfg.HeaderHeight + 2)
		text.Size = UDim2.new(1, -2 * cfg.Padding, 0, 20)
		text.TextSize = cfg.TextSize
		for _, b in { nextButton, skip } do
			b.Size = UDim2.fromOffset(if b == skip then 130 else 100, cfg.ButtonHeight)
			b.TextSize = 13
		end
		nextButton.Position = UDim2.new(1, -cfg.Padding, 1, -cfg.Padding)
		skip.Position = UDim2.new(0, cfg.Padding, 1, -cfg.Padding)
		-- the header row is a button: a tap folds / opens the panel (TutorialController.start)
		local t = Instance.new("TextButton")
		t.Name = "Toggle"
		t.BackgroundTransparency = 1
		t.Text = ""
		t.Size = UDim2.new(1, 0, 0, 6 + cfg.HeaderHeight + 4)
		t.ZIndex = 2
		t.Parent = panel
		toggle = t
	end

	return {
		Gui = gui,
		Panel = panel,
		Step = step,
		Text = text,
		Next = nextButton,
		Skip = skip,
		Phone = phone == true,
		Toggle = toggle,
		Collapsed = false,
		Shown = nil,
	}
end

-- Folds (on) or opens the phone panel; draw shows it. A new step opens it again by itself.
function TutorialController.setCollapsed(ui: Ui, on: boolean)
	ui.Collapsed = on and ui.Phone
end

-- The phone panel's look for a step: header (with ▼ / ▲), the text or nothing when folded, the
-- buttons only on a NEXT step that is open, the height to fit.
local function layoutPhone(ui: Ui, step: Tutorial.Step, index: number, total: number, waits: boolean)
	local cfg = Config.Tutorial.PhonePanel
	-- ▲ folded (tap: opens upward), ▼ open; GothamBold draws both (it has no ▾ / ▸)
	ui.Step.Text = Tutorial.progressText(index, total) .. (if ui.Collapsed then "  ▲" else "  ▼")
	local top = 6 + cfg.HeaderHeight
	if ui.Collapsed then
		ui.Text.Visible = false
		ui.Next.Visible = false
		ui.Skip.Visible = false
		ui.Panel.Size = UDim2.fromOffset(cfg.Width, top + 6)
		return
	end
	local textHeight = TextService:GetTextSize(step.Text, cfg.TextSize, Enum.Font.Gotham, Vector2.new(cfg.Width - 2 * cfg.Padding, 1000)).Y
	ui.Text.Visible = true
	ui.Text.Size = UDim2.new(1, -2 * cfg.Padding, 0, textHeight + 2)
	local height = top + 2 + textHeight + 2 + cfg.Padding
	if waits then
		height += cfg.ButtonHeight + cfg.Padding
	end
	ui.Panel.Size = UDim2.fromOffset(cfg.Width, height)
end

-- Shows step `index` (nil or past the end hides the panel; a tour step has its own window).
-- windowOpen: a game window is up (GameWindow): the panel hides so it does not cover its lower part
-- (user, 2026-12-07) and comes back when it closes.
function TutorialController.draw(ui: Ui, steps: { Tutorial.Step }, index: number?, windowOpen: boolean?)
	local step = if index then steps[index] else nil
	if step == nil or Tutorial.isTour(step) or windowOpen then
		ui.Gui.Enabled = false
		return
	end
	if index ~= ui.Shown then
		ui.Shown = index
		ui.Collapsed = false -- a new step: open, so its instructions are seen
	end
	ui.Step.Text = Tutorial.progressText(index :: number, #steps)
	ui.Text.Text = step.Text
	local waits = Tutorial.waitsForNext(step)
	ui.Next.Visible = waits
	ui.Skip.Visible = waits
	if ui.Phone then
		layoutPhone(ui, step, index :: number, #steps, waits)
	end
	ui.Gui.Enabled = true
end

-- The HUD tour: hidden until drawTour. Over the HUD and the training panel; in whole-screen pixels.
function TutorialController.makeTour(cfg: any): Tour
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialTourGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30 -- over the HUD (10), the inventory (15) and the training panel (15)
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false

	local dims = {}
	for i = 1, 4 do
		local dim = Instance.new("Frame")
		dim.Name = "Dim" .. i
		dim.BackgroundColor3 = PanelKit.Palette.Outline
		dim.BackgroundTransparency = cfg.TourDim
		dim.BorderSizePixel = 0
		dim.Visible = false
		dim.Parent = gui
		table.insert(dims, dim)
	end

	local frame = Instance.new("Frame")
	frame.Name = "Frame"
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = gui
	local frameCorner = Instance.new("UICorner")
	frameCorner.CornerRadius = UDim.new(0, 8)
	frameCorner.Parent = frame
	local frameStroke = Instance.new("UIStroke")
	frameStroke.Color = ARROW_COLOR
	frameStroke.Thickness = 3
	frameStroke.Parent = frame

	local window = Instance.new("Frame")
	window.Name = "Window"
	window.Size = UDim2.fromOffset(cfg.TourWidth, 200)
	window.BackgroundColor3 = Color3.fromRGB(20, 24, 30)
	window.BackgroundTransparency = 0.05
	window.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = window
	local stroke = Instance.new("UIStroke")
	stroke.Color = ARROW_COLOR
	stroke.Thickness = 2
	stroke.Parent = window

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -90, 0, 26)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 20
	title.TextColor3 = ARROW_COLOR
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = window

	local page = Instance.new("TextLabel")
	page.Name = "Page"
	page.AnchorPoint = Vector2.new(1, 0)
	page.Position = UDim2.new(1, -16, 0, 12)
	page.Size = UDim2.fromOffset(60, 22)
	page.BackgroundTransparency = 1
	page.Font = Enum.Font.GothamBold
	page.TextSize = 14
	page.TextColor3 = Color3.fromRGB(170, 175, 185)
	page.TextXAlignment = Enum.TextXAlignment.Right
	page.Parent = window

	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Position = UDim2.fromOffset(16, TOUR_TOP)
	text.Size = UDim2.new(1, -32, 0, 80)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.Gotham
	text.TextSize = TOUR_TEXT_SIZE
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextWrapped = true
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Parent = window

	local function tourButton(name: string, label: string, kind: string?, width: number): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = UDim2.fromOffset(width, 34)
		b.TextSize = 16
		b.Text = label
		PanelKit.button(b, kind)
		b.Parent = window
		return b
	end
	local nextButton = tourButton("Next", "Next", nil, 96)
	nextButton.AnchorPoint = Vector2.new(1, 1)
	nextButton.Position = UDim2.new(1, -16, 1, -10)
	nextButton.Modal = true -- frees the first-person mouse while the tour is up
	local back = tourButton("Back", "Back", "dim", 80)
	back.AnchorPoint = Vector2.new(1, 1)
	back.Position = UDim2.new(1, -120, 1, -10)

	return {
		Gui = gui,
		Dims = dims,
		Frame = frame,
		Window = window,
		Title = title,
		Page = page,
		Text = text,
		Back = back,
		Next = nextButton,
		Cfg = cfg,
	}
end

-- Draws a tour step: the dark layer round `hole` (nil = the whole screen dark), the yellow frame on
-- it and the text window beside it. page / pages: the step's number in the tour (BACK from page 2).
function TutorialController.drawTour(tour: Tour, screen: Vector2, hole: TutorialTour.Rect?, step: Tutorial.Step, page: number, pages: number)
	local cfg = tour.Cfg
	local rects = TutorialTour.dimRects(screen, hole)
	for i, dim in tour.Dims do
		local r = rects[i]
		dim.Visible = r ~= nil
		if r then
			dim.Position = UDim2.fromOffset(r.X, r.Y)
			dim.Size = UDim2.fromOffset(r.W, r.H)
		end
	end
	tour.Frame.Visible = hole ~= nil
	if hole then
		tour.Frame.Position = UDim2.fromOffset(hole.X, hole.Y)
		tour.Frame.Size = UDim2.fromOffset(hole.W, hole.H)
	end

	tour.Title.Text = step.Title or ""
	tour.Text.Text = step.Text
	tour.Page.Text = string.format("%d/%d", page, pages)
	tour.Back.Visible = page > 1

	-- a page that is its title alone (user, 2026-12-09): no text line, the buttons right under the title
	local width = cfg.TourWidth
	local hasText = step.Text ~= ""
	local textBlock = 0
	if hasText then
		local textHeight = TextService:GetTextSize(step.Text, TOUR_TEXT_SIZE, Enum.Font.Gotham, Vector2.new(width - 32, 1000)).Y
		textBlock = textHeight + 4
	end
	tour.Text.Visible = hasText
	tour.Text.Size = UDim2.new(1, -32, 0, textBlock)
	local box = Vector2.new(width, TOUR_TOP + textBlock + TOUR_BUTTONS + 8)
	local at = TutorialTour.calloutPosition(screen, hole, box, cfg.TourGap)
	tour.Window.Size = UDim2.fromOffset(box.X, box.Y)
	tour.Window.Position = UDim2.fromOffset(at.X, at.Y)
	tour.Gui.Enabled = true
end

function TutorialController.hideTour(tour: Tour)
	tour.Gui.Enabled = false
end

-- The visible HUD parts under `root` whose TourArea attribute is one of `names`.
function TutorialController.findAreas(root: Instance, names: { string }): { GuiObject }
	local wanted = {}
	for _, name in names do
		wanted[name] = true
	end
	local found = {}
	if next(wanted) == nil then
		return found
	end
	for _, d in root:GetDescendants() do
		if d:IsA("GuiObject") and wanted[d:GetAttribute("TourArea")] and d.Visible then
			local gui = d:FindFirstAncestorOfClass("ScreenGui")
			if gui == nil or gui.Enabled then
				table.insert(found, d)
			end
		end
	end
	return found
end

-- Whether the tutorial needs the mouse arrow: one of its buttons is up (the tour window, or NEXT on
-- the bottom panel). The game hides the arrow (first person: the crosshair dot is the cursor) and
-- Modal only frees the mouse, so the arrow has to be turned on by hand.
function TutorialController.cursorWanted(ui: Ui, tour: Tour): boolean
	return tour.Gui.Enabled or (ui.Gui.Enabled and ui.Next.Visible)
end

-- The player stands still during the HUD tour: the move and jump keys are swallowed (as at the CCTV
-- desk, ControlRoomController). The mouse still looks around.
TutorialController.FREEZE_ACTION = "TutorialTourFreeze"
local FREEZE_KEYS = {
	Enum.PlayerActions.CharacterForward,
	Enum.PlayerActions.CharacterBackward,
	Enum.PlayerActions.CharacterLeft,
	Enum.PlayerActions.CharacterRight,
	Enum.PlayerActions.CharacterJump,
	Enum.KeyCode.Thumbstick1,
}
-- `cas`: ContextActionService (the tests pass a fake one: the real one works only on a client)
function TutorialController.setFrozen(on: boolean, cas: any?)
	local service: any = cas or ContextActionService
	if on then
		service:BindActionAtPriority(TutorialController.FREEZE_ACTION, function()
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value, table.unpack(FREEZE_KEYS))
	else
		service:UnbindAction(TutorialController.FREEZE_ACTION)
	end
end

-- What to add to a part's AbsolutePosition to get whole-screen pixels (the tour gui ignores the inset).
-- AbsolutePosition counts from under the top bar in every ScreenGui, even one with IgnoreGuiInset
-- (Studio: the timer drawn at Y=12 reports Y=-46 with a 58 px inset), so it is always `inset`.
function TutorialController.screenOffset(_object: GuiObject, inset: Vector2): Vector2
	return inset
end

-- The world-axis box (min, max) round a box at `cf` of `size`.
local function worldBox(cf: CFrame, size: Vector3): (Vector3, Vector3)
	local half = size / 2
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local corner = cf * Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)
				low, high = low:Min(corner), high:Max(corner)
			end
		end
	end
	return low, high
end

local function volume(low: Vector3, high: Vector3): number
	local d = high - low
	if d.X <= 0 or d.Y <= 0 or d.Z <= 0 then
		return 0
	end
	return d.X * d.Y * d.Z
end

local DRESS_SHARE = 0.5 -- a model counts as dressed over a part when it fills at least half of it

-- What to outline for a map object. A visible part or a model: itself. Most map objects are an
-- invisible old part with the visible model dressed over it (`props`: Decor.PropModels, no link back,
-- CanQuery off): the model that shares the most space with the part (its share of the part plus the
-- part's share of it, so a small lamp touching a desk loses to the desk). None: the part.
function TutorialController.lookAt(object: Instance, props: Instance?): Instance
	if not object:IsA("BasePart") or object.Transparency < 1 or props == nil then
		return object
	end
	local low, high = worldBox(object.CFrame, object.Size)
	local partVolume = math.max(volume(low, high), 1e-6)
	local best: Instance = object
	local bestScore = 0
	for _, candidate in props:GetChildren() do
		if candidate:IsA("Model") then
			local cf, size = candidate:GetBoundingBox()
			local mLow, mHigh = worldBox(cf, size)
			local shared = volume(low:Max(mLow), high:Min(mHigh))
			local ofPart = shared / partVolume
			if ofPart >= DRESS_SHARE then
				local score = ofPart + shared / math.max(volume(mLow, mHigh), 1e-6)
				if score > bestScore then
					best, bestScore = candidate, score
				end
			end
		end
	end
	return best
end

-- The object one look names: a map path from `base` (through lookAt with `props`), or a "Tag:<name>"
-- object found by `tagged` (nil without it). nil: not there.
local function lookObject(look: string, base: Instance?, props: Instance?, tagged: ((string) -> Instance?)?): Instance?
	local tag = Tutorial.lookTag(look)
	if tag then
		return if tagged then tagged(tag) else nil
	end
	if base == nil then
		return nil
	end
	local part: Instance? = base
	for name in string.gmatch(look, "[^%.]+") do
		part = part and part:FindFirstChild(name)
	end
	return if part then TutorialController.lookAt(part, props) else nil
end

-- Outlines the objects `paths` names (one path or a list, see lookObject) with Highlights kept in
-- `holder`: ones already outlined stay, the rest go. nil or nothing found removes them all. Returns
-- the first one's Highlight.
function TutorialController.setLook(
	holder: Instance,
	base: Instance?,
	paths: (string | { string })?,
	props: Instance?,
	tagged: ((string) -> Instance?)?
): Highlight?
	local list: { string } = if type(paths) == "string" then { paths } elseif type(paths) == "table" then paths else {}
	local targets: { Instance } = {}
	for _, look in list do
		local object = lookObject(look, base, props, tagged)
		if object and not table.find(targets, object) then
			table.insert(targets, object)
		end
	end
	local kept: { [Instance]: Highlight } = {}
	for _, child in holder:GetChildren() do
		local adornee = if child:IsA("Highlight") then child.Adornee else nil
		if adornee and table.find(targets, adornee) and kept[adornee] == nil then
			kept[adornee] = child :: Highlight
		else
			child:Destroy()
		end
	end
	local first: Highlight? = nil
	for _, target in targets do
		local h = kept[target]
		if h == nil then
			h = Instance.new("Highlight")
			h.Name = "TutorialLook"
			h.Adornee = target
			h.FillColor = ARROW_COLOR
			h.FillTransparency = 0.75
			h.OutlineColor = ARROW_COLOR
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop -- seen from across the room
			h.Parent = holder
		end
		first = first or h
	end
	return first
end

-- One glowing arrow per CFrame in `folder` (parts are reused; extra ones removed).
function TutorialController.drawArrows(folder: Instance, spots: { CFrame })
	local arrows = folder:GetChildren()
	for i, cf in spots do
		local arrow = arrows[i] :: BasePart?
		if arrow == nil then
			-- a see-through tile with a glowing ▲ on top, pointing the way the tile looks (-Z)
			local tile = Instance.new("Part")
			tile.Name = "Arrow"
			tile.Size = Vector3.new(1.6, 0.05, 1.6)
			tile.Material = Enum.Material.Neon
			tile.Transparency = 1
			tile.Anchored = true
			tile.CanCollide = false
			tile.CanQuery = false
			tile.CanTouch = false
			tile.CastShadow = false
			local surface = Instance.new("SurfaceGui")
			surface.Face = Enum.NormalId.Top
			surface.LightInfluence = 0
			surface.Brightness = 2
			surface.CanvasSize = Vector2.new(100, 100)
			surface.Parent = tile
			local glyph = Instance.new("TextLabel")
			glyph.Size = UDim2.fromScale(1, 1)
			glyph.BackgroundTransparency = 1
			glyph.Text = "▲"
			glyph.Rotation = 90 -- on a Top face the GUI's up is 90° left of the tile's look (-Z)
			glyph.TextScaled = true
			glyph.TextColor3 = ARROW_COLOR
			glyph.Font = Enum.Font.GothamBold
			glyph.Parent = surface
			tile.Parent = folder
			arrow = tile
		end
		(arrow :: BasePart).CFrame = cf
	end
	for i = #spots + 1, #arrows do
		arrows[i]:Destroy()
	end
end

function TutorialController.start()
	if not GameMode.tutorial() then
		return
	end
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TutorialEvent") :: RemoteEvent
	local cfg = Config.Tutorial
	local steps = cfg.Steps :: { Tutorial.Step }

	local ui = TutorialController.makeGui(GameWindow.onPhone())
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	if ui.Toggle then
		ui.Toggle.Activated:Connect(function()
			TutorialController.setCollapsed(ui, not ui.Collapsed)
			local index = player:GetAttribute("TutorialStep")
			TutorialController.draw(ui, steps, if type(index) == "number" then index else nil, GameWindow.anyOpen(player:WaitForChild("PlayerGui")))
		end)
	end
	ui.Next.Activated:Connect(function()
		remote:FireServer("Next")
	end)
	ui.Skip.Activated:Connect(function()
		remote:FireServer("Skip")
	end)

	-- the HUD tour: its own window, the player stands still (the mouse is free: NEXT is Modal)
	local playerGui = player:WaitForChild("PlayerGui")
	local tour = TutorialController.makeTour(cfg)
	tour.Gui.Parent = playerGui
	tour.Next.Activated:Connect(function()
		remote:FireServer("Next")
	end)
	tour.Back.Activated:Connect(function()
		remote:FireServer("Back")
	end)
	local frozen = false
	local function freeze(on: boolean)
		if frozen ~= on then
			frozen = on
			TutorialController.setFrozen(on)
		end
	end

	-- the step's Look: a map part outlined in the world (only on this client)
	local base = workspace:WaitForChild("Ship", 10)
	local lookHolder = Instance.new("Folder")
	lookHolder.Name = "TutorialLook"
	lookHolder.Parent = workspace.CurrentCamera
	local decor = base and base:FindFirstChild("Decor")
	local props = decor and decor:FindFirstChild("PropModels")
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	-- a "Tag:" look: the tagged object on the map (the box of trash the server makes for its step)
	local function tagged(tag: string): Instance?
		for _, object in CollectionService:GetTagged(tag) do
			if object:IsDescendantOf(workspace) then
				return object
			end
		end
		return nil
	end
	-- a number per tagged object seen (a new box with the same tag is a new outline)
	local objectIds: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
	local nextObjectId = 0
	local function idOf(object: Instance): number
		if objectIds[object] == nil then
			nextObjectId += 1
			objectIds[object] = nextObjectId
		end
		return objectIds[object]
	end
	local shownLook: string? = nil
	-- the step's Look on the map (an incident one, like the tripped breaker, is found like a Target; a
	-- tagged one may appear a moment after the step starts); redrawn only when what it names changes
	-- (lookAt goes through every dressed model)
	local function syncLook(step: Tutorial.Step?)
		local paths, keys = {}, {}
		for _, look in Tutorial.lookPaths(step) do
			local tag = Tutorial.lookTag(look)
			local path = if tag then look else Tutorial.targetPath({ Target = look } :: any, facility:GetAttributes(), Config.Minimap.Incidents)
			if path then
				table.insert(paths, path)
				local object = if tag then tagged(tag) else nil
				table.insert(keys, path .. (if object then "#" .. idOf(object) else ""))
			end
		end
		local key = if #keys > 0 then table.concat(keys, "|") else nil
		if key ~= shownLook or (key ~= nil and lookHolder:FindFirstChildOfClass("Highlight") == nil) then
			shownLook = key
			TutorialController.setLook(lookHolder, base, paths, props, tagged)
		end
	end

	local function currentStep(): (number?, Tutorial.Step?)
		local index = player:GetAttribute("TutorialStep")
		if type(index) ~= "number" then
			return nil, nil
		end
		return index, steps[index]
	end

	-- lights up the step's HUD parts where they are right now
	local function drawTourStep(index: number, step: Tutorial.Step)
		local camera = workspace.CurrentCamera
		local screen = if camera then camera.ViewportSize else Vector2.new(1280, 720)
		local inset = GuiService:GetGuiInset()
		local rects = {}
		for _, area in TutorialController.findAreas(playerGui, step.Areas or {}) do
			local at = area.AbsolutePosition + TutorialController.screenOffset(area, inset)
			table.insert(rects, { X = at.X, Y = at.Y, W = area.AbsoluteSize.X, H = area.AbsoluteSize.Y })
		end
		local around = TutorialTour.union(rects)
		local hole = if around then TutorialTour.grow(around, cfg.TourPadding, screen) else nil
		local page, pages = Tutorial.tourPage(index, steps)
		TutorialController.drawTour(tour, screen, hole, step, page or 1, pages)
	end

	-- the mouse arrow while a tutorial button is up; hidden again only if the tutorial showed it
	local showingCursor = false
	local function syncCursor()
		if TutorialController.cursorWanted(ui, tour) then
			showingCursor = true
			UserInputService.MouseIconEnabled = true
		elseif showingCursor then
			showingCursor = false
			-- a game window that just opened owns the arrow now (the panel hid for it): leave it on
			if not GameWindow.anyOpen(playerGui) then
				UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
			end
		end
	end

	local function refresh()
		local index, step = currentStep()
		TutorialController.draw(ui, steps, index, GameWindow.anyOpen(playerGui))
		if index and step and Tutorial.isTour(step) then
			freeze(true)
			drawTourStep(index, step)
		else
			freeze(false)
			TutorialController.hideTour(tour)
		end
		syncLook(step)
		syncCursor()
	end
	player:GetAttributeChangedSignal("TutorialStep"):Connect(refresh)
	refresh()
	-- the lit parts move (the task panel slides in on a new day, a resized window): follow them.
	-- The cursor again too: a game window that closes hides it.
	task.spawn(function()
		while true do
			task.wait(TOUR_REDRAW)
			local index, step = currentStep()
			if index and step and Tutorial.isTour(step) then
				drawTourStep(index, step)
			end
			-- a game window opened or closed: hide the panel under it, bring it back after
			TutorialController.draw(ui, steps, index, GameWindow.anyOpen(playerGui))
			syncLook(step) -- the breaker that trips a moment after the blackout step starts
			syncCursor()
		end
	end)

	-- the arrows live on this client only (in the camera: never replicated, never saved). The path comes
	-- from the server (TutorialEvent "Path": only there paths go through the doors); {} = no arrows.
	local folder = Instance.new("Folder")
	folder.Name = "TutorialArrows"
	folder.Parent = workspace.CurrentCamera
	local overlap = OverlapParams.new() -- an arrow inside a wall: not drawn
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	local function insideWall(position: Vector3): boolean
		for _, part in workspace:GetPartBoundsInRadius(position + Vector3.new(0, 1.5, 0), 0.5, overlap) do
			-- a closed door's leaf is not a wall: the path goes through it (the player opens it)
			if part.CanCollide and part:FindFirstChildOfClass("PathfindingModifier") == nil then
				return true
			end
		end
		return false
	end
	remote.OnClientEvent:Connect(function(action: any, points: any)
		if action ~= "Path" then
			return
		end
		local clean = {}
		if type(points) == "table" then
			for _, p in points do
				if typeof(p) == "Vector3" then
					table.insert(clean, p)
				end
			end
		end
		local skip: { Instance } = { folder }
		if player.Character then
			table.insert(skip, player.Character)
		end
		overlap.FilterDescendantsInstances = skip
		local arrows = TutorialPath.arrowCFrames(clean, cfg.ArrowSpacing, cfg.ArrowLift, cfg.MaxArrows)
		TutorialController.drawArrows(folder, TutorialPath.dropBlocked(arrows, insideWall))
	end)
	-- the training is over (or no target): no arrows, even if a last path is on its way
	player:GetAttributeChangedSignal("TutorialTarget"):Connect(function()
		if player:GetAttribute("TutorialTarget") == nil then
			TutorialController.drawArrows(folder, {})
		end
	end)
end

return TutorialController
