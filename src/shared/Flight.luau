--!strict
-- Flight: how far the ship has got from Earth. Pure logic, no services; numbers come from
-- Config.Flight. The engine (Reactor) still makes energy in MJ every tick; Flight turns that energy
-- into km. Score of a mission = State.Distance; the cycle's quota is shown in km too.
-- A mission is also lost when the ship can never move again (isOutOfFuel): the server (FlightServer)
-- warns and counts down Config.Flight.OutOfFuelSeconds first (watchStep), the HUD shows hudView.

export type State = {
	Distance: number, -- km from Earth over the whole mission
	CycleDistance: number, -- km flown this cycle (for the cycle's quota and summary)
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

-- km the ship gets for `mj` of engine energy. 0 for broken, negative or endless energy.
function Flight.kmFromEnergy(mj: any, cfg: any): number
	if not isFinite(mj) or mj <= 0 then
		return 0
	end
	local km = mj * kmPerMJ(cfg)
	return if isFinite(km) then km else 0
end

function Flight.newState(): State
	return { Distance = 0, CycleDistance = 0 }
end

-- Every tick: the engine's energy moves the ship. Returns the km added (never negative).
function Flight.addEnergy(state: State, mj: any, cfg: any): number
	local km = Flight.kmFromEnergy(mj, cfg)
	state.Distance += km
	state.CycleDistance += km
	return km
end

-- A new flight cycle (morning): the cycle's distance starts again, the mission's stays.
function Flight.startCycle(state: State)
	state.CycleDistance = 0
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

-- "350,000 km", "12.34M km", "2.50B km". Rounds down: the HUD never shows more than was flown.
function Flight.formatDistance(km: any): string
	if not isFinite(km) or km <= 0 then
		return "0 km"
	end
	local whole = math.floor(km)
	if whole < 1e6 then
		return groupThousands(whole) .. " km"
	end
	local unit, size = "M", 1e6
	if whole >= 1e9 then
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

export type HudView = { Distance: string, Warning: string? }

-- What the HUD shows from DayState (Distance, OutOfFuelEndsAt) at server time `now`.
function Flight.hudView(distance: any, endsAt: any, now: number): HudView
	return {
		Distance = Flight.hudText(distance),
		Warning = if isFinite(endsAt) then Flight.outOfFuelText(endsAt - now) else nil,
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
