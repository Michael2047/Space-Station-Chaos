--!strict
-- The Robux shop on the station (Config.RobuxShop, rules: Shared.RobuxShop): a SHOP [B] button on
-- the screen (under the team's money) and the shop window in the PanelKit look, a tab per section
-- and a card per product with its Robux price. Buy only asks Roblox to sell
-- (MarketplaceService:PromptProductPurchase); RobuxShopServer gives the purchase when the receipt
-- comes. The key opens it in first person (the mouse is locked there); phones tap the button.
-- Hidden in the training shift and while nothing is created on Roblox yet.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Hud = require(ReplicatedStorage.Shared.Hud)
local Palette = require(ReplicatedStorage.Shared.Palette)
local RobuxShop = require(ReplicatedStorage.Shared.RobuxShop)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)

local RobuxShopController = {}

local WIDTH, HEIGHT = 620, 470
local CARD_HEIGHT = 74

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Title: TextLabel,
	Close: TextButton,
	Tabs: { [string]: TextButton },
	List: ScrollingFrame,
}
export type Card = { Frame: Frame, Name: TextLabel, Description: TextLabel, Buy: TextButton, press: () -> () }
export type HudButton = { Gui: ScreenGui, Button: TextButton }

local function label(parent: Instance, name: string, role: string, text: string): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Text = text
	PanelKit.text(l, role)
	l.Parent = parent
	return l
end

