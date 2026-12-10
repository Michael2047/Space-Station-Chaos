--!strict
-- The STATION BANKRUPT window (user, 2026-12-07; rules and texts: Shared.Bankruptcy). Shown to
-- everyone while DayState.BailoutEndsAt is set: the debt (DayState.Debt), where it comes from
-- (Money + EarnedToday - FineTonight), a countdown and a button per
-- team money product of the Robux shop. A button only opens Roblox's purchase prompt; the receipt is
-- given on the server (RobuxShopServer), which pays the debt off. Nobody can close it: it goes away
-- when the debt is paid or the time is over. Behind it the station waits at its gate, still lit
-- (GameOverController.hold, user 2026-12-07: no end-of-day screen on a bankrupt evening); not paid:
-- the station closes from there (RoundOver "Bankrupt"), paid: the morning takes the scene away.
-- Training (user, 2026-12-07): shown once after sleeping as a demo (BankruptController.demo, from the
-- day summary) with made-up numbers; the buttons buy nothing and GOT IT closes it.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Bankruptcy = require(ReplicatedStorage.Shared.Bankruptcy)
local Config = require(ReplicatedStorage.Shared.Config)
local GameOverController = require(script.Parent.GameOverController)
local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)

local Palette = PanelKit.Palette

local BankruptController = {}

local WIDTH = 480
local BUTTON_HEIGHT = 50
local HINT = "Anyone can pay. The money goes to the whole team."
local DISPLAY_ORDER = 45 -- over the day summary (35) and the dead screen (40), under the shift's end (50)

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Debt: TextLabel,
	Breakdown: TextLabel,
	Progress: TextLabel, -- after a part is paid: paid / still needed
	Countdown: TextLabel,
	Offers: { TextButton },
	GotIt: TextButton, -- the training's demo only
}

local function label(parent: Instance, name: string, y: number, height: number, size: number, role: string): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(16, y)
	l.Size = UDim2.new(1, -32, 0, height)
	l.TextSize = size
	l.TextWrapped = true
	l.Text = ""
	PanelKit.text(l, role)
	l.Parent = parent
	return l
end

-- offers: Bankruptcy.offers(Config.RobuxShop). Hidden until open.
function BankruptController.makeGui(offers: { any }): Ui
	local top = PanelKit.TOP
	local height = top + 40 + 24 + 22 + 32 + 12 + #offers * (BUTTON_HEIGHT + 10) + 44 + BUTTON_HEIGHT + 12
	local w = PanelKit.makeWindow({
		GuiName = "BankruptGui",
		Size = Vector2.new(WIDTH, height),
		Title = "Station bankrupt",
		Tag = "R$",
		DisplayOrder = DISPLAY_ORDER,
		Fit = false, -- its Pop scale grows it to the size that fits the screen (popIn)
	})
	w.Close.Visible = false -- the team's last chance: it closes by itself
	local pop = Instance.new("UIScale")
	pop.Name = "Pop" -- popIn
	pop.Parent = w.Window

	local debt = label(w.Window, "Debt", top, 40, 26, "num")
	debt.TextColor3 = Palette.AlarmRed
	local breakdown = label(w.Window, "Breakdown", top + 40, 24, 15, "num")
	local progress = label(w.Window, "Progress", top + 40 + 24, 22, 16, "num")
	progress.TextColor3 = Palette.StatusGreen
	progress.Visible = false
	local countdown = label(w.Window, "Countdown", top + 40 + 24 + 22, 32, 18, "body")
	countdown.TextColor3 = Palette.HazardYellow

	local buttons = {}
	local y = top + 40 + 24 + 22 + 32 + 12
	for i, product in offers do
		local b = Instance.new("TextButton")
		b.Name = "Offer" .. i
		b.Position = UDim2.fromOffset(32, y)
		b.Size = UDim2.new(1, -64, 0, BUTTON_HEIGHT)
		b.TextSize = 20
		b.Text = Bankruptcy.offerText(product)
		PanelKit.button(b)
		b.Modal = true -- frees the mouse in first person while the window is shown
		b:SetAttribute("ProductId", product.ProductId)
		b:SetAttribute("Amount", product.Amount)
		-- a green frame around the button that pays the rest off (after a part is paid); its own frame:
		-- the button already has its outline
		local covers = Instance.new("Frame")
		covers.Name = "Covers"
		covers.BackgroundTransparency = 1
		covers.Position = UDim2.fromOffset(-6, -6)
		covers.Size = UDim2.new(1, 12, 1, 12)
		covers.Visible = false
		local ring = Instance.new("UIStroke")
		ring.Color = Palette.StatusGreen
		ring.Thickness = 3
		ring.Parent = covers
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0, 8)
		round.Parent = covers
		covers.Parent = b
		b.Parent = w.Window
		table.insert(buttons, b)
		y += BUTTON_HEIGHT + 10
	end

	local hint = label(w.Window, "Hint", y, 40, 14, "hint")
	hint.Text = HINT

	-- the training's demo: GOT IT under the hint (the window is shorter without it in a real shift)
	local gotIt = Instance.new("TextButton")
	gotIt.Name = "GotIt"
	gotIt.Position = UDim2.new(0.5, -100, 0, y + 44)
	gotIt.Size = UDim2.fromOffset(200, BUTTON_HEIGHT)
	gotIt.TextSize = 20
	gotIt.Text = "GOT IT"
	PanelKit.button(gotIt)
	gotIt.Modal = true
	gotIt.Visible = false
	gotIt.Parent = w.Window
	w.Window:SetAttribute("RealHeight", height - 44 - BUTTON_HEIGHT - 12 + 34)
	w.Window:SetAttribute("DemoHeight", height)
	BankruptController.fit(w.Window, false)

	return { Gui = w.Gui, Window = w.Window, Close = w.Close, Debt = debt, Breakdown = breakdown, Progress = progress, Countdown = countdown, Offers = buttons, GotIt = gotIt }
