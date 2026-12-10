-- Tests for ReplicatedStorage.Shared.PressureGauge: the pressure release mini game at the basement
-- regulator. A needle swings across a gauge; click while it is in the green zone, enough hits in a
-- row release the pressure, a miss starts over.
return function(t)
	local PressureGauge = require(game:GetService("ReplicatedStorage").Shared.PressureGauge)
	local expect = t.expect

	local CFG = {
		GaugePeriod = 2, -- needle goes across and back in 2 s
		GaugeZoneWidth = 0.2,
		GaugeHits = 3,
		GaugeClickCooldown = 0.25,
		GaugeMaxLag = 0.5,
		GaugeHitTolerance = 0.03, -- extra on each side of the zone (the screen is a frame behind)
	}

	-- needle: 0 -> 1 -> 0 over one period (a triangle wave), starting at startTime

	t.test("needle moves across and back over one period", function()
		expect.near(PressureGauge.needle(10, 10, 2), 0)
		expect.near(PressureGauge.needle(10, 10.5, 2), 0.5)
		expect.near(PressureGauge.needle(10, 11, 2), 1)
		expect.near(PressureGauge.needle(10, 11.5, 2), 0.5)
		expect.near(PressureGauge.needle(10, 12, 2), 0)
		expect.near(PressureGauge.needle(10, 12.5, 2), 0.5) -- keeps going
	end)

	t.test("needle stays at 0 before the start or with a broken period", function()
		expect.near(PressureGauge.needle(10, 9, 2), 0)
		expect.near(PressureGauge.needle(10, 11, 0), 0)
		expect.near(PressureGauge.needle(10, 0 / 0, 2), 0)
	end)

	-- zone: where the green zone is (its center), always fully on the gauge

	t.test("zoneCenter keeps the zone fully on the gauge", function()
		expect.near(PressureGauge.zoneCenter(0, 0.2), 0.1)
		expect.near(PressureGauge.zoneCenter(1, 0.2), 0.9)
		expect.near(PressureGauge.zoneCenter(0.5, 0.2), 0.5)
	end)

	t.test("zoneCenter clamps a broken roll", function()
		expect.near(PressureGauge.zoneCenter(-1, 0.2), 0.1)
		expect.near(PressureGauge.zoneCenter(2, 0.2), 0.9)
		expect.near(PressureGauge.zoneCenter(0 / 0, 0.2), 0.5)
	end)

	-- isHit: the needle is inside the green zone (edges count)

	t.test("isHit inside the zone and on its edges", function()
		expect.truthy(PressureGauge.isHit(0.5, 0.5, 0.2))
		expect.truthy(PressureGauge.isHit(0.4, 0.5, 0.2))
		expect.truthy(PressureGauge.isHit(0.6, 0.5, 0.2))
		expect.falsy(PressureGauge.isHit(0.39, 0.5, 0.2))
		expect.falsy(PressureGauge.isHit(0.61, 0.5, 0.2))
	end)

	-- clickTime: the client says when it clicked (server time); the server only believes a time
	-- from the last moment (network delay), never one from the future

	t.test("clickTime accepts a time from the last GaugeMaxLag seconds", function()
		expect.equal(PressureGauge.clickTime(99.8, 100, CFG), 99.8)
		expect.equal(PressureGauge.clickTime(100, 100, CFG), 100)
		expect.equal(PressureGauge.clickTime(99.5, 100, CFG), 99.5)
	end)

	t.test("clickTime uses the server time for a too old, future or broken time", function()
		expect.equal(PressureGauge.clickTime(99, 100, CFG), 100)
		expect.equal(PressureGauge.clickTime(101, 100, CFG), 100)
		expect.equal(PressureGauge.clickTime(nil, 100, CFG), 100)
		expect.equal(PressureGauge.clickTime("99.9", 100, CFG), 100)
		expect.equal(PressureGauge.clickTime(0 / 0, 100, CFG), 100)
	end)

	-- click: one click of a session; returns "Hit", "Miss", "Done" or "Ignored"

	-- a session whose needle is at 0.5 at time 10.5 (start 10, period 2) and zone at 0.5
	local function session()
		return PressureGauge.newSession(10, 0.5)
	end

	t.test("newSession starts with no hits", function()
		local s = session()
		expect.equal(s.Hits, 0)
		expect.equal(s.Start, 10)
		expect.equal(s.Zone, 0.5)
	end)

	t.test("click in the zone is a hit and moves the zone", function()
		local s = session()
		expect.equal(PressureGauge.click(s, 10.5, 0, CFG), "Hit")
		expect.equal(s.Hits, 1)
		expect.near(s.Zone, 0.1) -- roll 0 -> new zone at the left end
	end)

	t.test("click outside the zone is a miss and starts over", function()
		local s = session()
		PressureGauge.click(s, 10.5, 0.5, CFG)
		expect.equal(PressureGauge.click(s, 11, 0.5, CFG), "Miss") -- needle at 1, zone at 0.5
		expect.equal(s.Hits, 0)
	end)

	t.test("enough hits in a row are Done", function()
		local s = session()
		expect.equal(PressureGauge.click(s, 10.5, 0.5, CFG), "Hit")
		expect.equal(PressureGauge.click(s, 12.5, 0.5, CFG), "Hit")
		expect.equal(PressureGauge.click(s, 14.5, 0.5, CFG), "Done")
		expect.equal(s.Hits, 3)
	end)

	-- clicking as fast as possible must not work: spam is refused and changes nothing
	t.test("click too soon after the last one is Ignored and changes nothing", function()
		local s = session()
		PressureGauge.click(s, 10.5, 0.5, CFG)
		expect.equal(PressureGauge.click(s, 10.6, 0.5, CFG), "Ignored")
		expect.equal(s.Hits, 1)
		expect.equal(PressureGauge.click(s, 10.75, 0.5, CFG), "Miss") -- cooldown over: needle at 0.75
	end)

	t.test("a Done session accepts no more clicks", function()
		local s = session()
		PressureGauge.click(s, 10.5, 0.5, CFG)
		PressureGauge.click(s, 12.5, 0.5, CFG)
		PressureGauge.click(s, 14.5, 0.5, CFG)
		expect.equal(PressureGauge.click(s, 16.5, 0.5, CFG), "Ignored")
		expect.equal(s.Hits, 3)
	end)

	-- isHitAt: the one rule for a hit, used by the server to judge and by the client to show the
	-- result at once (the zone counts GaugeHitTolerance wider on each side)

	t.test("isHitAt inside the zone", function()
		expect.truthy(PressureGauge.isHitAt(10, 0.5, 10.5, CFG)) -- needle 0.5
	end)

	t.test("isHitAt forgives a needle just past the edge", function()
		-- zone 0.4..0.6; needle 0.62 at 10.62 is within the 0.03 tolerance, 0.64 is not
		expect.truthy(PressureGauge.isHitAt(10, 0.5, 10.62, CFG))
		expect.falsy(PressureGauge.isHitAt(10, 0.5, 10.64, CFG))
	end)

	t.test("isHitAt without a tolerance in the config uses the exact zone", function()
		local exact = table.clone(CFG)
		exact.GaugeHitTolerance = nil
		expect.falsy(PressureGauge.isHitAt(10, 0.5, 10.62, exact))
	end)

	t.test("click counts a hit within the tolerance", function()
		local s = session()
		expect.equal(PressureGauge.click(s, 10.62, 0.5, CFG), "Hit")
	end)

	-- progressText: the dots under the gauge
	t.test("progressText shows a dot per hit", function()
		expect.equal(PressureGauge.progressText(0, 3), "○ ○ ○")
		expect.equal(PressureGauge.progressText(2, 3), "● ● ○")
		expect.equal(PressureGauge.progressText(3, 3), "● ● ●")
		expect.equal(PressureGauge.progressText(5, 3), "● ● ●")
		expect.equal(PressureGauge.progressText(-1, 3), "○ ○ ○")
	end)
end
