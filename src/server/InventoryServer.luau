--!strict
-- The inventory on the server: Config.Inventory.Slots slots per player for items marked Inventory
-- in Config.Items.Kinds (food, medicine, tools).
--   E on such an item ("PickupPrompt", ItemServer.addPickupPrompt) picks it up: the item leaves
--     the world (ItemServer stash: kept, not destroyed; food keeps spoiling).
--   Keys 1-6 (Remotes.InventoryEvent "Select", slot) select a slot; the same key again puts the
--     item away. A copy of the selected item (look only) is welded to the right hand, so everyone
--     sees what you hold.
--   Q ("Drop") puts the selected item back into the world in front of the player. It counts as
--     dropped by them (LastHolder), so it still goes into their locker or the fridge.
--   Dying (DeathServer) or leaving drops everything; a new round empties every inventory.
-- Using the selected item lives with each item's system: ConsumableServer (F), ExtinguisherServer
-- and PuddleServer (right mouse button), DeathServer (the defibrillator). They ask `selected`.
-- The client draws the slots from player attributes (Shared.Inventory.slotAttribute...).
-- Rules: Shared.Inventory. Never trust the client: every request is checked here.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local Inventory = require(ReplicatedStorage.Shared.Inventory)
local ItemServer = require(script.Parent.ItemServer)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

local DROP_SPREAD = 1.5 -- studs: items dropped together (death) lie in a ring this wide

export type DayApi = { dayStarted: RBXScriptSignal }

export type Api = {
	selected: (Player) -> BasePart?, -- the item in the selected slot (out of the world)
	visualOf: (Player) -> Model?, -- the look-only copy in the player's hand
	consume: (Player, BasePart) -> (), -- used up: out of the inventory and destroyed
	takeSelected: (Player) -> BasePart?, -- out of the inventory, still stashed (e.g. into the microwave)
	add: (Player, BasePart) -> boolean, -- a stashed item (locker, fridge) into a free slot
	dropAll: (Player) -> (), -- everything onto the floor around the player
	refresh: (Player) -> (), -- the selected item changed its look (a mop got contaminated)
}

local InventoryServer = {}

-- The part a held item is welded to: the right hand (R15) or the right arm (R6).
function InventoryServer.handOf(character: Instance?): BasePart?
	if character == nil then
		return nil
	end
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	return if hand and hand:IsA("BasePart") then hand else nil
end

-- How the item sits in the hand (offset from the hand): long tools (HoldUpright: extinguisher,
-- mop) stand upright, their length (X) pointing up; small things lie in the hand.
function InventoryServer.gripOffset(kind: any, kinds: { [string]: any }): CFrame
	local kindCfg = type(kind) == "string" and kinds[kind]
	if kindCfg and kindCfg.HoldUpright then
		return CFrame.new(0, 0.6, -0.5) * CFrame.Angles(0, 0, math.pi / 2)
	end
	return CFrame.new(0, -0.3, -0.5)
end

local STRIP_CLASSES = { "ProximityPrompt", "AlignPosition", "AlignOrientation" }
local STRIP_NAMES = { ContainerWeld = true, CarryAttachment = true }

-- A copy of the item that only looks like it: no item attributes (nothing treats it as an item),
-- no prompts, no collisions, weightless. The extinguisher's spray comes along, switched off.
function InventoryServer.makeHandVisual(root: BasePart): Model
	local model = root.Parent
	local source: Instance = if model and model:IsA("Model") and model.PrimaryPart == root then model else root
	local copy = source:Clone()
	local visual: Model
	if copy:IsA("Model") then
		visual = copy
	else
		visual = Instance.new("Model")
		copy.Parent = visual
		visual.PrimaryPart = copy :: BasePart
	end
	visual.Name = "HeldItem"
	local all = visual:GetDescendants()
	table.insert(all, visual)
	for _, d in all do
		for name in d:GetAttributes() do
			d:SetAttribute(name, nil)
		end
		local strip = STRIP_NAMES[d.Name] == true
		for _, class in STRIP_CLASSES do
			if d:IsA(class) then
				strip = true
			end
		end
		if strip and d ~= visual then
			d.Parent = nil
		elseif d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
		elseif d:IsA("ParticleEmitter") and d.Name == "Spray" then
			d.Enabled = false
		end
	end
	return visual
end

-- Welds the copy to the character's hand and puts it inside the character (it goes away with the
-- character). false (copy untouched) without a hand.
function InventoryServer.attach(character: Model, visual: Model, kind: any): boolean
	local hand = InventoryServer.handOf(character)
	local root = visual.PrimaryPart
	if hand == nil or root == nil then
		return false
	end
	local grip = InventoryServer.gripOffset(kind, Config.Items.Kinds)
	visual:PivotTo(hand.CFrame * grip)
	local weld = Instance.new("Weld")
	weld.Name = "HandWeld"
	weld.Part0 = hand
	weld.Part1 = root
	weld.C0 = grip
	weld.Parent = root
	visual.Parent = character
	return true
