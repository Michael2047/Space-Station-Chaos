-- Tests for ReplicatedStorage.Shared.TutorialPath: where the glowing arrows of the training shift go
-- along a path (PathfindingService waypoints): one every `spacing` studs, lifted above the floor,
-- each pointing the way to go.
return function(t)
	local TutorialPath = require(game:GetService("ReplicatedStorage").Shared.TutorialPath)
	local expect = t.expect

	t.test("a straight path: an arrow every spacing studs, starting half a spacing in", function()
		local cfs = TutorialPath.arrowCFrames({ Vector3.new(0, 0, 0), Vector3.new(0, 0, -10) }, 2, 0)
		expect.equal(#cfs, 5)
		expect.near(cfs[1].Position.Z, -1)
		expect.near(cfs[5].Position.Z, -9)
	end)

	t.test("arrows point the way to go", function()
		local cfs = TutorialPath.arrowCFrames({ Vector3.new(0, 0, 0), Vector3.new(10, 0, 0) }, 2, 0)
		expect.near(cfs[1].LookVector.X, 1)
		expect.near(cfs[1].LookVector.Y, 0)
	end)

	t.test("arrows are lifted above the floor", function()
		local cfs = TutorialPath.arrowCFrames({ Vector3.new(0, 5, 0), Vector3.new(0, 5, -4) }, 2, 0.3)
		expect.near(cfs[1].Position.Y, 5.3)
	end)

	t.test("the spacing carries on around corners", function()
		local cfs = TutorialPath.arrowCFrames({ Vector3.new(0, 0, 0), Vector3.new(3, 0, 0), Vector3.new(3, 0, 3) }, 2, 0)
		expect.equal(#cfs, 3) -- at 1, 3 and 5 studs along the 6-stud path
		expect.near(cfs[2].Position.X, 3) -- the corner
		expect.near(cfs[3].Position.Z, 2)
		expect.near(cfs[3].LookVector.Z, 1)
	end)

	t.test("no arrows for fewer than 2 points or a bad spacing", function()
		expect.equal(#TutorialPath.arrowCFrames({}, 2, 0), 0)
		expect.equal(#TutorialPath.arrowCFrames({ Vector3.zero }, 2, 0), 0)
		expect.equal(#TutorialPath.arrowCFrames({ Vector3.zero, Vector3.new(0, 0, 5) }, 0, 0), 0)
	end)

	t.test("at most maxArrows arrows (a very long path)", function()
		local cfs = TutorialPath.arrowCFrames({ Vector3.zero, Vector3.new(0, 0, -1000) }, 2, 0, 50)
		expect.equal(#cfs, 50)
	end)

	-- no straight line through walls: only a found path (or the way to the closest reachable spot)
	t.test("isUsable: Success and ClosestNoPath only", function()
		expect.truthy(TutorialPath.isUsable(Enum.PathStatus.Success))
		expect.truthy(TutorialPath.isUsable(Enum.PathStatus.ClosestNoPath))
		expect.falsy(TutorialPath.isUsable(Enum.PathStatus.NoPath))
		expect.falsy(TutorialPath.isUsable(Enum.PathStatus.FailFinishNotEmpty))
		expect.falsy(TutorialPath.isUsable(Enum.PathStatus.FailStartNotEmpty))
		expect.falsy(TutorialPath.isUsable(nil))
	end)

	-- a target inside a part (a monitor on a desk, a breaker in a wall) can't be walked to: try spots around it
	-- (the client then drops every spot onto the floor below it: a path can't end in the air)
	t.test("endCandidates: the target first, then 4 spots at each distance, nearest first", function()
		local c = TutorialPath.endCandidates(Vector3.new(10, 5, 0), { 3, 6 })
		expect.equal(#c, 9)
		expect.near(c[1].X, 10)
		for i = 2, 9 do
			local flat = Vector3.new(c[i].X - 10, 0, c[i].Z)
			expect.near(flat.Magnitude, if i <= 5 then 3 else 6)
			expect.near(c[i].Y, 5)
		end
	end)

	-- a path may shave a wall's end by a few tenths of a stud: an arrow that lands inside the wall
	-- is not drawn (isBlocked: the client asks the physics if a wall is there)
	t.test("dropBlocked keeps only the arrows not inside a wall, in order", function()
		local cfs = { CFrame.new(0, 0, 0), CFrame.new(1, 0, 0), CFrame.new(2, 0, 0), CFrame.new(3, 0, 0) }
		local kept = TutorialPath.dropBlocked(cfs, function(position: Vector3): boolean
			return position.X == 1 or position.X == 2
		end)
		expect.equal(#kept, 2)
		expect.near(kept[1].Position.X, 0)
		expect.near(kept[2].Position.X, 3)
		expect.equal(#TutorialPath.dropBlocked({}, function()
			return true
		end), 0)
	end)

	t.test("needsNewPath: a new target, or the player moved off the old start", function()
		expect.truthy(TutorialPath.needsNewPath(nil, nil, Vector3.zero, Vector3.zero, 4))
		local target = Vector3.new(10, 0, 0)
		expect.falsy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.new(1, 0, 0), target, 4))
		expect.truthy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.new(5, 0, 0), target, 4))
		expect.truthy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.zero, Vector3.new(20, 0, 0), 4))
	end)

	-- the arrows were missing (user, 2026-12-07): a try that found no path (the navmesh not ready yet
	-- right after spawning) was not tried again until the player walked off. No path: try again.
	t.test("needsNewPath: the last try found no path, so try again where the player stands", function()
		local target = Vector3.new(10, 0, 0)
		expect.truthy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.zero, target, 4, false))
		expect.falsy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.zero, target, 4, true))
		expect.falsy(TutorialPath.needsNewPath(Vector3.zero, target, Vector3.zero, target, 4)) -- found unknown: as before
	end)
end
