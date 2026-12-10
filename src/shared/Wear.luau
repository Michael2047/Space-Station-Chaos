--!strict
-- Wear and tear of the facility systems (Servers, Ventilation, Power grid) and the text of the
-- Maintenance Diagnostic Panel. Pure logic, no services; random numbers are passed in so tests
-- are repeatable. Numbers: Config.Wear.
--
-- Every system has wear in % (0..100). It grows while the day runs, faster every day, slower with
-- upgrades, faster at a higher reactor power setting. "Faster every day" = the tier of difficulty
-- (Shared.Difficulty: a step every few days). Below SafeBelow nothing breaks,
-- then the chance grows, at 100 % it breaks for sure. A broken system stops wearing and shows 100 %;
-- a repair sets it back to 0 %.

export type System = { Id: string, Label: string, SecondsToFull: number }
export type Level = "Normal" | "Warning" | "Danger" | "Broken" | "Unknown"
export type State = {
	Wear: { [string]: number },
	Broken: { [string]: boolean },
	Upgrades: { [string]: number },
	Active: { [string]: boolean }, -- registered by its server (a system missing on the map never wears)
}

local Difficulty = require(script.Parent.Difficulty)

local BAR_CELLS = 10

local Wear = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- How much faster than on day 1: the tier of difficulty's Wear (cfg.Difficulty: Config.Difficulty).
function Wear.dayMultiplier(day: any, cfg: any): number
	return Difficulty.tier(day, cfg.Difficulty).Wear
end

function Wear.upgradeMultiplier(level: any, cfg: any): number
	local l = if isFinite(level) then math.max(0, math.floor(level)) else 0
	return (1 - cfg.UpgradeSlowdown) ^ l
end

-- The reactor's power setting (0..1) -> how much faster everything wears and breaks:
-- PowerMultiplierAtZero at 0 %, 1 at 50 %, PowerMultiplierAtFull at 100 % (smooth in between).
-- A broken setting counts as 50 % (x1).
function Wear.powerMultiplier(setting: any, cfg: any): number
	if not isFinite(setting) then
		return 1
	end
	local s = math.clamp(setting, 0, 1)
	local low, high = cfg.PowerMultiplierAtZero, cfg.PowerMultiplierAtFull
	return low * (high / low) ^ s
end

local function cleanMultiplier(multiplier: any): number
	return if isFinite(multiplier) and multiplier > 0 then multiplier else 1
end

-- % of wear per second for one system. powerMultiplier: Wear.powerMultiplier of the reactor.
function Wear.ratePerSecond(system: System, day: any, upgradeLevel: any, powerMultiplier: any, cfg: any): number
	return 100 / system.SecondsToFull
		* Wear.dayMultiplier(day, cfg)
		* Wear.upgradeMultiplier(upgradeLevel, cfg)
		* cleanMultiplier(powerMultiplier)
end

function Wear.add(wear: number, dt: any, rate: any): number
	if not isFinite(dt) or dt <= 0 or not isFinite(rate) or rate <= 0 then
		return wear
	end
	return math.min(100, wear + rate * dt)
end

-- Chance that a system with this wear breaks during dt seconds.
function Wear.breakChance(wear: any, dt: any, cfg: any): number
	if not isFinite(wear) then
		return 0
	end
	if wear >= 100 then
		return 1
	end
	if wear <= cfg.SafeBelow or not isFinite(dt) or dt <= 0 then
		return 0
	end
	local x = (wear - cfg.SafeBelow) / (100 - cfg.SafeBelow) -- 0 at SafeBelow, 1 at 100 %
	return 1 - math.exp(-cfg.BreakChanceAtFull * x * x * dt)
end

function Wear.level(wear: any, broken: boolean, cfg: any): Level
	if broken then
		return "Broken"
	end
	if not isFinite(wear) then
		return "Unknown"
	end
	if wear >= cfg.DangerFrom then
		return "Danger"
	elseif wear >= cfg.WarningFrom then
		return "Warning"
	end
	return "Normal"
end

-- A text bar: one "#" per 10 %, "-" for the rest.
function Wear.bar(wear: any): string
	local filled = if isFinite(wear) then math.clamp(math.floor(wear / (100 / BAR_CELLS)), 0, BAR_CELLS) else 0
	return string.rep("#", filled) .. string.rep("-", BAR_CELLS - filled)
end

-- One line of the panel, e.g. "SERVERS      [####------]  45%"
function Wear.rowText(label: string, wear: any, broken: boolean): string
	local name = string.format("%-12s", string.upper(label))
	if broken then
		return name .. " [" .. Wear.bar(100) .. "]  BROKEN"
	end
	local percent = if isFinite(wear) then string.format("%3d%%", math.floor(wear)) else " --"
	return name .. " [" .. Wear.bar(wear) .. "] " .. percent
end

function Wear.newState(systems: { System }): State
	local state: State = { Wear = {}, Broken = {}, Upgrades = {}, Active = {} }
	for _, system in systems do
		state.Wear[system.Id] = 0
		state.Broken[system.Id] = false
		state.Upgrades[system.Id] = 0
		state.Active[system.Id] = false
	end
	return state
end

-- One tick: active, working systems wear out and may break. Returns the ids that broke now.
-- randomNumber() -> a number in [0, 1) (e.g. Random:NextNumber)
function Wear.step(
	state: State,
	systems: { System },
	dt: number,
	day: any,
	powerMultiplier: any,
	randomNumber: () -> number,
	cfg: any
): { string }
	local broke = {}
	for _, system in systems do
		local id = system.Id
		if state.Active[id] and not state.Broken[id] then
			local rate = Wear.ratePerSecond(system, day, state.Upgrades[id], powerMultiplier, cfg)
			state.Wear[id] = Wear.add(state.Wear[id], dt, rate)
			-- a higher power also makes a breakdown more likely at the same wear
			if randomNumber() < Wear.breakChance(state.Wear[id], dt * cleanMultiplier(powerMultiplier), cfg) then
				Wear.markBroken(state, id)
				table.insert(broke, id)
			end
		end
	end
	return broke
end

function Wear.markBroken(state: State, id: string)
	if state.Wear[id] == nil then
		return
	end
	state.Broken[id] = true
	state.Wear[id] = 100
end

function Wear.repaired(state: State, id: string)
	if state.Wear[id] == nil then
		return
	end
	state.Broken[id] = false
	state.Wear[id] = 0
end

-- New round: every system back to 0 % and working (upgrades are left to the shop).
function Wear.reset(state: State)
	for id in state.Wear do
		state.Wear[id] = 0
		state.Broken[id] = false
	end
end

return Wear
