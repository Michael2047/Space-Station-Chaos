--!strict
-- Client side of the basement valve mini game (BasementEvent "OpenValve", seed, startTime). A dial with
-- a needle and a green zone that drives along the dial and turns at random (its path comes from the
-- seed: Shared.ValveGame.zoneAt, the same on the server). A / D (or the arrow keys) turn the needle,
-- and so does holding the big ◀ / ▶ buttons beside the dial (phones: user, 2026-12-08, the valve
-- could not be turned without a keyboard);
-- in the zone the bar fills, outside it drains. A full bar is reported ("ValveHit"); the server checks
-- the time and opens the valve. While the window is open, A / D turn the valve instead of moving the
-- character. The window closes when walking away.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local ValveGame = require(ReplicatedStorage.Shared.ValveGame)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local DIAL_TOP = PanelKit.TOP + 4
local TURN_SIZE = 72 -- pixels across a turn button: big enough for a thumb
local TURN_GAP = 12 -- pixels between a turn button and the dial
local ACTION = "ValveTurn"
local GREEN = Palette.StatusGreen
local RETRY_SECONDS = 0.5 -- after a refused win, wait this long before reporting the full bar again

local ValveController = {}

-- A computer layout and a compact one that shows at full size on a phone (user, 2026-12-08: the
-- whole window on screen; PhoneWindows_Test): a smaller dial, the progress and the hold bar right
-- of it. Boxes are { x, y, width, height }; nil: under the dial, the window's width.
type Layout = { Window: Vector2, Dial: number, DialLeft: number?, Progress: { number }?, HoldBar: { number }? }
local LAYOUTS: { Computer: Layout, Phone: Layout } = {
	Computer = { Window = Vector2.new(460, 440), Dial = 240 }, -- room for the turn buttons beside the dial
	Phone = {
		Window = Vector2.new(640, 264),
		Dial = 190,
		DialLeft = 120,
		Progress = { 410, 100, 214, 28 },
		HoldBar = { 410, 140, 214, 16 },
	},
}

local function valveParts(): { BasePart }
	local parts = {}
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local basement = rooms and rooms:FindFirstChild("EngineeringDeck")
	local props = basement and basement:FindFirstChild("Props")
	if props then
		for _, child in props:GetChildren() do
			if child:IsA("BasePart") and child.Name:match("^Valve%d+$") then
				table.insert(parts, child)
			end
		end
	end
	return parts
end

export type Ui = {
	Gui: ScreenGui,
	Title: TextLabel,
	Close: TextButton,
	Dial: Frame,
	Needle: Frame,
	Zone: Frame,
	Progress: TextLabel,
	HoldFill: Frame,
	TurnLeft: TextButton,
	TurnRight: TextButton,
}

