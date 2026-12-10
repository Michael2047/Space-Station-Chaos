-- Tests for ReplicatedStorage.Shared.Exhaustion: mental exhaustion grows through the day (faster
-- with high radiation and during emergencies), the couch and sleep take it away, and at the top
-- you cannot sprint until you rest.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
	local expect = t.expect
	local cfg = Config.Exhaustion

	-- growth

	t.test("rate is the base rate on a calm day with a clean body", function()
		expect.near(Exhaustion.rate(0, false, cfg), cfg.PerSecond)
		expect.near(Exhaustion.rate(cfg.RadiationAbove - 1, false, cfg), cfg.PerSecond)
	end)

	t.test("rate grows with high body radiation", function()
		expect.near(Exhaustion.rate(cfg.RadiationAbove, false, cfg), cfg.PerSecond * (1 + cfg.RadiationExtra))
	end)

	t.test("rate grows during an emergency", function()
		expect.near(Exhaustion.rate(0, true, cfg), cfg.PerSecond * (1 + cfg.IncidentExtra))
	end)

	t.test("radiation and an emergency add up", function()
		expect.near(Exhaustion.rate(100, true, cfg), cfg.PerSecond * (1 + cfg.RadiationExtra + cfg.IncidentExtra))
	end)

	t.test("rate treats missing radiation as a clean body", function()
		expect.near(Exhaustion.rate(nil, false, cfg), cfg.PerSecond)
		expect.near(Exhaustion.rate(0 / 0, false, cfg), cfg.PerSecond)
	end)

	-- The plan: a whole calm working day fills about half of the bar.
	t.test("a calm working day fills about half of the bar", function()
		local value = Exhaustion.grow(0, Config.Day.LengthSeconds, Exhaustion.rate(0, false, cfg), cfg)
		expect.near(value, cfg.Max / 2, 1)
	end)

	t.test("grow adds rate * dt and stops at Max", function()
		expect.near(Exhaustion.grow(10, 2, 1.5, cfg), 13)
		expect.equal(Exhaustion.grow(cfg.Max - 1, 100, 1, cfg), cfg.Max)
	end)

	t.test("grow ignores a broken time step and fixes a broken value", function()
		expect.equal(Exhaustion.grow(20, -1, 1, cfg), 20)
		expect.equal(Exhaustion.grow(20, 0 / 0, 1, cfg), 20)
		expect.equal(Exhaustion.grow(nil, 1, 1, cfg), 1)
		expect.equal(Exhaustion.grow(0 / 0, 0, 1, cfg), 0)
	end)

	-- the couch and sleep

	t.test("rest takes RestPerSecond off, never below 0", function()
		expect.near(Exhaustion.rest(50, 2, cfg), 50 - 2 * cfg.RestPerSecond)
		expect.equal(Exhaustion.rest(1, 100, cfg), 0)
		expect.equal(Exhaustion.rest(nil, 1, cfg), 0)
		expect.equal(Exhaustion.rest(30, -5, cfg), 30)
	end)

	t.test("morningValue: sleep clears it, a sleepless night keeps it", function()
		expect.equal(Exhaustion.morningValue(80, true), 0)
		expect.equal(Exhaustion.morningValue(80, false), 80)
		expect.equal(Exhaustion.morningValue(nil, false), 0)
	end)

	-- exhausted: no sprint

	t.test("isExhausted turns on at Max", function()
		expect.falsy(Exhaustion.isExhausted(false, cfg.Max - 0.01, cfg))
		expect.truthy(Exhaustion.isExhausted(false, cfg.Max, cfg))
	end)

	-- Once exhausted it stays until you rest below RecoverBelow, not just a hair below Max.
	t.test("isExhausted stays on until rested below RecoverBelow", function()
		expect.truthy(Exhaustion.isExhausted(true, cfg.Max - 1, cfg))
		expect.truthy(Exhaustion.isExhausted(true, cfg.RecoverBelow, cfg))
		expect.falsy(Exhaustion.isExhausted(true, cfg.RecoverBelow - 0.01, cfg))
	end)

	t.test("speedLimit: an exhausted player walks at normal speed (no sprint)", function()
		expect.equal(Exhaustion.speedLimit(true, Config.Movement), Config.Movement.WalkSpeed)
		expect.equal(Exhaustion.speedLimit(false, Config.Movement), nil)
	end)

	-- emergencies

	t.test("isIncident: a blackout or a malfunction", function()
		expect.falsy(Exhaustion.isIncident({}))
		expect.truthy(Exhaustion.isIncident({ Blackout = true }))
		expect.truthy(Exhaustion.isIncident({ ServerMalfunction = true }))
		expect.truthy(Exhaustion.isIncident({ VentilationMalfunction = true }))
		expect.falsy(Exhaustion.isIncident({ Blackout = false, Day = 3 }))
	end)

	-- screen effects

	t.test("effectStrength is 0 below EffectsFrom and 1 at Max", function()
		expect.equal(Exhaustion.effectStrength(0, cfg), 0)
		expect.equal(Exhaustion.effectStrength(cfg.EffectsFrom - 1, cfg), 0)
		expect.equal(Exhaustion.effectStrength(cfg.Max, cfg), 1)
		local mid = Exhaustion.effectStrength((cfg.EffectsFrom + cfg.Max) / 2, cfg)
		expect.near(mid, 0.5, 1e-6)
		expect.equal(Exhaustion.effectStrength(nil, cfg), 0)
	end)

	t.test("blinkGap is shorter the more exhausted you are", function()
		local weak = Exhaustion.blinkGap(0, 0.5, cfg)
		local strong = Exhaustion.blinkGap(1, 0.5, cfg)
		expect.truthy(strong < weak)
		expect.truthy(strong >= cfg.BlinkMinSeconds * 0.5)
		expect.truthy(weak <= cfg.BlinkMaxSeconds * 1.5)
	end)

	t.test("percentText is a whole percent", function()
		expect.equal(Exhaustion.percentText(0), "0%")
		expect.equal(Exhaustion.percentText(49.7), "49%")
		expect.equal(Exhaustion.percentText(nil), "0%")
	end)

	-- resting on furniture

	t.test("restsOn: only a Seat marked by markRest rests you", function()
		local seat = Instance.new("Seat")
		expect.falsy(Exhaustion.restsOn(seat)) -- a toilet seat, say
		Exhaustion.markRest(seat)
		expect.truthy(Exhaustion.restsOn(seat))
		expect.falsy(Exhaustion.restsOn(nil)) -- standing
		local part = Instance.new("Part")
		Exhaustion.markRest(part)
		expect.falsy(Exhaustion.restsOn(part)) -- not a seat
		seat:Destroy()
		part:Destroy()
	end)
end
