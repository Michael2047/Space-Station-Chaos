-- Tests for ReplicatedStorage.Shared.Wear: wear and tear of the facility systems and the
-- Maintenance Diagnostic Panel text.
return function(t)
	local Wear = require(game:GetService("ReplicatedStorage").Shared.Wear)
	local expect = t.expect

	-- the tiers of difficulty (Shared.Difficulty): a new one every 3 days
	local DIFFICULTY = {
		DaysPerTier = 3,
		QuotaSpread = 0.1,
		Tiers = {
			{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
			{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
			{ Name = "NIGHTMARE", Wear = 3, Heat = 1.8, Fire = 0.7, Quota = 70000, MandatoryPicks = 4 },
		},
	}
	local CFG = {
		SafeBelow = 50,
		BreakChanceAtFull = 0.02,
		Difficulty = DIFFICULTY,
		UpgradeSlowdown = 0.25,
		WarningFrom = 50,
		DangerFrom = 80,
		PowerMultiplierAtZero = 0.5,
		PowerMultiplierAtFull = 2,
	}
	local SERVERS = { Id = "Servers", Label = "Servers", SecondsToFull = 400 }
	local POWER = { Id = "Power", Label = "Power grid", SecondsToFull = 1200 }

	-- dayMultiplier: wear gets faster with the tier of difficulty (user, 2026-12-07: in steps)

	t.test("dayMultiplier is the tier's Wear: 1 on days 1-3, then a step every 3 days", function()
		expect.near(Wear.dayMultiplier(1, CFG), 1)
		expect.near(Wear.dayMultiplier(3, CFG), 1)
		expect.near(Wear.dayMultiplier(4, CFG), 1.5)
		expect.near(Wear.dayMultiplier(7, CFG), 3)
		expect.near(Wear.dayMultiplier(70, CFG), 3)
	end)

	t.test("dayMultiplier treats odd days as day 1", function()
		expect.near(Wear.dayMultiplier(0, CFG), 1)
		expect.near(Wear.dayMultiplier(-3, CFG), 1)
		expect.near(Wear.dayMultiplier(nil, CFG), 1)
		expect.near(Wear.dayMultiplier(0 / 0, CFG), 1)
	end)

	-- upgradeMultiplier: every upgrade level slows wear down (shop comes later)

	t.test("upgradeMultiplier is 1 without upgrades and smaller for every level", function()
		expect.near(Wear.upgradeMultiplier(0, CFG), 1)
		expect.near(Wear.upgradeMultiplier(1, CFG), 0.75)
		expect.near(Wear.upgradeMultiplier(2, CFG), 0.5625)
	end)

	t.test("upgradeMultiplier treats odd levels as 0", function()
		expect.near(Wear.upgradeMultiplier(-1, CFG), 1)
		expect.near(Wear.upgradeMultiplier(nil, CFG), 1)
		expect.near(Wear.upgradeMultiplier(0 / 0, CFG), 1)
	end)

	-- ratePerSecond: % of wear per second

	t.test("ratePerSecond fills the system in SecondsToFull on day 1", function()
		expect.near(Wear.ratePerSecond(SERVERS, 1, 0, 1, CFG), 100 / 400)
	end)

	t.test("ratePerSecond is faster on later days and slower with upgrades", function()
		expect.near(Wear.ratePerSecond(SERVERS, 4, 0, 1, CFG), 1.5 * 100 / 400) -- day 4: HARD, x1.5
		expect.near(Wear.ratePerSecond(SERVERS, 1, 1, 1, CFG), 0.75 * 100 / 400)
	end)

	t.test("ratePerSecond follows the reactor power multiplier for every system", function()
		expect.near(Wear.ratePerSecond(SERVERS, 1, 0, 2, CFG), 2 * 100 / 400)
		expect.near(Wear.ratePerSecond(POWER, 1, 0, 0.5, CFG), 0.5 * 100 / 1200)
	end)

	t.test("ratePerSecond treats a broken power multiplier as 1", function()
		expect.near(Wear.ratePerSecond(SERVERS, 1, 0, 0 / 0, CFG), 100 / 400)
		expect.near(Wear.ratePerSecond(SERVERS, 1, 0, nil, CFG), 100 / 400)
		expect.near(Wear.ratePerSecond(SERVERS, 1, 0, -3, CFG), 100 / 400)
	end)

	-- powerMultiplier: the reactor's power setting (0..1) -> x0.5 at 0 %, x1 at 50 %, x2 at 100 %

	t.test("powerMultiplier goes x0.5 -> x1 -> x2", function()
		expect.near(Wear.powerMultiplier(0, CFG), 0.5)
		expect.near(Wear.powerMultiplier(0.5, CFG), 1)
		expect.near(Wear.powerMultiplier(1, CFG), 2)
		expect.truthy(Wear.powerMultiplier(0.7, CFG) > 1 and Wear.powerMultiplier(0.7, CFG) < 2)
	end)

	t.test("powerMultiplier clamps and treats broken settings as 50 %", function()
		expect.near(Wear.powerMultiplier(5, CFG), 2)
		expect.near(Wear.powerMultiplier(-1, CFG), 0.5)
		expect.near(Wear.powerMultiplier(nil, CFG), 1)
		expect.near(Wear.powerMultiplier(0 / 0, CFG), 1)
	end)

	t.test("the overload rule is gone", function()
		expect.equal((Wear :: any).isOverloaded, nil)
	end)

	-- breakChance: safe below SafeBelow, then rising, certain at 100

	t.test("breakChance is 0 below SafeBelow", function()
		expect.equal(Wear.breakChance(0, 1, CFG), 0)
		expect.equal(Wear.breakChance(49.9, 1, CFG), 0)
		expect.equal(Wear.breakChance(50, 1, CFG), 0)
	end)

	t.test("breakChance rises between SafeBelow and 100", function()
		local at75 = Wear.breakChance(75, 1, CFG)
		local at95 = Wear.breakChance(95, 1, CFG)
		expect.truthy(at75 > 0)
		expect.truthy(at95 > at75)
		expect.truthy(at95 < 1)
		-- at 75 % (halfway to 100) the chance per second is a quarter of BreakChanceAtFull
		expect.near(at75, 1 - math.exp(-0.02 * 0.25))
	end)

	t.test("breakChance is certain at 100", function()
		expect.equal(Wear.breakChance(100, 0.5, CFG), 1)
	end)

	t.test("breakChance is 0 for no time or broken input (below 100)", function()
		expect.equal(Wear.breakChance(80, 0, CFG), 0)
		expect.equal(Wear.breakChance(80, 0 / 0, CFG), 0)
		expect.equal(Wear.breakChance(0 / 0, 1, CFG), 0)
	end)

	-- level: color of a row on the panel

	t.test("level by wear and broken state", function()
		expect.equal(Wear.level(10, false, CFG), "Normal")
		expect.equal(Wear.level(50, false, CFG), "Warning")
		expect.equal(Wear.level(79, false, CFG), "Warning")
		expect.equal(Wear.level(80, false, CFG), "Danger")
		expect.equal(Wear.level(10, true, CFG), "Broken")
		expect.equal(Wear.level(nil, false, CFG), "Unknown")
	end)

	-- bar: a text bar of 10 cells

	t.test("bar fills one cell per 10 %", function()
		expect.equal(Wear.bar(0), string.rep("-", 10))
		expect.equal(Wear.bar(45), string.rep("#", 4) .. string.rep("-", 6))
		expect.equal(Wear.bar(100), string.rep("#", 10))
		expect.equal(Wear.bar(150), string.rep("#", 10))
		expect.equal(Wear.bar(nil), string.rep("-", 10))
	end)

	-- rowText: one line of the panel

	t.test("rowText shows the name, bar and percent", function()
		local text = Wear.rowText("Servers", 45.6, false)
		expect.truthy(text:find("SERVERS", 1, true))
		expect.truthy(text:find("45%", 1, true))
		expect.truthy(text:find("[####------]", 1, true))
	end)

	t.test("rowText says BROKEN for a broken system", function()
		expect.truthy(Wear.rowText("Ventilation", 100, true):find("BROKEN", 1, true))
	end)

	t.test("rowText shows -- for a system without data", function()
		expect.truthy(Wear.rowText("Power grid", nil, false):find("--", 1, true))
	end)

	-- the whole facility: newState / step / markBroken / repaired / reset

	local SYSTEMS = { SERVERS, POWER }
	local function never(): number
		return 0.999999
	end
	local function always(): number
		return 0
	end

	t.test("newState starts every system at 0 %, working, without upgrades and not active", function()
		local s = Wear.newState(SYSTEMS)
		expect.equal(s.Wear.Servers, 0)
		expect.equal(s.Wear.Power, 0)
		expect.falsy(s.Broken.Servers)
		expect.equal(s.Upgrades.Servers, 0)
		expect.falsy(s.Active.Servers) -- a system counts only once its server registers it
	end)

	t.test("step wears only active, working systems", function()
		local s = Wear.newState(SYSTEMS)
		s.Active.Servers = true
		Wear.step(s, SYSTEMS, 40, 1, 1, never, CFG)
		expect.near(s.Wear.Servers, 10) -- 100 % in 400 s
		expect.equal(s.Wear.Power, 0) -- not registered
		s.Broken.Servers = true
		Wear.step(s, SYSTEMS, 40, 1, 1, never, CFG)
		expect.near(s.Wear.Servers, 10) -- broken systems do not wear further
	end)

	t.test("step uses the day and the power multiplier", function()
		local s = Wear.newState(SYSTEMS)
		s.Active.Power = true
		Wear.step(s, SYSTEMS, 12, 4, 2, never, CFG) -- day 4: x1.5, power x2
		expect.near(s.Wear.Power, 12 * 1.5 * 2 * 100 / 1200)
	end)

	-- a higher power setting also makes breakdowns more likely (same wear, more chance)
	t.test("step breaks more often at a higher power multiplier", function()
		local chance = Wear.breakChance(75, 1, CFG)
		local function rollJustAbove()
			return chance * 1.5 -- misses at x1, hits at x2
		end
		local calm = Wear.newState(SYSTEMS)
		calm.Active.Servers = true
		calm.Wear.Servers = 75
		expect.deepEqual(Wear.step(calm, { { Id = "Servers", Label = "S", SecondsToFull = 1e12 } }, 1, 1, 1, rollJustAbove, CFG), {})
		local hot = Wear.newState(SYSTEMS)
		hot.Active.Servers = true
		hot.Wear.Servers = 75
		expect.deepEqual(Wear.step(hot, { { Id = "Servers", Label = "S", SecondsToFull = 1e12 } }, 1, 1, 2, rollJustAbove, CFG), { "Servers" })
	end)

	t.test("step breaks a system when the roll is below the chance and returns it", function()
		local s = Wear.newState(SYSTEMS)
		s.Active.Servers = true
		s.Wear.Servers = 90
		local broke = Wear.step(s, SYSTEMS, 1, 1, 1, always, CFG)
		expect.deepEqual(broke, { "Servers" })
		expect.truthy(s.Broken.Servers)
	end)

	t.test("step never breaks a system in the safe zone", function()
		local s = Wear.newState(SYSTEMS)
		s.Active.Servers = true
		s.Wear.Servers = 10
		expect.deepEqual(Wear.step(s, SYSTEMS, 1, 1, 1, always, CFG), {})
		expect.falsy(s.Broken.Servers)
	end)

	t.test("step always breaks a system that reaches 100 %", function()
		local s = Wear.newState(SYSTEMS)
		s.Active.Servers = true
		s.Wear.Servers = 99.9
		expect.deepEqual(Wear.step(s, SYSTEMS, 1, 1, 1, never, CFG), { "Servers" })
	end)

	t.test("markBroken shows the system as broken at 100 %", function()
		local s = Wear.newState(SYSTEMS)
		Wear.markBroken(s, "Power")
		expect.truthy(s.Broken.Power)
		expect.equal(s.Wear.Power, 100)
	end)

	t.test("repaired sets the system back to 0 % and working", function()
		local s = Wear.newState(SYSTEMS)
		Wear.markBroken(s, "Power")
		Wear.repaired(s, "Power")
		expect.falsy(s.Broken.Power)
		expect.equal(s.Wear.Power, 0)
	end)

	t.test("markBroken and repaired ignore unknown systems", function()
		local s = Wear.newState(SYSTEMS)
		Wear.markBroken(s, "Toaster")
		Wear.repaired(s, "Toaster")
		expect.equal(s.Wear.Toaster, nil)
		expect.equal(s.Broken.Toaster, nil)
	end)

	t.test("reset puts every system back to 0 % and working (new round), keeps upgrades", function()
		local s = Wear.newState(SYSTEMS)
		s.Wear.Servers = 70
		s.Upgrades.Servers = 2
		Wear.markBroken(s, "Power")
		Wear.reset(s)
		expect.equal(s.Wear.Servers, 0)
		expect.equal(s.Wear.Power, 0)
		expect.falsy(s.Broken.Power)
		expect.equal(s.Upgrades.Servers, 2)
	end)
end
