-- Tests for ReplicatedStorage.Shared.StationLighting: light zones, flicker, reactor pulse, beacons.
return function(t)
	local StationLighting = require(game:GetService("ReplicatedStorage").Shared.StationLighting)
	local expect = t.expect

	local CFG = {
		DefaultZone = "Industrial",
		Zones = {
			Industrial = { Color = Color3.new(0.8, 0.9, 1), LampColor = Color3.new(0.9, 0.9, 1), Brightness = 1.1, Shadows = true },
			Basement = { Color = Color3.new(1, 0.5, 0.2), LampColor = Color3.new(1, 0.6, 0.3), Brightness = 0.5, Range = 22, Shadows = false },
		},
		FlickerEvery = 10,
		FlickerSeconds = 1,
		FlickerBlinks = 4,
		FlickerLow = 0.2,
		CorePulseMin = 1,
		CorePulseMax = 3,
		CorePulsePeriod = 4,
		BeaconSpinSeconds = 2,
	}

	-- zoneOf: which zone a lamp belongs to

	t.test("zoneOf reads the LightZone attribute", function()
		local lamp = Instance.new("Part")
		lamp:SetAttribute("LightZone", "Basement")
		expect.equal(StationLighting.zoneOf(lamp, CFG), "Basement")
		lamp:Destroy()
	end)

	t.test("zoneOf falls back to the default zone", function()
		local lamp = Instance.new("Part")
		expect.equal(StationLighting.zoneOf(lamp, CFG), "Industrial")
		lamp:SetAttribute("LightZone", 5) -- not a string
		expect.equal(StationLighting.zoneOf(lamp, CFG), "Industrial")
		lamp:SetAttribute("LightZone", "")
		expect.equal(StationLighting.zoneOf(lamp, CFG), "Industrial")
		lamp:Destroy()
	end)

	t.test("zoneOf handles nil", function()
		expect.equal(StationLighting.zoneOf(nil, CFG), "Industrial")
	end)

	-- look: the zone's light settings

	t.test("look returns the zone's settings", function()
		local look = StationLighting.look("Basement", CFG)
		expect.truthy(look)
		expect.equal((look :: any).Brightness, 0.5)
		expect.equal((look :: any).Range, 22)
	end)

	t.test("look is nil for Keep and unknown zones", function()
		expect.equal(StationLighting.look("Keep", CFG), nil)
		expect.equal(StationLighting.look("Nope", CFG), nil)
	end)

	-- flicker: brightness multiplier of a faulty fluorescent lamp

	t.test("flicker is full most of the cycle", function()
		expect.equal(StationLighting.flicker(1.5, 0, CFG), 1)
		expect.equal(StationLighting.flicker(9.9, 0, CFG), 1)
	end)

	t.test("flicker blinks low and high in the first FlickerSeconds", function()
		-- 4 blinks in 1 s: each blink is 0.25 s, first half low
		expect.equal(StationLighting.flicker(0.05, 0, CFG), 0.2)
		expect.equal(StationLighting.flicker(0.2, 0, CFG), 1)
		expect.equal(StationLighting.flicker(0.3, 0, CFG), 0.2)
		expect.equal(StationLighting.flicker(10.05, 0, CFG), 0.2) -- next cycle
	end)

	t.test("flicker phase shifts the cycle", function()
		expect.equal(StationLighting.flicker(3.05, 3, CFG), 0.2)
		expect.equal(StationLighting.flicker(0.05, 3, CFG), 1)
	end)

	t.test("flicker works for negative time and zero settings", function()
		expect.equal(StationLighting.flicker(-9.95, 0, CFG), 0.2)
		local off = table.clone(CFG)
		off.FlickerEvery = 0
		expect.equal(StationLighting.flicker(0.05, 0, off), 1)
		off.FlickerEvery = 10
		off.FlickerBlinks = 0
		expect.equal(StationLighting.flicker(0.05, 0, off), 1)
	end)

	-- pulse: reactor core glow brightness

	t.test("pulse goes from min to max and back", function()
		expect.near(StationLighting.pulse(0, CFG), 1)
		expect.near(StationLighting.pulse(2, CFG), 3)
		expect.near(StationLighting.pulse(1, CFG), 2)
		expect.near(StationLighting.pulse(4, CFG), 1)
	end)

	t.test("pulse with zero period stays at max", function()
		local cfg = table.clone(CFG)
		cfg.CorePulsePeriod = 0
		expect.equal(StationLighting.pulse(1.3, cfg), 3)
	end)

	-- beaconAngle: rotation of the amber beacons, degrees

	t.test("beaconAngle turns once per spin", function()
		expect.near(StationLighting.beaconAngle(0, 0, CFG), 0)
		expect.near(StationLighting.beaconAngle(0.5, 0, CFG), 90)
		expect.near(StationLighting.beaconAngle(2.5, 0, CFG), 90)
		expect.near(StationLighting.beaconAngle(0.5, 180, CFG), 270)
	end)

	t.test("beaconAngle stays in 0..360", function()
		local a = StationLighting.beaconAngle(-0.5, 0, CFG)
		expect.near(a, 270)
		local cfg = table.clone(CFG)
		cfg.BeaconSpinSeconds = 0
		expect.equal(StationLighting.beaconAngle(1, 45, cfg), 45)
	end)

	-- phaseOf: a stable flicker phase from the lamp's position

	t.test("phaseOf is stable and inside the cycle", function()
		local a = StationLighting.phaseOf(Vector3.new(12, 15, -44), CFG)
		local b = StationLighting.phaseOf(Vector3.new(12, 15, -44), CFG)
		expect.equal(a, b)
		expect.truthy(a >= 0 and a < CFG.FlickerEvery)
		local c = StationLighting.phaseOf(Vector3.new(-45, 15, -10), CFG)
		expect.truthy(c >= 0 and c < CFG.FlickerEvery)
		expect.truthy(a ~= c)
	end)
end
