-- Tests for ReplicatedStorage.Shared.Bankruptcy: the bail-out window (user, 2026-12-07). In the evening
-- the closed day's fines may be bigger than the team's money: the station is bankrupt. For
-- Config.Economy.BailoutSeconds (20 s) everyone sees STATION BANKRUPT, the debt and buttons to buy
-- team money for Robux. Debt paid off: the next morning comes. Time out: GAME OVER ("Bankrupt").
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Bankruptcy = require(ReplicatedStorage.Shared.Bankruptcy)
	local expect = t.expect

	-- status: what the window does next

	t.test("status: paid off as soon as the debt is 0", function()
		expect.equal(Bankruptcy.status(0, 105, 120), "Paid")
		expect.equal(Bankruptcy.status(0, 130, 120), "Paid") -- paid at the last moment still counts
	end)

	t.test("status: waiting while there is debt and time", function()
		expect.equal(Bankruptcy.status(150, 105, 120), "Waiting")
	end)

	t.test("status: bankrupt when the time runs out with debt left", function()
		expect.equal(Bankruptcy.status(150, 120, 120), "Bankrupt")
		expect.equal(Bankruptcy.status(1, 200, 120), "Bankrupt")
	end)

	t.test("status: broken debt counts as paid, broken time as over", function()
		expect.equal(Bankruptcy.status(nil, 105, 120), "Paid")
		expect.equal(Bankruptcy.status(0 / 0, 105, 120), "Paid")
		expect.equal(Bankruptcy.status(150, 105, nil), "Bankrupt")
	end)

	-- texts

	t.test("noticeText says how much and how long", function()
		expect.equal(
			Bankruptcy.noticeText(1250, 20),
			"The station is bankrupt! Pay off 1,250 Power Money within 20 s or the shift ends"
		)
	end)

	t.test("debtText", function()
		expect.equal(Bankruptcy.debtText(1250), "DEBT: 1,250 Power Money")
		expect.equal(Bankruptcy.debtText(nil), "DEBT: --")
	end)

	t.test("countdownText rounds up and never goes below 0", function()
		expect.equal(Bankruptcy.countdownText(16.2), "The station closes in 17 s")
		expect.equal(Bankruptcy.countdownText(-3), "The station closes in 0 s")
		expect.equal(Bankruptcy.countdownText(nil), "")
	end)

	t.test("paidText", function()
		expect.equal(Bankruptcy.paidText(), "Debt paid off! The station keeps running")
	end)

	-- the buttons: the team money products of the Robux shop, cheapest first

	local CFG = {
		Products = {
			{ Id = "Bandage", Kind = "Item", Robux = 5, ProductId = 11 },
			{ Id = "Big", Kind = "Money", Amount = 1500, Robux = 59, ProductId = 33 },
			{ Id = "Small", Kind = "Money", Amount = 500, Robux = 25, ProductId = 22 },
			{ Id = "NotMade", Kind = "Money", Amount = 100, Robux = 5, ProductId = 0 },
		},
	}

	t.test("offers: only team money that exists on Roblox, smallest first", function()
		local list = Bankruptcy.offers(CFG)
		expect.equal(#list, 2)
		expect.equal(list[1].Id, "Small")
		expect.equal(list[2].Id, "Big")
	end)

	t.test("offers of a broken config is empty", function()
		expect.equal(#Bankruptcy.offers(nil), 0)
		expect.equal(#Bankruptcy.offers({ Products = "x" }), 0)
	end)

	t.test("offers of the real shop: +500 and +1500", function()
		local Config = require(ReplicatedStorage.Shared.Config)
		local list = Bankruptcy.offers(Config.RobuxShop)
		expect.equal(#list, 2)
		expect.equal(list[1].Amount, 500)
		expect.equal(list[2].Amount, 1500)
	end)

	t.test("offerText", function()
		expect.equal(Bankruptcy.offerText({ Amount = 1500, Robux = 59 }), "+1,500 Power Money  ·  R$ 59")
	end)

	-- where the debt comes from (user, 2026-12-07)
	t.test("breakdownText: balance + earned - fines = what is left", function()
		expect.equal(Bankruptcy.breakdownText(80, 210, 620), "Balance 80 + earned 210 - fines 620 = -330")
		expect.equal(Bankruptcy.breakdownText(1580, 210, 620), "Balance 1,580 + earned 210 - fines 620 = 1,170")
	end)

	t.test("breakdownText of junk is empty", function()
		expect.equal(Bankruptcy.breakdownText(nil, 210, 620), "")
		expect.equal(Bankruptcy.breakdownText(80, 0 / 0, 620), "")
	end)
	-- the training's demo window (user, 2026-12-07): made-up numbers, the whole bail-out time
	t.test("demoView: the debt from the demo numbers, the full time", function()
		local view = Bankruptcy.demoView({ Money = 80, Earned = 210, Fine = 620 }, 20)
		expect.equal(view.Debt, 330)
		expect.equal(view.Money, 80)
		expect.equal(view.Earned, 210)
		expect.equal(view.Fine, 620)
		expect.equal(view.SecondsLeft, 20)
		expect.equal(Bankruptcy.demoView(nil, 20).Debt, 0)
	end)

	t.test("demoHint: says it is only a demo and what happens in a real shift", function()
		local text = Bankruptcy.demoHint(20)
		expect.truthy(text:find("20 s") ~= nil)
		expect.truthy(text:lower():find("training") ~= nil)
	end)
	-- buying more than once (user, 2026-12-07): a purchase that leaves a debt starts the 20 s again and
	-- the window says how much is paid and how much is still needed
	t.test("restartEndsAt: only a payment that leaves a debt starts the time again", function()
		expect.equal(Bankruptcy.restartEndsAt(809, 309, 110, 120, 20), 130)
		expect.equal(Bankruptcy.restartEndsAt(809, 809, 110, 120, 20), 120) -- nothing paid
		expect.equal(Bankruptcy.restartEndsAt(809, 0, 110, 120, 20), 120) -- all paid: the window closes anyway
		expect.equal(Bankruptcy.restartEndsAt(309, 400, 110, 120, 20), 120) -- the debt grew: no gift of time
	end)

	t.test("progressText: what is paid and what is still needed", function()
		expect.equal(Bankruptcy.progressText(500, 309), "Paid 500 · still needed 309")
		expect.equal(Bankruptcy.progressText(0, 809), "")
		expect.equal(Bankruptcy.progressText(nil, 809), "")
		expect.equal(Bankruptcy.progressText(500, 0), "")
	end)

	t.test("coveringOffer: the cheapest offer that pays the rest off", function()
		local offers = { { Amount = 500 }, { Amount = 1500 } }
		expect.equal(Bankruptcy.coveringOffer(offers, 309), 1)
		expect.equal(Bankruptcy.coveringOffer(offers, 809), 2)
		expect.equal(Bankruptcy.coveringOffer(offers, 2000), nil)
		expect.equal(Bankruptcy.coveringOffer(offers, 0), nil)
		expect.equal(Bankruptcy.coveringOffer({}, 300), nil)
	end)
end
