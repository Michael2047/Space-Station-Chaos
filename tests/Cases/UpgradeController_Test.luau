-- Tests for StarterPlayerScripts.Client.UpgradeController: the upgrade terminal window.
return function(t)
	local UpgradeController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.UpgradeController)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	local function zeroLevels()
		local levels = {}
		for _, def in Config.Upgrades.List do
			levels[def.Id] = 0
		end
		return levels
	end

	local function buyButtons(ui)
		local buttons = {}
		for _, d in ui.List:GetDescendants() do
			if d:IsA("TextButton") then
				buttons[d:GetAttribute("UpgradeId")] = d
			end
		end
		return buttons
	end

	t.test("makeGui builds a hidden window", function()
		local ui = UpgradeController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.List:IsA("ScrollingFrame"))
		ui.Gui:Destroy()
	end)

	-- First person locks the mouse; the open window must free it (a Modal button does that).
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = UpgradeController.makeGui()
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("show draws a buy button with the price for every upgrade", function()
		local ui = UpgradeController.makeGui()
		UpgradeController.show(ui, { Levels = zeroLevels(), Money = 1000, Blackout = false })
		local buttons = buyButtons(ui)
		for _, def in Config.Upgrades.List do
			expect.truthy(buttons[def.Id] ~= nil)
			expect.equal(buttons[def.Id].Text, "BUY ⚡ " .. def.Prices[1])
		end
		ui.Gui:Destroy()
	end)

	t.test("a maxed upgrade shows MAX, too expensive shows only the price", function()
		local ui = UpgradeController.makeGui()
		local levels = zeroLevels()
		levels.BackupGenerator = 1
		UpgradeController.show(ui, { Levels = levels, Money = 0, Blackout = false })
		local buttons = buyButtons(ui)
		expect.equal(buttons.BackupGenerator.Text, "MAX")
		expect.equal(buttons.Cooling.Text, "⚡ 200")
		ui.Gui:Destroy()
	end)

	t.test("show draws again without piling up cards", function()
		local ui = UpgradeController.makeGui()
		UpgradeController.show(ui, { Levels = zeroLevels(), Money = 0 })
		UpgradeController.show(ui, { Levels = zeroLevels(), Money = 0 })
		local cards = 0
		for _, child in ui.List:GetChildren() do
			if child:IsA("Frame") then
				cards += 1
			end
		end
		expect.equal(cards, #Config.Upgrades.List)
		ui.Gui:Destroy()
	end)

	t.test("pressing an affordable upgrade calls OnBuy with its id", function()
		local ui = UpgradeController.makeGui()
		local bought = nil
		UpgradeController.show(ui, {
			Levels = zeroLevels(),
			Money = 1000,
			OnBuy = function(id)
				bought = id
			end,
		})
		UpgradeController.press(buyButtons(ui).Cooling)
		expect.equal(bought, "Cooling")
		ui.Gui:Destroy()
	end)

	t.test("pressing an upgrade you cannot afford sends nothing", function()
		local ui = UpgradeController.makeGui()
		local bought = nil
		UpgradeController.show(ui, {
			Levels = zeroLevels(),
			Money = 10,
			OnBuy = function(id)
				bought = id
			end,
		})
		UpgradeController.press(buyButtons(ui).Cooling)
		expect.equal(bought, nil)
		ui.Gui:Destroy()
	end)

	t.test("show works without levels (all at level 0)", function()
		local ui = UpgradeController.makeGui()
		UpgradeController.show(ui, {})
		expect.truthy(buyButtons(ui).Cooling ~= nil)
		ui.Gui:Destroy()
	end)

	t.test("balanceText", function()
		expect.equal(UpgradeController.balanceText(1234), "Balance: ⚡ " .. require(game:GetService("ReplicatedStorage").Shared.Economy).formatMoney(1234))
	end)
end
