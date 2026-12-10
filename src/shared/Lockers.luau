--!strict
-- Rules for the personal lockers in the living quarters. Pure logic, no services: owners are
-- UserIds, items are whatever the server stores (item instances). Numbers: Config.Lockers.
-- Every player gets the lowest free locker; only its owner stores and takes items.

export type State<T> = {
	Count: number,
	SlotCount: number,
	Owners: { [number]: number }, -- locker index -> owner UserId
	Slots: { [number]: { [number]: T } }, -- locker index -> slot -> item
}

local Lockers = {}

local function isIndex(value: any, max: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= 1 and value <= max
end

function Lockers.newState<T>(count: number, slotCount: number): State<T>
	local slots = {}
	for i = 1, count do
		slots[i] = {}
	end
	return { Count = count, SlotCount = slotCount, Owners = {}, Slots = slots }
end

function Lockers.lockerOf<T>(state: State<T>, userId: number): number?
	for index, owner in state.Owners do
		if owner == userId then
			return index
		end
	end
	return nil
end

function Lockers.ownerOf<T>(state: State<T>, index: any): number?
	if not isIndex(index, state.Count) then
		return nil
	end
	return state.Owners[index]
end

-- The player's locker: the one they have, or the lowest free one (nil when all are taken).
function Lockers.assign<T>(state: State<T>, userId: number): number?
	local existing = Lockers.lockerOf(state, userId)
	if existing then
		return existing
	end
	for index = 1, state.Count do
		if state.Owners[index] == nil then
			state.Owners[index] = userId
			return index
		end
	end
	return nil
end

-- Frees the player's locker; returns its index and the items that were in it (slot order),
-- which the server drops out in front of it. The locker is left empty.
function Lockers.unassign<T>(state: State<T>, userId: number): (number?, { T })
	local index = Lockers.lockerOf(state, userId)
	if index == nil then
		return nil, {}
	end
	state.Owners[index] = nil
	local items = {}
	for slot = 1, state.SlotCount do
		local item = state.Slots[index][slot]
		if item ~= nil then
			table.insert(items, item)
		end
	end
	state.Slots[index] = {}
	return index, items
end

function Lockers.isFull<T>(state: State<T>, index: number): boolean
	local slots = state.Slots[index]
	if slots == nil then
		return true
	end
	for slot = 1, state.SlotCount do
		if slots[slot] == nil then
			return false
		end
	end
	return true
end

-- Puts the item in the first free slot; returns the slot, or nil (full, bad locker, no item).
function Lockers.store<T>(state: State<T>, index: number, item: T?): number?
	local slots = state.Slots[index]
	if slots == nil or item == nil then
		return nil
	end
	for slot = 1, state.SlotCount do
		if slots[slot] == nil then
			slots[slot] = item
			return slot
		end
	end
	return nil
end

-- Takes the item out of a slot (nil for an empty or bad slot).
function Lockers.take<T>(state: State<T>, index: any, slot: any): T?
	if not isIndex(index, state.Count) or not isIndex(slot, state.SlotCount) then
		return nil
	end
	local item = state.Slots[index][slot]
	state.Slots[index][slot] = nil
	return item
end

-- A copy of the locker's slots (slot -> item).
function Lockers.slotsOf<T>(state: State<T>, index: number): { [number]: T }
	local copy = {}
	for slot, item in state.Slots[index] or {} do
		copy[slot] = item
	end
	return copy
end

-- New round: every locker emptied (owners stay). Returns the items to destroy.
function Lockers.clearAll<T>(state: State<T>): { T }
	local items = {}
	for index = 1, state.Count do
		for _, item in state.Slots[index] do
			table.insert(items, item)
		end
		state.Slots[index] = {}
	end
	return items
end

-- Anything you can carry fits, except containers and heavy items (sealed waste boxes).
function Lockers.canStoreKind(kind: any, kinds: { [string]: any }): boolean
	local kindCfg = type(kind) == "string" and kinds[kind]
	return kindCfg ~= nil and kindCfg ~= false and kindCfg.Capacity == nil and kindCfg.Heavy ~= true
end

-- Did the locker's owner bring this item? They carry it now, or nobody does and they were the
-- last to hold it (dropped it next to the locker).
function Lockers.broughtByOwner(ownerId: number?, holderId: number?, lastHolderId: number?): boolean
	if ownerId == nil then
		return false
	end
	if holderId ~= nil then
		return holderId == ownerId
	end
	return lastHolderId == ownerId
end

-- Should an item next to a locker go in? The owner brought it, it fits, and it is not one just
-- taken out (takenOut: still near the lockers since it came out; you take items out facing
-- the locker, so it must not jump straight back in).
function Lockers.shouldStore(
	ownerId: number?,
	holderId: number?,
	lastHolderId: number?,
	kind: any,
	kinds: { [string]: any },
	takenOut: boolean
): boolean
	return not takenOut and Lockers.broughtByOwner(ownerId, holderId, lastHolderId) and Lockers.canStoreKind(kind, kinds)
end

function Lockers.signText(ownerName: string?): string
	return ownerName or "" -- a free locker has no name on it
end

function Lockers.slotText(label: string?): string
	return if type(label) == "string" and label ~= "" then label else "Empty"
end

return Lockers
