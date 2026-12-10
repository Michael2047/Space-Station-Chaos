--!strict
-- Medicine and food on the server. F with a consumable selected in the inventory
-- (Remotes.InventoryEvent "Use") uses it up: healing, tablets (halve body radiation), adrenaline (removes Tired, +10 % speed for
-- 60 s), banana (leaves a peel). A banana peel lying on the floor trips whoever steps on it: the
-- server decides, the player's client plays the fall (Remotes.EffectEvent "Trip").
-- Food from the kitchenette: warm food heals more; spoiled food heals nothing and KitchenServer
-- makes a gas cloud or a puddle (kitchen.spoiledEaten).
-- Rules and numbers: Shared.Consumables, Shared.Kitchen, Config.Consumables and Config.Kitchen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Consumables = require(ReplicatedStorage.Shared.Consumables)
local ItemServer = require(script.Parent.ItemServer)
local Kitchen = require(ReplicatedStorage.Shared.Kitchen)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local TRIP_CHECK = 0.1 -- seconds between peel checks

export type SprintApi = { endTired: (Player) -> (), boost: (Player, number, string?) -> () }
export type RadiationApi = { body: (Player) -> number?, setBody: (Player, number) -> () }
export type KitchenApi = { spoiledEaten: (Player, Vector3) -> () }
export type InventoryApi = { selected: (Player) -> BasePart?, consume: (Player, BasePart) -> () }

local ConsumableServer = {}

-- HP that using `item` restores: its Heal / HealFraction, times 2 for warm food, 0 when spoiled.
function ConsumableServer.healFor(def: any, item: Instance, maxHealth: number): number
	local spoiled = item:GetAttribute("Spoiled") == true
	local warm = item:GetAttribute("Warm") == true
	return Consumables.healAmount(def, maxHealth) * Kitchen.healMultiplier(spoiled, warm, Config.Kitchen)
end

function ConsumableServer.start(
	items: ItemServer.Api,
	sprint: SprintApi,
	radiation: RadiationApi,
	kitchen: KitchenApi?,
	inventory: InventoryApi
)
	local cfg = Config.Consumables
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local inventoryRemote = ReplicatedStorage.Remotes.InventoryEvent :: RemoteEvent
	local effects = ReplicatedStorage.Remotes.EffectEvent :: RemoteEvent

	-- F with medicine or food selected in the inventory: use it up (also when it does nothing,
	-- e.g. a bandage at full health)
	RemoteGuard.connect(inventoryRemote, function(player: Player, action: any)
		if action ~= "Use" then
			return
		end
		local item = inventory.selected(player)
		local kind = item and item:GetAttribute("ItemKind")
		local def = Consumables.find(kind, cfg)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local body = character and character:FindFirstChild("HumanoidRootPart")
		if item == nil or def == nil or humanoid == nil or not Reach.isAlive(character) or body == nil or not body:IsA("BasePart") then
			return
		end

		local spoiled = item:GetAttribute("Spoiled") == true
		local heal = ConsumableServer.healFor(def, item, humanoid.MaxHealth)
		if heal > 0 then
			humanoid.Health = Consumables.healedHealth(humanoid.Health, humanoid.MaxHealth, heal)
		end
		if def.RadiationFactor then
			local body = radiation.body(player)
			if body then
				radiation.setBody(player, Consumables.radiationAfter(body, def))
			end
		end
		if def.RemovesTired then
			sprint.endTired(player)
		end
		if def.SpeedBoost then
			sprint.boost(player, def.BoostSeconds, kind)
		end

		local where = body.Position
		if def.Action == "Drink" then
			SoundServer.play(body, "Drink")
		end
		inventory.consume(player, item)
		if def.LeavesPeel then
			-- the peel is thrown down in front of the player
			items.spawn(ItemServer.makePeel(body.CFrame * CFrame.new(0, -1, -2)))
		end
		if spoiled and kitchen then
			kitchen.spoiledEaten(player, where)
		end
	end)

	-- banana peels lying on the floor trip whoever steps on them (they stay there)
	local lastTrip: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player: Player)
		lastTrip[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TRIP_CHECK)
			local peels = {}
			for _, item in items.list() do
				if item:GetAttribute("ItemKind") == "BananaPeel" and items.holderOf(item) == nil and item:GetAttribute("InContainer") ~= true then
					table.insert(peels, item)
				end
			end
			if #peels > 0 then
				local now = os.clock()
				for _, player in Players:GetPlayers() do
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					if root and root:IsA("BasePart") and Reach.isAlive(character) and Consumables.canTrip(lastTrip[player], now, cfg) then
						for _, peel in peels do
							if Consumables.stepsOnPeel(peel.Position, root.Position, cfg) then
								lastTrip[player] = now
								effects:FireClient(player, "Trip", cfg.Peel.TripSeconds, cfg.Peel.SlideSpeed)
								SoundServer.playTrip(root)
								notice:FireAllClients(player.DisplayName .. " slipped on a banana peel!")
								break
							end
						end
					end
				end
			end
		end
	end)
end

return ConsumableServer
