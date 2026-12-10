--!strict
-- Reactor simulation and fuel rod slots. Pure logic, no services: the server owns the state
-- and calls these functions; all numbers come from Config (ReactorSim, FuelRods, Round).

-- Fuel nil = empty slot, 0 = spent rod, >0 = working rod; Burn = how many times longer it lasts
-- (nil = 1); FuelType = key of Config.FuelTypes (nil = basic "U235", e.g. the round's start rods)
export type Slot = { Fuel: number?, Burn: number?, FuelType: string? }
export type RemovedRod = { Fuel: number, Burn: number, FuelType: string }
export type State = {
	Temperature: number,
	Slots: { Slot },
	Efficiency: number?, -- how clean the cooling pipes are, 1 = clean (nil counts as 1)
	ExtraPressure: number?, -- bar built up in the core, released at the basement regulator (nil = 0)
	Power: number?, -- power setting 0..1 from the control panel (nil = 1, full power)
	ValveSeconds: number?, -- seconds the basement valve stays open (after its mini game; nil = closed)
}
-- Optional conditions for a step: Day (rods heat more every day), CoolingLevel / PressureLevel
-- (bought upgrades), Pumps (0..1, cooling pumps lose power in a blackout).
export type Env = { Day: number?, CoolingLevel: number?, PressureLevel: number?, Pumps: number? }
export type SlotStatus = "Empty" | "Active" | "Spent"
export type Readings = { Temperature: number, Pressure: number, Radiation: number, Power: number, Fuel: number }

local Telemetry = require(script.Parent.Telemetry)
local Wear = require(script.Parent.Wear)

local Difficulty = require(script.Parent.Difficulty)
local Reactor = {}

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value
end

local FRESH_ROD = 100

function Reactor.newState(sim: any, rods: any): State
	local slots = {}
	for i = 1, rods.SlotCount do
		slots[i] = { Fuel = rods.StartFuel[i] }
	end
	return {
		Temperature = sim.StartTemperature,
		Slots = slots,
		Efficiency = 1,
		ExtraPressure = 0,
		Power = sim.DefaultPower,
		ValveSeconds = 0,
	}
end

local function finite(value: any, default: number): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge then
		return value
	end
	return default
end

local function powerOf(state: State): number
	return math.clamp(finite(state.Power, 1), 0, 1)
end

-- The control panel's slider: clamps to 0..1 and rounds to whole steps. Returns the new setting,
-- nil (and no change) for a broken value.
function Reactor.setPower(state: State, value: any, step: number): number?
	if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return nil
	end
	local power = math.clamp(math.floor(value / step + 0.5) * step, 0, 1)
	power = math.floor(power * 1000 + 0.5) / 1000 -- no float dust like 0.30000000000000004
	state.Power = power
	return power
end

-- A won valve mini game: the valve stays open `seconds` longer, at most `maxSeconds` ahead.
-- Returns the seconds it is open now. Broken or non-positive seconds do nothing.
function Reactor.openValve(state: State, seconds: any, maxSeconds: number): number
	local left = math.max(0, finite(state.ValveSeconds, 0))
	if type(seconds) == "number" and seconds == seconds and seconds > 0 then
		left = math.min(maxSeconds, left + seconds)
	end
	state.ValveSeconds = left
	return left
end

-- A won coolant minigame (CoolantServer): the pipes are clean again. Pressure, rods and temperature
-- stay as they are. (They are not cleaned every morning any more.)
function Reactor.cleanPipes(state: State)
	state.Efficiency = 1
end

-- A wrong reactor checklist (ReactorCheckServer): the core gets `degrees` hotter. Broken or
-- non-positive amounts do nothing. The cooling takes the heat away again over time.
function Reactor.addHeat(state: State, degrees: any)
	if type(degrees) ~= "number" or degrees ~= degrees or degrees == math.huge or degrees <= 0 then
		return
	end
	state.Temperature += degrees
end

-- Opens the pressure regulator: returns how many bar were actually released.
-- Extra pressure on top (the training shift's pressure step). Broken or negative: nothing.
function Reactor.addPressure(state: State, bar: any)
	if type(bar) == "number" and bar == bar and bar > 0 and bar ~= math.huge then
		state.ExtraPressure = (state.ExtraPressure or 0) + bar
	end
end

function Reactor.releasePressure(state: State, amount: number): number
	local extra = state.ExtraPressure or 0
	local released = math.clamp(amount, 0, extra)
	state.ExtraPressure = extra - released
	return released
end

function Reactor.slotStatus(slot: Slot): SlotStatus
	if slot.Fuel == nil then
		return "Empty"
	elseif slot.Fuel > 0 then
		return "Active"
	end
	return "Spent"
end

function Reactor.activeRods(state: State): number
	local count = 0
	for _, slot in state.Slots do
		if Reactor.slotStatus(slot) == "Active" then
			count += 1
		end
	end
	return count
end

-- Advances the reactor by dt seconds while the valve stays open or closed the whole time.
local function advance(state: State, dt: number, sim: any, rods: any, env: Env?)
	local day = math.max(1, finite(env and env.Day, 1))
	local coolingLevel = math.max(0, finite(env and env.CoolingLevel, 0))
	local pumps = math.clamp(finite(env and env.Pumps, 1), 0, 1)
	local efficiency = state.Efficiency or 1
	local valveOpen = (state.ValveSeconds or 0) > 0

	local working = Reactor.activeRods(state)
	-- hotter rods with the tier of difficulty (sim.Difficulty: Config.Difficulty; none: always x1)
	local dayHeat = if sim.Difficulty then Difficulty.tier(day, sim.Difficulty).Heat else 1
	local heat = sim.HeatPerRod * working * powerOf(state) * dayHeat
	local k = (sim.BaseCooling + (if valveOpen then sim.ValveCooling else 0))
		* efficiency
		* pumps
		* (1 + (sim.CoolingPerUpgradeLevel or 0) * coolingLevel)
	if k > 0 then
		local balance = sim.BaseTemperature + heat / k
		state.Temperature = balance + (state.Temperature - balance) * math.exp(-k * dt)
	else
		state.Temperature += heat * dt
	end
	local burn = FRESH_ROD / rods.BurnSeconds * dt
	for _, slot in state.Slots do
		local fuel = slot.Fuel
		if fuel and fuel > 0 then
			slot.Fuel = math.max(0, fuel - burn / (slot.Burn or 1)) -- longer-burning fuel burns slower
		end
	end
	if valveOpen then
		state.ValveSeconds = math.max(0, (state.ValveSeconds :: number) - dt)
	end
	if sim.CloggingPerSecond then
		state.Efficiency = math.max(sim.MinEfficiency or 0, efficiency - sim.CloggingPerSecond * dt)
	end
	if sim.PressureBuildupPerSecond then
		local pressureLevel = math.max(0, finite(env and env.PressureLevel, 0))
		local slowdown = (1 - (sim.PressureSlowdownPerUpgradeLevel or 0)) ^ pressureLevel
		state.ExtraPressure = (state.ExtraPressure or 0) + sim.PressureBuildupPerSecond * slowdown * dt
	end
end

-- Advances the reactor by dt seconds (mutates state). The heat follows state.Power, the cooling is
-- stronger while the valve is open (state.ValveSeconds counts down).
-- Temperature uses the exact solution of dT/dt = heat - k * (T - base), so any dt is stable; a valve
-- that closes during the step splits it in two.
-- Basement numbers in sim are optional (missing = that effect is off).
function Reactor.step(state: State, dt: number, sim: any, rods: any, env: Env?): State
	if not (dt > 0) then -- also false for NaN
		return state
	end
	local open = finite(state.ValveSeconds, 0)
	if open > 0 and open < dt then
		advance(state, open, sim, rods, env)
		state.ValveSeconds = 0
		advance(state, dt - open, sim, rods, env)
	else
		advance(state, dt, sim, rods, env)
	end
	return state
end

function Reactor.readings(state: State, sim: any): Readings
	local working = Reactor.activeRods(state)
	local t = state.Temperature
	local fuelSum = 0
	for _, slot in state.Slots do
		fuelSum += slot.Fuel or 0
	end
	local overheat = math.max(0, t - sim.OverheatRadiationFrom)
	local power = powerOf(state)
	return {
		Temperature = t,
		Pressure = sim.BasePressure + sim.PressurePerDegree * (t - sim.BaseTemperature) + (state.ExtraPressure or 0),
		Radiation = sim.BaseRadiation + sim.RadiationPerRod * working * power + sim.RadiationPerOverheatDegree * overheat,
		Power = sim.PowerPerRod * working * power,
		Fuel = if #state.Slots > 0 then fuelSum / #state.Slots else 0,
	}
end

function Reactor.meltdownReason(readings: { Temperature: number, Pressure: number }, round: any): string?
	if readings.Temperature >= round.MeltdownTemperature then
		return "Temperature"
	elseif readings.Pressure >= round.MeltdownPressure then
		return "Pressure"
	end
	return nil
end

-- What pressing a slot does: "Insert" | "NeedRod" | "Eject" | "Busy".
function Reactor.slotAction(slot: Slot, holdingRod: boolean): string
	local status = Reactor.slotStatus(slot)
	if status == "Empty" then
		return if holdingRod then "Insert" else "NeedRod"
	elseif status == "Spent" then
		return "Eject"
	end
	return "Busy"
end

-- burn: how many times longer than a basic rod this one lasts (Config.FuelTypes); nil or broken = 1.
-- fuel: what is left in a rod taken out earlier (% of a fresh rod; nil or broken = a fresh rod).
-- fuelType: remembered so the rod comes out as the same fuel.
function Reactor.insertRod(state: State, index: number, burn: number?, fuel: number?, fuelType: string?): boolean
	local slot = state.Slots[index]
	if slot == nil or Reactor.slotStatus(slot) ~= "Empty" then
		return false
	end
	local validFuel = type(fuel) == "number" and fuel == fuel and fuel > 0 and fuel <= FRESH_ROD
	slot.Fuel = if validFuel then fuel else FRESH_ROD
	local valid = type(burn) == "number" and burn == burn and burn > 0 and burn ~= math.huge
	slot.Burn = if valid and burn ~= 1 then burn else nil
	slot.FuelType = fuelType
	return true
end

-- E on an occupied slot: takes the rod out, working or spent. Returns what it had left (nil for
-- an empty slot or a wrong index).
function Reactor.removeRod(state: State, index: number): RemovedRod?
	local slot = state.Slots[index]
	if slot == nil or Reactor.slotStatus(slot) == "Empty" then
		return nil
	end
	local rod = { Fuel = slot.Fuel :: number, Burn = slot.Burn or 1, FuelType = slot.FuelType or "U235" }
	slot.Fuel = nil
	slot.Burn = nil
	slot.FuelType = nil
	return rod
end

-- The label above a slot: fuel type and % left ("U-238  64%"), "SPENT" or "EMPTY".
-- fuelTypes: Config.FuelTypes.
function Reactor.slotLabel(slot: Slot, fuelTypes: any): string
	local status = Reactor.slotStatus(slot)
	if status == "Empty" then
		return "EMPTY"
	elseif status == "Spent" then
		return "SPENT"
	end
	local fuel = fuelTypes[slot.FuelType or "U235"] or fuelTypes.U235
	return string.format("%s  %d%%", fuel.Short, math.max(1, math.floor((slot.Fuel :: number) + 0.5)))
end

function Reactor.ejectRod(state: State, index: number): boolean
	local slot = state.Slots[index]
	if slot == nil or Reactor.slotStatus(slot) ~= "Spent" then
		return false
	end
	slot.Fuel = nil
	slot.Burn = nil
	slot.FuelType = nil
	return true
end

export type TerminalRow = { Label: string, Bar: string, Text: string, Level: string }

-- The reactor panel's window (E on the ledge): fuel, radiation, then every slot.
-- limits: Config.Reactor (Fuel and Radiation levels). Missing readings show "--".
function Reactor.terminalRows(readings: Readings, state: State, limits: any): { TerminalRow }
	local fuel, radiation = readings.Fuel, readings.Radiation
	local radiationShare = if isNumber(radiation) then radiation / limits.Radiation.Danger * 100 else nil
	local rows: { TerminalRow } = {
		{
			Label = "FUEL",
			Bar = Wear.bar(if isNumber(fuel) then math.floor(fuel + 0.5) else nil),
			Text = if isNumber(fuel) then string.format("%.0f%%", fuel) else "--",
			Level = Telemetry.getLevel(fuel, limits.Fuel),
		},
		{
			Label = "RADIATION",
			Bar = Wear.bar(radiationShare),
			Text = if isNumber(radiation) then string.format("%.2f mSv/h", radiation) else "--",
			Level = Telemetry.getLevel(radiation, limits.Radiation),
		},
	}
	for i, slot in state.Slots do
		local status = Reactor.slotStatus(slot)
		local row: TerminalRow = { Label = "SLOT " .. i, Bar = Wear.bar(0), Text = string.upper(status), Level = "Unknown" }
		if status == "Active" then
			row.Bar = Wear.bar(math.floor((slot.Fuel :: number) + 0.5)) -- 99.6 shows as 100 %, a full bar
			row.Text = string.format("%.0f%%", slot.Fuel :: number)
			row.Level = Telemetry.getLevel(slot.Fuel, limits.Fuel)
		elseif status == "Spent" then
			row.Level = "Warning"
		end
		table.insert(rows, row)
	end
	return rows
end

return Reactor
