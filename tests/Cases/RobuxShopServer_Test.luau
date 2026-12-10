-- Tests for ServerScriptService.Server.RobuxShopServer: a Robux shop receipt is granted only once
-- (this server or a saved id from another), never in the training shift, never for an offline buyer;
-- a purchase that can't happen right now (dead buyer, day changing) waits in a queue but is granted
-- at once (the buyer paid and is here).
return function(t)
	local RobuxShopServer = require(game:GetService("ServerScriptService").Server.RobuxShopServer)
	local expect = t.expect

	local CFG = {
		Sections = { "Items", "Team" },
		Products = {
			{ Id = "Bandage", Section = "Items", Name = "Bandage", Description = "", Robux = 5, ProductId = 11, Kind = "Item", ShopId = "Bandage" },
			{ Id = "TeamMoney500", Section = "Team", Name = "+500", Description = "", Robux = 25, ProductId = 22, Kind = "Money", Amount = 500 },
		},
	}

	local function deps(over: { [string]: any }?)
		local log = { applied = {}, queued = {}, recorded = {} }
		local d = {
			online = true,
			tutorial = false,
			running = true,
			alive = true,
			alreadyGranted = function(_: string): boolean
				return false
			end,
			apply = function(p: any)
				table.insert(log.applied, p.Id)
			end,
			queue = function(p: any)
				table.insert(log.queued, p.Id)
			end,
			record = function(id: string)
				table.insert(log.recorded, id)
			end,
		}
		for k, v in over or {} do
			d[k] = v
		end
		return d, log
	end

	local function receipt(productId: number, purchaseId: any?)
		return { ProductId = productId, PlayerId = 7, PurchaseId = if purchaseId == nil then "buy1" else purchaseId }
	end

	t.test("an item for a living buyer: given now, its id saved, Granted", function()
		local d, log = deps()
		expect.equal(RobuxShopServer.processReceipt(receipt(11), CFG, d), "Granted")
		expect.equal(log.applied[1], "Bandage")
		expect.equal(log.recorded[1], "buy1")
	end)

	t.test("an item for a dead buyer: queued (given when they are up), Granted", function()
		local d, log = deps({ alive = false })
		expect.equal(RobuxShopServer.processReceipt(receipt(11), CFG, d), "Granted")
		expect.equal(#log.applied, 0)
		expect.equal(log.queued[1], "Bandage")
		expect.equal(log.recorded[1], "buy1")
	end)

	t.test("team money while the day changes: queued, Granted", function()
		local d, log = deps({ running = false })
		expect.equal(RobuxShopServer.processReceipt(receipt(22), CFG, d), "Granted")
		expect.equal(log.queued[1], "TeamMoney500")
	end)

	-- bankruptcy (2026-12-07): the debt must be paid off while the day is not running
	t.test("team money while the station is bankrupt: given now, Granted", function()
		local d, log = deps({ running = false, bailout = true })
		expect.equal(RobuxShopServer.processReceipt(receipt(22), CFG, d), "Granted")
		expect.equal(log.applied[1], "TeamMoney500")
		expect.equal(#log.queued, 0)
	end)

	t.test("already granted (this server or saved): Granted again, nothing given twice", function()
		local d, log = deps({
			alreadyGranted = function(id: string): boolean
				return id == "buy1"
			end,
		})
		expect.equal(RobuxShopServer.processReceipt(receipt(11), CFG, d), "Granted")
		expect.equal(#log.applied, 0)
		expect.equal(#log.queued, 0)
	end)

	t.test("not ours, offline buyer, training shift, bad purchase id: NotProcessedYet and nothing given", function()
		for _, case in {
			{ receipt(99), {} },
			{ receipt(11), { online = false } },
			{ receipt(11), { tutorial = true } },
			{ receipt(11, 5), {} },
		} do
			local d, log = deps(case[2])
			expect.equal(RobuxShopServer.processReceipt(case[1], CFG, d), "NotProcessedYet")
			expect.equal(#log.applied + #log.queued + #log.recorded, 0)
		end
	end)

	-- the queue

	t.test("drain: gives what can be given now, keeps the rest in order", function()
		local queue = {
			{ UserId = 1, Product = CFG.Products[1] },
			{ UserId = 2, Product = CFG.Products[2] },
			{ UserId = 1, Product = CFG.Products[2] },
		}
		local given = {}
		local left = RobuxShopServer.drain(queue, function(entry): boolean
			return entry.UserId == 1
		end, function(entry)
			table.insert(given, entry.UserId .. entry.Product.Id)
		end)
		expect.equal(#given, 2)
		expect.equal(given[1], "1Bandage")
		expect.equal(given[2], "1TeamMoney500")
		expect.equal(#left, 1)
		expect.equal(left[1].UserId, 2)
	end)
end
