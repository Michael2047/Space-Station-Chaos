--!strict
-- Basement controls: the pressure regulator. Pure logic, no services.
-- (The valve wheels run a mini game: Shared.ValveGame.)

local Basement = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Basement.regulatorText(extraPressure: any): string
	if not isFinite(extraPressure) then
		return "EXCESS PRESSURE: --"
	end
	return string.format("EXCESS PRESSURE: %.0f bar", extraPressure)
end

return Basement
