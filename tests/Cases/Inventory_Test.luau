-- Tests for ReplicatedStorage.Shared.Inventory: the 6 slots, picking up, selecting, dropping and
-- what the selected item does.
return function(t)
	local Inventory = require(game:GetService("ReplicatedStorage").Shared.Inventory)
	local expect = t.expect

	local KINDS = {
		Banana = { Label = "Banana", Inventory = true },
		Mop = { Label = "Mop", Inventory = true },
		FireExtinguisher = { Label = "Fire extinguisher", Inventory = true },
		Defibrillator = { Label = "Defibrillator", Inventory = true },
		FuelRod = { Label = "Fuel rod" },
	}
	local CFG = { Slots = 6, PickupRange = 8, DropDistance = 2.5, WallPadding = 1 }
	local CONSUMABLES = { Items = { Banana = { Action = "Eat" } } }

	-- isPickable: only kinds marked Inventory

	t.test("isPickable only for inventory kinds", function()
		expect.truthy(Inventory.isPickable("Banana", KINDS))
		expect.truthy(Inventory.isPickable("Mop", KINDS))
		expect.falsy(Inventory.isPickable("FuelRod", KINDS))
		expect.falsy(Inventory.isPickable("Nope", KINDS))
		expect.falsy(Inventory.isPickable(nil, KINDS))
		expect.falsy(Inventory.isPickable(5, KINDS))
	end)

	-- slots

	t.test("a new inventory is empty with nothing selected", function()
		local s = Inventory.newState(6)
		expect.equal(s.Size, 6)
		expect.equal(Inventory.count(s), 0)
		expect.equal(s.Selected, nil)
		expect.equal(Inventory.selectedItem(s), nil)
		expect.equal(Inventory.freeSlot(s), 1)
	end)

	t.test("add fills the first free slot", function()
		local s = Inventory.newState(6)
		expect.equal(Inventory.add(s, "a"), 1)
		expect.equal(Inventory.add(s, "b"), 2)
		Inventory.remove(s, 1)
		expect.equal(Inventory.add(s, "c"), 1) -- the gap first
		expect.equal(Inventory.count(s), 2)
	end)

	t.test("add refuses when all slots are full, or nil", function()
		local s = Inventory.newState(2)
		Inventory.add(s, "a")
		Inventory.add(s, "b")
		expect.equal(Inventory.freeSlot(s), nil)
		expect.equal(Inventory.add(s, "c"), nil)
		expect.equal(Inventory.count(s), 2)
		expect.equal(Inventory.add(s, nil), nil)
	end)

	t.test("the same item is never added twice", function()
		local s = Inventory.newState(6)
		expect.equal(Inventory.add(s, "a"), 1)
		expect.equal(Inventory.add(s, "a"), nil)
		expect.equal(Inventory.count(s), 1)
		expect.equal(Inventory.indexOf(s, "a"), 1)
		expect.equal(Inventory.indexOf(s, "zzz"), nil)
	end)

	t.test("remove takes the item out of a slot; empty or broken slots give nil", function()
		local s = Inventory.newState(6)
		Inventory.add(s, "a")
		expect.equal(Inventory.remove(s, 1), "a")
		expect.equal(Inventory.remove(s, 1), nil)
		expect.equal(Inventory.remove(s, 0), nil)
		expect.equal(Inventory.remove(s, 7), nil)
		expect.equal(Inventory.remove(s, "1"), nil)
	end)

	t.test("removeItem finds the item wherever it is", function()
		local s = Inventory.newState(6)
		Inventory.add(s, "a")
		Inventory.add(s, "b")
		expect.equal(Inventory.removeItem(s, "b"), 2)
		expect.equal(Inventory.removeItem(s, "b"), nil)
		expect.equal(Inventory.count(s), 1)
	end)

	t.test("clear empties every slot and the selection, returning the items", function()
		local s = Inventory.newState(6)
		Inventory.add(s, "a")
		Inventory.add(s, "b")
		Inventory.select(s, 2)
		local out = Inventory.clear(s)
		expect.equal(#out, 2)
		expect.equal(Inventory.count(s), 0)
		expect.equal(s.Selected, nil)
	end)

	-- select: pressing a number picks that slot, pressing it again puts the item away

	t.test("select picks a slot (even an empty one)", function()
		local s = Inventory.newState(6)
		Inventory.add(s, "a")
		expect.equal(Inventory.select(s, 1), 1)
		expect.equal(Inventory.selectedItem(s), "a")
		expect.equal(Inventory.select(s, 3), 3)
		expect.equal(Inventory.selectedItem(s), nil)
	end)

	t.test("select the same slot again deselects", function()
		local s = Inventory.newState(6)
		Inventory.select(s, 2)
		expect.equal(Inventory.select(s, 2), nil)
		expect.equal(s.Selected, nil)
	end)

	t.test("select ignores broken slot numbers", function()
		local s = Inventory.newState(6)
		Inventory.select(s, 4)
		expect.equal(Inventory.select(s, 0), 4)
		expect.equal(Inventory.select(s, 7), 4)
		expect.equal(Inventory.select(s, 1.5), 4)
		expect.equal(Inventory.select(s, "2"), 4)
		expect.equal(Inventory.select(s, 0 / 0), 4)
	end)

	t.test("select nil deselects", function()
		local s = Inventory.newState(6)
		Inventory.select(s, 4)
		expect.equal(Inventory.select(s, nil), nil)
	end)

	t.test("removing the selected item keeps the slot selected, now empty", function()
		local s = Inventory.newState(6)
		Inventory.add(s, "a")
		Inventory.select(s, 1)
		Inventory.remove(s, 1)
		expect.equal(s.Selected, 1)
		expect.equal(Inventory.selectedItem(s), nil)
	end)

	-- canPickUp: the server's check on E

	t.test("canPickUp a free inventory item in reach with room", function()
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, 3, false, CFG), "Ok")
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, 8, false, CFG), "Ok")
	end)

	t.test("canPickUp the item you carry yourself", function()
		expect.equal(Inventory.canPickUp("Mop", KINDS, 1, 1, 3, false, CFG), "Ok")
	end)

	t.test("canPickUp refuses other kinds, items others hold, far ones, a full inventory", function()
		expect.equal(Inventory.canPickUp("FuelRod", KINDS, nil, 1, 3, false, CFG), "NotPickable")
		expect.equal(Inventory.canPickUp(nil, KINDS, nil, 1, 3, false, CFG), "NotPickable")
		expect.equal(Inventory.canPickUp("Banana", KINDS, 2, 1, 3, false, CFG), "Taken")
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, 8.1, false, CFG), "TooFar")
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, nil, false, CFG), "TooFar")
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, 0 / 0, false, CFG), "TooFar")
		expect.equal(Inventory.canPickUp("Banana", KINDS, nil, 1, 3, true, CFG), "Full")
	end)

	-- keys 1-6

	t.test("slotForKey maps the number keys 1-6 (and the keypad)", function()
		expect.equal(Inventory.slotForKey(Enum.KeyCode.One), 1)
		expect.equal(Inventory.slotForKey(Enum.KeyCode.Six), 6)
		expect.equal(Inventory.slotForKey(Enum.KeyCode.KeypadThree), 3)
		expect.equal(Inventory.slotForKey(Enum.KeyCode.Seven), nil)
		expect.equal(Inventory.slotForKey(Enum.KeyCode.Q), nil)
		expect.equal(Inventory.slotForKey(nil), nil)
	end)

	-- what the selected item does

	t.test("useOf: food and medicine with F, tools with the right mouse button", function()
		expect.equal(Inventory.useOf("Banana", CONSUMABLES), "Consume")
		expect.equal(Inventory.useOf("FireExtinguisher", CONSUMABLES), "Spray")
		expect.equal(Inventory.useOf("Mop", CONSUMABLES), "Mop")
		expect.equal(Inventory.useOf("Defibrillator", CONSUMABLES), nil) -- hold E on a body
		expect.equal(Inventory.useOf(nil, CONSUMABLES), nil)
	end)

	t.test("hintText tells the keys for the selected item", function()
		expect.equal(Inventory.hintText("Banana", "Banana", CONSUMABLES), "Banana   [F] eat   [Q] drop")
		expect.equal(Inventory.hintText("FireExtinguisher", "Fire extinguisher 60%", CONSUMABLES), "Fire extinguisher 60%   [RMB] spray   [Q] drop")
		expect.equal(Inventory.hintText("Mop", "Mop 3/5", CONSUMABLES), "Mop 3/5   [RMB] mop a puddle   [Q] drop")
		expect.equal(Inventory.hintText("Defibrillator", "Defibrillator", CONSUMABLES), "Defibrillator   [E] on a body   [Q] drop")
		expect.equal(Inventory.hintText(nil, nil, CONSUMABLES), "")
	end)

	-- where a dropped item lands

	t.test("dropPosition is DropDistance in front of the player", function()
		local p = Inventory.dropPosition(Vector3.new(0, 3, 0), Vector3.new(0, 0, -1), nil, CFG)
		expect.near((p - Vector3.new(0, 3, -2.5)).Magnitude, 0)
	end)

	t.test("dropPosition stays flat when looking up or down", function()
		local p = Inventory.dropPosition(Vector3.new(0, 3, 0), Vector3.new(0, -1, -1), nil, CFG)
		expect.near(p.Y, 3)
		expect.near(p.Z, -2.5)
	end)

	t.test("dropPosition never lands behind a wall", function()
		local p = Inventory.dropPosition(Vector3.new(0, 3, 0), Vector3.new(0, 0, -1), Vector3.new(0, 3, -1.5), CFG)
		expect.near(p.Z, -0.5) -- the wall at 1.5 minus WallPadding
	end)

	t.test("dropPosition with no facing drops at the feet", function()
		local p = Inventory.dropPosition(Vector3.new(1, 3, 1), Vector3.new(0, 1, 0), nil, CFG)
		expect.near((p - Vector3.new(1, 3, 1)).Magnitude, 0)
	end)

	-- the slots shown to the client: player attributes

	t.test("slotAttribute names", function()
		expect.equal(Inventory.slotAttribute(1), "InvSlot1")
		expect.equal(Inventory.kindAttribute(6), "InvKind6")
	end)
end
