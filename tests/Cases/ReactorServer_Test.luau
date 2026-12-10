-- Tests for ServerScriptService.Server.ReactorServer helpers: slots, rack spots, ejecting rods.
return function(t)
	local ReactorServer = require(game:GetService("ServerScriptService").Server.ReactorServer)
	local expect = t.expect

	-- getSlots: the fuel slots on the terminal, ordered by their SlotIndex attribute.

	t.test("getSlots sorts by SlotIndex and skips parts without it", function()
		local core = Instance.new("Folder")
		local function slot(name, index)
			local p = Instance.new("Part")
			p.Name = name
			p:SetAttribute("SlotIndex", index)
			p.Parent = core
			return p
		end
		local s3, s1, s2 = slot("A", 3), slot("B", 1), slot("C", 2)
		local other = Instance.new("Part")
		other.Name = "FuelPanel"
		other.Parent = core
		local slots = ReactorServer.getSlots(core)
		expect.equal(#slots, 3)
		expect.equal(slots[1], s1)
		expect.equal(slots[2], s2)
		expect.equal(slots[3], s3)
	end)

	-- fuelSlots: what the out-of-fuel check reads (FlightServer): a copy, so nobody changes the reactor
	t.test("fuelSlots copies the fuel of every slot", function()
		local live = { { Fuel = 40, Burn = 2, FuelType = "U238" }, { Fuel = 0 }, {} }
		local copy = ReactorServer.fuelSlots(live)
		expect.equal(#copy, 3)
		expect.equal(copy[1].Fuel, 40)
		expect.equal(copy[2].Fuel, 0)
		expect.equal(copy[3].Fuel, nil)
		copy[1].Fuel = 0
		expect.equal(live[1].Fuel, 40)
		expect.equal(#ReactorServer.fuelSlots(nil), 0)
	end)

	t.test("getSlots of a missing folder is empty", function()
		expect.equal(#ReactorServer.getSlots(nil), 0)
	end)

	-- getRackRods: FuelRod1..N on the rack mark where the round's fresh rods appear.

	t.test("getRackRods returns FuelRod<number> parts sorted by number", function()
		local props = Instance.new("Folder")
		for _, name in { "FuelRod10", "FuelRod2", "FuelRodRack", "FuelRod1" } do
			local p = Instance.new("Part")
			p.Name = name
			p.Parent = props
		end
		local rods = ReactorServer.getRackRods(props)
		expect.equal(#rods, 3)
		expect.equal(rods[1].Name, "FuelRod1")
		expect.equal(rods[2].Name, "FuelRod2")
		expect.equal(rods[3].Name, "FuelRod10")
	end)

	t.test("getRackRods of a missing folder is empty", function()
		expect.equal(#ReactorServer.getRackRods(nil), 0)
	end)

	-- ejectCFrame: a spent rod pops out on the side of the slot that faces the players.

	-- In the map the slot's Front face points into the panel; players stand on its Back side.
	t.test("ejectCFrame is on the slot's back side, away from the panel", function()
		local slot = Instance.new("Part")
		slot.Size = Vector3.new(1, 1, 1)
		slot.CFrame = CFrame.new(10, 5, 0) -- front face looks toward -Z (into the panel)
		local cf = ReactorServer.ejectCFrame(slot)
		expect.truthy(cf.Position.Z > 1) -- out of the panel, toward the players
		expect.near(cf.Position.X, 10, 1e-4)
		slot:Destroy()
	end)

	-- Upright slots (the panel's oval top): the slot's Front looks down into the panel, its Up points
	-- to the front where the players stand. A removed rod appears above the standing rod and flies
	-- forward and up, off the panel.
	local function uprightSlot()
		local slot = Instance.new("Part")
		slot.Size = Vector3.new(1.6, 1.6, 0.3)
		slot.CFrame = CFrame.lookAt(Vector3.new(4, 0, 10), Vector3.new(4, -1, 10), Vector3.zAxis)
		return slot
	end

	t.test("ejectCFrame of an upright slot is above the standing rod, toward the front", function()
		local slot = uprightSlot()
		local rodLength = 3.6
		local cf = ReactorServer.ejectCFrame(slot, rodLength)
		expect.truthy(cf.Position.Y > 0.15 + rodLength * 0.75) -- clear of the rod's top
		expect.truthy(cf.Position.Z > 10) -- on the players' side
		expect.near(cf.Position.X, 4, 1e-4)
		expect.near(math.abs(cf.RightVector.Y), 0, 1e-4) -- lying, not standing
		slot:Destroy()
	end)

	t.test("ejectDirection of an upright slot goes up and to the front", function()
		local slot = uprightSlot()
		local dir = ReactorServer.ejectDirection(slot)
		expect.near(dir.Magnitude, 1, 1e-4)
		expect.truthy(dir.Y > 0)
		expect.truthy(dir.Z > 0.5)
		expect.near(dir.X, 0, 1e-4)
		slot:Destroy()
	end)

	t.test("ejectDirection of a sideways slot is straight out of it", function()
		local slot = Instance.new("Part")
		slot.CFrame = CFrame.new(10, 5, 0) -- front face looks toward -Z (into the panel)
		local dir = ReactorServer.ejectDirection(slot)
		expect.near(dir.Z, 1, 1e-4)
		slot:Destroy()
	end)

	t.test("labelHeight of an upright slot is above the standing rod's top", function()
		local slot = uprightSlot()
		local rodLength = 3.6
		expect.truthy(ReactorServer.labelHeight(slot, rodLength) > 0.15 + rodLength * 0.75 + 0.5)
		slot:Destroy()
	end)

	t.test("labelHeight of a sideways slot stays as before: above the slot", function()
		local slot = Instance.new("Part")
		slot.Size = Vector3.new(2.5, 2.5, 0.3)
		expect.near(ReactorServer.labelHeight(slot, 3.6), 2.5 / 2 + 2.6, 1e-4)
		slot:Destroy()
	end)

	-- labelOffset: StudsOffsetWorldSpace is in the slot's own axes, so world "up" has to be turned
	-- into them (an upright slot's Up points to the players, not to the sky)
	t.test("labelOffset puts the label straight above an upright slot's rod", function()
		local slot = uprightSlot()
		local rodLength = 3.6
		local offset = ReactorServer.labelOffset(slot, rodLength)
		local world = slot.CFrame:VectorToWorldSpace(offset)
		expect.near(world.X, 0, 1e-4)
		expect.near(world.Z, 0, 1e-4) -- not pushed toward the players
		expect.near(world.Y, ReactorServer.labelHeight(slot, rodLength), 1e-4)
		slot:Destroy()
	end)

	t.test("labelOffset of a sideways slot is straight up too", function()
		local slot = Instance.new("Part")
		slot.Size = Vector3.new(2.5, 2.5, 0.3)
		slot.CFrame = CFrame.new(0, 5, 10)
		local world = slot.CFrame:VectorToWorldSpace(ReactorServer.labelOffset(slot, 3.6))
		expect.near(world.Y, 2.5 / 2 + 2.6, 1e-4)
		expect.near(world.Z, 0, 1e-4)
		slot:Destroy()
	end)

	t.test("rodCFrame of an upright slot stands the rod up", function()
		local slot = uprightSlot()
		local cf = ReactorServer.rodCFrame(slot, 3.6)
		expect.near(cf.RightVector.Y, 1, 1e-4) -- the cylinder's length points up
		expect.truthy(cf.Position.Y > 0)
		slot:Destroy()
	end)

	-- slotLook: the prompt for each slot state. Fresh rods go in by themselves; any rod in a slot
	-- (working or spent) can be taken out with E.

	t.test("slotLook: occupied slots have a Remove prompt, empty ones none", function()
		local empty = ReactorServer.slotLook("Empty")
		local active = ReactorServer.slotLook("Active")
		local spent = ReactorServer.slotLook("Spent")
		expect.falsy(empty.PromptEnabled)
		expect.truthy(active.PromptEnabled)
		expect.equal(active.ActionText, "Remove cell")
		expect.truthy(spent.PromptEnabled)
		expect.equal(spent.ActionText, "Remove spent cell")
	end)

	-- rodCFrame: the rod in a slot sticks out of the panel toward the players (about 3/4 of it
	-- outside, so it is clearly visible)

	t.test("rodCFrame sticks out of the slot's back side, along the rod's length", function()
		local slot = Instance.new("Part")
		slot.Size = Vector3.new(2.5, 2.5, 0.3)
		slot.CFrame = CFrame.new(0, 5, 10) -- Front (-Z) points into the panel, players stand at +Z
		local rodLength = 4
		local cf = ReactorServer.rodCFrame(slot, rodLength)
		expect.truthy(cf.Position.Z > 10) -- out toward the players
		expect.near(cf.Position.Z - 10, rodLength / 4, 0.2) -- center a quarter-length out: 3/4 outside
		expect.near(math.abs(cf.RightVector.Z), 1, 1e-4) -- the cylinder's length points out of the panel
		slot:Destroy()
	end)

	-- canAutoInsert: which rod items go into a free slot by themselves

	local function rod(attributes)
		local part = Instance.new("Part")
		part:SetAttribute("ItemKind", "FuelRod")
		for name, value in attributes do
			part:SetAttribute(name, value)
		end
		return part
	end

	t.test("canAutoInsert a fresh rod", function()
		local fresh = rod({ Spent = false })
		expect.truthy(ReactorServer.canAutoInsert(fresh))
		fresh:Destroy()
	end)

	t.test("canAutoInsert refuses spent rods, rods in containers and other items", function()
		local spent, boxed = rod({ Spent = true }), rod({ Spent = false, InContainer = true })
		local suit = Instance.new("Part")
		suit:SetAttribute("ItemKind", "HazmatSuit")
		expect.falsy(ReactorServer.canAutoInsert(spent))
		expect.falsy(ReactorServer.canAutoInsert(boxed))
		expect.falsy(ReactorServer.canAutoInsert(suit))
		spent:Destroy()
		boxed:Destroy()
		suit:Destroy()
	end)

	-- A rod just taken out lands next to its slot: it must not jump straight back in.
	t.test("canAutoInsert refuses a rod just taken out of a slot", function()
		local removed = rod({ Spent = false, FreshFromSlot = true })
		expect.falsy(ReactorServer.canAutoInsert(removed))
		removed:Destroy()
	end)

	-- the wall rack: any rod (fresh or spent) carried or dropped close to an empty section snaps in

	-- who put a rod on the rack (the training's rack step): its holder, else who dropped it last;
	-- a spent rod out of the reactor counts too (unlike the MVP point for a slot)
	t.test("rackedBy: the holder, else who dropped it last, else nobody", function()
		local held = rod({ Holder = 11, LastHolder = 22 })
		expect.equal(ReactorServer.rackedBy(held), 11)
		local dropped = rod({ LastHolder = 22, WasInReactor = true })
		expect.equal(ReactorServer.rackedBy(dropped), 22)
		local nobody = rod({})
		expect.equal(ReactorServer.rackedBy(nobody), nil)
		local junk = rod({ Holder = "x" })
		expect.equal(ReactorServer.rackedBy(junk), nil)
		for _, r in { held, dropped, nobody, junk } do
			r:Destroy()
		end
	end)

	t.test("canRack any rod that is not on the rack already", function()
		local fresh, spent = rod({ Spent = false }), rod({ Spent = true })
		expect.truthy(ReactorServer.canRack(fresh))
		expect.truthy(ReactorServer.canRack(spent))
		local held = rod({ Spent = false, Holder = 5 })
		expect.truthy(ReactorServer.canRack(held)) -- carried up to the rack: it goes in
		fresh:Destroy()
		spent:Destroy()
		held:Destroy()
	end)

	t.test("canRack refuses rods on the rack, just taken off it, in a container, and other items", function()
		local onRack = rod({ OnRack = true })
		local taken = rod({ FreshFromRack = true }) -- would snap straight back in the hands
		local boxed = rod({ InContainer = true })
		local suit = Instance.new("Part")
		suit:SetAttribute("ItemKind", "HazmatSuit")
		expect.falsy(ReactorServer.canRack(onRack))
		expect.falsy(ReactorServer.canRack(taken))
		expect.falsy(ReactorServer.canRack(boxed))
		expect.falsy(ReactorServer.canRack(suit))
		for _, p in { onRack, taken, boxed, suit } do
			p:Destroy()
		end
	end)

	t.test("rackSpotFree when nothing sits there or its rod was taken", function()
		local onRack = rod({ OnRack = true })
		onRack.Parent = workspace
		expect.falsy(ReactorServer.rackSpotFree(onRack))
		onRack:SetAttribute("OnRack", nil) -- grabbed: ItemServer clears OnRack
		expect.truthy(ReactorServer.rackSpotFree(onRack))
		onRack:Destroy() -- put into the reactor, destroyed
		expect.truthy(ReactorServer.rackSpotFree(onRack))
		expect.truthy(ReactorServer.rackSpotFree(nil))
	end)

	t.test("placeOnRack anchors the rod on the spot, standing upright, and marks it", function()
		local spot = Instance.new("Part")
		spot.CFrame = CFrame.new(1, 2, 3) * CFrame.Angles(0, 0, math.pi / 2)
		local r = rod({ Spent = true, LastHolder = 7 })
		r.CFrame = CFrame.new(10, 10, 10)
		ReactorServer.placeOnRack(r, spot)
		expect.truthy(r.Anchored)
		expect.equal(r:GetAttribute("OnRack"), true)
		expect.near((r.Position - spot.Position).Magnitude, 0, 1e-4)
		expect.near(r.CFrame.RightVector.Y, 1, 1e-4)
		spot:Destroy()
		r:Destroy()
	end)

	-- hideRackSpot: in Studio the rack sections wear the capsule look (so the rack looks right in
	-- edit mode); in a running game they only mark spots, the real rod items stand there instead

	t.test("hideRackSpot hides the spot and removes its capsule look and old prompt", function()
		local spot = Instance.new("Part")
		spot.Transparency = 0
		local look = Instance.new("Model")
		look.Name = "Look"
		local body = Instance.new("Part")
		body.Parent = look
		look.Parent = spot
		local prompt = Instance.new("ProximityPrompt")
		prompt.Parent = spot
		ReactorServer.hideRackSpot(spot)
		expect.equal(spot.Transparency, 1)
		expect.falsy(spot.CanCollide)
		expect.falsy(spot.CanQuery)
		expect.equal(spot:FindFirstChild("Look"), nil)
		expect.equal(spot:FindFirstChildOfClass("ProximityPrompt"), nil)
		spot:Destroy()
	end)

	t.test("hideRackSpot on a plain spot (no look, no prompt) just hides it", function()
		local spot = Instance.new("Part")
		ReactorServer.hideRackSpot(spot)
		expect.equal(spot.Transparency, 1)
		expect.equal(#spot:GetChildren(), 0)
		spot:Destroy()
	end)

	-- the real map: the rack hangs on the engine room's north wall, the six sections pass through it

	t.test("in a running game the rack sections show nothing themselves", function()
		for _, spot in ReactorServer.getRackRods(workspace.Ship.Rooms.EngineRoom.Props) do
			expect.equal(spot.Transparency, 1)
			expect.equal(spot:FindFirstChild("Look"), nil)
		end
	end)

	t.test("no loose fuel capsule model is left in the Workspace", function()
		expect.equal(workspace:FindFirstChild("FuelCapsule"), nil)
	end)

	t.test("FuelRodRack hangs on the north wall of the engine room, off the floor", function()
		local hall = workspace.Ship.Rooms.EngineRoom
		local rack = hall.Props.FuelRodRack
		local floor = hall.LowerFloor
		local wall = workspace.Ship.Walls.EngineRoom_N
		local floorTop = floor.Position.Y + floor.Size.Y / 2
		expect.truthy(rack.Position.Y - rack.Size.Y / 2 > floorTop + 2) -- not on the floor
		-- the wall's south face (the wall may be turned): its half thickness along world Z
		local r = wall.CFrame
		local halfZ = (math.abs(r.RightVector.Z) * wall.Size.X + math.abs(r.UpVector.Z) * wall.Size.Y + math.abs(r.LookVector.Z) * wall.Size.Z) / 2
		local wallFace = wall.Position.Z + halfZ
		expect.near(rack.Position.Z - rack.Size.Z / 2, wallFace, 0.05) -- its back on the wall
		expect.truthy(rack.Anchored)
	end)

	t.test("every rack section stands upright through the rack", function()
		local props = workspace.Ship.Rooms.EngineRoom.Props
		local rack = props.FuelRodRack
		local spots = ReactorServer.getRackRods(props)
		expect.equal(#spots, 6)
		local rackBottom = rack.Position.Y - rack.Size.Y / 2
		for _, spot in spots do
			expect.near(math.abs(spot.CFrame.RightVector.Y), 1, 1e-3) -- length (X) vertical
			local half = spot.Size.X / 2
			expect.truthy(spot.Position.Y - half < rackBottom and spot.Position.Y + half > rackBottom)
			expect.truthy(math.abs(spot.Position.X - rack.Position.X) < rack.Size.X / 2)
			expect.truthy(math.abs(spot.Position.Z - rack.Position.Z) < rack.Size.Z / 2)
		end
	end)

	-- slotRodColor: the rod glows in its fuel's color; spent rods are dark

	t.test("slotRodColor by fuel type, spent rods dark", function()
		local u235 = ReactorServer.slotRodColor({ Fuel = 50 })
		local pu = ReactorServer.slotRodColor({ Fuel = 50, FuelType = "Pu239" })
		local spent = ReactorServer.slotRodColor({ Fuel = 0, FuelType = "Pu239" })
		expect.truthy(u235 ~= pu)
		expect.truthy(spent ~= pu and spent ~= u235)
	end)
	-- the reactor panel on the ledge: short status on its small screen, E opens the terminal window

	t.test("terminalScreen shows fuel and radiation, colored by level", function()
		local DashboardServer = require(game:GetService("ServerScriptService").Server.DashboardServer)
		local text = ReactorServer.terminalScreen({ Fuel = 64.4, Radiation = 0.3 } :: any)
		expect.truthy(text:find("FUEL", 1, true) ~= nil)
		expect.truthy(text:find("64%", 1, true) ~= nil)
		expect.truthy(text:find("RAD", 1, true) ~= nil)
		expect.truthy(text:find("0.30", 1, true) ~= nil)
		expect.truthy(text:find(DashboardServer.COLORS.Normal, 1, true) ~= nil)
		local low = ReactorServer.terminalScreen({ Fuel = 5, Radiation = 0.3 } :: any)
		expect.truthy(low:find(DashboardServer.COLORS.Danger, 1, true) ~= nil)
	end)

	t.test("terminalScreen with missing readings shows --", function()
		local text = ReactorServer.terminalScreen({} :: any)
		expect.truthy(text:find("--", 1, true) ~= nil)
	end)

	t.test("makeTerminalPrompt: Reactor Panel / Open, no hold, in reach of the balcony", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local part = Instance.new("Part")
		local prompt = ReactorServer.makeTerminalPrompt(part)
		expect.equal(prompt.Parent, part)
		expect.equal(prompt.ObjectText, "Engine Panel")
		expect.equal(prompt.ActionText, "Open")
		expect.equal(prompt.HoldDuration, 0)
		expect.equal(prompt.MaxActivationDistance, Config.ReactorSim.TerminalUseRange)
		expect.equal(ReactorServer.makeTerminalPrompt(part), prompt) -- reused
		part:Destroy()
	end)

	t.test("terminalLabel draws on the panel's small Screen part", function()
		local panel = Instance.new("Part")
		local screen = Instance.new("Part")
		screen.Name = "Screen"
		screen.Parent = panel
		local label = ReactorServer.terminalLabel(panel)
		expect.truthy(label ~= nil)
		expect.equal(((label :: TextLabel).Parent :: Instance).Parent, screen)
		expect.truthy((label :: TextLabel).RichText)
		expect.equal(ReactorServer.terminalLabel(panel), label)
		expect.equal(ReactorServer.terminalLabel(nil), nil)
		panel:Destroy()
	end)

	t.test("the reactor panel on the ledge is small and carries a Screen part", function()
		local panel = workspace.Ship.EngineCore:FindFirstChild("ReactorTerminal")
		expect.truthy(panel ~= nil and panel:IsA("BasePart"))
		local screen = panel:FindFirstChild("Screen")
		expect.truthy(screen ~= nil and screen:IsA("BasePart"))
		expect.truthy(panel.Size.X <= 6.01)
	end)
end
