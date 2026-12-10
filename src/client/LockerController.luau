--!strict
-- Client side of the personal lockers: the window with the locker's slots. The server opens it
-- (LockerEvent "Open", labels) when you press E on your own locker. Click a full slot to take
-- that item out ("Take", slot): the server puts it in your hands and closes the window ("Close").
-- The window also closes when you walk away. Storing needs no window: carry or drop an item
-- next to your locker. The client only draws and asks; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Lockers = require(ReplicatedStorage.Shared.Lockers)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local SLOT_SIZE = Vector2.new(150, 64)
local COLUMNS = 4
local PADDING = 12
local EMPTY_COLOR = Color3.fromRGB(45, 50, 56)
local FULL_COLOR = Color3.fromRGB(70, 110, 80)

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Title: TextLabel,
	Close: TextButton,
	Slots: { TextButton },
}

local GameWindow = require(script.Parent.GameWindow)

local LockerController = {}

-- Builds the (hidden) window with `slotCount` slot buttons. The close button is Modal: while the
-- window is open it frees the mouse, which is otherwise locked to the middle in first person.
-- title / name: for other storage that reuses the window (the kitchenette fridge).
function LockerController.makeGui(slotCount: number, titleText: string?, name: string?): Ui
	local rows = math.ceil(slotCount / COLUMNS)
	local width = COLUMNS * SLOT_SIZE.X + (COLUMNS + 1) * PADDING
	local height = 56 + rows * SLOT_SIZE.Y + (rows + 1) * PADDING

	local gui = Instance.new("ScreenGui")
	gui.Name = name or "LockerGui"
	GameWindow.mark(gui) -- the training panel hides while it is open, the power window closes
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 30

	local window = Instance.new("Frame")
	window.Name = "Window"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromOffset(width, height)
	window.BackgroundColor3 = Color3.fromRGB(25, 28, 32)
	window.Active = true
	window.Parent = gui
	-- small screens (phones): shrink the window to fit
	GameWindow.fitToScreen(gui, window, Config.PanelUi.FitMargin, nil, Config.PanelUi.MaxScreenShare, GameWindow.onPhone())

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(16, 8)
	title.Size = UDim2.new(1, -60, 0, 36)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(235, 235, 235)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 20
	title.Text = titleText or "MY LOCKER  (click an item to take it)"
	title.Parent = window

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -8, 0, 8)
	close.Size = UDim2.fromOffset(36, 36)
	close.BackgroundColor3 = Color3.fromRGB(120, 30, 30)
	close.TextColor3 = Color3.new(1, 1, 1)
	close.Font = Enum.Font.GothamBold
	close.TextSize = 18
	close.Text = "X"
	close.Modal = true -- frees the mouse in first person while the window is shown
	close.Parent = window

	local slots = {}
	for i = 1, slotCount do
		local column = (i - 1) % COLUMNS
		local row = (i - 1) // COLUMNS
		local slot = Instance.new("TextButton")
		slot.Name = "Slot" .. i
		slot.Position = UDim2.fromOffset(PADDING + column * (SLOT_SIZE.X + PADDING), 56 + PADDING + row * (SLOT_SIZE.Y + PADDING))
		slot.Size = UDim2.fromOffset(SLOT_SIZE.X, SLOT_SIZE.Y)
		slot.BackgroundColor3 = EMPTY_COLOR
		slot.TextColor3 = Color3.fromRGB(235, 235, 235)
		slot.Font = Enum.Font.GothamBold
		slot.TextSize = 15
		slot.TextWrapped = true
		slot.Text = Lockers.slotText(nil)
		slot.AutoButtonColor = true
		slot.Parent = window
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = slot
		table.insert(slots, slot)
	end

	return { Gui = gui, Window = window, Title = title, Close = close, Slots = slots }
end

-- The mouse arrow is shown only while the window is open: in first person the crosshair dot is
-- the cursor. input: UserInputService (or a stand-in with MouseIconEnabled in tests).
function LockerController.showCursor(input: { MouseIconEnabled: boolean }, windowOpen: boolean)
	input.MouseIconEnabled = windowOpen
end

-- The E prompts of every locker (Locker1..N in the folder).
function LockerController.findPrompts(props: Instance?): { ProximityPrompt }
	local prompts = {}
	if props == nil then
		return prompts
	end
	for _, child in props:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^Locker%d+$") then
			local prompt = child:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				table.insert(prompts, prompt)
			end
		end
	end
	return prompts
end

-- Hides the locker prompts on this screen only while the window is open (so E closes the window
-- instead of opening it again or asking about a neighbour's locker), then brings them back.
function LockerController.setPromptsShown(prompts: { ProximityPrompt }, shown: boolean)
	for _, prompt in prompts do
		prompt.Enabled = shown
	end
end

-- The keys that close the open window: E, and the gamepad button that pressed the prompt.
function LockerController.isCloseKey(keyCode: Enum.KeyCode?): boolean
	return keyCode == Enum.KeyCode.E or keyCode == Enum.KeyCode.ButtonX
end

-- Writes the item names ("" or anything that is not text: an empty slot).
function LockerController.showSlots(ui: Ui, labels: { any })
	for i, slot in ui.Slots do
		local label = labels[i]
		local text = if type(label) == "string" and label ~= "" then label else nil
		slot.Text = Lockers.slotText(text)
		slot.BackgroundColor3 = if text then FULL_COLOR else EMPTY_COLOR
	end
end

function LockerController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("LockerEvent") :: RemoteEvent
	local cfg = Config.Lockers

	local ui = LockerController.makeGui(cfg.Slots)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	local openedAt: Vector3? = nil

	local base = workspace:WaitForChild("Ship", 10)
	local quarters = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("CrewQuarters")
	local props = quarters and quarters:FindFirstChild("Props")
	local hidden: { ProximityPrompt } = {}

	local function close()
		if not ui.Gui.Enabled then
			return
		end
		ui.Gui.Enabled = false
		openedAt = nil
		remote:FireServer("Closed") -- the server plays the locker's close sound
		LockerController.showCursor(UserInputService :: any, false) -- first person: the dot is the cursor
		LockerController.setPromptsShown(hidden, true)
		hidden = {}
	end
	ui.Close.Activated:Connect(close)

	-- E (or the gamepad button) again closes the window
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if ui.Gui.Enabled and not processed and LockerController.isCloseKey(input.KeyCode) then
			close()
		end
	end)

	for i, slot in ui.Slots do
		slot.Activated:Connect(function()
			if slot.Text ~= Lockers.slotText(nil) then
				remote:FireServer("Take", i)
			end
		end)
	end

	remote.OnClientEvent:Connect(function(action: any, labels: any)
		if action == "Open" and type(labels) == "table" then
			LockerController.showSlots(ui, labels)
			if not ui.Gui.Enabled then
				hidden = LockerController.findPrompts(props)
				LockerController.setPromptsShown(hidden, false)
				LockerController.showCursor(UserInputService :: any, true)
			end
			ui.Gui.Enabled = true
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			openedAt = if root and root:IsA("BasePart") then root.Position else nil
		elseif action == "Close" then
			close()
		end
	end)

	-- walked away from the locker: close the window
	RunService.Heartbeat:Connect(function()
		if not ui.Gui.Enabled or openedAt == nil then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") or (root.Position - openedAt).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			close()
		end
	end)
end

return LockerController
