-- Tests for ReplicatedStorage.Shared.Economy: energy, Power Money, the daily quota and the fine.
return function(t)
	local Economy = require(game:GetService("ReplicatedStorage").Shared.Economy)
	local expect = t.expect

	local CFG = {
		MoneyPerMegajoule = 0.01, -- 1 Power Money per 100 MJ
		StartMoney = 0,
		Difficulty = {
			DaysPerTier = 3,
			QuotaSpread = 0.1,
			Tiers = {
				{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
				{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
				{ Name = "NIGHTMARE", Wear = 3, Heat = 1.8, Fire = 0.7, Quota = 70000, MandatoryPicks = 4 },
			},
		}, -- the quota per tier (Shared.Difficulty)
		QuotaRounding = 100, -- MJ
		ShortfallFineMultiplier = 2,
	}

	-- energyStep: energy (MJ) the reactor delivers in dt seconds. 1 MW for 1 s = 1 MJ.

	t.test("energyStep is power times time", function()
		expect.near(Economy.energyStep(120, 0.5, false), 60)
	end)

	-- The substation connects the facility to the grid: no grid, no energy sold.
	t.test("energyStep is 0 during a blackout", function()
		expect.equal(Economy.energyStep(120, 0.5, true), 0)
	end)

	t.test("energyStep is 0 for no power, no time or negative values", function()
		expect.equal(Economy.energyStep(0, 1, false), 0)
		expect.equal(Economy.energyStep(120, 0, false), 0)
		expect.equal(Economy.energyStep(-50, 1, false), 0)
		expect.equal(Economy.energyStep(120, -1, false), 0)
	end)

	-- Attributes can be missing or broken (NaN, inf): never poison the day's total.
	t.test("energyStep is 0 for broken input", function()
		expect.equal(Economy.energyStep(nil, 1, false), 0)
		expect.equal(Economy.energyStep(0 / 0, 1, false), 0)
		expect.equal(Economy.energyStep(math.huge, 1, false), 0)
		expect.equal(Economy.energyStep(120, 0 / 0, false), 0)
		expect.equal(Economy.energyStep("120", 1, false), 0)
	end)

	-- moneyFor: whole Power Money for an amount of energy, rounded down.

	t.test("moneyFor converts energy to whole Power Money", function()
		expect.equal(Economy.moneyFor(50400, CFG), 504)
		expect.equal(Economy.moneyFor(199, CFG), 1)
		expect.equal(Economy.moneyFor(0, CFG), 0)
	end)

	t.test("moneyFor is 0 for negative or broken energy", function()
		expect.equal(Economy.moneyFor(-100, CFG), 0)
		expect.equal(Economy.moneyFor(nil, CFG), 0)
		expect.equal(Economy.moneyFor(0 / 0, CFG), 0)
	end)

	-- the quota comes from the tier of difficulty (Shared.Difficulty, user 2026-12-07): no nextQuota
	t.test("nextQuota is gone: the tier sets the quota", function()
		expect.equal(Economy.nextQuota, nil)
	end)

	t.test("fine is 0 when the quota is met or beaten", function()
		expect.equal(Economy.fine(35000, 35000, CFG), 0)
		expect.equal(Economy.fine(50000, 35000, CFG), 0)
	end)

	t.test("fine is twice the value of the shortfall", function()
		expect.equal(Economy.fine(25000, 35000, CFG), 200) -- 10 GJ missing = 100 money, x2
	end)

	t.test("fine for no energy at all", function()
		expect.equal(Economy.fine(0, 35000, CFG), 700)
	end)

	t.test("fine rounds up to whole money", function()
		expect.equal(Economy.fine(34999, 35000, CFG), 1) -- 1 MJ missing = 0.02 money
	end)

	t.test("fine treats broken energy as nothing produced", function()
		expect.equal(Economy.fine(nil, 35000, CFG), 700)
		expect.equal(Economy.fine(0 / 0, 35000, CFG), 700)
	end)

	-- payout: in the morning the day's earnings minus the fine go to the team; never below 0.

	t.test("payout adds earnings minus the fine", function()
		expect.equal(Economy.payout(100, 500, 0), 600)
		expect.equal(Economy.payout(100, 500, 200), 400)
	end)

	t.test("payout never goes below 0", function()
		expect.equal(Economy.payout(50, 100, 700), 0)
		expect.equal(Economy.payout(0, 0, 700), 0)
	end)

	t.test("payout treats broken numbers as 0", function()
		expect.equal(Economy.payout(nil, 500, 0), 500)
		expect.equal(Economy.payout(100, 0 / 0, nil), 100)
	end)

	-- formatEnergy: MJ shown as GJ with one decimal.

	t.test("formatEnergy shows GJ", function()
		expect.equal(Economy.formatEnergy(35000), "35.0 GJ")
		expect.equal(Economy.formatEnergy(12345), "12.3 GJ")
		expect.equal(Economy.formatEnergy(0), "0.0 GJ")
	end)

	t.test("formatEnergy tolerates missing values", function()
		expect.equal(Economy.formatEnergy(nil), "-- GJ")
		expect.equal(Economy.formatEnergy(0 / 0), "-- GJ")
	end)

	-- formatMoney: whole numbers with thousands separators.

	t.test("formatMoney groups thousands", function()
		expect.equal(Economy.formatMoney(0), "0")
		expect.equal(Economy.formatMoney(999), "999")
		expect.equal(Economy.formatMoney(1250), "1,250")
		expect.equal(Economy.formatMoney(1234567), "1,234,567")
	end)

	t.test("formatMoney rounds down and tolerates missing values", function()
		expect.equal(Economy.formatMoney(12.9), "12")
		expect.equal(Economy.formatMoney(nil), "--")
		expect.equal(Economy.formatMoney(0 / 0), "--")
	end)

	-- progressText: the line next to the quota task on the corkboard.

	t.test("progressText shows energy so far and the quota", function()
		expect.equal(Economy.progressText(12345, 35000), "12.3 / 35.0 GJ")
	end)

	-- The team's state over a round: newState -> addEnergy... -> closeDay -> startDay -> ...

	t.test("newState starts with the start money and quota", function()
		local s = Economy.newState(CFG)
		expect.equal(s.Money, 0)
		expect.equal(s.Energy, 0)
		expect.equal(s.Quota, 35000)
		expect.equal(s.Sales, 0)
		expect.equal(s.Pending, nil)
	end)

	t.test("addEnergy adds up and ignores broken or negative amounts", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 100)
		Economy.addEnergy(s, 50)
		Economy.addEnergy(s, -30)
		Economy.addEnergy(s, 0 / 0)
		Economy.addEnergy(s, nil)
		expect.equal(s.Energy, 150)
	end)

	-- Earnings are counted at the end of the day but paid only in the morning.
	t.test("closeDay counts the day and keeps the money pending", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 25000)
		local summary = Economy.closeDay(s, CFG)
		expect.deepEqual(summary, { Energy = 25000, Quota = 35000, Earned = 250, Fine = 200, TaskFine = 0, Sales = 0, Bonus = 0 })
		expect.equal(s.Money, 0) -- not paid yet
		expect.deepEqual(s.Pending, summary)
	end)

	-- Energy produced after the day is closed (day change screen) does not count.
	t.test("addEnergy is ignored after closeDay", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 40000)
		Economy.closeDay(s, CFG)
		Economy.addEnergy(s, 5000)
		expect.equal(s.Energy, 40000)
	end)

	t.test("startDay pays the pending money and sets the day's quota from its tier", function()
		local s = Economy.newState(CFG)
		s.Money = 100
		Economy.addEnergy(s, 40000)
		Economy.closeDay(s, CFG)
		local paid = Economy.startDay(s, 2, 0.5, CFG)
		expect.deepEqual(paid, { Earned = 400, Fine = 0, TaskFine = 0, Net = 400 })
		expect.equal(s.Money, 500)
		expect.equal(s.Energy, 0)
		expect.equal(s.Quota, 35000) -- day 2: NORMAL, roll 0.5 = the tier's number
		expect.equal(s.Pending, nil)
		Economy.startDay(s, 4, 1, CFG)
		expect.equal(s.Quota, 48400) -- day 4: HARD 44000 +10 %
	end)

	t.test("startDay takes the fine and never goes below 0", function()
		local s = Economy.newState(CFG)
		s.Money = 50
		Economy.addEnergy(s, 5000) -- earned 50, fine 600
		Economy.closeDay(s, CFG)
		local paid = Economy.startDay(s, 2, 0, CFG)
		-- Net is the real change of the balance: 50 -> 0
		expect.deepEqual(paid, { Earned = 50, Fine = 600, TaskFine = 0, Net = -50 })
		expect.equal(s.Money, 0)
	end)

	-- Day 1 = a new round (after a meltdown): money and quota start over.
	t.test("startDay on day 1 resets everything", function()
		local s = Economy.newState(CFG)
		s.Money = 999
		s.Quota = 80000
		Economy.addEnergy(s, 1234)
		Economy.closeDay(s, CFG)
		local paid = Economy.startDay(s, 1, 0.5, CFG)
		expect.equal(paid, nil)
		expect.deepEqual(s, Economy.newState(CFG))
	end)

	-- Without a closed day (should not happen) nothing is paid, but the quota is still set.
	t.test("startDay without a closed day pays nothing", function()
		local s = Economy.newState(CFG)
		s.Money = 100
		Economy.addEnergy(s, 9999)
		local paid = Economy.startDay(s, 3, 0, CFG)
		expect.equal(paid, nil)
		expect.equal(s.Money, 100)
		expect.equal(s.Energy, 0)
		expect.equal(s.Quota, 31500) -- NORMAL 35000 -10 % (roll 0)
	end)

	t.test("quotaMet once the energy reaches the quota", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 34999)
		expect.falsy(Economy.quotaMet(s))
		Economy.addEnergy(s, 1)
		expect.truthy(Economy.quotaMet(s))
	end)

	t.test("earnedToday is the money value of the energy so far", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 12345)
		expect.equal(Economy.earnedToday(s, CFG), 123)
	end)

	-- spend: the ordering terminal takes money from the team's balance

	t.test("spend takes the money when there is enough", function()
		local s = Economy.newState(CFG)
		s.Money = 100
		expect.truthy(Economy.spend(s, 60))
		expect.equal(s.Money, 40)
		expect.truthy(Economy.spend(s, 40)) -- exactly the balance
		expect.equal(s.Money, 0)
	end)

	t.test("spend refuses more than the balance and changes nothing", function()
		local s = Economy.newState(CFG)
		s.Money = 50
		expect.falsy(Economy.spend(s, 51))
		expect.equal(s.Money, 50)
	end)

	-- earn: money from outside the reactor (selling sealed waste)

	t.test("gift (Robux shop team money): adds to the balance only, not to the day's sales or bonus", function()
		local s = Economy.newState(CFG)
		local before = s.Money
		expect.truthy(Economy.gift(s, 500))
		expect.equal(s.Money, before + 500)
		expect.equal(s.Sales, 0)
		expect.equal(s.Bonus, 0)
		expect.falsy(Economy.gift(s, 0))
		expect.falsy(Economy.gift(s, -5))
		expect.falsy(Economy.gift(s, math.huge))
		expect.falsy(Economy.gift(s, "500" :: any))
		expect.equal(s.Money, before + 500)
	end)

	t.test("earn adds the money to the balance", function()
		local s = Economy.newState(CFG)
		s.Money = 10
		expect.truthy(Economy.earn(s, 30))
		expect.equal(s.Money, 40)
	end)

	-- The end-of-day screen shows the waste sold that day next to the energy money (Sales).
	t.test("earn counts the day's sales and closeDay reports them", function()
		local s = Economy.newState(CFG)
		Economy.earn(s, 30)
		Economy.earn(s, 45)
		expect.equal(s.Sales, 75)
		local summary = Economy.closeDay(s, CFG)
		expect.equal(summary.Sales, 75)
	end)

	-- Sales are already in the balance: the morning pays only the energy money, then counts anew.
	t.test("startDay does not pay the sales again and starts counting them from 0", function()
		local s = Economy.newState(CFG)
		Economy.earn(s, 100)
		Economy.addEnergy(s, 40000)
		Economy.closeDay(s, CFG)
		local paid = Economy.startDay(s, 2, 0.5, CFG)
		expect.deepEqual(paid, { Earned = 400, Fine = 0, TaskFine = 0, Net = 400 })
		expect.equal(s.Money, 500)
		expect.equal(s.Sales, 0)
	end)

	t.test("earn refuses zero, negative and broken amounts", function()
		local s = Economy.newState(CFG)
		s.Money = 10
		expect.falsy(Economy.earn(s, 0))
		expect.falsy(Economy.earn(s, -5))
		expect.falsy(Economy.earn(s, 0 / 0))
		expect.falsy(Economy.earn(s, math.huge))
		expect.falsy(Economy.earn(s, nil))
		expect.equal(s.Money, 10)
		expect.equal(s.Sales, 0)
	end)

	t.test("spend refuses zero, negative and broken amounts", function()
		local s = Economy.newState(CFG)
		s.Money = 50
		expect.falsy(Economy.spend(s, 0))
		expect.falsy(Economy.spend(s, -10))
		expect.falsy(Economy.spend(s, 0 / 0))
		expect.falsy(Economy.spend(s, nil))
		expect.equal(s.Money, 50)
	end)

	-- reward: money for a finished optional day task, paid at once (not with the morning payout)

	t.test("reward adds the money to the balance and counts it as the day's bonus", function()
		local s = Economy.newState(CFG)
		s.Money = 10
		expect.truthy(Economy.reward(s, 40))
		expect.truthy(Economy.reward(s, 40))
		expect.equal(s.Money, 90)
		expect.equal(s.Bonus, 80)
		expect.equal(s.Sales, 0) -- not waste sales
		expect.equal(Economy.closeDay(s, CFG).Bonus, 80)
	end)

	t.test("reward refuses zero, negative and broken amounts", function()
		local s = Economy.newState(CFG)
		expect.falsy(Economy.reward(s, 0))
		expect.falsy(Economy.reward(s, -40))
		expect.falsy(Economy.reward(s, 0 / 0))
		expect.falsy(Economy.reward(s, math.huge))
		expect.falsy(Economy.reward(s, nil))
		expect.equal(s.Money, 0)
		expect.equal(s.Bonus, 0)
	end)

	t.test("startDay does not pay the bonus again and starts counting it from 0", function()
		local s = Economy.newState(CFG)
		Economy.reward(s, 40)
		Economy.addEnergy(s, 40000)
		Economy.closeDay(s, CFG)
		Economy.startDay(s, 2, 0.5, CFG)
		expect.equal(s.Money, 440)
		expect.equal(s.Bonus, 0)
	end)

	-- the fine for missed mandatory tasks (DayTasks.missedFine) joins the quota fine

	t.test("closeDay adds the missed tasks' fine to the fine", function()
		local s = Economy.newState(CFG)
		Economy.addEnergy(s, 25000) -- quota fine 200
		local summary = Economy.closeDay(s, CFG, 100)
		expect.equal(summary.Fine, 300)
		expect.equal(summary.TaskFine, 100)
	end)

	t.test("closeDay ignores a broken tasks' fine", function()
		for _, bad in { -100, 0 / 0, math.huge, "100", nil } do
			local s = Economy.newState(CFG)
			Economy.addEnergy(s, 40000)
			local summary = Economy.closeDay(s, CFG, bad)
			expect.equal(summary.Fine, 0)
			expect.equal(summary.TaskFine, 0)
		end
	end)

	t.test("startDay takes the tasks' fine with the quota fine", function()
		local s = Economy.newState(CFG)
		s.Money = 500
		Economy.addEnergy(s, 40000) -- earned 400, quota met
		Economy.closeDay(s, CFG, 100)
		local paid = Economy.startDay(s, 2, 0, CFG)
		expect.deepEqual(paid, { Earned = 400, Fine = 100, TaskFine = 100, Net = 300 })
		expect.equal(s.Money, 800)
	end)

	-- morningText: the notice when the money is paid

	t.test("morningText shows the pay and why there was a fine", function()
		expect.equal(Economy.morningText(2, { Earned = 400, Fine = 0, TaskFine = 0, Net = 400 }), "Cycle 2: +400 Credits")
		expect.equal(
			Economy.morningText(3, { Earned = 250, Fine = 200, TaskFine = 0, Net = 50 }),
			"Cycle 3: +250 Credits, fine -200 for the missed quota"
		)
		expect.equal(
			Economy.morningText(3, { Earned = 400, Fine = 100, TaskFine = 100, Net = 300 }),
			"Cycle 3: +400 Credits, fine -100 for missed tasks"
		)
		expect.equal(
			Economy.morningText(4, { Earned = 1250, Fine = 300, TaskFine = 100, Net = 950 }),
			"Cycle 4: +1,250 Credits, fine -300 for the missed quota and tasks"
		)
	end)

	-- Bankruptcy (user, 2026-12-07): in the evening the closed day's fine may be bigger than the
	-- team's money plus the day's earnings. That gap is the debt; nobody pays it off: GAME OVER.

	t.test("debt is 0 before the day is closed", function()
		local s = Economy.newState(CFG)
		expect.equal(Economy.debt(s), 0)
	end)

	t.test("debt is 0 when money and earnings cover the fine", function()
		local s = Economy.newState(CFG)
		s.Money = 300
		s.Energy = 20000 -- earns 200, misses 15000 MJ: fine 300
		Economy.closeDay(s, CFG)
		expect.equal(Economy.debt(s), 0)
	end)

	t.test("debt is the fine minus money and earnings", function()
		local s = Economy.newState(CFG)
		s.Money = 50
		s.Energy = 20000 -- earns 200, fine 300 + 100 for a missed task
		Economy.closeDay(s, CFG, 100)
		expect.equal(Economy.debt(s), 150)
	end)

	t.test("debt goes down with team money from the Robux shop", function()
		local s = Economy.newState(CFG)
		s.Energy = 0 -- earns 0, fine 700
		Economy.closeDay(s, CFG)
		expect.equal(Economy.debt(s), 700)
		Economy.gift(s, 500)
		expect.equal(Economy.debt(s), 200)
		Economy.gift(s, 500)
		expect.equal(Economy.debt(s), 0)
	end)

	-- paid off exactly: the morning payout leaves 0, never below
	t.test("a paid-off debt leaves 0 money next morning", function()
		local s = Economy.newState(CFG)
		Economy.closeDay(s, CFG) -- fine 700
		Economy.gift(s, 700)
		expect.equal(Economy.debt(s), 0)
		Economy.startDay(s, 2, 0, CFG)
		expect.equal(s.Money, 0)
	end)

	t.test("debt of a broken pending day is 0", function()
		local s = Economy.newState(CFG)
		s.Pending = { Energy = 0, Quota = 0, Earned = 0 / 0, Fine = math.huge, TaskFine = 0, Sales = 0, Bonus = 0 }
		expect.equal(Economy.debt(s), 0)
	end)

	-- The forecast under the team's money (user, 2026-12-07): the players must see during the day that
	-- the money will not cover tonight's fines. fineNow: the fine if the day ended right now.

	t.test("fineNow: the missed quota and the missed tasks so far", function()
		local s = Economy.newState(CFG)
		s.Energy = 20000 -- 15000 MJ short: 300
		expect.equal(Economy.fineNow(s, CFG, 200), 500)
		s.Energy = 40000
		expect.equal(Economy.fineNow(s, CFG, 0), 0)
		expect.equal(Economy.fineNow(s, CFG, nil), 0)
	end)

	-- moneyByMorning: what the team will have next morning (user, 2026-12-10: the money the
	-- out-of-fuel check counts): the balance + the day's earnings - the fine if the day ended now.

	t.test("moneyByMorning: balance + earnings - fine so far", function()
		local s = Economy.newState(CFG)
		s.Money = 100
		s.Energy = 20000 -- earns 200, 15000 MJ short: fine 300, + 200 for tasks
		expect.equal(Economy.moneyByMorning(s, CFG, 200), -200)
		s.Energy = 40000 -- earns 400, no fine
		expect.equal(Economy.moneyByMorning(s, CFG, 0), 500)
		expect.equal(Economy.moneyByMorning(s, CFG, nil), 500)
	end)

	t.test("moneyByMorning after the evening: the closed day's pay and fine", function()
		local s = Economy.newState(CFG)
		s.Money = 1000
		s.Energy = 30000
		Economy.closeDay(s, CFG, 100) -- earns 300, fine 100 + 100
		expect.equal(Economy.moneyByMorning(s, CFG, 999), 1100) -- the closed day's fine, not a new one
	end)

	t.test("fineNow after the evening is the closed day's fine", function()
		local s = Economy.newState(CFG)
		Economy.closeDay(s, CFG, 100) -- 700 + 100
		expect.equal(Economy.fineNow(s, CFG, 0), 800)
	end)

	t.test("forecastText without fines: the day's pay as before", function()
		local text, mood = Economy.forecastText(80, 31, 0)
		expect.equal(text, "+31 today (paid in the morning)")
		expect.equal(mood, "Normal")
	end)

	t.test("forecastText with fines the money covers", function()
		local text, mood = Economy.forecastText(1000, 31, 620)
		expect.equal(text, "This cycle: +31 - fines 620 = 411")
		expect.equal(mood, "Fine")
	end)

	t.test("forecastText when the money will not cover the fines: bankrupt tonight", function()
		local text, mood = Economy.forecastText(80, 31, 620)
		expect.equal(text, "This cycle: +31 - fines 620 = -509")
		expect.equal(mood, "Bankrupt")
	end)

	t.test("forecastText: exactly 0 left is not bankrupt", function()
		local _, mood = Economy.forecastText(100, 0, 100)
		expect.equal(mood, "Fine")
	end)

	t.test("forecastText of junk", function()
		local text, mood = Economy.forecastText(nil, nil, nil)
		expect.equal(text, "+0 today (paid in the morning)")
		expect.equal(mood, "Normal")
	end)

	-- the alarm only near the end of the day (user, 2026-12-07): earlier a short quota is normal
	t.test("forecastText: going bankrupt but plenty of day left is calm (Normal), same text", function()
		local text, mood = Economy.forecastText(80, 31, 620, 300, 120)
		expect.equal(text, "This cycle: +31 - fines 620 = -509")
		expect.equal(mood, "Normal")
	end)

	t.test("forecastText: going bankrupt in the last minutes is the alarm", function()
		local _, mood = Economy.forecastText(80, 31, 620, 120, 120)
		expect.equal(mood, "Bankrupt")
		local _, late = Economy.forecastText(80, 31, 620, 5, 120)
		expect.equal(late, "Bankrupt")
	end)

	t.test("forecastText: covered fines stay green whatever the time", function()
		local _, mood = Economy.forecastText(1000, 31, 620, 300, 120)
		expect.equal(mood, "Fine")
	end)

	t.test("forecastText: unknown time left keeps the alarm (never hide a real danger)", function()
		local _, mood = Economy.forecastText(80, 31, 620, nil, 120)
		expect.equal(mood, "Bankrupt")
		local _, nan = Economy.forecastText(80, 31, 620, 0 / 0, 120)
		expect.equal(nan, "Bankrupt")
	end)
end
