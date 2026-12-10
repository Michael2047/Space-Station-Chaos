-- Tests for ReplicatedStorage.Shared.Puddles: when puddles come back, mopping, the mop's wear,
-- slipping in a puddle and the list of spots.
return function(t)
	local Puddles = require(game:GetService("ReplicatedStorage").Shared.Puddles)
	local expect = t.expect

	local CFG = {
		RespawnMinSeconds = 120,
		RespawnMaxSeconds = 180,
		MopDurability = 5,
		MopRange = 8,
		MopSeconds = 1.5,
		MopLatency = 0.3,
		TripRadius = 2.5,
		TripHeight = 4,
		TripSeconds = 2,
		Cooldown = 1,
		Kinds = {
			Water = { Label = "Water puddle", Toxic = false },
			Toxic = { Label = "Toxic puddle", Toxic = true },
		},
	}

	-- respawnDelay: a random time between RespawnMinSeconds and RespawnMaxSeconds

	t.test("respawnDelay spreads a random 0..1 over min..max", function()
		expect.near(Puddles.respawnDelay(0, CFG), 120)
		expect.near(Puddles.respawnDelay(0.5, CFG), 150)
		expect.near(Puddles.respawnDelay(1, CFG), 180)
	end)

	t.test("respawnDelay stays within min..max for broken randoms", function()
		expect.near(Puddles.respawnDelay(-3, CFG), 120)
		expect.near(Puddles.respawnDelay(7, CFG), 180)
		expect.near(Puddles.respawnDelay(0 / 0, CFG), 120)
		expect.near(Puddles.respawnDelay(nil, CFG), 120)
	end)

	-- pickFreeSpot: the next puddle goes to a random spot that has none lying there

	local SPOTS = {
		{ Id = "A", Kind = "Water", Position = Vector3.zero },
		{ Id = "B", Kind = "Toxic", Position = Vector3.zero },
		{ Id = "C", Kind = "Water", Position = Vector3.zero },
	}

	t.test("pickFreeSpot spreads a random 0..1 over the free spots", function()
		expect.equal(Puddles.pickFreeSpot(SPOTS, {}, 0).Id, "A")
		expect.equal(Puddles.pickFreeSpot(SPOTS, {}, 0.5).Id, "B")
		expect.equal(Puddles.pickFreeSpot(SPOTS, {}, 0.99).Id, "C")
		expect.equal(Puddles.pickFreeSpot(SPOTS, {}, 1).Id, "C")
	end)

	t.test("pickFreeSpot skips spots with a puddle lying there", function()
		local taken = { A = true, C = true }
		expect.equal(Puddles.pickFreeSpot(SPOTS, taken, 0).Id, "B")
		expect.equal(Puddles.pickFreeSpot(SPOTS, taken, 0.99).Id, "B")
	end)

	t.test("pickFreeSpot gives nil when every spot has its puddle or there are none", function()
		expect.equal(Puddles.pickFreeSpot(SPOTS, { A = true, B = true, C = true }, 0.5), nil)
		expect.equal(Puddles.pickFreeSpot({}, {}, 0.5), nil)
	end)

	t.test("pickFreeSpot with a broken random picks the first free spot", function()
		expect.equal(Puddles.pickFreeSpot(SPOTS, { A = true }, 0 / 0).Id, "B")
		expect.equal(Puddles.pickFreeSpot(SPOTS, { A = true }, nil).Id, "B")
		expect.equal(Puddles.pickFreeSpot(SPOTS, { A = true }, -2).Id, "B")
	end)

	-- spawnStep: one timer for the whole station; when it runs out one puddle appears and it starts again

	t.test("spawnStep does nothing before the timer runs out", function()
		local spot, nextAt = Puddles.spawnStep(100, 99, SPOTS, {}, 0, 150)
		expect.equal(spot, nil)
		expect.equal(nextAt, 100)
	end)

	t.test("spawnStep gives one spot when the timer runs out and starts the timer again from now", function()
		local spot, nextAt = Puddles.spawnStep(100, 101, SPOTS, {}, 0, 150)
		expect.equal(spot.Id, "A")
		expect.equal(nextAt, 101 + 150)
	end)

	t.test("spawnStep with every spot taken places nothing but still starts the timer again", function()
		local spot, nextAt = Puddles.spawnStep(100, 101, SPOTS, { A = true, B = true, C = true }, 0, 150)
		expect.equal(spot, nil)
		expect.equal(nextAt, 251)
	end)

	t.test("spawnStep without a timer starts one", function()
		local spot, nextAt = Puddles.spawnStep(nil, 50, SPOTS, {}, 0, 150)
		expect.equal(spot, nil)
		expect.equal(nextAt, 200)
	end)

	-- dripLifetime: a drop lives just long enough to fall from the leak to the floor below it

	t.test("dripLifetime is the time to fall the height (start speed + acceleration)", function()
		local life = Puddles.dripLifetime(7, 1, 40)
		expect.near(1 * life + 0.5 * 40 * life * life, 7, 1e-6)
		expect.near(Puddles.dripLifetime(20, 0, 40), 1, 1e-6) -- 20 = 0.5 * 40 * 1^2
	end)

	t.test("dripLifetime is 0 for no height or broken numbers", function()
		expect.equal(Puddles.dripLifetime(0, 1, 40), 0)
		expect.equal(Puddles.dripLifetime(-3, 1, 40), 0)
		expect.equal(Puddles.dripLifetime(0 / 0, 1, 40), 0)
		expect.equal(Puddles.dripLifetime(7, 1, 0), 0)
	end)

	-- canMop: only with a mop in your hands, close enough

	t.test("canMop with a mop in reach", function()
		expect.equal(Puddles.canMop("Mop", 5, 3, CFG), "Ok")
		expect.equal(Puddles.canMop("Mop", 1, 8, CFG), "Ok")
	end)

	t.test("canMop needs a mop with wipes left", function()
		expect.equal(Puddles.canMop(nil, nil, 3, CFG), "NoMop")
		expect.equal(Puddles.canMop("FireExtinguisher", nil, 3, CFG), "NoMop")
		expect.equal(Puddles.canMop("MopStick", nil, 3, CFG), "NoMop")
		expect.equal(Puddles.canMop("Mop", 0, 3, CFG), "NoMop")
	end)

	t.test("canMop a mop without a count is a new one", function()
		expect.equal(Puddles.canMop("Mop", nil, 3, CFG), "Ok")
	end)

	t.test("canMop is TooFar out of reach or without a character", function()
		expect.equal(Puddles.canMop("Mop", 5, 8.1, CFG), "TooFar")
		expect.equal(Puddles.canMop("Mop", 5, nil, CFG), "TooFar")
		expect.equal(Puddles.canMop("Mop", 5, 0 / 0, CFG), "TooFar")
	end)

	-- wipe: one wipe used up; a toxic puddle contaminates the mop for good; the last wipe breaks it

	t.test("wipe uses up one wipe", function()
		local result = Puddles.wipe(5, false, "Water", CFG)
		expect.equal(result.UsesLeft, 4)
		expect.falsy(result.Contaminated)
		expect.falsy(result.Broken)
	end)

	t.test("wipe of a toxic puddle contaminates the mop", function()
		local result = Puddles.wipe(4, false, "Toxic", CFG)
		expect.equal(result.UsesLeft, 3)
		expect.truthy(result.Contaminated)
	end)

	t.test("a contaminated mop stays contaminated after water", function()
		local result = Puddles.wipe(3, true, "Water", CFG)
		expect.truthy(result.Contaminated)
	end)

	t.test("the last wipe breaks the mop", function()
		local result = Puddles.wipe(1, false, "Water", CFG)
		expect.equal(result.UsesLeft, 0)
		expect.truthy(result.Broken)
	end)

	t.test("five wipes of a new mop break it on the fifth", function()
		local uses, dirty = nil, false
		for i = 1, 5 do
			local result = Puddles.wipe(uses, dirty, "Water", CFG)
			uses, dirty = result.UsesLeft, result.Contaminated
			expect.equal(result.Broken, i == 5)
		end
	end)

	t.test("wipe with a broken count treats it as a new mop, never below 0", function()
		expect.equal(Puddles.wipe(nil, nil, "Water", CFG).UsesLeft, 4)
		expect.equal(Puddles.wipe(0 / 0, nil, "Water", CFG).UsesLeft, 4)
		expect.equal(Puddles.wipe(-2, nil, "Water", CFG).UsesLeft, 0)
		expect.truthy(Puddles.wipe(-2, nil, "Water", CFG).Broken)
		expect.equal(Puddles.wipe(99, nil, "Water", CFG).UsesLeft, 4) -- never more than a new mop
	end)

	t.test("wipe of an unknown puddle kind does not contaminate", function()
		expect.falsy(Puddles.wipe(5, false, "Lava", CFG).Contaminated)
		expect.falsy(Puddles.wipe(5, nil, nil, CFG).Contaminated)
	end)

	-- mopDone: the right mouse button held on a puddle long enough (the server times it, allowing
	-- for a little network delay)

	t.test("mopDone after MopSeconds, a little earlier for the network delay", function()
		expect.truthy(Puddles.mopDone(10, 11.5, CFG))
		expect.truthy(Puddles.mopDone(10, 11.2, CFG)) -- 1.5 - 0.3
		expect.truthy(Puddles.mopDone(10, 30, CFG))
	end)

	t.test("mopDone not too early, nor without a start", function()
		expect.falsy(Puddles.mopDone(10, 11.1, CFG))
		expect.falsy(Puddles.mopDone(10, 10, CFG))
		expect.falsy(Puddles.mopDone(nil, 11.5, CFG))
		expect.falsy(Puddles.mopDone(0 / 0, 11.5, CFG))
	end)

	-- toxicDamage: standing in a toxic puddle hurts, unless you wear a hazmat suit

	t.test("toxicDamage hurts ToxicDamagePerSecond while standing in a toxic puddle", function()
		local cfg = table.clone(CFG)
		cfg.ToxicDamagePerSecond = 5
		expect.near(Puddles.toxicDamage(true, false, 1, cfg), 5)
		expect.near(Puddles.toxicDamage(true, false, 0.1, cfg), 0.5)
	end)

	t.test("toxicDamage is 0 in a hazmat suit, out of the puddle, or for broken time", function()
		local cfg = table.clone(CFG)
		cfg.ToxicDamagePerSecond = 5
		expect.equal(Puddles.toxicDamage(true, true, 1, cfg), 0)
		expect.equal(Puddles.toxicDamage(false, false, 1, cfg), 0)
		expect.equal(Puddles.toxicDamage(true, false, -1, cfg), 0)
		expect.equal(Puddles.toxicDamage(true, false, 0 / 0, cfg), 0)
		expect.equal(Puddles.toxicDamage(true, false, nil, cfg), 0)
	end)

	t.test("isToxic only for a toxic puddle kind", function()
		expect.truthy(Puddles.isToxic("Toxic", CFG))
		expect.falsy(Puddles.isToxic("Water", CFG))
		expect.falsy(Puddles.isToxic("Lava", CFG))
		expect.falsy(Puddles.isToxic(nil, CFG))
	end)

	-- mopLabel: the mop's name shows the wipes left

	t.test("mopLabel shows wipes left of the durability", function()
		expect.equal(Puddles.mopLabel("Mop", 3, CFG), "Mop 3/5")
		expect.equal(Puddles.mopLabel("Mop", nil, CFG), "Mop 5/5")
		expect.equal(Puddles.mopLabel("Mop", -1, CFG), "Mop 0/5")
	end)

	-- stepsIn / canTrip: walking through a puddle trips you

	t.test("stepsIn when standing on the puddle", function()
		local puddle = Vector3.new(10, 0, 10)
		expect.truthy(Puddles.stepsIn(puddle, Vector3.new(10, 3, 10), CFG))
		expect.truthy(Puddles.stepsIn(puddle, Vector3.new(12.4, 3, 10), CFG))
	end)

	t.test("stepsIn is false beside, below or high above the puddle", function()
		local puddle = Vector3.new(10, 0, 10)
		expect.falsy(Puddles.stepsIn(puddle, Vector3.new(12.6, 3, 10), CFG))
		expect.falsy(Puddles.stepsIn(puddle, Vector3.new(10, -3, 10), CFG)) -- the floor below
		expect.falsy(Puddles.stepsIn(puddle, Vector3.new(10, 4.5, 10), CFG)) -- a balcony above
	end)

	-- The character is scaled up (Config.Character.Scale): its root stands 3 * Scale above the floor
	-- (R6: 2 of legs + half the torso), a little higher on stairs or while walking. With TripHeight 4 a
	-- 1.5x body (root at 4.5) never tripped.
	t.test("with the game's config a scaled-up player standing in the puddle trips", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local floorY = 1
		local puddle = Vector3.new(10, floorY + 0.06, 10)
		local standing = floorY + 3 * Config.Character.Scale
		expect.truthy(Puddles.stepsIn(puddle, Vector3.new(10, standing, 10), Config.Puddles))
		expect.truthy(Puddles.stepsIn(puddle, Vector3.new(11, standing + 0.6, 10), Config.Puddles))
	end)

	t.test("with the game's config jumping clear over the puddle does not trip", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local floorY = 1
		local puddle = Vector3.new(10, floorY + 0.06, 10)
		local standing = floorY + 3 * Config.Character.Scale
		expect.falsy(Puddles.stepsIn(puddle, Vector3.new(10, standing + 3, 10), Config.Puddles))
	end)

	t.test("canTrip not while already down nor right after getting up", function()
		expect.truthy(Puddles.canTrip(nil, 10, CFG))
		expect.falsy(Puddles.canTrip(10, 11, CFG))
		expect.falsy(Puddles.canTrip(10, 12.9, CFG))
		expect.truthy(Puddles.canTrip(10, 13, CFG))
	end)

	-- validSpots: the predefined places (Shared.PuddleSpots) that are usable

	t.test("validSpots keeps spots with an id, a known kind and a position", function()
		local spots = Puddles.validSpots({
			{ Id = "A", Kind = "Water", Position = Vector3.new(1, 0, 1) },
			{ Id = "B", Kind = "Toxic", Position = Vector3.new(2, 0, 2) },
		}, CFG)
		expect.equal(#spots, 2)
		expect.equal(spots[1].Id, "A")
		expect.equal(spots[2].Kind, "Toxic")
	end)

	t.test("validSpots drops broken and duplicate spots", function()
		local spots = Puddles.validSpots({
			{ Id = "A", Kind = "Water", Position = Vector3.new(1, 0, 1) },
			{ Id = "A", Kind = "Toxic", Position = Vector3.new(2, 0, 2) }, -- same id
			{ Id = "C", Kind = "Lava", Position = Vector3.new(3, 0, 3) }, -- unknown kind
			{ Id = "D", Kind = "Water", Position = "here" }, -- no position
			{ Kind = "Water", Position = Vector3.new(4, 0, 4) }, -- no id
			"junk",
		}, CFG)
		expect.equal(#spots, 1)
		expect.equal(spots[1].Id, "A")
		expect.equal(#Puddles.validSpots(nil, CFG), 0)
	end)

	-- the real list of spots

	t.test("PuddleSpots: every predefined spot is valid, with a toxic and a water one", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local PuddleSpots = require(game:GetService("ReplicatedStorage").Shared.PuddleSpots)
		local spots = Puddles.validSpots(PuddleSpots.Spots, Config.Puddles)
		expect.equal(#spots, #PuddleSpots.Spots)
		local kinds = {}
		for _, spot in spots do
			kinds[spot.Kind] = true
		end
		expect.truthy(kinds.Toxic)
		expect.truthy(kinds.Water)
		expect.equal(typeof(PuddleSpots.MopStart), "CFrame")
	end)

	t.test("PuddleSpots: the spots under the leaking pipes exist with their kinds", function()
		local PuddleSpots = require(game:GetService("ReplicatedStorage").Shared.PuddleSpots)
		local byId = {}
		for _, spot in PuddleSpots.Spots do
			byId[spot.Id] = spot
		end
		-- the ship (2026-12-10): one spot in each of the old places, in the ship's rooms
		local expected = {
			EngineCore = "Toxic", EngineeringCooling = "Water",
			LifeSupportLeak = "Water", CorridorLeak = "Water", RecyclingLeak = "Toxic", EngineWestLeak = "Toxic",
		}
		for id, kind in expected do
			expect.truthy(byId[id] ~= nil)
			expect.equal(byId[id].Kind, kind)
		end
		expect.equal(#PuddleSpots.Spots, 6)
	end)

	-- the ship's decks (1.5x, 2026-12-10): main deck floor top y 1, the engine pit -17, the engineering
	-- deck -42; the hull from x -192 (nose) to 114 (stern), z -40.5 .. 40.5
	t.test("PuddleSpots: every spot lies on a ship deck, inside the hull", function()
		local PuddleSpots = require(game:GetService("ReplicatedStorage").Shared.PuddleSpots)
		for _, spot in PuddleSpots.Spots do
			local y = spot.Position.Y
			expect.truthy(y == 1 or y == -17 or y == -42)
			expect.truthy(spot.Position.X > -192 and spot.Position.X < 114)
			expect.truthy(math.abs(spot.Position.Z) < 40.5)
		end
		local mop = PuddleSpots.MopStart.Position -- on the toilet floor (x -156 .. -120, z 7.5 .. 40.5)
		expect.truthy(mop.X > -156 and mop.X < -120 and mop.Z > 7.5 and mop.Z < 40.5)
		expect.truthy(mop.Y > 1 and mop.Y < 2)
	end)
end
