--!strict
-- Client side of the ordering terminal: the shop window (opened by the server after E on the
-- terminal). Tabs for every section, + / - per item, the cart total and an Order button. It only
-- sends the cart; the server checks power, distance, money and the item limit, and takes the money.
-- The window frees the mouse while open (first person locks it otherwise) and closes itself on a
-- blackout or when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Shop = require(ReplicatedStorage.Shared.Shop)
local Tutorial = require(ReplicatedStorage.Shared.Tutorial)

local PANEL = Color3.fromRGB(18, 24, 30)
local CARD = Color3.fromRGB(32, 40, 48)
local ACCENT = Color3.fromRGB(110, 220, 255)
local GOLD = Color3.fromRGB(255, 196, 46)
local CLOSE_DISTANCE_EXTRA = 3

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Tabs: { [string]: TextButton },
	List: ScrollingFrame,
	Summary: TextLabel,
	Status: TextLabel,
	Order: TextButton,
	Close: TextButton,
}

local GameWindow = require(script.Parent.GameWindow)

local ShopController = {}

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

-- Builds the (hidden) shop window. The close button is Modal: it frees the mouse in first person.
function ShopController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "ShopGui"
	GameWindow.mark(gui) -- the training panel hides while it is open, the power window closes
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 30

	-- phones: a compact window that shows at full size on a Galaxy A06 (user, 2026-12-08: the whole
	-- window on screen with big text; PhoneWindows_Test); the goods list scrolls inside it
	local phone = GameWindow.onPhone()
	local window = Instance.new("Frame")
	window.Name = "Window"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = if phone then UDim2.fromOffset(680, 264) else UDim2.fromOffset(680, 440)
	window.BackgroundColor3 = PANEL
	corner(window, 10)
	window.Parent = gui
	GameWindow.fitToScreen(gui, window, Config.PanelUi.FitMargin, nil, Config.PanelUi.MaxScreenShare, phone) -- small screens: shrink to fit

	local title = label(window, "ORDERING TERMINAL", 22, ACCENT, Enum.Font.Code)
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

	-- tabs on the left
	local tabs: { [string]: TextButton } = {}
	for i, section in Config.Shop.Sections do
		local tab = Instance.new("TextButton")
		tab.Name = "Tab" .. section
		local step, height = if phone then 50 else 46, if phone then 44 else 40
		tab.Position = UDim2.fromOffset(14, 52 + (i - 1) * step)
		tab.Size = UDim2.fromOffset(130, height)
		tab.BackgroundColor3 = CARD
		tab.TextColor3 = Color3.new(1, 1, 1)
		tab.Font = Enum.Font.GothamBold
		tab.TextSize = 16
		tab.Text = section
		corner(tab, 6)
		tab.Parent = window
		tabs[section] = tab
	end

	-- the goods of the chosen tab
	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(158, 52)
	list.Size = UDim2.new(1, -172, 1, -128)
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

	-- bottom bar: cart summary, status line, Order
	local summary = label(window, "", 16, Color3.new(1, 1, 1), Enum.Font.GothamMedium)
	summary.Name = "Summary"
	-- on a phone the tabs reach the bottom: the cart lines go right of them
	local barLeft = if phone then 158 else 18
	summary.Position = UDim2.new(0, barLeft, 1, -68)
	summary.Size = UDim2.new(1, -(barLeft + 212), 0, 24)
	local status = label(window, "", 14, Color3.fromRGB(200, 200, 200))
	status.Name = "Status"
	status.Position = UDim2.new(0, barLeft, 1, -40)
	status.Size = UDim2.new(1, -(barLeft + 212), 0, 24)

	local order = Instance.new("TextButton")
	order.Name = "Order"
	order.AnchorPoint = Vector2.new(1, 1)
	order.Position = UDim2.new(1, -16, 1, -16)
	order.Size = UDim2.fromOffset(190, 48)
	order.BackgroundColor3 = Color3.fromRGB(40, 150, 80)
	order.TextColor3 = Color3.new(1, 1, 1)
	order.Font = Enum.Font.GothamBlack
	order.TextSize = 16
	order.TextWrapped = true
	order.Text = "ORDER"
	corner(order, 8)
	order.Parent = window

	return { Gui = gui, Window = window, Tabs = tabs, List = list, Summary = summary, Status = status, Order = order, Close = close }
end

