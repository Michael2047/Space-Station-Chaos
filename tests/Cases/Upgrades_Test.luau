-- Tests for ReplicatedStorage.Shared.Upgrades: levels, prices and the server's check before a purchase.
return function(t)
	local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Upgrades)
	local expect = t.expect

	local CFG = {
		List = {
			{ Id = "Cooling", Name = "Cooling system", Description = "Cools better.", Prices = { 200, 400, 700 } },
			{ Id = "Servers", Name = "Server racks", Description = "Wear slower.", Prices = { 200, 400, 700 }, Wear = "Servers" },
			{ Id = "BackupGenerator", Name = "Backup generator", Description = "Pumps in a blackout.", Prices = { 500 } },
		},
	}

	-- find / maxLevel

	t.test("find by id", function()
		expect.equal(Upgrades.find("Cooling", CFG).Name, "Cooling system")
		expect.equal(Upgrades.find("Rocket", CFG), nil)
		expect.equal(Upgrades.find(nil, CFG), nil)
		expect.equal(Upgrades.find(5, CFG), nil)
	end)

	t.test("maxLevel is the number of prices", function()
		expect.equal(Upgrades.maxLevel(Upgrades.find("Cooling", CFG)), 3)
		expect.equal(Upgrades.maxLevel(Upgrades.find("BackupGenerator", CFG)), 1)
	end)

	-- newLevels: every upgrade at level 0

	t.test("newLevels puts every upgrade at 0", function()
		expect.deepEqual(Upgrades.newLevels(CFG), { Cooling = 0, Servers = 0, BackupGenerator = 0 })
	end)

	-- nextPrice: the price of the next level, nil when maxed

	t.test("nextPrice goes up level by level and is nil at the top", function()
		local def = Upgrades.find("Cooling", CFG)
		expect.equal(Upgrades.nextPrice(def, 0), 200)
		expect.equal(Upgrades.nextPrice(def, 1), 400)
		expect.equal(Upgrades.nextPrice(def, 2), 700)
		expect.equal(Upgrades.nextPrice(def, 3), nil)
		expect.equal(Upgrades.nextPrice(def, 10), nil)
	end)

	t.test("nextPrice treats a broken level as 0", function()
		local def = Upgrades.find("Cooling", CFG)
		expect.equal(Upgrades.nextPrice(def, nil), 200)
		expect.equal(Upgrades.nextPrice(def, -2), 200)
		expect.equal(Upgrades.nextPrice(def, 0 / 0), 200)
	end)

	-- canBuy: the server's check before taking the money

	t.test("canBuy: ok with enough money", function()
		expect.equal(Upgrades.canBuy("Cooling", Upgrades.newLevels(CFG), 200, false, CFG), "Ok")
	end)

	t.test("canBuy: not enough money", function()
		expect.equal(Upgrades.canBuy("Cooling", Upgrades.newLevels(CFG), 199, false, CFG), "NotEnoughMoney")
		expect.equal(Upgrades.canBuy("Cooling", Upgrades.newLevels(CFG), 0 / 0, false, CFG), "NotEnoughMoney")
		expect.equal(Upgrades.canBuy("Cooling", Upgrades.newLevels(CFG), nil, false, CFG), "NotEnoughMoney")
	end)

	t.test("canBuy: the top level cannot be bought again", function()
		local levels = Upgrades.newLevels(CFG)
		levels.BackupGenerator = 1
		expect.equal(Upgrades.canBuy("BackupGenerator", levels, 9999, false, CFG), "Maxed")
	end)

	t.test("canBuy: unknown upgrade", function()
		expect.equal(Upgrades.canBuy("Rocket", Upgrades.newLevels(CFG), 9999, false, CFG), "Unknown")
		expect.equal(Upgrades.canBuy({}, Upgrades.newLevels(CFG), 9999, false, CFG), "Unknown")
	end)

	t.test("canBuy: the terminal is offline in a blackout", function()
		expect.equal(Upgrades.canBuy("Cooling", Upgrades.newLevels(CFG), 9999, true, CFG), "Offline")
	end)

	-- buy: one level up (the caller already checked canBuy and took the money)

	t.test("buy raises the level by one and returns it", function()
		local levels = Upgrades.newLevels(CFG)
		expect.equal(Upgrades.buy(levels, "Cooling", CFG), 1)
		expect.equal(Upgrades.buy(levels, "Cooling", CFG), 2)
		expect.equal(levels.Cooling, 2)
		expect.equal(levels.Servers, 0)
	end)

	t.test("buy never goes above the top level", function()
		local levels = Upgrades.newLevels(CFG)
		Upgrades.buy(levels, "BackupGenerator", CFG)
		expect.equal(Upgrades.buy(levels, "BackupGenerator", CFG), 1)
		expect.equal(levels.BackupGenerator, 1)
	end)

	t.test("buy ignores an unknown upgrade", function()
		local levels = Upgrades.newLevels(CFG)
		expect.equal(Upgrades.buy(levels, "Rocket", CFG), nil)
		expect.equal(levels.Rocket, nil)
	end)

	-- texts in the Upgrades tab

	t.test("levelText", function()
		expect.equal(Upgrades.levelText(0, 3), "Level 0/3")
		expect.equal(Upgrades.levelText(3, 3), "Level 3/3")
		expect.equal(Upgrades.levelText(0, 1), "Not installed")
		expect.equal(Upgrades.levelText(1, 1), "Installed")
	end)

	t.test("buttonText shows the price, MAX, or why it cannot be bought", function()
		expect.equal(Upgrades.buttonText("Ok", 200), "BUY ⚡ 200")
		expect.equal(Upgrades.buttonText("NotEnoughMoney", 400), "⚡ 400")
		expect.equal(Upgrades.buttonText("Maxed", nil), "MAX")
		expect.equal(Upgrades.buttonText("Offline", 200), "OFFLINE")
	end)

	t.test("resultText explains a failed purchase", function()
		expect.equal(Upgrades.resultText("NotEnoughMoney"), "Not enough Power Money")
		expect.equal(Upgrades.resultText("Maxed"), "Already at the top level")
		expect.equal(Upgrades.resultText("Offline"), "OFFLINE: no power")
		expect.equal(Upgrades.resultText("Unknown"), "Unknown upgrade")
	end)

	-- attribute names on FacilityState (the reactor and the shop window read them)

	t.test("attributeName", function()
		expect.equal(Upgrades.attributeName("Cooling"), "Upgrade_Cooling")
	end)

	-- readLevel: a level read back from an attribute (anything else = 0)

	t.test("readLevel cleans whatever is in the attribute", function()
		expect.equal(Upgrades.readLevel(2), 2)
		expect.equal(Upgrades.readLevel(nil), 0)
		expect.equal(Upgrades.readLevel("3"), 0)
		expect.equal(Upgrades.readLevel(-1), 0)
		expect.equal(Upgrades.readLevel(0 / 0), 0)
		expect.equal(Upgrades.readLevel(1.7), 1)
	end)
end
