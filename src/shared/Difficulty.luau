--!strict
-- The shift gets harder in steps (user, 2026-12-07). Every DaysPerTier days a new tier (NORMAL ->
-- HARD -> VERY HARD -> EXTREME -> NIGHTMARE, the last one for good); between steps nothing changes.
-- A tier sets: Wear (how fast systems wear out, x), Heat (how hot the rods run, x), Fire (the chance
-- a breakdown starts a fire), Quota (MJ, random +-QuotaSpread every day) and MandatoryPicks (random
-- mandatory tasks besides the fixed ones). The first day of a new tier is told in the morning.
-- Pure logic, no services; numbers: Config.Difficulty (Wear, Fire, ReactorSim and Economy read the
-- same table through their own config's Difficulty field).

export type Tier = { Name: string, Wear: number, Heat: number, Fire: number, Quota: number, MandatoryPicks: number }

local Flight = require(script.Parent.Flight)

local Difficulty = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- 1-based tier of `day` (a broken day counts as day 1).
function Difficulty.tierIndex(day: any, d: any): number
	local n = if isFinite(day) and day >= 1 then math.floor(day) else 1
	return math.min(#d.Tiers, (n - 1) // d.DaysPerTier + 1)
end

function Difficulty.tier(day: any, d: any): Tier
	return d.Tiers[Difficulty.tierIndex(day, d)]
end

-- The first day of a tier after the first (the shift's start is no news).
function Difficulty.isNewTier(day: any, d: any): boolean
	if not isFinite(day) or day < 2 then
		return false
	end
	local n = math.floor(day)
	return Difficulty.tierIndex(n, d) > Difficulty.tierIndex(n - 1, d)
end

-- The day's quota: the tier's Quota +-QuotaSpread by roll (0..1; broken = the middle), rounded to
-- `rounding` MJ.
function Difficulty.quota(day: any, roll: any, d: any, rounding: number): number
	local r = if isFinite(roll) then math.clamp(roll, 0, 1) else 0.5
	local base = Difficulty.tier(day, d).Quota
	local value = base * (1 + (d.QuotaSpread or 0) * (r * 2 - 1))
	return math.floor(value / rounding + 0.5) * rounding
end

-- The morning notice on a new tier: "Day 4: HARD! Faster wear, hotter rods, more fires. Plan ~440,000
-- km, +1 mandatory task"; nil on any other day. flight: Config.Flight (the plan in km for players,
-- user 2026-12-10); without it no plan. distance: km from Earth (past a planet the ship is faster, so
-- the plan in km is bigger; nil: the start speed).
function Difficulty.morningText(day: any, d: any, flight: any?, distance: number?): string?
	if not Difficulty.isNewTier(day, d) then
		return nil
	end
	local n = math.floor(day)
	local now, before = Difficulty.tier(n, d), Difficulty.tier(n - 1, d)
	local harder = {}
	if now.Wear > before.Wear then
		table.insert(harder, "faster wear")
	end
	if now.Heat > before.Heat then
		table.insert(harder, "hotter cells")
	end
	if now.Fire > before.Fire then
		table.insert(harder, "more fires")
	end
	local text = string.format("Cycle %d: %s!", n, now.Name)
	if #harder > 0 then
		local list = table.concat(harder, ", ")
		text ..= " " .. string.upper(string.sub(list, 1, 1)) .. string.sub(list, 2) .. "."
	end
	local planKm = Flight.kmFromEnergy(now.Quota, flight, distance)
	if planKm > 0 then
		text ..= " Plan ~" .. Flight.formatDistance(math.floor(planKm + 0.5))
	end
	local more = now.MandatoryPicks - before.MandatoryPicks
	if more > 0 then
		text ..= string.format(", +%d mandatory task%s", more, if more == 1 then "" else "s")
	end
	return text
end

return Difficulty
