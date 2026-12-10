-- Tests for ReplicatedStorage.Shared.Doors: where a room door's leaf is (hinged doors swing, the storage
-- shutter and the reactor blast doors slide up), how long it moves and the prompt text.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Doors = require(game:GetService("ReplicatedStorage").Shared.Doors)
	local expect = t.expect
	local cfg = Config.Doors
	local SIZE = Vector3.new(5.5, 9, 0.4)

	t.test("Config.Doors has every kind with a positive move time", function()
		for _, kind in { "Hinge", "Shutter", "Blast" } do
			local k = cfg.Kinds[kind]
			expect.truthy(k ~= nil)
			expect.truthy(k.Seconds > 0)
		end
		-- the leaves fill their doorways (no frames): past 90 degrees the far edge would cut into the wall
		expect.truthy(cfg.Kinds.Hinge.OpenAngle > 45 and cfg.Kinds.Hinge.OpenAngle < 90)
		expect.truthy(cfg.UseRange > 0)
	end)

	t.test("promptText says what pressing E does now", function()
		expect.equal(Doors.promptText(true), "Close")
		expect.equal(Doors.promptText(false), "Open")
	end)

	t.test("a closed leaf stays where it was built, whatever its kind", function()
		local closed = CFrame.new(10, 5, 3) * CFrame.Angles(0, 1, 0)
		for _, kind in { "Hinge", "Shutter", "Blast" } do
			local at = Doors.leafCFrame(closed, SIZE, kind, false, cfg)
			expect.near((at.Position - closed.Position).Magnitude, 0, 1e-4)
		end
	end)

	-- Hinge on the leaf's local -X edge; open, it swings out to its -Z side (the door is placed with -Z
	-- facing into the room).
	t.test("an open hinged leaf turns on its -X edge out to its -Z side", function()
		local closed = CFrame.new(10, 5, 3) * CFrame.Angles(0, 0.7, 0)
		local open = Doors.leafCFrame(closed, SIZE, "Hinge", true, cfg)
		local hingeClosed = closed * Vector3.new(-SIZE.X / 2, 0, 0)
		local hingeOpen = open * Vector3.new(-SIZE.X / 2, 0, 0)
		expect.near((hingeOpen - hingeClosed).Magnitude, 0, 1e-4)
		local rel = closed:PointToObjectSpace(open.Position)
		expect.truthy(rel.Z < -1)
		expect.near(rel.Y, 0, 1e-4)
		local turned = math.deg(math.acos(math.clamp(open.LookVector:Dot(closed.LookVector), -1, 1)))
		expect.near(turned, cfg.Kinds.Hinge.OpenAngle, 1e-3)
	end)

	t.test("an open shutter or blast door goes straight up, leaving Keep studs below", function()
		local closed = CFrame.new(-35, 5.5, 2) * CFrame.Angles(0, math.pi / 2, 0)
		for _, kind in { "Shutter", "Blast" } do
			local open = Doors.leafCFrame(closed, SIZE, kind, true, cfg)
			local d = open.Position - closed.Position
			expect.near(d.X, 0, 1e-4)
			expect.near(d.Z, 0, 1e-4)
			expect.near(d.Y, SIZE.Y - cfg.Kinds[kind].Keep, 1e-4)
			expect.near(open.LookVector:Dot(closed.LookVector), 1, 1e-4) -- not turned
		end
	end)

	t.test("an unknown kind never moves", function()
		local closed = CFrame.new(1, 2, 3)
		local at = Doors.leafCFrame(closed, SIZE, "Revolving", true, cfg)
		expect.near((at.Position - closed.Position).Magnitude, 0, 1e-4)
		expect.equal(Doors.moveSeconds("Revolving", cfg), 0)
	end)

	t.test("moveSeconds is the kind's Seconds", function()
		expect.equal(Doors.moveSeconds("Hinge", cfg), cfg.Kinds.Hinge.Seconds)
		expect.equal(Doors.moveSeconds("Blast", cfg), cfg.Kinds.Blast.Seconds)
	end)

	-- The server measures; no living character (distance nil) never reaches.
	t.test("inReach needs a distance within range", function()
		expect.truthy(Doors.inReach(3, 8))
		expect.truthy(Doors.inReach(8, 8))
		expect.falsy(Doors.inReach(8.5, 8))
		expect.falsy(Doors.inReach(nil, 8))
		expect.falsy(Doors.inReach(0 / 0, 8))
	end)

	-- automatic doors (the storage shutter and the reactor blast doors) ---------------------------------

	t.test("only the sliding kinds are automatic", function()
		expect.falsy(Doors.isAuto("Hinge", cfg))
		expect.truthy(Doors.isAuto("Shutter", cfg))
		expect.truthy(Doors.isAuto("Blast", cfg))
		expect.falsy(Doors.isAuto("Revolving", cfg))
		expect.truthy(cfg.AutoRange > 0 and cfg.AutoCloseSeconds >= 0)
	end)

	-- the user asked for quick automatic doors: you walk up and they are already going up
	t.test("automatic doors move in at most a second", function()
		for kind, k in cfg.Kinds do
			if Doors.isAuto(kind, cfg) then
				expect.truthy(k.Seconds <= 1)
				expect.truthy(k.Seconds < cfg.AutoCloseSeconds) -- fully open before it may close
			end
		end
	end)

	t.test("anyoneNear: some position within AutoRange of the doorway", function()
		local c = Vector3.new(0, 4, 0)
		expect.truthy(Doors.anyoneNear({ Vector3.new(50, 0, 0), Vector3.new(cfg.AutoRange - 1, 4, 0) }, c, cfg.AutoRange))
		expect.truthy(Doors.anyoneNear({ Vector3.new(0, 4, cfg.AutoRange) }, c, cfg.AutoRange))
		expect.falsy(Doors.anyoneNear({ Vector3.new(cfg.AutoRange + 0.5, 4, 0) }, c, cfg.AutoRange))
		expect.falsy(Doors.anyoneNear({}, c, cfg.AutoRange))
	end)

	-- Open while someone is near; once nobody is, it waits AutoCloseSeconds after the last one left.
	t.test("autoOpen opens for a player and closes AutoCloseSeconds after the last one left", function()
		local wait = cfg.AutoCloseSeconds
		expect.truthy(Doors.autoOpen(false, true, 0, 10, cfg))
		expect.truthy(Doors.autoOpen(true, true, 10, 10, cfg))
		expect.truthy(Doors.autoOpen(true, false, 10, 10 + wait / 2, cfg))
		expect.falsy(Doors.autoOpen(true, false, 10, 10 + wait, cfg))
		expect.falsy(Doors.autoOpen(false, false, 10, 10 + wait / 2, cfg)) -- a closed door does not open by itself
	end)

	-- The E prompt of a hinged door sits on its handle: local +X edge (the hinge is -X), knob height.
	t.test("handleOffset is near the leaf's +X edge, a little below its middle", function()
		local o = Doors.handleOffset(SIZE)
		expect.truthy(o.X > SIZE.X / 2 - 0.8 and o.X < SIZE.X / 2)
		expect.truthy(o.Y < 0 and o.Y > -1)
		expect.near(o.Z, 0, 1e-6)
	end)

	-- A press while the leaf is still moving is ignored (no flip-flopping mid-way).
	t.test("canToggle waits until the last move is over", function()
		expect.truthy(Doors.canToggle(0, 5))
		expect.falsy(Doors.canToggle(6, 5))
		expect.truthy(Doors.canToggle(5, 5))
		expect.truthy(Doors.canToggle(nil, 5))
	end)
	-- The cargo bay shutter has to clear the first-person eye of the scaled-up character
	-- (Config.Character.Scale), or the camera walks through its bottom edge. It rises through the roof.
	t.test("the open cargo bay shutter clears the player's eye", function()
		local door = workspace.Ship.Doors:FindFirstChild("Door_CargoBay")
		expect.truthy(door ~= nil)
		local leaf = door:FindFirstChild("Leaf") :: BasePart
		local closed = leaf.CFrame
		local open = Doors.leafCFrame(closed, leaf.Size, "Shutter", true, cfg)
		local bottomAboveFloor = (open.Position.Y - leaf.Size.Y / 2) - (closed.Position.Y - leaf.Size.Y / 2)
		local CharacterScale = require(game:GetService("ReplicatedStorage").Shared.CharacterScale)
		expect.truthy(bottomAboveFloor >= CharacterScale.eyeHeight(Config.Character.Scale) + 1)
	end)
end
