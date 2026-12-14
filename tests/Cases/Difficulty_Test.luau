-- Tests for ReplicatedStorage.Shared.Difficulty: the shift gets harder in steps (user, 2026-12-07).
-- Every DaysPerTier days a new tier (NORMAL -> HARD -> ... -> NIGHTMARE, the last one for good):
-- faster wear, hotter rods, more fires, a bigger quota (random +-QuotaSpread every day) and more
-- mandatory tasks. Between steps nothing changes. A new tier is told in the morning.
return function(t)
	local Difficulty = require(game:GetService("ReplicatedStorage").Shared.Difficulty)
	local expect = t.expect

	local D = {
		DaysPerTier = 3,
		QuotaSpread = 0.1,
		Tiers = {
			{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
			{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
			{ Name = "VERY HARD", Wear = 2, Heat = 1.4, Fire = 0.5, Quota = 53000, MandatoryPicks = 2 },
			{ Name = "EXTREME", Wear = 2.5, Heat = 1.6, Fire = 0.6, Quota = 61000, MandatoryPicks = 3 },
			{ Name = "NIGHTMARE", Wear = 3, Heat = 1.8, Fire = 0.7, Quota = 70000, MandatoryPicks = 4 },
		},
	}

	t.test("tierIndex: a new tier every DaysPerTier days, the last one for good", function()
		expect.equal(Difficulty.tierIndex(1, D), 1)
		expect.equal(Difficulty.tierIndex(3, D), 1)
		expect.equal(Difficulty.tierIndex(4, D), 2)
		expect.equal(Difficulty.tierIndex(9, D), 3)
		expect.equal(Difficulty.tierIndex(12, D), 4)
		expect.equal(Difficulty.tierIndex(13, D), 5)
		expect.equal(Difficulty.tierIndex(500, D), 5)
	end)

	t.test("tierIndex: a broken day counts as day 1", function()
		for _, day in { 0, -4, 0 / 0, math.huge, nil, "3" } do
			expect.equal(Difficulty.tierIndex(day, D), 1)
		end
	end)

	t.test("tier: the numbers of the day's tier", function()
		expect.equal(Difficulty.tier(2, D).Name, "NORMAL")
		expect.equal(Difficulty.tier(5, D).Name, "HARD")
		expect.near(Difficulty.tier(5, D).Wear, 1.5)
		expect.equal(Difficulty.tier(40, D).Name, "NIGHTMARE")
	end)

	t.test("isNewTier: the first day of each tier after the first", function()
		expect.falsy(Difficulty.isNewTier(1, D)) -- the shift's start is no news
		expect.falsy(Difficulty.isNewTier(3, D))
		expect.truthy(Difficulty.isNewTier(4, D))
		expect.falsy(Difficulty.isNewTier(5, D))
		expect.truthy(Difficulty.isNewTier(7, D))
		expect.truthy(Difficulty.isNewTier(13, D))
		expect.falsy(Difficulty.isNewTier(16, D)) -- no tier after the last
		expect.falsy(Difficulty.isNewTier(0 / 0, D))
	end)

	-- the quota: the tier's number, random +-QuotaSpread every day (user's choice), rounded
	t.test("quota: the tier's quota +-QuotaSpread by the roll, rounded", function()
		expect.equal(Difficulty.quota(1, 0.5, D, 100), 35000)
		expect.equal(Difficulty.quota(1, 0, D, 100), 31500)
		expect.equal(Difficulty.quota(1, 1, D, 100), 38500)
		expect.equal(Difficulty.quota(4, 0.5, D, 100), 44000)
		expect.equal(Difficulty.quota(4, 1, D, 100), 48400)
		expect.equal(Difficulty.quota(20, 0.5, D, 100), 70000)
	end)

	t.test("quota: a broken roll is the middle, out-of-range rolls are clamped", function()
		expect.equal(Difficulty.quota(1, 0 / 0, D, 100), 35000)
		expect.equal(Difficulty.quota(1, nil, D, 100), 35000)
		expect.equal(Difficulty.quota(1, -3, D, 100), 31500)
		expect.equal(Difficulty.quota(1, 9, D, 100), 38500)
	end)

	-- the plan in km (user, 2026-12-10: players see km, the quota stays MJ inside): Config.Flight
	local FLIGHT = { KmPerMJ = 10 }

	t.test("morningText: only on a new tier, says what got harder and the plan in km", function()
		expect.equal(Difficulty.morningText(4, D, FLIGHT), "Cycle 4: HARD! Faster wear, hotter cells, more fires. Plan ~440,000 km, +1 mandatory task")
		expect.equal(Difficulty.morningText(7, D, FLIGHT), "Cycle 7: VERY HARD! Faster wear, hotter cells, more fires. Plan ~530,000 km")
		expect.equal(Difficulty.morningText(13, D, FLIGHT), "Cycle 13: NIGHTMARE! Faster wear, hotter cells, more fires. Plan ~700,000 km, +1 mandatory task")
		expect.equal(Difficulty.morningText(1, D, FLIGHT), nil)
		expect.equal(Difficulty.morningText(5, D, FLIGHT), nil)
	end)

	t.test("morningText: the plan at the ship's speed where it is (past a planet it flies faster)", function()
		local route = { KmPerMJ = 10, Planets = { { Name = "Moon", Distance = 1000, KmPerMJ = 100 } } }
		expect.equal(Difficulty.morningText(4, D, route, 1500), "Cycle 4: HARD! Faster wear, hotter cells, more fires. Plan ~4.40M km, +1 mandatory task")
		expect.equal(Difficulty.morningText(4, D, route, 0), Difficulty.morningText(4, D, FLIGHT))
	end)

	t.test("morningText: no GJ for players; without a flight config no plan at all", function()
		expect.equal(string.find(Difficulty.morningText(4, D, FLIGHT) :: string, "GJ", 1, true), nil)
		expect.equal(Difficulty.morningText(7, D, nil), "Cycle 7: VERY HARD! Faster wear, hotter cells, more fires.")
	end)
end
