-- Tests for ServerScriptService.Server.EconomyServer.runBailout: the bankruptcy window on the server
-- (user, 2026-12-07). No debt: nothing happens. Debt: the window opens for BailoutSeconds; paid off
-- in time: the morning comes (nil); not paid: "Bankrupt" (the shift is lost).
return function(t)
	local EconomyServer = require(game:GetService("ServerScriptService").Server.EconomyServer)
	local expect = t.expect

	-- a fake clock: wait() moves time on and runs `onWait` (a purchase coming in, for example)
	local function deps(debts: { number }, onWait: ((number) -> ())?)
		local log = { opened = nil :: number?, closed = 0, ticks = 0, waits = 0, restarts = {} :: { { number } } }
		local time = 100
		local i = 1
		return {
			seconds = 20,
			debt = function(): number
				return debts[math.min(i, #debts)]
			end,
			now = function(): number
				return time
			end,
			wait = function(dt: number)
				time += dt
				log.waits += 1
				i += 1
				if onWait then
					onWait(time)
				end
			end,
			opened = function(endsAt: number, _debt: number)
				log.opened = endsAt
			end,
			changed = function(_debt: number)
				log.ticks += 1
			end,
			closed = function()
				log.closed += 1
			end,
			restarted = function(endsAt: number, paid: number)
				table.insert(log.restarts, { endsAt, paid })
			end,
		},
			log
	end

	t.test("no debt: no window, the morning comes", function()
		local d, log = deps({ 0 })
		expect.equal(EconomyServer.runBailout(d), nil)
		expect.equal(log.opened, nil)
		expect.equal(log.waits, 0)
		expect.equal(log.closed, 0)
	end)

	t.test("debt paid off in time: the window closes, the morning comes", function()
		local d, log = deps({ 700, 700, 200, 0 })
		expect.equal(EconomyServer.runBailout(d), nil)
		expect.equal(log.opened, 120)
		expect.equal(log.closed, 1)
		expect.truthy(log.waits >= 3)
	end)

	t.test("debt left when the time runs out: Bankrupt", function()
		local d, log = deps({ 700 })
		expect.equal(EconomyServer.runBailout(d), "Bankrupt")
		expect.equal(log.closed, 1)
		expect.truthy(log.waits > 0)
	end)

	-- the window must not wait forever, whatever the clock does
	t.test("the window ends at BailoutSeconds", function()
		local d, _ = deps({ 700 })
		local start = d.now()
		EconomyServer.runBailout(d)
		expect.truthy(d.now() >= start + 20)
		expect.truthy(d.now() <= start + 21)
	end)

	t.test("a broken callback does not keep the window open", function()
		local d, log = deps({ 700, 0 })
		d.changed = function()
			error("ui broke")
		end
		expect.equal(EconomyServer.runBailout(d), nil)
		expect.equal(log.closed, 1)
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby and no "DAY N COMPLETE" screen; straight to the
	-- station's gate with the bail-out window, then the closing
	t.test("daySummary: a copy of the day's summary marked Bankrupt when a debt is left", function()
		local summary = { Earned = 210, Fine = 620 }
		local out = EconomyServer.daySummary(summary, 330, false)
		expect.truthy(out.Bankrupt)
		expect.equal(out.Fine, 620)
		expect.equal(summary.Bankrupt, nil) -- the pending day itself is untouched
		expect.falsy(EconomyServer.daySummary(summary, 0, false).Bankrupt)
		expect.falsy(EconomyServer.daySummary(summary, 330, true).Bankrupt) -- training: no bankruptcy
	end)
	-- buying more than once (user, 2026-12-07): a purchase that leaves a debt starts the 20 s again and
	-- the window says how much is paid and how much is still needed
	t.test("a part paid: the time starts again from the payment, the window says what is paid", function()
		local debt = 809
		local paidAt = nil
		local d, log = deps({ 0 }, function(time: number)
			if paidAt == nil and time >= 110 then
				paidAt = time
				debt = 309 -- +500 bought at ~110 s
			end
		end)
		d.debt = function(): number
			return debt
		end
		expect.equal(EconomyServer.runBailout(d), "Bankrupt") -- nobody bought the rest
		expect.equal(#log.restarts, 1)
		expect.near(log.restarts[1][1], (paidAt :: number) + 20, 0.3)
		expect.equal(log.restarts[1][2], 500)
		expect.truthy(d.now() >= (paidAt :: number) + 20) -- the window stayed the new 20 s
	end)

	t.test("the rest paid after a restart: the morning comes", function()
		local debt = 809
		local d, log = deps({ 0 }, function(time: number)
			if time >= 110 and debt == 809 then
				debt = 309
			elseif time >= 125 and debt == 309 then
				debt = 0 -- after the first 20 s would have ended
			end
		end)
		d.debt = function(): number
			return debt
		end
		expect.equal(EconomyServer.runBailout(d), nil)
		expect.equal(#log.restarts, 1)
		expect.equal(log.closed, 1)
	end)
	-- a new tier of difficulty is told in the morning (user, 2026-12-07); notices replace each other,
	-- so it comes after the money's notice and stays longer
	t.test("morningNotices: the money, then the new tier a little later and longer", function()
		local D = {
			DaysPerTier = 3,
			NoticeDelaySeconds = 3,
			NoticeSeconds = 7,
			Tiers = {
				{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
				{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
			},
		}
		local list = EconomyServer.morningNotices(4, "Day 4: +300 Power Money", D)
		expect.equal(#list, 2)
		expect.equal(list[1].Text, "Day 4: +300 Power Money")
		expect.equal(list[1].Delay, 0)
		expect.equal(list[1].Seconds, nil)
		expect.truthy(string.find(list[2].Text, "HARD", 1, true) ~= nil)
		expect.equal(list[2].Delay, 3)
		expect.equal(list[2].Seconds, 7)
		-- nothing paid: the tier at once
		local alone = EconomyServer.morningNotices(4, nil, D)
		expect.equal(#alone, 1)
		expect.equal(alone[1].Delay, 0)
		-- no new tier: only the money
		expect.equal(#EconomyServer.morningNotices(5, "Day 5: +1 Power Money", D), 1)
		expect.equal(#EconomyServer.morningNotices(5, nil, D), 0)
	end)

	t.test("morningNotices: the new tier's plan is in km (Config.Flight)", function()
		local D = {
			DaysPerTier = 3,
			NoticeDelaySeconds = 3,
			NoticeSeconds = 7,
			Tiers = {
				{ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 },
				{ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 },
			},
		}
		local list = EconomyServer.morningNotices(4, nil, D, { KmPerMJ = 10 })
		expect.truthy(string.find(list[1].Text, "Plan ~440,000 km", 1, true) ~= nil)
	end)

	-- addEnergy: every tick the energy goes into the day's quota and moves the ship (Shared.Flight);
	-- after the evening (the day closed) neither counts, so km and the quota always match.

	local ECON = { MoneyPerMegajoule = 0.01, StartMoney = 0, QuotaRounding = 100, ShortfallFineMultiplier = 2,
		Difficulty = { DaysPerTier = 3, QuotaSpread = 0, Tiers = { { Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0, Quota = 35000, MandatoryPicks = 1 } } } }
	local FLIGHT = { KmPerMJ = 10 }

	t.test("addEnergy: the quota and the ship both get the energy", function()
		local Economy = require(game:GetService("ReplicatedStorage").Shared.Economy)
		local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
		local state, flight = Economy.newState(ECON), Flight.newState()
		expect.equal(EconomyServer.addEnergy(state, flight, 60, FLIGHT), 600)
		expect.equal(state.Energy, 60)
		expect.equal(flight.Distance, 600)
		expect.equal(flight.CycleDistance, 600)
	end)

	t.test("addEnergy: nothing after the evening, nothing for broken energy", function()
		local Economy = require(game:GetService("ReplicatedStorage").Shared.Economy)
		local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
		local state, flight = Economy.newState(ECON), Flight.newState()
		EconomyServer.addEnergy(state, flight, 10, FLIGHT)
		Economy.closeDay(state, ECON, 0)
		expect.equal(EconomyServer.addEnergy(state, flight, 60, FLIGHT), 0)
		expect.equal(state.Energy, 10)
		expect.equal(flight.Distance, 100)
		expect.equal(EconomyServer.addEnergy(Economy.newState(ECON), flight, -5, FLIGHT), 0)
		expect.equal(flight.Distance, 100)
	end)

	-- morningFlight: day 1 is a new mission (back at Earth), any other morning a new cycle
	t.test("morningFlight: a new mission on day 1, a new cycle otherwise", function()
		local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
		local flight = Flight.newState()
		Flight.addEnergy(flight, 100, FLIGHT)
		local cycle = EconomyServer.morningFlight(flight, 2)
		expect.equal(cycle.Distance, 1000)
		expect.equal(cycle.CycleDistance, 0)
		Flight.addEnergy(cycle, 10, FLIGHT)
		local fresh = EconomyServer.morningFlight(cycle, 1)
		expect.equal(fresh.Distance, 0)
		expect.equal(fresh.CycleDistance, 0)
	end)
end
