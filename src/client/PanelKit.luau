--!strict
-- The shared "station panel" look of the mini game windows: a graphite body with a thick dark outline,
-- a title plate with an equipment tag and a hazard stripe, a red stop button to close, inset screens,
-- yellow buttons, a status LED, a green stamp for a win and a red flash + shake for a mistake.
-- Only looks: every window keeps its own rules, input and server messages. Colors: Shared.Palette,
-- timings and sounds: Config.PanelUi.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Palette = require(ReplicatedStorage.Shared.Palette)
local GameWindow = require(script.Parent.GameWindow)

local PanelKit = {}

PanelKit.Palette = Palette
PanelKit.FONT_TITLE = Font.fromName("Sarpanch", Enum.FontWeight.Bold)
PanelKit.FONT_BODY = Font.fromName("Nunito", Enum.FontWeight.Bold)
PanelKit.FONT_NUM = Font.fromName("RobotoMono", Enum.FontWeight.Bold)

local PLATE = 46 -- title plate height
local STRIPE = 6 -- hazard stripe under it
local STRIPE_CELL = 16
local WINDOW_DISPLAY_ORDER = 12 -- over the HUD (10) and the alarm plates (Config.AlertPlates)
PanelKit.TOP = PLATE + STRIPE + 8 -- where a window's content can start (pixels from its top)

export type State = "play" | "done" | "error"
export type Window = {
	Gui: ScreenGui,
	Window: Frame,
	Title: TextLabel,
	Tag: TextLabel?,
	Close: TextButton,
}

local function corner(parent: Instance, radius: UDim)
	local c = parent:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

-- One outline stroke per object (styling twice does not stack strokes).
local function outline(parent: Instance, thickness: number, color: Color3?): UIStroke
	local s = parent:FindFirstChild("Outline")
	local stroke: UIStroke = if s and s:IsA("UIStroke") then s else Instance.new("UIStroke")
	stroke.Name = "Outline"
	stroke.Color = color or Palette.Outline
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function sound(parent: Instance, name: string, id: string, speed: number?)
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.Volume = Config.PanelUi.Volume
	s.PlaybackSpeed = speed or 1
	s.Parent = parent
end

-- Plays one of the window's sounds ("Click", "Done", "Error") if it has them.
function PanelKit.play(window: Instance, name: string)
	local folder = window:FindFirstChild("Sounds")
	local s = folder and folder:FindFirstChild(name)
	if s and s:IsA("Sound") then
		s:Play()
	end
end

-- Font and color for a text by its role: "title" (Sarpanch), "num" (readouts, Roboto Mono),
-- "body" (Nunito, cream) or "hint" (Nunito, muted).
function PanelKit.text(label: TextLabel | TextButton, role: string)
	if role == "title" then
		label.FontFace = PanelKit.FONT_TITLE
		label.TextColor3 = Palette.PaperCream
	elseif role == "num" then
		label.FontFace = PanelKit.FONT_NUM
		label.TextColor3 = Palette.PaperCream
	elseif role == "hint" then
		label.FontFace = PanelKit.FONT_BODY
		label.TextColor3 = Palette.Muted
	else
		label.FontFace = PanelKit.FONT_BODY
		label.TextColor3 = Palette.PaperCream
	end
end

-- A yellow push button with a dark outline ("dim" = panel gray, for marks that light up on their own).
-- Text goes to capitals in the title face.
function PanelKit.button(b: TextButton, kind: string?)
	local dim = kind == "dim"
	b.BackgroundColor3 = if dim then Palette.PanelDark else Palette.HazardYellow
	b.TextColor3 = if dim then Palette.PaperCream else Palette.Outline
	b.FontFace = PanelKit.FONT_TITLE
	b.Text = string.upper(b.Text)
	b.AutoButtonColor = not dim
	b.BorderSizePixel = 0
	corner(b, UDim.new(0, 5))
	outline(b, 3)
end

-- An inset screen: dark glass with an outline (tracks, dials, the play area).
function PanelKit.screen(f: GuiObject)
	f.BackgroundColor3 = Palette.Screen
	f.BackgroundTransparency = 0
	f.BorderSizePixel = 0
	corner(f, UDim.new(0, 4))
	outline(f, 3)
end

