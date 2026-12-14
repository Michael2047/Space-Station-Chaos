--!strict
-- Flight: how far the ship has got from Earth. Pure logic, no services; numbers come from
-- Config.Flight. The engine (Reactor) still makes energy in MJ every tick; Flight turns that energy
-- into km. Score of a mission = State.Distance; the cycle's quota is shown in km too.
-- A mission is also lost when the ship can never move again (isOutOfFuel): the server (FlightServer)
-- warns and counts down Config.Flight.OutOfFuelSeconds first (watchStep), the HUD shows hudView.
-- Planets on the route (user, 2026-12-10): honest km (Config.Flight.Planets, in route order). Each
-- planet reached is passed and speeds the ship up (gravity assist): from then on the energy gives
-- that planet's KmPerMJ. Flyby only, no landing. HUD: "NEXT: MARS 54.2M km"; cycle screen: routeText.

export type State = {
	Distance: number, -- km from Earth over the whole mission
	CycleDistance: number, -- km flown this cycle (for the cycle's quota and summary)
	PlanKm: number?, -- the cycle's plan (planKm) on the last tick before the quota was met: it stays then
}

local Flight = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function kmPerMJ(cfg: any): number
	if type(cfg) ~= "table" then
		return 0
	end
	local k = cfg.KmPerMJ
	return if isFinite(k) and k > 0 then k else 0
end

export type Planet = { Name: string, Distance: number, KmPerMJ: number? }

-- The valid planets of the route, in config order (a planet needs a name and a positive distance).
local function planets(cfg: any): { Planet }
	local out: { Planet } = {}
	local list = if type(cfg) == "table" then cfg.Planets else nil
	if type(list) ~= "table" then
		return out
	end
	for _, p in list do
		if type(p) == "table" and type(p.Name) == "string" and isFinite(p.Distance) and p.Distance > 0 then
			table.insert(out, p)
		end
	end
	return out
end

-- km per MJ at `distance` from Earth: the start speed, or the speed of the last planet passed (a
-- planet with a broken speed keeps the one before). Reached = passed.
function Flight.speed(distance: any, cfg: any): number
	local speed = kmPerMJ(cfg)
	if not isFinite(distance) then
		return speed
	end
	for _, p in planets(cfg) do
		if distance < p.Distance then
			break
		end
		local k = p.KmPerMJ
		if isFinite(k) and (k :: number) > 0 then
			speed = k :: number
		end
	end
	return speed
end

-- km the ship gets for `mj` of engine energy at `distance` from Earth (nil: the start speed).
-- 0 for broken, negative or endless energy.
function Flight.kmFromEnergy(mj: any, cfg: any, distance: any?): number
	if not isFinite(mj) or mj <= 0 then
		return 0
	end
	local km = mj * Flight.speed(distance, cfg)
	return if isFinite(km) then km else 0
end

-- The planets passed going from `before` to `after` km: Distance in (before, after], route order.
function Flight.passedBetween(before: any, after: any, cfg: any): { Planet }
	local out: { Planet } = {}
	if not isFinite(before) or not isFinite(after) or after <= before then
		return out
	end
	for _, p in planets(cfg) do
		if p.Distance > before and p.Distance <= after then
			table.insert(out, p)
		end
	end
	return out
end

-- The first planet not reached yet; nil past the last (or without a route).
function Flight.nextPlanet(distance: any, cfg: any): Planet?
	local d = if isFinite(distance) then distance else 0
	for _, p in planets(cfg) do
		if p.Distance > d then
			return p
		end
	end
	return nil
end

function Flight.newState(): State
	return { Distance = 0, CycleDistance = 0 }
end

-- Every tick: the engine's energy moves the ship, at the speed where it is now. Returns the km
-- added (never negative).
function Flight.addEnergy(state: State, mj: any, cfg: any): number
	local km = Flight.kmFromEnergy(mj, cfg, state.Distance)
	state.Distance += km
	state.CycleDistance += km
	return km
end

-- A new flight cycle (morning): the cycle's distance starts again, the mission's stays.
function Flight.startCycle(state: State)
	state.CycleDistance = 0
	state.PlanKm = nil
end

-- The cycle's plan in km (energy, quota: the cycle's MJ). Honest km: what was really flown this cycle
-- + the missing energy at the speed here, so a planet passed makes the plan longer but never rewrites
-- the km already flown. Met: the plan it was met with, never above the flown.
function Flight.planKm(state: State, energy: any, quota: any, cfg: any): number
	local need = if isFinite(quota) then quota else 0
	local have = if isFinite(energy) then energy else 0
	if have >= need then
		return math.min(state.PlanKm or state.CycleDistance, state.CycleDistance)
	end
	local plan = state.CycleDistance + Flight.kmFromEnergy(need - have, cfg, state.Distance)
	return math.floor(plan + 0.01) -- the sum of many small steps: 349,999.99999 is 350,000
