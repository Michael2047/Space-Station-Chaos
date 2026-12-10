-- Tests for ReplicatedStorage.Shared.Fitness: the three "fitness" day tasks (user, 2026-12-05):
-- water the 5 potted plants (hold E at each), run 30 s on the treadmill (stepping off resets it) and
-- punch the punching bag 20 times (at most 2 hits a second). Pure logic, no services.
return function(t)
	local Fitness = require(game:GetService("ReplicatedStorage").Shared.Fitness)
	local expect = t.expect

	local CFG = {
		Plants = { HoldSeconds = 2, UseRange = 6 },
		Treadmill = { RunSeconds = 30, UseRange = 7 },
		Bag = { Hits = 20, MinInterval = 0.5, UseRange = 6, SwingDegrees = 6, SwingSeconds = 0.9 },
	}

	-- progressText: what the corkboard shows next to the task

	t.test("progressText is done / total, never above the total", function()
		expect.equal(Fitness.progressText(2, 5), "2/5")
		expect.equal(Fitness.progressText(0, 20), "0/20")
		expect.equal(Fitness.progressText(25, 20), "20/20")
		expect.equal(Fitness.progressText(-1, 5), "0/5")
		expect.equal(Fitness.progressText(0 / 0, 5), "0/5")
	end)

	-- plants

	t.test("water: a plant near the player is watered once a day", function()
		local plants = Fitness.newPlants()
		expect.equal(Fitness.water(plants, "P1", 3, CFG), "Ok")
		expect.equal(Fitness.water(plants, "P1", 3, CFG), "Already")
		expect.equal(Fitness.water(plants, "P2", 6, CFG), "Ok") -- exactly at the range
		expect.equal(Fitness.wateredCount(plants), 2)
	end)

	t.test("water: too far or without a character waters nothing", function()
		local plants = Fitness.newPlants()
		expect.equal(Fitness.water(plants, "P1", 6.1, CFG), "TooFar")
		expect.equal(Fitness.water(plants, "P1", nil, CFG), "TooFar")
		expect.equal(Fitness.water(plants, nil, 1, CFG), "Unknown")
		expect.equal(Fitness.wateredCount(plants), 0)
	end)

	t.test("isWatered and allWatered", function()
		local plants = Fitness.newPlants()
		Fitness.water(plants, "A", 1, CFG)
		expect.truthy(Fitness.isWatered(plants, "A"))
		expect.falsy(Fitness.isWatered(plants, "B"))
		expect.falsy(Fitness.allWatered(plants, 2))
		Fitness.water(plants, "B", 1, CFG)
		expect.truthy(Fitness.allWatered(plants, 2))
		expect.falsy(Fitness.allWatered(Fitness.newPlants(), 0)) -- no plants on the map: never done
	end)

	-- treadmill: one runner at a time

	t.test("canRun: a living player near a free treadmill", function()
		expect.equal(Fitness.canRun(nil, "Bob", 3, true, CFG), "Ok")
		expect.equal(Fitness.canRun("Ann", "Bob", 3, true, CFG), "Busy")
		expect.equal(Fitness.canRun("Bob", "Bob", 3, true, CFG), "AlreadyRunning")
		expect.equal(Fitness.canRun(nil, "Bob", 7.5, true, CFG), "TooFar")
		expect.equal(Fitness.canRun(nil, "Bob", nil, true, CFG), "TooFar")
		expect.equal(Fitness.canRun(nil, "Bob", 3, false, CFG), "Dead")
	end)

	t.test("runShare grows from 0 to 1 over RunSeconds", function()
		expect.equal(Fitness.runShare(100, 100, CFG), 0)
		expect.near(Fitness.runShare(100, 115, CFG), 0.5)
		expect.equal(Fitness.runShare(100, 130, CFG), 1)
		expect.equal(Fitness.runShare(100, 200, CFG), 1)
		expect.equal(Fitness.runShare(100, 90, CFG), 0) -- clock went back
		expect.equal(Fitness.runShare(nil, 100, CFG), 0)
	end)

	t.test("runDone only after the whole RunSeconds", function()
		expect.falsy(Fitness.runDone(100, 129.9, CFG))
		expect.truthy(Fitness.runDone(100, 130, CFG))
		expect.falsy(Fitness.runDone(nil, 130, CFG))
	end)

	t.test("runLeftText counts the seconds left, rounded up", function()
		expect.equal(Fitness.runLeftText(100, 100, CFG), "30 s")
		expect.equal(Fitness.runLeftText(100, 100.2, CFG), "30 s")
		expect.equal(Fitness.runLeftText(100, 129.5, CFG), "1 s")
		expect.equal(Fitness.runLeftText(100, 140, CFG), "0 s")
	end)

	-- punching bag: the team's hits of the day, at most one per MinInterval per player

	t.test("canPunch: alive, near the bag and not faster than MinInterval", function()
		expect.equal(Fitness.canPunch(nil, 10, 3, true, CFG), "Ok")
		expect.equal(Fitness.canPunch(9.6, 10, 3, true, CFG), "TooFast")
		expect.equal(Fitness.canPunch(9.5, 10, 3, true, CFG), "Ok") -- exactly MinInterval later
		expect.equal(Fitness.canPunch(nil, 10, 6.5, true, CFG), "TooFar")
		expect.equal(Fitness.canPunch(nil, 10, nil, true, CFG), "TooFar")
		expect.equal(Fitness.canPunch(nil, 10, 3, false, CFG), "Dead")
	end)

	t.test("canPunch: a clock that went back is too fast (no free hits)", function()
		expect.equal(Fitness.canPunch(20, 10, 3, true, CFG), "TooFast")
	end)

	t.test("punch counts the hits and says when the task is reached (once)", function()
		local bag = Fitness.newBag()
		for i = 1, 19 do
			expect.falsy(Fitness.punch(bag, CFG))
		end
		expect.equal(bag.Hits, 19)
		expect.truthy(Fitness.punch(bag, CFG)) -- the 20th
		expect.falsy(Fitness.punch(bag, CFG)) -- more hits are fine, but the task is done already
		expect.equal(bag.Hits, 21)
	end)

	-- swingAngles: how the bag leans after a hit (the clients animate it)

	t.test("swingAngles: tips away from the puncher, then swings back and settles", function()
		local dir = Vector3.new(1, 0, 0) -- the puncher pushes the bag towards +X
		local tilt0 = Fitness.swingTilt(dir, 0, CFG)
		expect.near(tilt0.Magnitude, 0, 1e-6) -- starts hanging straight
		local peak = Fitness.swingTilt(dir, CFG.Bag.SwingSeconds / 4, CFG)
		expect.truthy(peak.X > 0) -- out towards +X
		expect.near(peak.Magnitude, math.rad(CFG.Bag.SwingDegrees), 1e-3)
		local back = Fitness.swingTilt(dir, CFG.Bag.SwingSeconds * 0.75, CFG)
		expect.truthy(back.X < 0) -- swings back past the middle, a little less far
		expect.truthy(back.Magnitude < peak.Magnitude)
		expect.near(Fitness.swingTilt(dir, CFG.Bag.SwingSeconds, CFG).Magnitude, 0, 1e-6) -- still again
		expect.near(Fitness.swingTilt(dir, 99, CFG).Magnitude, 0, 1e-6)
	end)

	t.test("swingTilt ignores the height of the direction and broken input", function()
		local a = Fitness.swingTilt(Vector3.new(0, 5, 2), CFG.Bag.SwingSeconds / 4, CFG)
		expect.near(a.Y, 0, 1e-9)
		expect.truthy(a.Z > 0)
		expect.near(Fitness.swingTilt(Vector3.zero, 0.2, CFG).Magnitude, 0, 1e-9)
		expect.near(Fitness.swingTilt(Vector3.new(1, 0, 0), 0 / 0, CFG).Magnitude, 0, 1e-9)
	end)

	-- swingCFrame: turn a part about the hang point by a tilt (X / Z = lean towards +X / +Z)

	t.test("swingCFrame: no tilt keeps the part where it is", function()
		local hang = Vector3.new(0, 16, 0)
		local part = CFrame.new(0, 6, 0)
		local out = Fitness.swingCFrame(part, hang, Vector3.zero)
		expect.near((out.Position - part.Position).Magnitude, 0, 1e-6)
	end)

	t.test("swingCFrame: a lean towards +X moves the bottom towards +X, the hang point stays", function()
		local hang = Vector3.new(0, 16, 0)
		local out = Fitness.swingCFrame(CFrame.new(0, 6, 0), hang, Vector3.new(math.rad(10), 0, 0))
		expect.truthy(out.Position.X > 1.5) -- 10 studs below the hang point, 10 degrees out
		expect.near((out.Position - hang).Magnitude, 10, 1e-4)
		local top = Fitness.swingCFrame(CFrame.new(hang), hang, Vector3.new(math.rad(10), 0, 0))
		expect.near((top.Position - hang).Magnitude, 0, 1e-6)
	end)

	-- "Huss huss huss" (user, 2026-12-09, the TikTok meme): played on a combo of ComboHits quick
	-- punches by one player (then ComboCooldown quiet) and on the punch that finishes the task. The
	-- thud stays on every punch; the clip never starts again while it still plays (HussSeconds)
	local HUSS = {
		Bag = { ComboHits = 3, ComboSeconds = 1.6, ComboCooldown = 10, HussSeconds = 2 },
	}

	t.test("huss: three quick punches by one player play it, then the combo starts over", function()
		local h = Fitness.newHuss()
		expect.falsy(Fitness.huss(h, "A", 0, false, HUSS))
		expect.falsy(Fitness.huss(h, "A", 0.5, false, HUSS))
		expect.truthy(Fitness.huss(h, "A", 1.0, false, HUSS))
		-- the next three after the cooldown play it again, not one more punch
		expect.falsy(Fitness.huss(h, "A", 11.0, false, HUSS))
		expect.falsy(Fitness.huss(h, "A", 11.5, false, HUSS))
		expect.truthy(Fitness.huss(h, "A", 12.0, false, HUSS))
	end)

	t.test("huss: slow punches are no combo", function()
		local h = Fitness.newHuss()
		expect.falsy(Fitness.huss(h, "A", 0, false, HUSS))
		expect.falsy(Fitness.huss(h, "A", 1.0, false, HUSS))
		expect.falsy(Fitness.huss(h, "A", 2.0, false, HUSS)) -- 3 hits, but over 2 s
		expect.truthy(Fitness.huss(h, "A", 2.5, false, HUSS)) -- 1.0, 2.0, 2.5: within 1.6 s
	end)

	t.test("huss: each player has their own combo; two players do not add up", function()
		local h = Fitness.newHuss()
		expect.falsy(Fitness.huss(h, "A", 0, false, HUSS))
		expect.falsy(Fitness.huss(h, "B", 0.2, false, HUSS))
		expect.falsy(Fitness.huss(h, "A", 0.5, false, HUSS))
		expect.falsy(Fitness.huss(h, "B", 0.7, false, HUSS))
		expect.truthy(Fitness.huss(h, "A", 1.0, false, HUSS))
	end)

	t.test("huss: quiet for ComboCooldown after it played, whoever punches", function()
		local h = Fitness.newHuss()
		Fitness.huss(h, "A", 0, false, HUSS)
		Fitness.huss(h, "A", 0.5, false, HUSS)
		expect.truthy(Fitness.huss(h, "A", 1.0, false, HUSS))
		expect.falsy(Fitness.huss(h, "B", 2.0, false, HUSS))
		expect.falsy(Fitness.huss(h, "B", 2.5, false, HUSS))
		expect.falsy(Fitness.huss(h, "B", 3.0, false, HUSS)) -- a combo, but in the cooldown
		expect.falsy(Fitness.huss(h, "B", 3.5, false, HUSS))
	end)

	t.test("huss: the punch that finishes the task plays it, even in the cooldown, not over itself", function()
		local h = Fitness.newHuss()
		expect.truthy(Fitness.huss(h, "A", 0, true, HUSS)) -- a single finishing punch
		local h2 = Fitness.newHuss()
		Fitness.huss(h2, "A", 0, false, HUSS)
		Fitness.huss(h2, "A", 0.5, false, HUSS)
		expect.truthy(Fitness.huss(h2, "A", 1.0, false, HUSS)) -- a combo...
		expect.falsy(Fitness.huss(h2, "B", 1.5, true, HUSS)) -- ...still playing: not twice at once
		local h3 = Fitness.newHuss()
		Fitness.huss(h3, "A", 0, false, HUSS)
		Fitness.huss(h3, "A", 0.5, false, HUSS)
		Fitness.huss(h3, "A", 1.0, false, HUSS)
		expect.truthy(Fitness.huss(h3, "B", 4.0, true, HUSS)) -- in the cooldown, but finished
	end)

	t.test("huss: forget clears a player who left", function()
		local h = Fitness.newHuss()
		Fitness.huss(h, "A", 0, false, HUSS)
		Fitness.huss(h, "A", 0.5, false, HUSS)
		Fitness.forgetHuss(h, "A")
		expect.falsy(Fitness.huss(h, "A", 1.0, false, HUSS))
		expect.equal(h.Recent["Nope"], nil)
	end)

	t.test("Config.Fitness.Bag: a combo is possible at the punch pace, the clip fits the cooldown", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local bag = Config.Fitness.Bag
		expect.equal(bag.ComboHits, 3) -- three "huss" in the clip
		-- ComboHits counted punches need (ComboHits - 1) * MinInterval seconds at the fastest
		expect.truthy(bag.ComboSeconds >= (bag.ComboHits - 1) * bag.MinInterval)
		expect.truthy(bag.ComboCooldown > bag.HussSeconds)
		expect.truthy(bag.HussSeconds >= 1.93) -- the clip's length
	end)
end
