-- Tests for ReplicatedStorage.Shared.GameOverScene: the timeline of the game-over scene (user's
-- storyboard, 2026-12-02). A close-up of the station with blinking warning lights, the reactor blows
-- up (flash, shake, shockwave rings, debris, a mushroom cloud), the camera pulls back to a wide shot,
-- the stats panel appears; then a loop that never jumps: the ruins burn and smoke, the camera circles
-- slowly. Without a meltdown (won, everyone dead) the same flight over the whole, quiet station.
-- Positions are in the stage's own space: the station at the origin, up = +Y, its front to -Z.
return function(t)
	local GameOverScene = require(game:GetService("ReplicatedStorage").Shared.GameOverScene)
	local expect = t.expect

	local CFG = {
		WarningSeconds = 2,
		BlastSeconds = 1.5,
		PullbackSeconds = 3.5,
		CloseDistance = 150,
		CloseHeight = 45,
		CloseYawDegrees = 20,
		CloseLookHeight = 35,
		WideDistance = 560,
		WideHeight = 210,
		WideYawDegrees = 35,
		WideLookHeight = 110,
		OrbitDegreesPerSecond = 2,
		ShakeStuds = 4,
		ShakeSeconds = 1.2,
		FlashSeconds = 0.7,
		RingCount = 3,
		RingDelaySeconds = 0.25,
		RingSeconds = 1.6,
		RingRadius = 420,
		CloudGrowSeconds = 4,
		CloudHeatSeconds = 3,
		StemHeight = 230,
		CapRadius = 95,
		SmokeLifeSeconds = 9,
		SmokeRise = 22,
		SmokeDrift = 4,
		SmokeStartSize = 12,
		SmokeEndSize = 42,
		Gravity = 120,
		Closing = {
			WindowsStartSeconds = 1,
			WindowStepSeconds = 0.7,
			SmokeStopSeconds = 2.2,
			LightsOutSeconds = 3.8,
			SignSeconds = 4.3,
			ChainSeconds = 5.0,
			DropSeconds = 0.5,
			DropHeight = 22,
			PullbackAtSeconds = 6.5,
			PullbackSeconds = 3.5,
			CameraOffset = Vector3.new(16, 13, -42),
			LookOffset = Vector3.new(0, 9, 30),
			ApproachSeconds = 3.5,
			TopHeight = 320,
			TopBack = 60,
		},
	}

	local function dist(a: Vector3, b: Vector3): number
		return (a - b).Magnitude
	end

	-- which endings blow up (user: only a meltdown)

	t.test("isExplosion only for a meltdown", function()
		expect.truthy(GameOverScene.isExplosion("Meltdown"))
		expect.falsy(GameOverScene.isExplosion("AllDead"))
		expect.falsy(GameOverScene.isExplosion("Won"))
		expect.falsy(GameOverScene.isExplosion(nil))
		expect.falsy(GameOverScene.isExplosion("OutOfFuel")) -- out of fuel: a quiet scene, no blast
		expect.falsy(GameOverScene.isClosing("OutOfFuel"))
	end)

	t.test("timeline: the blast after the warning, the wide shot after the pull-back (about 7 s)", function()
		local tl = GameOverScene.timeline(CFG)
		expect.near(tl.BlastAt, 2)
		expect.near(tl.WideAt, 7)
		expect.near(GameOverScene.introSeconds(CFG), 7)
	end)

	-- the camera

	t.test("camera: starts close, ends wide, always aims above the station", function()
		local p0, look0 = GameOverScene.camera(0, CFG)
		local p1, look1 = GameOverScene.camera(7, CFG)
		expect.truthy(Vector2.new(p0.X, p0.Z).Magnitude < 160)
		expect.near(Vector2.new(p1.X, p1.Z).Magnitude, 560, 1)
		expect.near(p1.Y, 210, 1)
		expect.near(look0.X, 0)
		expect.near(look0.Z, 0)
		expect.truthy(look1.Y > look0.Y) -- the wide shot takes in the cloud
	end)

	t.test("camera: in front of the station (its front is -Z) at the start", function()
		local p0 = GameOverScene.camera(0, CFG)
		expect.truthy(p0.Z < 0)
	end)

	t.test("camera: no jumps anywhere along the way", function()
		local last = GameOverScene.camera(0, CFG)
		for i = 1, 400 do
			local p = GameOverScene.camera(i * 0.05, CFG)
			expect.truthy(dist(p, last) < 15) -- 0.05 s apart
			last = p
		end
	end)

	t.test("camera: the loop circles at the wide distance and height", function()
		for _, s in { 10, 40, 300 } do
			local p = GameOverScene.camera(s, CFG)
			expect.near(Vector2.new(p.X, p.Z).Magnitude, 560, 1)
			expect.near(p.Y, 210, 1)
		end
		local a = GameOverScene.camera(10, CFG)
		local b = GameOverScene.camera(10 + 360 / CFG.OrbitDegreesPerSecond, CFG)
		expect.near(dist(a, b), 0, 1e-3) -- a full circle comes back to the same spot
	end)

	t.test("camera tolerates a broken time", function()
		local p = GameOverScene.camera(0 / 0, CFG)
		expect.truthy(p.X == p.X)
	end)

	-- the blast

	t.test("shake: nothing before the blast or long after it, some right after it", function()
		expect.near(GameOverScene.shake(1, CFG).Magnitude, 0)
		expect.near(GameOverScene.shake(10, CFG).Magnitude, 0)
		local strongest = 0
		for i = 0, 10 do
			strongest = math.max(strongest, GameOverScene.shake(2 + i * 0.03, CFG).Magnitude)
		end
		expect.truthy(strongest > 1)
		expect.truthy(strongest <= 4 * math.sqrt(3) + 1e-6)
	end)

	t.test("flash: none before the blast, full at it, gone after FlashSeconds", function()
		expect.near(GameOverScene.flash(1.9, CFG), 1) -- transparency
		expect.near(GameOverScene.flash(2, CFG), 0)
		expect.near(GameOverScene.flash(2.7, CFG), 1)
		local mid = GameOverScene.flash(2.35, CFG)
		expect.truthy(mid > 0 and mid < 1)
	end)

	t.test("rings: each starts after the one before, grows to RingRadius and fades out", function()
		local r1 = GameOverScene.ring(2.1, 1, CFG)
		local r2 = GameOverScene.ring(2.1, 2, CFG)
		expect.truthy(r1.Visible)
		expect.falsy(r2.Visible) -- not yet (starts 0.25 s later)
		local early = GameOverScene.ring(2.2, 1, CFG)
		local later = GameOverScene.ring(3, 1, CFG)
		expect.truthy(later.Radius > early.Radius)
		expect.truthy(later.Transparency > early.Transparency)
		expect.falsy(GameOverScene.ring(2 + 1.6 + 0.01, 1, CFG).Visible) -- over
		expect.truthy(later.Radius <= 420)
	end)

	t.test("debris flies up and out and comes down to the ground, never below it", function()
		local v0 = Vector3.new(30, 80, 10)
		expect.near(dist(GameOverScene.debris(Vector3.zero, v0, 0, CFG), Vector3.zero), 0)
		local up = GameOverScene.debris(Vector3.zero, v0, 0.4, CFG)
		expect.truthy(up.Y > 0 and up.X > 0)
		local landed = GameOverScene.debris(Vector3.zero, v0, 10, CFG)
		expect.near(landed.Y, 0)
		local still = GameOverScene.debris(Vector3.zero, v0, 20, CFG)
		expect.near(dist(landed, still), 0) -- it lies where it fell
	end)

	-- the mushroom cloud

	t.test("cloudPuffs: a stem going up and a wide cap on top", function()
		local puffs = GameOverScene.cloudPuffs(CFG)
		expect.truthy(#puffs >= 12)
		local top, widest = 0, 0
		for _, p in puffs do
			top = math.max(top, p.Target.Y)
			widest = math.max(widest, Vector2.new(p.Target.X, p.Target.Z).Magnitude)
		end
		expect.truthy(top >= 200)
		expect.truthy(widest >= 60)
	end)

	t.test("puff: hidden before the blast, rises and grows, hot at first then cools", function()
		local puff = GameOverScene.cloudPuffs(CFG)[#GameOverScene.cloudPuffs(CFG)] -- a cap puff
		local before = GameOverScene.puff(puff, 1.5, CFG)
		expect.falsy(before.Visible)
		local early = GameOverScene.puff(puff, 2 + puff.Delay + 0.3, CFG)
		local grown = GameOverScene.puff(puff, 12, CFG)
		expect.truthy(early.Visible and grown.Visible)
		expect.truthy(grown.Offset.Y > early.Offset.Y)
		expect.truthy(grown.Size > early.Size)
		expect.truthy(early.Heat > grown.Heat)
		expect.near(grown.Heat, 0)
	end)

	t.test("puff: once grown it only breathes a little (the loop does not jump)", function()
		local puff = GameOverScene.cloudPuffs(CFG)[1]
		local a = GameOverScene.puff(puff, 20, CFG)
		local b = GameOverScene.puff(puff, 20.05, CFG)
		expect.truthy(math.abs(a.Size - b.Size) < 0.5)
		expect.near(dist(a.Offset, puff.Target), 0, puff.Size * 0.1)
	end)

	-- the endless smoke from the ruins

	t.test("smoke: rises, drifts, grows and fades; gone after its life", function()
		local young = GameOverScene.smoke(0.5, CFG) :: any
		local old = GameOverScene.smoke(8, CFG) :: any
		expect.truthy(old.Offset.Y > young.Offset.Y)
		expect.truthy(old.Offset.X > young.Offset.X) -- the wind
		expect.truthy(old.Size > young.Size)
		expect.truthy(old.Transparency > young.Transparency)
		expect.equal(GameOverScene.smoke(9.1, CFG), nil)
		expect.equal(GameOverScene.smoke(-1, CFG), nil)
	end)

	-- the warning lights

	t.test("beaconOn blinks before the blast; after it the lights are gone", function()
		local seen = {}
		for i = 0, 19 do
			seen[GameOverScene.beaconOn(i * 0.1, CFG, true)] = true
		end
		expect.truthy(seen[true] and seen[false])
		expect.falsy(GameOverScene.beaconOn(3, CFG, true))
		expect.truthy(GameOverScene.beaconOn(3, CFG, false) ~= nil) -- quiet ending: they keep blinking
	end)

	-- Bankruptcy (user, 2026-12-07): the station is closed. The camera stands at the gate, the windows
	-- go dark one group after another, the chimney stops smoking, the warning lights go out, a CLOSED
	-- sign and then a chain with a padlock drop onto the gate; the camera pulls back to the same wide
	-- circling shot as the other endings.

	t.test("isClosing only for bankruptcy; bankruptcy does not blow up", function()
		expect.truthy(GameOverScene.isClosing("Bankrupt"))
		expect.falsy(GameOverScene.isClosing("Meltdown"))
		expect.falsy(GameOverScene.isClosing("AllDead"))
		expect.falsy(GameOverScene.isClosing(nil))
		expect.falsy(GameOverScene.isExplosion("Bankrupt"))
	end)

	t.test("introSeconds: the closing takes its own time, the others as before", function()
		expect.near(GameOverScene.introSeconds(CFG, "Bankrupt"), 10)
		expect.near(GameOverScene.introSeconds(CFG, "Meltdown"), 7)
		expect.near(GameOverScene.introSeconds(CFG, "AllDead"), 7)
		expect.near(GameOverScene.introSeconds(CFG), 7)
	end)

	t.test("windowsLit: all lit, then one group goes dark every step", function()
		expect.equal(GameOverScene.windowsLit(0, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(0.99, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(1.0, CFG, 4), 3)
		expect.equal(GameOverScene.windowsLit(1.7, CFG, 4), 2)
		expect.equal(GameOverScene.windowsLit(3.1, CFG, 4), 0)
		expect.equal(GameOverScene.windowsLit(60, CFG, 4), 0)
	end)

	t.test("windowsLit of broken time: all lit", function()
		expect.equal(GameOverScene.windowsLit(nil, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(0 / 0, CFG, 4), 4)
	end)

	t.test("smoking until the chimney stops; the lights go out later", function()
		expect.truthy(GameOverScene.smoking(2.1, CFG))
		expect.falsy(GameOverScene.smoking(2.2, CFG))
		expect.falsy(GameOverScene.lightsOut(3.7, CFG))
		expect.truthy(GameOverScene.lightsOut(3.8, CFG))
	end)

	t.test("dropOffset: not there before its time, falls from DropHeight, lands at 0", function()
		expect.equal(GameOverScene.dropOffset(4.0, 4.3, CFG), nil)
		expect.near(GameOverScene.dropOffset(4.3, 4.3, CFG) :: number, 22)
		local mid = GameOverScene.dropOffset(4.55, 4.3, CFG) :: number
		expect.truthy(mid > 0 and mid < 22)
		expect.near(GameOverScene.dropOffset(4.8, 4.3, CFG) :: number, 0, 1e-6)
		expect.near(GameOverScene.dropOffset(30, 4.3, CFG) :: number, 0, 1e-6)
	end)

	t.test("dropOffset never goes under the ground (a small bounce stays above 0)", function()
		for i = 0, 40 do
			local h = GameOverScene.dropOffset(4.3 + i * 0.05, 4.3, CFG) :: number
			expect.truthy(h >= 0)
		end
	end)

	local GATE = Vector3.new(28, 5, -79)

	t.test("closingCamera: at the gate, looking past it at the station, until the pull-back", function()
		local p0, look0 = GameOverScene.closingCamera(0, CFG, GATE)
		expect.near(dist(p0, GATE + CFG.Closing.CameraOffset), 0, 1e-4)
		expect.near(dist(look0, GATE + CFG.Closing.LookOffset), 0, 1e-4)
		local p1 = GameOverScene.closingCamera(6.4, CFG, GATE)
		expect.near(dist(p1, p0), 0, 1e-4)
	end)

	t.test("closingCamera: ends in the same wide circling shot as the other endings", function()
		local p = GameOverScene.closingCamera(10, CFG, GATE)
		expect.near(Vector2.new(p.X, p.Z).Magnitude, 560, 1)
		expect.near(p.Y, 210, 1)
		local mid = GameOverScene.closingCamera(8.25, CFG, GATE)
		local d = Vector2.new(mid.X, mid.Z).Magnitude
		expect.truthy(d > Vector2.new(GATE.X + 16, GATE.Z - 42).Magnitude and d < 560)
	end)

	t.test("closingCamera: broken gate point falls back to the station's front", function()
		local p = GameOverScene.closingCamera(0, CFG, nil)
		expect.truthy(p.Z < 0) -- in front of the station
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby and no "DAY N COMPLETE" screen; straight to the
	-- station's gate with the bail-out window, then the closing
	t.test("closingTime: stands at 0 while the bail-out window waits, then counts from the shift's end", function()
		expect.equal(GameOverScene.closingTime(12, nil), 0)
		expect.equal(GameOverScene.closingTime(12, 10), 2)
		expect.equal(GameOverScene.closingTime(9, 10), 0)
	end)
	-- the bankrupt evening (user, 2026-12-07): first the station from above, then the camera flies to
	-- the gate, then the bail-out window pops up
	t.test("approachCamera: from high above the station down to the gate shot", function()
		local gate = Vector3.new(28, 5, -78)
		local p0, l0 = GameOverScene.approachCamera(0, CFG, gate)
		expect.near(p0.Y, 320, 0.01)
		expect.truthy(Vector2.new(p0.X, p0.Z).Magnitude <= 61) -- right above, a little in front
		expect.truthy(l0.Y < 50) -- looks down at the station
		local closePos, closeLook = GameOverScene.closingCamera(0, CFG, gate)
		local p1, l1 = GameOverScene.approachCamera(3.5, CFG, gate)
		expect.truthy(dist(p1, closePos) < 0.01 and dist(l1, closeLook) < 0.01)
		local p2 = GameOverScene.approachCamera(9, CFG, gate)
		expect.truthy(dist(p2, closePos) < 0.01)
		local mid = GameOverScene.approachCamera(1.75, CFG, gate)
		expect.truthy(mid.Y < 320 and mid.Y > closePos.Y)
		local pn = GameOverScene.approachCamera(0, CFG, nil) -- no gate part: still above the station
		expect.near(pn.Y, 320, 0.01)
	end)
end
