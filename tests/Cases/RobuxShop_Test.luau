-- Tests for ReplicatedStorage.Shared.RobuxShop: one-time purchases for Robux on the station (user's
-- choice 2026-12-06): personal items into your hands, Power Money for the team, an express fuel
-- drop, a radiation cleanup for the team. No own currency. Not sold in the training shift.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RobuxShop = require(ReplicatedStorage.Shared.RobuxShop)
	local Config = require(ReplicatedStorage.Shared.Config)
	local Shop = require(ReplicatedStorage.Shared.Shop)
	local expect = t.expect

	local cfg = Config.RobuxShop

	local function product(id: string): any
		for _, p in cfg.Products do
			if p.Id == id then
				return p
			end
		end
		return nil
	end

	-- the catalog

	t.test("config: the products the user chose, cheap prices", function()
		for _, id in { "HazmatSuit", "FireExtinguisher", "Adrenaline", "Tablets", "Bandage", "TeamMoney500", "TeamMoney1500", "ExpressFuel", "Cleanup" } do
			expect.truthy(product(id) ~= nil)
		end
		expect.equal(product("TeamMoney500").Amount, 500)
		expect.equal(product("TeamMoney500").Robux, 25)
		expect.equal(product("TeamMoney1500").Amount, 1500)
		expect.equal(product("TeamMoney1500").Robux, 59)
		for _, p in cfg.Products do
			expect.truthy(p.Robux >= 5 and p.Robux <= 59)
		end
	end)

	t.test("config is valid: unique ids, known kinds, items and fuel from the order catalog, sections known", function()
		expect.equal(RobuxShop.validate(cfg, Config.Shop), nil)
	end)

	t.test("validate catches a broken product", function()
		local bad = {
			Sections = { "Items" },
			Products = { { Id = "X", Section = "Items", Name = "X", Description = "", Robux = 5, ProductId = 0, Kind = "Item", ShopId = "Nope" } },
		}
		expect.truthy(RobuxShop.validate(bad, Config.Shop) ~= nil)
		local dup = {
			Sections = { "Items" },
			Products = {
				{ Id = "A", Section = "Items", Name = "A", Description = "", Robux = 5, ProductId = 1, Kind = "Cleanup" },
				{ Id = "A", Section = "Items", Name = "A", Description = "", Robux = 5, ProductId = 2, Kind = "Cleanup" },
			},
		}
		expect.truthy(RobuxShop.validate(dup, Config.Shop) ~= nil)
	end)

	t.test("every personal item exists in the order catalog (made the same way)", function()
		for _, p in cfg.Products do
			if p.Kind == "Item" or p.Kind == "Fuel" then
				expect.truthy(Shop.findItem(p.ShopId, Config.Shop) ~= nil)
			end
		end
	end)

	t.test("find: a product by its Roblox product id; 0 and unknown ids find nothing", function()
		local fake = {
			Sections = { "Team" },
			Products = {
				{ Id = "A", Section = "Team", Name = "A", Description = "", Robux = 5, ProductId = 0, Kind = "Cleanup" },
				{ Id = "B", Section = "Team", Name = "B", Description = "", Robux = 5, ProductId = 42, Kind = "Cleanup" },
			},
		}
		expect.equal(RobuxShop.find(42, fake).Id, "B")
		expect.equal(RobuxShop.find(0, fake), nil)
		expect.equal(RobuxShop.find(7, fake), nil)
		expect.equal(RobuxShop.find("42" :: any, fake), nil)
	end)

	t.test("forSale: only products created on Roblox (ProductId > 0), in a section, in catalog order", function()
		local fake = {
			Sections = { "Items", "Team" },
			Products = {
				{ Id = "A", Section = "Items", Name = "A", Description = "", Robux = 5, ProductId = 1, Kind = "Cleanup" },
				{ Id = "B", Section = "Team", Name = "B", Description = "", Robux = 5, ProductId = 0, Kind = "Cleanup" },
				{ Id = "C", Section = "Items", Name = "C", Description = "", Robux = 5, ProductId = 3, Kind = "Cleanup" },
			},
		}
		local items = RobuxShop.forSale(fake, "Items")
		expect.equal(#items, 2)
		expect.equal(items[1].Id, "A")
		expect.equal(items[2].Id, "C")
		expect.equal(#RobuxShop.forSale(fake, "Team"), 0)
	end)

	t.test("priceText", function()
		expect.equal(RobuxShop.priceText(15), "R$ 15")
	end)

	-- when a purchase is given

	t.test("decide: the training shift sells nothing (the receipt waits)", function()
		expect.equal(RobuxShop.decide(product("Bandage"), { tutorial = true, running = true, alive = true }), "Refuse")
		expect.equal(RobuxShop.decide(product("TeamMoney500"), { tutorial = true, running = true, alive = true }), "Refuse")
	end)

	t.test("decide: a personal item now if alive, else when the player is up again", function()
		expect.equal(RobuxShop.decide(product("Bandage"), { tutorial = false, running = true, alive = true }), "Now")
		expect.equal(RobuxShop.decide(product("Bandage"), { tutorial = false, running = true, alive = false }), "Queue")
	end)

	t.test("decide: team purchases now while the day runs, else as soon as it runs again", function()
		for _, id in { "TeamMoney500", "ExpressFuel", "Cleanup" } do
			expect.equal(RobuxShop.decide(product(id), { tutorial = false, running = true, alive = false }), "Now")
			expect.equal(RobuxShop.decide(product(id), { tutorial = false, running = false, alive = true }), "Queue")
		end
	end)

	-- bankruptcy (2026-12-07): the day is not running, but the team money must pay the debt off now
	t.test("decide: team money comes at once while the station is bankrupt", function()
		for _, id in { "TeamMoney500", "TeamMoney1500" } do
			expect.equal(RobuxShop.decide(product(id), { tutorial = false, running = false, alive = false, bailout = true }), "Now")
		end
	end)

	t.test("decide: other team purchases still wait while the station is bankrupt", function()
		for _, id in { "ExpressFuel", "Cleanup" } do
			expect.equal(RobuxShop.decide(product(id), { tutorial = false, running = false, alive = true, bailout = true }), "Queue")
		end
		expect.equal(RobuxShop.decide(product("Bandage"), { tutorial = false, running = false, alive = false, bailout = true }), "Queue")
		expect.equal(RobuxShop.decide(product("TeamMoney500"), { tutorial = true, running = false, alive = true, bailout = true }), "Refuse")
	end)

	t.test("notice: team purchases are announced with the buyer's name, personal ones not", function()
		expect.equal(RobuxShop.notice(product("TeamMoney500"), "Mike"), "Mike gave the team +500 Power Money!")
		expect.equal(RobuxShop.notice(product("ExpressFuel"), "Mike"), "Mike ordered an express Plutonium rod: it is in the Cargo Bay!")
		expect.equal(RobuxShop.notice(product("Cleanup"), "Mike"), "Mike paid for a cleanup: radiation and tiredness gone for the whole team!")
		expect.equal(RobuxShop.notice(product("Bandage"), "Mike"), nil)
	end)
end
