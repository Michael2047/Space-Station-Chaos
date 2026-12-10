--!strict
-- The end of a shift and its end screen. Pure logic, no services. Numbers: Config.Shift.
-- No goal day (user, 2026-12-07): the shift goes on until it is lost.
-- Lost by a meltdown, when everyone is dead (and nobody revived) or by bankruptcy (the evening's
-- fines not paid off in time: Shared.Bankruptcy). The end screen (ShiftController) shows GAME OVER,
-- what happened, TOTAL DISTANCE, the money and the personal record (no line per day: a shift can be
-- long), then PLAY AGAIN / EXIT TO LOBBY.
-- A new shift starts when everyone still in the server pressed PLAY AGAIN (allVoted).
-- Space Station Chaos (user, 2026-12-10): the score is the distance from Earth (Shared.Flight): the
-- end screen shows TOTAL DISTANCE instead of the days survived and the record in km. One more way
-- to lose: OutOfFuel (FlightServer: no fuel, no spare cell, no money for one).

local Economy = require(script.Parent.Economy)
local Flight = require(script.Parent.Flight)

export type Reason = "Meltdown" | "AllDead" | "Bankrupt" | "OutOfFuel"
-- One day of the shift (DayServer keeps them, for TOTAL). Unfinished: the day the shift was lost on.
export type DayEntry = {
	Day: number,
	Energy: number, -- MJ
	Quota: number, -- MJ
	Earned: number, -- Power Money
	Fine: number,
	MandatoryDone: number,
	MandatoryTotal: number,
	OptionalDone: number,
	OptionalTotal: number,
	Unfinished: boolean,
}
export type Totals = { Energy: number, Earned: number, Fines: number }
-- What the end screen gets (DayEvent "RoundOver"). Best / NewRecord only with saved data.
export type Result = {
	Reason: Reason,
	Day: number, -- the day it ended on
	Days: { DayEntry },
	Distance: number, -- km from Earth the mission got (the score)
	Best: number?, -- the player's record, km
	NewRecord: boolean?,
}
-- Stamp: a red stamp across the panel (bankruptcy only).
export type Summary = { Title: string, Subtitle: string, Lines: { string }, Stamp: string? }

local Shift = {}

local function isCount(v: any): boolean
	return type(v) == "number" and v == v and v >= 0 and v ~= math.huge
end

local function count(v: any): number
	return if isCount(v) then v else 0
end

-- `day` is the day the shift ended on. Bankruptcy comes in the evening, after the day was lived
-- through: it counts. A meltdown or everyone dead happens during the day: it does not.
function Shift.daysSurvived(day: any, reason: any): number
	if not isCount(day) then
		return 0
	end
	local d = math.floor(day)
	return if reason == "Bankrupt" then d else math.max(0, d - 1)
end

-- summary: a day summary (DayTasks.summarize + Economy.closeDay: Energy, Quota, Earned, Fine).
function Shift.dayEntry(day: number, summary: any, unfinished: boolean): DayEntry
	local s = if type(summary) == "table" then summary else {}
	return {
		Day = day,
		Energy = count(s.Energy),
		Quota = count(s.Quota),
		Earned = count(s.Earned),
		Fine = count(s.Fine),
		MandatoryDone = count(s.MandatoryDone),
		MandatoryTotal = count(s.MandatoryTotal),
		OptionalDone = count(s.OptionalDone),
		OptionalTotal = count(s.OptionalTotal),
		Unfinished = unfinished,
	}
end

-- The unfinished day adds its energy only: its money is never paid.
function Shift.totals(days: any): Totals
	local tot = { Energy = 0, Earned = 0, Fines = 0 }
	if type(days) ~= "table" then
		return tot
	end
	for _, e in days do
		if type(e) == "table" then
			tot.Energy += count(e.Energy)
			if not e.Unfinished then
				tot.Earned += count(e.Earned)
				tot.Fines += count(e.Fine)
			end
		end
	end
	return tot
end