end

local function groupThousands(n: number): string
	local text = tostring(n)
	local out = ""
	while #text > 3 do
		out = "," .. string.sub(text, -3) .. out
		text = string.sub(text, 1, -4)
	end
	return text .. out
end

-- "350,000 km", "12.34M km", "2.50B km", "40.00T km". Rounds down: the HUD never shows more than was flown.
function Flight.formatDistance(km: any): string
	if not isFinite(km) or km <= 0 then
		return "0 km"
	end
	local whole = math.floor(km)
	if whole < 1e6 then
		return groupThousands(whole) .. " km"
	end
	local unit, size = "M", 1e6
	if whole >= 1e12 then
		unit, size = "T", 1e12
	elseif whole >= 1e9 then
		unit, size = "B", 1e9
	end
	local hundredths = math.floor(whole / (size / 100)) -- whole units * 100, no float rounding up
	return string.format("%d.%02d%s km", hundredths // 100, hundredths % 100, unit)
end

-- The cheapest price of an item in the "Fuel" section of a shop catalog (Config.Shop.Catalog).
-- nil when the catalog has no fuel with a valid price.
function Flight.cheapestFuelPrice(catalog: any): number?
	if type(catalog) ~= "table" then
		return nil
	end
	local best: number? = nil
	for _, entry in catalog do
		if type(entry) == "table" and entry.Section == "Fuel" and isFinite(entry.Price) and entry.Price > 0 then
			if best == nil or entry.Price < best then
				best = entry.Price
			end
		end
	end
	return best
end

-- slots: the engine's fuel slots ({ Fuel = % }, as in Reactor); spareCells: fresh cells on board;
-- money: the team's balance; cheapestPrice: Flight.cheapestFuelPrice of the shop (nil = no fuel sold).
-- true when nothing burns, nothing is left to load and the team cannot afford a new cell.
function Flight.isOutOfFuel(slots: any, spareCells: any, money: any, cheapestPrice: any): boolean
	if type(slots) == "table" then
		for _, slot in slots do
			if type(slot) == "table" and isFinite(slot.Fuel) and slot.Fuel > 0 then
				return false
			end
		end
	end
	if isFinite(spareCells) and spareCells >= 1 then
		return false
	end
	if isFinite(cheapestPrice) and isFinite(money) and money >= cheapestPrice then
		return false
	end
	return true
end

-- true when `id` is an item of the catalog's "Fuel" section (an order or a delivery box with it
-- counts as a spare cell).
function Flight.isFuelItem(id: any, catalog: any): boolean
	if type(id) ~= "string" or type(catalog) ~= "table" then
		return false
	end
	for _, entry in catalog do
		if type(entry) == "table" and entry.Id == id then
			return entry.Section == "Fuel"
		end
	end
	return false
end

-- The cycle's plan in the task list: "120,000 / 350,000 km" (user, 2026-12-10).
function Flight.progressText(flownKm: any, planKm: any): string
	local flown = (Flight.formatDistance(flownKm):gsub(" km$", ""))
	return flown .. " / " .. Flight.formatDistance(planKm)
end

-- The HUD line under the team's money: "EARTH 1.23M km".
function Flight.hudText(km: any): string
	return "EARTH " .. Flight.formatDistance(km)
end

