-- Tests for ReplicatedStorage.Shared.Shop: the ordering terminal's cart, prices and delivery.
return function(t)
	local Shop = require(game:GetService("ReplicatedStorage").Shared.Shop)
	local expect = t.expect

	local CFG = {
		MaxItemsPerOrder = 8,
		Catalog = {
			{ Id = "U235", Name = "Uranium 235", Section = "Fuel", Price = 60, Item = "FuelRod" },
			{ Id = "Tablets", Name = "Tablets", Section = "Medicine", Price = 40, Item = "Tablets" },
			{ Id = "Banana", Name = "Banana", Section = "Food", Price = 10, Item = "Banana" },
		},
	}

	-- findItem

	t.test("findItem by id", function()
		expect.equal(Shop.findItem("Tablets", CFG).Price, 40)
		expect.equal(Shop.findItem("Rocket", CFG), nil)
		expect.equal(Shop.findItem(nil, CFG), nil)
	end)

	t.test("itemsIn lists one section in catalog order", function()
		local fuel = Shop.itemsIn("Fuel", CFG)
		expect.equal(#fuel, 1)
		expect.equal(fuel[1].Id, "U235")
		expect.equal(#Shop.itemsIn("Upgrades", CFG), 0)
	end)

	-- the cart: { [id] = quantity }

	t.test("addToCart adds and removes, never below 0", function()
		local cart = {}
		Shop.addToCart(cart, "Banana", 1, CFG)
		Shop.addToCart(cart, "Banana", 1, CFG)
		expect.equal(cart.Banana, 2)
		Shop.addToCart(cart, "Banana", -5, CFG)
		expect.equal(cart.Banana, nil)
	end)

	t.test("addToCart stops at the order limit", function()
		local cart = { U235 = 7 }
		Shop.addToCart(cart, "Banana", 1, CFG)
		Shop.addToCart(cart, "Banana", 1, CFG) -- would be 9 items
		expect.equal(cart.Banana, 1)
		expect.equal(Shop.cartCount(cart), 8)
	end)

	t.test("addToCart ignores unknown items", function()
		local cart = {}
		Shop.addToCart(cart, "Rocket", 1, CFG)
		expect.equal(next(cart), nil)
	end)

	t.test("cartCount and cartTotal", function()
		local cart = { U235 = 2, Banana = 3 }
		expect.equal(Shop.cartCount(cart), 5)
		expect.equal(Shop.cartTotal(cart, CFG), 2 * 60 + 3 * 10)
		expect.equal(Shop.cartTotal({}, CFG), 0)
	end)

	-- sanitizeCart: whatever the client sends becomes a clean cart (never trust the client)

	t.test("sanitizeCart keeps known items with whole positive quantities", function()
		local cart = Shop.sanitizeCart({ U235 = 2, Banana = 1 }, CFG)
		expect.deepEqual(cart, { U235 = 2, Banana = 1 })
	end)

	t.test("sanitizeCart drops unknown items and bad quantities", function()
		local cart = Shop.sanitizeCart({ Rocket = 1, U235 = 1.5, Banana = -2, Tablets = 0 / 0 }, CFG)
		expect.deepEqual(cart, {})
		cart = Shop.sanitizeCart({ [1] = 3, Tablets = "2" }, CFG)
		expect.deepEqual(cart, {})
	end)

	t.test("sanitizeCart of a non-table is nil", function()
		expect.equal(Shop.sanitizeCart("U235", CFG), nil)
		expect.equal(Shop.sanitizeCart(nil, CFG), nil)
	end)

	-- canOrder: the server's check before taking the money

	t.test("canOrder Ok with money, power and no delivery on its way", function()
		expect.equal(Shop.canOrder({ U235 = 1 }, 100, false, false, CFG), "Ok")
		expect.equal(Shop.canOrder({ U235 = 1 }, 60, false, false, CFG), "Ok") -- exact money is enough
	end)

	t.test("canOrder refuses an empty cart", function()
		expect.equal(Shop.canOrder({}, 100, false, false, CFG), "Empty")
	end)

	t.test("canOrder refuses more than the order limit", function()
		expect.equal(Shop.canOrder({ Banana = 9 }, 1000, false, false, CFG), "TooMany")
	end)

	t.test("canOrder refuses without enough money", function()
		expect.equal(Shop.canOrder({ U235 = 2 }, 119, false, false, CFG), "NotEnoughMoney")
		expect.equal(Shop.canOrder({ U235 = 1 }, nil, false, false, CFG), "NotEnoughMoney")
	end)

	t.test("canOrder refuses during a blackout and while a delivery is on its way", function()
		expect.equal(Shop.canOrder({ U235 = 1 }, 100, true, false, CFG), "Offline")
		expect.equal(Shop.canOrder({ U235 = 1 }, 100, false, true, CFG), "Busy")
	end)

	t.test("orderText explains every refusal", function()
		for _, reason in { "Empty", "TooMany", "NotEnoughMoney", "Offline", "Busy" } do
			expect.equal(type(Shop.orderText(reason)), "string")
			expect.truthy(#Shop.orderText(reason) > 0)
		end
		expect.equal(Shop.orderText("Ok"), "ORDER")
	end)

	-- the box's contents: one entry per item, in catalog order

	t.test("expandCart lists every item to deliver", function()
		local list = Shop.expandCart({ Banana = 2, U235 = 1 }, CFG)
		expect.equal(#list, 3)
		expect.equal(list[1].Id, "U235")
		expect.equal(list[2].Id, "Banana")
		expect.equal(list[3].Id, "Banana")
	end)

	-- dropOffsets: where the items fall out of the opened box, spread on the platform

	t.test("dropOffsets spreads items inside the platform", function()
		local size = Vector3.new(14, 0.6, 13)
		local offsets = Shop.dropOffsets(8, size)
		expect.equal(#offsets, 8)
		local seen = {}
		for _, offset in offsets do
			expect.truthy(math.abs(offset.X) < size.X / 2 - 1 and math.abs(offset.Z) < size.Z / 2 - 1)
			local key = string.format("%.1f,%.1f", offset.X, offset.Z)
			expect.equal(seen[key], nil)
			seen[key] = true
		end
	end)

	-- deliveryText: the countdown on the terminal

	t.test("deliveryText counts down and is empty without a delivery", function()
		expect.equal(Shop.deliveryText(100, 107.2), "Delivery in 8 s")
		expect.equal(Shop.deliveryText(100, 100), "Delivery arriving...")
		expect.equal(Shop.deliveryText(100, nil), "")
	end)
end
