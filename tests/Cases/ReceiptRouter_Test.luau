-- Tests for ServerScriptService.Server.ReceiptRouter: MarketplaceService.ProcessReceipt can only be
-- set once, so every developer product (the Robux revive, the Robux shop) registers its handler here.
return function(t)
	local ReceiptRouter = require(game:GetService("ServerScriptService").Server.ReceiptRouter)
	local expect = t.expect

	t.test("a registered product goes to its handler, its answer comes back", function()
		local router = ReceiptRouter.new()
		local seen = nil
		router.register(111, function(info)
			seen = info.PurchaseId
			return "Granted"
		end)
		expect.equal(router.handle({ ProductId = 111, PurchaseId = "p1", PlayerId = 7 }), "Granted")
		expect.equal(seen, "p1")
	end)

	t.test("an unknown product waits (NotProcessedYet), it is never granted by mistake", function()
		local router = ReceiptRouter.new()
		router.register(111, function()
			return "Granted"
		end)
		expect.equal(router.handle({ ProductId = 222, PurchaseId = "p1", PlayerId = 7 }), "NotProcessedYet")
	end)

	t.test("bad receipts wait", function()
		local router = ReceiptRouter.new()
		expect.equal(router.handle(nil :: any), "NotProcessedYet")
		expect.equal(router.handle({} :: any), "NotProcessedYet")
	end)

	t.test("a handler that errors: NotProcessedYet (Roblox asks again later), not a crash", function()
		local router = ReceiptRouter.new()
		router.register(111, function()
			error("boom")
		end)
		expect.equal(router.handle({ ProductId = 111, PurchaseId = "p1", PlayerId = 7 }), "NotProcessedYet")
	end)

	t.test("product id 0 (not created yet) is never registered", function()
		local router = ReceiptRouter.new()
		router.register(0, function()
			return "Granted"
		end)
		expect.equal(router.handle({ ProductId = 0, PurchaseId = "p1", PlayerId = 7 }), "NotProcessedYet")
	end)

	t.test("the same product registered twice is an error (two handlers would both grant it)", function()
		local router = ReceiptRouter.new()
		router.register(111, function()
			return "Granted"
		end)
		expect.throws(function()
			router.register(111, function()
				return "Granted"
			end)
		end)
	end)

	t.test("toEnum: the decision as MarketplaceService wants it", function()
		expect.equal(ReceiptRouter.toEnum("Granted"), Enum.ProductPurchaseDecision.PurchaseGranted)
		expect.equal(ReceiptRouter.toEnum("NotProcessedYet"), Enum.ProductPurchaseDecision.NotProcessedYet)
	end)
end
