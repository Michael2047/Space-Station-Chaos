-- Tests for ReplicatedStorage.Shared.Mirror: the maths of the washroom mirror's fake reflection
-- (reflecting points and parts across the mirror, what it shows, the reflection camera).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Mirror = require(ReplicatedStorage.Shared.Mirror)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect
	local cfg = Config.Mirror

	-- a mirror at z = 45.45 looking to -Z (the washroom mirror)
	local plane = CFrame.lookAt(Vector3.new(70, 6.6, 45.45), Vector3.new(70, 6.6, 40))

	local function near(a: Vector3, b: Vector3)
		expect.near((a - b).Magnitude, 0, 1e-4)
	end

	t.test("planeOf: the mirror part's front face, looking out of the front", function()
		local part = Instance.new("Part")
		part.Size = Vector3.new(3, 2.2, 0.1)
		part.CFrame = CFrame.new(70, 6.6, 45.5)
		local p = Mirror.planeOf(part)
		near(p.Position, Vector3.new(70, 6.6, 45.45))
		near(p.LookVector, Vector3.new(0, 0, -1))
		part:Destroy()
	end)

	t.test("reflectPoint: a point in front lands as far behind; points on the mirror stay", function()
		near(Mirror.reflectPoint(plane, Vector3.new(68, 5, 40.45)), Vector3.new(68, 5, 50.45))
		near(Mirror.reflectPoint(plane, Vector3.new(71, 7, 45.45)), Vector3.new(71, 7, 45.45))
	end)

	t.test("reflectCFrame: the position is reflected and the box keeps its shape and lines", function()
		local cf = CFrame.new(72, 5, 41) * CFrame.Angles(0, math.rad(30), 0)
		local r = Mirror.reflectCFrame(plane, cf)
		near(r.Position, Mirror.reflectPoint(plane, cf.Position))
		-- a right-handed frame (Roblox can't hold a mirrored one)
		expect.near(r.XVector:Cross(r.YVector):Dot(r.ZVector), 1, 1e-4)
		-- each axis lies along the reflected axis (sign aside), so a box covers the same space
		for _, pair in { { cf.XVector, r.XVector }, { cf.YVector, r.YVector }, { cf.ZVector, r.ZVector } } do
			local v = pair[1]
			local reflected = v - 2 * v:Dot(plane.LookVector) * plane.LookVector
			expect.near(math.abs(reflected:Dot(pair[2])), 1, 1e-4)
		end
	end)

	t.test("shows: in front of the mirror within Range and HalfWidth; not behind it", function()
		expect.truthy(Mirror.shows(plane, Vector3.new(70, 5, 40), cfg))
		expect.falsy(Mirror.shows(plane, Vector3.new(70, 5, 47), cfg)) -- behind the wall
		expect.falsy(Mirror.shows(plane, Vector3.new(70, 5, 45.45 - cfg.Range - 1), cfg))
		expect.falsy(Mirror.shows(plane, Vector3.new(70 + cfg.HalfWidth + 1, 5, 40), cfg))
	end)

	t.test("showsBox: a long wall whose centre is off to the side still shows if it reaches the view", function()
		local wall = CFrame.new(70 + cfg.HalfWidth + 10, 8, 30)
		expect.falsy(Mirror.shows(plane, wall.Position, cfg))
		expect.truthy(Mirror.showsBox(plane, wall, Vector3.new(40, 16, 1), cfg))
		-- turned parts count by their real corners
		expect.truthy(Mirror.showsBox(plane, wall * CFrame.Angles(0, math.rad(90), 0), Vector3.new(1, 16, 40), cfg))
		-- entirely behind the mirror, or too far, does not
		expect.falsy(Mirror.showsBox(plane, CFrame.new(70, 6, 48), Vector3.new(4, 4, 2), cfg))
		expect.falsy(Mirror.showsBox(plane, CFrame.new(70, 6, 45.45 - cfg.Range - 5), Vector3.new(4, 4, 2), cfg))
	end)

	t.test("showsBox: thin things on the mirror's own wall (its frame, a stripe) are left out; side walls stay", function()
		-- the frame: 0.45 deep, across the mirror's plane
		expect.falsy(Mirror.showsBox(plane, CFrame.new(70, 7, 45.3), Vector3.new(3.3, 2.6, 0.45), cfg))
		-- a side wall running from the far wall to the mirror's wall
		expect.truthy(Mirror.showsBox(plane, CFrame.new(60, 8, 35.5), Vector3.new(1, 16, 20.2), cfg))
	end)

	t.test("camera: from the eye at the mirror's centre, the field of view fits the mirror's height", function()
		local eye = Vector3.new(70, 6.6, 39.45) -- 6 studs straight in front
		local cf, fov = Mirror.camera(plane, eye, 2.2, cfg)
		near(cf.Position, eye)
		near(cf.LookVector, Vector3.new(0, 0, 1))
		expect.near(fov, math.deg(2 * math.atan(1.1 / 6)), 1e-3)
	end)

	t.test("camera: very close, the field of view is capped at MaxFov; nil from behind the mirror", function()
		local _, fov = Mirror.camera(plane, Vector3.new(70, 6.6, 45.4), 2.2, cfg)
		expect.near(fov, cfg.MaxFov, 1e-6)
		expect.equal(Mirror.camera(plane, Vector3.new(70, 6.6, 47), 2.2, cfg), nil)
	end)
end
