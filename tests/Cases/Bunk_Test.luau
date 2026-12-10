-- Tests for ReplicatedStorage.Shared.Bunk: where a bunk bed's climbable ladder, its seats and the
-- stand-up spot go, worked out from the map's Bed parts (front = the part's +Z, foot end = its +X).
return function(t)
	local Bunk = require(game:GetService("ReplicatedStorage").Shared.Bunk)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect
	local cfg = Config.Bunk

	-- the north-wall bunks in the map: 10.5 x 1.5 x 5.25 mattresses, floor at y 2
	local SIZE = Vector3.new(10.5, 1.5, 5.25)
	local LOWER = CFrame.new(-80.5, 3.25, -0.1) * CFrame.Angles(0, math.pi, 0)
	local UPPER = CFrame.new(-80.5, 10, -0.1) * CFrame.Angles(0, math.pi, 0)
	local FLOOR = 2

	local function localOf(cf: CFrame, p: Vector3): Vector3
		return cf:PointToObjectSpace(p)
	end

	t.test("pairs: a lower and an upper Bed at the same spot make one bunk; a lone bed is skipped", function()
		local beds = {
			{ CFrame = UPPER, Size = SIZE },
			{ CFrame = CFrame.new(0, 3.25, 40), Size = SIZE }, -- lone single bed
			{ CFrame = LOWER, Size = SIZE },
		}
		local pairs_ = Bunk.pairs(beds)
		expect.equal(#pairs_, 1)
		expect.equal(pairs_[1].lower, 3)
		expect.equal(pairs_[1].upper, 1)
	end)

	t.test("pairs: two bunks side by side stay apart", function()
		local beds = {
			{ CFrame = LOWER, Size = SIZE },
			{ CFrame = UPPER, Size = SIZE },
			{ CFrame = LOWER + Vector3.new(19, 0, 0), Size = SIZE },
			{ CFrame = UPPER + Vector3.new(19, 0, 0), Size = SIZE },
		}
		local pairs_ = Bunk.pairs(beds)
		expect.equal(#pairs_, 2)
		for _, p in pairs_ do
			expect.near(beds[p.lower].CFrame.X, beds[p.upper].CFrame.X, 1e-3)
		end
	end)

	t.test("ladder: stands on the floor, reaches the top mattress, at the foot end in front of the bed", function()
		local cf, size = Bunk.ladder(LOWER, SIZE, UPPER, SIZE, FLOOR, cfg)
		local bottom = cf.Position.Y - size.Y / 2
		local top = cf.Position.Y + size.Y / 2
		expect.near(bottom, FLOOR, 1e-4)
		expect.truthy(top >= UPPER.Y + SIZE.Y / 2) -- you can climb as high as the top mattress
		expect.equal(size.Y % 2, 0) -- a TrussPart is sized in steps of 2
		local p = localOf(LOWER, cf.Position)
		expect.near(p.X, SIZE.X / 2 - cfg.LadderFromFoot, 1e-4) -- foot end
		expect.near(p.Z + size.Z / 2, SIZE.Z / 2 + cfg.LadderFront, 1e-4) -- its face just in front of the bed
	end)

	t.test("ladder: turns with the bed (the east-wall bunk faces -X)", function()
		local turn = CFrame.Angles(0, -math.pi / 2, 0)
		local lower = CFrame.new(-58.9, 3.25, 24) * turn
		local upper = CFrame.new(-58.9, 10, 24) * turn
		local cf = Bunk.ladder(lower, SIZE, upper, SIZE, FLOOR, cfg)
		local p = localOf(lower, cf.Position)
		expect.near(p.X, SIZE.X / 2 - cfg.LadderFromFoot, 1e-4)
		expect.truthy(cf.Position.X < -58.9) -- in front = world -X for this bunk
	end)

	t.test("topSeat: on the top mattress at the ladder, reaching out over it, looking out of the bed", function()
		local cf, size = Bunk.topSeat(UPPER, SIZE, cfg)
		local p = localOf(UPPER, cf.Position)
		expect.near(p.X, SIZE.X / 2 - cfg.LadderFromFoot, 1e-4)
		expect.near(p.Y - size.Y / 2, SIZE.Y / 2, 1e-4) -- lies on the mattress
		expect.truthy(p.Z + size.Z / 2 > SIZE.Z / 2 + cfg.LadderFront) -- reaches a climber on the ladder
		expect.truthy(p.Z - size.Z / 2 < SIZE.Z / 2) -- and starts on the mattress
		expect.near(cf.LookVector:Dot(UPPER:VectorToWorldSpace(Vector3.zAxis)), 1, 1e-4)
	end)

	t.test("lowSeat: sunk into the lower mattress at its front edge, clear of the ladder", function()
		local cf, size = Bunk.lowSeat(LOWER, SIZE, cfg)
		local p = localOf(LOWER, cf.Position)
		expect.near(p.Y + size.Y / 2, SIZE.Y / 2 - cfg.LowSeatSink, 1e-4) -- seat top below the mattress top
		expect.near(p.Z + size.Z / 2, SIZE.Z / 2, 1e-4) -- up to the front edge
		local ladderX = SIZE.X / 2 - cfg.LadderFromFoot
		expect.truthy(p.X + size.X / 2 <= ladderX - 1) -- the ladder truss is 2 wide
		expect.truthy(p.X - size.X / 2 >= -SIZE.X / 2)
		expect.near(cf.LookVector:Dot(LOWER:VectorToWorldSpace(Vector3.zAxis)), 1, 1e-4)
	end)

	t.test("lowZone: over the whole lower mattress up to the top bunk, at the seat's x range", function()
		local seatCF, seatSize = Bunk.lowSeat(LOWER, SIZE, cfg)
		local cf, size = Bunk.lowZone(LOWER, SIZE, UPPER, SIZE, cfg)
		local p = localOf(LOWER, cf.Position)
		local s = localOf(LOWER, seatCF.Position)
		expect.near(p.X, s.X, 1e-4)
		expect.near(size.X, seatSize.X, 1e-4)
		expect.near(p.Z, 0, 1e-4)
		expect.near(size.Z, SIZE.Z, 1e-4)
		expect.near(cf.Position.Y - size.Y / 2, LOWER.Y + SIZE.Y / 2, 1e-4)
		expect.near(cf.Position.Y + size.Y / 2, UPPER.Y - SIZE.Y / 2 - cfg.LowZoneGap, 1e-4)
	end)

	t.test("standCFrame: on the floor in front of the bed, upright, facing away from it", function()
		local cf = Bunk.standCFrame(LOWER, SIZE, 2, FLOOR, cfg)
		local p = localOf(LOWER, cf.Position)
		expect.near(p.X, 2, 1e-4)
		expect.near(p.Z, SIZE.Z / 2 + cfg.StandOut, 1e-4)
		expect.near(cf.Position.Y, FLOOR + cfg.StandHeight, 1e-4)
		expect.near(cf.UpVector.Y, 1, 1e-4)
		expect.near(cf.LookVector:Dot(LOWER:VectorToWorldSpace(Vector3.zAxis)), 1, 1e-4)
	end)
end
