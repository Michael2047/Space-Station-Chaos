--!strict
-- Galley rules: coffee machine, vending machine, microwave, fridge, food spoilage and what
-- spoiled food does (a gas cloud or a puddle). Pure logic, no services; numbers: Config.Kitchen.

export type Decision =
	"Ok"
	| "Blackout"
	| "Busy"
	| "NoMoney"
	| "Unknown"
	| "NothingToHeat"
	| "CantHeat"
	| "Spoiled"
	| "AlreadyWarm"
export type Hazard = "Gas" | "Puddle"

local Kitchen = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- spoilage ------------------------------------------------------------------------------------

function Kitchen.isPerishable(kind: any, cfg: any): boolean
	return type(kind) == "string" and cfg.Spoil.Perishable[kind] == true
end

-- Fresh seconds left after `dt` seconds (slower in the fridge), never below 0.
-- A missing or broken fresh time counts as fresh food.
function Kitchen.spoilStep(freshLeft: any, dt: any, inFridge: boolean, cfg: any): number
	local left = if isFinite(freshLeft) then freshLeft else cfg.Spoil.FreshSeconds
	if not isFinite(dt) or dt <= 0 then
		return left
	end
	local rate = if inFridge then 1 / cfg.Fridge.SpoilSlowdown else 1
	return math.max(0, left - dt * rate)
end

function Kitchen.isSpoiled(freshLeft: any): boolean
	return isFinite(freshLeft) and freshLeft <= 0
end

function Kitchen.freshPercent(freshLeft: any, cfg: any): number
	if not isFinite(freshLeft) then
		return 100
	end
	local percent = math.floor(freshLeft / cfg.Spoil.FreshSeconds * 100 + 0.5)
	return math.clamp(percent, 0, 100)
end

-- The name shown for food. state: the item's attributes { Perishable, FreshLeft, Spoiled, Warm }.
function Kitchen.foodLabel(name: string, state: { [string]: any }, cfg: any): string
	if state.Spoiled == true then
		return "Spoiled " .. name
	end
	local label = if state.Warm == true then "Warm " .. name else name
	if state.Perishable == true then
		local percent = Kitchen.freshPercent(state.FreshLeft, cfg)
		if percent < 100 then
			label ..= string.format(" (fresh %d%%)", percent)
		end
	end
	return label
end

-- eating --------------------------------------------------------------------------------------

-- How much of the food's healing you get: spoiled food heals nothing, warm food heals more.
function Kitchen.healMultiplier(spoiled: boolean, warm: boolean, cfg: any): number
	if spoiled then
		return 0
	end
	return if warm then cfg.Microwave.WarmMultiplier else 1
end

-- What eating spoiled food does; roll is a random number in [0, 1).
function Kitchen.pickHazard(roll: any, cfg: any): Hazard
	if isFinite(roll) and roll < cfg.Gas.Chance then
		return "Gas"
	end
	return "Puddle"
end

function Kitchen.inGas(center: Vector3, point: Vector3, cfg: any): boolean
	return (point - center).Magnitude <= cfg.Gas.Radius
end

-- Is the character (its root part) standing in the puddle?
function Kitchen.inPuddle(puddle: Vector3, root: Vector3, cfg: any): boolean
	local sideways = Vector3.new(root.X - puddle.X, 0, root.Z - puddle.Z)
	local above = root.Y - puddle.Y
	return sideways.Magnitude <= cfg.Puddle.Radius and above > 0 and above <= cfg.Puddle.Height
end

function Kitchen.damage(perSecond: number, dt: any): number
	if not isFinite(dt) or dt <= 0 then
		return 0
	end
	return perSecond * dt
end

-- coffee machine ------------------------------------------------------------------------------

function Kitchen.canBrew(money: any, blackout: boolean, brewing: boolean, cfg: any): Decision
	if blackout then
		return "Blackout"
	elseif brewing then
		return "Busy"
	elseif not isFinite(money) or money < cfg.Coffee.Price then
		return "NoMoney"
	end
	return "Ok"
end

-- vending machine -----------------------------------------------------------------------------

function Kitchen.findSnack(id: any, cfg: any): any
	if type(id) ~= "string" then
		return nil
	end
	for _, entry in cfg.Vending.Snacks do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

-- id comes from the client: anything that is not on the machine is Unknown.
function Kitchen.canBuySnack(id: any, money: any, blackout: boolean, cfg: any): Decision
	local entry = Kitchen.findSnack(id, cfg)
	if entry == nil then
		return "Unknown"
	elseif blackout then
		return "Blackout"
	elseif not isFinite(money) or money < entry.Price then
		return "NoMoney"
	end
	return "Ok"
end

function Kitchen.snackButtonText(entry: any): string
	return string.format("%s  -  %d PM", entry.Name, entry.Price)
end

-- microwave -----------------------------------------------------------------------------------

-- kind: what the player holds (nil = nothing).
function Kitchen.canHeat(kind: any, spoiled: boolean, warm: boolean, blackout: boolean, heating: boolean, cfg: any): Decision
	if kind == nil then
		return "NothingToHeat"
	elseif type(kind) ~= "string" or not cfg.Microwave.Heats[kind] then
		return "CantHeat"
	elseif blackout then
		return "Blackout"
	elseif heating then
		return "Busy"
	elseif spoiled then
		return "Spoiled"
	elseif warm then
		return "AlreadyWarm"
	end
	return "Ok"
end

local TEXTS: { [string]: string } = {
	Ok = "",
	Blackout = "No power",
	Busy = "It is busy, wait a moment",
	NoMoney = "Not enough Power Money",
	Unknown = "That is not in the machine",
	NothingToHeat = "Bring a Ready meal to heat it",
	CantHeat = "Only a Ready meal can be heated",
	Spoiled = "Heating will not save spoiled food",
	AlreadyWarm = "It is already warm",
}

function Kitchen.decisionText(decision: Decision): string
	return TEXTS[decision] or ""
end

-- fridge --------------------------------------------------------------------------------------

-- Food carried (held) or dropped (lastHolder) right next to the fridge goes in; food just taken
-- out stays out until it is carried away.
function Kitchen.shouldStoreInFridge(kind: any, held: boolean, lastHolder: any, takenOut: boolean, cfg: any): boolean
	if type(kind) ~= "string" or not cfg.Fridge.Accepts[kind] or takenOut then
		return false
	end
	return held or lastHolder ~= nil
end

-- Food taken out of the fridge may go back in only after it was this far from it (studs to the
-- fridge's box). Not sooner: in the player's hands it floats in front of them, into the fridge.
function Kitchen.carriedAway(distance: number, cfg: any): boolean
	return distance > cfg.UseRange
end

function Kitchen.freeSlot<T>(slots: { [number]: T }, count: number): number?
	for slot = 1, count do
		if slots[slot] == nil then
			return slot
		end
	end
	return nil
end

-- slot comes from the client: anything but a whole number in 1..count is ignored.
function Kitchen.takeSlot<T>(slots: { [number]: T }, slot: any, count: number): T?
	if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > count then
		return nil
	end
	local item = slots[slot]
	slots[slot] = nil
	return item
end

return Kitchen
