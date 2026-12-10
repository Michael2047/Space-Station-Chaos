-- Tests for ReplicatedStorage.Shared.Radiation: exposure, the hazmat suit, the body, shower and damage.
return function(t)
	local Radiation = require(game:GetService("ReplicatedStorage").Shared.Radiation)
	local expect = t.expect

	local CFG = {
		Max = 100,
		Zones = {
			ReactorRoom = { Rate = 0.4, FollowsReactor = true },
			GarbageRoom = { Rate = 0.15 },
		},
		ReactorReference = 1.1, -- reactor reading (mSv/h) at which the reactor zone gives its Rate
		ZoneMaxRate = 7.5,
		FreshRodRate = 4,
		SpentRodRate = 8,
		SuitEmitAbove = 80,
		SuitEmitRate = 0.1,
		SuitEmitRange = 8, -- range of everything that radiates around it (suits, rods lying around)
		LyingFreshRodRate = 0.1,
		LyingSpentRodRate = 0.2,
		BodyDamagePerSecond = 2,
		ShowerCleanPerSecond = 10,
		ShowerRadius = 3,
	}

	-- zoneRate: % per second inside a zone

	t.test("zoneRate of a fixed zone ignores the reactor", function()
		expect.near(Radiation.zoneRate("GarbageRoom", 1.1, CFG), 0.15)
		expect.near(Radiation.zoneRate("GarbageRoom", 20, CFG), 0.15)
	end)

	t.test("zoneRate of the reactor room follows the reactor reading", function()
		expect.near(Radiation.zoneRate("ReactorRoom", 1.1, CFG), 0.4)
		expect.near(Radiation.zoneRate("ReactorRoom", 5.5, CFG), 2)
		expect.near(Radiation.zoneRate("ReactorRoom", 0.2, CFG), 0.4 * 0.2 / 1.1)
	end)

	t.test("zoneRate never goes above the maximum", function()
		expect.near(Radiation.zoneRate("ReactorRoom", 1000, CFG), 7.5)
	end)

	-- A broken reading must not switch the radiation off or make it infinite.
	t.test("zoneRate uses the normal rate for a broken reactor reading", function()
		expect.near(Radiation.zoneRate("ReactorRoom", nil, CFG), 0.4)
		expect.near(Radiation.zoneRate("ReactorRoom", 0 / 0, CFG), 0.4)
		expect.near(Radiation.zoneRate("ReactorRoom", -5, CFG), 0)
	end)

	t.test("zoneRate of an unknown zone is 0", function()
		expect.equal(Radiation.zoneRate("Kitchen", 1.1, CFG), 0)
		expect.equal(Radiation.zoneRate(nil, 1.1, CFG), 0)
	end)

	-- isInside: is a point inside a (rotated) zone box

	t.test("isInside for a point inside and outside a box", function()
		local cf, size = CFrame.new(0, 0, 0), Vector3.new(10, 4, 20)
		expect.truthy(Radiation.isInside(cf, size, Vector3.new(4, 1, -9)))
		expect.falsy(Radiation.isInside(cf, size, Vector3.new(6, 0, 0)))
		expect.falsy(Radiation.isInside(cf, size, Vector3.new(0, 3, 0)))
	end)

	t.test("isInside counts the edge as inside", function()
		expect.truthy(Radiation.isInside(CFrame.new(), Vector3.new(10, 10, 10), Vector3.new(5, 0, 0)))
	end)

	t.test("isInside follows a rotated box", function()
		local cf = CFrame.Angles(0, math.rad(90), 0) -- long side now along X
		local size = Vector3.new(2, 2, 20)
		expect.truthy(Radiation.isInside(cf, size, Vector3.new(9, 0, 0)))
		expect.falsy(Radiation.isInside(cf, size, Vector3.new(0, 0, 9)))
	end)

	-- rodRate: carrying a fuel rod

	t.test("rodRate for fresh and spent rods", function()
		expect.equal(Radiation.rodRate("Fresh", CFG), 4)
		expect.equal(Radiation.rodRate("Spent", CFG), 8)
		expect.equal(Radiation.rodRate(nil, CFG), 0)
		expect.equal(Radiation.rodRate("Banana", CFG), 0)
	end)

	-- isEmitting: a suit with MORE than 80 % glows

	t.test("isEmitting only above the limit", function()
		expect.falsy(Radiation.isEmitting(80, CFG))
		expect.truthy(Radiation.isEmitting(80.1, CFG))
		expect.falsy(Radiation.isEmitting(nil, CFG))
		expect.falsy(Radiation.isEmitting(0 / 0, CFG))
	end)

	-- emitterRate: things radiating nearby (hot suits, rods lying around), each with its own rate

	t.test("emitterRate adds every emitter within range", function()
		local emitters = {
			{ Distance = 2, Rate = 0.1 },
			{ Distance = 7.9, Rate = 0.2 },
			{ Distance = 8, Rate = 0.1 }, -- the range itself still counts
			{ Distance = 12, Rate = 5 }, -- too far
		}
		expect.near(Radiation.emitterRate(emitters, CFG), 0.4)
		expect.equal(Radiation.emitterRate({}, CFG), 0)
	end)

	t.test("emitterRate ignores broken distances and rates", function()
		local emitters = {
			{ Distance = 0 / 0, Rate = 0.1 },
			{ Distance = -1, Rate = 0.1 }, -- treated as 0: right on top
			{ Distance = 1, Rate = 0 / 0 },
			{ Distance = 1, Rate = -3 },
		}
		expect.near(Radiation.emitterRate(emitters, CFG), 0.1)
	end)

	-- lyingRodRate: a fuel rod lying around (not in hand) radiates weakly to everyone near it

	t.test("lyingRodRate for fresh and spent rods", function()
		expect.equal(Radiation.lyingRodRate("Fresh", CFG), 0.1)
		expect.equal(Radiation.lyingRodRate("Spent", CFG), 0.2)
		expect.equal(Radiation.lyingRodRate(nil, CFG), 0)
	end)

	-- exposure: the strongest zone + carried rod + things radiating around

	t.test("exposure adds the strongest zone, the rod and emitters", function()
		expect.near(Radiation.exposure({ 0.4, 0.15 }, "Fresh", { { Distance = 3, Rate = 0.1 } }, CFG), 0.4 + 4 + 0.1)
	end)

	t.test("exposure outside any zone, without rod or suits, is 0", function()
		expect.equal(Radiation.exposure({}, nil, {}, CFG), 0)
	end)

	-- The suit absorbs everything; the body gets what does not fit any more.

	t.test("newState has no suit and a clean body", function()
		expect.deepEqual(Radiation.newState(), { Suit = nil, Body = 0 })
	end)

	t.test("absorb without a suit goes to the body", function()
		local s = Radiation.newState()
		Radiation.absorb(s, 30, CFG)
		expect.equal(s.Body, 30)
	end)

	t.test("absorb with a suit goes to the suit only", function()
		local s = { Suit = 10, Body = 5 }
		Radiation.absorb(s, 30, CFG)
		expect.equal(s.Suit, 40)
		expect.equal(s.Body, 5)
	end)

	t.test("absorb overflows from a full suit to the body", function()
		local s = { Suit = 95, Body = 0 }
		Radiation.absorb(s, 20, CFG)
		expect.equal(s.Suit, 100)
		expect.equal(s.Body, 15)
	end)

	t.test("absorb caps the body at the maximum", function()
		local s = { Suit = nil, Body = 90 }
		Radiation.absorb(s, 50, CFG)
		expect.equal(s.Body, 100)
	end)

	t.test("absorb ignores zero, negative and broken amounts", function()
		local s = { Suit = 10, Body = 10 }
		Radiation.absorb(s, 0, CFG)
		Radiation.absorb(s, -20, CFG)
		Radiation.absorb(s, 0 / 0, CFG)
		Radiation.absorb(s, nil, CFG)
		expect.deepEqual(s, { Suit = 10, Body = 10 })
	end)

	-- clean: the shower washes the body (not the suit)

	t.test("clean lowers the body, never below 0", function()
		local s = { Suit = 50, Body = 30 }
		Radiation.clean(s, 10)
		expect.equal(s.Body, 20)
		expect.equal(s.Suit, 50)
		Radiation.clean(s, 100)
		expect.equal(s.Body, 0)
	end)

	t.test("clean ignores broken amounts", function()
		local s = { Suit = nil, Body = 30 }
		Radiation.clean(s, 0 / 0)
		Radiation.clean(s, -5)
		expect.equal(s.Body, 30)
	end)

	-- damage: health lost by a fully contaminated body

	t.test("damage only when the body is at the maximum", function()
		expect.equal(Radiation.damage(99.9, 1, CFG), 0)
		expect.equal(Radiation.damage(100, 1, CFG), 2)
		expect.near(Radiation.damage(100, 0.25, CFG), 0.5)
	end)

	t.test("damage is 0 for no time or broken input", function()
		expect.equal(Radiation.damage(100, 0, CFG), 0)
		expect.equal(Radiation.damage(100, -1, CFG), 0)
		expect.equal(Radiation.damage(nil, 1, CFG), 0)
		expect.equal(Radiation.damage(100, 0 / 0, CFG), 0)
	end)

	-- isUnderShower: standing below a shower head, close enough sideways

	t.test("isUnderShower right below the head", function()
		expect.truthy(Radiation.isUnderShower(Vector3.new(80, 9, 0), Vector3.new(81, 3, 1), CFG))
	end)

	t.test("isUnderShower is false too far to the side or above the head", function()
		expect.falsy(Radiation.isUnderShower(Vector3.new(80, 9, 0), Vector3.new(84, 3, 0), CFG))
		expect.falsy(Radiation.isUnderShower(Vector3.new(80, 9, 0), Vector3.new(80, 10, 0), CFG))
	end)

	-- wear / takeOff: putting the suit on and off

	t.test("wear puts on a clean suit", function()
		local s = Radiation.newState()
		expect.truthy(Radiation.wear(s))
		expect.equal(s.Suit, 0)
	end)

	t.test("wear refuses a second suit", function()
		local s = { Suit = 40, Body = 0 }
		expect.falsy(Radiation.wear(s))
		expect.equal(s.Suit, 40)
	end)

	t.test("takeOff returns the suit's radiation and removes it", function()
		local s = { Suit = 85, Body = 3 }
		expect.equal(Radiation.takeOff(s), 85)
		expect.equal(s.Suit, nil)
		expect.equal(s.Body, 3)
	end)

	t.test("takeOff without a suit returns nil", function()
		expect.equal(Radiation.takeOff(Radiation.newState()), nil)
	end)

	-- barInfo: what the bar on the left shows

	t.test("barInfo shows the suit while wearing one", function()
		expect.deepEqual(Radiation.barInfo(42.4, 0), { Label = "SUIT", Percent = 42, Note = nil })
	end)

	t.test("barInfo shows the body without a suit", function()
		expect.deepEqual(Radiation.barInfo(nil, 12.6), { Label = "BODY", Percent = 13, Note = nil })
	end)

	-- Radiation left on the body under a suit must not be hidden.
	t.test("barInfo adds a body note when the body is contaminated under the suit", function()
		expect.deepEqual(Radiation.barInfo(100, 35), { Label = "SUIT", Percent = 100, Note = "BODY 35%" })
	end)

	-- barLevel: the bar's color. High = above the suit emission limit (the same 80 %).
	t.test("barLevel by percent", function()
		expect.equal(Radiation.barLevel(0, CFG), "Low")
		expect.equal(Radiation.barLevel(49, CFG), "Low")
		expect.equal(Radiation.barLevel(50, CFG), "Medium")
		expect.equal(Radiation.barLevel(80, CFG), "Medium")
		expect.equal(Radiation.barLevel(81, CFG), "High")
		expect.equal(Radiation.barLevel(nil, CFG), "Low")
	end)

	t.test("barInfo tolerates missing values", function()
		expect.deepEqual(Radiation.barInfo(nil, nil), { Label = "BODY", Percent = 0, Note = nil })
		expect.deepEqual(Radiation.barInfo("x", 0 / 0), { Label = "BODY", Percent = 0, Note = nil })
	end)

	-- a sick body: coughing and the RAD bar alarm

	local SICK = { Max = 100, CoughFrom = 60, CoughEverySeconds = 30, BarAlarmFrom = 80 }

	t.test("coughDue: from CoughFrom % at once, then every CoughEverySeconds", function()
		expect.falsy(Radiation.coughDue(59.9, nil, 100, SICK))
		expect.truthy(Radiation.coughDue(60, nil, 100, SICK)) -- just reached it: cough now
		expect.falsy(Radiation.coughDue(70, 100, 129, SICK))
		expect.truthy(Radiation.coughDue(70, 100, 130, SICK))
		expect.falsy(Radiation.coughDue(nil, nil, 100, SICK))
		expect.falsy(Radiation.coughDue(0 / 0, nil, 100, SICK))
	end)

	t.test("coughDue reads percent of Max", function()
		local cfg = { Max = 200, CoughFrom = 60, CoughEverySeconds = 30 }
		expect.falsy(Radiation.coughDue(100, nil, 0, cfg)) -- 50 %
		expect.truthy(Radiation.coughDue(120, nil, 0, cfg)) -- 60 %
	end)

	t.test("barAlarm from BarAlarmFrom % of the body", function()
		expect.falsy(Radiation.barAlarm(79.9, SICK))
		expect.truthy(Radiation.barAlarm(80, SICK))
		expect.truthy(Radiation.barAlarm(100, SICK))
		expect.falsy(Radiation.barAlarm(nil, SICK))
	end)
end
