-- Tests for ReplicatedStorage.Shared.GameOverScene: the timeline of the game-over scene in space
-- (user's picks, 2026-12-10). The old ship with Earth far behind it.
-- Meltdown: the red lights blink, the stern engine blows up (flash, shake, a shockwave ring, a fireball
-- that fades fast), the ship breaks in two; the halves and the debris drift apart and spin, no gravity.
-- Bankrupt: the windows go dark group by group, the engine glow dies, a mission-control tug flies in,
-- hooks the ship with a cable and tows it back toward Earth.
-- OutOfFuel: the engine sputters and dies, the windows turn red, the ship drifts away slowly.
-- Won / everyone dead: the camera flies round the quiet ship.
-- Positions are in the stage's own space: the ship's break point at the origin, up = +Y, its nose to
-- -X, its side to the camera (-Z).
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
		DriftSeconds = 6,
		BreakSeparation = 60,
		BreakTiltDegrees = 25,
		BreakSpinDegreesPerSecond = 1.5,
		FireballGrowSeconds = 0.6,
		FireballSeconds = 2.5,
		FireballSize = 120,
		SparkLifeSeconds = 2,
		SparkSpeed = 12,
		SparkSize = 3,
		EarthPosition = Vector3.new(1400, 250, 2200),
		Dark = {
			SputterSeconds = 2.5,
			RedSeconds = 3,
			DriftAtSeconds = 3.5,
			DriftDirection = Vector3.new(-0.3, -0.1, 1),
			DriftDistance = 150,
			DriftSeconds = 20,
			RollDegreesPerSecond = 3,
		},
		Closing = {
			WindowsStartSeconds = 1,
			WindowStepSeconds = 0.7,
			LightsOutSeconds = 3.8,
			EngineOffSeconds = 0.5,
			EngineFadeSeconds = 2,
			TugArriveAtSeconds = 2.5,
			TugArriveSeconds = 2.5,
			TugFrom = Vector3.new(350, 60, 700),
			CableSeconds = 5.2,
			TowAtSeconds = 5.8,
			TowDistance = 600,
			TowSeconds = 6,
			PullbackAtSeconds = 6.5,
			PullbackSeconds = 3.5,
			CameraOffset = Vector3.new(60, 30, -170),
			LookOffset = Vector3.new(60, 0, 0),
			FollowCamera = Vector3.new(-150, 140, -420),
			ApproachSeconds = 3.5,
			TopHeight = 320,
			TopBack = 60,
		},
	}

	local function dist(a: Vector3, b: Vector3): number
		return (a - b).Magnitude
	end

	-- which ending plays which scene

	t.test("each ending has its own scene: Meltdown blows up, Bankrupt is towed, OutOfFuel goes dark", function()
		expect.truthy(GameOverScene.isExplosion("Meltdown"))
		expect.truthy(GameOverScene.isClosing("Bankrupt"))
		expect.truthy(GameOverScene.isOutOfFuel("OutOfFuel"))
		for _, reason in { "AllDead", "Won", nil, 5 } do
			expect.falsy(GameOverScene.isExplosion(reason))
			expect.falsy(GameOverScene.isClosing(reason))
			expect.falsy(GameOverScene.isOutOfFuel(reason))
		end
		expect.falsy(GameOverScene.isExplosion("Bankrupt"))
		expect.falsy(GameOverScene.isExplosion("OutOfFuel"))
		expect.falsy(GameOverScene.isClosing("OutOfFuel"))
		expect.falsy(GameOverScene.isOutOfFuel("Meltdown"))
	end)

	t.test("timeline: the blast after the warning, the wide shot after the pull-back (about 7 s)", function()
		local tl = GameOverScene.timeline(CFG)
		expect.near(tl.BlastAt, 2)
		expect.near(tl.WideAt, 7)
		expect.near(GameOverScene.introSeconds(CFG), 7)
	end)

	t.test("introSeconds: the towing takes its own time, the others the same", function()
		expect.near(GameOverScene.introSeconds(CFG, "Bankrupt"), 10)
		expect.near(GameOverScene.introSeconds(CFG, "Meltdown"), 7)
		expect.near(GameOverScene.introSeconds(CFG, "OutOfFuel"), 7)
		expect.near(GameOverScene.introSeconds(CFG, "AllDead"), 7)
	end)

	-- the camera (every ending but the towing)

	t.test("camera: starts close, ends wide", function()
		local p0, look0 = GameOverScene.camera(0, CFG)
		local p1, look1 = GameOverScene.camera(7, CFG)
		expect.truthy(Vector2.new(p0.X, p0.Z).Magnitude < 160)
		expect.near(Vector2.new(p1.X, p1.Z).Magnitude, 560, 1)
		expect.near(p1.Y, 210, 1)
		expect.near(look0.X, 0)
		expect.near(look0.Z, 0)
		expect.near(look0.Y, 35)
		expect.near(look1.Y, 110)
	end)

	t.test("camera: on the ship's side that faces the camera (-Z) at the start", function()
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

	-- no gravity in space: a piece thrown out slows down (so the loop stays in the shot) but never falls

	t.test("drift: nothing before the blast, then out along its push, slower and slower, never back", function()
		local v0 = Vector3.new(30, -20, 10)
		expect.near(GameOverScene.drift(v0, -1, CFG).Magnitude, 0)
		expect.near(GameOverScene.drift(v0, 0, CFG).Magnitude, 0)
		local a = GameOverScene.drift(v0, 1, CFG)
		local b = GameOverScene.drift(v0, 2, CFG)
		local c = GameOverScene.drift(v0, 3, CFG)
		expect.near(a.Unit:Dot(v0.Unit), 1, 1e-4) -- straight along the push: no falling
		expect.truthy(b.Magnitude > a.Magnitude and c.Magnitude > b.Magnitude)
		expect.truthy((b - a).Magnitude > (c - b).Magnitude) -- slowing
		expect.truthy(GameOverScene.drift(v0, 1000, CFG).Magnitude <= v0.Magnitude * CFG.DriftSeconds + 1e-3)
		expect.truthy(GameOverScene.drift(v0, 0 / 0, CFG).Magnitude == 0)
	end)

	t.test("halfPose: whole before the blast; the halves move apart and turn opposite ways", function()
		local front0 = GameOverScene.halfPose(-1, 1.9, CFG)
		expect.near(front0.Position.Magnitude, 0)
		expect.near(front0.LookVector:Dot(Vector3.new(0, 0, -1)), 1, 1e-6)
		local front = GameOverScene.halfPose(-1, 6, CFG)
		local back = GameOverScene.halfPose(1, 6, CFG)
		expect.truthy(front.Position.X < -10) -- the nose half goes forward (-X)
		expect.truthy(back.Position.X > 10) -- the engine half backward
		local _, _, frontRoll = front:ToEulerAnglesXYZ()
		local _, _, backRoll = back:ToEulerAnglesXYZ()
		expect.truthy(frontRoll * backRoll < 0) -- they tip opposite ways
	end)

	t.test("halfPose: no jumps, apart no more than BreakSeparation, still turning slowly in the loop", function()
		local last = GameOverScene.halfPose(1, 2, CFG)
		for i = 1, 600 do
			local p = GameOverScene.halfPose(1, 2 + i * 0.05, CFG)
			expect.truthy(dist(p.Position, last.Position) < 5)
			expect.truthy(p.Position.Magnitude <= CFG.BreakSeparation + 1e-3)
			last = p
		end
		local a = GameOverScene.halfPose(1, 60, CFG)
		local b = GameOverScene.halfPose(1, 70, CFG)
		expect.truthy(a.LookVector:Dot(b.LookVector) < 0.9999 or a.UpVector:Dot(b.UpVector) < 0.9999)
	end)

	t.test("fireball: hidden before the blast, grows fast, then fades and is gone (no mushroom cloud)", function()
		expect.falsy(GameOverScene.fireball(1.9, CFG).Visible)
		local start = GameOverScene.fireball(2.05, CFG)
		local grown = GameOverScene.fireball(2.6, CFG)
		local late = GameOverScene.fireball(4.2, CFG)
		expect.truthy(start.Visible and grown.Visible and late.Visible)
		expect.truthy(start.Size < grown.Size)
		expect.near(grown.Size, 120, 1e-3)
		expect.truthy(late.Transparency > grown.Transparency)
		expect.truthy(late.Heat < start.Heat)
		expect.falsy(GameOverScene.fireball(4.6, CFG).Visible)
		expect.falsy(GameOverScene.fireball(60, CFG).Visible)
	end)

	t.test("spark: flies out from its spot and fades; gone after its life", function()
		expect.equal(GameOverScene.spark(-0.1, CFG), nil)
		expect.equal(GameOverScene.spark(2.1, CFG), nil)
		expect.equal(GameOverScene.spark(0 / 0, CFG), nil)
		local a = GameOverScene.spark(0.2, CFG) :: any
		local b = GameOverScene.spark(1.5, CFG) :: any
		expect.truthy(b.Distance > a.Distance)
		expect.truthy(b.Transparency > a.Transparency)
		expect.near(a.Distance, 12 * 0.2, 1e-6)
	end)

	t.test("beaconOn blinks before the blast; after it the lights are gone", function()
		local seen = {}
		for i = 0, 19 do
			seen[GameOverScene.beaconOn(i * 0.1, CFG, true)] = true
		end
		expect.truthy(seen[true] and seen[false])
		expect.falsy(GameOverScene.beaconOn(3, CFG, true))
		expect.truthy(GameOverScene.beaconOn(3, CFG, false) ~= nil) -- quiet ending: they keep blinking
	end)

	-- the engine's blue glow (1 = full, 0 = out)

	t.test("engineGlow: steady for a quiet ending; gone with the blast on a meltdown", function()
		for _, s in { 0, 3, 60 } do
			expect.near(GameOverScene.engineGlow(s, CFG, "AllDead"), 1)
		end
		expect.near(GameOverScene.engineGlow(1.9, CFG, "Meltdown"), 1)
		expect.near(GameOverScene.engineGlow(2, CFG, "Meltdown"), 0)
	end)

	t.test("engineGlow out of fuel: sputters (on and off) for SputterSeconds, then out for good", function()
		local seen = { on = false, off = false }
		for i = 0, 24 do
			local g = GameOverScene.engineGlow(i * 0.1, CFG, "OutOfFuel")
			if g > 0.5 then
				seen.on = true
			elseif g < 0.3 then
				seen.off = true
			end
		end
		expect.truthy(seen.on and seen.off)
		expect.near(GameOverScene.engineGlow(2.5, CFG, "OutOfFuel"), 0)
		expect.near(GameOverScene.engineGlow(60, CFG, "OutOfFuel"), 0)
	end)

	t.test("engineGlow towed: full, then fades out after EngineOffSeconds (the towing's own clock)", function()
		expect.near(GameOverScene.engineGlow(0.4, CFG, "Bankrupt"), 1)
		local mid = GameOverScene.engineGlow(1.5, CFG, "Bankrupt")
		expect.truthy(mid > 0 and mid < 1)
		expect.near(GameOverScene.engineGlow(2.5, CFG, "Bankrupt"), 0)
	end)

	-- out of fuel: red emergency light, the dead ship drifts away

	t.test("windowsRed: only out of fuel, from RedSeconds on", function()
		expect.falsy(GameOverScene.windowsRed(2.9, CFG))
		expect.truthy(GameOverScene.windowsRed(3, CFG))
		expect.falsy(GameOverScene.windowsRed(0 / 0, CFG))
	end)

	t.test("fuelDrift: still until DriftAtSeconds, then slowly away along DriftDirection and rolling", function()
		local p0, r0 = GameOverScene.fuelDrift(3.4, CFG)
		expect.near(p0.Magnitude, 0)
		expect.near(r0, 0)
		local p1, r1 = GameOverScene.fuelDrift(10, CFG)
		expect.near(p1.Unit:Dot(CFG.Dark.DriftDirection.Unit), 1, 1e-4)
		expect.truthy(r1 > 0)
		local p2 = GameOverScene.fuelDrift(1000, CFG)
		expect.truthy(p2.Magnitude <= 150 + 1e-3)
		local last = GameOverScene.fuelDrift(0, CFG)
		for i = 1, 600 do
			local p = GameOverScene.fuelDrift(i * 0.1, CFG)
			expect.truthy(dist(p, last) < 2) -- slow, no jumps
			last = p
		end
	end)

	-- Bankrupt: towed home. The towing's own clock stands at 0 while the bail-out window waits.

	t.test("closingTime: stands at 0 while the bail-out window waits, then counts from the mission's end", function()
		expect.equal(GameOverScene.closingTime(12, nil), 0)
		expect.equal(GameOverScene.closingTime(12, 10), 2)
		expect.equal(GameOverScene.closingTime(9, 10), 0)
	end)

	t.test("windowsLit: all lit, then one group goes dark every step", function()
		expect.equal(GameOverScene.windowsLit(0, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(0.99, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(1.0, CFG, 4), 3)
		expect.equal(GameOverScene.windowsLit(1.7, CFG, 4), 2)
		expect.equal(GameOverScene.windowsLit(3.1, CFG, 4), 0)
		expect.equal(GameOverScene.windowsLit(60, CFG, 4), 0)
		expect.equal(GameOverScene.windowsLit(nil, CFG, 4), 4)
		expect.equal(GameOverScene.windowsLit(0 / 0, CFG, 4), 4)
	end)

	t.test("lightsOut: the red beacons go out at LightsOutSeconds", function()
		expect.falsy(GameOverScene.lightsOut(3.7, CFG))
		expect.truthy(GameOverScene.lightsOut(3.8, CFG))
	end)

	t.test("tugPose: far off and hidden at first, then flies in and stops at its hitch (offset 0)", function()
		local hidden, shown0 = GameOverScene.tugPose(2.4, CFG)
		expect.falsy(shown0)
		expect.near(dist(hidden, CFG.Closing.TugFrom), 0, 1e-4)
		local start, shown1 = GameOverScene.tugPose(2.5, CFG)
		expect.truthy(shown1)
		expect.near(dist(start, CFG.Closing.TugFrom), 0, 1e-4)
		local there = GameOverScene.tugPose(5, CFG)
		expect.near(there.Magnitude, 0, 1e-4)
		expect.near(GameOverScene.tugPose(30, CFG).Magnitude, 0, 1e-4)
		local last = start
		for i = 1, 50 do
			local p = GameOverScene.tugPose(2.5 + i * 0.05, CFG)
			expect.truthy(dist(p, last) < 40) -- quick but no jumps
			last = p
		end
	end)

	t.test("cableShown: the cable is on from CableSeconds", function()
		expect.falsy(GameOverScene.cableShown(5.1, CFG))
		expect.truthy(GameOverScene.cableShown(5.2, CFG))
	end)

	t.test("towOffset: still until TowAtSeconds, then toward Earth, starting gently, never past TowDistance", function()
		expect.near(GameOverScene.towOffset(5.7, CFG).Magnitude, 0)
		local early = GameOverScene.towOffset(6.3, CFG)
		local later = GameOverScene.towOffset(15, CFG)
		expect.truthy(early.Magnitude < 5) -- a gentle start
		expect.truthy(later.Magnitude > 100)
		expect.near(later.Unit:Dot(CFG.EarthPosition.Unit), 1, 1e-4)
		expect.truthy(GameOverScene.towOffset(1000, CFG).Magnitude <= 600 + 1e-3)
		local last = Vector3.zero
		for i = 1, 600 do
			local p = GameOverScene.towOffset(i * 0.05, CFG)
			expect.truthy(dist(p, last) < 10)
			last = p
		end
	end)

	t.test("closingCamera: the close shot until the pull-back", function()
		local p0, look0 = GameOverScene.closingCamera(0, CFG)
		expect.near(dist(p0, CFG.Closing.CameraOffset), 0, 1e-4)
		expect.near(dist(look0, CFG.Closing.LookOffset), 0, 1e-4)
		local p1 = GameOverScene.closingCamera(6.4, CFG)
		expect.near(dist(p1, p0), 0, 1e-4)
	end)

	t.test("closingCamera: ends at FollowCamera, looking at the towed ship; no jumps", function()
		local p, look = GameOverScene.closingCamera(12, CFG)
		expect.near(dist(p, CFG.Closing.FollowCamera), 0, 1e-3)
		expect.near(dist(look, GameOverScene.towOffset(12, CFG)), 0, 1e-3)
		local lastP, lastL = GameOverScene.closingCamera(0, CFG)
		for i = 1, 400 do
			local q, l = GameOverScene.closingCamera(i * 0.05, CFG)
			expect.truthy(dist(q, lastP) < 15 and dist(l, lastL) < 15)
			lastP, lastL = q, l
		end
	end)

	-- the bankrupt evening: first the ship from high above, then the camera flies down to the close shot
	t.test("approachCamera: from high above the ship down to the close shot", function()
		local p0, l0 = GameOverScene.approachCamera(0, CFG)
		expect.near(p0.Y, 320, 0.01)
		expect.truthy(Vector2.new(p0.X, p0.Z).Magnitude <= 61) -- right above, a little to the side
		expect.truthy(l0.Y < 50) -- looks down at the ship
		local closePos, closeLook = GameOverScene.closingCamera(0, CFG)
		local p1, l1 = GameOverScene.approachCamera(3.5, CFG)
		expect.truthy(dist(p1, closePos) < 0.01 and dist(l1, closeLook) < 0.01)
		local p2 = GameOverScene.approachCamera(9, CFG)
		expect.truthy(dist(p2, closePos) < 0.01)
		local mid = GameOverScene.approachCamera(1.75, CFG)
		expect.truthy(mid.Y < 320 and mid.Y > closePos.Y)
	end)
end