end

-- The window pops up: grows from small to its size (after the camera reached the gate), on a
-- small (phone) screen only to the size that fits (GameWindow.fitScale). `area` (tests): the
-- screen area instead of the gui's.
function BankruptController.popIn(ui: Ui, area: Vector2?): Tween
	local pop = ui.Window:FindFirstChild("Pop") :: UIScale
	local size = Vector2.new(ui.Window.Size.X.Offset, ui.Window.Size.Y.Offset)
	local target = GameWindow.fitScale(size, area or ui.Gui.AbsoluteSize, Config.PanelUi.FitMargin, Config.PanelUi.MaxScreenShare)
	pop.Scale = 0.4 * target
	local tween = TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target })
	tween:Play()
	return tween
end

-- The window's height: taller with the demo's GOT IT button.
function BankruptController.fit(window: Frame, demo: boolean)
	local h = window:GetAttribute(if demo then "DemoHeight" else "RealHeight")
	if type(h) == "number" then
		window.Size = UDim2.new(window.Size.X, UDim.new(0, h))
	end
end

-- The training's demo (after sleeping, Config.Tutorial.BankruptDemo): the window with made-up
-- numbers, buttons that buy nothing, and GOT IT.
function BankruptController.showDemo(ui: Ui, view: { [string]: any }, hint: string)
	ui.Window:SetAttribute("Demo", true)
	BankruptController.draw(ui, view)
	for _, b in ui.Offers do
		b.Active = false
		b.AutoButtonColor = false
	end
	local h = ui.Window:FindFirstChild("Hint")
	if h and h:IsA("TextLabel") then
		h.Text = hint
	end
	ui.GotIt.Visible = true
	BankruptController.fit(ui.Window, true)
	ui.Gui.Enabled = true
end

function BankruptController.hideDemo(ui: Ui)
	ui.Window:SetAttribute("Demo", nil)
	for _, b in ui.Offers do
		b.Active = true
		b.AutoButtonColor = true
	end
	local h = ui.Window:FindFirstChild("Hint")
	if h and h:IsA("TextLabel") then
		h.Text = HINT
	end
	ui.GotIt.Visible = false
	BankruptController.fit(ui.Window, false)
	ui.Gui.Enabled = false
end

function BankruptController.isDemo(ui: Ui): boolean
	return ui.Window:GetAttribute("Demo") == true
end

