--!strict
-- Day cycle rules: the day timer, bedtime, ending the day, texts for players. Pure logic; the only
-- service is HttpService for JSON (text conversion only, no web requests).
-- A day: Work (timer counts down to 0:00) -> Bedtime (beds open for Config.Day.BedtimeSeconds) -> Over.

local HttpService = game:GetService("HttpService")

export type Phase = "Work" | "Bedtime" | "Over"
export type BedDecision = "Ok" | "GetUp" | "TooEarly" | "Occupied" | "AlreadyInBed" | "Busy"

local DayCycle = {}

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v
end

-- dayEndsAt / bedtimeEndsAt are server times.
function DayCycle.phase(now: number, dayEndsAt: number, bedtimeEndsAt: number): Phase
	if now < dayEndsAt then
		return "Work"
	elseif now < bedtimeEndsAt then
		return "Bedtime"
	end
	return "Over"
end

-- player presses a bed. occupant = who lies in this bed; inBed = player already lies somewhere.
function DayCycle.canLieDown(bedtime: boolean, occupant: any, player: any, inBed: boolean, changingDay: boolean?): BedDecision
	if changingDay then
		return "Busy"
	end
	if occupant ~= nil and occupant == player then
		return "GetUp"
	end
	if occupant ~= nil then
		return "Occupied"
	end
	if inBed then
		return "AlreadyInBed"
	end
	if not bedtime then
		return "TooEarly"
	end
	return "Ok"
end

-- At bedtime: the day ends when every living player sleeps, or when bedtime runs out.
function DayCycle.shouldEndDay(sleepingCount: number, aliveCount: number, now: number, bedtimeEndsAt: number): boolean
	if now >= bedtimeEndsAt then
		return true
	end
	return aliveCount > 0 and sleepingCount >= aliveCount
end

-- Living players who were not in a bed when the day ended. sleepers: set of players in beds.
function DayCycle.tiredPlayers<P>(alive: { P }, sleepers: { [P]: any }): { P }
	local tired = {}
	for _, player in alive do
		if not sleepers[player] then
			table.insert(tired, player)
		end
	end
	return tired
end

-- A task as the HUD sees it (who did it stays on the corkboard only).
export type ShownTask = { Id: string?, Title: string, Mandatory: boolean, Done: boolean, Progress: string? }

-- The day's tasks for clients, as one text attribute (DayState.Tasks).
-- progress: optional text by task id (e.g. the cycle's distance "120,000 / 350,000 km").
function DayCycle.encodeTasks(tasks: { any }, progress: { [string]: string }?): string
	local list = {}
	for _, task in tasks do
		table.insert(list, {
			Id = task.Id, -- the minimap shows where to do it
			Title = task.Title,
			Mandatory = task.Mandatory == true,
			Done = task.Done == true,
			Progress = progress and progress[task.Id] or nil,
		})
	end
	return HttpService:JSONEncode(list)
end

-- Reads DayState.Tasks back; anything broken gives an empty list (never trust the input).
function DayCycle.decodeTasks(text: any): { ShownTask }
	local list = {}
	if type(text) ~= "string" then
		return list
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
	if not ok or type(data) ~= "table" or data[1] == nil and next(data) ~= nil then
		return list
	end
	for _, entry in data do
		if type(entry) == "table" and type(entry.Title) == "string" then
			table.insert(list, {
				Id = if type(entry.Id) == "string" then entry.Id else nil,
				Title = entry.Title,
				Mandatory = entry.Mandatory == true,
				Done = entry.Done == true,
				Progress = if type(entry.Progress) == "string" then entry.Progress else nil,
			})
		end
	end
	return list
end

-- Days fully survived: 0 on day 1, one more every morning (broken input: 0).
function DayCycle.daysSurvived(day: any): number
	if not isNumber(day) or math.abs(day) == math.huge then
		return 0
	end
	return math.max(0, math.floor(day) - 1)
end

-- The calendar on the living quarters wall.
function DayCycle.calendarText(day: any): string
	return "CYCLES SURVIVED\n" .. DayCycle.daysSurvived(day)
end

-- Seconds as M:SS, rounded up (0:00 only when the time is really over).
function DayCycle.formatClock(seconds: any): string
	if not isNumber(seconds) or math.abs(seconds) == math.huge then
		return "--:--"
	end
	local s = math.max(0, math.ceil(seconds - 1e-9))
	return string.format("%d:%02d", s // 60, s % 60)
end

-- The timer in the top center of the screen. Empty while the times are unknown (day changing).
-- frozenSeconds: a training day stands still (DayState.DayFrozenSeconds): shown as it is.
function DayCycle.timerText(now: number, dayEndsAt: any, bedtimeEndsAt: any, frozenSeconds: any?): string
	if not isNumber(dayEndsAt) or not isNumber(bedtimeEndsAt) then
		return if isNumber(frozenSeconds) then DayCycle.formatClock(frozenSeconds) else ""
	end
	if now < dayEndsAt then
		return DayCycle.formatClock(dayEndsAt - now)
	end
	return "BEDTIME! Go to bed  " .. DayCycle.formatClock(bedtimeEndsAt - now)
end

-- Under the timer while the local player is Tired. tiredUntil is a server time.
function DayCycle.tiredText(now: number, tiredUntil: any): string
	if not isNumber(tiredUntil) or tiredUntil <= now then
		return ""
	end
	return "TIRED: no sprint  " .. DayCycle.formatClock(tiredUntil - now)
end

-- The end-of-day screen is Shared.DaySummary (rows) and Client.DaySummaryController (the screen).

return DayCycle
