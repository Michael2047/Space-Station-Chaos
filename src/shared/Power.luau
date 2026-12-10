--!strict
-- Power & blackout rules. Pure logic, no services; random rolls are passed in.

local Power = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- roll in [0, 1) -> breaker number 1..count
function Power.pickBreaker(roll: number, count: number): number
	return math.clamp(math.floor(roll * count) + 1, 1, count)
end

-- backupGenerator: the bought upgrade keeps the pumps at full power in a blackout
function Power.pumpFactor(blackout: boolean, cfg: any, backupGenerator: boolean?): number
	return if blackout and not backupGenerator then cfg.PumpsDuringBlackout else 1
end

function Power.statusText(secondsOff: any): string
	local text = "BLACKOUT! Reset the breaker in the power room"
	if not isFinite(secondsOff) then
		return text
	end
	local s = math.max(0, math.floor(secondsOff))
	return text .. string.format("  (%d:%02d)", s // 60, s % 60)
end

return Power
