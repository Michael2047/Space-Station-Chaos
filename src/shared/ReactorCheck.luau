--!strict
-- The "Check the reactor" checklist minigame. The reactor monitor shows readings: the real ones,
-- but 0..MaxFaults sensors lie (show a value outside the norm). The player marks every row OK or
-- WARN; a reading outside its norm (a lying sensor or a truly bad one) is WARN. A wrong checklist
-- heats the reactor (ReactorCheckServer). Rows grow with the days; the norms are written next to
-- the rows only on the first days, later they hang on a poster.
-- Pure logic, no services; numbers: Config.ReactorCheck (cfg).

local Telemetry = require(script.Parent.Telemetry)

export type Row = { Stat: string, Value: number, Abnormal: boolean }
export type ClientRow = { Label: string, Text: string, Norm: string? }
export type Mark = "OK" | "WARN"

local ReactorCheck = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function validDay(day: any): number
	return if isFinite(day) and day >= 1 then math.floor(day) else 1
end

-- A roll is a Random or a function returning 0 <= n < 1 (tests pass their own numbers).
local function rollWith(roll: any): () -> number
	if typeof(roll) == "Random" then
		return function(): number
			return roll:NextNumber()
		end
	end
	return roll
end

-- The checklist rows on `day`, in the Config order.
function ReactorCheck.statsForDay(day: any, cfg: any): { string }
	local d = validDay(day)
	local stats = {}
	for _, entry in cfg.Stats do
		if d >= entry.FromDay then
			table.insert(stats, entry.Stat)
		end
	end
	return stats
end

-- The norms are written in the window on days 1..NormsUntilDay.
function ReactorCheck.showNorms(day: any, cfg: any): boolean
	return validDay(day) <= cfg.NormsUntilDay
end

