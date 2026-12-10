--!strict
-- Rules for physical items (fuel rods, hazmat suits, containers). Pure logic, no services;
-- numbers come from Config.Items. The server decides; the client only asks and draws.

export type GrabDecision = "Ok" | "Taken" | "HandsFull" | "TooFar"
export type LockerDecision = "Ok" | "Full" | "Dirty"
export type Slot = { Position: Vector3, Free: boolean }

local Extinguisher = require(script.Parent.Extinguisher)
local Kitchen = require(script.Parent.Kitchen)
local Puddles = require(script.Parent.Puddles)

local Carry = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- The item root for whatever the mouse points at: the part itself, or the PrimaryPart of the
-- model item it belongs to (kinds: Config.Items.Kinds). nil for anything that is not an item.
function Carry.findItemRoot(instance: Instance?, kinds: { [string]: any }): BasePart?
	local function isKind(kind: any): boolean
		return type(kind) == "string" and kinds[kind] ~= nil
	end
	local current = instance
	while current and current ~= workspace and current ~= game do
		if current:IsA("BasePart") and isKind(current:GetAttribute("ItemKind")) then
			return current
		end
		if current:IsA("Model") then
			local primary = current.PrimaryPart
			if primary and isKind(primary:GetAttribute("ItemKind")) then
				return primary
			end
		end
		current = current.Parent
	end
	return nil
end

-- What the hover outline goes round for an item root: the item's "Look" model when it has one
-- (an invisible root with a model welded on, like the fuel capsule), the whole model for a model
-- item, the part itself otherwise.
function Carry.highlightTarget(root: Instance?): Instance?
	if root == nil then
		return nil
	end
	local look = root:FindFirstChild("Look")
	if look and look:IsA("Model") then
		return look
	end
	local model = root.Parent
	if model and model:IsA("Model") and model.PrimaryPart == root then
		return model
	end
	return root
end

-- The name shown when looking at an item (fuel rods by their fuel). config: the whole Config.
function Carry.itemLabel(item: Instance, config: any): string
	local kind = item:GetAttribute("ItemKind")
	if kind == "FuelRod" then
		local fuel = config.FuelTypes[item:GetAttribute("FuelType")] or config.FuelTypes.U235
		local name = fuel.Name .. " Cell"
		if item:GetAttribute("Spent") == true then
			return "Spent " .. name
		end
		-- a rod taken out of the reactor early shows what is left
		local left = item:GetAttribute("Fuel")
		if type(left) == "number" and left < 100 then
			return string.format("%s %d%%", name, math.max(1, math.floor(left + 0.5)))
		end
		return name
	end
	local kindCfg = type(kind) == "string" and config.Items.Kinds[kind]
	if kind == "FireExtinguisher" and kindCfg then
		return kindCfg.Label .. " " .. Extinguisher.chargeText(item:GetAttribute("Charge"), config.Extinguisher)
	end
	if kindCfg and item:GetAttribute("Contaminated") == true then
		-- wiped a toxic puddle: "Contaminated mop 3/5", "Contaminated mop cloth"
		local label = "Contaminated " .. string.lower(kindCfg.Label)
		return if kind == "Mop" then Puddles.mopLabel(label, item:GetAttribute("Uses"), config.Puddles) else label
	end
	if kind == "Mop" and kindCfg then
		return Puddles.mopLabel(kindCfg.Label, item:GetAttribute("Uses"), config.Puddles)
	end
	if kindCfg and config.Kitchen and config.Consumables and config.Consumables.Items[kind] ~= nil then
		-- food: spoiled, warm, how fresh
		return Kitchen.foodLabel(kindCfg.Label, item:GetAttributes(), config.Kitchen)
	end
	return if kindCfg then kindCfg.Label else "?"
end

-- holder: who holds the item now (nil = free); distance: studs from the character (nil = no character).
function Carry.canGrab(holder: any, holdingSomething: boolean, distance: any, cfg: any): GrabDecision
	if holder ~= nil then
		return "Taken"
	elseif holdingSomething then
		return "HandsFull"
	elseif not isFinite(distance) or distance > cfg.GrabRange then
		return "TooFar"
	end
	return "Ok"
end

-- Where a held item floats: HoldDistance studs from origin along the look direction.
function Carry.holdTarget(origin: Vector3, look: Vector3, cfg: any): Vector3
	if look.Magnitude < 1e-6 then
		return origin
	end
	return origin + look.Unit * cfg.HoldDistance
end

-- The hold target pulled in front of whatever is between the origin (the head) and the target:
-- a held item never floats behind a wall, so it can't be pushed through one either.
-- hitPosition: where a ray from origin to target hit something (nil = nothing in the way).
function Carry.clampToHit(origin: Vector3, target: Vector3, hitPosition: Vector3?, cfg: any): Vector3
	if hitPosition == nil then
		return target
	end
	local offset = target - origin
	if offset.Magnitude < 1e-6 then
		return origin
	end
	local reach = math.max(0, (hitPosition - origin).Magnitude - cfg.WallPadding)
	return origin + offset.Unit * math.min(reach, offset.Magnitude)
end

-- A held item stuck on a corner (farther than GhostDistance from where it should be) passes
-- through the obstacle until it catches up.
function Carry.shouldGhost(distanceToTarget: any, cfg: any): boolean
	return isFinite(distanceToTarget) and distanceToTarget > cfg.GhostDistance
end

