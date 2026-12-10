-- Tests for ServerScriptService.Server.UpgradeServer: buying upgrades with the team's money,
-- the FacilityState attributes, the wear levels and the reset on a new round.
return function(t)
	local UpgradeServer = require(game:GetService("ServerScriptService").Server.UpgradeServer)
	local expect = t.expect

	local CFG = {
		List = {
			{ Id = "Cooling", Name = "Cooling system", Description = "", Prices = { 200, 400, 700 } },
			{ Id = "Servers", Name = "Server racks", Description = "", Prices = { 200, 400, 700 }, Wear = "Servers" },
			{ Id = "BackupGenerator", Name = "Backup generator", Description = "", Prices = { 500 } },
		},
	}

	local function fakeEconomy(money)
		local e = { balance = money }
		function e.money()
			return e.balance
		end
		function e.spend(amount)
			if amount > e.balance then
				return false
			end
			e.balance -= amount
			return true
		end
		return e
	end

	local function fakeWear()
		local w = { levels = {} }
		function w.setUpgradeLevel(id, level)
			w.levels[id] = level
		end
		return w
	end

	local function make(money)
		local facility = Instance.new("Folder")
		local economy = fakeEconomy(money)
		local wear = fakeWear()
		local api = UpgradeServer.new(facility, economy, wear, CFG)
		return api, facility, economy, wear
	end

	t.test("new publishes every upgrade at level 0", function()
		local _, facility = make(0)
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 0)
		expect.equal(facility:GetAttribute("Upgrade_Servers"), 0)
		expect.equal(facility:GetAttribute("Upgrade_BackupGenerator"), 0)
		facility:Destroy()
	end)

	t.test("buy takes the money, raises the level and publishes it", function()
		local api, facility, economy = make(1000)
		local decision, level = api.buy("Cooling", false)
		expect.equal(decision, "Ok")
		expect.equal(level, 1)
		expect.equal(economy.balance, 800)
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 1)
		expect.equal(api.level("Cooling"), 1)
		api.buy("Cooling", false)
		expect.equal(economy.balance, 400)
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 2)
		facility:Destroy()
	end)

	t.test("a wear upgrade sets the system's wear level", function()
		local api, facility, _, wear = make(1000)
		api.buy("Servers", false)
		expect.equal(wear.levels.Servers, 1)
		facility:Destroy()
	end)

	t.test("not enough money: nothing changes", function()
		local api, facility, economy = make(150)
		local decision = api.buy("Cooling", false)
		expect.equal(decision, "NotEnoughMoney")
		expect.equal(economy.balance, 150)
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 0)
		facility:Destroy()
	end)

	t.test("blackout, unknown id and the top level are refused without spending", function()
		local api, facility, economy = make(5000)
		expect.equal(api.buy("Cooling", true), "Offline")
		expect.equal(api.buy("Rocket", false), "Unknown")
		expect.equal(api.buy(nil, false), "Unknown")
		expect.equal(api.buy("BackupGenerator", false), "Ok")
		expect.equal(economy.balance, 4500)
		expect.equal(api.buy("BackupGenerator", false), "Maxed")
		expect.equal(economy.balance, 4500)
		facility:Destroy()
	end)

	-- the economy refuses (its balance changed in between): no level for free
	t.test("a refused payment gives no level", function()
		local api, facility, economy = make(1000)
		economy.spend = function()
			return false
		end
		expect.equal(api.buy("Cooling", false), "NotEnoughMoney")
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 0)
		facility:Destroy()
	end)

	-- the terminal in the Control Room and its screen

	t.test("screenText: offline in a blackout, otherwise a hint", function()
		expect.equal(UpgradeServer.screenText(true), "OFFLINE\nNo power")
		expect.equal(UpgradeServer.screenText(false), "UPGRADE TERMINAL\nPress E")
	end)

	t.test("findTerminal finds the terminal and its screen in the Control Room props", function()
		local props = Instance.new("Folder")
		local terminal = Instance.new("Part")
		terminal.Name = "UpgradeTerminal"
		terminal.Parent = props
		local screen = Instance.new("Part")
		screen.Name = "UpgradeTerminalScreen"
		screen.Parent = props
		local foundTerminal, foundScreen = UpgradeServer.findTerminal(props)
		expect.equal(foundTerminal, terminal)
		expect.equal(foundScreen, screen)
		props:Destroy()
	end)

	t.test("findTerminal is nil without the terminal", function()
		expect.equal(UpgradeServer.findTerminal(nil), nil)
		local props = Instance.new("Folder")
		expect.equal(UpgradeServer.findTerminal(props), nil)
		props:Destroy()
	end)

	t.test("reset puts everything back to 0, wear levels too", function()
		local api, facility, _, wear = make(5000)
		api.buy("Cooling", false)
		api.buy("Servers", false)
		api.buy("BackupGenerator", false)
		api.reset()
		expect.equal(facility:GetAttribute("Upgrade_Cooling"), 0)
		expect.equal(facility:GetAttribute("Upgrade_BackupGenerator"), 0)
		expect.equal(wear.levels.Servers, 0)
		expect.equal(api.level("Servers"), 0)
		facility:Destroy()
	end)
end
