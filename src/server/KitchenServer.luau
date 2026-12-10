--!strict
-- The kitchenette on the server: coffee machine, vending machine, microwave, fridge, food
-- spoilage and the messes spoiled food makes. Every step is checked here (reach, power, money,
-- what the player holds); clients only press prompts and ask from their windows.
--
--   Coffee machine: E pays Config.Kitchen.Coffee.Price; a cup of Coffee appears next to it after
--     BrewSeconds (drinking it: +15 % speed, ConsumableServer / SprintServer).
--   Vending machine: E opens the snack window (KitchenEvent "OpenVending"); the client asks
--     ("BuySnack", id), the snack drops out in front of the machine.
--   Microwave: E with a Ready meal selected in the inventory (or carried) heats it for HeatSeconds;
--     it comes back Warm, on the counter next to the microwave (warm food heals WarmMultiplier times more).
--   Fridge: food carried or dropped (Q) right next to it goes in (Fridge.Slots, shared by the team);
--     E opens the window (KitchenEvent "OpenFridge", labels), ("TakeFood", slot) puts it in your
--     inventory (in your hands when the inventory is full).
--   Spoilage: perishable food (attribute FreshLeft, tag "Perishable") spoils after
--     Spoil.FreshSeconds, SpoilSlowdown times slower in the fridge; time stops while the day changes.
--   Spoiled food (ConsumableServer calls spoiledEaten): a gas cloud that hurts everyone near it for
--     a while, or a puddle that hurts whoever stands in it until someone cleans it up (hold E).
-- The machines and the microwave need power (FacilityState.Blackout). A new round empties the
-- fridge and removes the messes. Rules and numbers: Shared.Kitchen and Config.Kitchen.
--
-- Map parts it uses (built in Studio): Rooms.Galley.Props.Fridge, Microwave, CoffeeMachine,
-- VendingMachine (a part or a model; its -Z face is the front)
-- Remote KitchenEvent: client -> server ("BuySnack", id), ("TakeFood", slot);
--   server -> client ("OpenVending"), ("OpenFridge", labels), ("Close")

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local ItemServer = require(script.Parent.ItemServer)
local Kitchen = require(ReplicatedStorage.Shared.Kitchen)
local LockerServer = require(script.Parent.LockerServer)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local SPOIL_TICK = 1 -- seconds between spoilage steps
local FRIDGE_CHECK = 0.2 -- seconds between checks for food brought to the fridge
local HAZARD_TICK = 0.25 -- seconds between gas / puddle damage
local PUDDLE_COLOR = Color3.fromRGB(105, 70, 30)
local GAS_COLOR = Color3.fromRGB(150, 190, 60)

export type DayApi = { dayStarted: RBXScriptSignal, isRunning: () -> boolean }
export type EconomyApi = { money: () -> number, spend: (number) -> boolean }
export type Api = { spoiledEaten: (Player, Vector3) -> () }

local KitchenServer = {}

local MACHINES = { "Fridge", "Microwave", "CoffeeMachine", "VendingMachine" }

-- The machines in the kitchenette's Props folder by name (a model counts by its PrimaryPart);
-- missing ones are left out.
function KitchenServer.findMachines(props: Instance?): { [string]: BasePart }
	local found = {}
	if props == nil then
		return found
	end
	for _, name in MACHINES do
		local child = props:FindFirstChild(name)
		if child and child:IsA("BasePart") then
			found[name] = child
		elseif child and child:IsA("Model") and child.PrimaryPart then
			found[name] = child.PrimaryPart
		end
	end
	return found
end

-- Next to a machine on the surface it stands on: side -1 = its -X side, 1 = its +X side.
function KitchenServer.besideCFrame(machine: BasePart, side: number): CFrame
	local x = side * (machine.Size.X / 2 + 0.8)
	local y = -machine.Size.Y / 2 + 0.6
	return machine.CFrame * CFrame.new(x, y, 0)
end

-- On the floor in front of a machine's -Z face (where the vending machine drops its snacks).
function KitchenServer.frontCFrame(machine: BasePart): CFrame
	return machine.CFrame * CFrame.new(0, -machine.Size.Y / 2 + 1, -(machine.Size.Z / 2 + 1))
end

