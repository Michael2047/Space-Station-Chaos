-- Tests for ServerScriptService.Server.FitnessServer: the map helpers of the fitness tasks (where the
-- plants are, where a runner stands on the treadmill and steps off it).
return function(t)
	local FitnessServer = require(game:GetService("ServerScriptService").Server.FitnessServer)
	local expect = t.expect

	local CFG = { Treadmill = { BeltHeight = 0.13, StepOff = 2 } }

	local function part(name: string, parent: Instance, cframe: CFrame?, size: Vector3?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.CFrame = cframe or CFrame.new()
		p.Size = size or Vector3.new(2, 4, 2)
		p.Parent = parent
		return p
	end
	local function folder(name: string, parent: Instance?): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = parent
		return f
	end

	-- findPlants: every Decor_PottedPlant* part in the rooms' Props, not the prop library's models

	t.test("findPlants finds the plants of every room, sorted, and skips the prop library", function()
		local base = folder("Ship")
		local rooms = folder("Rooms", base)
		local kitchen = folder("Props", folder("Galley", rooms))
		local living = folder("Props", folder("CrewQuarters", rooms))
		part("Decor_PottedPlant2", living)
		part("Decor_PottedPlantK1", kitchen)
		part("Decor_PottedPlant1", living)
		part("Decor_Treadmill", living)
		local library = folder("PropModels", folder("Decor", base))
		part("Decor_PottedPlant9", library)
		local names = {}
		for _, p in FitnessServer.findPlants(base) do
			table.insert(names, p.Name)
		end
		expect.deepEqual(names, { "Decor_PottedPlant1", "Decor_PottedPlant2", "Decor_PottedPlantK1" })
		base:Destroy()
	end)

	t.test("findPlants without a map is empty", function()
		expect.deepEqual(FitnessServer.findPlants(nil), {})
		local base = folder("Ship")
		expect.deepEqual(FitnessServer.findPlants(base), {})
		base:Destroy()
	end)

	-- standHeight: how high a standing character's root is above the floor. Bug (user, 2026-12-06):
	-- R6 has HipHeight 0, so "HipHeight + half the root" put the runner into the belt and the camera
	-- fell into the floor. R6 stands on its legs: half the root + a leg.

	t.test("standHeight of an R6 body (our 1.3x character) is half the root plus a leg", function()
		expect.near(FitnessServer.standHeight("R6", 0, 2.6, 2.6), 1.3 + 2.6, 1e-6)
	end)

	t.test("standHeight of an R15 body is HipHeight plus half the root", function()
		expect.near(FitnessServer.standHeight("R15", 2.6, 2.6, nil), 2.6 + 1.3, 1e-6)
	end)

	t.test("standHeight without a leg or with broken numbers falls back to 3 studs", function()
		expect.equal(FitnessServer.standHeight("R6", 0, 2, nil), 3)
		expect.equal(FitnessServer.standHeight("R15", 0 / 0, 2, nil), 3)
		expect.equal(FitnessServer.standHeight(nil, nil, nil, nil), 3)
	end)

	-- pivotFor: the character's pivot is not its root (R6: near the head), so placing the root means
	-- moving the pivot by the same offset. Bug 2026-12-06: PivotTo(root target) sank the runner ~2 studs.

	t.test("pivotFor puts the root on the target, keeping the pivot's offset from it", function()
		local root = CFrame.new(5, 3, 7) * CFrame.Angles(0, math.rad(30), 0)
		local pivot = root * CFrame.new(0, 1.95, 0)
		local target = CFrame.new(-10, 6, 2) * CFrame.Angles(0, math.rad(-45), 0)
		local newPivot = FitnessServer.pivotFor(target, root, pivot)
		local newRoot = newPivot * pivot:ToObjectSpace(root)
		expect.near((newRoot.Position - target.Position).Magnitude, 0, 1e-4)
		expect.near(newRoot.LookVector:Dot(target.LookVector), 1, 1e-4)
		expect.near(newPivot.Position.Y, 6 + 1.95, 1e-4)
	end)

	t.test("pivotFor with the pivot on the root is the target itself", function()
		local root = CFrame.new(1, 2, 3)
		local target = CFrame.new(4, 5, 6)
		expect.near((FitnessServer.pivotFor(target, root, root).Position - target.Position).Magnitude, 0, 1e-6)
	end)

	-- runCFrame: on the middle of the belt, facing the console (the treadmill part's front, -Z)

	t.test("runCFrame stands on the belt facing the front", function()
		local treadmill = CFrame.new(10, 4, 20) * CFrame.Angles(0, math.rad(45), 0)
		local size = Vector3.new(3, 6, 8)
		local cf = FitnessServer.runCFrame(treadmill, size, 3, CFG)
		-- belt top = bottom (y 1) + 13 % of the height (0.78), the root 3 above it
		expect.near(cf.Position.Y, 1 + 0.78 + 3, 1e-4)
		expect.near(cf.Position.X, 10, 1e-4)
		expect.near(cf.Position.Z, 20, 1e-4)
		expect.near(cf.LookVector:Dot(treadmill.LookVector), 1, 1e-4)
		expect.near(cf.UpVector.Y, 1, 1e-4) -- upright
	end)

	-- stepOffCFrame: next to the treadmill, on its -X side (its back stands against the wall)

	t.test("stepOffCFrame is StepOff studs beside the treadmill's left side, same height, same facing", function()
		local treadmill = CFrame.new(10, 4, 20) * CFrame.Angles(0, math.rad(45), 0)
		local size = Vector3.new(3, 6, 8)
		local run = FitnessServer.runCFrame(treadmill, size, 3, CFG)
		local off = FitnessServer.stepOffCFrame(treadmill, size, 3, CFG)
		local side = treadmill:PointToObjectSpace(off.Position)
		expect.near(side.X, -(1.5 + 2), 1e-4)
		expect.near(side.Z, 0, 1e-4)
		expect.near(off.Position.Y, 1 + 3 + 0.2, 1e-4) -- on the floor (a little above, to drop onto it)
		expect.near(off.LookVector:Dot(run.LookVector), 1, 1e-4)
	end)
end