local function rivet(parent: Instance, x: UDim, y: number)
	local r = Instance.new("Frame")
	r.Name = "Rivet"
	r.AnchorPoint = Vector2.new(0.5, 0.5)
	r.Position = UDim2.new(x, UDim.new(0, y))
	r.Size = UDim2.fromOffset(8, 8)
	r.BackgroundColor3 = Palette.SteelGray
	r.BorderSizePixel = 0
	r.ZIndex = 3
	corner(r, UDim.new(0.5, 0))
	outline(r, 2)
	r.Parent = parent
end

-- The yellow / dark diagonal band under the title plate: cells whose color steps half way along a
-- turned gradient, so the edges lean like hazard tape.
local function hazardStripe(window: Frame, width: number)
	local band = Instance.new("Frame")
	band.Name = "HazardStripe"
	band.Position = UDim2.fromOffset(0, PLATE)
	band.Size = UDim2.new(1, 0, 0, STRIPE)
	band.BackgroundColor3 = Palette.Outline
	band.BorderSizePixel = 0
	band.ClipsDescendants = true
	band.ZIndex = 2
	band.Parent = window
	local gradient = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Palette.HazardYellow),
		ColorSequenceKeypoint.new(0.499, Palette.HazardYellow),
		ColorSequenceKeypoint.new(0.5, Palette.Outline),
		ColorSequenceKeypoint.new(1, Palette.Outline),
	})
	for i = 0, math.ceil(width / STRIPE_CELL) do
		local cell = Instance.new("Frame")
		cell.Name = "Cell"
		cell.Position = UDim2.fromOffset(i * STRIPE_CELL, 0)
		cell.Size = UDim2.new(0, STRIPE_CELL, 1, 0)
		cell.BackgroundColor3 = Palette.PaperCream -- the gradient paints over it
		cell.BorderSizePixel = 0
		cell.ZIndex = 2
		local g = Instance.new("UIGradient")
		g.Color = gradient
		g.Rotation = 35
		g.Parent = cell
		cell.Parent = band
	end
end

-- Builds a hidden mini game window. opts: GuiName, Size (Vector2), Title, Tag? (equipment plate),
-- Position? (UDim2, centre by default), DisplayOrder?, Fit? (false: no FitScale, for a window that
-- scales itself; by default it shrinks to fit a small screen), Phone? (true / false: the phone
-- layout or not, see GameWindow.fitToScreen; by default this device decides). The content goes
-- below PanelKit.TOP.
-- The close button is Modal: while the window is shown it frees the mouse, which is otherwise locked
-- to the middle in first person.
function PanelKit.makeWindow(opts: { [string]: any }): Window
	local gui = Instance.new("ScreenGui")
	gui.Name = opts.GuiName
	gui.ResetOnSpawn = false
	gui.Enabled = false
	-- over the HUD (10) and the alarm plates under the day timer (Config.AlertPlates)
	gui.DisplayOrder = opts.DisplayOrder or WINDOW_DISPLAY_ORDER
	GameWindow.mark(gui) -- the training panel hides while it is open, the power window closes

	local size: Vector2 = opts.Size
	local window = Instance.new("Frame")
	window.Name = "Window"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	local phone = if opts.Phone == nil then GameWindow.onPhone() else opts.Phone == true
	-- a phone has no room to spare: in the middle, whatever Position asks (user, 2026-12-08: the
	-- valve window's bottom was off the screen)
	window.Position = if phone then UDim2.fromScale(0.5, 0.5) else opts.Position or UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromOffset(size.X, size.Y)
	window.BackgroundColor3 = Palette.Graphite
	window.BorderSizePixel = 0
	window.Active = true
	corner(window, UDim.new(0, 6))
	outline(window, 4)
	window.Parent = gui
	if opts.Fit ~= false then -- Fit = false: the window scales itself (one UIScale per object)
		GameWindow.fitToScreen(gui, window, Config.PanelUi.FitMargin, nil, Config.PanelUi.MaxScreenShare, phone) -- small screens fit, phones get bigger text
	end

	local plate = Instance.new("Frame")
	plate.Name = "TitlePlate"
	plate.Size = UDim2.new(1, 0, 0, PLATE)
	plate.BackgroundColor3 = Palette.PanelDark
	plate.BorderSizePixel = 0
	corner(plate, UDim.new(0, 6))
	plate.Parent = window
	hazardStripe(window, size.X)
	rivet(window, UDim.new(0, 9), PanelKit.TOP)
	rivet(window, UDim.new(1, -9), PanelKit.TOP)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.new(1, -8, 0, PLATE / 2)
	close.Size = UDim2.fromOffset(34, 34)
	close.BackgroundColor3 = Palette.AlarmRed
	close.Text = "X"
	close.TextSize = 16
	close.FontFace = PanelKit.FONT_TITLE
	close.TextColor3 = Palette.PaperCream
	close.Modal = true -- frees the mouse in first person while the window is shown
	corner(close, UDim.new(0.5, 0))
	outline(close, 3)
	local shine = Instance.new("UIGradient") -- the mushroom button's highlight
	shine.Color = ColorSequence.new(Color3.fromHex("FF8A80"), Color3.fromHex("A82A26"))
	shine.Rotation = 60
	shine.Parent = close
	close.Parent = window

	local tag: TextLabel? = nil
	local tagWidth = 0
	if type(opts.Tag) == "string" and opts.Tag ~= "" then
		local t = Instance.new("TextLabel")
		t.Name = "Tag"
		t.AnchorPoint = Vector2.new(1, 0.5)
		t.Position = UDim2.new(1, -52, 0, PLATE / 2)
		t.AutomaticSize = Enum.AutomaticSize.X
		t.Size = UDim2.fromOffset(0, 20)
		t.BackgroundColor3 = Palette.SteelGray
		t.BorderSizePixel = 0
		t.FontFace = PanelKit.FONT_NUM
		t.TextSize = 12
		t.TextColor3 = Palette.Outline
		t.Text = opts.Tag
		corner(t, UDim.new(0, 3))
		outline(t, 2)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 6)
		pad.PaddingRight = UDim.new(0, 6)
		pad.Parent = t
		t.Parent = window
		tag = t
		tagWidth = 12 + #opts.Tag * 8
	end

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromOffset(16, 0)
	title.Size = UDim2.new(1, -(16 + 52 + tagWidth + 8), 0, PLATE)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.FontFace = PanelKit.FONT_TITLE
	title.TextSize = 24
	title.TextColor3 = Palette.PaperCream
	title.Text = string.upper(opts.Title or "")
	title.Parent = window

	local folder = Instance.new("Folder")
	folder.Name = "Sounds"
	local cfg = Config.PanelUi
	sound(folder, "Click", cfg.ClickSoundId)
	sound(folder, "Done", cfg.DoneSoundId)
	sound(folder, "Error", cfg.ErrorSoundId, cfg.ErrorSoundSpeed)
	folder.Parent = window

	return { Gui = gui, Window = window, Title = title, Tag = tag, Close = close }
