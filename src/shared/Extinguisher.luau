--!strict
-- Fire extinguisher rules: charge (seconds of spray left), where the spray reaches, the wall mount.
-- Pure logic, no services; numbers come from Config.Extinguisher.

local Extinguisher = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Charge left after spraying for dt seconds (never below 0; unknown charge = empty).
function Extinguisher.drain(charge: any, dt: any, cfg: any): number
	local c = if isFinite(charge) then math.max(0, charge) else 0
	if not isFinite(dt) or dt <= 0 then
		return c
	end
	return math.max(0, c - dt)
end

function Extinguisher.canSpray(charge: any): boolean
	return isFinite(charge) and charge > 0
end

function Extinguisher.percent(charge: any, cfg: any): number
	if not isFinite(charge) then
		return 0
	end
	return math.floor(math.clamp(charge / cfg.Capacity, 0, 1) * 100 + 0.5)
end

-- "60%" / "empty": on the charge bar and in the item's name.
function Extinguisher.chargeText(charge: any, cfg: any): string
	if not Extinguisher.canSpray(charge) then
		return "empty"
	end
	return Extinguisher.percent(charge, cfg) .. "%"
end

-- Where the powder reaches: SprayRange along the look, or the first thing it hits.
function Extinguisher.sprayEnd(origin: Vector3, look: Vector3, hitPosition: Vector3?, cfg: any): Vector3
	if hitPosition then
		return hitPosition
	end
	if look.Magnitude < 1e-6 then
		return origin
	end
	return origin + look.Unit * cfg.SprayRange
end

-- Where the spray points: the client's look (a direction only, safe to take from the client),
-- made a unit vector; `fallback` (the way the character faces) for anything broken.
function Extinguisher.aimDirection(direction: any, fallback: Vector3): Vector3
	if typeof(direction) ~= "Vector3" then
		return fallback
	end
	local d = direction :: Vector3
	if not (isFinite(d.X) and isFinite(d.Y) and isFinite(d.Z)) or d.Magnitude < 1e-6 then
		return fallback
	end
	return d.Unit
end

-- An extinguisher close to the free wall mount hangs itself up.
function Extinguisher.shouldMount(position: Vector3, mountPosition: Vector3, mountFree: boolean, cfg: any): boolean
	return mountFree and (position - mountPosition).Magnitude <= cfg.MountRange
end

return Extinguisher
