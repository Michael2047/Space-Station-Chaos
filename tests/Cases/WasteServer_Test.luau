-- Tests for ServerScriptService.Server.WasteServer: finding the conveyor parts, running the belt
-- and reading what a container holds.
return function(t)
	local WasteServer = require(game:GetService("ServerScriptService").Server.WasteServer)
	local expect = t.expect

	local function part(parent, name)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Parent = parent
		return p
	end

	local MOVING = { "ConveyorBelt_W_Top", "ConveyorBelt_M_Top", "ConveyorBelt_E_Top", "HatchChute" }

	t.test("findParts finds every moving surface, the seal zone, the lever and the sale pad", function()
		local props = Instance.new("Folder")
		for _, name in MOVING do
			part(props, name)
		end
		local zone = part(props, "SealZone")
		local lever = part(props, "ConveyorLever")
		local base = part(props, "ConveyorLever_Base")
		local pad = part(props, "SalePad")
		local found = WasteServer.findParts(props)
		expect.truthy(found ~= nil)
		expect.equal(#found.Belts, 4)
		expect.equal(found.SealZone, zone)
		expect.equal(found.Lever, lever)
		expect.equal(found.LeverBase, base)
		expect.equal(found.Pad, pad)
		props:Destroy()
	end)

	t.test("findParts is nil when a needed part is missing", function()
		expect.equal(WasteServer.findParts(nil), nil)
		local props = Instance.new("Folder")
		part(props, "ConveyorBelt_W_Top")
		part(props, "ConveyorLever")
		part(props, "SalePad") -- no SealZone
		expect.equal(WasteServer.findParts(props), nil)
		props:Destroy()
	end)

	-- setBelts: on, every surface carries things along +X (toward the hatch); off, nothing moves

	t.test("setBelts gives every belt surface the belt speed and takes it away again", function()
		local a, b = part(nil, "ConveyorBelt_W_Top"), part(nil, "HatchChute")
		WasteServer.setBelts({ a, b }, true, 6)
		expect.near(a.AssemblyLinearVelocity.X, 6)
		expect.near(b.AssemblyLinearVelocity.X, 6)
		WasteServer.setBelts({ a, b }, false, 6)
		expect.near(a.AssemblyLinearVelocity.Magnitude, 0)
		expect.near(b.AssemblyLinearVelocity.Magnitude, 0)
		a:Destroy()
		b:Destroy()
	end)

	-- contentsInfo: what the packaging machine reads from the items inside a box

	t.test("contentsInfo lists each item's kind and radiation", function()
		local peel = Instance.new("Part")
		peel:SetAttribute("ItemKind", "BananaPeel")
		local suit = Instance.new("Part")
		suit:SetAttribute("ItemKind", "HazmatSuit")
		suit:SetAttribute("Radiation", 55)
		local info = WasteServer.contentsInfo({ peel, suit })
		expect.equal(#info, 2)
		expect.equal(info[1].Kind, "BananaPeel")
		expect.equal(info[1].Radiation, nil)
		expect.equal(info[2].Kind, "HazmatSuit")
		expect.equal(info[2].Radiation, 55)
		peel:Destroy()
		suit:Destroy()
	end)

	t.test("contentsInfo ignores a broken radiation value", function()
		local suit = Instance.new("Part")
		suit:SetAttribute("ItemKind", "HazmatSuit")
		suit:SetAttribute("Radiation", "lots")
		expect.equal(WasteServer.contentsInfo({ suit })[1].Radiation, nil)
		suit:Destroy()
	end)

	-- the real map: the Garbage room starts every round with a general waste and a toxic container

	t.test("the Garbage room has spawn markers for a wooden and a contamination container", function()
		local ItemServer = require(game:GetService("ServerScriptService").Server.ItemServer)
		local room = workspace:FindFirstChild("Ship")
			and workspace.Ship:FindFirstChild("Rooms")
			and workspace.Ship.Rooms:FindFirstChild("Recycling")
		expect.truthy(room ~= nil)
		local found = {}
		for _, marker in ItemServer.findSpawnMarkers(room) do
			found[marker.Kind] = marker.Part
		end
		for _, kind in { "WoodenContainer", "ContaminationContainer" } do
			local part = found[kind]
			expect.truthy(part ~= nil)
			expect.truthy(part.Anchored)
			expect.falsy(part.CanCollide)
		end
		-- far enough apart that the two boxes do not overlap
		expect.truthy((found.WoodenContainer.Position - found.ContaminationContainer.Position).Magnitude >= 4)
	end)

	t.test("contentsInfo reads whether an item is contaminated (the mop's cloth)", function()
		local dirty = Instance.new("Part")
		dirty:SetAttribute("ItemKind", "MopCloth")
		dirty:SetAttribute("Contaminated", true)
		local clean = Instance.new("Part")
		clean:SetAttribute("ItemKind", "MopCloth")
		local odd = Instance.new("Part")
		odd:SetAttribute("ItemKind", "MopCloth")
		odd:SetAttribute("Contaminated", "yes")
		local info = WasteServer.contentsInfo({ dirty, clean, odd })
		expect.equal(info[1].Contaminated, true)
		expect.equal(info[2].Contaminated, nil)
		expect.equal(info[3].Contaminated, nil)
		dirty:Destroy()
		clean:Destroy()
		odd:Destroy()
	end)
end
