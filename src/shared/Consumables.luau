--!strict
-- Medicine and food rules: healing, tablets, adrenaline and the banana peel.
-- Pure logic, no services; the numbers come from Config.Consumables.

local Consumables = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Consumables.find(kind: any, cfg: any): any
	if type(kind) ~= "string" then
		return nil
	end
	return cfg.Items[kind]
end

-- The word on the item's E prompt ("Eat", "Drink", "Use"), nil for anything else.
function Consumables.actionText(kind: any, cfg: any): string?
	local def = Consumables.find(kind, cfg)
	return def and def.Action
end

-- HP a consumable restores: a fixed amount (Heal) or a share of max health (HealFraction).
function Consumables.healAmount(def: any, maxHealth: number): number
	if def.Heal then
		return def.Heal
	elseif def.HealFraction then
		return def.HealFraction * maxHealth
	end
	return 0
end

function Consumables.healedHealth(health: any, maxHealth: number, amount: any): number
	local h = if isFinite(health) then health else 0
	local a = if isFinite(amount) then math.max(0, amount) else 0
	return math.min(maxHealth, h + a)
end

-- Body radiation after taking it (tablets halve it; other items leave it alone).
function Consumables.radiationAfter(body: number, def: any): number
	return body * (def.RadiationFactor or 1)
end

-- Adrenaline: walk/run speed multiplier while it lasts (boostUntil: server time).
function Consumables.speedMultiplier(boostUntil: any, now: number, adrenaline: any): number
	if isFinite(boostUntil) and now < boostUntil then
		return 1 + adrenaline.SpeedBoost
	end
	return 1
end

-- The items that boost speed (adrenaline, coffee), sorted by kind.
function Consumables.boostKinds(items: { [string]: any }): { string }
	local kinds = {}
	for kind, def in items do
		if def.SpeedBoost then
			table.insert(kinds, kind)
		end
	end
	table.sort(kinds)
	return kinds
end

-- The player attribute with the server time a boost from this item ends ("CoffeeUntil").
function Consumables.boostAttribute(kind: string): string
	return kind .. "Until"
end

-- Speed multiplier from every active boost. boosts: item kind -> end time (server time).
-- Boosts do not add up: the biggest active one counts.
function Consumables.boostMultiplier(boosts: { [string]: any }, now: number, items: { [string]: any }): number
	local best = 0
	for kind, untilTime in boosts do
		local def = items[kind]
		if def and def.SpeedBoost and isFinite(untilTime) and now < untilTime then
			best = math.max(best, def.SpeedBoost)
		end
	end
	return 1 + best
end

-- Under the day timer while a boost lasts. name: what to call it (default ADRENALINE).
function Consumables.boostText(now: number, boostUntil: any, name: string?): string
	if not isFinite(boostUntil) or boostUntil <= now then
		return ""
	end
	local s = math.max(0, math.ceil(boostUntil - now - 1e-9))
	return string.format("%s  %d:%02d", name or "ADRENALINE", s // 60, s % 60)
end

-- Is the character (its root part) standing on the peel?
function Consumables.stepsOnPeel(peelPosition: Vector3, rootPosition: Vector3, cfg: any): boolean
	local sideways = Vector3.new(rootPosition.X - peelPosition.X, 0, rootPosition.Z - peelPosition.Z)
	local above = rootPosition.Y - peelPosition.Y
	return sideways.Magnitude <= cfg.Peel.TripRadius and above > 0 and above <= cfg.Peel.TripHeight
end

-- Not while already on the floor, and not in the second (Cooldown) after getting up.
function Consumables.canTrip(lastTripAt: number?, now: number, cfg: any): boolean
	if lastTripAt == nil then
		return true
	end
	return now >= lastTripAt + cfg.Peel.TripSeconds + cfg.Peel.Cooldown
end

return Consumables
