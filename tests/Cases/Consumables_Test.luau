-- Tests for ReplicatedStorage.Shared.Consumables: medicine, food, the banana peel and adrenaline.
return function(t)
	local Consumables = require(game:GetService("ReplicatedStorage").Shared.Consumables)
	local expect = t.expect

	local CFG = {
		Items = {
			Tablets = { Action = "Use", RadiationFactor = 0.5 },
			Bandage = { Action = "Use", HealFraction = 0.3 },
			Adrenaline = { Action = "Use", RemovesTired = true, SpeedBoost = 0.1, BoostSeconds = 60 },
			Banana = { Action = "Eat", Heal = 5, LeavesPeel = true },
			Juice = { Action = "Drink", Heal = 5 },
		},
		Peel = { TripRadius = 2, TripHeight = 4, TripSeconds = 2, Cooldown = 1 },
	}

	-- find / actionText

	t.test("find returns the definition of a consumable", function()
		expect.equal(Consumables.find("Juice", CFG).Heal, 5)
		expect.equal(Consumables.find("FuelRod", CFG), nil)
		expect.equal(Consumables.find(nil, CFG), nil)
	end)

	t.test("actionText is the word on the E prompt", function()
		expect.equal(Consumables.actionText("Banana", CFG), "Eat")
		expect.equal(Consumables.actionText("Juice", CFG), "Drink")
		expect.equal(Consumables.actionText("Tablets", CFG), "Use")
		expect.equal(Consumables.actionText("FuelRod", CFG), nil)
	end)

	-- healing

	t.test("healAmount: fixed HP or a share of max health", function()
		expect.equal(Consumables.healAmount(CFG.Items.Juice, 100), 5)
		expect.equal(Consumables.healAmount(CFG.Items.Bandage, 100), 30)
		expect.equal(Consumables.healAmount(CFG.Items.Bandage, 200), 60)
		expect.equal(Consumables.healAmount(CFG.Items.Tablets, 100), 0)
	end)

	t.test("healedHealth never goes above max", function()
		expect.equal(Consumables.healedHealth(50, 100, 30), 80)
		expect.equal(Consumables.healedHealth(90, 100, 30), 100)
		expect.equal(Consumables.healedHealth(100, 100, 30), 100) -- wasted at full health, still allowed
	end)

	t.test("healedHealth tolerates broken numbers", function()
		expect.equal(Consumables.healedHealth(0 / 0, 100, 30), 30)
		expect.equal(Consumables.healedHealth(50, 100, 0 / 0), 50)
	end)

	-- tablets

	t.test("radiationAfter halves the body radiation", function()
		expect.equal(Consumables.radiationAfter(80, CFG.Items.Tablets), 40)
		expect.equal(Consumables.radiationAfter(0, CFG.Items.Tablets), 0)
		expect.equal(Consumables.radiationAfter(80, CFG.Items.Juice), 80) -- juice does nothing to radiation
	end)

	-- adrenaline: +10 % speed for 60 s

	t.test("speedMultiplier while adrenaline lasts", function()
		expect.near(Consumables.speedMultiplier(160, 100, CFG.Items.Adrenaline), 1.1)
		expect.equal(Consumables.speedMultiplier(160, 160, CFG.Items.Adrenaline), 1)
		expect.equal(Consumables.speedMultiplier(nil, 100, CFG.Items.Adrenaline), 1)
		expect.equal(Consumables.speedMultiplier("x", 100, CFG.Items.Adrenaline), 1)
	end)

	-- Coffee and adrenaline both boost speed; they do not add up, the bigger boost counts.
	local BOOSTS = {
		Adrenaline = { Action = "Use", SpeedBoost = 0.1, BoostSeconds = 60 },
		Coffee = { Action = "Drink", SpeedBoost = 0.15, BoostSeconds = 60 },
		Juice = { Action = "Drink", Heal = 5 },
	}

	t.test("boostKinds lists the items that boost speed, sorted", function()
		expect.deepEqual(Consumables.boostKinds(BOOSTS), { "Adrenaline", "Coffee" })
	end)

	t.test("boostAttribute is the player attribute that holds the end time", function()
		expect.equal(Consumables.boostAttribute("Adrenaline"), "AdrenalineUntil")
		expect.equal(Consumables.boostAttribute("Coffee"), "CoffeeUntil")
	end)

	t.test("boostMultiplier of one active boost", function()
		expect.near(Consumables.boostMultiplier({ Coffee = 160 }, 100, BOOSTS), 1.15)
		expect.near(Consumables.boostMultiplier({ Adrenaline = 160 }, 100, BOOSTS), 1.1)
	end)

	t.test("boostMultiplier takes the bigger of two boosts, never their sum", function()
		expect.near(Consumables.boostMultiplier({ Coffee = 160, Adrenaline = 160 }, 100, BOOSTS), 1.15)
	end)

	t.test("boostMultiplier ignores ended, broken and unknown boosts", function()
		expect.equal(Consumables.boostMultiplier({ Coffee = 100 }, 100, BOOSTS), 1)
		expect.equal(Consumables.boostMultiplier({ Coffee = "x" }, 100, BOOSTS), 1)
		expect.equal(Consumables.boostMultiplier({ Juice = 160, Gold = 160 }, 100, BOOSTS), 1)
		expect.equal(Consumables.boostMultiplier({}, 100, BOOSTS), 1)
	end)

	t.test("boostText uses the given name", function()
		expect.equal(Consumables.boostText(100, 142, "COFFEE"), "COFFEE  0:42")
	end)

	t.test("boostText shows the time left, empty without adrenaline", function()
		expect.equal(Consumables.boostText(100, 142), "ADRENALINE  0:42")
		expect.equal(Consumables.boostText(100, 100), "")
		expect.equal(Consumables.boostText(100, nil), "")
	end)

	-- banana peel

	t.test("stepsOnPeel when standing right on it", function()
		local peel = Vector3.new(0, 1, 0)
		expect.truthy(Consumables.stepsOnPeel(peel, Vector3.new(1, 3.5, 1), CFG))
	end)

	-- The character is scaled up (Config.Character.Scale): its root stands 3 * Scale above the floor.
	t.test("with the game's config a scaled-up player stepping on the peel slips, one jumping over does not", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local floorY = 1
		local peel = Vector3.new(0, floorY + 0.2, 0)
		local standing = floorY + 3 * Config.Character.Scale
		expect.truthy(Consumables.stepsOnPeel(peel, Vector3.new(0.5, standing, 0), Config.Consumables))
		expect.truthy(Consumables.stepsOnPeel(peel, Vector3.new(0.5, standing + 0.6, 0), Config.Consumables))
		expect.falsy(Consumables.stepsOnPeel(peel, Vector3.new(0.5, standing + 3, 0), Config.Consumables))
	end)

	t.test("stepsOnPeel is false beside it or far above it", function()
		local peel = Vector3.new(0, 1, 0)
		expect.falsy(Consumables.stepsOnPeel(peel, Vector3.new(2.5, 3.5, 0), CFG))
		expect.falsy(Consumables.stepsOnPeel(peel, Vector3.new(0, 6, 0), CFG)) -- jumping over it
		expect.falsy(Consumables.stepsOnPeel(peel, Vector3.new(0, 0, 0), CFG)) -- below it (other floor)
	end)

	-- canTrip: not while already down, and 1 s of safety after getting up

	t.test("canTrip after the cooldown", function()
		expect.truthy(Consumables.canTrip(nil, 100, CFG)) -- never tripped
		-- tripped at 100: down until 102, safe until 103
		expect.falsy(Consumables.canTrip(100, 101, CFG))
		expect.falsy(Consumables.canTrip(100, 102.5, CFG))
		expect.truthy(Consumables.canTrip(100, 103, CFG))
	end)
end
