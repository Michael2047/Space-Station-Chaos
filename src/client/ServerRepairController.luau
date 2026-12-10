--!strict
-- Client side of the server rack repair (ServerRepairServer): a window with two 3x3 screens. The
-- left one (not clickable) lights its buttons green one after another; then the player presses
-- the same buttons in the same order on the right one. Every press goes to the server
-- (ServerRepairEvent "Press"), which judges it: "Wrong" flashes the right screen red and shows
-- the same sequence again, "Done" means repaired. The window closes when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Reach = require(ReplicatedStorage.Shared.Reach)
local ServerRepair = require(ReplicatedStorage.Shared.ServerRepair)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

-- A computer layout and a compact one that shows at full size on a phone (user, 2026-12-08: the
-- whole window on screen; PhoneWindows_Test): smaller buttons, the status right of the screens.
-- Button: pixels, square; a screen has a Gap around and between its 3 x 3 buttons.
type Layout = { Window: Vector2, Button: number, Gap: number, ScreenTop: number, ScreenX: { number }?, Status: { number }? }
local LAYOUTS: { Computer: Layout, Phone: Layout } = {
	Computer = { Window = Vector2.new(620, 420), Button = 66, Gap = 10, ScreenTop = PanelKit.TOP + 36 },
	Phone = {
		Window = Vector2.new(680, 264),
		Button = 48,
		Gap = 6,
		ScreenTop = PanelKit.TOP + 28,
		ScreenX = { 16, 200 },
		Status = { 400, 120, 264, 80 }, -- x, y, width, height
	},
}
local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local DONE_SHOW = 1.2 -- seconds the window shows the repair before it closes
local DARK = Color3.fromHex("4F5866") -- an unlit button
local COLORS = table.freeze({
	Green = Palette.CoreGlow, -- lit (the screen glow; the name is what the code asks for)
	Red = Palette.AlarmRed,
})

local ServerRepairController = {}

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Status: TextLabel,
	ShowScreen: Frame,
	PressScreen: Frame,
	Show: { GuiObject }, -- the left screen's buttons (frames: not clickable)
	Press: { TextButton }, -- the right screen's buttons
}

-- Paints one button: "Green", "Red" or nil (dark). A button that does not exist is skipped.
function ServerRepairController.light(buttons: { GuiObject }, index: number, color: string?)
	local button = buttons[index]
	if button then
		button.BackgroundColor3 = if color then COLORS[color] or DARK else DARK
	end
end

-- Builds the (hidden) window. The close button is Modal: while the window is open it frees the
-- mouse, which is otherwise locked to the middle in first person.
-- The status line when the player repeats the sequence: short, no instruction (user, 2026-12-08).
ServerRepairController.YOUR_TURN_STATUS = "Your turn!"

function ServerRepairController.makeGui(count: number): Ui
	local L = if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer
	local WINDOW, BUTTON, GAP, SCREEN_TOP = L.Window, L.Button, L.Gap, L.ScreenTop
	local SCREEN = 3 * BUTTON + 4 * GAP
	local panel = PanelKit.makeWindow({ GuiName = "ServerRepairGui", Size = WINDOW, Title = "Computer repair", Tag = "RACK S-04" })
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	local margin = (WINDOW.X - 2 * SCREEN) / 3
	local function screen(name: string, label: string, x: number): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.Position = UDim2.fromOffset(x, SCREEN_TOP)
		frame.Size = UDim2.fromOffset(SCREEN, SCREEN)
		PanelKit.screen(frame)
		frame.Parent = window
		local caption = Instance.new("TextLabel")
		caption.Position = UDim2.new(0, 0, 0, -28)
		caption.Size = UDim2.new(1, 0, 0, 24)
		caption.BackgroundTransparency = 1
		caption.TextSize = 15
		PanelKit.text(caption, "num")
		caption.TextColor3 = Palette.Muted
		caption.Text = label
		caption.Parent = frame
		return frame
	end
	local xs = L.ScreenX or { margin, 2 * margin + SCREEN }
	local showScreen = screen("ShowScreen", "WATCH", xs[1])
	local pressScreen = screen("PressScreen", "REPEAT", xs[2])

	local function place(button: GuiObject, i: number, parent: Frame)
		local row, column = (i - 1) // 3, (i - 1) % 3
		button.Name = "Button" .. i
		button.Position = UDim2.fromOffset(GAP + column * (BUTTON + GAP), GAP + row * (BUTTON + GAP))
		button.Size = UDim2.fromOffset(BUTTON, BUTTON)
		button.BackgroundColor3 = DARK
		button.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = button
		local edge = Instance.new("UIStroke")
		edge.Color = Palette.Outline
		edge.Thickness = 3
		edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		edge.Parent = button
		button.Parent = parent
	end

	local show: { GuiObject } = {}
	local press: { TextButton } = {}
	for i = 1, count do
		local lamp = Instance.new("Frame")
		place(lamp, i, showScreen)
		show[i] = lamp
		local button = Instance.new("TextButton")
		button.Text = ""
		button.AutoButtonColor = false -- the colors tell what happened, not the mouse
		place(button, i, pressScreen)
		press[i] = button
	end

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	if L.Status then
		local box = L.Status
		status.Position = UDim2.fromOffset(box[1], box[2])
		status.Size = UDim2.fromOffset(box[3], box[4])
		status.TextWrapped = true
	else
		status.Position = UDim2.new(0, 16, 1, -50)
		status.Size = UDim2.new(1, -32, 0, 30)
	end
	status.BackgroundTransparency = 1
	status.TextSize = 16
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Text = ""
	status.Parent = window
	PanelKit.addLed(status)

	return {
		Gui = gui,
		Window = window,
		Close = close,
		Status = status,
		ShowScreen = showScreen,
		PressScreen = pressScreen,
		Show = show,
		Press = press,
	}
