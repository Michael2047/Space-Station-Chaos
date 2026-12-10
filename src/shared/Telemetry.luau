--!strict
-- Reactor telemetry rules for the Control Room dashboard. Pure logic, no services.

export type Level = "Normal" | "Warning" | "Danger" | "Unknown"

export type StatLimits = {
	Warning: number?,
	Danger: number?,
	BadWhen: string?, -- "High" | "Low" | nil
}

export type Row = {
	Stat: string,
	Label: string,
	Text: string,
	Level: Level,
}

local Telemetry = {}

-- Order and look of the stats on the dashboard (display only; numbers are in Config.Reactor).
-- Radiation is not on the dashboard: players see their own radiation bar, and the reactor hall
-- terminal shows the reactor's reading.
Telemetry.STATS = table.freeze({ "Temperature", "Fuel", "Power", "Pressure" })
Telemetry.DISPLAY = table.freeze({
	Temperature = table.freeze({ Label = "TEMP", Unit = "°C", Decimals = 0 }),
	Radiation = table.freeze({ Label = "RADIATION", Unit = "mSv/h", Decimals = 2 }),
	Fuel = table.freeze({ Label = "FUEL", Unit = "%", Decimals = 0 }),
	Power = table.freeze({ Label = "POWER", Unit = "MW", Decimals = 0 }),
	Pressure = table.freeze({ Label = "PRESSURE", Unit = "bar", Decimals = 0 }),
})

local SEVERITY: { [Level]: number } = { Normal = 0, Warning = 1, Unknown = 2, Danger = 3 }

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value -- NaN is not equal to itself
end

function Telemetry.getLevel(value: any, limits: StatLimits): Level
	assert(type(limits) == "table", "limits are required")
	if not isNumber(value) then
		return "Unknown"
	end
	local warning, danger = limits.Warning, limits.Danger
	if limits.BadWhen == "High" and warning and danger then
		if value >= danger then
			return "Danger"
		elseif value >= warning then
			return "Warning"
		end
	elseif limits.BadWhen == "Low" and warning and danger then
		if value <= danger then
			return "Danger"
		elseif value <= warning then
			return "Warning"
		end
	end
	return "Normal"
end

function Telemetry.formatValue(value: any, unit: string, decimals: number): string
	if not isNumber(value) then
		return "--"
	end
	return string.format("%." .. decimals .. "f %s", value, unit)
end

-- state: current readings by stat name (missing ones show as --).
function Telemetry.buildDashboard(state: { [string]: any }, limits: { [string]: StatLimits }): { Row }
	local rows = {}
	for i, stat in Telemetry.STATS do
		local statLimits = limits[stat]
		assert(type(statLimits) == "table", "no limits for " .. stat)
		local display = Telemetry.DISPLAY[stat]
		local value = state[stat]
		rows[i] = {
			Stat = stat,
			Label = display.Label,
			Text = Telemetry.formatValue(value, display.Unit, display.Decimals),
			Level = Telemetry.getLevel(value, statLimits),
		}
	end
	return rows
end

-- Danger beats a broken sensor, a broken sensor beats a warning.
function Telemetry.worstLevel(rows: { { Level: Level } }): Level
	local worst: Level = "Normal"
	for _, row in rows do
		if SEVERITY[row.Level] > SEVERITY[worst] then
			worst = row.Level
		end
	end
	return worst
end

return Telemetry