-- The out-of-fuel countdown under it: "OUT OF FUEL 0:23" (M:SS rounded up; over or broken: 0:00).
function Flight.outOfFuelText(secondsLeft: any): string
	local s = if isFinite(secondsLeft) then math.max(0, math.ceil(secondsLeft)) else 0
	return string.format("OUT OF FUEL %d:%02d", s // 60, s % 60)
end

-- The notice when the countdown starts, and when fuel is found in time.
function Flight.noticeText(seconds: any): string
	local s = if isFinite(seconds) then math.max(0, math.ceil(seconds)) else 0
	return string.format("Out of fuel! Buy or find a fuel cell within %d s", s)
end

function Flight.cancelText(): string
	return "Fuel found: the ship flies on"
end

-- The HUD line under the distance: "NEXT: MARS 54.22M km"; nil past the last planet.
function Flight.nextText(distance: any, cfg: any): string?
	local p = Flight.nextPlanet(distance, cfg)
	if p == nil then
		return nil
	end
	local d = if isFinite(distance) then distance else 0
	return "NEXT: " .. string.upper(p.Name) .. " " .. Flight.formatDistance(p.Distance - d)
end

-- How much faster: "x60", "x1.8" (one decimal below 10, rounded down); nil when not faster.
function Flight.multiplierText(old: any, new: any): string?
	if not isFinite(old) or not isFinite(new) or old <= 0 or new <= old then
		return nil
	end
	local m = new / old
	if m >= 10 then
		return "x" .. tostring(math.floor(m))
	end
	local tenths = math.floor(m * 10 + 1e-9)
	if tenths % 10 == 0 then
		return "x" .. tostring(tenths // 10)
	end
	return string.format("x%d.%d", tenths // 10, tenths % 10)
end

-- The notices for the planets passed from `before` to `after` km: "Mars passed! Speed x1.8".
function Flight.flybyTexts(before: any, after: any, cfg: any): { string }
	local out: { string } = {}
	local speed = Flight.speed(before, cfg)
	for _, p in Flight.passedBetween(before, after, cfg) do
		local new = Flight.speed(p.Distance, cfg)
		local times = Flight.multiplierText(speed, new)
		table.insert(out, if times then string.format("%s passed! Speed %s", p.Name, times) else p.Name .. " passed!")
		speed = new
	end
	return out
end

-- The cycle screen's route row: "Passed: Moon, Mars · Next: Jupiter in 533.40M km". Passed = this
-- cycle (the last cycleDistance km). nil without a route or a distance.
function Flight.routeText(distance: any, cycleDistance: any, cfg: any): string?
	if not isFinite(distance) or #planets(cfg) == 0 then
		return nil
	end
	local flown = if isFinite(cycleDistance) and cycleDistance > 0 then cycleDistance else 0
	local parts = {}
	local names = {}
	for _, p in Flight.passedBetween(distance - flown, distance, cfg) do
		table.insert(names, p.Name)
	end
	if #names > 0 then
		table.insert(parts, "Passed: " .. table.concat(names, ", "))
	end
	local nextPlanet = Flight.nextPlanet(distance, cfg)
	if nextPlanet then
		table.insert(parts, "Next: " .. nextPlanet.Name .. " in " .. Flight.formatDistance(nextPlanet.Distance - distance))
	else
		table.insert(parts, "Every milestone passed")
	end
	return table.concat(parts, " · ")
end

export type HudView = { Distance: string, Warning: string?, Next: string? }

-- What the HUD shows from DayState (Distance, OutOfFuelEndsAt) at server time `now`; with the
-- route (cfg: Config.Flight) also the next planet.
function Flight.hudView(distance: any, endsAt: any, now: number, cfg: any?): HudView
	return {
		Distance = Flight.hudText(distance),
		Warning = if isFinite(endsAt) then Flight.outOfFuelText(endsAt - now) else nil,
		Next = if cfg ~= nil then Flight.nextText(distance, cfg) else nil,
	}
end

-- The out-of-fuel countdown on the server. EndsAt: when the mission is lost (nil = not counting).
export type Watch = { EndsAt: number? }
export type WatchEvent = "Started" | "Cancelled" | "Expired"

function Flight.newWatch(): Watch
	return { EndsAt = nil }
end

-- One check: `out` = Flight.isOutOfFuel right now. Starts the countdown (seconds; broken or
-- negative = none at all), cancels it when fuel turns up, ends it at EndsAt. nil: nothing changed.
function Flight.watchStep(watch: Watch, out: boolean, now: number, seconds: any): WatchEvent?
	local endsAt = watch.EndsAt
	if not out then
		if endsAt ~= nil then
			watch.EndsAt = nil
			return "Cancelled"
		end
		return nil
	end
	if endsAt == nil then
		watch.EndsAt = now + (if isFinite(seconds) and seconds > 0 then seconds else 0)
		return "Started"
	end
	if now >= endsAt then
		watch.EndsAt = nil
		return "Expired"
	end
	return nil
end

return Flight