end

-- LED color for a state: yellow while playing, green when done, red on a mistake.
function PanelKit.ledColor(state: State): Color3
	if state == "done" then
		return Palette.StatusGreen
	elseif state == "error" then
		return Palette.AlarmRed
	end
	return Palette.HazardYellow
end

-- Text color for a reading's level (Telemetry / Wear levels): green, yellow, red; grey when unknown.
function PanelKit.levelColor(level: string?): Color3
	if level == "Normal" then
		return Palette.StatusGreen
	elseif level == "Warning" then
		return Palette.HazardYellow
	elseif level == "Danger" or level == "Broken" then
		return Palette.AlarmRed
	end
	return Palette.Muted
end

-- A round lamp left of a status line (the line moves right to make room). One lamp per window.
function PanelKit.addLed(status: TextLabel): Frame
	local window = status.Parent :: Instance
	local existing = window:FindFirstChild("Led")
	if existing and existing:IsA("Frame") then
		return existing
	end
	local pos, size = status.Position, status.Size
	local led = Instance.new("Frame")
	led.Name = "Led"
	led.AnchorPoint = Vector2.new(0, 0.5)
	led.Position = UDim2.new(pos.X.Scale, pos.X.Offset, pos.Y.Scale, pos.Y.Offset + size.Y.Offset / 2)
	led.Size = UDim2.fromOffset(14, 14)
	led.BackgroundColor3 = PanelKit.ledColor("play")
	led.BorderSizePixel = 0
	corner(led, UDim.new(0.5, 0))
	outline(led, 2)
	led.Parent = window
	status.Position = UDim2.new(pos.X.Scale, pos.X.Offset + 24, pos.Y.Scale, pos.Y.Offset)
	status.Size = UDim2.new(size.X.Scale, size.X.Offset - 24, size.Y.Scale, size.Y.Offset)
	status:SetAttribute("PanelStatus", true)
	PanelKit.text(status, "num")
	return led