local function round(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = parent
end

-- A frame the size of the dial that turns around the dial's center (Rotation turns around the middle).
local function spinner(dial: Frame, name: string): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundTransparency = 1
	f.Parent = dial
	return f
end

-- Builds the (hidden) window. The close button is Modal: while the window is open it frees the mouse.
function ValveController.makeGui(): Ui
	local cfg = Config.Valve
	local L = if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer
	local DIAL_SIZE, WINDOW_WIDTH = L.Dial, L.Window.X
	local dialLeft = L.DialLeft or (WINDOW_WIDTH - DIAL_SIZE) / 2
	local panel = PanelKit.makeWindow({
		GuiName = "ValveGui",
		Size = L.Window,
		Title = "Cooling valve",
		Tag = "V-3",
		Position = UDim2.fromScale(0.5, 0.55),
	})
	local gui, window, title, close = panel.Gui, panel.Window, panel.Title, panel.Close

	local dial = Instance.new("Frame")
	dial.Name = "Dial"
	dial.Position = UDim2.fromOffset(dialLeft, DIAL_TOP)
	dial.Size = UDim2.fromOffset(DIAL_SIZE, DIAL_SIZE)
	PanelKit.screen(dial)
	local dialCorner = dial:FindFirstChildOfClass("UICorner") :: UICorner
	dialCorner.CornerRadius = UDim.new(0.5, 0) -- a round dial (PanelKit.screen gave it one corner)
	dial.Parent = window

	-- the green zone: a block on the rim, turned to the zone's angle (0 = straight up)
	local zone = spinner(dial, "Zone")
	local arc = Instance.new("Frame")
	local width = 2 * (DIAL_SIZE / 2) * math.sin(math.rad(cfg.ZoneWidth / 2))
	arc.AnchorPoint = Vector2.new(0.5, 0)
	arc.Position = UDim2.new(0.5, 0, 0, 4)
	arc.Size = UDim2.fromOffset(width, 26)
	arc.BackgroundColor3 = GREEN
	arc.BorderSizePixel = 0
	arc.Parent = zone

	-- the needle: a line from the middle to the rim
	local needle = spinner(dial, "Needle")
	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 1)
	line.Position = UDim2.fromScale(0.5, 0.5)
	line.Size = UDim2.new(0, 6, 0.5, -8)
	line.BackgroundColor3 = Palette.PaperCream
	line.BorderSizePixel = 0
	line.Parent = needle
	local hub = Instance.new("Frame")
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	hub.Position = UDim2.fromScale(0.5, 0.5)
	hub.Size = UDim2.fromOffset(22, 22)
	hub.BackgroundColor3 = Palette.HazardYellow
	hub.ZIndex = 2
	round(hub)
	local hubEdge = Instance.new("UIStroke")
	hubEdge.Color = Palette.Outline
	hubEdge.Thickness = 3
	hubEdge.Parent = hub
	hub.Parent = dial

	local progress = Instance.new("TextLabel")
	progress.Name = "Progress"
	if L.Progress then
		local box = L.Progress
		progress.Position = UDim2.fromOffset(box[1], box[2])
		progress.Size = UDim2.fromOffset(box[3], box[4])
	else
		progress.Position = UDim2.new(0, 16, 0, DIAL_TOP + DIAL_SIZE + 10)
		progress.Size = UDim2.new(1, -32, 0, 24)
	end
	progress.BackgroundTransparency = 1
	progress.TextSize = 17
	PanelKit.text(progress, "num")
	progress.Parent = window

	local holdBar = Instance.new("Frame")
	if L.HoldBar then
		local box = L.HoldBar
		holdBar.Position = UDim2.fromOffset(box[1], box[2])
		holdBar.Size = UDim2.fromOffset(box[3], box[4])
	else
		holdBar.Position = UDim2.new(0, 24, 0, DIAL_TOP + DIAL_SIZE + 40)
		holdBar.Size = UDim2.new(1, -48, 0, 14)
	end
	holdBar.ClipsDescendants = true
	PanelKit.screen(holdBar)
	holdBar.Parent = window
	local holdFill = Instance.new("Frame")
	holdFill.Name = "HoldFill"
	holdFill.Size = UDim2.fromScale(0, 1)
	holdFill.BackgroundColor3 = GREEN
	holdFill.BorderSizePixel = 0
	holdFill.Parent = holdBar

	-- the turn buttons: hold one to turn the needle that way
	local function turnButton(name: string, text: string, x: number): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Text = text
		b.Position = UDim2.fromOffset(x, DIAL_TOP + (DIAL_SIZE - TURN_SIZE) / 2)
		b.Size = UDim2.fromOffset(TURN_SIZE, TURN_SIZE)
		b.TextSize = 34
		PanelKit.button(b)
		b.Parent = window
		return b
	end
	local turnLeft = turnButton("TurnLeft", "◀", dialLeft - TURN_GAP - TURN_SIZE)
	local turnRight = turnButton("TurnRight", "▶", dialLeft + DIAL_SIZE + TURN_GAP)

	return {
		Gui = gui,
		Title = title,
		Close = close,
		Dial = dial,
		Needle = needle,
		Zone = zone,
		Progress = progress,
		HoldFill = holdFill,
		TurnLeft = turnLeft,
		TurnRight = turnRight,
	}
end

-- A mouse button or a finger starts holding a turn button.
function ValveController.isPress(kind: Enum.UserInputType): boolean
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

export type Holds = { KeyLeft: boolean?, KeyRight: boolean?, ButtonLeft: boolean?, ButtonRight: boolean? }

-- Which way the needle turns from the keys and the buttons held: left -1, right +1, both or none 0.
function ValveController.holdDirection(holds: Holds): number
	return ValveController.direction(holds.KeyLeft == true or holds.ButtonLeft == true, holds.KeyRight == true or holds.ButtonRight == true)
end

-- The mouse arrow is shown only while the window is open: in first person the crosshair dot is
-- the cursor. input: UserInputService (or a stand-in with MouseIconEnabled in tests).
function ValveController.showCursor(input: { MouseIconEnabled: boolean }, windowOpen: boolean)
	input.MouseIconEnabled = windowOpen
end

-- Keys held -> turning direction: left -1, right +1, both or none 0.
function ValveController.direction(left: boolean, right: boolean): number
	return (if right then 1 else 0) - (if left then 1 else 0)
end

