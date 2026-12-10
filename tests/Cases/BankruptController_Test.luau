-- Tests for StarterPlayerScripts.Client.BankruptController: the STATION BANKRUPT window (user,
-- 2026-12-07). Shown to everyone while DayState.BailoutEndsAt is set: the debt, a countdown and a
-- button per team money product (Robux). It only opens Roblox's purchase prompt; the server decides.
return function(t)
	local BankruptController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.BankruptController)
	local expect = t.expect

	local OFFERS = {
		{ Id = "Small", Kind = "Money", Amount = 500, Robux = 25, ProductId = 22 },
		{ Id = "Big", Kind = "Money", Amount = 1500, Robux = 59, ProductId = 33 },
	}

	t.test("makeGui: a hidden window with the debt, a countdown and a button per offer", function()
		local ui = BankruptController.makeGui(OFFERS)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Debt:IsA("TextLabel"))
		expect.truthy(ui.Countdown:IsA("TextLabel"))
		expect.equal(#ui.Offers, 2)
		expect.equal(ui.Offers[1].Text, "+500 POWER MONEY  ·  R$ 25")
		ui.Gui:Destroy()
	end)

	-- over the end-of-day screen (35) and the dead player's screen (40), under the shift's end (50)
	t.test("makeGui: drawn over the day summary and the dead screen", function()
		local ui = BankruptController.makeGui(OFFERS)
		expect.truthy(ui.Gui.DisplayOrder > 40 and ui.Gui.DisplayOrder < 50)
		ui.Gui:Destroy()
	end)

	-- nobody may close it: it is the team's last chance; the buttons free the mouse in first person
	t.test("makeGui: no close button, the buttons free the mouse", function()
		local ui = BankruptController.makeGui(OFFERS)
		expect.falsy(ui.Close.Visible)
		for _, b in ui.Offers do
			expect.truthy(b.Modal)
		end
		ui.Gui:Destroy()
	end)

	t.test("makeGui without offers still shows the debt", function()
		local ui = BankruptController.makeGui({})
		expect.equal(#ui.Offers, 0)
		ui.Gui:Destroy()
	end)

	t.test("draw: the debt, where it comes from and the time left", function()
		local ui = BankruptController.makeGui(OFFERS)
		BankruptController.draw(ui, { Debt = 330, SecondsLeft = 16.2, Money = 80, Earned = 210, Fine = 620 })
		expect.equal(ui.Debt.Text, "DEBT: 330 Power Money")
		expect.equal(ui.Breakdown.Text, "Balance 80 + earned 210 - fines 620 = -330")
		expect.equal(ui.Countdown.Text, "The station closes in 17 s")
		BankruptController.draw(ui, {})
		expect.equal(ui.Debt.Text, "DEBT: --")
		expect.equal(ui.Breakdown.Text, "")
		expect.equal(ui.Countdown.Text, "")
		ui.Gui:Destroy()
	end)

	t.test("isOpen: only while BailoutEndsAt is a number", function()
		expect.truthy(BankruptController.isOpen(123))
		expect.falsy(BankruptController.isOpen(nil))
		expect.falsy(BankruptController.isOpen("x"))
	end)
	-- the training's demo (user, 2026-12-07): after sleeping the window shows once with made-up
	-- numbers; the buttons buy nothing, GOT IT closes it
	t.test("makeGui: a hidden GOT IT button", function()
		local ui = BankruptController.makeGui(OFFERS)
		expect.truthy(ui.GotIt:IsA("TextButton"))
		expect.falsy(ui.GotIt.Visible)
		expect.equal(ui.GotIt.Text, "GOT IT")
		ui.Gui:Destroy()
	end)

	t.test("showDemo: open, made-up numbers, the buttons buy nothing, GOT IT shown; hideDemo undoes it", function()
		local ui = BankruptController.makeGui(OFFERS)
		local hintBefore = (ui.Window:FindFirstChild("Hint") :: TextLabel).Text
		BankruptController.showDemo(ui, { Debt = 330, SecondsLeft = 20, Money = 80, Earned = 210, Fine = 620 }, "Training demo")
		expect.truthy(ui.Gui.Enabled)
		expect.truthy(BankruptController.isDemo(ui))
		expect.equal(ui.Debt.Text, "DEBT: 330 Power Money")
		expect.equal(ui.Countdown.Text, "The station closes in 20 s")
		expect.truthy(ui.GotIt.Visible)
		expect.truthy(ui.GotIt.Modal)
		expect.equal((ui.Window:FindFirstChild("Hint") :: TextLabel).Text, "Training demo")
		for _, b in ui.Offers do
			expect.falsy(b.Active)
		end
		BankruptController.hideDemo(ui)
		expect.falsy(ui.Gui.Enabled)
		expect.falsy(BankruptController.isDemo(ui))
		expect.falsy(ui.GotIt.Visible)
		expect.equal((ui.Window:FindFirstChild("Hint") :: TextLabel).Text, hintBefore)
		for _, b in ui.Offers do
			expect.truthy(b.Active)
		end
		ui.Gui:Destroy()
	end)
	-- the window pops up (user, 2026-12-07: after the camera reaches the gate)
	t.test("popIn: the window grows from small to its size", function()
		local ui = BankruptController.makeGui(OFFERS)
		local pop = ui.Window:FindFirstChild("Pop") :: UIScale
		expect.truthy(pop ~= nil and pop:IsA("UIScale"))
		expect.equal(pop.Scale, 1)
		local tween = BankruptController.popIn(ui)
		expect.truthy(pop.Scale < 1)
		expect.truthy(tween:IsA("Tween"))
		tween:Cancel()
		ui.Gui:Destroy()
	end)

	-- phones (user, 2026-12-08): the window grows only to the size that fits the screen
	t.test("popIn on a small screen grows to the size that fits", function()
		local GameWindow = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.GameWindow)
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local ui = BankruptController.makeGui(OFFERS)
		local area = Vector2.new(800, 300)
		local size = Vector2.new(ui.Window.Size.X.Offset, ui.Window.Size.Y.Offset)
		local target = GameWindow.fitScale(size, area, Config.PanelUi.FitMargin, Config.PanelUi.MaxScreenShare)
		expect.truthy(target < 1)
		local tween = BankruptController.popIn(ui, area)
		tween.Completed:Wait()
		local pop = ui.Window:FindFirstChild("Pop") :: UIScale
		expect.near(pop.Scale, target, 1e-3)
		ui.Gui:Destroy()
	end)
	-- buying more than once (user, 2026-12-07): a purchase that leaves a debt starts the 20 s again and
	-- the window says how much is paid and how much is still needed
	t.test("draw: after a part is paid, the progress line and the button that pays the rest", function()
		local ui = BankruptController.makeGui(OFFERS)
		BankruptController.draw(ui, { Debt = 309, Paid = 500, SecondsLeft = 20, Money = 500, Earned = 30, Fine = 839 })
		expect.equal(ui.Progress.Text, "Paid 500 · still needed 309")
		expect.truthy(ui.Progress.Visible)
		expect.truthy(ui.Offers[1]:GetAttribute("Covers"))
		expect.falsy(ui.Offers[2]:GetAttribute("Covers"))
		expect.truthy((ui.Offers[1]:FindFirstChild("Covers") :: Frame).Visible)
		expect.falsy((ui.Offers[2]:FindFirstChild("Covers") :: Frame).Visible)
		-- nothing paid yet: no line, no highlight
		BankruptController.draw(ui, { Debt = 809, SecondsLeft = 20 })
		expect.falsy(ui.Progress.Visible)
		expect.falsy(ui.Offers[1]:GetAttribute("Covers"))
		expect.falsy(ui.Offers[2]:GetAttribute("Covers"))
		ui.Gui:Destroy()
	end)
end
