-- Tests for ReplicatedStorage.Shared.Waste: sorting, sealing, the conveyor belt and selling.
return function(t)
	local Waste = require(game:GetService("ReplicatedStorage").Shared.Waste)
	local expect = t.expect

	local ITEMS = { CleanSuitBelow = 1 }
	local CFG = {
		OrdinaryItemPrice = 5,
		ToxicItemPrice = 20,
		Boxes = {
			WoodenContainer = { Sealed = "SealedWoodenContainer", Holds = "Ordinary" },
			ContaminationContainer = { Sealed = "SealedContaminationContainer", Holds = "Toxic" },
		},
	}

	-- isToxic: fuel rods (spent or not) and dirty suits; everything else is ordinary trash

	t.test("isToxic for fuel rods and dirty suits", function()
		expect.truthy(Waste.isToxic("FuelRod", nil, ITEMS))
		expect.truthy(Waste.isToxic("HazmatSuit", 40, ITEMS))
		expect.truthy(Waste.isToxic("HazmatSuit", 1, ITEMS)) -- 1 % is already dirty
	end)

	t.test("isToxic is false for clean suits and ordinary trash", function()
		expect.falsy(Waste.isToxic("HazmatSuit", 0, ITEMS))
		expect.falsy(Waste.isToxic("HazmatSuit", 0.5, ITEMS))
		expect.falsy(Waste.isToxic("HazmatSuit", nil, ITEMS))
		expect.falsy(Waste.isToxic("BananaPeel", nil, ITEMS))
		expect.falsy(Waste.isToxic("FireExtinguisher", nil, ITEMS))
		expect.falsy(Waste.isToxic(nil, nil, ITEMS))
	end)

	-- boxValue: a correctly sorted box pays per item; a wrong or empty one is worth 0

	local function peel()
		return { Kind = "BananaPeel" }
	end
	local function rod()
		return { Kind = "FuelRod" }
	end

	t.test("boxValue of a wooden box with ordinary trash", function()
		expect.equal(Waste.boxValue("WoodenContainer", { peel(), peel(), { Kind = "Juice" } }, CFG, ITEMS), 15)
	end)

	t.test("boxValue of a contamination container with toxic waste", function()
		local contents = { rod(), { Kind = "HazmatSuit", Radiation = 60 } }
		expect.equal(Waste.boxValue("ContaminationContainer", contents, CFG, ITEMS), 40)
	end)

	t.test("boxValue is 0 for toxic waste in a wooden box", function()
		expect.equal(Waste.boxValue("WoodenContainer", { peel(), rod() }, CFG, ITEMS), 0)
	end)

	t.test("boxValue is 0 for ordinary trash in a contamination container", function()
		expect.equal(Waste.boxValue("ContaminationContainer", { rod(), peel() }, CFG, ITEMS), 0)
	end)

	-- Poop can be made for free on any toilet: a box with it inside is worth nothing.
	t.test("boxValue is 0 when anything in the box is Worthless", function()
		local items = { CleanSuitBelow = 1, Kinds = { Poop = { Worthless = true }, BananaPeel = {} } }
		expect.equal(Waste.boxValue("WoodenContainer", { peel(), { Kind = "Poop" } }, CFG, items), 0)
		expect.equal(Waste.boxValue("WoodenContainer", { { Kind = "Poop" } }, CFG, items), 0)
		expect.equal(Waste.boxValue("WoodenContainer", { peel(), peel() }, CFG, items), 10) -- others still pay
	end)

	t.test("boxValue is 0 for an empty box or an unknown box", function()
		expect.equal(Waste.boxValue("WoodenContainer", {}, CFG, ITEMS), 0)
		expect.equal(Waste.boxValue("Crate", { peel() }, CFG, ITEMS), 0)
	end)

	-- sealedKind / isSealed

	t.test("sealedKind gives the sealed version of each box", function()
		expect.equal(Waste.sealedKind("WoodenContainer", CFG), "SealedWoodenContainer")
		expect.equal(Waste.sealedKind("ContaminationContainer", CFG), "SealedContaminationContainer")
	end)

	t.test("sealedKind is nil for anything that is not a box (it passes through unchanged)", function()
		expect.equal(Waste.sealedKind("BananaPeel", CFG), nil)
		expect.equal(Waste.sealedKind("SealedWoodenContainer", CFG), nil) -- already sealed
		expect.equal(Waste.sealedKind(nil, CFG), nil)
	end)

	t.test("isSealed only for sealed boxes", function()
		expect.truthy(Waste.isSealed("SealedWoodenContainer", CFG))
		expect.truthy(Waste.isSealed("SealedContaminationContainer", CFG))
		expect.falsy(Waste.isSealed("WoodenContainer", CFG))
		expect.falsy(Waste.isSealed(nil, CFG))
	end)

	-- isAbove: on the belt top (or the sale pad): inside its footprint, up to `height` above it

	local BELT = CFrame.new(0, 3.7, 0)
	local BELT_SIZE = Vector3.new(20, 0.6, 8)

	t.test("isAbove inside the footprint, just above the top", function()
		expect.truthy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(5, 5, 2), 5))
		expect.truthy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(-9.9, 4.1, -3.9), 5))
	end)

	t.test("isAbove is false beside, below or too high above", function()
		expect.falsy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(11, 5, 0), 5))
		expect.falsy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(0, 5, 4.5), 5))
		expect.falsy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(0, 2, 0), 5))
		expect.falsy(Waste.isAbove(BELT, BELT_SIZE, Vector3.new(0, 10, 0), 5))
	end)

	-- isInside: in the packaging machine's seal zone (a box)

	t.test("isInside for points inside, on the edge and outside the box", function()
		local cf, size = CFrame.new(2, 5, -88), Vector3.new(5, 3.5, 8)
		expect.truthy(Waste.isInside(cf, size, Vector3.new(2, 5, -88)))
		expect.truthy(Waste.isInside(cf, size, Vector3.new(4.5, 6.75, -84))) -- the edge counts
		expect.falsy(Waste.isInside(cf, size, Vector3.new(5, 5, -88)))
		expect.falsy(Waste.isInside(cf, size, Vector3.new(2, 7, -88)))
	end)

	-- leverText: the lever is an on/off switch

	t.test("leverText says what pulling the lever does", function()
		expect.equal(Waste.leverText(false), "Start conveyor")
		expect.equal(Waste.leverText(true), "Stop conveyor")
	end)

	-- beltVelocity: a running belt carries whatever lies on it (items and players) by physics

	t.test("beltVelocity moves along the belt's direction at the belt speed while on", function()
		local v = Waste.beltVelocity(true, Vector3.new(2, 0, 0), 6)
		expect.near(v.X, 6)
		expect.near(v.Y, 0)
		expect.near(v.Z, 0)
	end)

	t.test("beltVelocity is zero while off or without a direction", function()
		expect.near(Waste.beltVelocity(false, Vector3.new(1, 0, 0), 6).Magnitude, 0)
		expect.near(Waste.beltVelocity(true, Vector3.zero, 6).Magnitude, 0)
	end)

	-- shouldHurt: the packaging machine hurts a player once each time they ride into it

	t.test("shouldHurt only on entering the machine", function()
		expect.truthy(Waste.shouldHurt(false, true))
		expect.falsy(Waste.shouldHurt(true, true)) -- still inside: no second hit
		expect.falsy(Waste.shouldHurt(true, false))
		expect.falsy(Waste.shouldHurt(false, false))
	end)

	-- sellText: what everybody reads when a sealed box is sold

	t.test("sellText names the box and the price", function()
		expect.equal(Waste.sellText("Sealed waste crate", 30), "Jettisoned Sealed waste crate for 30")
	end)

	t.test("sellText explains a worthless box", function()
		expect.equal(Waste.sellText("Sealed waste box", 0), "Sealed waste box was worth nothing: wrong or no waste inside")
	end)

	-- the mop's parts: a contaminated item (a mop or its cloth that wiped a toxic puddle) is toxic

	t.test("isToxic for any contaminated item, ordinary when clean", function()
		expect.truthy(Waste.isToxic("MopCloth", nil, ITEMS, true))
		expect.truthy(Waste.isToxic("Mop", nil, ITEMS, true))
		expect.falsy(Waste.isToxic("MopCloth", nil, ITEMS, false))
		expect.falsy(Waste.isToxic("MopCloth", nil, ITEMS, nil))
		expect.falsy(Waste.isToxic("MopStick", nil, ITEMS))
	end)

	t.test("boxValue sorts the mop's stick and cloth", function()
		local stick = { Kind = "MopStick" }
		local cleanCloth = { Kind = "MopCloth" }
		local dirtyCloth = { Kind = "MopCloth", Contaminated = true }
		expect.equal(Waste.boxValue("WoodenContainer", { stick, cleanCloth }, CFG, ITEMS), 10)
		expect.equal(Waste.boxValue("ContaminationContainer", { dirtyCloth }, CFG, ITEMS), 20)
		expect.equal(Waste.boxValue("WoodenContainer", { stick, dirtyCloth }, CFG, ITEMS), 0)
		expect.equal(Waste.boxValue("ContaminationContainer", { stick }, CFG, ITEMS), 0)
		expect.equal(Waste.boxValue("ContaminationContainer", { cleanCloth }, CFG, ITEMS), 0)
	end)
end
