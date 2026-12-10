--!strict
-- Player radiation rules. Pure logic, no services; all numbers come from Config.Radiation.
--
-- Every player has a radiation level in % on the body, and on the hazmat suit while wearing one.
-- The suit takes all the radiation; once it is full (Max) the rest goes to the body.
-- Sources (% per second): radiation zones (the strongest one counts; the reactor hall follows the
-- reactor's reading), a carried fuel rod, and hot suits (above SuitEmitAbove) nearby.
-- The shower cleans the body. A body at Max loses health.

export type State = {
	Suit: number?, -- % on the suit, nil = no suit
	Body: number, -- % on the body
}
export type RodKind = "Fresh" | "Spent"
export type BarInfo = { Label: string, Percent: number, Note: string? }

local Radiation = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- % per second inside a zone. The reactor hall scales with the reactor's reading (mSv/h).
function Radiation.zoneRate(zone: string?, reactorReading: any, cfg: any): number
	local zoneCfg = zone and cfg.Zones[zone]
	if zoneCfg == nil then
		return 0
	end
	if not zoneCfg.FollowsReactor then
		return zoneCfg.Rate
	end
	local reading = if isFinite(reactorReading) then math.max(0, reactorReading) else cfg.ReactorReference
	return math.min(zoneCfg.Rate * reading / cfg.ReactorReference, cfg.ZoneMaxRate)
end

-- Is the point inside the box (a zone part's CFrame and Size)? The edge counts as inside.
function Radiation.isInside(cframe: CFrame, size: Vector3, point: Vector3): boolean
	local localPoint = cframe:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(localPoint.X) <= half.X + 1e-6
		and math.abs(localPoint.Y) <= half.Y + 1e-6
		and math.abs(localPoint.Z) <= half.Z + 1e-6
end

function Radiation.rodRate(kind: any, cfg: any): number
	if kind == "Fresh" then
		return cfg.FreshRodRate
	elseif kind == "Spent" then
		return cfg.SpentRodRate
	end
	return 0
end

-- A suit with more than SuitEmitAbove % radiates to the players around it.
function Radiation.isEmitting(level: any, cfg: any): boolean
	return isFinite(level) and level > cfg.SuitEmitAbove
end

export type Emitter = { Distance: any, Rate: any }

-- % per second from things radiating nearby (hot suits, rods lying around): every emitter within
-- SuitEmitRange studs adds its own Rate.
function Radiation.emitterRate(emitters: { Emitter }, cfg: any): number
	local total = 0
	for _, emitter in emitters do
		local distance, rate = emitter.Distance, emitter.Rate
		if isFinite(distance) and isFinite(rate) and rate > 0 and math.max(0, distance) <= cfg.SuitEmitRange then
			total += rate
		end
	end
	return total
end

-- A fuel rod that is not in the player's hands radiates this much around it.
function Radiation.lyingRodRate(kind: any, cfg: any): number
	if kind == "Fresh" then
		return cfg.LyingFreshRodRate
	elseif kind == "Spent" then
		return cfg.LyingSpentRodRate
	end
	return 0
end

-- Total % per second: the strongest zone the player stands in + the carried rod + emitters around.
function Radiation.exposure(zoneRates: { number }, rod: any, emitterDistances: { Emitter }, cfg: any): number
	local strongest = 0
	for _, rate in zoneRates do
		if isFinite(rate) and rate > strongest then
			strongest = rate
		end
	end
	return strongest + Radiation.rodRate(rod, cfg) + Radiation.emitterRate(emitterDistances, cfg)
end

function Radiation.newState(): State
	return { Suit = nil, Body = 0 }
end

-- Adds radiation: to the suit first, what does not fit goes to the body (both capped at Max).
function Radiation.absorb(state: State, amount: any, cfg: any): State
	if not isFinite(amount) or amount <= 0 then
		return state
	end
	local rest = amount
	local suit = state.Suit
	if suit ~= nil then
		local room = math.max(0, cfg.Max - suit)
		local taken = math.min(room, rest)
		state.Suit = suit + taken
		rest -= taken
	end
	if rest > 0 then
		state.Body = math.min(cfg.Max, state.Body + rest)
	end
	return state
end

-- The shower washes the body (the suit stays dirty: take it off at the suit drop).
function Radiation.clean(state: State, amount: any): State
	if isFinite(amount) and amount > 0 then
		state.Body = math.max(0, state.Body - amount)
	end
	return state
end

-- Health lost in dt seconds: only a fully contaminated body (at Max) is hurt.
function Radiation.damage(body: any, dt: any, cfg: any): number
	if not isFinite(body) or not isFinite(dt) or dt <= 0 or body < cfg.Max then
		return 0
	end
	return cfg.BodyDamagePerSecond * dt
end

-- Standing below a shower head and within ShowerRadius studs of it sideways.
function Radiation.isUnderShower(headPosition: Vector3, playerPosition: Vector3, cfg: any): boolean
	if playerPosition.Y >= headPosition.Y then
		return false
	end
	local sideways = Vector3.new(playerPosition.X - headPosition.X, 0, playerPosition.Z - headPosition.Z)
	return sideways.Magnitude <= cfg.ShowerRadius
end

-- Puts on a clean suit; false when already wearing one.
function Radiation.wear(state: State): boolean
	if state.Suit ~= nil then
		return false
	end
	state.Suit = 0
	return true
end

-- Takes the suit off; returns its radiation (nil without a suit).
function Radiation.takeOff(state: State): number?
	local suit = state.Suit
	state.Suit = nil
	return suit
end

local function percent(value: any): number
	return if isFinite(value) then math.floor(math.max(0, value) + 0.5) else 0
end

-- What the bar shows: the suit while wearing one (with a note if the body under it is dirty),
-- otherwise the body.
function Radiation.barInfo(suit: any, body: any): BarInfo
	local bodyPercent = percent(body)
	if isFinite(suit) then
		return {
			Label = "SUIT",
			Percent = percent(suit),
			Note = if bodyPercent > 0 then "BODY " .. bodyPercent .. "%" else nil,
		}
	end
	return { Label = "BODY", Percent = bodyPercent, Note = nil }
end

-- The bar's color: High above the suit emission limit (a suit that radiates), Medium from half.
function Radiation.barLevel(value: any, cfg: any): "Low" | "Medium" | "High"
	if not isFinite(value) or value < cfg.Max / 2 then
		return "Low"
	elseif value > cfg.SuitEmitAbove then
		return "High"
	end
	return "Medium"
end

-- A sick body coughs: from CoughFrom % of Max at once (lastCough nil), then every CoughEverySeconds.
-- lastCough / now: os.clock() seconds; the server forgets lastCough when the body drops below.
function Radiation.coughDue(body: any, lastCough: number?, now: number, cfg: any): boolean
	if not isFinite(body) or body / cfg.Max * 100 < cfg.CoughFrom then
		return false
	end
	return lastCough == nil or now - lastCough >= cfg.CoughEverySeconds
end

-- The RAD bar's outline pulses red from BarAlarmFrom % of Max on the body.
function Radiation.barAlarm(body: any, cfg: any): boolean
	return isFinite(body) and body / cfg.Max * 100 >= cfg.BarAlarmFrom
end

return Radiation
