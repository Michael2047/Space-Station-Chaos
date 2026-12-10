-- Tests for ReplicatedStorage.Shared.Toilet: cooldowns, flushing, the stall doors, the toilet
-- seats, pooping (a brick in the bowl) and peeing (a curved stream in front of the body).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Toilet = require(game:GetService("ReplicatedStorage").Shared.Toilet)
	local expect = t.expect
	local cfg = Config.Toilet

	-- flushing

	t.test("canFlush waits FlushCooldownSeconds between flushes of one fixture", function()
		expect.truthy(Toilet.canFlush(nil, 10, cfg))
		expect.falsy(Toilet.canFlush(10, 10 + cfg.FlushCooldownSeconds / 2, cfg))
		expect.truthy(Toilet.canFlush(10, 10 + cfg.FlushCooldownSeconds, cfg))
		expect.truthy(Toilet.canFlush(0 / 0, 10, cfg))
	end)

	-- stall doors

	t.test("doorPromptText is what the prompt does now", function()
		expect.equal(Toilet.doorPromptText(true), "Close door")
		expect.equal(Toilet.doorPromptText(false), "Open door")
	end)

	t.test("a closed door stays where it was built", function()
		local closed = CFrame.new(10, 5, 3)
		local at = Toilet.doorCFrame(closed, Vector3.new(4, 7, 0.2), false, cfg)
		expect.near((at.Position - closed.Position).Magnitude, 0, 1e-4)
	end)

	-- The hinge is the door's local -X edge; open, it swings out to its -Z side (out of the stall).
	t.test("an open door turns on its -X edge out to its -Z side", function()
		local closed = CFrame.new(10, 5, 3)
		local size = Vector3.new(4, 7, 0.2)
		local open = Toilet.doorCFrame(closed, size, true, cfg)
		local hingeClosed = closed * Vector3.new(-size.X / 2, 0, 0)
		local hingeOpen = open * Vector3.new(-size.X / 2, 0, 0)
		expect.near((hingeOpen - hingeClosed).Magnitude, 0, 1e-4) -- the hinge does not move
		local local_ = closed:PointToObjectSpace(open.Position)
		expect.truthy(local_.Z < -1) -- swung out
		expect.near(local_.Y, 0, 1e-4)
		local turned = math.deg(math.acos(math.clamp(open.RightVector:Dot(closed.RightVector), -1, 1)))
		expect.near(turned, cfg.DoorOpenAngle, 0.01)
	end)

	-- toilet seats

	t.test("seatCFrame sits on top of the bowl, facing away from the tank", function()
		local bowl = CFrame.new(81, 1.9, 28.8)
		local size = Vector3.new(2, 1.8, 2.5)
		local tank = Vector3.new(81, 2.8, 27)
		local seat = Toilet.seatCFrame(bowl, size, tank)
		expect.near(seat.Position.Y, 1.9 + 0.9, 0.2)
		expect.near(seat.Position.X, 81, 1e-4)
		expect.near(seat.Position.Z, 28.8, 1e-4)
		expect.truthy(seat.LookVector.Z > 0.99) -- the tank is at -Z, so you look +Z
		expect.near(seat.LookVector.Y, 0, 1e-4)
	end)

	t.test("seatCFrame without a tank keeps the bowl's own facing", function()
		local bowl = CFrame.new(0, 1, 0) * CFrame.Angles(0, math.rad(90), 0)
		local seat = Toilet.seatCFrame(bowl, Vector3.new(2, 2, 2), nil)
		expect.near(seat.LookVector:Dot(bowl.LookVector), 1, 1e-4)
	end)

	-- cooldowns (one per player for pooping and peeing)

	t.test("cooldownOver: never used, or the seconds have passed", function()
		expect.truthy(Toilet.cooldownOver(nil, 10, 5))
		expect.falsy(Toilet.cooldownOver(10, 12, 5))
		expect.truthy(Toilet.cooldownOver(10, 15, 5))
		expect.truthy(Toilet.cooldownOver(10, 100, 5))
	end)

	t.test("cooldownOver treats broken times as over", function()
		expect.truthy(Toilet.cooldownOver(0 / 0, 10, 5))
		expect.truthy(Toilet.cooldownOver(10, 0 / 0, 5))
		expect.truthy(Toilet.cooldownOver("x", 10, 5))
	end)

	-- pooping

	t.test("poopDecision: only while sitting on that toilet", function()
		expect.equal(Toilet.poopDecision(false, nil, 100, cfg), "NotSeated")
		expect.equal(Toilet.poopDecision(true, nil, 100, cfg), "Ok")
	end)

	t.test("poopDecision waits the cooldown per player", function()
		local cd = cfg.Poop.CooldownSeconds
		expect.equal(Toilet.poopDecision(true, 100, 100 + cd / 2, cfg), "Cooldown")
		expect.equal(Toilet.poopDecision(true, 100, 100 + cd, cfg), "Ok")
	end)

	t.test("poopText says why pooping is refused", function()
		expect.truthy(#(Toilet.poopText("Cooldown") :: string) > 0)
		expect.equal(Toilet.poopText("Ok"), nil)
		expect.equal(Toilet.poopText("NotSeated"), nil)
	end)

	local BOWL = CFrame.new(81, 1.9, 28.75)
	local BOWL_SIZE = Vector3.new(2, 1.8, 2.5)
	local BOWL_TOP = 1.9 + 0.9

	-- the hollow bowl: a hole in the top down to a floor just under the water, so things fall in
	-- and lie half in the water

	t.test("Config.Toilet.Bowl: a hole inside the bowl, water a little under the top", function()
		local bowl = cfg.Bowl
		expect.truthy(bowl.HoleSize.X > 0 and bowl.HoleSize.X < BOWL_SIZE.X)
		expect.truthy(bowl.HoleSize.Y > 0 and bowl.HoleSize.Y < BOWL_SIZE.Z)
		expect.truthy(bowl.WaterBelowTop > 0 and bowl.WaterBelowTop + cfg.Poop.Size.Y / 2 < BOWL_SIZE.Y)
		expect.truthy(bowl.DropGap > 0 and bowl.DropGap < 0.5)
		-- a poop fits through the hole lying lengthwise along the bowl
		expect.truthy(cfg.Poop.Size.X < bowl.HoleSize.Y and cfg.Poop.Size.Z < bowl.HoleSize.X)
	end)

	t.test("waterHeight and floorHeight: the water under the top, the floor half a poop under it", function()
		local water = Toilet.waterHeight(BOWL_SIZE, cfg)
		local floor = Toilet.floorHeight(BOWL_SIZE, cfg)
		expect.near(water, BOWL_SIZE.Y / 2 - cfg.Bowl.WaterBelowTop, 1e-6)
		expect.near(water - floor, cfg.Poop.Size.Y / 2, 1e-6) -- a poop on the floor is half under water
		expect.truthy(floor > -BOWL_SIZE.Y / 2)
	end)

	local function insideBox(point: Vector3, offset: CFrame, size: Vector3): boolean
		local p = offset:PointToObjectSpace(point)
		return math.abs(p.X) < size.X / 2 - 1e-4 and math.abs(p.Y) < size.Y / 2 - 1e-4 and math.abs(p.Z) < size.Z / 2 - 1e-4
	end

	t.test("bowlColliders: a base up to the floor and four walls round the hole, all inside the bowl", function()
		local boxes = Toilet.bowlColliders(BOWL_SIZE, cfg)
		expect.equal(#boxes, 5)
		local half = BOWL_SIZE / 2
		local floor = Toilet.floorHeight(BOWL_SIZE, cfg)
		for _, b in boxes do
			expect.truthy(type(b.Name) == "string" and #b.Name > 0)
			-- every corner inside the bowl's box
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local c = b.Offset * Vector3.new(b.Size.X / 2 * sx, b.Size.Y / 2 * sy, b.Size.Z / 2 * sz)
						expect.truthy(math.abs(c.X) <= half.X + 1e-4 and math.abs(c.Y) <= half.Y + 1e-4 and math.abs(c.Z) <= half.Z + 1e-4)
					end
				end
			end
		end
		local function solidAt(p: Vector3): boolean
			for _, b in boxes do
				if insideBox(p, b.Offset, b.Size) then
					return true
				end
			end
			return false
		end
		local hole = cfg.Bowl.HoleSize
		-- the hole is open from the floor to the top
		expect.falsy(solidAt(Vector3.new(0, floor + 0.01, 0)))
		expect.falsy(solidAt(Vector3.new(0, half.Y - 0.01, 0)))
		expect.falsy(solidAt(Vector3.new(hole.X / 2 - 0.02, floor + 0.2, hole.Y / 2 - 0.02)))
		-- under the floor it is solid
		expect.truthy(solidAt(Vector3.new(0, floor - 0.02, 0)))
		-- round the hole it is solid up to the top, on every side
		for _, p in {
			Vector3.new(hole.X / 2 + 0.05, half.Y - 0.05, 0),
			Vector3.new(-hole.X / 2 - 0.05, half.Y - 0.05, 0),
			Vector3.new(0, half.Y - 0.05, hole.Y / 2 + 0.05),
			Vector3.new(0, half.Y - 0.05, -hole.Y / 2 - 0.05),
			Vector3.new(half.X - 0.05, half.Y - 0.05, half.Z - 0.05), -- a corner
		} do
			expect.truthy(solidAt(p))
		end
	end)

	t.test("poopDropCFrame: an empty bowl drops it from just above where it comes to rest", function()
		local at = Toilet.poopDropCFrame(BOWL, BOWL_SIZE, {}, cfg)
		local h = cfg.Poop.Size.Y
		expect.near(at.Position.X, 81, 1e-4)
		expect.near(at.Position.Z, 28.75, 1e-4)
		local floorY = BOWL.Position.Y + Toilet.floorHeight(BOWL_SIZE, cfg)
		local bottom = at.Position.Y - h / 2
		expect.truthy(bottom > floorY) -- not stuck in the floor
		expect.near(bottom - floorY, cfg.Bowl.DropGap, 1e-4)
		expect.truthy(at.Position.Y + h / 2 < BOWL_TOP) -- under the rim: never in the sitter's body
		expect.near(at.UpVector.Y, 1, 1e-4) -- lying level
	end)

	t.test("poopDropCFrame lies lengthwise along the bowl, also in a turned bowl", function()
		for _, bowl in { BOWL, BOWL * CFrame.Angles(0, math.rad(90), 0) } do
			local at = Toilet.poopDropCFrame(bowl, BOWL_SIZE, {}, cfg)
			expect.near(math.abs(at.RightVector:Dot(bowl.LookVector)), 1, 1e-4) -- its long X side
		end
	end)

	-- more poop in the bowl: the new one starts over the highest, never inside one (parts would fly)
	t.test("poopDropCFrame starts above the highest poop already in the bowl", function()
		local h = cfg.Poop.Size.Y
		local low = Vector3.new(81, 2.45, 28.75)
		local high = Vector3.new(81.2, 2.9, 28.6)
		local at = Toilet.poopDropCFrame(BOWL, BOWL_SIZE, { low, high }, cfg)
		expect.near(at.Position.Y - high.Y, h + cfg.Bowl.DropGap, 1e-4)
		expect.near(at.Position.X, 81, 1e-4)
		-- one lying low is under the empty-bowl start: changes nothing
		local alone = Toilet.poopDropCFrame(BOWL, BOWL_SIZE, {}, cfg)
		local deep = Toilet.poopDropCFrame(BOWL, BOWL_SIZE, { Vector3.new(81, 1.0, 28.75) }, cfg)
		expect.near(deep.Position.Y, alone.Position.Y, 1e-4)
	end)

	-- No limit per bowl, so a stack can be tall: everything over the bowl counts, however high.
	t.test("isInBowl: anywhere over the bowl's top, however high (a tall stack)", function()
		expect.truthy(Toilet.isInBowl(Vector3.new(81, BOWL_TOP, 28.75), BOWL, BOWL_SIZE, cfg))
		expect.truthy(Toilet.isInBowl(Vector3.new(81.8, BOWL_TOP + 1.5, 29.9), BOWL, BOWL_SIZE, cfg))
		expect.truthy(Toilet.isInBowl(Vector3.new(81, BOWL_TOP + 20 * cfg.Poop.Size.Y, 28.75), BOWL, BOWL_SIZE, cfg))
		expect.falsy(Toilet.isInBowl(Vector3.new(83, BOWL_TOP, 28.75), BOWL, BOWL_SIZE, cfg)) -- beside it
		expect.falsy(Toilet.isInBowl(Vector3.new(81, 0, 28.75), BOWL, BOWL_SIZE, cfg)) -- on the floor under it
	end)

	-- peeing

	-- The stream runs Pee.Seconds, then the player waits Pee.CooldownSeconds before peeing again.
	t.test("canPee: never peed, or the stream plus the wait are over", function()
		local run, wait = cfg.Pee.Seconds, cfg.Pee.CooldownSeconds
		expect.truthy(Toilet.canPee(nil, 100, cfg))
		expect.falsy(Toilet.canPee(100, 100 + run / 2, cfg)) -- still peeing
		expect.falsy(Toilet.canPee(100, 100 + run + wait - 0.1, cfg)) -- waiting
		expect.truthy(Toilet.canPee(100, 100 + run + wait, cfg))
		expect.truthy(Toilet.canPee(0 / 0, 100, cfg))
	end)

	-- The stream lands on the urinal: the point of its front nearest the player, at basin height
	-- (a little below the middle), so that someone looking at the urinal sees it arrive.
	t.test("peeTarget is on the urinal's face toward the player, at basin height", function()
		local body = CFrame.new(95.9, 3.5, 41)
		local size = Vector3.new(1.2, 2.2, 1.6)
		local at = Toilet.peeTarget(body, size, Vector3.new(93.6, 4, 41))
		expect.near(at.X, 95.9 - 0.6, 1e-4) -- the face toward the player
		expect.near(at.Z, 41, 1e-4)
		expect.truthy(at.Y < 3.5 and at.Y > 3.5 - 1.1) -- below the middle, still on the urinal
	end)

	t.test("peeTarget stays on the urinal when the player stands off to the side", function()
		local body = CFrame.new(95.9, 3.5, 41)
		local size = Vector3.new(1.2, 2.2, 1.6)
		local at = Toilet.peeTarget(body, size, Vector3.new(93.6, 4, 45))
		expect.near(at.Z, 41 + 0.8, 1e-4) -- its edge, not out in the air
		expect.near(at.X, 95.9 - 0.6, 1e-4)
	end)

	t.test("peeStream: starts in front of the body and lands further in front, lower", function()
		local from, to = Toilet.peeStream(cfg)
		expect.near((from.Position - cfg.Pee.Start).Magnitude, 0, 1e-4)
		expect.near((to.Position - cfg.Pee.End).Magnitude, 0, 1e-4)
	end)

	-- A beam bends along each attachment's X axis: the start one points forward and up, so the
	-- stream arcs out in front before it falls.
	t.test("peeStream: the start points forward and up so the stream curves", function()
		local from = Toilet.peeStream(cfg)
		expect.truthy(from.RightVector.Z < -0.5) -- forward (-Z of the root part)
		expect.truthy(from.RightVector.Y > 0.1) -- and a little up
		expect.near(from.RightVector.Magnitude, 1, 1e-4)
	end)
end