-- A green cloud of stink (looks only; KitchenServer does the damage).
function KitchenServer.makeGas(position: Vector3): Part
	local gas = Instance.new("Part")
	gas.Name = "GasCloud"
	gas.Size = Vector3.new(1, 1, 1)
	gas.Transparency = 1
	gas.Anchored = true
	gas.CanCollide = false
	gas.CanQuery = false
	gas.CanTouch = false
	gas.Position = position
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(GAS_COLOR)
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(2, 3)
	smoke.Speed = NumberRange.new(1, 3)
	smoke.SpreadAngle = Vector2.new(180, 180)
	smoke.Rate = 25
	smoke.Parent = gas
	return gas
end

-- A brown puddle lying on the floor at `position` (its top); hold E to clean it up.
function KitchenServer.makePuddle(position: Vector3): Part
	local cfg = Config.Kitchen.Puddle
	local puddle = Instance.new("Part")
	puddle.Name = "Puddle"
	puddle.Shape = Enum.PartType.Cylinder
	puddle.Size = Vector3.new(0.1, cfg.Radius * 2, cfg.Radius * 2)
	-- a cylinder's axis is its X: turn it to point up so it lies flat
	puddle.CFrame = CFrame.new(position + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	puddle.Color = PUDDLE_COLOR
	puddle.Material = Enum.Material.SmoothPlastic
	puddle.Reflectance = 0.1
	puddle.Anchored = true
	puddle.CanCollide = false
	puddle.CanTouch = false
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Puddle"
	prompt.ActionText = "Clean up"
	prompt.HoldDuration = cfg.CleanSeconds
	prompt.MaxActivationDistance = Config.Kitchen.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = puddle
	return puddle
end

-- A prompt's range counts from the part's center, the server's reach check from its surface:
-- add half the machine's depth (its smaller side) so standing UseRange in front of it works.
function KitchenServer.promptRange(machine: BasePart): number
	return Config.Kitchen.UseRange + math.min(machine.Size.X, machine.Size.Z) / 2
end

local function addPrompt(machine: BasePart, objectText: string, actionText: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "KitchenPrompt"
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.MaxActivationDistance = KitchenServer.promptRange(machine)
	prompt.RequiresLineOfSight = false
	prompt.Parent = machine
	return prompt
end

export type InventoryApi = {
	selected: (Player) -> BasePart?,
	takeSelected: (Player) -> BasePart?,
	add: (Player, BasePart) -> boolean,
}

function KitchenServer.start(day: DayApi, items: ItemServer.Api, economy: EconomyApi, inventory: InventoryApi): Api
	local cfg = Config.Kitchen
	local remote = ReplicatedStorage.Remotes.KitchenEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local facility = ReplicatedStorage.FacilityState
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local room = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("Galley")
	local machines = KitchenServer.findMachines(room and room:FindFirstChild("Props"))
	for _, name in MACHINES do
		if machines[name] == nil then
			warn("[Kitchen] no " .. name .. " in Galley.Props, it does nothing")
		end
	end
	local messes = Instance.new("Folder")
	messes.Name = "Messes"
	messes.Parent = base or workspace

	-- a new round bumps this: timers started before it do nothing
	local round = 0
	local function isBlackout(): boolean
		return facility:GetAttribute("Blackout") == true
	end
	-- a living character within UseRange of the machine's box (measured to its surface: the fridge
	-- and the vending machine are big)
	local function inReach(player: Player, machine: BasePart): boolean
		local character = player.Character
		if Reach.getDistance(character, machine.Position) == nil then
			return false -- no living character
		end
		return LockerServer.distanceToBox(machine, (character :: Model):GetPivot().Position) <= cfg.UseRange
	end
	local function refuse(player: Player, decision: Kitchen.Decision)
		notice:FireClient(player, Kitchen.decisionText(decision))
	end

	-- coffee machine ---------------------------------------------------------------------------
	local coffeeMachine = machines.CoffeeMachine
	if coffeeMachine then
		local brewing = false
		local prompt = addPrompt(coffeeMachine, string.format("Coffee machine (%d PM)", cfg.Coffee.Price), "Brew coffee")
		prompt.Triggered:Connect(function(player: Player)
			if not inReach(player, coffeeMachine) then
				return
			end
			local decision = Kitchen.canBrew(economy.money(), isBlackout(), brewing, cfg)
			if decision == "Ok" and not economy.spend(cfg.Coffee.Price) then
				decision = "NoMoney"
			end
			if decision ~= "Ok" then
				refuse(player, decision)
				return
			end
			brewing = true
			prompt.ActionText = "Brewing..."
			SoundServer.loop(coffeeMachine, "CoffeeBrew")
			local started = round
			task.delay(cfg.Coffee.BrewSeconds, function()
				brewing = false
				prompt.ActionText = "Brew coffee"
				SoundServer.stopLoop(coffeeMachine, "CoffeeBrew")
				if started == round then
					items.spawn(ItemServer.makeShopItem({ Item = "Coffee" }, KitchenServer.besideCFrame(coffeeMachine, -1)))
					if player.Parent == Players then
						notice:FireClient(player, "Your coffee is ready")
					end
				end
			end)
		end)
	end

	-- vending machine --------------------------------------------------------------------------
	local vending = machines.VendingMachine
	if vending then
		local prompt = addPrompt(vending, "Vending machine", "Buy a snack")
		prompt.Triggered:Connect(function(player: Player)
			if not inReach(player, vending) then
				return
			end
			if isBlackout() then
				refuse(player, "Blackout")
				return
			end
			remote:FireClient(player, "OpenVending")
		end)
	end

	local function buySnack(player: Player, id: any)
		if vending == nil or not inReach(player, vending) then
			remote:FireClient(player, "Close")
			return
		end
		local decision = Kitchen.canBuySnack(id, economy.money(), isBlackout(), cfg)
		local entry = Kitchen.findSnack(id, cfg)
		if decision == "Ok" and not economy.spend(entry.Price) then
			decision = "NoMoney"
		end
		if decision ~= "Ok" then
			refuse(player, decision)
			if decision == "Blackout" then
				remote:FireClient(player, "Close")
			end
			return
		end
		items.spawn(ItemServer.makeShopItem({ Item = entry.Item }, KitchenServer.frontCFrame(vending)))
		SoundServer.play(vending, "VendingBuy")
		notice:FireClient(player, entry.Name .. " dropped out")
	end

	-- microwave --------------------------------------------------------------------------------
	local microwave = machines.Microwave
	if microwave then
		local heating = false
		local prompt = addPrompt(microwave, "Microwave", "Heat")
		prompt.Triggered:Connect(function(player: Player)
			if not inReach(player, microwave) then
				return
			end
			-- the meal selected in the inventory, or else the one carried with the mouse
			local selected = inventory.selected(player)
			if selected and Kitchen.canHeat(selected:GetAttribute("ItemKind"), false, false, false, false, cfg) ~= "Ok" then
				selected = nil -- e.g. the extinguisher is selected: look at what is carried
			end
			local held = selected or items.heldBy(player)
			local kind = held and held:GetAttribute("ItemKind")
			local decision = Kitchen.canHeat(
				kind,
				held ~= nil and held:GetAttribute("Spoiled") == true,
				held ~= nil and held:GetAttribute("Warm") == true,
				isBlackout(),
				heating,
				cfg
			)
			if decision ~= "Ok" or held == nil then
				refuse(player, decision)
				return
			end
			if selected then
				inventory.takeSelected(player) -- out of the inventory (it stays stashed)
			elseif not items.stash(held) then
				return
			end
			local meal = held
			heating = true
			prompt.ActionText = "Heating..."
			SoundServer.loop(microwave, "MicrowaveRun")
			local started = round
			task.delay(cfg.Microwave.HeatSeconds, function()
				heating = false
				prompt.ActionText = "Heat"
				SoundServer.stopLoop(microwave, "MicrowaveRun")
				if started ~= round then
					meal:Destroy() -- a new round started while it was heating
					return
				end
				meal:SetAttribute("Warm", true)
				ItemServer.refreshFood(meal)
				SoundServer.play(microwave, "MicrowaveDone")
				items.place(meal, KitchenServer.besideCFrame(microwave, 1))
				if player.Parent == Players then
					notice:FireClient(player, "Your meal is warm")
				end
			end)
		end)
	end

	-- fridge -----------------------------------------------------------------------------------
	local fridge = machines.Fridge
	local fridgeSlots: { [number]: BasePart } = {}
	local inFridge: { [BasePart]: boolean } = {}
	local fridgeOpenBy: { [Player]: boolean } = {} -- players with the fridge window open (for the door sound)

	local function fridgeLabels(): { string }
		return LockerServer.slotLabels(fridgeSlots, cfg.Fridge.Slots, function(item: BasePart): string
			return Carry.itemLabel(item, Config)
		end)
	end

	if fridge then
		local prompt = addPrompt(fridge, "Fridge", "Open")
		prompt.Triggered:Connect(function(player: Player)
			if inReach(player, fridge) then
				remote:FireClient(player, "OpenFridge", fridgeLabels())
				if not fridgeOpenBy[player] then
					fridgeOpenBy[player] = true
					SoundServer.play(fridge, "FridgeOpen")
				end
			end
		end)

		-- food brought to the fridge goes in
		task.spawn(function()
			local warned: { [BasePart]: boolean } = {}
			while true do
				task.wait(FRIDGE_CHECK)
				for _, item in items.list() do
					if item.Parent == nil or item:GetAttribute("InContainer") == true then
						continue
					end
					local distance = LockerServer.distanceToBox(fridge, item.Position)
					if Kitchen.carriedAway(distance, cfg) then
						item:SetAttribute("TakenFromFridge", nil) -- carried away: it may go back in later
					end
					if distance > cfg.Fridge.StoreRange then
						warned[item] = nil
						continue
					end
					local holder = items.holderOf(item)
					local lastHolder = item:GetAttribute("LastHolder")
					if
						not Kitchen.shouldStoreInFridge(
							item:GetAttribute("ItemKind"),
							holder ~= nil,
							lastHolder,
							item:GetAttribute("TakenFromFridge") == true,
							cfg
						)
					then
						continue
					end
					local who = holder or (if type(lastHolder) == "number" then Players:GetPlayerByUserId(lastHolder) else nil)
					local slot = Kitchen.freeSlot(fridgeSlots, cfg.Fridge.Slots)
					if slot == nil then
						if not warned[item] and who then
							warned[item] = true
							notice:FireClient(who, "The fridge is full")
						end
						continue
					end
					if items.stash(item) then
						fridgeSlots[slot] = item
						inFridge[item] = true
						warned[item] = nil
						SoundServer.play(fridge, "StoreItem")
						if who then
							notice:FireClient(who, Carry.itemLabel(item, Config) .. " put in the fridge")
						end
					end
				end
			end
		end)
	end

	local function takeFood(player: Player, slot: any)
		if fridge == nil or not inReach(player, fridge) then
			remote:FireClient(player, "Close")
			return
		end
		local item = Kitchen.takeSlot(fridgeSlots, slot, cfg.Fridge.Slots)
		if item == nil then
			return
		end
		inFridge[item] = nil
		-- into the inventory when there is room, else into the hands
		if inventory.add(player, item) then
			remote:FireClient(player, "OpenFridge", fridgeLabels())
			return
		end
		if items.heldBy(player) ~= nil then
			fridgeSlots[slot] = item -- nowhere to put it: it stays in the fridge
			inFridge[item] = true
			notice:FireClient(player, "Your inventory and hands are full")
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local at = if root and root:IsA("BasePart")
			then LockerServer.handsCFrame(root.CFrame)
			else LockerServer.dropCFrame(fridge, 1)
		item:SetAttribute("TakenFromFridge", true) -- not stored again until carried away
		if items.give(player, item, at) then
			remote:FireClient(player, "Close")
		else
			fridgeSlots[slot] = item -- could not hold it: back in the fridge
			inFridge[item] = true
			remote:FireClient(player, "OpenFridge", fridgeLabels())
		end
	end

	RemoteGuard.connect(remote, function(player: Player, action: any, arg: any)
		if action == "BuySnack" then
			buySnack(player, arg)
		elseif action == "TakeFood" then
			takeFood(player, arg)
		elseif action == "ClosedFridge" then
			-- the fridge window closed on the client: the door shuts, once per opening
			if fridgeOpenBy[player] and fridge then
				SoundServer.play(fridge, "FridgeClose")
			end
			fridgeOpenBy[player] = nil
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		fridgeOpenBy[player] = nil
	end)

	-- spoilage ---------------------------------------------------------------------------------
	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(SPOIL_TICK)
			local now = os.clock()
			local dt = now - last
			last = now
			if not day.isRunning() then
				continue
			end
			for _, instance in CollectionService:GetTagged("Perishable") do
				if not instance:IsA("BasePart") or instance:GetAttribute("Spoiled") == true then
					continue
				end
				local before = Kitchen.freshPercent(instance:GetAttribute("FreshLeft"), cfg)
				local left = Kitchen.spoilStep(instance:GetAttribute("FreshLeft"), dt, inFridge[instance] == true, cfg)
				instance:SetAttribute("FreshLeft", left)
				if Kitchen.isSpoiled(left) then
					instance:SetAttribute("Spoiled", true)
					ItemServer.refreshFood(instance)
				elseif Kitchen.freshPercent(left, cfg) ~= before then
					ItemServer.refreshFood(instance) -- the prompt shows how fresh it is
				end
			end
		end
	end)

	-- spoiled food: gas or a puddle --------------------------------------------------------------
	type Gas = { Part: Part, Center: Vector3, EndsAt: number }
	local gases: { Gas } = {}
	local puddles: { [Part]: boolean } = {}

	local function floorBelow(player: Player, from: Vector3): Vector3
		local params = RaycastParams.new()
		local ignore: { Instance } = { items.folder, messes }
		for _, other in Players:GetPlayers() do
			if other.Character then
				table.insert(ignore, other.Character)
			end
		end
		params.FilterDescendantsInstances = ignore
		params.FilterType = Enum.RaycastFilterType.Exclude
		local hit = workspace:Raycast(from, Vector3.new(0, -12, 0), params)
		return if hit then hit.Position else from - Vector3.new(0, 3, 0)
	end

	local function spoiledEaten(player: Player, where: Vector3)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local at = if root and root:IsA("BasePart") then root.Position else where
		if Kitchen.pickHazard(rng:NextNumber(), cfg) == "Gas" then
			local part = KitchenServer.makeGas(at)
			part.Parent = messes
			table.insert(gases, { Part = part, Center = at, EndsAt = os.clock() + cfg.Gas.Seconds })
			notice:FireAllClients(player.DisplayName .. " ate spoiled food and let out a toxic cloud!")
		else
			local puddle = KitchenServer.makePuddle(floorBelow(player, at))
			puddle.Parent = messes
			puddles[puddle] = true
			local prompt = puddle:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
			prompt.Triggered:Connect(function(cleaner: Player)
				local distance = Reach.getDistance(cleaner.Character, puddle.Position)
				if puddles[puddle] and distance ~= nil and distance <= cfg.UseRange then
					puddles[puddle] = nil
					puddle:Destroy()
					notice:FireClient(cleaner, "Puddle cleaned up")
				end
			end)
			notice:FireAllClients(player.DisplayName .. " ate spoiled food and left a puddle! Clean it up")
		end
	end

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(HAZARD_TICK)
			local now = os.clock()
			local dt = now - last
			last = now
			for i = #gases, 1, -1 do
				if now >= gases[i].EndsAt then
					gases[i].Part:Destroy()
					table.remove(gases, i)
				end
			end
			if #gases == 0 and next(puddles) == nil then
				continue
			end
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if humanoid == nil or root == nil or not root:IsA("BasePart") or humanoid.Health <= 0 then
					continue
				end
				local hurt = 0
				for _, gas in gases do
					if Kitchen.inGas(gas.Center, root.Position, cfg) then
						hurt += Kitchen.damage(cfg.Gas.DamagePerSecond, dt)
						break -- clouds do not add up
					end
				end
				for puddle in puddles do
					if Kitchen.inPuddle(puddle.Position, root.Position, cfg) then
						hurt += Kitchen.damage(cfg.Puddle.DamagePerSecond, dt)
						break
					end
				end
				if hurt > 0 then
					humanoid:TakeDamage(hurt)
				end
			end
		end
	end)

	-- new round: empty fridge, no messes, nothing brewing or heating ---------------------------------
	day.dayStarted:Connect(function(newDay: number)
		if newDay ~= 1 then
			return
		end
		round += 1
		for slot, item in fridgeSlots do
			fridgeSlots[slot] = nil
			inFridge[item] = nil
			item:Destroy()
		end
		for _, gas in gases do
			gas.Part:Destroy()
		end
		table.clear(gases)
		for puddle in puddles do
			puddle:Destroy()
		end
		table.clear(puddles)
	end)

	return { spoiledEaten = spoiledEaten }
end

return KitchenServer
