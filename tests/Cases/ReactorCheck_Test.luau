-- Tests for ReplicatedStorage.Shared.ReactorCheck: the "Check the reactor" checklist. The monitor
-- shows reactor readings; 0..MaxFaults sensors lie (show a value outside the norm). The player
-- marks every row OK or WARN; a wrong checklist heats the reactor.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ReactorCheck = require(game:GetService("ReplicatedStorage").Shared.ReactorCheck)
	local expect = t.expect

	-- small round numbers, easy to check by hand
	local CFG = {
		UseRange = 8,
		HeatPenalty = 40,
		WrongCooldown = 2,
		NormsUntilDay = 2,
		MaxFaults = 2,
		FaultMargin = { Min = 0.1, Max = 0.3 },
		HallPosterFromPlayers = 2,
		Stats = {
			{ Stat = "Temperature", FromDay = 1 },
			{ Stat = "Pressure", FromDay = 1 },
			{ Stat = "Radiation", FromDay = 1 },
			{ Stat = "Fuel", FromDay = 3 },
			{ Stat = "Power", FromDay = 5 },
		},
		Norms = {
			Temperature = { Max = 600 },
			Pressure = { Max = 180 },
			Radiation = { Max = 5 },
			Fuel = { Min = 30 },
			Power = { Max = 200 },
		},
	}
	local CALM = { Temperature = 440, Pressure = 152, Radiation = 1.1, Fuel = 70, Power = 120 }

	local function rolls(list: { number }): () -> number
		local i = 0
		return function(): number
			i = math.min(i + 1, #list)
			return list[i]
		end
	end

	-- statsForDay: 3 rows on day 1, Fuel from day 3, Power from day 5

	t.test("statsForDay adds rows on later days", function()
		expect.deepEqual(ReactorCheck.statsForDay(1, CFG), { "Temperature", "Pressure", "Radiation" })
		expect.deepEqual(ReactorCheck.statsForDay(2, CFG), { "Temperature", "Pressure", "Radiation" })
		expect.deepEqual(ReactorCheck.statsForDay(3, CFG), { "Temperature", "Pressure", "Radiation", "Fuel" })
		expect.deepEqual(ReactorCheck.statsForDay(5, CFG), { "Temperature", "Pressure", "Radiation", "Fuel", "Power" })
		expect.equal(#ReactorCheck.statsForDay(40, CFG), 5)
	end)

	t.test("statsForDay treats a broken day as day 1", function()
		for _, day in { 0, -3, nil :: any, 0 / 0, "5" :: any } do
			expect.equal(#ReactorCheck.statsForDay(day, CFG), 3)
		end
	end)

	-- showNorms: the norm is written next to each row on the first days only

	t.test("showNorms is on until NormsUntilDay, then off", function()
		expect.truthy(ReactorCheck.showNorms(1, CFG))
		expect.truthy(ReactorCheck.showNorms(2, CFG))
		expect.falsy(ReactorCheck.showNorms(3, CFG))
		expect.falsy(ReactorCheck.showNorms(10, CFG))
		expect.truthy(ReactorCheck.showNorms(nil, CFG)) -- broken day = day 1
	end)

	-- isAbnormal: outside the norm; the limit itself already counts (like the dashboard)

	t.test("isAbnormal: a Max norm is broken at and above the limit", function()
		expect.falsy(ReactorCheck.isAbnormal("Temperature", 599, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Temperature", 600, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Temperature", 900, CFG))
	end)

	t.test("isAbnormal: a Min norm is broken at and below the limit", function()
		expect.falsy(ReactorCheck.isAbnormal("Fuel", 31, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Fuel", 30, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Fuel", 0, CFG))
	end)

	t.test("isAbnormal: a missing or broken reading is abnormal", function()
		expect.truthy(ReactorCheck.isAbnormal("Temperature", nil, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Temperature", 0 / 0, CFG))
		expect.truthy(ReactorCheck.isAbnormal("Temperature", "440" :: any, CFG))
	end)

	t.test("isAbnormal: a stat with no norm is never abnormal", function()
		expect.falsy(ReactorCheck.isAbnormal("Unknown", 1e9, CFG))
	end)

	-- shownValue: rows are judged by what the player sees (the rounded number)

	t.test("shownValue rounds like the screen shows it", function()
		expect.equal(ReactorCheck.shownValue("Temperature", 599.6), 600)
		expect.equal(ReactorCheck.shownValue("Temperature", 599.4), 599)
		expect.near(ReactorCheck.shownValue("Radiation", 4.996), 5)
		expect.near(ReactorCheck.shownValue("Radiation", 1.234), 1.23)
		expect.equal(ReactorCheck.shownValue("Fuel", 30.4), 30)
		expect.equal(ReactorCheck.shownValue("Temperature", nil), nil)
		expect.equal(ReactorCheck.shownValue("Temperature", 0 / 0), nil)
	end)

	-- fakeValue: a lying sensor shows a value FaultMargin beyond the norm

	t.test("fakeValue goes above a Max norm by FaultMargin", function()
		expect.near(ReactorCheck.fakeValue("Temperature", 0, CFG), 660) -- +10 %
		expect.near(ReactorCheck.fakeValue("Temperature", 0.999999, CFG), 780, 0.01) -- +30 %
		expect.near(ReactorCheck.fakeValue("Temperature", 0.5, CFG), 720)
	end)

	t.test("fakeValue goes below a Min norm by FaultMargin", function()
		expect.near(ReactorCheck.fakeValue("Fuel", 0, CFG), 27)
		expect.near(ReactorCheck.fakeValue("Fuel", 0.999999, CFG), 21, 0.01)
	end)

	t.test("fakeValue is always abnormal on screen", function()
		local rng = Random.new(5)
		for _ = 1, 200 do
			for _, stat in { "Temperature", "Pressure", "Radiation", "Fuel", "Power" } do
				local value = ReactorCheck.shownValue(stat, ReactorCheck.fakeValue(stat, rng:NextNumber(), CFG))
				expect.truthy(ReactorCheck.isAbnormal(stat, value, CFG))
			end
		end
	end)

	-- newRows: real readings, with 0..MaxFaults of them replaced by lying sensors

	t.test("newRows with no faults shows the real readings", function()
		-- first roll picks the fault count: 0 -> no faults
		local rows = ReactorCheck.newRows(CALM, ReactorCheck.statsForDay(1, CFG), CFG, rolls({ 0 }))
		expect.equal(#rows, 3)
		expect.equal(rows[1].Stat, "Temperature")
		expect.equal(rows[1].Value, 440)
		expect.falsy(rows[1].Abnormal)
		expect.equal(rows[2].Value, 152)
		expect.near(rows[3].Value, 1.1)
		for _, row in rows do
			expect.falsy(row.Abnormal)
		end
	end)

	t.test("newRows marks a truly dangerous reading abnormal", function()
		local hot = table.clone(CALM)
		hot.Temperature = 700
		local rows = ReactorCheck.newRows(hot, ReactorCheck.statsForDay(1, CFG), CFG, rolls({ 0 }))
		expect.truthy(rows[1].Abnormal)
		expect.falsy(rows[2].Abnormal)
	end)

	t.test("newRows fakes MaxFaults different rows at most", function()
		-- 0.99 -> 2 faults; then rows 1 and 1 again (moves on to another row), then their values
		local rows = ReactorCheck.newRows(CALM, ReactorCheck.statsForDay(1, CFG), CFG, rolls({ 0.99, 0, 0, 0.5 }))
		local abnormal = 0
		for _, row in rows do
			abnormal += if row.Abnormal then 1 else 0
		end
		expect.equal(abnormal, 2)
		local rng = Random.new(11)
		for _ = 1, 200 do
			local r = ReactorCheck.newRows(CALM, ReactorCheck.statsForDay(5, CFG), CFG, rng)
			local count = 0
			for _, row in r do
				count += if row.Abnormal then 1 else 0
				expect.equal(row.Abnormal, ReactorCheck.isAbnormal(row.Stat, row.Value, CFG))
			end
			expect.truthy(count <= CFG.MaxFaults)
		end
	end)

	t.test("newRows: a missing reading shows as a fake (abnormal) one", function()
		local rows = ReactorCheck.newRows({}, { "Temperature" }, CFG, rolls({ 0, 0.5 }))
		expect.equal(#rows, 1)
		expect.truthy(type(rows[1].Value) == "number")
		expect.truthy(rows[1].Abnormal)
	end)

	t.test("newRows never fakes more rows than there are", function()
		local rows = ReactorCheck.newRows(CALM, { "Temperature" }, CFG, rolls({ 0.99, 0, 0.5 }))
		expect.equal(#rows, 1)
		expect.truthy(rows[1].Abnormal)
	end)

	-- judge: every row needs the right mark

	local ROWS = {
		{ Stat = "Temperature", Value = 440, Abnormal = false },
		{ Stat = "Pressure", Value = 200, Abnormal = true },
		{ Stat = "Radiation", Value = 1.1, Abnormal = false },
	}

	t.test("judge: all marks right", function()
		local right, wrong = ReactorCheck.judge(ROWS, { "OK", "WARN", "OK" })
		expect.truthy(right)
		expect.equal(wrong, 0)
	end)

	t.test("judge counts the wrong marks", function()
		local right, wrong = ReactorCheck.judge(ROWS, { "WARN", "OK", "OK" })
		expect.falsy(right)
		expect.equal(wrong, 2)
	end)

	t.test("judge: a missing or junk mark is wrong", function()
		local right, wrong = ReactorCheck.judge(ROWS, { "OK", "WARN" })
		expect.falsy(right)
		expect.equal(wrong, 1)
		right, wrong = ReactorCheck.judge(ROWS, { "OK", true :: any, "ok" })
		expect.falsy(right)
		expect.equal(wrong, 2)
		right, wrong = ReactorCheck.judge(ROWS, nil :: any)
		expect.falsy(right)
		expect.equal(wrong, 3)
		right = ReactorCheck.judge(ROWS, "OK" :: any)
		expect.falsy(right)
	end)

	t.test("judge of no rows is never right (nothing was checked)", function()
		expect.falsy((ReactorCheck.judge({}, {})))
	end)

	-- what the window and the poster show

	t.test("normText says the norm with its unit", function()
		expect.equal(ReactorCheck.normText("Temperature", CFG), "norm: below 600 °C")
		expect.equal(ReactorCheck.normText("Fuel", CFG), "norm: above 30 %")
		expect.equal(ReactorCheck.normText("Radiation", CFG), "norm: below 5.00 mSv/h")
	end)

	t.test("rowsForClient: labels, values, norms only when asked, no answers", function()
		local view = ReactorCheck.rowsForClient(ROWS, true, CFG)
		expect.equal(#view, 3)
		expect.equal(view[1].Label, "TEMP")
		expect.equal(view[1].Text, "440 °C")
		expect.equal(view[1].Norm, "norm: below 600 °C")
		expect.equal(view[2].Text, "200 bar")
		expect.equal(view[3].Text, "1.10 mSv/h")
		expect.equal(view[1].Abnormal, nil) -- the client must not know the answer
		local hidden = ReactorCheck.rowsForClient(ROWS, false, CFG)
		expect.equal(hidden[1].Norm, nil)
	end)

	-- posterRows: one row per stat on the REACTOR NORMS poster (text, the limit over the bar, red side)

	t.test("posterRows: every stat in order with its norm and the limit over the bar's red zone", function()
		local rows = ReactorCheck.posterRows(CFG)
		expect.equal(#rows, 5)
		expect.equal(rows[1].Stat, "Temperature")
		expect.equal(rows[1].Text, "TEMP: below 600 °C")
		expect.equal(rows[1].Limit, "600 °C")
		expect.equal(rows[1].Side, "Max")
		expect.equal(rows[2].Text, "PRESSURE: below 180 bar")
		expect.equal(rows[2].Limit, "180 bar")
		expect.equal(rows[5].Stat, "Power")
		expect.equal(rows[5].Text, "POWER: below 200 MW")
		expect.equal(rows[5].Limit, "200 MW")
	end)

	t.test("posterRows: a norm too long for its row shows only the name, the limit is over the bar", function()
		local rows = ReactorCheck.posterRows(CFG)
		expect.equal(rows[3].Text, "RADIATION:") -- "RADIATION: below 5.00 mSv/h" is too long
		expect.equal(rows[3].Limit, "5.00 mSv/h")
		for _, row in rows do
			expect.truthy(utf8.len(row.Text) <= ReactorCheck.POSTER_ROW_CHARS)
		end
	end)

	t.test("posterRows: a minimum (fuel) has its red zone on the left and no limit over the bar", function()
		local rows = ReactorCheck.posterRows(CFG)
		expect.equal(rows[4].Stat, "Fuel")
		expect.equal(rows[4].Text, "FUEL: above 30 %")
		expect.equal(rows[4].Side, "Min")
		expect.equal(rows[4].Limit, nil)
	end)

	t.test("posterRows skips a stat without a norm", function()
		local cfg = table.clone(CFG)
		cfg.Stats = { { Stat = "Temperature", FromDay = 1 }, { Stat = "Mystery", FromDay = 1 } }
		local rows = ReactorCheck.posterRows(cfg)
		expect.equal(#rows, 1)
		expect.equal(rows[1].Stat, "Temperature")
	end)

	-- posterSpot: alone the norms hang by the monitor, a crew finds them in the reactor hall

	t.test("posterSpot: Monitor for one player, Hall for two and more", function()
		expect.equal(ReactorCheck.posterSpot(1, CFG), "Monitor")
		expect.equal(ReactorCheck.posterSpot(0, CFG), "Monitor")
		expect.equal(ReactorCheck.posterSpot(2, CFG), "Hall")
		expect.equal(ReactorCheck.posterSpot(4, CFG), "Hall")
	end)

	-- the user's choice (2026-12-01): the poster always hangs in the control room, whatever the crew
	t.test("posterSpot with the game's config: always by the monitor", function()
		local real = require(game:GetService("ReplicatedStorage").Shared.Config).ReactorCheck
		for _, count in { 0, 1, 2, 4, 10 } do
			expect.equal(ReactorCheck.posterSpot(count, real), "Monitor")
		end
	end)

	-- canSubmit: a pause after a wrong checklist (a cheating client can't heat the core fast)

	t.test("canSubmit waits WrongCooldown after a wrong checklist", function()
		expect.truthy(ReactorCheck.canSubmit(nil, 100, CFG))
		expect.falsy(ReactorCheck.canSubmit(100, 101.9, CFG))
		expect.truthy(ReactorCheck.canSubmit(100, 102, CFG))
	end)

	-- the real numbers

	t.test("Config.ReactorCheck uses the dashboard and grid limits", function()
		local cfg = Config.ReactorCheck
		expect.equal(cfg.Norms.Temperature.Max, Config.Reactor.Temperature.Warning)
		expect.equal(cfg.Norms.Pressure.Max, Config.Reactor.Pressure.Warning)
		expect.equal(cfg.Norms.Radiation.Max, Config.Reactor.Radiation.Warning)
		expect.equal(cfg.Norms.Fuel.Min, Config.Reactor.Fuel.Warning)
		expect.equal(cfg.Norms.Power.Max, Config.Power.OverloadPower)
		expect.truthy(cfg.HeatPenalty > 0 and cfg.WrongCooldown > 0 and cfg.UseRange > 0)
		expect.truthy(cfg.FaultMargin.Min > 0 and cfg.FaultMargin.Max >= cfg.FaultMargin.Min)
		for _, entry in cfg.Stats do
			expect.truthy(cfg.Norms[entry.Stat] ~= nil)
		end
	end)

	t.test("a calm reactor passes the real checklist", function()
		local rows = ReactorCheck.newRows(CALM, ReactorCheck.statsForDay(5, Config.ReactorCheck), Config.ReactorCheck, rolls({ 0 }))
		for _, row in rows do
			expect.falsy(row.Abnormal)
		end
	end)
end
