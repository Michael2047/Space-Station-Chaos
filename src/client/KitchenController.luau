--!strict
-- Client side of the kitchenette: the vending machine window and the fridge window. The server
-- opens them (KitchenEvent "OpenVending" / "OpenFridge", labels) after E on the machine. Clicking a
-- snack asks ("BuySnack", id); clicking food in the fridge asks ("TakeFood", slot). The server
-- checks reach, power and money, and closes the window ("Close"). A window also closes on E, on
-- the X button and when you walk away; the vending window closes in a blackout.
-- The coffee machine and the microwave need no window (E on them is enough).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Kitchen = require(ReplicatedStorage.Shared.Kitchen)
local LockerController = require(script.Parent.LockerController)
local Lockers = require(ReplicatedStorage.Shared.Lockers)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before a window closes on its own
local BUTTON_SIZE = Vector2.new(300, 48)
local PADDING = 12

export type VendingUi = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Buttons: { [string]: TextButton }, -- snack id -> its button
}

local GameWindow = require(script.Parent.GameWindow)

local KitchenController = {}

-- Builds the (hidden) vending window: one button per snack ("Chips  -  15 PM"). The close button
-- is Modal: it frees the mouse in first person.
function KitchenController.makeVendingGui(snacks: { any }): VendingUi
	local width = BUTTON_SIZE.X + 2 * PADDING
	local height = 56 + #snacks * (BUTTON_SIZE.Y + PADDING) + PADDING

	local gui = Instance.new("ScreenGui")
	gui.Name = "VendingGui"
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
	GameWindow.fitToScreen(gui, window, Config.PanelUi.FitMargin, nil, Config.PanelUi.MaxScreenShare, GameWindow.onPhone()) -- phones: shrink to fit the screen
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = window

	local title = Instance.new("TextLabel")
	title.Position = UDim2.fromOffset(16, 8)
	title.Size = UDim2.new(1, -60, 0, 36)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(235, 235, 235)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 20
	title.Text = "VENDING MACHINE"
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

	local buttons = {}
	for i, snack in snacks do
		local button = Instance.new("TextButton")
		button.Name = snack.Id
		button.Position = UDim2.fromOffset(PADDING, 56 + (i - 1) * (BUTTON_SIZE.Y + PADDING))
		button.Size = UDim2.fromOffset(BUTTON_SIZE.X, BUTTON_SIZE.Y)
		button.BackgroundColor3 = Color3.fromRGB(70, 110, 80)
		button.TextColor3 = Color3.fromRGB(235, 235, 235)
		button.Font = Enum.Font.GothamBold
		button.TextSize = 17
		button.Text = Kitchen.snackButtonText(snack)
		button.Parent = window
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = button
		buttons[snack.Id] = button
	end

	return { Gui = gui, Window = window, Close = close, Buttons = buttons }
end

function KitchenController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("KitchenEvent") :: RemoteEvent
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local cfg = Config.Kitchen
	local playerGui = player:WaitForChild("PlayerGui")

	local vending = KitchenController.makeVendingGui(cfg.Vending.Snacks)
	vending.Gui.Parent = playerGui
	local fridge = LockerController.makeGui(cfg.Fridge.Slots, "FRIDGE  (click food to take it)", "FridgeGui")
	fridge.Gui.Parent = playerGui

	local base = workspace:WaitForChild("Ship", 10)
	local room = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("Galley")
	local props = room and room:FindFirstChild("Props")

	local open: ScreenGui? = nil
	local openedAt: Vector3? = nil
	local hidden: { ProximityPrompt } = {}

	-- while a window is open the kitchen prompts are hidden on this screen, so E closes the window
	local function kitchenPrompts(): { ProximityPrompt }
		local prompts = {}
		if props then
			for _, d in props:GetDescendants() do
				if d:IsA("ProximityPrompt") and d.Name == "KitchenPrompt" then
					table.insert(prompts, d)
				end
			end
		end
		return prompts
	end

	local function close()
		if open == nil then
			return
		end
		if open == fridge.Gui then
			remote:FireServer("ClosedFridge") -- the server plays the door shutting
		end
		open.Enabled = false
		open = nil
		openedAt = nil
		LockerController.showCursor(UserInputService :: any, false)
		LockerController.setPromptsShown(hidden, true)
		hidden = {}
	end

	local function show(gui: ScreenGui)
		if open ~= gui then
			close()
			hidden = kitchenPrompts()
			LockerController.setPromptsShown(hidden, false)
			LockerController.showCursor(UserInputService :: any, true)
		end
		gui.Enabled = true
		open = gui
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		openedAt = if root and root:IsA("BasePart") then root.Position else nil
	end

	vending.Close.Activated:Connect(close)
	fridge.Close.Activated:Connect(close)
	for id, button in vending.Buttons do
		button.Activated:Connect(function()
			remote:FireServer("BuySnack", id)
		end)
	end
	for i, slot in fridge.Slots do
		slot.Activated:Connect(function()
			if slot.Text ~= Lockers.slotText(nil) then
				remote:FireServer("TakeFood", i)
			end
		end)
	end

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if open and not processed and LockerController.isCloseKey(input.KeyCode) then
			close()
		end
	end)

	remote.OnClientEvent:Connect(function(action: any, labels: any)
		if action == "OpenVending" then
			show(vending.Gui)
		elseif action == "OpenFridge" and type(labels) == "table" then
			LockerController.showSlots(fridge, labels)
			show(fridge.Gui)
		elseif action == "Close" then
			close()
		end
	end)

	facility:GetAttributeChangedSignal("Blackout"):Connect(function()
		if open == vending.Gui and facility:GetAttribute("Blackout") == true then
			close()
		end
	end)

	-- walked away: close the window
	RunService.Heartbeat:Connect(function()
		if open == nil or openedAt == nil then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") or (root.Position - openedAt).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			close()
		end
	end)
end

return KitchenController
