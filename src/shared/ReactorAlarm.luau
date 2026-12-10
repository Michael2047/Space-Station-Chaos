--!strict
-- Reactor warnings (Config.ReactorAlarm): which readings are critical, the red plate's text, when
-- the siren sounds and how the red lamps pulse. Pure logic, no services. The server
-- (ReactorAlarmServer) runs update and the siren; the client (ReactorAlarmController) shows the plate.

local Telemetry = require(script.Parent.Telemetry)

export type Level = "Normal" | "Warning" | "Danger"

export type Memory = {
	SirenUntil: number, -- the alarm runs until this time
	Critical: { string }, -- what was critical last (named while the alarm holds)
}

local ReactorAlarm = {}

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value
end

-- Normal / Warning / Danger of a reading (Config.Reactor's levels). A missing or broken reading,
-- or a stat without levels, is Normal: no alarm from a sensor glitch.
function ReactorAlarm.levelOf(stat: string, value: any, limits: any): Level
	local statLimits = limits[stat]
	if type(statLimits) ~= "table" or not isNumber(value) then
		return "Normal"
	end
	local level = Telemetry.getLevel(value, statLimits)
	return if level == "Warning" or level == "Danger" then level else "Normal"
end

function ReactorAlarm.newMemory(): Memory
	return { SirenUntil = -math.huge, Critical = {} }
end

-- One check of the readings at time `now` (seconds). Returns the readings at their Danger level (in
-- cfg.Stats order) and whether the alarm is on: the siren, the red lamps and the plate. The alarm
-- holds SirenHoldSeconds after the last Danger, still naming what was critical (no flicker on the
-- line).
function ReactorAlarm.update(memory: Memory, readings: { [string]: any }, now: number, cfg: any, limits: any): ({ string }, boolean)
	local critical: { string } = {}
	for _, stat in cfg.Stats do
		if ReactorAlarm.levelOf(stat, readings[stat], limits) == "Danger" then
			table.insert(critical, stat)
		end
	end
	if #critical > 0 then
		memory.SirenUntil = now + cfg.SirenHoldSeconds
		memory.Critical = critical
	end
	local alarm = now < memory.SirenUntil
	if not alarm then
		memory.Critical = {}
	end
	return table.clone(memory.Critical), alarm
end

-- The critical readings as one FacilityState attribute (ReactorCritical) and back. decode keeps only
-- the watched stats, each once, in cfg.Stats order.
function ReactorAlarm.encode(critical: { string }): string
	return table.concat(critical, ",")
end

function ReactorAlarm.decode(value: any, cfg: any): { string }
	local out: { string } = {}
	if type(value) ~= "string" then
		return out
	end
	local listed: { [string]: boolean } = {}
	for name in value:gmatch("[^,]+") do
		listed[name] = true
	end
	for _, stat in cfg.Stats do
		if listed[stat] then
			table.insert(out, stat)
		end
	end
	return out
end

-- The red plate under the day timer: "REACTOR CRITICAL: TEMPERATURE, PRESSURE"; "" without an alarm.
function ReactorAlarm.bannerText(critical: { string }, alarm: boolean, cfg: any): string
	if not alarm then
		return ""
	end
	local names: { string } = {}
	for _, stat in critical do
		table.insert(names, cfg.Names[stat] or stat:upper())
	end
	if #names == 0 then
		return "REACTOR CRITICAL"
	end
	return "REACTOR CRITICAL: " .. table.concat(names, ", ")
end

-- The siren `elapsed` seconds after the alarm started: SirenOnSeconds of sound, SirenOffSeconds
-- of quiet, again and again. Broken or negative time: quiet.
function ReactorAlarm.sirenOn(elapsed: any, cfg: any): boolean
	if not isNumber(elapsed) or elapsed < 0 or elapsed == math.huge then
		return false
	end
	local cycle = cfg.SirenOnSeconds + cfg.SirenOffSeconds
	if cycle <= 0 then
		return false
	end
	return elapsed % cycle < cfg.SirenOnSeconds
end

-- The lamps' pulse: 0 (dark) at the start of a pulse, 1 (bright) half way. Broken time: 0.
function ReactorAlarm.pulse(t: number, cfg: any): number
	if not isNumber(t) or math.abs(t) == math.huge or cfg.PulseSeconds <= 0 then
		return 0
	end
	return 0.5 - 0.5 * math.cos(2 * math.pi * t / cfg.PulseSeconds)
end

-- A lamp at pulse p (0..1): the light's colour and brightness and the lamp part's colour.
function ReactorAlarm.lampLook(p: number, cfg: any): (Color3, number, Color3)
	local k = if isNumber(p) then math.clamp(p, 0, 1) else 0
	local part = if k >= 1 then cfg.LampHigh elseif k <= 0 then cfg.LampLow else cfg.LampLow:Lerp(cfg.LampHigh, k)
	return cfg.LightColor, cfg.LightLow + (cfg.LightHigh - cfg.LightLow) * k, part
end

return ReactorAlarm
