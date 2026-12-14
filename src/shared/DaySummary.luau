--!strict
-- The end-of-day screen: what it shows and when (pure logic, no services; the screen itself is
-- DaySummaryController, numbers in Config.DaySummary).
-- Rows (user's list, 2026-12-02): mandatory tasks done? (tick / cross), optional tasks n/total, the
-- energy quota met? (required / flown, shown in km), the route (planets passed this cycle, the next
-- one; user 2026-12-10), the MVP (avatar face; no row when playing alone) and the
-- earnings of the day: energy money + waste sold + optional task rewards - the fine (missed quota
-- and missed mandatory tasks).
-- The summary comes over the network (DayEvent "DayEnd"): anything in it may be missing or broken.

local Economy = require(script.Parent.Economy)
local Flight = require(script.Parent.Flight)

export type Mvp = { Name: string, UserId: number, Points: number }
export type Earnings = { Energy: number, Sales: number, Tasks: number, Fine: number, Total: number }
export type View = {
	Day: number?,
	MandatoryOk: boolean,
	OptionalDone: number,
	OptionalTotal: number,
	Energy: number?, -- MJ produced; nil = no quota row
	Quota: number?, -- MJ required
	QuotaOk: boolean?,
	Distance: number?, -- km from Earth this mission; nil = no route row
	CycleDistance: number?, -- km flown this cycle (the planets passed this cycle)
	PlanDistance: number?, -- the cycle's plan in km (Flight.planKm on the server)
	Mvp: Mvp?,
	Earnings: Earnings,
	Training: boolean, -- the training day (summary.Training): it has no optional tasks
	Bankrupt: boolean, -- the evening left a debt (summary.Bankrupt): no screen, the bail-out instead
}
export type Timeline = {
	SpinStart: number,
	SpinEnd: number,
	ClockEnd: number,
	RowAt: { number },
	End: number,
}

local DaySummary = {}

DaySummary.MAX_ROWS = 6

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

local function count(v: any): number
	return if isNumber(v) and v > 0 then v else 0
end

function DaySummary.view(day: any, summary: any): View
	local s = if type(summary) == "table" then summary else {}
	local energy: number? = if isNumber(s.Energy) and isNumber(s.Quota) then count(s.Energy) else nil
	local quota: number? = if energy ~= nil then count(s.Quota) else nil
	local distance: number? = if isNumber(s.Distance) then count(s.Distance) else nil
	local mvp: Mvp? = nil
	if type(s.Mvp) == "string" and isNumber(s.MvpUserId) and isNumber(s.MvpPoints) then
		mvp = { Name = s.Mvp, UserId = s.MvpUserId, Points = s.MvpPoints }
	end
	local earned, sales, tasks, fine = count(s.Earned), count(s.Sales), count(s.Bonus), count(s.Fine)
	return {
		Day = if isNumber(day) then day else nil,
		MandatoryOk = count(s.MandatoryDone) >= count(s.MandatoryTotal),
		OptionalDone = count(s.OptionalDone),
		OptionalTotal = count(s.OptionalTotal),
		Energy = energy,
		Quota = quota,
		QuotaOk = if energy ~= nil and quota ~= nil then energy >= quota else nil,
		Distance = distance,
		CycleDistance = if distance ~= nil then count(s.CycleDistance) else nil,
		PlanDistance = if distance ~= nil and isNumber(s.PlanDistance) then count(s.PlanDistance) else nil,
		Mvp = mvp,
		Earnings = { Energy = earned, Sales = sales, Tasks = tasks, Fine = fine, Total = earned + sales + tasks - fine },
		Training = s.Training == true,
		Bankrupt = s.Bankrupt == true,
	}
end

-- A bankrupt evening shows no end-of-day screen and plays no lullaby (user, 2026-12-07): the station's
-- gate with the bail-out window comes at once. The training's day always has its screen.
function DaySummary.skipScreen(view: View): boolean
	return view.Bankrupt and not view.Training
end

-- The rows the screen shows, in order.
function DaySummary.rows(view: View): { string }
	local rows = if view.Training then { "Mandatory" } else { "Mandatory", "Optional" }
	if view.Energy ~= nil then
		table.insert(rows, "Quota")
	end
	if view.Distance ~= nil then
		table.insert(rows, "Route")
	end
	if view.Mvp ~= nil then
		table.insert(rows, "Mvp")
	end
	table.insert(rows, "Earnings")
	return rows
end

function DaySummary.titleText(day: number?): string
	return if day ~= nil then string.format("CYCLE %d COMPLETE", day) else "CYCLE COMPLETE"
end

function DaySummary.countText(done: number, total: number): string
	return string.format("%d/%d", done, total)
end

-- The quota row's numbers in km: the plan and what was really flown this cycle. A summary without them
-- shows the energy (MJ) at the start speed. flight: Config.Flight.
function DaySummary.quotaKm(view: View, flight: any): (number, number)
	if view.PlanDistance ~= nil and view.CycleDistance ~= nil then
		return view.PlanDistance, view.CycleDistance
	end
	return Flight.kmFromEnergy(view.Quota, flight), Flight.kmFromEnergy(view.Energy, flight)
end

-- The quota row in km (user, 2026-12-10: "Required 350,000 km · Flown 120,000 km").
function DaySummary.quotaText(planKm: number, flownKm: number): string
	return "Required " .. Flight.formatDistance(planKm) .. " · Flown " .. Flight.formatDistance(flownKm)
end

-- How full the energy bar is: 0..1 (no quota counts as met).
function DaySummary.quotaShare(energy: any, quota: any): number
	if not isNumber(energy) or not isNumber(quota) then
		return 0
	end
	if quota <= 0 then
		return 1
	end
	return math.clamp(energy / quota, 0, 1)
end

function DaySummary.signedMoney(amount: number): string
	local text = Economy.formatMoney(amount)
	return if amount > 0 then "+" .. text else text
end

function DaySummary.breakdownText(e: Earnings): string
	local parts = { "Distance " .. DaySummary.signedMoney(e.Energy) } -- the pay for the km flown
	if e.Sales > 0 then
		table.insert(parts, "Waste " .. DaySummary.signedMoney(e.Sales))
	end
	if e.Tasks > 0 then
		table.insert(parts, "Tasks " .. DaySummary.signedMoney(e.Tasks))
	end
	if e.Fine > 0 then
		table.insert(parts, "Fine " .. DaySummary.signedMoney(-e.Fine))
	end
	return table.concat(parts, " · ")
end

function DaySummary.mvpPointsText(points: number): string
	return string.format("%d %s", points, if points == 1 then "pt" else "pts")
end

-- When each part of the screen happens (seconds from the start) with rowCount rows.
function DaySummary.timeline(rowCount: number, cfg: any): Timeline
	local spinStart = cfg.ClockInSeconds + cfg.NightSeconds
	local spinEnd = spinStart + cfg.SpinSeconds
	local clockEnd = spinEnd + cfg.SunSeconds
	local rows = math.max(0, math.floor(rowCount))
	local rowAt = {}
	for i = 1, rows do
		rowAt[i] = clockEnd + i * cfg.RowStepSeconds
	end
	local last = if rows > 0 then rowAt[rows] else clockEnd
	return { SpinStart = spinStart, SpinEnd = spinEnd, ClockEnd = clockEnd, RowAt = rowAt, End = last + cfg.HoldSeconds }
end

-- What the server waits before the next morning: the screen with every row.
function DaySummary.longestSeconds(cfg: any): number
	return DaySummary.timeline(DaySummary.MAX_ROWS, cfg).End
end

-- Degrees the disc has turned at time t: 0 (night on top) until the spin, 180 (day) after it.
-- Eases in and out, like a heavy dial.
function DaySummary.discRotation(t: any, cfg: any): number
	if not isNumber(t) then
		return 0
	end
	local tl = DaySummary.timeline(0, cfg)
	if t <= tl.SpinStart then
		return 0
	end
	if t >= tl.SpinEnd then
		return 180
	end
	local k = (t - tl.SpinStart) / (tl.SpinEnd - tl.SpinStart)
	return 180 * (1 - math.cos(k * math.pi)) / 2
end

-- Where the clock and the panel go (user, 2026-12-02): the title on top, then the clock, whose lower
-- half the panel covers (the panel's top edge at the clock's centre); the stack centred on the
-- screen. Offsets (pixels before scaling) from the screen's centre.
function DaySummary.layout(clockSize: number, panelHeight: number, titleHeight: number): { ClockCenter: number, PanelTop: number }
	local radius = clockSize / 2
	local total = titleHeight + radius + panelHeight
	local clockCenter = -total / 2 + titleHeight + radius
	return { ClockCenter = clockCenter, PanelTop = clockCenter }
end

-- How big the whole screen draws (user, 2026-12-08: on a phone the report ran off the bottom): by
-- the screen height (1 at cfg.DesignHeight, between cfg.MinScale and cfg.MaxScale, so it stays
-- readable on a phone), and never so big that the stack
-- `stackHeight` px tall at scale 1 (title, upper half of the clock, report) misses cfg.ScreenMargin
-- above or below or takes more than cfg.ScreenShare of the height. Broken input: 1.
function DaySummary.displayScale(viewportHeight: number, stackHeight: number, cfg: any): number
	local function bad(v: number): boolean
		return v ~= v or math.abs(v) == math.huge or v <= 0
	end
	if bad(viewportHeight) or bad(stackHeight) then
		return 1
	end
	local byHeight = math.clamp(viewportHeight / cfg.DesignHeight, cfg.MinScale, cfg.MaxScale)
	local room = math.min(viewportHeight - 2 * cfg.ScreenMargin, viewportHeight * (cfg.ScreenShare or 1))
	local fits = room / stackHeight
	return math.max(math.min(byHeight, fits), 0.1)
end

-- How big the clock's ViewportFrame must be for the clock in it to be `clockWidth` wide: the camera
-- (CameraDistance clock radii away, CameraFov) leaves a margin round the clock.
function DaySummary.clockFrameSize(clockWidth: number, cfg: any): number
	return clockWidth * cfg.CameraDistance * math.tan(math.rad(cfg.CameraFov / 2))
end

-- How much of the morning background shows at time t: 0 (night) .. 1, in step with the disc.
function DaySummary.morningShare(t: any, cfg: any): number
	return DaySummary.discRotation(t, cfg) / 180
end

return DaySummary
