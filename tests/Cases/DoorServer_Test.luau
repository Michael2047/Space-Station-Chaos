-- Tests for ServerScriptService.Server.DoorServer: finding the room doors (Ship.Doors), the prompt
-- on each leaf, and moving a leaf (its welded model parts come along).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Doors = require(game:GetService("ReplicatedStorage").Shared.Doors)
	local DoorServer = require(game:GetService("ServerScriptService").Server.DoorServer)
	local expect = t.expect
	local cfg = Config.Doors

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = Vector3.new(5.5, 9, 0.4)
		p.Anchored = true
		p.CFrame = CFrame.new(0, 500, 0)
		p.Parent = parent
		return p
	end

	local function door(name: string, kind: string?, label: string?, parent: Instance): (Model, Part)
		local m = Instance.new("Model")
		m.Name = name
		if kind then
			m:SetAttribute("Kind", kind)
		end
		if label then
			m:SetAttribute("Label", label)
		end
		local leaf = part("Leaf", m)
		m.Parent = parent
		return m, leaf
	end

	t.test("findDoors takes every model with a Kind and a Leaf part", function()
		local folder = Instance.new("Folder")
		local m1, leaf1 = door("Door_Kitchen", "Hinge", "Kitchen", folder)
		door("Door_ReactorW", "Blast", "Reactor", folder)
		door("Door_NoKind", nil, nil, folder)
		local noLeaf = Instance.new("Model")
		noLeaf:SetAttribute("Kind", "Hinge")
		noLeaf.Parent = folder
		part("Loose", folder)
		local found = DoorServer.findDoors(folder)
		expect.equal(#found, 2)
		table.sort(found, function(a, b)
			return a.Model.Name < b.Model.Name
		end)
		expect.equal(found[1].Model, m1)
		expect.equal(found[1].Leaf, leaf1)
		expect.equal(found[1].Kind, "Hinge")
		expect.equal(found[1].Label, "Kitchen")
		expect.equal(found[2].Kind, "Blast")
		folder:Destroy()
	end)

	t.test("findDoors skips a door of an unknown kind and handles a missing folder", function()
		local folder = Instance.new("Folder")
		door("Door_X", "Revolving", nil, folder)
		expect.equal(#DoorServer.findDoors(folder), 0)
		expect.equal(#DoorServer.findDoors(nil), 0)
		folder:Destroy()
	end)

	-- A hinged door's E prompt is on its handle (an attachment on the leaf, so it swings along);
	-- the sliding doors are automatic and have no prompt at all.
	t.test("prepare puts a hinged door's prompt on a HandleSpot attachment on the leaf", function()
		local folder = Instance.new("Folder")
		local _, leaf = door("Door_Kitchen", "Hinge", "Kitchen", folder)
		local d = DoorServer.findDoors(folder)[1]
		DoorServer.prepare(d, cfg)
		local spot = leaf:FindFirstChild("HandleSpot")
		expect.truthy(spot ~= nil and spot:IsA("Attachment"))
		expect.near((spot.Position - Doors.handleOffset(leaf.Size)).Magnitude, 0, 1e-4)
		expect.equal((d.Prompt :: ProximityPrompt).Parent, spot)
		DoorServer.prepare(d, cfg) -- again: still one spot, one prompt
		local spots, prompts = 0, 0
		for _, x in leaf:GetDescendants() do
			if x.Name == "HandleSpot" then spots += 1 end
			if x:IsA("ProximityPrompt") then prompts += 1 end
		end
		expect.equal(spots, 1)
		expect.equal(prompts, 1)
		folder:Destroy()
	end)

	-- the training's floor arrows (user, 2026-12-07): a path must go through a closed door (the player
	-- opens it), not around the whole station. PassThrough lets the server's PathfindingService do that.
	t.test("prepare lets paths through every door's leaf (one PassThrough modifier)", function()
		local folder = Instance.new("Folder")
		local _, hinge = door("Door_Kitchen", "Hinge", "Kitchen", folder)
		local _, blast = door("Door_ReactorW", "Blast", "Reactor", folder)
		for _, d in DoorServer.findDoors(folder) do
			DoorServer.prepare(d, cfg)
			DoorServer.prepare(d, cfg) -- again: still one
		end
		for _, leaf in { hinge, blast } do
			local mods = {}
			for _, x in leaf:GetChildren() do
				if x:IsA("PathfindingModifier") then
					table.insert(mods, x)
				end
			end
			expect.equal(#mods, 1)
			expect.truthy(mods[1].PassThrough)
		end
		folder:Destroy()
	end)

	t.test("prepare gives an automatic door no prompt", function()
		local folder = Instance.new("Folder")
		local _, leaf = door("Door_ReactorE", "Blast", "Reactor hall", folder)
		local d = DoorServer.findDoors(folder)[1]
		DoorServer.prepare(d, cfg)
		expect.equal(d.Prompt, nil)
		expect.equal(leaf:FindFirstChildWhichIsA("ProximityPrompt", true), nil)
		folder:Destroy()
	end)

	t.test("autoStep opens for a player near the doorway and closes after they left", function()
		local folder = Instance.new("Folder")
		folder.Parent = workspace
		local _, leaf = door("Door_Storage", "Shutter", "Storage", folder)
		local d = DoorServer.findDoors(folder)[1]
		DoorServer.prepare(d, cfg)
		local at = d.Closed.Position
		DoorServer.autoStep(d, { at + Vector3.new(cfg.AutoRange + 5, 0, 0) }, 100, cfg, true)
		expect.falsy(d.Open)
		DoorServer.autoStep(d, { at + Vector3.new(2, 0, 0) }, 101, cfg, true)
		expect.truthy(d.Open)
		expect.truthy(leaf.Position.Y > at.Y + 1)
		DoorServer.autoStep(d, {}, 101 + cfg.AutoCloseSeconds / 2, cfg, true)
		expect.truthy(d.Open) -- waits a moment
		DoorServer.autoStep(d, {}, 101 + cfg.AutoCloseSeconds + 0.1, cfg, true)
		expect.falsy(d.Open)
		expect.near((leaf.Position - at).Magnitude, 0, 1e-3)
		folder:Destroy()
	end)

	t.test("a door without a Label is called by its model name", function()
		local folder = Instance.new("Folder")
		door("Door_Toilet", "Hinge", nil, folder)
		expect.equal(DoorServer.findDoors(folder)[1].Label, "Door_Toilet")
		folder:Destroy()
	end)

	t.test("makePrompt puts one E prompt on its parent, reused on a second call", function()
		local folder = Instance.new("Folder")
		local _, leaf = door("Door_Kitchen", "Hinge", "Kitchen", folder)
		local prompt = DoorServer.makePrompt(leaf, "Kitchen", cfg)
		expect.equal(prompt.Parent, leaf)
		expect.equal(prompt.ObjectText, "Kitchen door")
		expect.equal(prompt.MaxActivationDistance, cfg.UseRange)
		expect.falsy(prompt.RequiresLineOfSight)
		expect.equal(DoorServer.makePrompt(leaf, "Kitchen", cfg), prompt)
		folder:Destroy()
	end)

	t.test("placeLeaf moves the leaf at once and its welded parts come along", function()
		local folder = Instance.new("Folder")
		folder.Parent = workspace
		local _, leaf = door("Door_Kitchen", "Hinge", "Kitchen", folder)
		local mesh = part("Mesh", leaf)
		mesh.Anchored = false
		mesh.CFrame = leaf.CFrame * CFrame.new(0, 0, -0.3)
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = leaf, mesh
		weld.Parent = mesh
		local closed = leaf.CFrame
		local target = Doors.leafCFrame(closed, leaf.Size, "Hinge", true, cfg)
		DoorServer.placeLeaf(leaf, target, 0)
		expect.near((leaf.Position - target.Position).Magnitude, 0, 1e-3)
		local rel = target:ToObjectSpace(mesh.CFrame).Position
		expect.near((rel - Vector3.new(0, 0, -0.3)).Magnitude, 0, 1e-3)
		folder:Destroy()
	end)

	t.test("setOpen moves a door's leaf and remembers the state", function()
		local folder = Instance.new("Folder")
		folder.Parent = workspace
		local _, leaf = door("Door_Storage", "Shutter", "Storage", folder)
		local d = DoorServer.findDoors(folder)[1]
		DoorServer.prepare(d, cfg)
		expect.falsy(d.Open)
		DoorServer.setOpen(d, true, cfg, true)
		expect.truthy(d.Open)
		expect.near(leaf.Position.Y - d.Closed.Position.Y, leaf.Size.Y - cfg.Kinds.Shutter.Keep, 1e-3)
		expect.equal(leaf:GetAttribute("Open"), true)
		DoorServer.setOpen(d, false, cfg, true)
		expect.near((leaf.Position - d.Closed.Position).Magnitude, 0, 1e-3)
		folder:Destroy()
	end)

	t.test("setOpen on a hinged door updates its prompt text", function()
		local folder = Instance.new("Folder")
		folder.Parent = workspace
		door("Door_Toilet", "Hinge", "Toilet", folder)
		local d = DoorServer.findDoors(folder)[1]
		DoorServer.prepare(d, cfg)
		DoorServer.setOpen(d, true, cfg, true)
		expect.equal((d.Prompt :: ProximityPrompt).ActionText, "Close")
		DoorServer.setOpen(d, false, cfg, true)
		expect.equal((d.Prompt :: ProximityPrompt).ActionText, "Open")
		folder:Destroy()
	end)
end
