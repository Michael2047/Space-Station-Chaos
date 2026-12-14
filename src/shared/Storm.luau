--!strict
-- Solar storms: the radiation from outside the ship (user, 2026-12-14). Pure logic, no services;
-- numbers come from Config.Storm.
-- After a random gap the crew is warned, then the storm hits: everybody outside the shelter (Crew
-- Quarters) takes Rate % per second unless the shields are up. Near the planets marked Stormy
-- (Jupiter, Saturn) the gaps are shorter. The shields are raised on the Bridge and take part of the
-- engine's energy while they are up (fewer km, less money). The server runs it (StormServer).

export type Phase = "Calm" | "Warning" | "Storm"
export type Event = "Warning" | "Storm" | "Over" | "Cancelled"
export type State = {
	Phase: Phase,
	EndsAt: number?, -- server time the warning / the storm ends
	Since: number?, -- when the calm started (nil: not counting yet)
	Gap: number, -- seconds of calm before the next warning
}

local Storm = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Storm.newState(): State
	return { Phase = "Calm", EndsAt = nil, Since = nil, Gap = 0 }
end

local function calm(state: State, since: number?, roll: any, cfg: any)
	state.Phase = "Calm"
	state.EndsAt = nil
	state.Since = since
	local r = if isFinite(roll) then math.clamp(roll, 0, 1) else 1
	state.Gap = cfg.MinGapSeconds + (cfg.MaxGapSeconds - cfg.MinGapSeconds) * r
end

-- The warning now, whatever the gap (Studio testing); false while one is already on.
function Storm.force(state: State, now: number, cfg: any): boolean
	if state.Phase ~= "Calm" then
		return false
	end
	state.Phase = "Warning"
	state.EndsAt = now + cfg.WarningSeconds
	return true
end

-- One server check at `now`. running: the cycle runs (between cycles no storm, the gap starts again
-- in the morning); stormy: isStormy; roll 0..1: the next gap. Returns what just happened.
function Storm.step(state: State, now: number, running: boolean, stormy: boolean, roll: any, cfg: any): Event?
	if not running then
		local was = state.Phase
		calm(state, nil, roll, cfg)
		return if was ~= "Calm" then "Cancelled" else nil
	end
	if state.Phase == "Calm" then
		if state.Since == nil then
			calm(state, now, roll, cfg)
		end
		local gap = state.Gap * (if stormy then cfg.StormyGapShare else 1)
		if now - (state.Since :: number) >= gap then
			Storm.force(state, now, cfg)
			return "Warning"
		end
	elseif now >= (state.EndsAt :: number) then
		if state.Phase == "Warning" then
			state.Phase = "Storm"
			state.EndsAt = now + cfg.StormSeconds
			return "Storm"
		end
		calm(state, now, roll, cfg)
		return "Over"
	end
	return nil
end

-- Near a planet marked Stormy: within NearShare of its distance from Earth. flight: Config.Flight.
function Storm.isStormy(distance: any, flight: any, cfg: any): boolean
	if not isFinite(distance) or type(flight) ~= "table" or type(flight.Planets) ~= "table" then
		return false
	end
	for _, p in flight.Planets do
		if p.Stormy == true and math.abs(distance - p.Distance) <= p.Distance * cfg.NearShare then
			return true
		end
	end
	return false
end

-- Radiation (% per second) the storm gives a player.
function Storm.rate(phase: any, sheltered: boolean, shieldsUp: boolean, cfg: any): number
	return if phase == "Storm" and not sheltered and not shieldsUp then cfg.Rate else 0
end

-- The share of the engine's energy left for flying.
function Storm.thrustShare(shieldsUp: any, cfg: any): number
	return if shieldsUp == true then cfg.ShieldSpeedShare else 1
end

function Storm.toggleShields(up: boolean, blackout: boolean): "Up" | "Down" | "NoPower"
	if blackout then
		return "NoPower"
	end
	return if up then "Down" else "Up"
end

local function clock(seconds: any): string
	local s = if isFinite(seconds) then math.max(0, math.ceil(seconds)) else 0
	return string.format("%d:%02d", s // 60, s % 60)
end

-- The plate under the day timer; "" hides it.
function Storm.bannerText(phase: any, secondsLeft: any, shieldsUp: boolean): string
	if phase == "Warning" then
		return "SOLAR STORM IN " .. clock(secondsLeft) .. (if shieldsUp then ": SHIELDS UP" else ": HIDE IN CREW QUARTERS")
	elseif phase == "Storm" then
		return "SOLAR STORM " .. clock(secondsLeft) .. (if shieldsUp then ": SHIELDS UP" else ": STAY IN CREW QUARTERS")
	end
	return ""
end

function Storm.noticeText(event: any, cfg: any): string?
	if event == "Warning" then
		return string.format("Solar storm in %d s! Hide in Crew Quarters or raise the shields on the Bridge", cfg.WarningSeconds)
	elseif event == "Over" then
		return "The solar storm is over"
	end
	return nil
end

local function speedPercent(cfg: any): number
	return math.floor(cfg.ShieldSpeedShare * 100 + 0.5)
end

-- The notice after the button (toggleShields' result).
function Storm.shieldText(result: any, cfg: any): string
	if result == "Up" then
		return string.format("Shields up: the ship flies at %d%% speed", speedPercent(cfg))
	elseif result == "Down" then
		return "Shields down: full speed"
	end
	return "No power for the shields"
end

-- The prompt on the button.
function Storm.actionText(shieldsUp: boolean, cfg: any): string
	return if shieldsUp then "Lower" else string.format("Raise (%d%% speed)", speedPercent(cfg))
end

-- After the distance on the HUD, so nobody forgets the shields are up.
function Storm.hudSuffix(shieldsUp: any, cfg: any): string
	return if shieldsUp == true then string.format(" · SHIELDS %d%% SPEED", speedPercent(cfg)) else ""
end

return Storm
