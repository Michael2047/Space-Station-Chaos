--!strict
-- Rules for the decontamination room: shower timers, who gets washed, curtain shapes and bench
-- seats. Pure logic, no services; numbers come from Config.Decontamination (cfg) and
-- Config.Radiation (radiationCfg). The server decides; clients only see the result.

local Radiation = require(script.Parent.Radiation)

export type Shower = { RunningUntil: number? }
export type Head = { Position: Vector3, Running: boolean }

local Decontamination = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Decontamination.newShower(): Shower
	return { RunningUntil = nil }
end

-- The button: water runs ShowerSeconds from now. Pressing again while it runs restarts the time.
function Decontamination.startWater(shower: Shower, now: number, cfg: any)
	if not isFinite(now) then
		return
	end
	shower.RunningUntil = now + cfg.ShowerSeconds
end

-- The daily limit: `used` counts today's showers by UserId (the server empties it every morning).
-- True (and counted) while the player has a shower left today; a refused try is not counted.
function Decontamination.tryUseShower(used: { [number]: number }, userId: number, limit: number): boolean
	if type(limit) ~= "number" or limit ~= limit then
		return false
	end
	local count = used[userId] or 0
	if count >= limit then
		return false
	end
	used[userId] = count + 1
	return true
end

-- How many showers a day: ShowersPerDay, or no limit on a training server (its Wash step needs one).
function Decontamination.showerLimit(isTraining: boolean, cfg: any): number
	return if isTraining then math.huge else cfg.ShowersPerDay
end

-- The notice for a player who already used today's shower.
function Decontamination.usedUpText(): string
	return "You already showered today. Come back tomorrow!"
end

function Decontamination.isRunning(shower: Shower, now: number): boolean
	local untilTime = shower.RunningUntil
	return untilTime ~= nil and isFinite(now) and now < untilTime
end

-- Seconds of water left (0 when off).
function Decontamination.remaining(shower: Shower, now: number): number
	local untilTime = shower.RunningUntil
	if untilTime == nil or not isFinite(now) then
		return 0
	end
	return math.max(0, untilTime - now)
end

-- Is a player at `position` below a shower head that has water running?
function Decontamination.isWashed(heads: { Head }, position: Vector3, radiationCfg: any): boolean
	for _, head in heads do
		if head.Running and Radiation.isUnderShower(head.Position, position, radiationCfg) then
			return true
		end
	end
	return false
end

-- Server distance checks (distance nil = no living character).
function Decontamination.inReach(distance: any, range: number): boolean
	return isFinite(distance) and distance <= range
end

-- The curtain part: closed it fills the stall opening (the shape it was built with in Studio);
-- open it is bunched at its local -X end, CurtainOpenWidth wide and CurtainFoldThickness thick.
function Decontamination.curtainShape(closedCFrame: CFrame, closedSize: Vector3, open: boolean, cfg: any): (CFrame, Vector3)
	if not open then
		return closedCFrame, closedSize
	end
	local width = math.min(cfg.CurtainOpenWidth, closedSize.X)
	local shift = (closedSize.X - width) / 2
	return closedCFrame * CFrame.new(-shift, 0, 0), Vector3.new(width, closedSize.Y, cfg.CurtainFoldThickness)
end

-- What the curtain's prompt does now.
function Decontamination.curtainPromptText(open: boolean): string
	return if open then "Close curtain" else "Open curtain"
end

-- Where the seats go along a bench `length` studs long: evenly spaced, centered (offsets from
-- the middle). An empty list for no seats.
function Decontamination.seatOffsets(length: number, count: any): { number }
	local offsets = {}
	if not isFinite(count) or count < 1 then
		return offsets
	end
	local n = math.floor(count)
	local spacing = length / n
	for i = 1, n do
		table.insert(offsets, -length / 2 + spacing * (i - 0.5))
	end
	return offsets
end

function Decontamination.canSit(occupied: boolean, distance: any, cfg: any): boolean
	return not occupied and Decontamination.inReach(distance, cfg.SitRange)
end

return Decontamination
