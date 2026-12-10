--!strict
-- Rules for garbage processing: what is toxic, what a sealed box is worth, moving along the
-- conveyor and the sale texts. Pure logic, no services. Numbers: Config.Waste (cfg) and
-- Config.Items (itemsCfg).

export type Content = { Kind: string?, Radiation: number?, Contaminated: boolean? }

local Waste = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Is a point inside a part's box (the packaging machine's seal zone)?
function Waste.isInside(cframe: CFrame, size: Vector3, point: Vector3): boolean
	local p = cframe:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

-- Toxic waste: fuel rods (spent or not), hazmat suits with radiation on them and anything
-- contaminated (a mop or its cloth that wiped a toxic puddle: the Contaminated attribute).
function Waste.isToxic(kind: any, radiation: any, itemsCfg: any, contaminated: any?): boolean
	if contaminated == true or kind == "FuelRod" then
		return true
	end
	if kind == "HazmatSuit" then
		return isFinite(radiation) and radiation >= itemsCfg.CleanSuitBelow
	end
	return false
end

-- What a sealed box pays: per item inside, if every item matches the box (Holds); a box with
-- the wrong waste in it, one with a Worthless item (poop) in it, an empty one, or anything that is
-- not a box is worth 0.
function Waste.boxValue(boxKind: any, contents: { Content }, cfg: any, itemsCfg: any): number
	local box = type(boxKind) == "string" and cfg.Boxes[boxKind]
	if not box or #contents == 0 then
		return 0
	end
	local wantToxic = box.Holds == "Toxic"
	local kinds = itemsCfg.Kinds
	for _, item in contents do
		local kind = kinds and kinds[item.Kind]
		if kind and kind.Worthless then
			return 0 -- e.g. poop: free to make, so a box with it sells for nothing
		end
		if Waste.isToxic(item.Kind, item.Radiation, itemsCfg, item.Contaminated) ~= wantToxic then
			return 0
		end
	end
	return #contents * (if wantToxic then cfg.ToxicItemPrice else cfg.OrdinaryItemPrice)
end

-- The sealed version of a box; nil for anything else (it passes the machine unchanged).
function Waste.sealedKind(kind: any, cfg: any): string?
	local box = type(kind) == "string" and cfg.Boxes[kind]
	return if box then box.Sealed else nil
end

function Waste.isSealed(kind: any, cfg: any): boolean
	if type(kind) ~= "string" then
		return false
	end
	for _, box in cfg.Boxes do
		if box.Sealed == kind then
			return true
		end
	end
	return false
end

-- Is a point over the top of a part (the belt or the sale pad): inside its footprint, from its
-- top surface up to `height` studs above it.
function Waste.isAbove(cframe: CFrame, size: Vector3, point: Vector3, height: number): boolean
	local p = cframe:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Z) <= half.Z and p.Y >= half.Y - 0.01 and p.Y <= half.Y + height
end

-- The lever is an on/off switch for the belt.
function Waste.leverText(running: boolean): string
	return if running then "Stop conveyor" else "Start conveyor"
end

-- The speed a belt surface gets: while on, `speed` studs/s along `direction`. A belt part never
-- moves itself; this speed makes physics carry whatever lies on it (items and players).
function Waste.beltVelocity(running: boolean, direction: Vector3, speed: number): Vector3
	if not running or direction.Magnitude < 1e-6 then
		return Vector3.zero
	end
	return direction.Unit * speed
end

-- The packaging machine hurts a player once each time they ride into it (not every moment inside).
function Waste.shouldHurt(wasInside: boolean, isInside: boolean): boolean
	return isInside and not wasInside
end

function Waste.sellText(label: string, worth: number): string
	if worth > 0 then
		return string.format("Jettisoned %s for %d", label, worth)
	end
	return label .. " was worth nothing: wrong or no waste inside"
end

return Waste