-- The mission's money: "EARNED  +5,340   fines -300" (the energy is the distance line now).
function Shift.totalLine(tot: Totals): string
	-- columns (monospaced font): label 8, money 9
	local line = string.format("%-8s%-9s", "EARNED", "+" .. Economy.formatMoney(tot.Earned))
	if tot.Fines > 0 then
		return line .. "fines -" .. Economy.formatMoney(tot.Fines)
	end
	return (line:gsub("%s+$", ""))
end

-- The score: "TOTAL DISTANCE: 482,000 km".
function Shift.distanceLine(km: any): string
	return "TOTAL DISTANCE: " .. Flight.formatDistance(km)
end

-- Title and the line under it. `day`: the day the shift ended on.
function Shift.headline(reason: any, day: any): (string, string)
	if not isCount(day) then
		return "GAME OVER", ""
	end
	if reason == "Meltdown" then
		return "GAME OVER", string.format("Engine exploded on cycle %d", day)
	elseif reason == "AllDead" then
		return "GAME OVER", string.format("Everyone died on cycle %d", day)
	elseif reason == "Bankrupt" then
		return "SHIP BANKRUPT", string.format("Recalled on cycle %d: the debt was not paid", day)
	elseif reason == "OutOfFuel" then
		return "GAME OVER", string.format("Out of fuel on cycle %d", day)
	end
	return "GAME OVER", ""
end

-- The whole end screen. `result` comes over the network: anything may be missing.
function Shift.summaryLines(result: any): Summary
	if type(result) ~= "table" then
		return { Title = "GAME OVER", Subtitle = "", Lines = {} }
	end
	local title, subtitle = Shift.headline(result.Reason, result.Day)
	local list = if type(result.Days) == "table" then result.Days else {}
	local lines = { Shift.distanceLine(result.Distance), "" }
	table.insert(lines, Shift.totalLine(Shift.totals(list)))
	if isCount(result.Best) then
		local best = math.floor(result.Best)
		if result.NewRecord == true and best > 0 then
			table.insert(lines, "NEW RECORD: " .. Flight.formatDistance(best) .. "!")
		else
			table.insert(lines, "Your best: " .. Flight.formatDistance(best))
		end
	end
	local stamp = if result.Reason == "Bankrupt" then "BANKRUPT" else nil
	return { Title = title, Subtitle = subtitle, Lines = lines, Stamp = stamp }
end

-- The first `shown` lines (they appear one by one).
function Shift.visibleText(lines: { string }, shown: number): string
	local n = math.clamp(math.floor(shown), 0, #lines)
	return table.concat(lines, "\n", 1, n)
end

function Shift.revealSeconds(lineCount: number, step: number): number
	return math.max(0, lineCount) * step
end

-- When nobody choosing ends the end screen: the game-over scene's intro (GameOverScene.introSeconds),
-- the lines appearing one by one, then DecisionSeconds to choose.
function Shift.endsAt(now: number, lineCount: number, introSeconds: number, cfg: any): number
	return now + introSeconds + Shift.revealSeconds(lineCount, cfg.RevealStepSeconds) + cfg.DecisionSeconds
end

-- PLAY AGAIN votes (by UserId) of the players still here.
function Shift.countVotes(votes: { [number]: boolean }, userIds: { number }): number
	local n = 0
	for _, id in userIds do
		if votes[id] then
			n += 1
		end
	end
	return n
end

function Shift.allVoted(votes: { [number]: boolean }, userIds: { number }): boolean
	return #userIds > 0 and Shift.countVotes(votes, userIds) == #userIds
end

function Shift.voteText(voted: number, total: number): string
	return string.format("Waiting for the crew %d/%d", voted, total)
end

-- Under the buttons. toLobby: false in Studio / without a lobby (a new shift starts instead).
function Shift.timeoutText(secondsLeft: any, toLobby: boolean): string
	if type(secondsLeft) ~= "number" or secondsLeft ~= secondsLeft then
		return ""
	end
	local s = math.max(0, math.ceil(secondsLeft))
	return if toLobby then string.format("Back to the lobby in %d s", s) else string.format("New mission in %d s", s)
end

return Shift
