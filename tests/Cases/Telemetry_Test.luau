-- Tests for ReplicatedStorage.Shared.Telemetry: alarm levels and the Control Room dashboard rows.
return function(t)
	local Telemetry = require(game:GetService("ReplicatedStorage").Shared.Telemetry)
	local expect = t.expect

	local HIGH = { Warning = 600, Danger = 800, BadWhen = "High" }
	local LOW = { Warning = 30, Danger = 10, BadWhen = "Low" }
	local NONE = {}

	-- getLevel: "too high is bad" stats (temperature, radiation, pressure)

	t.test("getLevel High: below warning is Normal", function()
		expect.equal(Telemetry.getLevel(599, HIGH), "Normal")
	end)

	t.test("getLevel High: warning threshold itself is Warning", function()
		expect.equal(Telemetry.getLevel(600, HIGH), "Warning")
		expect.equal(Telemetry.getLevel(799, HIGH), "Warning")
	end)

	t.test("getLevel High: danger threshold and above is Danger", function()
		expect.equal(Telemetry.getLevel(800, HIGH), "Danger")
		expect.equal(Telemetry.getLevel(5000, HIGH), "Danger")
	end)

	-- getLevel: "too low is bad" stats (fuel)

	t.test("getLevel Low: above warning is Normal", function()
		expect.equal(Telemetry.getLevel(31, LOW), "Normal")
	end)

	t.test("getLevel Low: warning and danger thresholds", function()
		expect.equal(Telemetry.getLevel(30, LOW), "Warning")
		expect.equal(Telemetry.getLevel(11, LOW), "Warning")
		expect.equal(Telemetry.getLevel(10, LOW), "Danger")
		expect.equal(Telemetry.getLevel(0, LOW), "Danger")
		expect.equal(Telemetry.getLevel(-5, LOW), "Danger")
	end)

	-- Stats without thresholds (power) never raise an alarm.
	t.test("getLevel without thresholds is always Normal", function()
		expect.equal(Telemetry.getLevel(0, NONE), "Normal")
		expect.equal(Telemetry.getLevel(1e9, NONE), "Normal")
	end)

	-- A missing or broken reading must not look "fine".
	t.test("getLevel on missing or non-number value is Unknown", function()
		expect.equal(Telemetry.getLevel(nil, HIGH), "Unknown")
		expect.equal(Telemetry.getLevel("700", HIGH), "Unknown")
		expect.equal(Telemetry.getLevel(0 / 0, HIGH), "Unknown")
	end)

	t.test("getLevel throws without limits", function()
		expect.throws(function()
			Telemetry.getLevel(1, nil)
		end)
	end)

	-- formatValue

	t.test("formatValue rounds to the given decimals and adds the unit", function()
		expect.equal(Telemetry.formatValue(523.6, "°C", 0), "524 °C")
		expect.equal(Telemetry.formatValue(0.25, "mSv/h", 2), "0.25 mSv/h")
		expect.equal(Telemetry.formatValue(0, "%", 0), "0 %")
	end)

	t.test("formatValue shows -- for a missing or broken reading", function()
		expect.equal(Telemetry.formatValue(nil, "°C", 0), "--")
		expect.equal(Telemetry.formatValue(0 / 0, "°C", 0), "--")
		expect.equal(Telemetry.formatValue("hot", "°C", 0), "--")
	end)

	-- buildDashboard

	local LIMITS = {
		Temperature = HIGH,
		Radiation = { Warning = 5, Danger = 20, BadWhen = "High" },
		Fuel = LOW,
		Power = NONE,
		Pressure = { Warning = 180, Danger = 200, BadWhen = "High" },
	}

	-- The Control Room shows four stats, always in the same order. Radiation is not on it:
	-- players feel it on their own bar, and the reactor hall terminal still shows the reading.
	t.test("buildDashboard has the four stats in fixed order, without radiation", function()
		local rows = Telemetry.buildDashboard({}, LIMITS)
		expect.equal(#rows, 4)
		local names = {}
		for i, row in rows do
			names[i] = row.Stat
		end
		expect.deepEqual(names, { "Temperature", "Fuel", "Power", "Pressure" })
	end)

	t.test("buildDashboard fills text and level from the state", function()
		local rows = Telemetry.buildDashboard(
			{ Temperature = 650, Radiation = 1, Fuel = 5, Power = 120, Pressure = 150 },
			LIMITS
		)
		expect.equal(rows[1].Label, "TEMP")
		expect.equal(rows[1].Text, "650 °C")
		expect.equal(rows[1].Level, "Warning")
		expect.equal(rows[2].Level, "Danger")
		expect.equal(rows[3].Level, "Normal")
		expect.equal(rows[4].Level, "Normal")
	end)

	-- A radiation alarm must not color the Control Room status any more.
	t.test("buildDashboard ignores a radiation alarm", function()
		local rows = Telemetry.buildDashboard({ Temperature = 300, Radiation = 50, Fuel = 100, Power = 0, Pressure = 150 }, LIMITS)
		expect.equal(Telemetry.worstLevel(rows), "Normal")
	end)

	t.test("buildDashboard shows missing stats as -- / Unknown", function()
		local rows = Telemetry.buildDashboard({ Temperature = 300 }, LIMITS)
		expect.equal(rows[2].Text, "--")
		expect.equal(rows[2].Level, "Unknown")
	end)

	t.test("buildDashboard throws without limits for a stat", function()
		expect.throws(function()
			Telemetry.buildDashboard({}, { Temperature = HIGH })
		end)
	end)

	-- worstLevel: the header of the monitor shows the worst row.

	t.test("worstLevel picks the most serious level", function()
		local function rows(...)
			local list = {}
			for i, level in { ... } do
				list[i] = { Level = level }
			end
			return list
		end
		expect.equal(Telemetry.worstLevel(rows("Normal", "Normal")), "Normal")
		expect.equal(Telemetry.worstLevel(rows("Normal", "Warning", "Normal")), "Warning")
		expect.equal(Telemetry.worstLevel(rows("Warning", "Danger", "Unknown")), "Danger")
		expect.equal(Telemetry.worstLevel(rows("Normal", "Unknown")), "Unknown")
	end)

	t.test("worstLevel of no rows is Normal", function()
		expect.equal(Telemetry.worstLevel({}), "Normal")
	end)
end
