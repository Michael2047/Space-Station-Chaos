--!strict
-- Inventory rules: the slots (Config.Inventory.Slots), picking up, selecting, dropping and what the
-- selected item does. Pure logic, no services; the server keeps one state per player and decides,
-- the client only draws the slots (player attributes InvSlot1.., InvKind1.., InvSelected) and asks.

export type State<T> = { Size: number, Slots: { [number]: T }, Selected: number? }
export type PickupDecision = "Ok" | "NotPickable" | "Taken" | "TooFar" | "Full"
export type Use = "Consume" | "Spray" | "Mop"

local Inventory = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function isSlot(value: any, size: number): boolean
	return isFinite(value) and value % 1 == 0 and value >= 1 and value <= size
end

-- Does this item kind go into the inventory? (Config.Items.Kinds[kind].Inventory)
function Inventory.isPickable(kind: any, kinds: { [string]: any }): boolean
	local kindCfg = type(kind) == "string" and kinds[kind]
	return kindCfg ~= nil and kindCfg ~= false and kindCfg.Inventory == true
end

function Inventory.newState<T>(size: number): State<T>
	return { Size = size, Slots = {}, Selected = nil }
end

function Inventory.count<T>(state: State<T>): number
	local n = 0
	for _ in state.Slots do
		n += 1
	end
	return n
end

-- The first empty slot, or nil when all are full.
function Inventory.freeSlot<T>(state: State<T>): number?
	for i = 1, state.Size do
		if state.Slots[i] == nil then
			return i
		end
	end
	return nil
end

function Inventory.indexOf<T>(state: State<T>, item: T): number?
	for i, other in state.Slots do
		if other == item then
			return i
		end
	end
	return nil
end

-- Puts the item into the first empty slot. Returns that slot, or nil (full, nil, already inside).
function Inventory.add<T>(state: State<T>, item: T?): number?
	if item == nil or Inventory.indexOf(state, item :: T) ~= nil then
		return nil
	end
	local slot = Inventory.freeSlot(state)
	if slot then
		state.Slots[slot] = item :: T
	end
	return slot
end

-- Takes the item out of a slot (the selection stays on that slot). nil for an empty or broken slot.
function Inventory.remove<T>(state: State<T>, slot: any): T?
	if not isSlot(slot, state.Size) then
		return nil
	end
	local item = state.Slots[slot]
	state.Slots[slot] = nil
	return item
end

-- Takes the item out wherever it is; returns the slot it was in.
function Inventory.removeItem<T>(state: State<T>, item: T): number?
	local slot = Inventory.indexOf(state, item)
	if slot then
		state.Slots[slot] = nil
	end
	return slot
end

-- Empties everything (and the selection); returns the items that were inside.
function Inventory.clear<T>(state: State<T>): { T }
	local out = {}
	for _, item in state.Slots do
		table.insert(out, item)
	end
	table.clear(state.Slots)
	state.Selected = nil
	return out
end

-- A number key: picks that slot (an empty one too); the selected slot again puts the item away
-- (nothing selected). nil deselects; broken numbers change nothing. Returns the selection.
function Inventory.select<T>(state: State<T>, slot: any): number?
	if slot == nil then
		state.Selected = nil
	elseif isSlot(slot, state.Size) then
		state.Selected = if state.Selected == slot then nil else slot
	end
	return state.Selected
end

function Inventory.selectedItem<T>(state: State<T>): T?
	local slot = state.Selected
	return if slot then state.Slots[slot] else nil
end

-- The server's check on E. holderId: who carries the item with the mouse (nil = nobody; the
-- player themself may put what they carry away); distance: studs (nil = no character).
function Inventory.canPickUp(
	kind: any,
	kinds: { [string]: any },
	holderId: number?,
	playerId: number,
	distance: any,
	full: boolean,
	cfg: any
): PickupDecision
	if not Inventory.isPickable(kind, kinds) then
		return "NotPickable"
	elseif holderId ~= nil and holderId ~= playerId then
		return "Taken"
	elseif not isFinite(distance) or distance > cfg.PickupRange then
		return "TooFar"
	elseif full then
		return "Full"
	end
	return "Ok"
end

local KEY_SLOTS: { [EnumItem]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.KeypadOne] = 1,
	[Enum.KeyCode.KeypadTwo] = 2,
	[Enum.KeyCode.KeypadThree] = 3,
	[Enum.KeyCode.KeypadFour] = 4,
	[Enum.KeyCode.KeypadFive] = 5,
	[Enum.KeyCode.KeypadSix] = 6,
}
Inventory.SLOT_KEYS = KEY_SLOTS

-- The slot a number key selects (1-6 and the keypad), nil for any other key.
function Inventory.slotForKey(keyCode: EnumItem?): number?
	if keyCode == nil then
		return nil
	end
	return KEY_SLOTS[keyCode]
end

-- What the selected item does: "Consume" (food, medicine: F), "Spray" (extinguisher: right
-- mouse button), "Mop" (hold the right mouse button on a puddle), nil (e.g. the defibrillator,
-- used with E on a body). consumables: Config.Consumables.
function Inventory.useOf(kind: any, consumables: any): Use?
	if type(kind) ~= "string" then
		return nil
	elseif consumables.Items[kind] ~= nil then
		return "Consume"
	elseif kind == "FireExtinguisher" then
		return "Spray"
	elseif kind == "Mop" then
		return "Mop"
	end
	return nil
end

-- The line over the slots for the selected item: its name and the keys that work with it.
function Inventory.hintText(kind: any, label: string?, consumables: any): string
	if type(kind) ~= "string" or label == nil then
		return ""
	end
	local use = Inventory.useOf(kind, consumables)
	local action = if use == "Consume"
		then "[F] " .. string.lower(consumables.Items[kind].Action or "use")
		elseif use == "Spray" then "[RMB] spray"
		elseif use == "Mop" then "[RMB] mop a puddle"
		elseif kind == "Defibrillator" then "[E] on a body"
		else nil
	return if action then label .. "   " .. action .. "   [Q] drop" else label .. "   [Q] drop"
end

-- Where a dropped item lands: DropDistance in front of the player (flat, whatever the camera's
-- pitch), never behind a wall. hitPosition: where a ray from origin that way hit something.
function Inventory.dropPosition(origin: Vector3, facing: Vector3, hitPosition: Vector3?, cfg: any): Vector3
	local flat = Vector3.new(facing.X, 0, facing.Z)
	if flat.Magnitude < 1e-6 then
		return origin
	end
	local reach = cfg.DropDistance
	if hitPosition then
		reach = math.min(reach, math.max(0, (hitPosition - origin).Magnitude - cfg.WallPadding))
	end
	return origin + flat.Unit * reach
end

-- The player attributes the slots are published in.
function Inventory.slotAttribute(slot: number): string
	return "InvSlot" .. slot
end

function Inventory.kindAttribute(slot: number): string
	return "InvKind" .. slot
end

Inventory.SELECTED_ATTRIBUTE = "InvSelected"

return Inventory
