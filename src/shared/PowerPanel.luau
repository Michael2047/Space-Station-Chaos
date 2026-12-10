--!strict
-- Reactor power panel (control desk in the Control Room): slider and texts. Pure logic, no services.
-- The server cleans the value itself (Reactor.setPower); numbers: Config.PowerPanel.

local PowerPanel = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Mouse position on the slider bar -> power 0..1, rounded to whole steps.
function PowerPanel.sliderValue(x: number, barLeft: number, barWidth: number, step: number): number
	if barWidth <= 0 then
		return 0
	end
	local share = math.clamp((x - barLeft) / barWidth, 0, 1)
	local value = math.clamp(math.floor(share / step + 0.5) * step, 0, 1)
	return math.floor(value * 1000 + 0.5) / 1000
end

function PowerPanel.isCooldownOver(lastTime: number?, now: number, cooldown: number): boolean
	return lastTime == nil or now - lastTime >= cooldown - 1e-9 -- tolerance for float rounding
end

function PowerPanel.percentText(setting: any): string
	return if isFinite(setting) then string.format("%.0f%%", setting * 100) else "--"
end

-- The line under the slider: the reactor's output now and how fast things wear at this power.
function PowerPanel.infoText(powerMW: any, wearMultiplier: any): string
	local output = if isFinite(powerMW) then string.format("%.0f", powerMW) else "--"
	local wear = if isFinite(wearMultiplier) then string.format("%.1f", wearMultiplier) else "--"
	return "OUTPUT: " .. output .. " MW    WEAR: x" .. wear
end

return PowerPanel
