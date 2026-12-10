--!strict
-- Client side of the upgrade terminal in the Control Room: the upgrade window (opened by the server
-- after E on the terminal). One card per upgrade with its level and a buy button. It only sends
-- "Buy" with the id; the server checks power, distance, level and money, and takes the money.
-- Levels come from FacilityState Upgrade_<Id>. The window frees the mouse while open (first person
-- locks it otherwise) and closes itself on a blackout or when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)

local PANEL = Color3.fromRGB(16, 26, 20)
local CARD = Color3.fromRGB(30, 44, 36)
local ACCENT = Color3.fromRGB(120, 255, 140)
local GOLD = Color3.fromRGB(255, 196, 46)
local CLOSE_DISTANCE_EXTRA = 3

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	List: ScrollingFrame,
	Balance: TextLabel,
	Status: TextLabel,
	Close: TextButton,
}

-- What the window shows: the bought levels, the balance, power, and what a buy button does.
export type State = {
	Levels: { [string]: number }?,
	Money: number?,
	Blackout: boolean?,
	OnBuy: ((string) -> ())?,
}

local GameWindow = require(script.Parent.GameWindow)

local UpgradeController = {}

-- buy button -> the function it runs (weak keys: destroyed buttons drop out)
local actions: { [TextButton]: () -> () } = setmetatable({}, { __mode = "k" }) :: any

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color
	l.Font = font or Enum.Font.Gotham
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Parent = parent
	return l
end

function UpgradeController.balanceText(money: any): string
	return "Balance: ⚡ " .. Economy.formatMoney(money)
end

-- Builds the (hidden) window. The close button is Modal: it frees the mouse in first person.
function UpgradeController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "UpgradeGui"
	GameWindow.mark(gui) -- the training panel hides while it is open, the power window closes
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 30

	local window = Instance.new("Frame")
	window.Name = "Window"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	-- phones: a compact window that shows at full size on a Galaxy A06 (user, 2026-12-08: the whole
	-- window on screen with big text; PhoneWindows_Test); the list scrolls inside it
	local phone = GameWindow.onPhone()
	window.Size = if phone then UDim2.fromOffset(680, 264) else UDim2.fromOffset(620, 460)
	window.BackgroundColor3 = PANEL
	corner(window, 10)
	window.Parent = gui
	GameWindow.fitToScreen(gui, window, Config.PanelUi.FitMargin, nil, Config.PanelUi.MaxScreenShare, phone) -- small screens: shrink to fit

	local title = label(window, "UPGRADE TERMINAL", 22, ACCENT, Enum.Font.Code)
	title.Position = UDim2.fromOffset(18, 10)
	title.Size = UDim2.new(1, -80, 0, 30)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -10, 0, 10)
	close.Size = UDim2.fromOffset(34, 34)
	close.BackgroundColor3 = Color3.fromRGB(120, 30, 30)
	close.TextColor3 = Color3.new(1, 1, 1)
	close.Font = Enum.Font.GothamBold
	close.TextSize = 18
	close.Text = "X"
	close.Modal = true -- frees the mouse in first person while the window is shown
	corner(close, 6)
	close.Parent = window

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(14, 52)
	list.Size = UDim2.new(1, -28, 1, -112)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = window
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local balance = label(window, "", 16, Color3.new(1, 1, 1), Enum.Font.GothamMedium)
	balance.Name = "Balance"
	balance.Position = UDim2.new(0, 18, 1, -52)
	balance.Size = UDim2.new(0.4, 0, 0, 24)
	local status = label(window, "", 14, Color3.fromRGB(200, 200, 200))
	status.Name = "Status"
	status.Position = UDim2.new(0.4, 18, 1, -52)
	status.Size = UDim2.new(0.6, -36, 0, 24)
	status.TextXAlignment = Enum.TextXAlignment.Right

	return { Gui = gui, Window = window, List = list, Balance = balance, Status = status, Close = close }
end

-- What pressing a buy button does (also called by the tests).
function UpgradeController.press(button: TextButton)
	local action = actions[button]
	if action then
		action()
	end
end