-- view: Debt, SecondsLeft, Money, Earned, Fine (from DayState; anything may be missing)
function BankruptController.draw(ui: Ui, view: { [string]: any })
	ui.Debt.Text = Bankruptcy.debtText(view.Debt)
	ui.Breakdown.Text = Bankruptcy.breakdownText(view.Money, view.Earned, view.Fine)
	ui.Countdown.Text = Bankruptcy.countdownText(view.SecondsLeft)
	local progress = Bankruptcy.progressText(view.Paid, view.Debt)
	ui.Progress.Text = progress
	ui.Progress.Visible = progress ~= ""
	local amounts = {}
	for i, b in ui.Offers do
		amounts[i] = { Amount = b:GetAttribute("Amount") }
	end
	local covering = if progress ~= "" then Bankruptcy.coveringOffer(amounts, view.Debt) else nil
	for i, b in ui.Offers do
		b:SetAttribute("Covers", i == covering)
		local frame = b:FindFirstChild("Covers")
		if frame and frame:IsA("GuiObject") then
			frame.Visible = i == covering
		end
	end
end

function BankruptController.isOpen(endsAt: any): boolean
	return type(endsAt) == "number"
end

local started: Ui? = nil
local demoDone: (() -> ())? = nil

-- The training: the demo window once, after the day's summary; onDone when GOT IT is pressed (at
-- once if the window is not there).
function BankruptController.demo(onDone: () -> ())
	local ui = started
	if ui == nil then
		onDone()
		return
	end
	demoDone = onDone
	-- like a real bankrupt evening: from above to the station's gate, then the window pops up
	GameOverController.hold()
	task.delay(Config.GameOver.Closing.ApproachSeconds, function()
		UserInputService.MouseIconEnabled = true
		PanelKit.play(ui.Window, "Error")
		local seconds = Config.Economy.BailoutSeconds
		BankruptController.showDemo(ui, Bankruptcy.demoView(Config.Tutorial.BankruptDemo, seconds), Bankruptcy.demoHint(seconds))
		BankruptController.popIn(ui)
	end)
end

function BankruptController.start()
	local player = Players.LocalPlayer
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local ui = BankruptController.makeGui(Bankruptcy.offers(Config.RobuxShop))
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	started = ui

	ui.GotIt.Activated:Connect(function()
		if not BankruptController.isDemo(ui) then
			return
		end
		PanelKit.play(ui.Window, "Click")
		BankruptController.hideDemo(ui)
		GameOverController.release() -- back to the day's summary and BACK TO LOBBY
		local done = demoDone
		demoDone = nil
		if done then
			done()
		end
	end)

	for _, b in ui.Offers do
		b.Activated:Connect(function()
			if BankruptController.isDemo(ui) then
				return -- the training's demo buys nothing
			end
			local id = b:GetAttribute("ProductId")
			if type(id) == "number" and id ~= 0 then
				MarketplaceService:PromptProductPurchase(player, id)
			end
		end)
	end

	local mouseWas = UserInputService.MouseIconEnabled
	local function refresh()
		if BankruptController.isDemo(ui) then
			return -- the training's demo has its own numbers (no bail-out in training anyway)
		end
		local endsAt = dayState:GetAttribute("BailoutEndsAt")
		local open = BankruptController.isOpen(endsAt)
		if open ~= ui.Gui.Enabled then
			if open then
				mouseWas = UserInputService.MouseIconEnabled
				UserInputService.MouseIconEnabled = true
				PanelKit.play(ui.Window, "Error")
				GameOverController.hold() -- the station at its gate behind the window (already there after DayEnd)
				BankruptController.popIn(ui)
			else
				UserInputService.MouseIconEnabled = mouseWas
			end
			ui.Gui.Enabled = open
		end
		if open then
			BankruptController.draw(ui, {
				Debt = dayState:GetAttribute("Debt"),
				SecondsLeft = endsAt - workspace:GetServerTimeNow(),
				Money = dayState:GetAttribute("Money"),
				Earned = dayState:GetAttribute("EarnedToday"),
				Fine = dayState:GetAttribute("FineTonight"),
				Paid = dayState:GetAttribute("DebtPaid"),
			})
		end
	end
	dayState:GetAttributeChangedSignal("BailoutEndsAt"):Connect(refresh)
	RunService.Heartbeat:Connect(function()
		if ui.Gui.Enabled then
			refresh()
		end
	end)
	refresh()
end

return BankruptController
