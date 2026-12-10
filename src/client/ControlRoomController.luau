--!strict
-- Client side of the Control Room: looking through CCTV cameras and short notices.
-- The server decides everything (who may view, which camera); this only moves the local
-- camera, shows a caption and sends "next / previous / exit" to the server.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Cctv = require(ReplicatedStorage.Shared.Cctv)
local GameWindow = require(script.Parent.GameWindow)

local ACTION_PREV = "CctvPrev"
local ACTION_NEXT = "CctvNext"
local ACTION_EXIT = "CctvExit"
local ACTION_FREEZE = "CctvFreeze"
local NOTICE_SECONDS = 2.5
local KEY_HINTS = "[Q] Prev   [E] Next   [X] Exit"

local MOVE_KEYS = {
	Enum.PlayerActions.CharacterForward,
	Enum.PlayerActions.CharacterBackward,
	Enum.PlayerActions.CharacterLeft,
	Enum.PlayerActions.CharacterRight,
	Enum.PlayerActions.CharacterJump,
	Enum.KeyCode.Thumbstick1,
}

local ControlRoomController = {}

export type Ui = {
	Gui: ScreenGui,
	Caption: TextLabel,
	Notice: TextLabel,
	Buttons: Frame, -- PREV / EXIT / NEXT, shown on touch screens while viewing
	Prev: TextButton,
	Exit: TextButton,
	Next: TextButton,
}

-- One big button of the CCTV view.
local function viewButton(parent: Instance, name: string, text: string, color: Color3): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Size = UDim2.fromOffset(100, 48)
	button.BackgroundColor3 = color
	button.BackgroundTransparency = 0.1
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.GothamBlack
	button.TextSize = 20
	button.Text = text
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, 8)
	round.Parent = button
	button.Parent = parent
	return button
end

-- Builds the (unparented) gui: the camera caption, the notice line and, for touch screens, the
-- view's own PREV / EXIT / NEXT buttons. User, 2026-12-08: Roblox draws at most 7 action buttons
-- and the walking ones take 5, so a ContextActionService Exit button never showed on a phone.
function ControlRoomController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "ControlRoomGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true

	local caption = Instance.new("TextLabel")
	caption.Name = "CctvCaption"
	caption.AnchorPoint = Vector2.new(0.5, 0)
	caption.Position = UDim2.new(0.5, 0, 0, 48)
	caption.Size = UDim2.fromOffset(520, 64)
	caption.BackgroundColor3 = Color3.new(0, 0, 0)
	caption.BackgroundTransparency = 0.4
	caption.TextColor3 = Color3.fromRGB(120, 255, 150)
	caption.Font = Enum.Font.Code
	caption.TextSize = 22
	caption.Visible = false
	caption.Parent = gui

	local notice = Instance.new("TextLabel")
	notice.Name = "Notice"
	notice.AnchorPoint = Vector2.new(0.5, 1)
	notice.Position = UDim2.new(0.5, 0, 1, -140)
	notice.Size = UDim2.fromOffset(460, 40)
	notice.AutomaticSize = Enum.AutomaticSize.Y -- a long notice wraps onto more lines
	notice.TextWrapped = true
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
	pad.Parent = notice
	notice.BackgroundColor3 = Color3.new(0, 0, 0)
	notice.BackgroundTransparency = 0.4
	notice.TextColor3 = Color3.new(1, 1, 1)
	notice.Font = Enum.Font.GothamMedium
	notice.TextSize = 18
	notice.Visible = false
	notice.Parent = gui

	-- bottom centre, between the joystick and the jump button (Galaxy A06: 705 x 338)
	local buttons = Instance.new("Frame")
	buttons.Name = "CctvButtons"
	buttons.AnchorPoint = Vector2.new(0.5, 1)
	buttons.Position = UDim2.new(0.5, 0, 1, -16)
	buttons.Size = UDim2.fromOffset(316, 48)
	buttons.BackgroundTransparency = 1
	buttons.Visible = false
	buttons.Parent = gui
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.Padding = UDim.new(0, 8)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = buttons
	local gray = Color3.fromRGB(45, 50, 60)
	local prev = viewButton(buttons, "Prev", "PREV", gray)
	local exit = viewButton(buttons, "Exit", "EXIT", Color3.fromRGB(150, 35, 35))
	local nextButton = viewButton(buttons, "Next", "NEXT", gray)
	prev.LayoutOrder, exit.LayoutOrder, nextButton.LayoutOrder = 1, 2, 3

	return { Gui = gui, Caption = caption, Notice = notice, Buttons = buttons, Prev = prev, Exit = exit, Next = nextButton }