-- The client moves a held item (it owns the physics); the server drops it if it gets too far.
function Carry.isHoldValid(itemPosition: Vector3, holderPosition: Vector3?, cfg: any): boolean
	if holderPosition == nil then
		return false
	end
	return (itemPosition - holderPosition).Magnitude <= cfg.HoldMaxDistance
end

-- The closest free slot within InsertRange of the rod, or nil.
function Carry.nearestFreeSlot(rodPosition: Vector3, slots: { Slot }, cfg: any): number?
	local best: number? = nil
	local bestDistance = cfg.InsertRange
	for index, slot in slots do
		if slot.Free then
			local distance = (slot.Position - rodPosition).Magnitude
			if distance <= bestDistance then
				best, bestDistance = index, distance
			end
		end
	end
	return best
end

function Carry.containerAccepts(count: number, capacity: number, itemIsContainer: boolean): boolean
	return not itemIsContainer and count < capacity
end

-- Is the point over the open top of a container (or inside it)? Footprint of the box, from its
-- bottom up to ContainerDropMargin above its top.
function Carry.isOverOpening(cframe: CFrame, size: Vector3, point: Vector3, cfg: any): boolean
	local p = cframe:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Z) <= half.Z and p.Y >= -half.Y and p.Y <= half.Y + cfg.ContainerDropMargin
end

-- Local offset (from the container's center) of the place for item number `index`:
-- a 3 x 2 grid on the floor, then a second layer above.
function Carry.containerSlotOffset(index: number, size: Vector3): Vector3
	local i = index - 1
	local column, row, layer = i % 3, (i // 3) % 2, i // 6
	local x = (column - 1) * size.X / 4
	local z = (row - 0.5) * size.Z / 3
	local y = -size.Y / 2 + size.Y * (0.2 + 0.3 * layer)
	return Vector3.new(x, math.min(y, size.Y / 2 - 0.1), z)
end

-- A suit put back into the hazmat locker: only clean suits, while there is room.
function Carry.lockerAccepts(count: number, radiation: any, cfg: any): LockerDecision
	if not isFinite(radiation) or radiation >= cfg.CleanSuitBelow then
		return "Dirty"
	elseif count >= cfg.LockerCapacity then
		return "Full"
	end
	return "Ok"
end

-- The hazmat locker's E prompt: how many suits it holds (shown only up close, like the prompt).
function Carry.lockerPromptText(count: any, capacity: number): string
	return string.format("Hazmat suits %s/%d", if isFinite(count) then tostring(count) else "?", capacity)
end

-- Items that open (the delivery box): a press shorter than TapSeconds is a click that opens it,
-- a longer one grabs it.
function Carry.tapOrHold(pressSeconds: any, cfg: any): "Tap" | "Hold"
	if isFinite(pressSeconds) and pressSeconds >= cfg.TapSeconds then
		return "Hold"
	end
	return "Tap"
end

function Carry.opensOnTap(kind: any, kinds: { [string]: any }): boolean
	local kindCfg = type(kind) == "string" and kinds[kind]
	return kindCfg ~= nil and kindCfg ~= false and kindCfg.Opens == true
end

local function kindFlag(kind: any, kinds: { [string]: any }, flag: string): boolean?
	local kindCfg = if type(kind) == "string" then kinds[kind] else nil
	if kindCfg == nil then
		return nil -- unknown kind
	end
	return kindCfg[flag] == true
end

-- Held loose (a dead body): no AlignOrientation, it hangs and swings instead of turning with you.
function Carry.dangles(kind: any, kinds: { [string]: any }): boolean
	return kindFlag(kind, kinds, "Dangles") == true
end

-- The floating name over a hovered item (none for a dead body).
function Carry.showsLabel(kind: any, kinds: { [string]: any }): boolean
	return kindFlag(kind, kinds, "NoLabel") ~= true
end

-- Can it go into a container or out of the world (personal locker, fridge, inventory)?
-- Never for a dead body; unknown kinds: no.
function Carry.canStore(kind: any, kinds: { [string]: any }): boolean
	return kindFlag(kind, kinds, "NoStore") == false
end

-- A held item stuck on a corner passes through it (on), and gets each part's own CanCollide back
-- when it catches up (off). saved: part -> CanCollide before ghosting, kept between calls.
-- Parts inside a container are left alone (they never collide).
function Carry.setGhost(parts: { Instance }, on: boolean, saved: { [BasePart]: boolean })
	if on then
		for _, part in parts do
			if part:IsA("BasePart") and part:GetAttribute("InContainer") ~= true and saved[part] == nil then
				saved[part] = part.CanCollide
				part.CanCollide = false
			end
		end
	else
		for part, canCollide in saved do
			part.CanCollide = canCollide
			saved[part] = nil
		end
	end
end

-- The dot in the middle of the screen (first person): bigger over an item you can grab,
-- small while your hands are full.
function Carry.crosshairSize(hoveringItem: boolean, holding: boolean, cfg: any): number
	if hoveringItem and not holding then
		return cfg.CrosshairHoverSize
	end
	return cfg.CrosshairSize
end

-- The slowest of the speed limits (Tired, carrying something heavy); nil = no limit.
function Carry.speedLimit(tiredSpeed: number?, heavySpeed: number?): number?
	if tiredSpeed and heavySpeed then
		return math.min(tiredSpeed, heavySpeed)
	end
	return tiredSpeed or heavySpeed
end

return Carry
