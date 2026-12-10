--!strict
-- Client side of the breaker mini game (PowerServer, rules: Shared.BreakerGame). A window with three
-- rows L1..L3: a slider to drag and a dial with a green zone and a needle. Sliders are linked: one
-- moves its own needle and a little the others. MAIN sends the sliders to the server
-- (BreakerEvent "Pull"), which judges: "Shock" flashes the window and gives a new puzzle, "Done"
-- means the power is back. The window closes when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local BreakerGame = require(ReplicatedStorage.Shared.BreakerGame)
local Config = require(ReplicatedStorage.Shared.Config)
local Reach = require(ReplicatedStorage.Shared.Reach)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

-- A computer layout and a compact one that shows at full size on a phone (user, 2026-12-08:
-- the whole window on screen with big text; PhoneWindows_Test).
local LAYOUTS = {
	Computer = { Window = Vector2.new(620, 350), RowTop = PanelKit.TOP + 14, RowHeight = 62, Track = 230, Dial = 250, Bottom = 16 },
	Phone = { Window = Vector2.new(680, 264), RowTop = PanelKit.TOP + 2, RowHeight = 48, Track = 290, Dial = 280, Bottom = 8 },
}
local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local DONE_SHOW = 1.2 -- seconds the window shows the win before it closes

local BreakerController = {}

BreakerController.IN_ZONE = Palette.StatusGreen
BreakerController.OUT_ZONE = Palette.AlarmRed

export type Row = {
	Label: TextLabel,
	Track: TextButton, -- the slider's groove (press and drag anywhere on it)
	Knob: Frame,
	Dial: Frame,
	Zone: Frame,
	Needle: Frame,
}
export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Lever: TextButton,
	Status: TextLabel,
	Rows: { Row },
}

-- The mouse at x on a track starting at `left`, `width` pixels wide, as a share 0..1.
function BreakerController.sliderShare(x: number, left: number, width: number): number
	if not (width > 0) then
		return 0
	end
	return math.clamp((x - left) / width, 0, 1)
end

-- Builds the (hidden) window. The close button is Modal: while the window is open it frees the
-- mouse, which is otherwise locked to the middle in first person.
-- The status line when the breaker opens: empty, no instruction (user, 2026-12-08).
BreakerController.OPEN_STATUS = ""

function BreakerController.makeGui(cfg: any): Ui
	local L = if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer
	local WINDOW = L.Window
	local panel = PanelKit.makeWindow({
		GuiName = "BreakerGui",
		Size = WINDOW,
		Title = "Breaker: balance the phases",
		Tag = "SUB-T1 · 400V",
	})
	local window = panel.Window

	local rows: { Row } = {}
	for i = 1, cfg.Phases do
		local y = L.RowTop + (i - 1) * L.RowHeight
		local label = Instance.new("TextLabel")
		label.Position = UDim2.fromOffset(16, y)
		label.Size = UDim2.fromOffset(40, 40)
		label.BackgroundTransparency = 1
		label.TextSize = 24
		label.Text = "L" .. i
		PanelKit.text(label, "title")
		label.Parent = window

		local track = Instance.new("TextButton")
		track.Name = "Track" .. i
		track.Text = ""
		track.AutoButtonColor = false
		track.Position = UDim2.fromOffset(64, y + 13)
		track.Size = UDim2.fromOffset(L.Track, 14)
		PanelKit.screen(track)
		track.Parent = window
		local knob = Instance.new("Frame")
		knob.Name = "Knob"
		knob.AnchorPoint = Vector2.new(0.5, 0.5)
		knob.Position = UDim2.fromScale(0.5, 0.5)
		knob.Size = UDim2.fromOffset(24, 34)
		knob.BackgroundColor3 = Palette.HazardYellow
		knob.BorderSizePixel = 0
		knob.ZIndex = 2
		local knobCorner = Instance.new("UICorner")
		knobCorner.CornerRadius = UDim.new(0, 4)
		knobCorner.Parent = knob
		local knobEdge = Instance.new("UIStroke")
		knobEdge.Color = Palette.Outline
		knobEdge.Thickness = 3
		knobEdge.Parent = knob
		knob.Parent = track

		local dial = Instance.new("Frame")
		dial.Name = "Dial" .. i
		dial.Position = UDim2.fromOffset(WINDOW.X - L.Dial - 24, y + 3)
		dial.Size = UDim2.fromOffset(L.Dial, 34)
		dial.ClipsDescendants = true
		PanelKit.screen(dial)
		dial.Parent = window
		local zone = Instance.new("Frame")
		zone.Name = "Zone"
		zone.AnchorPoint = Vector2.new(0.5, 0)
		zone.Position = UDim2.fromScale(cfg.Target, 0)
		zone.Size = UDim2.fromScale(cfg.ZoneWidth, 1)
		zone.BackgroundColor3 = Palette.StatusGreen
		zone.BackgroundTransparency = 0.6
		zone.BorderSizePixel = 0
		zone.Parent = dial
		local needle = Instance.new("Frame")
		needle.Name = "Needle"
		needle.AnchorPoint = Vector2.new(0.5, 0)
		needle.Position = UDim2.fromScale(0, 0)
		needle.Size = UDim2.new(0, 5, 1, 0)
		needle.BackgroundColor3 = BreakerController.OUT_ZONE
		needle.BorderSizePixel = 0
		needle.ZIndex = 2
		needle.Parent = dial

		rows[i] = { Label = label, Track = track, Knob = knob, Dial = dial, Zone = zone, Needle = needle }
	end

	local lever = Instance.new("TextButton")
	lever.Name = "Lever"
	lever.AnchorPoint = Vector2.new(1, 1)
	lever.Position = UDim2.new(1, -24, 1, -L.Bottom)
	lever.Size = UDim2.fromOffset(140, 44)
	lever.TextSize = 24
	lever.Text = "MAIN"
	PanelKit.button(lever)
	lever.Parent = window

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.new(0, 16, 1, -L.Bottom - 42)
	status.Size = UDim2.new(1, -200, 0, 44)
	status.BackgroundTransparency = 1
	status.TextSize = 15
	status.TextWrapped = true
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Text = ""
	status.Parent = window
	PanelKit.addLed(status)

	return { Gui = panel.Gui, Window = window, Close = panel.Close, Lever = lever, Status = status, Rows = rows }
