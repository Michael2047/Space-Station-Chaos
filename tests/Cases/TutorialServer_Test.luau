-- Tests for ServerScriptService.Server.TutorialServer helpers: finding a step's target on the map and
-- where the training shift puts its box of trash (by the west end of the conveyor).
return function(t)
	local TutorialServer = require(game:GetService("ServerScriptService").Server.TutorialServer)
	local expect = t.expect

	local function fakeBase()
		local base = Instance.new("Model")
		local rooms = Instance.new("Folder")
		rooms.Name = "Rooms"
		rooms.Parent = base
		local garbage = Instance.new("Folder")
		garbage.Name = "Recycling"
		garbage.Parent = rooms
		local props = Instance.new("Folder")
		props.Name = "Props"
		props.Parent = garbage
		local belt = Instance.new("Part")
		belt.Name = "ConveyorBelt_W_Top"
		belt.Size = Vector3.new(51, 0.6, 8)
		belt.Position = Vector3.new(-27.5, 3.7, -88)
		belt.Parent = props
		local monitor = Instance.new("Model")
		monitor.Name = "ReactorMonitor"
		local screen = Instance.new("Part")
		screen.Position = Vector3.new(5, 4, 6)
		screen.Parent = monitor
		monitor.PrimaryPart = screen
		local control = Instance.new("Folder")
		control.Name = "ControlRoom"
		control.Parent = base
		monitor.Parent = control
		return base, props
	end

	t.test("targetPosition finds a part or a model by its path", function()
		local base = fakeBase()
		local pos = TutorialServer.targetPosition(base, "ControlRoom.ReactorMonitor")
		expect.truthy(pos ~= nil)
		expect.near((pos :: Vector3).X, 5)
		local belt = TutorialServer.targetPosition(base, "Rooms.Recycling.Props.ConveyorBelt_W_Top")
		expect.near((belt :: Vector3).Z, -88)
		base:Destroy()
	end)

	t.test("targetPosition of a missing path or no path is nil", function()
		local base = fakeBase()
		expect.equal(TutorialServer.targetPosition(base, "Rooms.Nope"), nil)
		expect.equal(TutorialServer.targetPosition(base, nil), nil)
		expect.equal(TutorialServer.targetPosition(nil, "ControlRoom"), nil)
		base:Destroy()
	end)

	t.test("wasteCFrame: next to the belt by the offset from its middle", function()
		local _, props = fakeBase()
		local cf = TutorialServer.wasteCFrame(props, Vector3.new(-15, -1.5, 8))
		expect.truthy(cf ~= nil)
		expect.near((cf :: CFrame).Position.X, -42.5)
		expect.near((cf :: CFrame).Position.Y, 2.2)
		expect.near((cf :: CFrame).Position.Z, -80)
		props.Parent.Parent.Parent:Destroy()
	end)

	-- the real map (tests run in Play with the map loaded): every step's target must be findable,
	-- or its arrows lead nowhere (a renamed part in Studio breaks this test, not the tutorial)
	t.test("every Config.Tutorial step target exists on the real map", function()
		local base = workspace:FindFirstChild("Ship")
		if base == nil then
			return -- no map in this place
		end
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Tutorial = require(game:GetService("ReplicatedStorage").Shared.Tutorial)
		for _, step in Config.Tutorial.Steps do
			if step.Target then
				local path = Tutorial.targetPath(step, {}, Config.Minimap.Incidents)
				local pos = TutorialServer.targetPosition(base, path)
				if pos == nil then
					error("no position for step " .. step.Id .. " target " .. tostring(path))
				end
			end
		end
	end)

	-- a step's Look (the part outlined in the world, e.g. the norms poster) must exist too
	t.test("every Config.Tutorial step Look exists on the real map", function()
		local base = workspace:FindFirstChild("Ship")
		if base == nil then
			return
		end
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Tutorial = require(game:GetService("ReplicatedStorage").Shared.Tutorial)
		for _, step in Config.Tutorial.Steps do
			for _, look in Tutorial.lookPaths(step) do
				-- a tagged look is made during the game (the box of trash): not on the map yet
				if Tutorial.lookTag(look) == nil then
					-- a Look can name an incident like a Target (the tripped breaker)
					local path = Tutorial.targetPath({ Target = look } :: any, {}, Config.Minimap.Incidents)
					if TutorialServer.targetPosition(base, path) == nil then
						error("no part for step " .. step.Id .. " look " .. look)
					end
				end
			end
		end
	end)

	-- BACK TO LOBBY (user, 2026-12-07: "doesn't work"): the screen must say what happened. In Studio
	-- there is no teleport; a live teleport that could not start can be tried again
	-- the order mission (user, 2026-12-09): the team starts with no money, the training tops it up
	t.test("topUp: what to give so the team has the wanted money, never taken away", function()
		expect.equal(TutorialServer.topUp(0, 200), 200)
		expect.equal(TutorialServer.topUp(50, 200), 150)
		expect.equal(TutorialServer.topUp(200, 200), 0)
		expect.equal(TutorialServer.topUp(900, 200), 0)
		expect.equal(TutorialServer.topUp(-30, 200), 230) -- in debt: still enough to order
	end)

	-- an order on the order step: the right one finishes it; a wrong one gets the money topped up again
	-- (found 2026-12-09: a suit alone left 125 of 200, too little for the suit and rod order: stuck)
	t.test("orderOutcome: Ordered, TopUp after a wrong order on the step, else nothing", function()
		expect.equal(TutorialServer.orderOutcome(true, true), "Ordered")
		expect.equal(TutorialServer.orderOutcome(false, true), "TopUp")
		expect.equal(TutorialServer.orderOutcome(true, false), "Ordered") -- advance ignores it off the step
		expect.equal(TutorialServer.orderOutcome(false, false), nil)
	end)

	t.test("lobbyResult: Leaving when the teleport started, Studio or Failed when not", function()
		expect.equal(TutorialServer.lobbyResult(true, false), "Leaving")
		expect.equal(TutorialServer.lobbyResult(true, true), "Leaving")
		expect.equal(TutorialServer.lobbyResult(false, true), "Studio")
		expect.equal(TutorialServer.lobbyResult(false, false), "Failed")
	end)

	t.test("the box of trash spot exists on the real map", function()
		local base = workspace:FindFirstChild("Ship")
		if base == nil then
			return
		end
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local props = base.Rooms.Recycling.Props
		local cf = TutorialServer.wasteCFrame(props, Config.Tutorial.WasteOffset)
		expect.truthy(cf ~= nil)
		-- the ship (2026-12-10): the box lies in the recycling room, right above its floor, not in a wall
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { base.Floors, base.Walls }
		local hit = workspace:Raycast((cf :: CFrame).Position, Vector3.new(0, -4, 0), params)
		expect.truthy(hit ~= nil)
		expect.equal((hit :: RaycastResult).Instance.Name, "Floor_Recycling")
	end)

	-- the floor arrows' path is found on the server (user, 2026-12-07): only there PathfindingService goes
	-- through doors (their PassThrough leaves). findPath tries the target, then spots around it, each
	-- dropped onto the floor; compute and floorAt are passed in (fakes here, PathfindingService in the game)
	t.test("findPath: the first spot a path reaches, dropped onto the floor", function()
		local target = Vector3.new(10, 5, 0)
		local tried = {}
		local points = TutorialServer.findPath(function(from: Vector3, to: Vector3): { Vector3 }?
			table.insert(tried, to)
			if #tried == 3 then
				return { from, to }
			end
			return nil
		end, function(spot: Vector3): Vector3?
			return Vector3.new(spot.X, 1, spot.Z)
		end, Vector3.zero, target, { 3 })
		expect.truthy(points ~= nil)
		expect.equal(#tried, 3)
		expect.near(tried[1].X, 10) -- the target itself first
		expect.near(tried[1].Y, 1) -- on the floor, not in the air
		expect.near(((points :: any)[2] - tried[3]).Magnitude, 0)
	end)

	t.test("findPath: no floor below a spot uses the spot itself; nothing reached is nil", function()
		local tried = {}
		local points = TutorialServer.findPath(function(_from: Vector3, to: Vector3): { Vector3 }?
			table.insert(tried, to)
			return nil
		end, function(): Vector3?
			return nil
		end, Vector3.zero, Vector3.new(10, 5, 0), { 3, 6 })
		expect.equal(points, nil)
		expect.equal(#tried, 9) -- the target and 4 spots at each of 2 distances
		expect.near(tried[1].Y, 5)
	end)

	-- the bug (user, 2026-12-07): no arrows to the reactor hall. With the old agent size no path went
	-- through its blast doors. Every step's target must be reachable from the spawn on the real map.
	t.test("every Config.Tutorial step target has a path from the spawn on the real map", function()
		local base = workspace:FindFirstChild("Ship")
		local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
		if base == nil or spawn == nil then
			return
		end
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Tutorial = require(game:GetService("ReplicatedStorage").Shared.Tutorial)
		local compute = TutorialServer.pathCompute(Config.Tutorial)
		local floorAt = TutorialServer.floorFinder({})
		local from = spawn.Position + Vector3.new(0, spawn.Size.Y / 2, 0)
		for _, step in Config.Tutorial.Steps do
			if step.Target then
				local path = Tutorial.targetPath(step, {}, Config.Minimap.Incidents)
				local target = TutorialServer.targetPosition(base, path) :: Vector3
				if TutorialServer.findPath(compute, floorAt, from, target, Config.Tutorial.EndAround) == nil then
					error("no path from the spawn for step " .. step.Id .. " (" .. tostring(path) .. ")")
				end
			end
		end
	end)

	t.test("wasteCFrame without the belt is nil", function()
		local props = Instance.new("Folder")
		expect.equal(TutorialServer.wasteCFrame(props, Vector3.zero), nil)
		expect.equal(TutorialServer.wasteCFrame(nil, Vector3.zero), nil)
		props:Destroy()
	end)

	-- the ship (user, 2026-12-10): the engineering deck is down a vertical ladder in a hatch of the
	-- engine pit. PathfindingService does not climb it by itself, so a two-way PathfindingLink on the
	-- ladder carries the arrows' path between the pit floor (-17) and the deck (-42)
	t.test("the real map: the ladder down the hatch carries a two-way path link", function()
		local base = workspace:FindFirstChild("Ship")
		if base == nil then
			return
		end
		local ladder = base.Rooms.EngineRoom:FindFirstChild("Ladder")
		expect.truthy(ladder ~= nil and ladder:IsA("TrussPart"))
		local bottom = ladder.Position.Y - ladder.Size.Y / 2
		local top = ladder.Position.Y + ladder.Size.Y / 2
		expect.truthy(bottom <= -41.99 and top >= -15) -- from the deck floor (-42) to above the pit floor (-17)
		local link = ladder:FindFirstChildOfClass("PathfindingLink")
		expect.truthy(link ~= nil)
		expect.truthy((link :: PathfindingLink).IsBidirectional)
		local a0, a1 = (link :: PathfindingLink).Attachment0, (link :: PathfindingLink).Attachment1
		expect.truthy(a0 ~= nil and a1 ~= nil)
		expect.near((a0 :: Attachment).WorldPosition.Y, -17, 0.5)
		expect.near((a1 :: Attachment).WorldPosition.Y, -42, 0.5)
	end)
end
