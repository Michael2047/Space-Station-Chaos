--!strict
-- Station lighting rules (pure functions, numbers in Config.Lighting).
-- Every building lamp (Workspace.Ship.Lights) has a zone in its LightZone attribute
-- (Industrial, Reactor, Living, Basement; Keep = small desk/bedside lamps left as built).
-- No attribute: Config.Lighting.DefaultZone. A lamp with Flicker = true blinks now and then like
-- an old tube. The reactor glow ring pulses, the amber beacons in the reactor hall spin.

local StationLighting = {}

export type Look = {
	Color: Color3, -- light color
	LampColor: Color3, -- the glowing lamp part
	Brightness: number,
	Range: number?, -- nil: keep the range set in Studio
	Shadows: boolean,
}

function StationLighting.zoneOf(lamp: Instance?, cfg: any): string
	local zone = lamp and lamp:GetAttribute("LightZone")
	if type(zone) == "string" and zone ~= "" then
		return zone
	end
	return cfg.DefaultZone
end

-- The zone's look, or nil for Keep and unknown zones (the lamp stays as built).
function StationLighting.look(zone: string, cfg: any): Look?
	return cfg.Zones[zone]
end

-- Brightness multiplier of a flickering lamp at time t: every FlickerEvery seconds (shifted by
-- phase) it blinks FlickerBlinks times within FlickerSeconds, low half of each blink.
function StationLighting.flicker(t: number, phase: number, cfg: any): number
	local every, blinks = cfg.FlickerEvery, cfg.FlickerBlinks
	if every <= 0 or blinks <= 0 or cfg.FlickerSeconds <= 0 then
		return 1
	end
	local inCycle = (t - phase) % every
	if inCycle >= cfg.FlickerSeconds then
		return 1
	end
	local blink = cfg.FlickerSeconds / blinks
	return if inCycle % blink < blink / 2 then cfg.FlickerLow else 1
end

-- Reactor glow brightness: min at t = 0, max at half the period.
function StationLighting.pulse(t: number, cfg: any): number
	local period = cfg.CorePulsePeriod
	if period <= 0 then
		return cfg.CorePulseMax
	end
	local k = (1 - math.cos(2 * math.pi * t / period)) / 2
	return cfg.CorePulseMin + (cfg.CorePulseMax - cfg.CorePulseMin) * k
end

-- Beacon rotation in degrees (0..360).
function StationLighting.beaconAngle(t: number, offset: number, cfg: any): number
	local spin = cfg.BeaconSpinSeconds
	if spin <= 0 then
		return offset % 360
	end
	return (t / spin * 360 + offset) % 360
end

-- A stable flicker phase from the lamp's position, so lamps don't blink together.
function StationLighting.phaseOf(position: Vector3, cfg: any): number
	local h = math.abs(math.floor(position.X) * 73856093 + math.floor(position.Z) * 19349663) % 1000
	return h / 1000 * cfg.FlickerEvery
end

return StationLighting