end

local function assemblyParts(root: BasePart): { BasePart }
	local model = root.Parent
	if model and model:IsA("Model") and model.PrimaryPart == root then
		local parts = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
			end
		end
		return parts
	end
	return { root }
end

-- An item picked up off the wall mount (or anchored as a round's start item) is free again: it
-- falls when dropped and the mount counts as empty.
function InventoryServer.freeForWorld(root: BasePart)
	for _, part in assemblyParts(root) do
		part.Anchored = false
	end
	for _, name in { "OnMount", "AwayFromMount", "Holder", "Spraying", "OnRack" } do
		root:SetAttribute(name, nil)
	end
end

-- The selected item, unless another system destroyed it meanwhile: then its slot is cleared
-- (the slot stays selected) and nil comes back.
function InventoryServer.liveSelected(state: Inventory.State<BasePart>): BasePart?
	local item = Inventory.selectedItem(state)
	if item and item.Parent == nil then
		Inventory.remove(state, state.Selected)
		return nil
	end
	return item
end

-- Publishes the slots for the client to draw: every slot's name and kind, and the selection.
function InventoryServer.publish(target: Instance, state: Inventory.State<BasePart>)
	for slot = 1, state.Size do
		local item = state.Slots[slot]
		target:SetAttribute(Inventory.slotAttribute(slot), if item then Carry.itemLabel(item, Config) else nil)
		local kind = item and item:GetAttribute("ItemKind")
		target:SetAttribute(Inventory.kindAttribute(slot), if type(kind) == "string" then kind else nil)
	end
	target:SetAttribute(Inventory.SELECTED_ATTRIBUTE, state.Selected)
end

local function rootPartOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

function InventoryServer.start(items: ItemServer.Api, day: DayApi): Api
	local cfg = Config.Inventory
	local kinds = Config.Items.Kinds
	local remote = ReplicatedStorage.Remotes.InventoryEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	local states: { [Player]: Inventory.State<BasePart> } = {}
	local visuals: { [Player]: Model } = {}
	local lastPosition: { [Player]: Vector3 } = {} -- where a leaving player's items fall

	local function stateOf(player: Player): Inventory.State<BasePart>
		local state = states[player]
		if state == nil then
			state = Inventory.newState(cfg.Slots)
			states[player] = state
		end
		return state
	end

	local function refreshVisual(player: Player)
		local old = visuals[player]
		if old then
			old:Destroy()
			visuals[player] = nil
		end
		local item = Inventory.selectedItem(stateOf(player))
		local character = player.Character
		if item == nil or item.Parent == nil or character == nil or not Reach.isAlive(character) then
			return
		end
		local visual = InventoryServer.makeHandVisual(item)
		if InventoryServer.attach(character, visual, item:GetAttribute("ItemKind")) then
			visuals[player] = visual
		else
			visual:Destroy()
		end
	end

	local function changed(player: Player)
		InventoryServer.publish(player, stateOf(player))
		refreshVisual(player)
	end

	local function pickUp(player: Player, root: BasePart)
		if not items.owns(root) then
			return
		end
		local state = stateOf(player)
		local holder = items.holderOf(root)
		local decision = Inventory.canPickUp(
			root:GetAttribute("ItemKind"),
			kinds,
			holder and holder.UserId,
			player.UserId,
			Reach.getDistance(player.Character, root.Position),
			Inventory.freeSlot(state) == nil,
			cfg
		)
		if decision == "Full" then
			notice:FireClient(player, "Your inventory is full (select an item and press Q to drop it)")
			return
		elseif decision == "Taken" then
			notice:FireClient(player, "Someone is holding that")
			return
		elseif decision ~= "Ok" then
			return
		end
		if not items.stash(root) then
			return
		end
		InventoryServer.freeForWorld(root)
		Inventory.add(state, root)
		changed(player)
	end

	-- puts an item (stashed) back into the world, lying at `position`, dropped by `player`
	local function putDown(player: Player, root: BasePart, position: Vector3)
		items.place(root, CFrame.new(position))
		root:SetAttribute("LastHolder", player.UserId) -- their locker / the fridge may take it
		for _, part in assemblyParts(root) do
			part.AssemblyLinearVelocity = Vector3.zero
		end
	end

	local function drop(player: Player)
		local state = stateOf(player)
		local before = Inventory.count(state)
		local item = InventoryServer.liveSelected(state)
		local rootPart = rootPartOf(player)
		if item == nil or rootPart == nil or not Reach.isAlive(player.Character) then
			if Inventory.count(state) ~= before then
				changed(player) -- a destroyed item was cleared from the slot
			end
			return
		end
		local facing = rootPart.CFrame.LookVector
		local flat = Vector3.new(facing.X, 0, facing.Z)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { player.Character :: Instance }
		local hit = if flat.Magnitude > 1e-6
			then workspace:Raycast(rootPart.Position, flat.Unit * cfg.DropDistance, params)
			else nil
		local position = Inventory.dropPosition(rootPart.Position, facing, hit and hit.Position, cfg)
		Inventory.remove(state, state.Selected)
		putDown(player, item, position)
		changed(player)
	end

	local function dropAll(player: Player)
		local state = states[player]
		if state == nil or Inventory.count(state) == 0 then
			return
		end
		local rootPart = rootPartOf(player)
		local center = if rootPart then rootPart.Position else lastPosition[player]
		local dropped = Inventory.clear(state)
		for index, item in dropped do
			if item.Parent == nil then
				continue
			end
			if center then
				local angle = (index / #dropped) * math.pi * 2
				putDown(player, item, center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * DROP_SPREAD)
			else
				items.destroyItem(item) -- nowhere to put it (never had a character)
			end
		end
		if player.Parent then
			changed(player)
		end
	end

	-- E on an inventory item
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local root = prompt.Parent
		if prompt.Name == "PickupPrompt" and root and root:IsA("BasePart") then
			pickUp(player, root)
		end
	end)

	-- keys 1-6 and Q (the client only asks)
	RemoteGuard.connect(remote, function(player: Player, action: any, slot: any)
		if action == "Select" then
			if not Reach.isAlive(player.Character) then
				return
			end
			local state = stateOf(player)
			local before = state.Selected
			Inventory.select(state, slot)
			if state.Selected ~= before then
				changed(player)
			end
		elseif action == "Drop" then
			drop(player)
		end
	end)

	local function watch(player: Player)
		stateOf(player)
		InventoryServer.publish(player, stateOf(player))
		player.CharacterAdded:Connect(function()
			task.defer(refreshVisual, player) -- a new body: the selected item back in its hand
		end)
		player.CharacterRemoving:Connect(function()
			dropAll(player) -- e.g. a reset without dying: nothing is lost
			visuals[player] = nil
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		dropAll(player)
		states[player] = nil
		visuals[player] = nil
		lastPosition[player] = nil
	end)

	-- a new round: every inventory is emptied (like the loose items)
	day.dayStarted:Connect(function(newDay: number)
		if newDay ~= 1 then
			return
		end
		for player, state in states do
			for _, item in Inventory.clear(state) do
				if item.Parent then
					items.destroyItem(item)
				end
			end
			changed(player)
		end
	end)

	-- names change (extinguisher charge, mop wipes, how fresh food is): republish now and then,
	-- also the Pick up prompts of the items lying in the world
	task.spawn(function()
		while true do
			task.wait(cfg.RefreshSeconds)
			for player, state in states do
				local rootPart = rootPartOf(player)
				if rootPart then
					lastPosition[player] = rootPart.Position
				end
				-- an item destroyed by another system while in a slot: gone from the slot too
				for slot, item in state.Slots do
					if item.Parent == nil then
						state.Slots[slot] = nil
					end
				end
				InventoryServer.publish(player, state)
			end
			for _, root in items.list() do
				local prompt = root:FindFirstChild("PickupPrompt")
				if prompt and prompt:IsA("ProximityPrompt") then
					prompt.ObjectText = Carry.itemLabel(root, Config)
				end
			end
		end
	end)

	return {
		selected = function(player: Player): BasePart?
			local item = Inventory.selectedItem(stateOf(player))
			return if item and item.Parent then item else nil
		end,
		visualOf = function(player: Player): Model?
			return visuals[player]
		end,
		consume = function(player: Player, root: BasePart)
			Inventory.removeItem(stateOf(player), root)
			items.destroyItem(root)
			changed(player)
		end,
		takeSelected = function(player: Player): BasePart?
			local state = stateOf(player)
			local item = Inventory.selectedItem(state)
			if item then
				Inventory.remove(state, state.Selected)
				changed(player)
			end
			return item
		end,
		add = function(player: Player, root: BasePart): boolean
			local state = stateOf(player)
			if Inventory.freeSlot(state) == nil or not Inventory.isPickable(root:GetAttribute("ItemKind"), kinds) then
				return false
			end
			if not items.stash(root) then -- already stashed (a locker, the fridge): stays stashed
				return false
			end
			InventoryServer.freeForWorld(root)
			Inventory.add(state, root)
			changed(player)
			return true
		end,
		dropAll = dropAll,
		refresh = refreshVisual,
	}
end

return InventoryServer
