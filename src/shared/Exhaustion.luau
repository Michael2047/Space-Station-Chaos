--!strict
-- Mental exhaustion rules: how fast it grows, resting on furniture (the seats with the Rest attribute),
-- sleep, the "Exhausted" no-sprint state and the screen effect strength. Numbers: Config.Exhaustion.

local Exhaustion = {}

local function number(value: any): number
	if type(value) ~= "number" or value ~= value then
		return 0
	end
	return value
end

-- Growth per second: the base rate, more with a contaminated body and during an emergency.
function Exhaustion.rate(body: number?, incident: boolean, cfg: any): number
	local extra = 0
	if number(body) >= cfg.RadiationAbove then
		extra += cfg.RadiationExtra
	end
	if incident then
		extra += cfg.IncidentExtra
	end
	return cfg.PerSecond * (1 + extra)
end

-- The value after dt seconds of growth, at most Max. A broken dt changes nothing.
function Exhaustion.grow(value: number?, dt: number, rate: number, cfg: any): number
	local v = number(value)
	if type(dt) ~= "number" or dt ~= dt or dt <= 0 then
		return v
	end
	return math.clamp(v + rate * dt, 0, cfg.Max)
end

-- The value after dt seconds sitting on furniture, at least 0.
function Exhaustion.rest(value: number?, dt: number, cfg: any): number
	local v = number(value)
	if type(dt) ~= "number" or dt ~= dt or dt <= 0 then
		return v
	end
	return math.max(v - cfg.RestPerSecond * dt, 0)
end

-- The value in the morning: a night's sleep clears it.
function Exhaustion.morningValue(value: number?, slept: boolean): number
	if slept then
		return 0
	end
	return number(value)
end

-- Exhausted at Max; once exhausted, it stays until rested below RecoverBelow.
function Exhaustion.isExhausted(was: boolean, value: number?, cfg: any): boolean
	local v = number(value)
	if was then
		return v >= cfg.RecoverBelow
	end
	return v >= cfg.Max
end

-- The speed limit of an exhausted player: normal walking, no sprint. nil = no limit.
function Exhaustion.speedLimit(exhausted: boolean, movement: any): number?
	return if exhausted then movement.WalkSpeed else nil
end

-- An emergency is going on (FacilityState attributes): blackout or a malfunction.
function Exhaustion.isIncident(attributes: { [string]: any }): boolean
	return attributes.Blackout == true
		or attributes.ServerMalfunction == true
		or attributes.VentilationMalfunction == true
end

-- How strong the screen effects are: 0 below EffectsFrom, up to 1 at Max.
function Exhaustion.effectStrength(value: number?, cfg: any): number
	local v = number(value)
	if v < cfg.EffectsFrom then
		return 0
	end
	return math.clamp((v - cfg.EffectsFrom) / (cfg.Max - cfg.EffectsFrom), 0, 1)
end

-- Seconds until the next black blink: from BlinkMaxSeconds (weak) to BlinkMinSeconds (strong),
-- +-50 % by roll (0..1).
function Exhaustion.blinkGap(strength: number, roll: number, cfg: any): number
	local s = math.clamp(number(strength), 0, 1)
	local r = math.clamp(number(roll), 0, 1)
	local base = cfg.BlinkMaxSeconds + (cfg.BlinkMinSeconds - cfg.BlinkMaxSeconds) * s
	return base * (0.5 + r)
end

-- "49%" for the bar.
function Exhaustion.percentText(value: number?): string
	return ("%d%%"):format(math.floor(number(value)))
end

-- Marks a seat you rest on (chairs, couches, benches, beds). The server that makes the seat calls it.
function Exhaustion.markRest(seat: Instance)
	seat:SetAttribute("Rest", true)
end

-- Whether sitting on this (a Humanoid.SeatPart) rests you: a Seat marked by markRest.
function Exhaustion.restsOn(seat: Instance?): boolean
	return seat ~= nil and seat:IsA("Seat") and seat:GetAttribute("Rest") == true
end

return Exhaustion
