-- Tests for ServerScriptService.Server.BasementServer helpers.
return function(t)
	local BasementServer = require(game:GetService("ServerScriptService").Server.BasementServer)
	local expect = t.expect

	-- getValves: the red valve wheels Valve1..N, not the stems.

	t.test("getValves returns Valve<number> parts sorted by number", function()
		local props = Instance.new("Folder")
		for _, name in { "Valve3", "ValveStem1", "Valve1", "Valve2", "CoolingPipe1" } do
			local p = Instance.new("Part")
			p.Name = name
			p.Parent = props
		end
		local valves = BasementServer.getValves(props)
		expect.equal(#valves, 3)
		expect.equal(valves[1].Name, "Valve1")
		expect.equal(valves[2].Name, "Valve2")
		expect.equal(valves[3].Name, "Valve3")
	end)

	t.test("getValves of a missing folder is empty", function()
		expect.equal(#BasementServer.getValves(nil), 0)
	end)

	-- nearestDistance: the closest of several parts (a player may use any valve wheel).

	t.test("nearestDistance picks the closest part", function()
		local a, b = Instance.new("Part"), Instance.new("Part")
		a.Position = Vector3.new(10, 0, 0)
		b.Position = Vector3.new(3, 0, 0)
		expect.near(BasementServer.nearestDistance(Vector3.zero, { a, b }) :: number, 3)
	end)

	t.test("nearestDistance without parts or position is nil", function()
		expect.equal(BasementServer.nearestDistance(Vector3.zero, {}), nil)
		expect.equal(BasementServer.nearestDistance(nil, { Instance.new("Part") }), nil)
	end)

	-- wheelAngle: the wheel turns with the valve (one full turn from closed to open).

	t.test("wheelAngle", function()
		expect.near(BasementServer.wheelAngle(0), 0)
		expect.near(BasementServer.wheelAngle(0.5), math.pi)
		expect.near(BasementServer.wheelAngle(1), 2 * math.pi)
	end)

	-- screenLabel: the text on a status board (ValveDisplay, RegulatorDisplay)

	t.test("screenLabel draws on the board's small Screen part, facing front", function()
		local board = Instance.new("Part")
		local screen = Instance.new("Part")
		screen.Name = "Screen"
		screen.Parent = board
		local label = BasementServer.screenLabel(board, Enum.NormalId.Right)
		expect.truthy(label ~= nil)
		local gui = (label :: TextLabel).Parent :: SurfaceGui
		expect.equal(gui.Parent, screen)
		expect.equal(gui.Face, Enum.NormalId.Front)
		expect.truthy((label :: TextLabel).TextScaled)
		-- a second call reuses the same label
		expect.equal(BasementServer.screenLabel(board, Enum.NormalId.Right), label)
		board:Destroy()
	end)

	t.test("screenLabel without a Screen part draws on the board itself, on the given face", function()
		local board = Instance.new("Part")
		local label = BasementServer.screenLabel(board, Enum.NormalId.Right)
		local gui = (label :: TextLabel).Parent :: SurfaceGui
		expect.equal(gui.Parent, board)
		expect.equal(gui.Face, Enum.NormalId.Right)
		board:Destroy()
	end)

	t.test("screenLabel of nothing is nil", function()
		expect.equal(BasementServer.screenLabel(nil, Enum.NormalId.Front), nil)
		expect.equal(BasementServer.screenLabel(Instance.new("Folder"), Enum.NormalId.Front), nil)
	end)

	t.test("the basement status boards are small and carry a Screen part", function()
		local props = workspace.Ship.Rooms.EngineeringDeck.Props
		for _, name in { "ValveDisplay", "RegulatorDisplay" } do
			local board = props:FindFirstChild(name)
			expect.truthy(board ~= nil and board:IsA("BasePart"))
			local screen = board:FindFirstChild("Screen")
			expect.truthy(screen ~= nil and screen:IsA("BasePart"))
			-- no more giant screens
			expect.truthy(math.max(board.Size.X, board.Size.Z) <= 8.01)
		end
	end)

	t.test("the valve board hangs low and wide enough to read from the floor, above the valve wheel", function()
		local props = workspace.Ship.Rooms.EngineeringDeck.Props
		local board = props.ValveDisplay
		local screen = board.Screen
		expect.truthy(screen.Size.X >= 7)
		local bottom = board.Position.Y - board.Size.Y / 2
		local wheel = props.Valve2
		expect.truthy(bottom > wheel.Position.Y + wheel.Size.Y / 2) -- the wheel stays free
		-- low, not up at the ceiling (the ship's engineering deck: floor -42, ceiling -18)
		expect.truthy(screen.Position.Y < -30)
	end)
end