function RobuxShopController.makeGui(cfg: any): Ui
	-- DisplayOrder 30: over the inventory slots (15), like the order terminal
	local w = PanelKit.makeWindow({ GuiName = "RobuxShopGui", Size = Vector2.new(WIDTH, HEIGHT), Title = "Station shop", Tag = "R$", DisplayOrder = 30, Fit = false })
	local fit = Instance.new("UIScale")
	fit.Name = "Fit"
	fit.Parent = w.Window

	local tabs: { [string]: TextButton } = {}
	local tabWidth = math.floor((WIDTH - 32 - 8 * (#cfg.Sections - 1)) / #cfg.Sections)
	for i, section in cfg.Sections do
		local tab = Instance.new("TextButton")
		tab.Name = "Tab" .. section
		tab.Position = UDim2.fromOffset(16 + (i - 1) * (tabWidth + 8), PanelKit.TOP)
		tab.Size = UDim2.fromOffset(tabWidth, 36)
		tab.Text = section
		tab.TextSize = 18
		PanelKit.button(tab, "dim")
		tab.Parent = w.Window
		tabs[section] = tab
	end

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(16, PanelKit.TOP + 48)
	list.Size = UDim2.new(1, -32, 1, -(PanelKit.TOP + 48 + 16))
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.ScrollBarThickness = 6
	list.BorderSizePixel = 0
	PanelKit.screen(list)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 8), UDim.new(0, 14)
	pad.Parent = list
	list.Parent = w.Window

	return { Gui = w.Gui, Window = w.Window, Title = w.Title, Close = w.Close, Tabs = tabs, List = list }
end

local TIMER_MIN_WIDTH = 120 -- the day timer's least width (DayController)
local PHONE_BUTTON_GAP = 6 -- pixels between the phone's SHOP button and the timer

-- Where the phone's SHOP button sits: in the top row, its right edge `gap` pixels left of the day
-- timer (centred, `timerWidth` wide; it grows with its text). A hidden or broken timer counts
-- with its least width.
function RobuxShopController.phoneButtonPosition(timerWidth: number, gap: number): UDim2
	local width = if timerWidth == timerWidth and timerWidth > TIMER_MIN_WIDTH then timerWidth else TIMER_MIN_WIDTH
	return UDim2.new(0.5, -(width / 2 + gap), 0, 12)
end

local COMPUTER_BUTTON_TOP = 104 -- the computer's SHOP button before the money panel is measured
local COMPUTER_BUTTON_GAP = 10 -- pixels between the money panel's last line and the button

-- Where the computer's SHOP button sits (user, 2026-12-10): `gap` pixels under the money panel's
-- bottom (`panelBottom`, screen pixels; the panel grows with the distance line and the out-of-fuel
-- countdown), in the pixels of the button's gui, which starts at `guiTop`. Broken input: the old
-- fixed spot.
function RobuxShopController.computerButtonPosition(panelBottom: number, guiTop: number, gap: number): UDim2
	local y = panelBottom - guiTop + gap
	if y ~= y or math.abs(y) == math.huge then
		y = COMPUTER_BUTTON_TOP
	end
	return UDim2.new(1, -16, 0, y)
end

-- The SHOP [B] button (a separate HUD gui: it shows while the window is closed). On a computer
-- under the team's money; on a phone (user, 2026-12-08) the bars are there, so it is a short
-- "SHOP" left of the day timer (start keeps it next to the timer).
function RobuxShopController.makeButton(phone: boolean?): HudButton
	local gui = Instance.new("ScreenGui")
	gui.Name = "RobuxShopButtonGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10
	local button = Instance.new("TextButton")
	button.Name = "Shop"
	button.AnchorPoint = Vector2.new(1, 0)
	if phone then
		button.Position = RobuxShopController.phoneButtonPosition(TIMER_MIN_WIDTH, PHONE_BUTTON_GAP)
		button.Size = UDim2.fromOffset(70, 40) -- clear of the Roblox buttons on a small phone
		button.Text = "SHOP"
		button.TextSize = 18
	else
		button.Position = UDim2.new(1, -16, 0, COMPUTER_BUTTON_TOP) -- under the team's money (start follows it)
		button.Size = UDim2.fromOffset(132, 40)
		button.Text = "SHOP [" .. Config.RobuxShop.OpenKey.Name .. "]"
		button.TextSize = 20
	end
	PanelKit.button(button)
	button.Parent = gui
	return { Gui = gui, Button = button }
end

-- Fills the list with the cards of a section (products created on Roblox) and highlights its tab.
function RobuxShopController.showSection(ui: Ui, cfg: any, section: string, onBuy: (RobuxShop.Product) -> ()): { Card }
	for name, tab in ui.Tabs do -- the colors of PanelKit.button / its "dim" kind (no second outline)
		local active = name == section
		tab.BackgroundColor3 = if active then Palette.HazardYellow else Palette.PanelDark
		tab.TextColor3 = if active then Palette.Outline else Palette.PaperCream
	end
	for _, child in ui.List:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local cards: { Card } = {}
	for i, product in RobuxShop.forSale(cfg, section) do
		local frame = Instance.new("Frame")
		frame.Name = product.Id
		frame.LayoutOrder = i
		frame.Size = UDim2.new(1, 0, 0, CARD_HEIGHT)
		frame.BackgroundColor3 = Palette.PanelDark
		frame.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = frame
		local name = label(frame, "Name", "title", product.Name)
		name.Position = UDim2.fromOffset(12, 6)
		name.Size = UDim2.new(1, -150, 0, 26)
		name.TextSize = 20
		local description = label(frame, "Description", "hint", product.Description)
		description.Position = UDim2.fromOffset(12, 32)
		description.Size = UDim2.new(1, -150, 0, 36)
		description.TextSize = 14
		description.TextYAlignment = Enum.TextYAlignment.Top
		local buy = Instance.new("TextButton")
		buy.Name = "Buy"
		buy.AnchorPoint = Vector2.new(1, 0.5)
		buy.Position = UDim2.new(1, -12, 0.5, 0)
		buy.Size = UDim2.fromOffset(118, 44)
		buy.Text = RobuxShop.priceText(product.Robux)
		buy.TextSize = 20
		PanelKit.button(buy)
		buy.Parent = frame
		local function press()
			onBuy(product)
		end
		buy.Activated:Connect(press)
		frame.Parent = ui.List
		table.insert(cards, { Frame = frame, Name = name, Description = description, Buy = buy, press = press })
	end
	return cards
end

-- The window's scale in an area areaY pixels tall: full size when it fits with a margin, smaller
-- on a short screen, never under GameWindow.MIN_FIT_SCALE.
function RobuxShopController.fitScale(areaY: number, height: number): number
	if areaY ~= areaY or areaY <= 0 then
		return 1
	end
	return math.clamp((areaY - 40) / height, GameWindow.MIN_FIT_SCALE, 1)
end

-- Keeps the window's "Fit" scale right for its gui's area (user, 2026-12-08: fitted to the whole
-- screen, it ran past the top and bottom of a phone: the gui only has the part under Roblox's top
-- bar). `areaOf` (tests) replaces the gui's AbsoluteSize. Returns the update function.
function RobuxShopController.fitTo(ui: Ui, areaOf: (() -> Vector2)?): () -> ()
	local fit = ui.Window:FindFirstChild("Fit") :: UIScale
	local function update()
		local area = if areaOf then areaOf() else ui.Gui.AbsoluteSize
		local height = ui.Window.Size.Y.Offset
		-- and at most MaxScreenShare of the screen (user, 2026-12-08)
		local share = if area.Y > 0 then Config.PanelUi.MaxScreenShare * area.Y / height else 1
		fit.Scale = math.max(math.min(RobuxShopController.fitScale(area.Y, height), share), GameWindow.MIN_FIT_SCALE)
	end
	ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	ui.Gui:GetPropertyChangedSignal("Enabled"):Connect(update)
	update()
	return update
end

function RobuxShopController.available(tutorial: boolean, cfg: any): boolean
	if tutorial then
		return false
	end
	for _, section in cfg.Sections do
		if #RobuxShop.forSale(cfg, section) > 0 then
			return true
		end
	end
	return false
end

-- The mouse arrow (hidden in first person: the crosshair dot is the cursor) when the window goes
-- from wasOpen to isOpen: true on opening, false on closing, nil when nothing changed (so a refresh
-- never hides the arrow another window showed).
function RobuxShopController.cursorChange(wasOpen: boolean, isOpen: boolean): boolean?
	if wasOpen == isOpen then
		return nil
	end
	return isOpen
end

function RobuxShopController.isOpenKey(keyCode: Enum.KeyCode?): boolean
	return keyCode ~= nil and keyCode == Config.RobuxShop.OpenKey
end

function RobuxShopController.start()
	local cfg = Config.RobuxShop
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local ui = RobuxShopController.makeGui(cfg)
	ui.Gui.Parent = playerGui
	local phone = Hud.isPhone(UserInputService.TouchEnabled, UserInputService.KeyboardEnabled)
	local hud = RobuxShopController.makeButton(phone)
	hud.Gui.Parent = playerGui
	if not phone then
		-- stays under the money panel, which grows with its lines (MoneyController)
		task.spawn(function()
			local hudGui = playerGui:WaitForChild("HudGui", 30)
			local column = hudGui and hudGui:WaitForChild("RightColumn", 30)
			local panel = column and column:WaitForChild("MoneyPanel", 30)
			if panel and panel:IsA("GuiObject") then
				local function follow()
					local bottom = panel.AbsolutePosition.Y + panel.AbsoluteSize.Y
					hud.Button.Position = RobuxShopController.computerButtonPosition(bottom, hud.Gui.AbsolutePosition.Y, COMPUTER_BUTTON_GAP)
				end
				panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(follow)
				panel:GetPropertyChangedSignal("AbsolutePosition"):Connect(follow)
				follow()
			end
		end)
	end
	if phone then
		-- stays left of the day timer, which grows with its text (DayGui.DayTimer)
		task.spawn(function()
			local dayGui = playerGui:WaitForChild("DayGui", 30)
			local timer = dayGui and dayGui:WaitForChild("DayTimer", 30)
			if timer and timer:IsA("GuiObject") then
				local function follow()
					local width = if timer.Visible then timer.AbsoluteSize.X else 0
					hud.Button.Position = RobuxShopController.phoneButtonPosition(width, PHONE_BUTTON_GAP)
				end
				timer:GetPropertyChangedSignal("AbsoluteSize"):Connect(follow)
				timer:GetPropertyChangedSignal("Visible"):Connect(follow)
				follow()
			end
		end)
	end

	RobuxShopController.fitTo(ui)

	local section = cfg.Sections[1]
	local function buy(product: RobuxShop.Product)
		PanelKit.play(ui.Window, "Click")
		MarketplaceService:PromptProductPurchase(player, product.ProductId)
	end
	local function show(name: string)
		section = name
		RobuxShopController.showSection(ui, cfg, section, buy)
	end
	for name, tab in ui.Tabs do
		tab.Activated:Connect(function()
			PanelKit.play(ui.Window, "Click")
			show(name)
		end)
	end

	local function isAvailable(): boolean
		return RobuxShopController.available(GameMode.tutorial(), cfg)
	end
	local function setOpen(open: boolean)
		local wasOpen = ui.Gui.Enabled
		ui.Gui.Enabled = open and isAvailable()
		local cursor = RobuxShopController.cursorChange(wasOpen, ui.Gui.Enabled)
		if cursor ~= nil then
			UserInputService.MouseIconEnabled = cursor
		end
		hud.Button.Visible = isAvailable() and not ui.Gui.Enabled
		if ui.Gui.Enabled then
			show(section)
		end
	end
	ui.Close.Activated:Connect(function()
		setOpen(false)
	end)
	hud.Button.Activated:Connect(function()
		setOpen(true)
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and RobuxShopController.isOpenKey(input.KeyCode) then
			setOpen(not ui.Gui.Enabled)
		end
	end)
	-- the training shift is known once CrewState says so
	task.spawn(function() -- never holds up the other controllers
		local crewState = ReplicatedStorage:WaitForChild("CrewState", 10)
		if crewState then
			crewState:GetAttributeChangedSignal("Tutorial"):Connect(function()
				setOpen(ui.Gui.Enabled)
			end)
			setOpen(ui.Gui.Enabled)
		end
	end)
	setOpen(false)
end

return RobuxShopController
