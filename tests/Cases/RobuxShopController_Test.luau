-- Tests for StarterPlayerScripts.Client.RobuxShopController: the SHOP [B] button on the station's
-- screen and the shop window (PanelKit look): a tab per section, a card per product with its Robux
-- price; Buy only asks Roblox to sell (the server gives the purchase). Hidden in the training shift.
return function(t)
	local RobuxShopController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.RobuxShopController)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
	local expect = t.expect

	local FAKE = {
		Sections = { "Items", "Team" },
		Products = {
			{ Id = "Bandage", Section = "Items", Kind = "Item", ShopId = "Bandage", Name = "Bandage", Description = "Heals.", Robux = 5, ProductId = 11 },
			{ Id = "Hidden", Section = "Items", Kind = "Item", ShopId = "Tablets", Name = "Hidden", Description = "", Robux = 5, ProductId = 0 },
			{ Id = "Money", Section = "Team", Kind = "Money", Amount = 500, Name = "+500 Power Money", Description = "Team.", Robux = 25, ProductId = 22 },
		},
	}

	t.test("makeGui: a hidden STATION SHOP window, a tab per section, the mouse freed while open", function()
		local ui = RobuxShopController.makeGui(FAKE)
		expect.falsy(ui.Gui.Enabled)
		expect.equal(ui.Title.Text, "STATION SHOP")
		expect.equal(ui.Tabs.Items.Text, "ITEMS")
		expect.equal(ui.Tabs.Team.Text, "TEAM")
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("the window is drawn over the inventory slots (15), like the order terminal (30)", function()
		local ui = RobuxShopController.makeGui(FAKE)
		expect.truthy(ui.Gui.DisplayOrder >= 30)
		ui.Gui:Destroy()
	end)

	t.test("fitScale: full size on a tall screen, smaller on a short one, never tiny", function()
		expect.equal(RobuxShopController.fitScale(1080, 470), 1)
		expect.near(RobuxShopController.fitScale(465, 470), (465 - 40) / 470, 1e-6)
		expect.equal(RobuxShopController.fitScale(100, 470), 0.3)
		expect.equal(RobuxShopController.fitScale(0 / 0, 470), 1)
	end)

	-- user, 2026-12-08: on an iPhone 7 the window ran 18 px past the top and bottom: it was fitted to
	-- the whole screen (374 px), but its gui only has the 316 px under Roblox's top bar.
	t.test("fitTo: the window fits the gui's area under the top bar, not the whole screen", function()
		local ui = RobuxShopController.makeGui(FAKE)
		local update = RobuxShopController.fitTo(ui, function()
			return Vector2.new(666, 316)
		end)
		local fit = ui.Window:FindFirstChild("Fit") :: UIScale
		expect.truthy(ui.Window.Size.Y.Offset * fit.Scale <= 316)
		-- at most 85 % of the screen (user, 2026-12-08)
		expect.truthy(ui.Window.Size.Y.Offset * fit.Scale <= 0.85 * 316 + 1e-6)
		expect.equal(type(update), "function")
		ui.Gui:Destroy()
	end)

	t.test("makeButton: a SHOP [B] button on the HUD, yellow (can be pressed)", function()
		local b = RobuxShopController.makeButton()
		expect.equal(b.Button.Text, "SHOP [B]")
		expect.equal(b.Button.BackgroundColor3, Palette.HazardYellow)
		expect.falsy(b.Gui.ResetOnSpawn)
		b.Gui:Destroy()
	end)

	-- phones (user, 2026-12-08): the bars took the place under the money, so the button goes in
	-- the top row left of the day timer, shorter (no key to show)
	t.test("makeButton on a phone: a short SHOP button in the top row", function()
		local b = RobuxShopController.makeButton(true)
		expect.equal(b.Button.Text, "SHOP")
		expect.equal(b.Button.AnchorPoint, Vector2.new(1, 0))
		expect.equal(b.Button.Position.X.Scale, 0.5)
		expect.equal(b.Button.Position.Y.Offset, 12) -- level with the timer
		expect.truthy(b.Button.Size.X.Offset < 132)
		b.Gui:Destroy()
		local desk = RobuxShopController.makeButton(false)
		expect.equal(desk.Button.Position, UDim2.new(1, -16, 0, 104)) -- a computer: under the money as before
		desk.Gui:Destroy()
	end)

	t.test("phoneButtonPosition: its right edge a gap left of the timer, which grows with its text", function()
		expect.equal(RobuxShopController.phoneButtonPosition(120, 8), UDim2.new(0.5, -68, 0, 12))
		expect.equal(RobuxShopController.phoneButtonPosition(200, 8), UDim2.new(0.5, -108, 0, 12))
		expect.equal(RobuxShopController.phoneButtonPosition(0, 8), UDim2.new(0.5, -68, 0, 12)) -- a hidden timer: its least width
		expect.equal(RobuxShopController.phoneButtonPosition(0 / 0, 8), UDim2.new(0.5, -68, 0, 12))
	end)

	-- on a computer the button follows the bottom of the money panel (user, 2026-12-10: the distance
	-- and the out-of-fuel countdown made the panel taller; a fixed spot covered the countdown)
	t.test("computerButtonPosition: a gap under the money panel's bottom, in the button gui's pixels", function()
		-- panel bottom 64 px in screen space, the button gui starts at -58 (it ignores the top bar inset)
		expect.equal(RobuxShopController.computerButtonPosition(64, -58, 10), UDim2.new(1, -16, 0, 132))
		expect.equal(RobuxShopController.computerButtonPosition(43, -58, 10), UDim2.new(1, -16, 0, 111))
	end)

	t.test("computerButtonPosition: broken sizes keep the old spot under the money", function()
		expect.equal(RobuxShopController.computerButtonPosition(0 / 0, -58, 10), UDim2.new(1, -16, 0, 104))
		expect.equal(RobuxShopController.computerButtonPosition(64, math.huge, 10), UDim2.new(1, -16, 0, 104))
	end)

	t.test("showSection: a card per product for sale with name, description and the Robux price", function()
		local ui = RobuxShopController.makeGui(FAKE)
		local cards = RobuxShopController.showSection(ui, FAKE, "Items", function() end)
		expect.equal(#cards, 1) -- ProductId 0 is not shown
		expect.equal(cards[1].Name.Text, "Bandage")
		expect.equal(cards[1].Description.Text, "Heals.")
		expect.equal(cards[1].Buy.Text, "R$ 5")
		-- another tab replaces the cards
		local team = RobuxShopController.showSection(ui, FAKE, "Team", function() end)
		expect.equal(#team, 1)
		local count = 0
		for _, c in ui.List:GetChildren() do
			if c:IsA("Frame") then
				count += 1
			end
		end
		expect.equal(count, 1)
		ui.Gui:Destroy()
	end)

	t.test("showSection: the active tab is highlighted", function()
		local ui = RobuxShopController.makeGui(FAKE)
		RobuxShopController.showSection(ui, FAKE, "Team", function() end)
		expect.equal(ui.Tabs.Team.BackgroundColor3, Palette.HazardYellow)
		expect.truthy(ui.Tabs.Items.BackgroundColor3 ~= Palette.HazardYellow)
		ui.Gui:Destroy()
	end)

	t.test("buy: pressing a card's button hands its product to onBuy", function()
		local ui = RobuxShopController.makeGui(FAKE)
		local bought = nil
		local cards = RobuxShopController.showSection(ui, FAKE, "Team", function(p)
			bought = p.Id
		end)
		cards[1].press()
		expect.equal(bought, "Money")
		ui.Gui:Destroy()
	end)

	t.test("available: not in the training shift, and only when something is for sale", function()
		expect.truthy(RobuxShopController.available(false, FAKE))
		expect.falsy(RobuxShopController.available(true, FAKE))
		local none = { Sections = { "Items" }, Products = { FAKE.Products[2] } }
		expect.falsy(RobuxShopController.available(false, none))
	end)

	t.test("cursorChange: the arrow shows when the window opens, hides when it closes, else untouched", function()
		expect.equal(RobuxShopController.cursorChange(false, true), true)
		expect.equal(RobuxShopController.cursorChange(true, false), false)
		-- no change (a refresh while closed): another window's cursor is left alone
		expect.equal(RobuxShopController.cursorChange(false, false), nil)
		expect.equal(RobuxShopController.cursorChange(true, true), nil)
	end)

	t.test("the open key is B, from the config", function()
		expect.equal(Config.RobuxShop.OpenKey, Enum.KeyCode.B)
		expect.truthy(RobuxShopController.isOpenKey(Enum.KeyCode.B))
		expect.falsy(RobuxShopController.isOpenKey(Enum.KeyCode.E))
	end)
end