end

-- Lamp and status text show the state (green / red text when done / wrong, cream while playing).
function PanelKit.setState(window: Instance, state: State)
	local led = window:FindFirstChild("Led")
	if led and led:IsA("Frame") then
		led.BackgroundColor3 = PanelKit.ledColor(state)
	end
	for _, child in window:GetChildren() do
		if child:IsA("TextLabel") and child:GetAttribute("PanelStatus") then
			child.TextColor3 = if state == "done"
				then Palette.StatusGreen
				elseif state == "error" then Color3.fromHex("FF8A80")
				else Palette.PaperCream
		end
	end
end

-- The green stamp across the window for a win (plays the Done sound unless silent). color: another
-- colour for the stamp (the bankrupt end screen: Palette.AlarmRed).
function PanelKit.showStamp(window: Frame, text: string, silent: boolean?, color: Color3?)
	local stamp = window:FindFirstChild("Stamp") :: TextLabel?
	if stamp == nil then
		local s = Instance.new("TextLabel")
		s.Name = "Stamp"
		s.AnchorPoint = Vector2.new(0.5, 0.5)
		s.Position = UDim2.fromScale(0.5, 0.55)
		s.AutomaticSize = Enum.AutomaticSize.X
		s.Size = UDim2.fromOffset(0, 56)
		s.Rotation = -8
		s.BackgroundColor3 = Palette.Outline
		s.BackgroundTransparency = 0.1
		s.FontFace = PanelKit.FONT_TITLE
		s.TextSize = 30
		s.TextColor3 = Palette.StatusGreen
		s.ZIndex = 50
		corner(s, UDim.new(0, 6))
		outline(s, 5, Palette.StatusGreen)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 18)
		pad.PaddingRight = UDim.new(0, 18)
		pad.Parent = s
		s.Parent = window
		stamp = s
	end
	local s = stamp :: TextLabel
	local ink = color or Palette.StatusGreen
	s.TextColor3 = ink
	outline(s, 5, ink)
	s.Text = string.upper(text)
	s.Visible = true
	PanelKit.setState(window, "done")
	if not silent then
		PanelKit.play(window, "Done")
	end
end

function PanelKit.hideStamp(window: Instance)
	local stamp = window:FindFirstChild("Stamp")
	if stamp and stamp:IsA("GuiObject") then
		stamp.Visible = false
	end
end

-- Sideways offset (pixels) of a shaking window `t` seconds into the shake: two swings that fade out.
function PanelKit.shakeOffset(t: number, cfg: any): number
	if not (t > 0) or t >= cfg.ShakeSeconds then
		return 0
	end
	local k = t / cfg.ShakeSeconds
	return math.sin(k * 4 * math.pi) * cfg.ShakePixels * (1 - k)
end

local shaking: { [Instance]: { home: UDim2, token: number } } = setmetatable({}, { __mode = "k" }) :: any

-- A mistake: the outline lights red for FlashSeconds and the window shakes (Error sound unless silent).
function PanelKit.flashError(window: Frame, silent: boolean?)
	local cfg = Config.PanelUi
	local stroke = window:FindFirstChild("Outline")
	local entry = shaking[window]
	if entry == nil then
		entry = { home = window.Position, token = 0 }
		shaking[window] = entry
	end
	local e = entry :: { home: UDim2, token: number }
	e.token += 1
	local myToken = e.token
	if stroke and stroke:IsA("UIStroke") then
		stroke.Color = Palette.AlarmRed
	end
	if not silent then
		PanelKit.play(window, "Error")
	end
	-- the shake follows the frames; the timers put everything back even if frames are slow
	local started = os.clock()
	local connection = RunService.Heartbeat:Connect(function()
		if e.token == myToken then
			local home = e.home
			local offset = PanelKit.shakeOffset(os.clock() - started, cfg)
			window.Position = UDim2.new(home.X.Scale, home.X.Offset + offset, home.Y.Scale, home.Y.Offset)
		end
	end)
	task.delay(cfg.FlashSeconds, function()
		if e.token == myToken and stroke and stroke:IsA("UIStroke") then
			stroke.Color = Palette.Outline
		end
	end)
	task.delay(math.max(cfg.FlashSeconds, cfg.ShakeSeconds), function()
		connection:Disconnect()
		if e.token == myToken then
			window.Position = e.home
			shaking[window] = nil
		end
	end)
end

return PanelKit