end

local function brokenServer(): BasePart?
	local index = ReplicatedStorage.FacilityState:GetAttribute("BrokenServer")
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	local props = room and room:FindFirstChild("Props")
	local server = props and type(index) == "number" and props:FindFirstChild("Server" .. index)
	return if server and server:IsA("BasePart") then server else nil
end

function ServerRepairController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ServerRepairEvent") :: RemoteEvent
	local cfg = Config.ServerRepair

	local ui = ServerRepairController.makeGui(cfg.Buttons)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local sequence: { number } = {}
	local turn = "Off" -- "Showing" | "Input" | "Done" | "Off"
	local token = 0 -- changes with every show / close, so old timers do nothing
	local server: BasePart? = nil

	local function darkAll()
		for i = 1, #ui.Show do
			ServerRepairController.light(ui.Show, i, nil)
			ServerRepairController.light(ui.Press, i, nil)
		end
	end

	-- the left screen plays the sequence, then it is the player's turn
	local function playShow()
		token += 1
		local myToken = token
		turn = "Showing"
		darkAll()
		ui.Status.Text = "Watch the sequence..."
		PanelKit.setState(ui.Window, "play")
		local started = os.clock()
		local finish = ServerRepair.showSeconds(#sequence, cfg)
		local connection: RBXScriptConnection
		connection = RunService.RenderStepped:Connect(function()
			if token ~= myToken then
				connection:Disconnect()
				return
			end
			local t = os.clock() - started
			local lit = ServerRepair.litAt(t, sequence, cfg)
			for i = 1, #ui.Show do
				ServerRepairController.light(ui.Show, i, if i == lit then "Green" else nil)
			end
			if t >= finish then
				connection:Disconnect()
				turn = "Input"
				ui.Status.Text = ServerRepairController.YOUR_TURN_STATUS
			end
		end)
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		token += 1
		turn = "Off"
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	for i, button in ui.Press do
		button.Activated:Connect(function()
			if turn ~= "Input" then
				return
			end
			ServerRepairController.light(ui.Press, i, "Green")
			PanelKit.play(ui.Window, "Click")
			local myToken = token
			task.delay(cfg.PressFlash, function()
				if token == myToken and turn == "Input" then
					ServerRepairController.light(ui.Press, i, nil)
				end
			end)
			remote:FireServer("Press", i)
		end)
	end

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, newSequence: any)
		if kind == "Open" and type(newSequence) == "table" then
			sequence = table.clone(newSequence)
			server = brokenServer()
			PanelKit.hideStamp(ui.Window)
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
			playShow()
		elseif kind == "Wrong" and ui.Gui.Enabled then
			-- the right screen flashes red, then the same sequence again
			token += 1
			local myToken = token
			turn = "Showing"
			for i = 1, #ui.Press do
				ServerRepairController.light(ui.Press, i, "Red")
			end
			ui.Status.Text = "Wrong! Watch again"
			PanelKit.setState(ui.Window, "error")
			PanelKit.flashError(ui.Window)
			task.delay(cfg.WrongSeconds, function()
				if token == myToken then
					playShow()
				end
			end)
		elseif kind == "Done" and ui.Gui.Enabled then
			token += 1
			local myToken = token
			turn = "Done"
			for i = 1, #ui.Press do
				ServerRepairController.light(ui.Press, i, "Green")
			end
			ui.Status.Text = "REPAIRED! Data link back online"
			PanelKit.showStamp(ui.Window, "Link online")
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
			local at = server
			if ui.Gui.Enabled and turn ~= "Done" and at then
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

return ServerRepairController
