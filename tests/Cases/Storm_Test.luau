-- Tests for ReplicatedStorage.Shared.Storm: solar storms, the radiation from outside (user,
-- 2026-12-14): random, with a warning, more often near Jupiter and Saturn; the crew hides in Crew
-- Quarters or raises the shields (the ship flies slower while they are up).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Storm = require(ReplicatedStorage.Shared.Storm)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local CFG = {
		MinGapSeconds = 100,
		MaxGapSeconds = 200,
		StormyGapShare = 0.5,
		NearShare = 0.25,
		WarningSeconds = 25,
		StormSeconds = 30,
		Rate = 2.5,
		ShieldSpeedShare = 0.5,
	}

	-- step: calm -> warning -> storm -> calm

	t.test("step: a storm comes after the rolled gap, with a warning first", function()
		local s = Storm.newState()
		expect.equal(Storm.step(s, 1000, true, false, 0.5, CFG), nil) -- the gap starts: 150 s
		expect.equal(Storm.step(s, 1149, true, false, 0.5, CFG), nil)
		expect.equal(Storm.step(s, 1150, true, false, 0.5, CFG), "Warning")
		expect.equal(s.Phase, "Warning")
		expect.equal(s.EndsAt, 1175)
		expect.equal(Storm.step(s, 1174, true, false, 0.5, CFG), nil)
		expect.equal(Storm.step(s, 1175, true, false, 0.5, CFG), "Storm")
		expect.equal(s.EndsAt, 1205)
		expect.equal(Storm.step(s, 1205, true, false, 0, CFG), "Over")
		expect.equal(s.Phase, "Calm")
		expect.equal(s.EndsAt, nil)
		expect.equal(Storm.step(s, 1304, true, false, 0, CFG), nil) -- the next gap: 100 s
		expect.equal(Storm.step(s, 1305, true, false, 0, CFG), "Warning")
	end)

	t.test("step: near a stormy planet the gap is shorter, also when the ship arrives during it", function()
		local s = Storm.newState()
		Storm.step(s, 0, true, false, 0, CFG) -- 100 s
		expect.equal(Storm.step(s, 60, true, false, 0, CFG), nil)
		expect.equal(Storm.step(s, 60, true, true, 0, CFG), "Warning")
	end)

	t.test("step: the cycle ends, the storm is cancelled and the next gap starts from the morning", function()
		local s = Storm.newState()
		Storm.step(s, 0, true, false, 0, CFG)
		Storm.step(s, 100, true, false, 0, CFG)
		expect.equal(Storm.step(s, 110, false, false, 0, CFG), "Cancelled")
		expect.equal(s.Phase, "Calm")
		expect.equal(Storm.step(s, 111, false, false, 0, CFG), nil) -- once
		expect.equal(Storm.step(s, 500, true, false, 0, CFG), nil)
		expect.equal(Storm.step(s, 599, true, false, 0, CFG), nil)
		expect.equal(Storm.step(s, 600, true, false, 0, CFG), "Warning")
	end)

	t.test("step: a broken roll is the longest gap", function()
		local s = Storm.newState()
		Storm.step(s, 0, true, false, 0 / 0, CFG)
		expect.equal(Storm.step(s, 199, true, false, 0, CFG), nil)
		expect.equal(Storm.step(s, 200, true, false, 0, CFG), "Warning")
	end)

	t.test("force: the warning starts at once, not on top of a running storm", function()
		local s = Storm.newState()
		expect.truthy(Storm.force(s, 50, CFG))
		expect.equal(s.Phase, "Warning")
		expect.equal(s.EndsAt, 75)
		expect.falsy(Storm.force(s, 60, CFG))
		expect.equal(s.EndsAt, 75)
	end)

	-- isStormy: within NearShare of the distance of a planet marked Stormy

	t.test("isStormy: around a stormy planet only", function()
		local route = { Planets = { { Name = "Mars", Distance = 100 }, { Name = "Jupiter", Distance = 1000, Stormy = true } } }
		expect.truthy(Storm.isStormy(1000, route, CFG))
		expect.truthy(Storm.isStormy(750, route, CFG))
		expect.truthy(Storm.isStormy(1250, route, CFG))
		expect.falsy(Storm.isStormy(749, route, CFG))
		expect.falsy(Storm.isStormy(1251, route, CFG))
		expect.falsy(Storm.isStormy(100, route, CFG))
		expect.falsy(Storm.isStormy(nil, route, CFG))
		expect.falsy(Storm.isStormy(1000, {}, CFG))
	end)

	-- rate: % per second on a player

	t.test("rate: only in the storm, not in the shelter, not behind the shields", function()
		expect.equal(Storm.rate("Storm", false, false, CFG), 2.5)
		expect.equal(Storm.rate("Storm", true, false, CFG), 0)
		expect.equal(Storm.rate("Storm", false, true, CFG), 0)
		expect.equal(Storm.rate("Warning", false, false, CFG), 0)
		expect.equal(Storm.rate("Calm", false, false, CFG), 0)
		expect.equal(Storm.rate(nil, false, false, CFG), 0)
	end)

	t.test("thrustShare: the shields take part of the engine's energy", function()
		expect.equal(Storm.thrustShare(false, CFG), 1)
		expect.equal(Storm.thrustShare(true, CFG), 0.5)
		expect.equal(Storm.thrustShare(nil, CFG), 1)
	end)

	-- toggleShields: the button on the Bridge; no power, no shields

	t.test("toggleShields: up, down, refused in a blackout", function()
		expect.equal(Storm.toggleShields(false, false), "Up")
		expect.equal(Storm.toggleShields(true, false), "Down")
		expect.equal(Storm.toggleShields(false, true), "NoPower")
		expect.equal(Storm.toggleShields(true, true), "NoPower")
	end)

	-- texts

	t.test("bannerText: what is coming and what to do", function()
		expect.equal(Storm.bannerText("Warning", 20.4, false), "SOLAR STORM IN 0:21: HIDE IN CREW QUARTERS")
		expect.equal(Storm.bannerText("Storm", 12, false), "SOLAR STORM 0:12: STAY IN CREW QUARTERS")
		expect.equal(Storm.bannerText("Warning", 20, true), "SOLAR STORM IN 0:20: SHIELDS UP")
		expect.equal(Storm.bannerText("Storm", -3, true), "SOLAR STORM 0:00: SHIELDS UP")
		expect.equal(Storm.bannerText("Calm", 0, false), "")
		expect.equal(Storm.bannerText(nil, nil, false), "")
	end)

	t.test("noticeText: the warning, the end; nothing for the rest", function()
		expect.equal(Storm.noticeText("Warning", CFG), "Solar storm in 25 s! Hide in Crew Quarters or raise the shields on the Bridge")
		expect.equal(Storm.noticeText("Over", CFG), "The solar storm is over")
		expect.equal(Storm.noticeText("Storm", CFG), nil)
		expect.equal(Storm.noticeText("Cancelled", CFG), nil)
	end)

	t.test("shieldText / hudSuffix: the price of the shields is said", function()
		expect.equal(Storm.shieldText("Up", CFG), "Shields up: the ship flies at 50% speed")
		expect.equal(Storm.shieldText("Down", CFG), "Shields down: full speed")
		expect.equal(Storm.shieldText("NoPower", CFG), "No power for the shields")
		expect.equal(Storm.hudSuffix(true, CFG), " · SHIELDS 50% SPEED")
		expect.equal(Storm.hudSuffix(false, CFG), "")
	end)

	-- Config.Storm

	t.test("Config.Storm: the user's picks and a storm that hurts but does not kill at once", function()
		local c = Config.Storm
		expect.truthy(c.WarningSeconds >= 20 and c.WarningSeconds <= 30)
		expect.truthy(c.MinGapSeconds > 0 and c.MaxGapSeconds >= c.MinGapSeconds)
		expect.truthy(c.MaxGapSeconds < Config.Day.LengthSeconds) -- a storm can come in every cycle
		expect.truthy(c.StormyGapShare > 0 and c.StormyGapShare < 1)
		expect.truthy(c.ShieldSpeedShare > 0 and c.ShieldSpeedShare < 1)
		local dose = c.Rate * c.StormSeconds
		expect.truthy(dose > Config.Radiation.Max / 2 and dose < Config.Radiation.Max) -- a whole storm outside the shelter
		expect.truthy(c.Rate > Config.Radiation.SpentRodRate) -- the main source now
		expect.equal(Config.Radiation.Zones[c.ShelterZone], nil)
	end)

	t.test("Config.Flight: Jupiter and Saturn are stormy, the others are not", function()
		local stormy = {}
		for _, p in Config.Flight.Planets do
			if p.Stormy then
				table.insert(stormy, p.Name)
			end
		end
		expect.deepEqual(stormy, { "Jupiter", "Saturn" })
	end)
end