-- the yellow frame the training puts on a tab and a card to buy (the tutorial's colour)
ShopController.HINT = "TutorialHint"
local HINT_COLOR = Color3.fromRGB(255, 210, 60)

local function setHint(object: GuiObject, on: boolean)
	local stroke = object:FindFirstChild(ShopController.HINT)
	if on and stroke == nil then
		local s = Instance.new("UIStroke")
		s.Name = ShopController.HINT
		s.Color = HINT_COLOR
		s.Thickness = 3
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = object
	elseif not on and stroke then
		stroke:Destroy()
	end
end

-- Fills the list with the cards of one section (each card named by its catalog id).
-- onChange(id, delta) is called by the + / - buttons. hints: catalog ids the training wants bought
-- (Shared.Tutorial.shopHints): their cards and the tabs they are in get a yellow frame.
function ShopController.showSection(
	ui: Ui,
	section: string,
	cart: Shop.Cart,
	onChange: ((string, number) -> ())?,
	hints: { [string]: boolean }?
)
	for _, child in ui.List:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local hintedSections = {}
	for _, entry in Config.Shop.Catalog do
		if hints and hints[entry.Id] then
			hintedSections[entry.Section] = true
		end
	end
	for name, tab in ui.Tabs do
		tab.BackgroundColor3 = if name == section then Color3.fromRGB(40, 110, 150) else CARD
		setHint(tab, hintedSections[name] == true)
	end

	local function card(order: number, height: number): Frame
		local c = Instance.new("Frame")
		c.LayoutOrder = order
		c.Size = UDim2.new(1, -10, 0, height)
		c.BackgroundColor3 = CARD
		corner(c, 8)
		c.Parent = ui.List
		return c
	end

	for i, entry in Shop.itemsIn(section, Config.Shop) do
		local c = card(i, 66)
		c.Name = entry.Id
		setHint(c, hints ~= nil and hints[entry.Id] == true)
		local name = label(c, entry.Name, 17, Color3.new(1, 1, 1), Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(12, 6)
		name.Size = UDim2.new(1, -230, 0, 24)
		local desc = label(c, entry.Description or "", 13, Color3.fromRGB(180, 180, 180))
		desc.Position = UDim2.fromOffset(12, 32)
		desc.Size = UDim2.new(1, -230, 0, 30)
		local price = label(c, "⚡ " .. entry.Price, 16, GOLD, Enum.Font.GothamBold)
		price.Position = UDim2.new(1, -212, 0, 20)
		price.Size = UDim2.fromOffset(70, 26)

		local function button(text: string, x: number, delta: number)
			local b = Instance.new("TextButton")
			b.Position = UDim2.new(1, x, 0.5, -15)
			b.Size = UDim2.fromOffset(30, 30)
			b.BackgroundColor3 = Color3.fromRGB(60, 70, 80)
			b.TextColor3 = Color3.new(1, 1, 1)
			b.Font = Enum.Font.GothamBold
			b.TextSize = 18
			b.Text = text
			corner(b, 6)
			b.Parent = c
			b.Activated:Connect(function()
				if onChange then
					onChange(entry.Id, delta)
				end
			end)
		end
		button("-", -132, -1)
		local quantity = label(c, tostring(cart[entry.Id] or 0), 18, Color3.new(1, 1, 1), Enum.Font.GothamBold)
		quantity.Name = "Quantity"
		quantity.Position = UDim2.new(1, -98, 0.5, -15)
		quantity.Size = UDim2.fromOffset(40, 30)
		quantity.TextXAlignment = Enum.TextXAlignment.Center
		button("+", -54, 1)
	end
end

function ShopController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ShopEvent") :: RemoteEvent
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local cfg = Config.Shop

	local ui = ShopController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local cart: Shop.Cart = {}
	local section = cfg.Sections[1]
	local message = ""

	local function decision(): string
		return Shop.canOrder(cart, dayState:GetAttribute("Money"), facility:GetAttribute("Blackout") == true, facility:GetAttribute("DeliveryAt") ~= nil, cfg)
	end

	local function drawBar()
		ui.Summary.Text = string.format(
			"Cart: %d/%d items   Total: ⚡ %s   Balance: ⚡ %s",
			Shop.cartCount(cart),
			cfg.MaxItemsPerOrder,
			Economy.formatMoney(Shop.cartTotal(cart, cfg)),
			Economy.formatMoney(dayState:GetAttribute("Money"))
		)
		local delivery = Shop.deliveryText(workspace:GetServerTimeNow(), facility:GetAttribute("DeliveryAt"))
		ui.Status.Text = if delivery ~= "" then delivery else message
		local d = decision()
		ui.Order.Text = Shop.orderText(d)
		ui.Order.AutoButtonColor = d == "Ok"
		ui.Order.BackgroundColor3 = if d == "Ok" then Color3.fromRGB(40, 150, 80) else Color3.fromRGB(70, 70, 70)
	end

	-- the training's order step: what to buy is lit (Shared.Tutorial.shopHints); nil in a real shift
	local function hints(): { [string]: boolean }?
		if not GameMode.tutorial() then
			return nil
		end
		local index = player:GetAttribute("TutorialStep")
		local step = if type(index) == "number" then Config.Tutorial.Steps[index] else nil
		return Tutorial.shopHints(step :: any, cart, cfg.Catalog)
	end

	local function redraw()
		ShopController.showSection(ui, section, cart, function(id: string, delta: number)
			Shop.addToCart(cart, id, delta, cfg)
			message = ""
			redraw()
		end, hints())
		drawBar()
	end
	-- the step changed while the window is open: the lit items follow
	player:GetAttributeChangedSignal("TutorialStep"):Connect(function()
		if ui.Gui.Enabled then
			redraw()
		end
	end)

	local function open()
		message = ""
		redraw()
		ui.Gui.Enabled = true
		UserInputService.MouseIconEnabled = true
	end

	local function close()
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
	end

	for name, tab in ui.Tabs do
		tab.Activated:Connect(function()
			section = name
			redraw()
		end)
	end
	ui.Close.Activated:Connect(close)
	ui.Order.Activated:Connect(function()
		if decision() == "Ok" then
			remote:FireServer("Order", cart)
		end
	end)

	remote.OnClientEvent:Connect(function(kind: any, ok: any, text: any)
		if kind == "Open" then
			open()
		elseif kind == "Result" then
			message = if type(text) == "string" then text else ""
			if ok == true then
				table.clear(cart)
				redraw()
				close()
			else
				drawBar()
			end
		end
	end)

	-- live: balance, countdown, blackout; close on a blackout or when walking away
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
			local found = base and base:FindFirstChild("OrderingTerminal", true)
			terminal = if found and found:IsA("BasePart") then found else nil
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if terminal and root and root:IsA("BasePart") and (root.Position - terminal.Position).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			close()
			return
		end
		drawBar()
	end)
end

return ShopController
