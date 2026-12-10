-- Tests for ReplicatedStorage.Shared.Kitchen: coffee, vending machine, microwave, fridge, spoilage
-- and what spoiled food does.
return function(t)
	local Kitchen = require(game:GetService("ReplicatedStorage").Shared.Kitchen)
	local expect = t.expect

	local CFG = {
		UseRange = 6,
		Coffee = { Price = 10, BrewSeconds = 5 },
		Vending = {
			Snacks = {
				{ Id = "Chips", Item = "Chips", Name = "Chips", Price = 15 },
				{ Id = "ChocolateBar", Item = "ChocolateBar", Name = "Chocolate bar", Price = 15 },
			},
		},
		Microwave = { HeatSeconds = 5, Heats = { ReadyMeal = true }, WarmMultiplier = 2 },
		Fridge = { Slots = 8, StoreRange = 1.5, SpoilSlowdown = 4, Accepts = { Banana = true, ReadyMeal = true } },
		Spoil = { FreshSeconds = 420, Perishable = { Banana = true, Juice = true, ReadyMeal = true } },
		Gas = { Chance = 0.5, Radius = 6, DamagePerSecond = 3, Seconds = 8 },
		Puddle = { Radius = 2.5, Height = 4, DamagePerSecond = 5, CleanSeconds = 3 },
	}

	-- spoilage

	t.test("isPerishable only for food that spoils", function()
		expect.truthy(Kitchen.isPerishable("Banana", CFG))
		expect.truthy(Kitchen.isPerishable("ReadyMeal", CFG))
		expect.falsy(Kitchen.isPerishable("Chips", CFG)) -- packaged snacks keep
		expect.falsy(Kitchen.isPerishable(nil, CFG))
	end)

	t.test("spoilStep counts down the fresh time", function()
		expect.near(Kitchen.spoilStep(420, 10, false, CFG), 410)
	end)

	-- In the fridge food spoils SpoilSlowdown times slower.
	t.test("spoilStep is slower in the fridge", function()
		expect.near(Kitchen.spoilStep(420, 10, true, CFG), 417.5)
	end)

	t.test("spoilStep never goes below 0", function()
		expect.equal(Kitchen.spoilStep(3, 10, false, CFG), 0)
		expect.equal(Kitchen.spoilStep(0, 10, false, CFG), 0)
	end)

	t.test("spoilStep ignores broken time", function()
		expect.equal(Kitchen.spoilStep(100, -5, false, CFG), 100)
		expect.equal(Kitchen.spoilStep(100, 0 / 0, false, CFG), 100)
		expect.equal(Kitchen.spoilStep(100, math.huge, false, CFG), 100)
	end)

	-- An item without a fresh time yet (or a broken one) starts fresh.
	t.test("spoilStep treats a missing fresh time as fresh", function()
		expect.near(Kitchen.spoilStep(nil, 20, false, CFG), 400)
		expect.near(Kitchen.spoilStep("x", 20, false, CFG), 400)
	end)

	t.test("isSpoiled when the fresh time is used up", function()
		expect.truthy(Kitchen.isSpoiled(0))
		expect.falsy(Kitchen.isSpoiled(0.1))
		expect.falsy(Kitchen.isSpoiled(nil))
	end)

	t.test("freshPercent of the fresh time, rounded and clamped", function()
		expect.equal(Kitchen.freshPercent(420, CFG), 100)
		expect.equal(Kitchen.freshPercent(210, CFG), 50)
		expect.equal(Kitchen.freshPercent(0, CFG), 0)
		expect.equal(Kitchen.freshPercent(900, CFG), 100)
		expect.equal(Kitchen.freshPercent(nil, CFG), 100)
	end)

	-- labels

	t.test("foodLabel of fresh food is just its name", function()
		expect.equal(Kitchen.foodLabel("Banana", { Perishable = true, FreshLeft = 420 }, CFG), "Banana")
		expect.equal(Kitchen.foodLabel("Chips", {}, CFG), "Chips")
	end)

	t.test("foodLabel shows how fresh perishable food is", function()
		expect.equal(Kitchen.foodLabel("Banana", { Perishable = true, FreshLeft = 210 }, CFG), "Banana (fresh 50%)")
	end)

	t.test("foodLabel of spoiled food", function()
		expect.equal(Kitchen.foodLabel("Banana", { Perishable = true, FreshLeft = 0, Spoiled = true }, CFG), "Spoiled Banana")
	end)

	t.test("foodLabel of warm food", function()
		expect.equal(Kitchen.foodLabel("Ready meal", { Perishable = true, FreshLeft = 420, Warm = true }, CFG), "Warm Ready meal")
		expect.equal(
			Kitchen.foodLabel("Ready meal", { Perishable = true, FreshLeft = 210, Warm = true }, CFG),
			"Warm Ready meal (fresh 50%)"
		)
	end)

	-- Spoiled wins over warm: heating does not save spoiled food.
	t.test("foodLabel of spoiled warm food says spoiled", function()
		expect.equal(Kitchen.foodLabel("Ready meal", { Spoiled = true, Warm = true }, CFG), "Spoiled Ready meal")
	end)

	-- eating

	t.test("healMultiplier: normal 1, warm WarmMultiplier, spoiled 0", function()
		expect.equal(Kitchen.healMultiplier(false, false, CFG), 1)
		expect.equal(Kitchen.healMultiplier(false, true, CFG), 2)
		expect.equal(Kitchen.healMultiplier(true, false, CFG), 0)
		expect.equal(Kitchen.healMultiplier(true, true, CFG), 0)
	end)

	t.test("pickHazard is gas below Chance, a puddle from it", function()
		expect.equal(Kitchen.pickHazard(0, CFG), "Gas")
		expect.equal(Kitchen.pickHazard(0.49, CFG), "Gas")
		expect.equal(Kitchen.pickHazard(0.5, CFG), "Puddle")
		expect.equal(Kitchen.pickHazard(0.99, CFG), "Puddle")
	end)

	t.test("pickHazard of a broken roll is a puddle", function()
		expect.equal(Kitchen.pickHazard(nil, CFG), "Puddle")
		expect.equal(Kitchen.pickHazard(0 / 0, CFG), "Puddle")
	end)

	t.test("inGas within the radius of the cloud", function()
		expect.truthy(Kitchen.inGas(Vector3.new(0, 3, 0), Vector3.new(4, 3, 0), CFG))
		expect.truthy(Kitchen.inGas(Vector3.new(0, 3, 0), Vector3.new(6, 3, 0), CFG))
		expect.falsy(Kitchen.inGas(Vector3.new(0, 3, 0), Vector3.new(6.1, 3, 0), CFG))
	end)

	t.test("inPuddle when standing on it", function()
		expect.truthy(Kitchen.inPuddle(Vector3.new(0, 1, 0), Vector3.new(1, 4, 1), CFG))
		expect.falsy(Kitchen.inPuddle(Vector3.new(0, 1, 0), Vector3.new(3, 4, 0), CFG)) -- beside it
		expect.falsy(Kitchen.inPuddle(Vector3.new(0, 1, 0), Vector3.new(0, 6, 0), CFG)) -- above it (a floor up)
		expect.falsy(Kitchen.inPuddle(Vector3.new(0, 1, 0), Vector3.new(0, 0, 0), CFG)) -- below it
	end)

	t.test("damage is per second times the time, 0 for broken time", function()
		expect.near(Kitchen.damage(3, 0.5), 1.5)
		expect.equal(Kitchen.damage(3, -1), 0)
		expect.equal(Kitchen.damage(3, 0 / 0), 0)
	end)

	-- coffee machine

	t.test("canBrew Ok with money and power", function()
		expect.equal(Kitchen.canBrew(10, false, false, CFG), "Ok")
	end)

	t.test("canBrew refuses during a blackout, while brewing and without money", function()
		expect.equal(Kitchen.canBrew(100, true, false, CFG), "Blackout")
		expect.equal(Kitchen.canBrew(100, false, true, CFG), "Busy")
		expect.equal(Kitchen.canBrew(9, false, false, CFG), "NoMoney")
		expect.equal(Kitchen.canBrew(nil, false, false, CFG), "NoMoney")
	end)

	-- vending machine

	t.test("findSnack by id", function()
		expect.equal(Kitchen.findSnack("Chips", CFG).Item, "Chips")
		expect.equal(Kitchen.findSnack("Banana", CFG), nil)
		expect.equal(Kitchen.findSnack(5, CFG), nil)
	end)

	t.test("canBuySnack Ok with money and power", function()
		expect.equal(Kitchen.canBuySnack("Chips", 15, false, CFG), "Ok")
	end)

	-- The id comes from the client: anything unknown is refused.
	t.test("canBuySnack refuses unknown snacks, a blackout and too little money", function()
		expect.equal(Kitchen.canBuySnack("Gold", 100, false, CFG), "Unknown")
		expect.equal(Kitchen.canBuySnack(nil, 100, false, CFG), "Unknown")
		expect.equal(Kitchen.canBuySnack("Chips", 100, true, CFG), "Blackout")
		expect.equal(Kitchen.canBuySnack("Chips", 14, false, CFG), "NoMoney")
	end)

	t.test("snackButtonText shows the name and price", function()
		expect.equal(Kitchen.snackButtonText(CFG.Vending.Snacks[2]), "Chocolate bar  -  15 PM")
	end)

	-- microwave

	t.test("canHeat Ok for a fresh cold meal with power", function()
		expect.equal(Kitchen.canHeat("ReadyMeal", false, false, false, false, CFG), "Ok")
	end)

	t.test("canHeat refuses empty hands and food that does not heat", function()
		expect.equal(Kitchen.canHeat(nil, false, false, false, false, CFG), "NothingToHeat")
		expect.equal(Kitchen.canHeat("Banana", false, false, false, false, CFG), "CantHeat")
	end)

	t.test("canHeat refuses spoiled and already warm food", function()
		expect.equal(Kitchen.canHeat("ReadyMeal", true, false, false, false, CFG), "Spoiled")
		expect.equal(Kitchen.canHeat("ReadyMeal", false, true, false, false, CFG), "AlreadyWarm")
	end)

	t.test("canHeat refuses during a blackout and while heating", function()
		expect.equal(Kitchen.canHeat("ReadyMeal", false, false, true, false, CFG), "Blackout")
		expect.equal(Kitchen.canHeat("ReadyMeal", false, false, false, true, CFG), "Busy")
	end)

	t.test("decisionText explains every refusal and is empty for Ok", function()
		expect.equal(Kitchen.decisionText("Ok"), "")
		for _, decision in { "Blackout", "Busy", "NoMoney", "Unknown", "NothingToHeat", "CantHeat", "Spoiled", "AlreadyWarm" } do
			expect.truthy(#Kitchen.decisionText(decision) > 0)
		end
	end)

	-- fridge

	t.test("shouldStoreInFridge for food someone carries or dropped", function()
		expect.truthy(Kitchen.shouldStoreInFridge("Banana", true, nil, false, CFG))
		expect.truthy(Kitchen.shouldStoreInFridge("Banana", false, 123, false, CFG))
	end)

	t.test("shouldStoreInFridge refuses other items and food nobody brought", function()
		expect.falsy(Kitchen.shouldStoreInFridge("FuelRod", true, nil, false, CFG))
		expect.falsy(Kitchen.shouldStoreInFridge("Banana", false, nil, false, CFG))
	end)

	-- Food just taken out is not stored again until it is carried away.
	t.test("shouldStoreInFridge refuses food just taken out", function()
		expect.falsy(Kitchen.shouldStoreInFridge("Banana", true, nil, true, CFG))
	end)

	-- Food just taken out floats in front of the player (into the fridge) and lands in their hands
	-- at chest height: only farther than UseRange does it count as carried away.
	t.test("carriedAway only beyond the use range of the fridge", function()
		expect.falsy(Kitchen.carriedAway(1, CFG))
		expect.falsy(Kitchen.carriedAway(2.5, CFG))
		expect.falsy(Kitchen.carriedAway(6, CFG))
		expect.truthy(Kitchen.carriedAway(6.1, CFG))
	end)

	t.test("freeSlot is the lowest empty slot, nil when full", function()
		expect.equal(Kitchen.freeSlot({}, 3), 1)
		expect.equal(Kitchen.freeSlot({ "a", nil, "c" }, 3), 2)
		expect.equal(Kitchen.freeSlot({ "a", "b", "c" }, 3), nil)
	end)

	t.test("takeSlot empties the slot and returns its item", function()
		local slots = { "a", "b" }
		expect.equal(Kitchen.takeSlot(slots, 2, 8), "b")
		expect.equal(slots[2], nil)
		expect.equal(Kitchen.takeSlot(slots, 2, 8), nil)
	end)

	-- The slot comes from the client.
	t.test("takeSlot ignores bad slots", function()
		local slots = { "a" }
		expect.equal(Kitchen.takeSlot(slots, 0, 8), nil)
		expect.equal(Kitchen.takeSlot(slots, 9, 8), nil)
		expect.equal(Kitchen.takeSlot(slots, 1.5, 8), nil)
		expect.equal(Kitchen.takeSlot(slots, "1", 8), nil)
		expect.equal(slots[1], "a")
	end)
end