end

-- The caption under the camera's name: key hints only where there is a keyboard.
function ControlRoomController.captionText(hud: string, touch: boolean): string
	return if touch then hud else hud .. "\n" .. KEY_HINTS
end

-- How long a notice stays: the server may ask for longer (a new tier of difficulty), within 1..15 s.
function ControlRoomController.noticeSeconds(asked: any): number
	if type(asked) ~= "number" or asked ~= asked then
		return NOTICE_SECONDS
	end
	return math.clamp(asked, 1, 15)
end

function ControlRoomController.start()
	local player = Players.LocalPlayer
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local cctvRemote = remotes:WaitForChild("CctvEvent") :: RemoteEvent
	local noticeRemote = remotes:WaitForChild("Notice") :: RemoteEvent
	local ui = ControlRoomController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	local caption, notice = ui.Caption, ui.Notice
	local viewing = false
	local noticeToken = 0

	local function showNotice(text: string, seconds: any?)
		noticeToken += 1
		local token = noticeToken
		notice.Text = text
		notice.Visible = true
		task.delay(ControlRoomController.noticeSeconds(seconds), function()
			if token == noticeToken then
				notice.Visible = false
			end
		end)
	end

	local function restoreCamera()
		local camera = workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end

	local function leave()
		if not viewing then
			return
		end
		viewing = false
		caption.Visible = false
		ui.Buttons.Visible = false
		GameWindow.setOpen(caption.Parent :: ScreenGui, false)
		for _, action in { ACTION_PREV, ACTION_NEXT, ACTION_EXIT, ACTION_FREEZE } do
			ContextActionService:UnbindAction(action)
		end
		ProximityPromptService.Enabled = true
		restoreCamera()
	end

	local function act(action: string)
		if not viewing then
			return
		end
		if action == ACTION_EXIT then
			leave() -- feel instant; the server is told too
			cctvRemote:FireServer("Exit")
		else
			cctvRemote:FireServer("Step", if action == ACTION_NEXT then 1 else -1)
		end
	end

	local function onStep(action: string, state: Enum.UserInputState): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			act(action)
		end
		return Enum.ContextActionResult.Sink
	end

	ui.Prev.Activated:Connect(function()
		act(ACTION_PREV)
	end)
	ui.Next.Activated:Connect(function()
		act(ACTION_NEXT)
	end)
	ui.Exit.Activated:Connect(function()
		act(ACTION_EXIT)
	end)

	local function enter()
		viewing = true
		-- the CCTV view counts as an open game window (its gui stays enabled for the notices)
		GameWindow.setOpen(caption.Parent :: ScreenGui, true)
		-- E is "next camera": hide prompts so it can't also toggle the intercom on the same desk
		ProximityPromptService.Enabled = false
		-- keys and gamepad only: touch screens get the view's own buttons (Roblox's 7-button limit)
		ContextActionService:BindAction(ACTION_PREV, onStep, false, Enum.KeyCode.Q, Enum.KeyCode.Left, Enum.KeyCode.DPadLeft)
		ContextActionService:BindAction(ACTION_NEXT, onStep, false, Enum.KeyCode.E, Enum.KeyCode.Right, Enum.KeyCode.DPadRight)
		ContextActionService:BindAction(ACTION_EXIT, onStep, false, Enum.KeyCode.X, Enum.KeyCode.Backspace, Enum.KeyCode.ButtonB)
		ui.Buttons.Visible = UserInputService.TouchEnabled
		-- the body stays at the desk while looking through the cameras
		ContextActionService:BindActionAtPriority(ACTION_FREEZE, function()
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value, table.unpack(MOVE_KEYS))
	end

	cctvRemote.OnClientEvent:Connect(function(kind: any, cframe: any, label: any, index: any, count: any)
		if kind == "View" and typeof(cframe) == "CFrame" then
			if not viewing then
				enter()
			end
			local camera = workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = cframe
			caption.Text = ControlRoomController.captionText(Cctv.hudText(label, index, count), UserInputService.TouchEnabled)
			caption.Visible = true
		elseif kind == "Stop" then
			leave()
			if cframe == "NoSignal" then
				showNotice("CCTV: signal lost")
			end
		end
	end)

	noticeRemote.OnClientEvent:Connect(function(text: any, seconds: any)
		if type(text) == "string" then
			showNotice(text, seconds)
		end
	end)

	-- a new character always starts with the normal camera
	player.CharacterAdded:Connect(leave)
end

return ControlRoomController
