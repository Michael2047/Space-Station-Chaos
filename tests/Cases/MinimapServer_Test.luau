-- Tests for ServerScriptService.Server.MinimapServer: the server measures the map's floors and
-- walls (players' clients may not have far-away parts, streaming) and sends the plan as text.
return function(t)
	local MinimapServer = require(game:GetService("ServerScriptService").Server.MinimapServer)
	local expect = t.expect

	local LEVELS = {
		{ Name = "Main", ProbeY = 3, FloorMinY = -11.5, FloorMaxY = 12, PlayerMinY = -15 },
		{ Name = "Basement", ProbeY = -26, FloorMinY = -30, FloorMaxY = -20, PlayerMinY = -math.huge },
	}

	local function part(name: string, parent: Instance, position: Vector3, size: Vector3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.Position = position
		p.Parent = parent
		return p
	end

	local function folder(name: string, parent: Instance?): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = parent
		return f
	end

	-- a tiny base: a floor and a wall upstairs, a floor and a wall in the basement, a room
	local function makeBase()
		local base = folder("NuclearBase")
		local floors = folder("Floors", base)
		part("Floor_Main", floors, Vector3.new(0, 0.5, 0), Vector3.new(20, 1, 10))
		local walls = folder("Walls", base)
		part("Wall_Main", walls, Vector3.new(10, 8.5, 0), Vector3.new(1, 17, 10))
		local invisible = part("Wall_Invisible", walls, Vector3.new(-10, 8.5, 0), Vector3.new(1, 17, 10))
		invisible.Transparency = 1
		local rooms = folder("Rooms", base)
		local basement = folder("Basement", rooms)
		part("Floor_Room", basement, Vector3.new(0, -28.5, 0), Vector3.new(30, 1, 30))
		part("Wall_N", basement, Vector3.new(0, -20, -15), Vector3.new(30, 16, 1))
		local props = folder("Props", basement)
		part("Crate", props, Vector3.new(3, -26, 3), Vector3.new(2, 4, 2)) -- props are not the plan
		local kitchen = folder("Galley", rooms)
		local kprops = folder("Props", kitchen)
		part("Fridge", kprops, Vector3.new(40, 4, 40), Vector3.new(2, 8, 2))
		part("Counter", kprops, Vector3.new(50, 2, 40), Vector3.new(2, 4, 2))
		part("Panel", kprops, Vector3.new(44, 3, 46), Vector3.new(1, 1, 1))
		return base
	end

	local CFG = {
		Levels = LEVELS,
		FloorMaxThickness = 2,
		WedgeStrips = 4,
		Sources = {
			{ Path = "Floors", Recursive = true },
			{ Path = "Walls", Recursive = true },
			{ Path = "Rooms.Basement", Recursive = false },
		},
		Rooms = {
			{ Path = "Rooms.Galley", Label = "Kitchen", Level = 1 },
			{ Path = "Rooms.Missing", Label = "Nowhere", Level = 1 },
		},
		TaskTargets = { CheckReactor = "Rooms.Galley.Props.Panel", Lost = "Rooms.Nope" },
		Incidents = {
			{ Attribute = "Blackout", IndexAttribute = "TrippedBreaker", Targets = { "Rooms.Galley.Props.Fridge", "Rooms.Galley.Props.Counter" } },
			{ Attribute = "Fire_Power", IndexAttribute = "FireAt_Power", Fire = true, Targets = { "Rooms.Galley.Props.Fridge" } },
		},
	}

	t.test("resolve follows a dotted path, nil when something is missing", function()
		local base = makeBase()
		expect.equal(MinimapServer.resolve(base, "Rooms.Galley.Props.Panel").Name, "Panel")
		expect.equal(MinimapServer.resolve(base, "Rooms.Nope.Panel"), nil)
		expect.equal(MinimapServer.resolve(nil, "Floors"), nil)
		base:Destroy()
	end)

	t.test("collect puts floors and walls on the right level", function()
		local base = makeBase()
		local layout = MinimapServer.collect(base, CFG)
		expect.equal(#layout.Levels, 2)
		expect.equal(#layout.Levels[1].Floors, 1)
		expect.equal(#layout.Levels[1].Walls, 1) -- the invisible wall is left out
		expect.equal(#layout.Levels[2].Floors, 1)
		expect.equal(#layout.Levels[2].Walls, 1) -- the crate in Props is not a wall
		expect.near(layout.Levels[1].Walls[1].X, 10)
		base:Destroy()
	end)

	t.test("collect labels rooms in the middle of their parts", function()
		local base = makeBase()
		local layout = MinimapServer.collect(base, CFG)
		expect.equal(#layout.Rooms, 1) -- the missing room is skipped
		expect.equal(layout.Rooms[1].Label, "Kitchen")
		expect.near(layout.Rooms[1].X, 45, 1e-3)
		expect.near(layout.Rooms[1].Z, 42.75, 1e-3) -- bounding box z 39 .. 46.5
		expect.equal(layout.Rooms[1].Level, 1)
		base:Destroy()
	end)

	t.test("collect finds where tasks and emergencies are", function()
		local base = makeBase()
		local layout = MinimapServer.collect(base, CFG)
		expect.near(layout.Targets.CheckReactor.X, 44)
		expect.near(layout.Targets.CheckReactor.Z, 46)
		expect.equal(layout.Targets.CheckReactor.Level, 1)
		expect.equal(layout.Targets.Lost, nil)
		local blackout = layout.Incidents[1]
		expect.equal(blackout.Attribute, "Blackout")
		expect.equal(blackout.IndexAttribute, "TrippedBreaker")
		expect.equal(#blackout.Positions, 2)
		expect.near(blackout.Positions[2].X, 50)
		expect.equal(blackout.Fire, nil)
		expect.equal(layout.Incidents[2].Fire, true) -- fires are drawn orange
		base:Destroy()
	end)

	t.test("positionOf: a part's position or a model's pivot", function()
		local base = makeBase()
		local model = Instance.new("Model")
		local p = part("P", model, Vector3.new(7, 1, 9), Vector3.one)
		model.PrimaryPart = p
		expect.near(MinimapServer.positionOf(model).X, 7)
		expect.near(MinimapServer.positionOf(base.Floors.Floor_Main).Z, 0)
		expect.equal(MinimapServer.positionOf(nil), nil)
		model:Destroy()
		base:Destroy()
	end)
end
