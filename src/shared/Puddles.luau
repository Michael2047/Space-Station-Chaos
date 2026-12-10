--!strict
-- Rules for puddles and the mop: when the next puddle appears and where, how long leak drops
-- fall, who may mop, the mop's wear
-- (it breaks after Config.Puddles.MopDurability puddles), slipping in a puddle and the list of
-- spots (Shared.PuddleSpots). Pure logic, no services; numbers come from Config.Puddles (cfg).

export type Spot = { Id: string, Kind: string, Position: Vector3 }
export type MopDecision = "Ok" | "NoMop" | "TooFar"
export type WipeResult = { UsesLeft: number, Contaminated: boolean, Broken: boolean }

local Puddles = {}

-- CollectionService tag on toxic puddle parts: RadiationServer makes them radiate.
Puddles.TOXIC_TAG = "ToxicPuddle"

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Wipes left on a mop: a missing or broken count is a new mop; never above a new one, never below 0.
local function usesOf(uses: any, cfg: any): number
	if not isFinite(uses) then
		return cfg.MopDurability
	end
	return math.clamp(math.floor(uses), 0, cfg.MopDurability)
end

-- The spot for the next puddle: random01 (0..1) spread over the spots with no puddle lying there
-- (taken: spot id -> true). nil when every spot has its puddle.
function Puddles.pickFreeSpot(spots: { Spot }, taken: { [string]: any }, random01: any): Spot?
	local free = {}
	for _, spot in spots do
		if not taken[spot.Id] then
			table.insert(free, spot)
		end
	end
	if #free == 0 then
		return nil
	end
	local r = if isFinite(random01) then math.clamp(random01, 0, 1) else 0
	return free[math.min(#free, math.floor(r * #free) + 1)]
end

-- One timer for the whole station: before nextAt nothing happens; when it runs out one puddle
-- appears at a free spot (nil if all are taken) and the timer starts again, `delay` from now.
-- No timer yet (nil) = start one. Returns the spot to place (or nil) and the new nextAt.
function Puddles.spawnStep(nextAt: any, now: number, spots: { Spot }, taken: { [string]: any }, random01: any, delay: number): (Spot?, number)
	if not isFinite(nextAt) then
		return nil, now + delay
	end
	if now < nextAt then
		return nil, nextAt
	end
	return Puddles.pickFreeSpot(spots, taken, random01), now + delay
end

-- Seconds a drop that starts at `speed` (studs/s down) and speeds up by `acceleration` (studs/s²)
-- takes to fall `height` studs: its lifetime, so it ends on the floor and not under it. 0 = no fall.
function Puddles.dripLifetime(height: any, speed: any, acceleration: any): number
	if not isFinite(height) or not isFinite(speed) or not isFinite(acceleration) or height <= 0 or acceleration <= 0 then
		return 0
	end
	return (-speed + math.sqrt(speed * speed + 2 * acceleration * height)) / acceleration
end

-- Seconds until the next puddle: random01 (0..1) spread over RespawnMin..MaxSeconds.
function Puddles.respawnDelay(random01: any, cfg: any): number
	local r = if isFinite(random01) then math.clamp(random01, 0, 1) else 0
	return cfg.RespawnMinSeconds + r * (cfg.RespawnMaxSeconds - cfg.RespawnMinSeconds)
end

-- The server's check before mopping: a mop with wipes left in the hands, close enough.
-- distance: studs from the character to the puddle (nil = no character).
function Puddles.canMop(heldKind: any, usesLeft: any, distance: any, cfg: any): MopDecision
	if heldKind ~= "Mop" or usesOf(usesLeft, cfg) <= 0 then
		return "NoMop"
	elseif not isFinite(distance) or distance > cfg.MopRange then
		return "TooFar"
	end
	return "Ok"
end

-- One wipe: a wipe used up; a toxic puddle contaminates the mop for good; the last wipe breaks it.
function Puddles.wipe(usesLeft: any, contaminated: any, puddleKind: any, cfg: any): WipeResult
	local left = math.max(0, usesOf(usesLeft, cfg) - 1)
	local kind = type(puddleKind) == "string" and cfg.Kinds[puddleKind]
	local toxic = kind ~= nil and kind ~= false and kind.Toxic == true
	return { UsesLeft = left, Contaminated = contaminated == true or toxic, Broken = left <= 0 }
end

-- Has the player held the right mouse button on the puddle long enough? startedAt: when the
-- server heard the wipe start (its own clock); MopLatency allows for a little network delay.
function Puddles.mopDone(startedAt: any, now: number, cfg: any): boolean
	if not isFinite(startedAt) then
		return false
	end
	return now - startedAt >= cfg.MopSeconds - cfg.MopLatency - 1e-9
end

-- Is this puddle kind toxic (Config.Puddles.Kinds[kind].Toxic)?
function Puddles.isToxic(puddleKind: any, cfg: any): boolean
	local kind = type(puddleKind) == "string" and cfg.Kinds[puddleKind]
	return kind ~= nil and kind ~= false and kind.Toxic == true
end

-- HP lost over dt seconds: ToxicDamagePerSecond while standing in a toxic puddle, nothing in a
-- hazmat suit (or out of it, or for a broken dt).
function Puddles.toxicDamage(inToxicPuddle: boolean, wearingSuit: boolean, dt: any, cfg: any): number
	if not inToxicPuddle or wearingSuit or not isFinite(dt) or dt <= 0 then
		return 0
	end
	return cfg.ToxicDamagePerSecond * dt
end

-- "Mop 3/5": the mop's name with its wipes left.
function Puddles.mopLabel(label: string, usesLeft: any, cfg: any): string
	return string.format("%s %d/%d", label, usesOf(usesLeft, cfg), cfg.MopDurability)
end

-- Is a character (its root part) standing in the puddle? Within TripRadius sideways, above it
-- by no more than TripHeight (not on the floor below, not on a balcony above).
function Puddles.stepsIn(puddlePosition: Vector3, rootPosition: Vector3, cfg: any): boolean
	local sideways = Vector3.new(rootPosition.X - puddlePosition.X, 0, rootPosition.Z - puddlePosition.Z)
	local above = rootPosition.Y - puddlePosition.Y
	return sideways.Magnitude <= cfg.TripRadius and above > 0 and above <= cfg.TripHeight
end

-- Not while already on the floor, and not in the Cooldown after getting up.
function Puddles.canTrip(lastTripAt: number?, now: number, cfg: any): boolean
	if lastTripAt == nil then
		return true
	end
	return now >= lastTripAt + cfg.TripSeconds + cfg.Cooldown
end

-- The usable spots of a list (Shared.PuddleSpots.Spots): a string id seen for the first time,
-- a known kind and a Vector3 position. Anything else is skipped.
function Puddles.validSpots(spots: any, cfg: any): { Spot }
	local list, seen = {}, {}
	if type(spots) ~= "table" then
		return list
	end
	for _, spot in spots do
		if
			type(spot) == "table"
			and type(spot.Id) == "string"
			and not seen[spot.Id]
			and type(spot.Kind) == "string"
			and cfg.Kinds[spot.Kind] ~= nil
			and typeof(spot.Position) == "Vector3"
		then
			seen[spot.Id] = true
			table.insert(list, { Id = spot.Id, Kind = spot.Kind, Position = spot.Position })
		end
	end
	return list
end

return Puddles