-- Outside the norm (the limit itself counts, like the dashboard's Warning). A missing reading is
-- abnormal; a stat without a norm never is.
function ReactorCheck.isAbnormal(stat: string, value: any, cfg: any): boolean
	local norm = cfg.Norms[stat]
	if norm == nil then
		return false
	end
	if not isFinite(value) then
		return true
	end
	if norm.Max ~= nil and value >= norm.Max then
		return true
	end
	if norm.Min ~= nil and value <= norm.Min then
		return true
	end
	return false
end

local function decimals(stat: string): number
	local display = Telemetry.DISPLAY[stat]
	return if display then display.Decimals else 0
end

-- The number as the screen shows it (rounded to the stat's decimals); nil for a broken reading.
-- Rows are judged by this, so 599.6 °C shown as "600 °C" is already WARN.
function ReactorCheck.shownValue(stat: string, value: any): number?
	if not isFinite(value) then
		return nil
	end
	local scale = 10 ^ decimals(stat)
	return math.floor(value * scale + 0.5) / scale
end

-- What a lying sensor shows: FaultMargin (Min..Max share) beyond the norm. roll: 0 <= n < 1.
function ReactorCheck.fakeValue(stat: string, roll: number, cfg: any): number
	local norm = cfg.Norms[stat]
	local margin = cfg.FaultMargin.Min + roll * (cfg.FaultMargin.Max - cfg.FaultMargin.Min)
	if norm.Max ~= nil then
		return norm.Max * (1 + margin)
	end
	return norm.Min * (1 - margin)
end

-- The rows for a new checklist. readings: the real values by stat (FacilityState attributes).
-- Picks 0..MaxFaults different rows that lie; a missing real reading also shows a fake value.
function ReactorCheck.newRows(readings: { [string]: any }, stats: { string }, cfg: any, roll: any): { Row }
	local nextRoll = rollWith(roll)
	local faults = math.min(#stats, math.floor(nextRoll() * (cfg.MaxFaults + 1)))
	local lying: { [number]: boolean } = {}
	local candidates = {}
	for i = 1, #stats do
		candidates[i] = i
	end
	local fakes: { [number]: number } = {}
	for _ = 1, faults do
		local pick = 1 + math.min(#candidates - 1, math.floor(nextRoll() * #candidates))
		local index = table.remove(candidates, pick) :: number
		lying[index] = true
		fakes[index] = ReactorCheck.fakeValue(stats[index], nextRoll(), cfg)
	end
	local rows = {}
	for i, stat in stats do
		local value = if lying[i] then fakes[i] else readings[stat]
		local shown = ReactorCheck.shownValue(stat, value)
		if shown == nil then
			shown = ReactorCheck.shownValue(stat, ReactorCheck.fakeValue(stat, nextRoll(), cfg))
		end
		local v = shown :: number
		rows[i] = { Stat = stat, Value = v, Abnormal = ReactorCheck.isAbnormal(stat, v, cfg) }
	end
	return rows
end

-- answers: the player's marks by row ("OK" | "WARN"). Returns (all right, how many rows wrong);
-- a missing or junk mark is wrong. No rows = nothing checked = not right.
function ReactorCheck.judge(rows: { Row }, answers: any): (boolean, number)
	local marks = if type(answers) == "table" then answers else {}
	local wrong = 0
	for i, row in rows do
		local expected = if row.Abnormal then "WARN" else "OK"
		if marks[i] ~= expected then
			wrong += 1
		end
	end
	return #rows > 0 and wrong == 0, wrong
end

local function formatted(stat: string, value: number): string
	local display = Telemetry.DISPLAY[stat]
	return Telemetry.formatValue(value, display.Unit, display.Decimals)
end

-- "norm: below 600 °C" / "norm: above 30 %"
function ReactorCheck.normText(stat: string, cfg: any): string
	local norm = cfg.Norms[stat]
	if norm.Max ~= nil then
		return "norm: below " .. formatted(stat, norm.Max)
	end
	return "norm: above " .. formatted(stat, norm.Min)
end

-- What the client gets: labels and shown values, the norms when showNorms. Never the answers.
function ReactorCheck.rowsForClient(rows: { Row }, withNorms: boolean, cfg: any): { ClientRow }
	local view = {}
	for i, row in rows do
		view[i] = {
			Label = Telemetry.DISPLAY[row.Stat].Label,
			Text = formatted(row.Stat, row.Value),
			Norm = if withNorms then ReactorCheck.normText(row.Stat, cfg) else nil,
		}
	end
	return view
end

-- The REACTOR NORMS poster (NormsPoster draws it): a row per stat the checklist can ask about.
-- Text: "TEMP: below 600 °C", or only "RADIATION:" when that is longer than POSTER_ROW_CHARS (the
-- limit over the bar still gives the number). Side: where the bar's red zone is: "Max" at the right
-- end, "Min" (fuel) at the left. Limit: the number over the tick between green and red; a "Min"
-- row has none, it would sit under the row's own text (user's choice, 2026-12-09).
export type PosterRow = { Stat: string, Text: string, Limit: string?, Side: "Max" | "Min" }

ReactorCheck.POSTER_ROW_CHARS = 24

function ReactorCheck.posterRows(cfg: any): { PosterRow }
	local rows: { PosterRow } = {}
	for _, entry in cfg.Stats do
		local norm = cfg.Norms[entry.Stat]
		local display = Telemetry.DISPLAY[entry.Stat]
		if norm == nil or display == nil then
			continue
		end
		local text = display.Label .. ": " .. string.gsub(ReactorCheck.normText(entry.Stat, cfg), "^norm: ", "")
		if (utf8.len(text) or #text) > ReactorCheck.POSTER_ROW_CHARS then
			text = display.Label .. ":"
		end
		local isMax = norm.Max ~= nil
		table.insert(rows, {
			Stat = entry.Stat,
			Text = text,
			Limit = if isMax then formatted(entry.Stat, norm.Max) else nil,
			Side = if isMax then "Max" else "Min",
		})
	end
	return rows
end

-- Where the poster hangs: by the monitor, or in the reactor hall for a crew of cfg.HallPosterFromPlayers
-- or more. Without HallPosterFromPlayers (the game's config) it always hangs by the monitor.
function ReactorCheck.posterSpot(playerCount: number, cfg: any): "Monitor" | "Hall"
	local fromPlayers = cfg.HallPosterFromPlayers
	if type(fromPlayers) ~= "number" then
		return "Monitor"
	end
	return if playerCount >= fromPlayers then "Hall" else "Monitor"
end

-- After a wrong checklist the next one waits WrongCooldown seconds. lastWrong nil = never wrong.
function ReactorCheck.canSubmit(lastWrong: number?, now: number, cfg: any): boolean
	return lastWrong == nil or now - lastWrong >= cfg.WrongCooldown
end

return ReactorCheck