-- needle / zone: degrees (0 = up); fill: seconds in the bar (ValveGame.fill); inside: the needle
-- is in the zone (it glows green).
function ValveController.drawDial(ui: Ui, needle: number, zone: number, fill: number, inside: boolean)
	local cfg = Config.Valve
	local share = math.clamp(fill / cfg.FillSeconds, 0, 1)
	ui.Needle.Rotation = needle
	ui.Zone.Rotation = zone
	ui.Progress.Text = string.format("FLOW %d%%", math.floor(share * 100 + 0.5))
	ui.HoldFill.Size = UDim2.fromScale(share, 1)
	local line = ui.Needle:FindFirstChildOfClass("Frame")
	if line then
		line.BackgroundColor3 = if inside then GREEN else Palette.PaperCream
	end
end

function ValveController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BasementEvent") :: RemoteEvent
	local cfg = Config.Valve

	local ui = ValveController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	ValveController.showCursor(UserInputService :: any, false) -- first person: the dot is the cursor

	local needle, fill = 0, 0
	local seed, startTime = 0, 0
	local waitUntil = 0 -- after reporting the full bar: no new report before this (os.clock)
	local holds: Holds = {}
	local pressedBy: { [string]: InputObject } = {} -- the touch / click holding each button
	local wheels: { BasePart } = {}

	-- while the window is open A / D (and the arrows) turn the valve instead of moving the character
	local function onKey(_name: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
		local down = state == Enum.UserInputState.Begin or state == Enum.UserInputState.Change
		if input.KeyCode == Enum.KeyCode.A or input.KeyCode == Enum.KeyCode.Left then
			holds.KeyLeft = down
		elseif input.KeyCode == Enum.KeyCode.D or input.KeyCode == Enum.KeyCode.Right then
			holds.KeyRight = down
		end
		return Enum.ContextActionResult.Sink
	end

	local function closeWindow()
		if not ui.Gui.Enabled then
			return
		end
		ui.Gui.Enabled = false
		ValveController.showCursor(UserInputService :: any, false)
		ContextActionService:UnbindAction(ACTION)
		table.clear(holds)
		table.clear(pressedBy)
	end

	-- a turn button turns while a finger (or the left mouse button) holds it; it lets go when
	-- that touch or click ends, also off the button
	local function holdButton(button: TextButton, key: string)
		button.InputBegan:Connect(function(input: InputObject)
			if ValveController.isPress(input.UserInputType) then
				(holds :: any)[key] = true
				pressedBy[key] = input
			end
		end)
	end
	holdButton(ui.TurnLeft, "ButtonLeft")
	holdButton(ui.TurnRight, "ButtonRight")
	UserInputService.InputEnded:Connect(function(input: InputObject)
		for key, by in pressedBy do
			local sameClick = input.UserInputType == Enum.UserInputType.MouseButton1 and by.UserInputType == Enum.UserInputType.MouseButton1
			if by == input or sameClick then
				(holds :: any)[key] = false
				pressedBy[key] = nil
			end
		end
	end)

	ui.Close.Activated:Connect(function()
		remote:FireServer("CloseValve")
		closeWindow()
	end)

	remote.OnClientEvent:Connect(function(kind: any, a: any, b: any, c: any)
		if kind == "OpenValve" and type(a) == "number" and type(b) == "number" then
			needle, fill = 0, 0
			seed, startTime = a, b
			waitUntil = 0
			wheels = valveParts()
			ValveController.drawDial(ui, needle, ValveGame.zoneAt(seed, 0, cfg), fill, false)
			ui.Gui.Enabled = true
			ValveController.showCursor(UserInputService :: any, true)
			ContextActionService:BindActionAtPriority(
				ACTION,
				onKey,
				false,
				Enum.ContextActionPriority.High.Value,
				Enum.KeyCode.A,
				Enum.KeyCode.D,
				Enum.KeyCode.Left,
				Enum.KeyCode.Right
			)
		elseif kind == "Valve" and a == "TooFast" then
			waitUntil = os.clock() + RETRY_SECONDS -- the server needs a moment more: report again soon
		elseif kind == "CloseValve" then
			closeWindow()
		end
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if not ui.Gui.Enabled then
			return
		end
		needle = ValveGame.turn(needle, ValveController.holdDirection(holds), dt, cfg)
		local zone = ValveGame.zoneAt(seed, workspace:GetServerTimeNow() - startTime, cfg)
		local inside = ValveGame.inZone(needle, zone, cfg)
		fill = ValveGame.fill(fill, inside, dt, cfg)
		if ValveGame.isFull(fill, cfg) and os.clock() >= waitUntil then
			waitUntil = os.clock() + RETRY_SECONDS
			remote:FireServer("ValveHit")
		end
		ValveController.drawDial(ui, needle, zone, fill, inside)

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local nearest = math.huge
		if root and root:IsA("BasePart") then
			for _, part in wheels do
				nearest = math.min(nearest, (part.Position - root.Position).Magnitude)
			end
		end
		if nearest > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			remote:FireServer("CloseValve")
			closeWindow()
		end
	end)
end

return ValveController