-- Draws one card per upgrade (missing levels = level 0).
function UpgradeController.show(ui: Ui, state: State)
	for _, child in ui.List:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local levels = state.Levels or {}
	for i, def in Config.Upgrades.List do
		local level = Upgrades.readLevel(levels[def.Id])
		local price = Upgrades.nextPrice(def, level)
		local decision = Upgrades.canBuy(def.Id, levels, state.Money, state.Blackout == true, Config.Upgrades)

		local c = Instance.new("Frame")
		c.LayoutOrder = i
		c.Size = UDim2.new(1, -10, 0, 66)
		c.BackgroundColor3 = CARD
		corner(c, 8)
		c.Parent = ui.List

		local name = label(c, def.Name, 17, Color3.new(1, 1, 1), Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(12, 6)
		name.Size = UDim2.new(1, -300, 0, 24)
		local desc = label(c, def.Description, 13, Color3.fromRGB(180, 180, 180))
		desc.Position = UDim2.fromOffset(12, 32)
		desc.Size = UDim2.new(1, -300, 0, 30)
		local levelLabel = label(c, Upgrades.levelText(level, Upgrades.maxLevel(def)), 14, ACCENT, Enum.Font.GothamBold)
		levelLabel.Name = "Level"
		levelLabel.Position = UDim2.new(1, -282, 0.5, -12)
		levelLabel.Size = UDim2.fromOffset(110, 24)

		local buy = Instance.new("TextButton")
		buy.Name = "Buy"
		buy:SetAttribute("UpgradeId", def.Id)
		buy.AnchorPoint = Vector2.new(1, 0.5)
		buy.Position = UDim2.new(1, -12, 0.5, 0)
		buy.Size = UDim2.fromOffset(150, 38)
		buy.Font = Enum.Font.GothamBlack
		buy.TextSize = 15
		buy.TextColor3 = if decision == "Ok" then Color3.new(1, 1, 1) else GOLD
		buy.BackgroundColor3 = if decision == "Ok" then Color3.fromRGB(40, 150, 80) else Color3.fromRGB(70, 70, 70)
		buy.AutoButtonColor = decision == "Ok"
		buy.Text = Upgrades.buttonText(decision, price)
		corner(buy, 8)
		buy.Parent = c
		actions[buy] = function()
			-- the server checks everything again; this only saves a pointless request
			if decision == "Ok" and state.OnBuy then
				state.OnBuy(def.Id)
			end
		end
		buy.Activated:Connect(function()
			UpgradeController.press(buy)
		end)
	end
	ui.Balance.Text = UpgradeController.balanceText(state.Money)
end

function UpgradeController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("UpgradeEvent") :: RemoteEvent
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local cfg = Config.Upgrades

	local ui = UpgradeController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local drawnMoney: any = nil

	local function levels(): { [string]: number }
		local result = {}
		for _, def in cfg.List do
			result[def.Id] = Upgrades.readLevel(facility:GetAttribute(Upgrades.attributeName(def.Id)))
		end
		return result
	end

	local function redraw()
		drawnMoney = dayState:GetAttribute("Money")
		UpgradeController.show(ui, {
			Levels = levels(),
			Money = drawnMoney,
			Blackout = facility:GetAttribute("Blackout") == true,
			OnBuy = function(id: string)
				remote:FireServer("Buy", id)
			end,
		})
	end

	local function close()
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
	end

	ui.Close.Activated:Connect(close)

	remote.OnClientEvent:Connect(function(kind: any, _ok: any, text: any)
		if kind == "Open" then
			ui.Status.Text = ""
			redraw()
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
		elseif kind == "Result" then
			ui.Status.Text = if type(text) == "string" then text else ""
		end
	end)

	-- someone bought an upgrade: the open window shows the new level
	for _, def in cfg.List do
		facility:GetAttributeChangedSignal(Upgrades.attributeName(def.Id)):Connect(function()
			if ui.Gui.Enabled then
				redraw()
			end
		end)
	end

	-- live: balance; close on a blackout or when walking away
	local terminal: BasePart? = nil
	RunService.Heartbeat:Connect(function()
		if not ui.Gui.Enabled then
			return
		end
		if facility:GetAttribute("Blackout") == true then
			close()
			return
		end
		if terminal == nil then
			local base = workspace:FindFirstChild("Ship")
			local found = base and base:FindFirstChild("UpgradeTerminal", true)
			terminal = if found and found:IsA("BasePart") then found else nil
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if terminal and root and root:IsA("BasePart") and (root.Position - terminal.Position).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			close()
			return
		end
		if dayState:GetAttribute("Money") ~= drawnMoney then
			redraw()
		end
	end)
end

return UpgradeController