end

-- Knobs at the sliders, needles where the sliders put them (green inside the zone).
function BreakerController.draw(ui: Ui, offsets: { number }, sliders: { number }, cfg: any)
	local needles = BreakerGame.needles(offsets, sliders, cfg)
	for i, row in ui.Rows do
		row.Knob.Position = UDim2.fromScale(sliders[i] or 0, 0.5)
		local needle = needles[i]
		row.Needle.Position = UDim2.fromScale(BreakerGame.gaugeShare(needle), 0)
		row.Needle.BackgroundColor3 = if BreakerGame.inZone(needle, cfg)
			then BreakerController.IN_ZONE
			else BreakerController.OUT_ZONE
	end
end

local function trippedBreaker(): BasePart?
	local index = ReplicatedStorage.FacilityState:GetAttribute("TrippedBreaker")
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("PowerRoom")
	local props = room and room:FindFirstChild("Props")
	local cabinet = props and type(index) == "number" and props:FindFirstChild("BreakerT" .. index)
	return if cabinet and cabinet:IsA("BasePart") then cabinet else nil
end

function BreakerController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BreakerEvent") :: RemoteEvent
	local cfg = Config.Breaker

	local ui = BreakerController.makeGui(cfg)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local offsets: { number } = {}
	local sliders: { number } = {}
	local dragging: number? = nil -- the row being dragged
	local state = "Off" -- "Playing" | "Done" | "Off"
	local token = 0 -- changes with every new puzzle / close, so old timers do nothing
	local cabinet: BasePart? = nil

	local function redraw()
		BreakerController.draw(ui, offsets, sliders, cfg)
	end

	local function setSlider(i: number, x: number)
		local track = ui.Rows[i].Track
		sliders[i] = BreakerController.sliderShare(x, track.AbsolutePosition.X, track.AbsoluteSize.X)
		redraw()
	end

	local function load(newOffsets: any, start: any): boolean
		if type(newOffsets) ~= "table" or not BreakerGame.validSliders(start, cfg) then
			return false
		end
		offsets = table.clone(newOffsets)
		sliders = table.clone(start)
		dragging = nil
		redraw()
		return true
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		token += 1
		state = "Off"
		dragging = nil
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	for i, row in ui.Rows do
		row.Track.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if state == "Playing" and (kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch) then
				dragging = i
				setSlider(i, input.Position.X)
			end
		end)
	end
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local i = dragging
		local kind = input.UserInputType
		if i and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			setSlider(i, input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			dragging = nil
		end
	end)

	ui.Lever.Activated:Connect(function()
		if state == "Playing" then
			PanelKit.play(ui.Window, "Click")
			remote:FireServer("Pull", table.clone(sliders))
		end
	end)
	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, newOffsets: any, start: any)
		if kind == "Open" then
			if load(newOffsets, start) then
				token += 1
				state = "Playing"
				cabinet = trippedBreaker()
				ui.Status.Text = BreakerController.OPEN_STATUS
				PanelKit.hideStamp(ui.Window)
				PanelKit.setState(ui.Window, "play")
				ui.Gui.Enabled = true
				UserInputService.MouseIconEnabled = true
			end
		elseif kind == "Shock" and ui.Gui.Enabled then
			if load(newOffsets, start) then
				token += 1
				ui.Status.Text = "ZAP! The phases were not balanced"
				PanelKit.setState(ui.Window, "error")
				PanelKit.flashError(ui.Window)
			end
		elseif kind == "Done" and ui.Gui.Enabled then
			token += 1
			local myToken = token
			state = "Done"
			ui.Status.Text = "POWER RESTORED!"
			PanelKit.showStamp(ui.Window, "Power restored")
			task.delay(DONE_SHOW, function()
				if token == myToken then
					closeWindow(false)
				end
			end)
		elseif kind == "Close" then
			closeWindow(false)
		end
	end)

	-- walking away closes the window
	task.spawn(function()
		while true do
			task.wait(0.5)
			local at = cabinet
			if ui.Gui.Enabled and state == "Playing" and at then
				local distance = Reach.getDistance(player.Character, at.Position)
				if distance == nil or distance > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
					closeWindow(true)
				end
			end
		end
	end)

	player.CharacterAdded:Connect(function()
		closeWindow(true)
	end)
end

return BreakerController
