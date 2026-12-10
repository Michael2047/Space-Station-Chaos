-- Tests for ReplicatedStorage.Shared.Lockers: personal lockers in the living quarters.
return function(t)
	local Lockers = require(game:GetService("ReplicatedStorage").Shared.Lockers)
	local expect = t.expect

	local KINDS = {
		FuelRod = { Label = "Fuel rod" },
		Banana = { Label = "Banana" },
		WoodenContainer = { Label = "Wooden container", Capacity = 6 },
	}

	-- assign / lockerOf / ownerOf: every player gets their own locker

	t.test("assign gives the lowest free locker", function()
		local s = Lockers.newState(3, 8)
		expect.equal(Lockers.assign(s, 101), 1)
		expect.equal(Lockers.assign(s, 102), 2)
		expect.equal(Lockers.ownerOf(s, 1), 101)
		expect.equal(Lockers.lockerOf(s, 102), 2)
	end)

	t.test("assign twice keeps the same locker", function()
		local s = Lockers.newState(3, 8)
		Lockers.assign(s, 101)
		expect.equal(Lockers.assign(s, 101), 1)
		expect.equal(Lockers.assign(s, 102), 2)
	end)

	t.test("assign is nil when every locker is taken", function()
		local s = Lockers.newState(2, 8)
		Lockers.assign(s, 1)
		Lockers.assign(s, 2)
		expect.equal(Lockers.assign(s, 3), nil)
		expect.equal(Lockers.lockerOf(s, 3), nil)
	end)

	t.test("a freed locker goes to the next player", function()
		local s = Lockers.newState(2, 8)
		Lockers.assign(s, 1)
		Lockers.assign(s, 2)
		Lockers.unassign(s, 1)
		expect.equal(Lockers.ownerOf(s, 1), nil)
		expect.equal(Lockers.assign(s, 3), 1)
	end)

	t.test("ownerOf a bad index is nil", function()
		local s = Lockers.newState(2, 8)
		expect.equal(Lockers.ownerOf(s, 0), nil)
		expect.equal(Lockers.ownerOf(s, 5), nil)
		expect.equal(Lockers.ownerOf(s, "1" :: any), nil)
	end)

	-- store / take: 8 slots per locker

	t.test("store puts items in the first free slot", function()
		local s = Lockers.newState(1, 3)
		expect.equal(Lockers.store(s, 1, "a"), 1)
		expect.equal(Lockers.store(s, 1, "b"), 2)
		expect.equal(Lockers.take(s, 1, 1), "a")
		expect.equal(Lockers.store(s, 1, "c"), 1) -- the freed slot is used again
	end)

	t.test("store refuses a full locker", function()
		local s = Lockers.newState(1, 2)
		Lockers.store(s, 1, "a")
		Lockers.store(s, 1, "b")
		expect.truthy(Lockers.isFull(s, 1))
		expect.equal(Lockers.store(s, 1, "c"), nil)
	end)

	t.test("store refuses a bad locker or nothing", function()
		local s = Lockers.newState(1, 2)
		expect.equal(Lockers.store(s, 2, "a"), nil)
		expect.equal(Lockers.store(s, 1, nil), nil)
		expect.falsy(Lockers.isFull(s, 1))
	end)

	t.test("take empties the slot and returns the item once", function()
		local s = Lockers.newState(1, 8)
		Lockers.store(s, 1, "a")
		expect.equal(Lockers.take(s, 1, 1), "a")
		expect.equal(Lockers.take(s, 1, 1), nil)
	end)

	t.test("take refuses bad slots and lockers", function()
		local s = Lockers.newState(1, 8)
		Lockers.store(s, 1, "a")
		expect.equal(Lockers.take(s, 1, 0), nil)
		expect.equal(Lockers.take(s, 1, 9), nil)
		expect.equal(Lockers.take(s, 1, 1.5), nil)
		expect.equal(Lockers.take(s, 2, 1), nil)
		expect.equal(Lockers.take(s, 1, "1" :: any), nil)
		expect.equal(Lockers.take(s, 1, 1), "a")
	end)

	t.test("slotsOf lists the slots and is a copy", function()
		local s = Lockers.newState(1, 8)
		Lockers.store(s, 1, "a")
		Lockers.store(s, 1, "b")
		Lockers.take(s, 1, 1)
		local slots = Lockers.slotsOf(s, 1)
		expect.equal(slots[1], nil)
		expect.equal(slots[2], "b")
		slots[3] = "hack"
		expect.equal(Lockers.slotsOf(s, 1)[3], nil)
		expect.equal(next(Lockers.slotsOf(s, 7)), nil)
	end)

	-- unassign / clearAll: leaving drops the items, a new round empties the lockers

	t.test("unassign returns the locker and its items in slot order and empties it", function()
		local s = Lockers.newState(2, 8)
		Lockers.assign(s, 101)
		Lockers.store(s, 1, "a")
		Lockers.store(s, 1, "b")
		Lockers.store(s, 1, "c")
		Lockers.take(s, 1, 2)
		local index, items = Lockers.unassign(s, 101)
		expect.equal(index, 1)
		expect.deepEqual(items, { "a", "c" })
		expect.equal(next(Lockers.slotsOf(s, 1)), nil)
	end)

	t.test("unassign of a player without a locker does nothing", function()
		local s = Lockers.newState(2, 8)
		local index, items = Lockers.unassign(s, 5)
		expect.equal(index, nil)
		expect.equal(#items, 0)
	end)

	t.test("clearAll empties every locker and keeps the owners", function()
		local s = Lockers.newState(2, 8)
		Lockers.assign(s, 101)
		Lockers.assign(s, 102)
		Lockers.store(s, 1, "a")
		Lockers.store(s, 2, "b")
		local items = Lockers.clearAll(s)
		expect.equal(#items, 2)
		expect.equal(next(Lockers.slotsOf(s, 1)), nil)
		expect.equal(next(Lockers.slotsOf(s, 2)), nil)
		expect.equal(Lockers.ownerOf(s, 2), 102)
	end)

	-- canStoreKind: any item except containers (boxes)

	t.test("canStoreKind refuses heavy items (sealed waste boxes)", function()
		local kinds = { SealedWoodenContainer = { Label = "Sealed waste box", Heavy = true }, Banana = { Heavy = false } }
		expect.falsy(Lockers.canStoreKind("SealedWoodenContainer", kinds))
		expect.truthy(Lockers.canStoreKind("Banana", kinds))
	end)

	t.test("canStoreKind for items, not containers or unknown kinds", function()
		expect.truthy(Lockers.canStoreKind("FuelRod", KINDS))
		expect.truthy(Lockers.canStoreKind("Banana", KINDS))
		expect.falsy(Lockers.canStoreKind("WoodenContainer", KINDS))
		expect.falsy(Lockers.canStoreKind("Rock", KINDS))
		expect.falsy(Lockers.canStoreKind(nil, KINDS))
	end)

	-- broughtByOwner: only the owner's carried (or just dropped) items go in

	t.test("broughtByOwner while the owner carries it", function()
		expect.truthy(Lockers.broughtByOwner(101, 101, nil))
	end)

	t.test("broughtByOwner when the owner dropped it there", function()
		expect.truthy(Lockers.broughtByOwner(101, nil, 101))
	end)

	t.test("broughtByOwner is false for someone else's item or a free locker", function()
		expect.falsy(Lockers.broughtByOwner(101, 202, 101)) -- someone else carries it now
		expect.falsy(Lockers.broughtByOwner(101, nil, 202))
		expect.falsy(Lockers.broughtByOwner(101, nil, nil)) -- lying around, nobody brought it
		expect.falsy(Lockers.broughtByOwner(nil, 101, 101)) -- the locker has no owner
	end)

	-- shouldStore: the owner brought a storable item, and it is not one just taken out
	-- (you take items out facing the locker; it must not jump straight back in)

	t.test("shouldStore an item the owner brings", function()
		expect.truthy(Lockers.shouldStore(101, 101, nil, "Banana", KINDS, false))
	end)

	t.test("shouldStore is false for an item just taken out of the locker", function()
		expect.falsy(Lockers.shouldStore(101, 101, nil, "Banana", KINDS, true))
	end)

	t.test("shouldStore is false for containers or someone else's item", function()
		expect.falsy(Lockers.shouldStore(101, 101, nil, "WoodenContainer", KINDS, false))
		expect.falsy(Lockers.shouldStore(101, 202, nil, "Banana", KINDS, false))
	end)

	-- texts

	t.test("signText shows the owner's name, nothing on a free locker", function()
		expect.equal(Lockers.signText("Alice"), "Alice")
		expect.equal(Lockers.signText(nil), "")
	end)

	t.test("slotText shows the item or Empty", function()
		expect.equal(Lockers.slotText("Banana"), "Banana")
		expect.equal(Lockers.slotText(nil), "Empty")
	end)
end
