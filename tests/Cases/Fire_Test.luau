-- Tests for ReplicatedStorage.Shared.Fire: when a breakdown starts a fire, putting it out, burns.
return function(t)
	local Fire = require(game:GetService("ReplicatedStorage").Shared.Fire)
	local expect = t.expect

	local CFG = {
		Difficulty = {
			DaysPerTier = 3,
			QuotaSpread = 0.1,
			Tiers = {
				{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
				{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
				{ Name = "NIGHTMARE", Wear = 3, Heat = 1.8, Fire = 0.7, Quota = 70000, MandatoryPicks = 4 },
			},
		},
		PutOutSeconds = 3,
		RegrowPerSecond = 0.5,
		DamagePerSecond = 10,
		BurnRange = 4,
		SprayMargin = 2,
	}

	-- chance: grows with the days

	-- the chance comes from the tier of difficulty (Shared.Difficulty, user 2026-12-07: in steps)
	t.test("chance is the tier's Fire: the same for 3 days, then a step", function()
		expect.near(Fire.chance(1, CFG), 0.2)
		expect.near(Fire.chance(3, CFG), 0.2)
		expect.near(Fire.chance(4, CFG), 0.35)
		expect.near(Fire.chance(500, CFG), 0.7)
	end)

	t.test("chance on a broken day is day 1's", function()
		expect.near(Fire.chance(nil, CFG), 0.2)
		expect.near(Fire.chance(0 / 0, CFG), 0.2)
		expect.near(Fire.chance(-3, CFG), 0.2)
		expect.near(Fire.chance(math.huge, CFG), 0.2)
	end)

	t.test("shouldIgnite when the roll is under the chance", function()
		expect.truthy(Fire.shouldIgnite(1, 0.1, CFG))
		expect.falsy(Fire.shouldIgnite(1, 0.2, CFG)) -- exactly the chance: no
		expect.falsy(Fire.shouldIgnite(1, 0.9, CFG))
		expect.truthy(Fire.shouldIgnite(11, 0.69, CFG))
		expect.falsy(Fire.shouldIgnite(11, 0.7, CFG))
		expect.falsy(Fire.shouldIgnite(1, nil, CFG))
	end)

	-- strength: seconds of spray still needed

	t.test("step: spraying takes away the time sprayed", function()
		expect.near(Fire.step(3, true, 0.5, CFG), 2.5)
		expect.equal(Fire.step(0.2, true, 1, CFG), 0)
	end)

	t.test("step: left alone it grows back slowly, up to full", function()
		expect.near(Fire.step(1, false, 1, CFG), 1.5)
		expect.near(Fire.step(2.9, false, 1, CFG), 3)
		expect.near(Fire.step(3, false, 10, CFG), 3)
	end)

	t.test("step: a fire put out stays out", function()
		expect.equal(Fire.step(0, false, 5, CFG), 0)
	end)

	t.test("step ignores broken input", function()
		expect.near(Fire.step(2, true, -1, CFG), 2)
		expect.near(Fire.step(2, true, 0 / 0, CFG), 2)
		expect.near(Fire.step(nil, false, 1, CFG), 0)
	end)

	t.test("isOut only at 0", function()
		expect.truthy(Fire.isOut(0))
		expect.falsy(Fire.isOut(0.01))
		expect.truthy(Fire.isOut(nil))
	end)

	t.test("intensity: 1 at full strength, 0 when out, for the flames' size", function()
		expect.near(Fire.intensity(3, CFG), 1)
		expect.near(Fire.intensity(1.5, CFG), 0.5)
		expect.near(Fire.intensity(0, CFG), 0)
		expect.near(Fire.intensity(99, CFG), 1)
		expect.near(Fire.intensity(nil, CFG), 0)
	end)

	-- boxDistance: how far a point is from the burning thing (0 inside)

	t.test("boxDistance is 0 inside the box and grows outside", function()
		local cf = CFrame.new(10, 0, 0)
		local size = Vector3.new(4, 4, 4)
		expect.near(Fire.boxDistance(Vector3.new(10, 0, 0), cf, size), 0)
		expect.near(Fire.boxDistance(Vector3.new(15, 0, 0), cf, size), 3)
		expect.near(Fire.boxDistance(Vector3.new(15, 6, 0), cf, size), 5) -- 3 across, 4 up
	end)

	t.test("boxDistance follows a turned box", function()
		local cf = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(90), 0)
		local size = Vector3.new(10, 2, 2) -- long along its own X, turned to lie along world Z
		expect.near(Fire.boxDistance(Vector3.new(0, 0, 4), cf, size), 0)
		expect.near(Fire.boxDistance(Vector3.new(4, 0, 0), cf, size), 3)
	end)

	-- burns: standing near the fire hurts

	t.test("burns within BurnRange of the burning thing", function()
		local cf = CFrame.new(0, 0, 0)
		local size = Vector3.new(2, 2, 2)
		expect.truthy(Fire.burns(Vector3.new(4.9, 0, 0), cf, size, CFG)) -- 3.9 from the side
		expect.falsy(Fire.burns(Vector3.new(5.5, 0, 0), cf, size, CFG))
	end)

	t.test("damage is DamagePerSecond over the time, none for broken time", function()
		expect.near(Fire.damage(0.5, CFG), 5)
		expect.equal(Fire.damage(0, CFG), 0)
		expect.equal(Fire.damage(-1, CFG), 0)
		expect.equal(Fire.damage(0 / 0, CFG), 0)
	end)

	-- sprayHits: does the powder reach the fire

	t.test("sprayHits when the spray passes close to the fire's box", function()
		local cf = CFrame.new(0, 0, -10)
		local size = Vector3.new(4, 4, 4)
		-- straight at it, stopping on its face
		expect.truthy(Fire.sprayHits(Vector3.new(0, 0, 0), Vector3.new(0, 0, -8), cf, size, CFG))
		-- passing 1 stud beside it
		expect.truthy(Fire.sprayHits(Vector3.new(3, 0, 0), Vector3.new(3, 0, -20), cf, size, CFG))
		-- far to the side
		expect.falsy(Fire.sprayHits(Vector3.new(10, 0, 0), Vector3.new(10, 0, -20), cf, size, CFG))
		-- stops short, never gets there
		expect.falsy(Fire.sprayHits(Vector3.new(0, 0, 0), Vector3.new(0, 0, -3), cf, size, CFG))
	end)

	t.test("sprayHits from a single point (spray blocked at the nozzle)", function()
		local cf = CFrame.new(0, 0, 0)
		local size = Vector3.new(2, 2, 2)
		expect.truthy(Fire.sprayHits(Vector3.new(2, 0, 0), Vector3.new(2, 0, 0), cf, size, CFG))
		expect.falsy(Fire.sprayHits(Vector3.new(9, 0, 0), Vector3.new(9, 0, 0), cf, size, CFG))
	end)

	-- which object burns: the broken one

	local SYSTEM = { Id = "Power", Fault = "Blackout", IndexAttribute = "TrippedBreaker", Targets = { "A", "B" } }

	t.test("targetPath picks the broken one of the targets, the first one if unknown", function()
		expect.equal(Fire.targetPath(SYSTEM, 2), "B")
		expect.equal(Fire.targetPath(SYSTEM, 1), "A")
		expect.equal(Fire.targetPath(SYSTEM, 9), "A")
		expect.equal(Fire.targetPath(SYSTEM, nil), "A")
		expect.equal(Fire.targetPath(SYSTEM, "2"), "A")
		expect.equal(Fire.targetPath({ Id = "X", Targets = {} }, 1), nil)
	end)

	t.test("attribute names for the minimap and the clients", function()
		expect.equal(Fire.attribute("Power"), "Fire_Power")
		expect.equal(Fire.indexAttribute("Power"), "FireAt_Power")
	end)

	t.test("alertText names the room", function()
		expect.equal(Fire.alertText({ Room = "Substation" }), "FIRE in the Substation! Grab a fire extinguisher")
		expect.equal(Fire.alertText({}), "FIRE on the station! Grab a fire extinguisher")
	end)

	-- making a fire hard to miss: the banner, the lamps, the orange screen edges

	local SYSTEMS = {
		{ Id = "Power", Targets = { "A" }, Room = "Substation" },
		{ Id = "Servers", Targets = { "B" }, Room = "Server Room" },
		{ Id = "Wiring", Targets = { "C" }, Room = "Server Room" },
	}

	t.test("burningRooms lists each burning room once, in the systems' order", function()
		expect.deepEqual(Fire.burningRooms({}, SYSTEMS), {})
		expect.deepEqual(Fire.burningRooms({ Fire_Servers = true }, SYSTEMS), { "Server Room" })
		expect.deepEqual(Fire.burningRooms({ Fire_Wiring = true, Fire_Servers = true, Fire_Power = true }, SYSTEMS), { "Substation", "Server Room" })
		expect.deepEqual(Fire.burningRooms({ Fire_Power = false, Fire_Servers = "yes" }, SYSTEMS), {})
	end)

	t.test("bannerText names the burning rooms in capitals, empty without a fire", function()
		expect.equal(Fire.bannerText({}), "")
		expect.equal(Fire.bannerText({ "Server Room" }), "FIRE: SERVER ROOM")
		expect.equal(Fire.bannerText({ "Substation", "Server Room" }), "FIRE: SUBSTATION, SERVER ROOM")
	end)

	t.test("heat: 1 where the fire burns you, 0 from NearRange, in between on the way", function()
		local cfg = { BurnRange = 4, NearRange = 14 }
		expect.near(Fire.heat(0, cfg), 1)
		expect.near(Fire.heat(4, cfg), 1)
		expect.near(Fire.heat(9, cfg), 0.5)
		expect.near(Fire.heat(14, cfg), 0)
		expect.near(Fire.heat(100, cfg), 0)
		expect.near(Fire.heat(nil, cfg), 0)
		expect.near(Fire.heat(0 / 0, cfg), 0)
	end)

	t.test("lampMode: the reactor alarm and a power cut come before a fire", function()
		expect.equal(Fire.lampMode(false, false, false), nil)
		expect.equal(Fire.lampMode(false, false, true), "Fire")
		expect.equal(Fire.lampMode(true, false, true), "Alarm")
		expect.equal(Fire.lampMode(true, false, false), "Alarm")
		expect.equal(Fire.lampMode(false, true, true), nil) -- a power cut: the server sets the lamps
		expect.equal(Fire.lampMode(true, true, false), nil)
	end)

	t.test("anyBurning: true while any system's fire burns", function()
		expect.falsy(Fire.anyBurning({}, SYSTEMS))
		expect.truthy(Fire.anyBurning({ Fire_Wiring = true }, SYSTEMS))
	end)
end
