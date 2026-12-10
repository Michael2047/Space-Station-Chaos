-- Tests for ReplicatedStorage.Shared.TripFall: the slip animation (puddle, banana peel). The body
-- tips backwards around its feet onto its back while the feet slide forward, never into a wall;
-- getting up is the same motion backwards.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local TripFall = require(ReplicatedStorage.Shared.TripFall)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local CFG = { FallSeconds = 0.5, GetUpSeconds = 0.4, WallPadding = 1, GlideDistance = 7, GlideSeconds = 0.8, FloorStep = 1, FloorTolerance = 0.5 }
	local FEET = Vector3.new(10, 1, 20)
	local FORWARD = Vector3.new(0, 0, -1)
	local H = 3.9 -- root above the feet (a 1.3x R6 body)
	local LIFT = 0.65 -- half the torso's depth: the root's height above the floor when lying

	t.test("Config.Trip: a quick fall, a quick get-up, a wall padding", function()
		local cfg = Config.Trip
		expect.truthy(cfg.FallSeconds > 0 and cfg.FallSeconds <= 1)
		expect.truthy(cfg.GetUpSeconds > 0 and cfg.GetUpSeconds <= 1)
		expect.truthy(cfg.WallPadding >= 0)
	end)

	-- playtest: a slip left the player almost where they stood. Now they also glide on their back
	-- (user's choice, 2026-12-05): about 12 studs in all, two body lengths
	t.test("Config.Trip: after the fall the body glides on its back, about 12 studs in all", function()
		local cfg = Config.Trip
		local fall = TripFall.slideFor(Config.Puddles.SlideSpeed, cfg)
		expect.truthy(cfg.GlideDistance > 0 and cfg.GlideSeconds > 0 and cfg.GlideSeconds <= 1.5)
		expect.near(fall + cfg.GlideDistance, 12, 1)
		expect.equal(Config.Puddles.SlideSpeed, Config.Consumables.Peel.SlideSpeed) -- a peel slips the same
		expect.truthy(cfg.FloorStep > 0 and cfg.FloorTolerance > 0)
	end)

	-- glideOffset: how far the lying body has glided `t` seconds after landing, slowing to a stop
	t.test("glideOffset starts at 0, slows down and stops at the planned distance", function()
		expect.near(TripFall.glideOffset(0, 6, CFG), 0, 1e-6)
		local half = TripFall.glideOffset(CFG.GlideSeconds / 2, 6, CFG)
		expect.truthy(half > 3) -- faster at first
		expect.near(TripFall.glideOffset(CFG.GlideSeconds, 6, CFG), 6, 1e-6)
		expect.near(TripFall.glideOffset(CFG.GlideSeconds * 3, 6, CFG), 6, 1e-6)
		local last = -1
		for i = 0, 20 do
			local d = TripFall.glideOffset(CFG.GlideSeconds * i / 20, 6, CFG)
			expect.truthy(d >= last - 1e-6)
			last = d
		end
	end)

	t.test("glideOffset: broken time or distance glides nowhere", function()
		expect.equal(TripFall.glideOffset(0 / 0, 6, CFG), 0)
		expect.equal(TripFall.glideOffset(-1, 6, CFG), 0)
		expect.equal(TripFall.glideOffset(0.4, 0 / 0, CFG), 0)
		expect.equal(TripFall.glideOffset(0.4, -2, CFG), 0)
	end)

	-- planGlide: the glide after the fall's slide; forwardFree is measured from where the feet stood
	t.test("planGlide: the whole glide in an open room", function()
		expect.near(TripFall.planGlide(7, 5, nil, 1), 7, 1e-6)
	end)

	t.test("planGlide stops WallPadding before a wall in front of the slid feet", function()
		expect.near(TripFall.planGlide(7, 5, 10, 1), 4, 1e-6) -- 10 free - 1 padding - 5 already slid
		expect.near(TripFall.planGlide(7, 5, 5.5, 1), 0, 1e-6) -- the fall already reached the wall
		expect.near(TripFall.planGlide(-3, 5, nil, 1), 0, 1e-6)
	end)

	-- levelRun: how far the floor stays at the same height (no gliding off a ledge or up stairs);
	-- heights[i] is the floor (i - 1) * FloorStep ahead of the slid feet, nil = no floor found
	t.test("levelRun: the whole way on a flat floor", function()
		expect.near(TripFall.levelRun({ 0, 0.1, 0, -0.1, 0 }, 0, CFG), 4, 1e-6)
	end)

	t.test("levelRun stops at the last sample before a step, a drop or a hole", function()
		expect.near(TripFall.levelRun({ 0, 0, 1, 1 }, 0, CFG), 1, 1e-6) -- a stair up at 2
		expect.near(TripFall.levelRun({ 0, 0, 0, -3 }, 0, CFG), 2, 1e-6) -- a drop at 3
		expect.near(TripFall.levelRun({ 0, nil, 0 }, 0, CFG), 0, 1e-6) -- no floor at 1
		expect.near(TripFall.levelRun({}, 0, CFG), 0, 1e-6)
	end)


	-- slideFor: the feet slide while the body falls, decelerating (half the speed on average)
	t.test("slideFor is the slide speed over half the fall time", function()
		expect.near(TripFall.slideFor(22, CFG), 5.5, 1e-6)
		expect.near(TripFall.slideFor(0, CFG), 0, 1e-6)
	end)

	t.test("slideFor treats a broken or negative speed as no slide", function()
		expect.equal(TripFall.slideFor(-5, CFG), 0)
		expect.equal(TripFall.slideFor(0 / 0, CFG), 0)
		expect.equal(TripFall.slideFor(math.huge, CFG), 0)
	end)

	-- planSlide: how far the feet slide; forwardFree / backFree = free room in front of the feet /
	-- behind them (nil: nothing hit); reach = how far the body lies behind the feet
	t.test("planSlide: the full slide in an open room", function()
		expect.near(TripFall.planSlide(5, nil, nil, 5, 1), 5, 1e-6)
	end)

	t.test("planSlide stops WallPadding before a wall in front", function()
		expect.near(TripFall.planSlide(5, 3, nil, 5, 1), 2, 1e-6)
		expect.near(TripFall.planSlide(5, 0.5, nil, 5, 1), 0, 1e-6) -- already at the wall: no slide
	end)

	t.test("planSlide slides further when a wall behind would be in the way of the falling body", function()
		-- 2 free behind, the body needs 5 + 1: the feet must move 4 forward
		expect.near(TripFall.planSlide(1, nil, 2, 5, 1), 4, 1e-6)
		-- but never through the wall in front
		expect.near(TripFall.planSlide(1, 3, 2, 5, 1), 2, 1e-6)
	end)

	-- rootCFrame: where the root is at `alpha` (0 = standing, 1 = lying) of the fall
	t.test("rootCFrame at the start is the standing body, facing forward", function()
		local cf = TripFall.rootCFrame(FEET, FORWARD, 5, H, LIFT, 0)
		expect.near((cf.Position - (FEET + Vector3.new(0, H, 0))).Magnitude, 0, 1e-4)
		expect.near(cf.LookVector:Dot(FORWARD), 1, 1e-4)
		expect.near(cf.UpVector.Y, 1, 1e-4)
	end)

	t.test("rootCFrame at the end lies on its back, head behind the slid feet, face up", function()
		local cf = TripFall.rootCFrame(FEET, FORWARD, 5, H, LIFT, 1)
		local feetEnd = FEET + FORWARD * 5
		local expected = feetEnd - FORWARD * H + Vector3.new(0, LIFT, 0)
		expect.near((cf.Position - expected).Magnitude, 0, 1e-4)
		expect.near(cf.LookVector.Y, 1, 1e-4) -- face to the ceiling
		expect.near(cf.UpVector:Dot(-FORWARD), 1, 1e-4) -- head points back where it came from
	end)

	t.test("rootCFrame tips backwards steadily and never dips under the floor", function()
		local lastTilt = -1
		for i = 0, 20 do
			local cf = TripFall.rootCFrame(FEET, FORWARD, 5, H, LIFT, i / 20)
			local tilt = math.acos(math.clamp(cf.UpVector.Y, -1, 1))
			expect.truthy(tilt >= lastTilt - 1e-6)
			lastTilt = tilt
			expect.truthy(cf.Position.Y >= FEET.Y + LIFT - 1e-4)
		end
	end)

	t.test("rootCFrame follows any facing and clamps alpha to 0..1", function()
		local forward = Vector3.new(1, 0, 1).Unit
		local cf = TripFall.rootCFrame(FEET, forward, 2, H, LIFT, 2)
		local expected = FEET + forward * 2 - forward * H + Vector3.new(0, LIFT, 0)
		expect.near((cf.Position - expected).Magnitude, 0, 1e-4)
		local before = TripFall.rootCFrame(FEET, forward, 2, H, LIFT, -1)
		expect.near((before.Position - (FEET + Vector3.new(0, H, 0))).Magnitude, 0, 1e-4)
	end)

	-- getUpCFrame: the fall backwards; `beta` 0 = lying, 1 = standing on the slid feet
	t.test("getUpCFrame starts where the fall ended and ends standing on the feet", function()
		local feetEnd = FEET + FORWARD * 5
		local lying = TripFall.rootCFrame(FEET, FORWARD, 5, H, LIFT, 1)
		local start = TripFall.getUpCFrame(feetEnd, FORWARD, H, LIFT, 0)
		expect.near((start.Position - lying.Position).Magnitude, 0, 1e-4)
		local stood = TripFall.getUpCFrame(feetEnd, FORWARD, H, LIFT, 1)
		expect.near((stood.Position - (feetEnd + Vector3.new(0, H, 0))).Magnitude, 0, 1e-4)
		expect.near(stood.UpVector.Y, 1, 1e-4)
	end)

	-- flatForward: the facing on the floor plane; looking straight up or down falls back to -Z
	t.test("flatForward drops the vertical part of the facing", function()
		local f = TripFall.flatForward(Vector3.new(3, 5, 4))
		expect.near(f.Y, 0, 1e-6)
		expect.near(f.Magnitude, 1, 1e-6)
		expect.near(f.X, 0.6, 1e-6)
		local up = TripFall.flatForward(Vector3.new(0, 1, 0))
		expect.near((up - Vector3.new(0, 0, -1)).Magnitude, 0, 1e-6)
	end)
end
