--!strict
-- Ventilation unit: the clogged-propeller mini game and the radiation background while it is broken.
-- Pure logic, no services; random numbers are passed in so tests are repeatable.
-- When it breaks is decided by its wear (Shared.Wear, WearServer).
--
-- A clog is a list of trash pieces stuck in the propeller. Angle: degrees around the center
-- (0 = right, 90 = down on screen). Distance: share of the propeller's radius (0 = center, 1 = edge).

export type Piece = { Angle: number, Distance: number }
export type Clog = { Piece }
export type Removed = { [number]: boolean }

local Ventilation = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- randomNumber(min, max) -> a number in min..max (e.g. Random:NextNumber)
function Ventilation.newClog(count: number, randomNumber: (number, number) -> number, cfg: any): Clog
	assert(count > 0, "a clog needs at least one piece of trash")
	local clog = {}
	for i = 1, count do
		local jitter = math.clamp(randomNumber(-cfg.TrashAngleJitter, cfg.TrashAngleJitter), -cfg.TrashAngleJitter, cfg.TrashAngleJitter)
		local distance = math.clamp(randomNumber(cfg.TrashMinDistance, cfg.TrashMaxDistance), cfg.TrashMinDistance, cfg.TrashMaxDistance)
		clog[i] = { Angle = (i - 1) * 360 / count + jitter, Distance = distance }
	end
	return clog
end

-- Takes one piece out. The index comes from the client, so anything odd is refused.
function Ventilation.pull(clog: Clog, removed: Removed, index: any): boolean
	if not isFinite(index) or index % 1 ~= 0 or index < 1 or index > #clog then
		return false
	end
	if removed[index] then
		return false
	end
	removed[index] = true
	return true
end

function Ventilation.isCleared(clog: Clog, removed: Removed): boolean
	for i = 1, #clog do
		if not removed[i] then
			return false
		end
	end
	return true
end

-- % per second of background radiation for a player. secondsBroken: how long the ventilation has
-- been broken (nil = it works). It grows every minute up to BackgroundMax, only inside the building.
function Ventilation.backgroundRate(secondsBroken: number?, inBuilding: boolean, cfg: any): number
	if secondsBroken == nil or not inBuilding then
		return 0
	end
	local seconds = if isFinite(secondsBroken) then math.max(0, secondsBroken) else 0
	return math.min(cfg.BackgroundStart + cfg.BackgroundPerMinute * seconds / 60, cfg.BackgroundMax)
end

return Ventilation
