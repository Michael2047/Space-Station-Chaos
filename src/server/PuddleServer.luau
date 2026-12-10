--!strict
-- Puddles and the mop on the server. Puddles appear at the fixed spots in Shared.PuddleSpots,
-- one at a time: a round starts with none and one timer for the whole station; when it runs out
-- (a random Config.Puddles.RespawnMin..MaxSeconds) one puddle appears at a random spot without
-- one, and the timer starts again (only while the day runs, never in the training shift).
-- Walking through a puddle trips you (Remotes.EffectEvent "Trip" and the slip sounds, like a banana
-- peel); a toxic puddle also glows and radiates around it (tagged Puddles.TOXIC_TAG, RadiationServer)
-- and hurts Config.Puddles.ToxicDamagePerSecond while you stand in it (not in a hazmat suit).
-- With the mop selected in the inventory, aim at a puddle and hold the right mouse button for
-- Config.Puddles.MopSeconds to mop it up (Remotes.InventoryEvent "MopStart" / "MopFinish" /
-- "MopCancel", the puddle): the server times it itself and checks the mop and the distance (a
-- mop only carried with the mouse does not mop). Each puddle uses up one of the mop's wipes (Uses attribute); a toxic one
-- contaminates it for good (Contaminated: glows, Shared.Waste counts it as toxic). After the last
-- wipe the mop breaks into a stick and a cloth (the cloth keeps the contamination), to be thrown
-- into a waste container. A mop lies in the toilet room at the start of every round
-- (PuddleSpots.MopStart). Rules: Shared.Puddles.
-- Leaking pipes: a map part with a LeakSpot attribute (a spot id) drips while that spot's puddle lies.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local ItemServer = require(script.Parent.ItemServer)
local PuddleSpots = require(ReplicatedStorage.Shared.PuddleSpots)
local Puddles = require(ReplicatedStorage.Shared.Puddles)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local TRIP_CHECK = 0.1 -- seconds between slip checks
local SPAWN_CHECK = 1 -- seconds between checks whether the next puddle is due
local FLOOR_GAP = 0.06 -- studs between the floor and the puddle's center (no flicker with the floor)

local LOOKS = {
	Water = { Color = Color3.fromRGB(70, 140, 220), Material = Enum.Material.Glass, Transparency = 0.35, Reflectance = 0.25 },
	Toxic = { Color = Color3.fromRGB(120, 235, 60), Material = Enum.Material.Neon, Transparency = 0.15, Reflectance = 0 },
}
local GLOW_COLOR = Color3.fromRGB(110, 255, 90)

export type DayApi = {
	dayStarted: RBXScriptSignal,
	isRunning: () -> boolean,
	completeTask: ((string, Player?) -> ())?, -- the "Mop up a puddle" day task
}

local PuddleServer = {}

PuddleServer.TOXIC_TAG = Puddles.TOXIC_TAG

-- A flat round puddle lying on the floor at the spot (the client's aim ray finds it).
-- A toxic one glows and is tagged to radiate.
function PuddleServer.makePuddle(spot: Puddles.Spot, cfg: any): Part
	local look = LOOKS[spot.Kind] or LOOKS.Water
	local puddle = Instance.new("Part")
	puddle.Name = spot.Kind .. "Puddle"
	puddle.Shape = Enum.PartType.Cylinder
	puddle.Size = Vector3.new(0.1, cfg.Size, cfg.Size)
	puddle.CFrame = CFrame.new(spot.Position + Vector3.new(0, FLOOR_GAP, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	puddle.Anchored = true
	puddle.CanCollide = false
	puddle.CanTouch = false
	puddle.CastShadow = false
	puddle.Color = look.Color
	puddle.Material = look.Material
	puddle.Transparency = look.Transparency
	puddle.Reflectance = look.Reflectance
	puddle:SetAttribute("PuddleKind", spot.Kind)
	puddle:SetAttribute("PuddleId", spot.Id)
	local kind = cfg.Kinds[spot.Kind]
	if kind and kind.Toxic then
		CollectionService:AddTag(puddle, Puddles.TOXIC_TAG)
		local glow = Instance.new("PointLight")
		glow.Name = "RadiationGlow"
		glow.Color = GLOW_COLOR
		glow.Brightness = 2
		glow.Range = Config.Radiation.SuitEmitRange
		glow.Parent = puddle
	end
	puddle.CanQuery = true
	return puddle
end

-- The puddle a part the client aims at belongs to (a puddle is one part), nil for anything else.
function PuddleServer.puddleOf(instance: any): BasePart?
	if typeof(instance) ~= "Instance" or not instance:IsA("BasePart") then
		return nil
	end
	local part = instance :: BasePart
	return if type(part:GetAttribute("PuddleId")) == "string" then part else nil
end

-- What is left of a mop after its last wipe, around where it was: a stick and a cloth (the cloth
-- of a contaminated mop is contaminated; the stick never is).
function PuddleServer.brokenParts(cframe: CFrame, contaminated: boolean): (BasePart, BasePart)
	local where = cframe.Position
	local stick = ItemServer.makeMopStick(CFrame.new(where + Vector3.new(0, 0.5, 0)))
	local cloth = ItemServer.makeMopCloth(CFrame.new(where + Vector3.new(0, 1.5, 0)), contaminated)
	return stick, cloth
end

-- Leaking pipes: map parts (built in Studio, Workspace.Ship.Decor.Pipes) with a LeakSpot
-- attribute naming the spot they hang over. Returns spot id -> that part.
function PuddleServer.findLeaks(root: Instance?): { [string]: BasePart }
	local leaks = {}
	if root == nil then
		return leaks
	end
	for _, d in root:GetDescendants() do
		local id = d:GetAttribute("LeakSpot")
		if d:IsA("BasePart") and type(id) == "string" then
			leaks[id] = d
		end
	end
	return leaks
end

local DRIP_COLORS = {
	Water = Color3.fromRGB(90, 160, 235),
	Toxic = Color3.fromRGB(166, 255, 77),
}

-- Drops falling from a leak while its spot's puddle lies there (one emitter per leak, reused).
-- height: studs from the leak down to its spot's floor; the drops live just long enough to fall
-- that far (particles pass through parts, so a longer life shows them in the room below).
function PuddleServer.setDripping(leak: BasePart?, kind: string, on: boolean, height: number?)
	if leak == nil then
		return
	end
	local drips = leak:FindFirstChild("LeakDrips")
	if drips == nil then
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "LeakDrips"
		emitter.Color = ColorSequence.new(DRIP_COLORS[kind] or DRIP_COLORS.Water)
		emitter.LightEmission = if kind == "Toxic" then 0.6 else 0.1
		emitter.Size = NumberSequence.new(0.28)
		emitter.Transparency = NumberSequence.new(0.15)
		emitter.Lifetime = NumberRange.new(0.8, 1)
		emitter.Rate = 8
		emitter.Speed = NumberRange.new(1, 2)
		emitter.SpreadAngle = Vector2.new(4, 4)
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.Acceleration = Vector3.new(0, -40, 0)
		emitter.Parent = leak
		drips = emitter
	end
	local emitter = drips :: ParticleEmitter
	if height then
		local life = Puddles.dripLifetime(height, emitter.Speed.Min, -emitter.Acceleration.Y)
		emitter.Lifetime = NumberRange.new(life)
	end
	emitter.Enabled = on
end

export type InventoryApi = {
	selected: (Player) -> BasePart?,
	consume: (Player, BasePart) -> (),
	refresh: (Player) -> (),
}

function PuddleServer.start(day: DayApi, items: ItemServer.Api, inventory: InventoryApi)
	local cfg = Config.Puddles
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local inventoryRemote = ReplicatedStorage.Remotes.InventoryEvent :: RemoteEvent
	local effects = ReplicatedStorage.Remotes.EffectEvent :: RemoteEvent
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10) or workspace
	local folder = Instance.new("Folder")
	folder.Name = "Puddles"
	folder.Parent = base

	-- a mop in the toilet room every round
	items.addStartItem(function(): Instance
		return ItemServer.makeMop(PuddleSpots.MopStart)
	end)

	local spots = Puddles.validSpots(PuddleSpots.Spots, cfg)
	if #spots < #PuddleSpots.Spots then
		warn("[Puddles] some spots in Shared.PuddleSpots are broken and skipped")
	end
	local puddles: { [string]: Part } = {} -- spot id -> its puddle lying there
	local leaks = PuddleServer.findLeaks(base) -- spot id -> the leaking pipe above it (drips while its puddle lies)
	local kindOf: { [string]: string } = {}
	local dropOf: { [string]: number } = {} -- spot id -> studs from its leak down to the floor
	for _, spot in spots do
		kindOf[spot.Id] = spot.Kind
		local leak = leaks[spot.Id]
		if leak then
			dropOf[spot.Id] = leak.Position.Y - spot.Position.Y
		end
	end
	-- one timer for the whole station: when it runs out one puddle appears and it starts again
	local nextAt: number? = nil

	local function clearAll()
		for id, puddle in puddles do
			puddle:Destroy()
			puddles[id] = nil
			PuddleServer.setDripping(leaks[id], kindOf[id], false, dropOf[id])
		end
		nextAt = os.clock() + Puddles.respawnDelay(rng:NextNumber(), cfg)
	end
	clearAll()

	-- mopping: the mop selected in the inventory, the right mouse button held on the puddle
	local function mop(player: Player, spot: Puddles.Spot, puddle: Part)
		if puddles[spot.Id] ~= puddle then
			return -- already mopped up (two players at once)
		end
		local held = inventory.selected(player)
		local heldKind = held and held:GetAttribute("ItemKind")
		local decision = Puddles.canMop(heldKind, held and held:GetAttribute("Uses"), Reach.getDistance(player.Character, puddle.Position), cfg)
		if decision == "NoMop" then
			notice:FireClient(player, "You need a mop to clean this up")
			return
		elseif decision ~= "Ok" or held == nil then
			return
		end
		local result = Puddles.wipe(held:GetAttribute("Uses"), held:GetAttribute("Contaminated"), spot.Kind, cfg)
		puddles[spot.Id] = nil
		puddle:Destroy()
		PuddleServer.setDripping(leaks[spot.Id], spot.Kind, false, dropOf[spot.Id])
		if day.completeTask then
			day.completeTask(Config.Tasks.ActionTasks.Mop, player) -- only counts on a day it was picked
		end
		if result.Broken then
			-- the pieces fall in front of the player (the mop itself is out of the world)
			local body = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local cframe = if body and body:IsA("BasePart") then body.CFrame * CFrame.new(0, 0, -2) else puddle.CFrame
			inventory.consume(player, held) -- out of the inventory
			local stick, cloth = PuddleServer.brokenParts(cframe, result.Contaminated)
			items.spawn(stick)
			items.spawn(cloth)
			SoundServer.play(stick, "MopBreak")
			notice:FireClient(
				player,
				if result.Contaminated
					then "The mop broke! Stick: general waste. Contaminated cloth: toxic waste"
					else "The mop broke! Throw the stick and the cloth into general waste"
			)
		else
			held:SetAttribute("Uses", result.UsesLeft)
			if result.Contaminated and held:GetAttribute("Contaminated") ~= true then
				ItemServer.contaminateMop(held)
				inventory.refresh(player) -- the mop in the hand turns green too
			end
		end
	end

	-- the client says when the right button went down on a puddle and when the bar filled; the
	-- server times it itself (Puddles.mopDone) and checks everything again in `mop`
	local mopping: { [Player]: { Puddle: BasePart, At: number } } = {}
	-- the wet mop sound on the puddle while anyone mops it (heard nearby)
	local function stopMopping(player: Player)
		local started = mopping[player]
		mopping[player] = nil
		if started == nil then
			return
		end
		for _, other in mopping do
			if other.Puddle == started.Puddle then
				return -- someone else still mops it
			end
		end
		SoundServer.stopLoop(started.Puddle, "Mopping")
	end
	RemoteGuard.connect(inventoryRemote, function(player: Player, action: any, target: any)
		if action == "MopStart" then
			stopMopping(player)
			local puddle = PuddleServer.puddleOf(target)
			if puddle then
				mopping[player] = { Puddle = puddle, At = os.clock() }
				SoundServer.loop(puddle, "Mopping")
			end
		elseif action == "MopCancel" then
			stopMopping(player)
		elseif action == "MopFinish" then
			local started = mopping[player]
			stopMopping(player)
			local puddle = PuddleServer.puddleOf(target)
			if started == nil or puddle == nil or started.Puddle ~= puddle or not Puddles.mopDone(started.At, os.clock(), cfg) then
				return
			end
			local id = puddle:GetAttribute("PuddleId")
			for _, spot in spots do
				if spot.Id == id and puddles[spot.Id] == puddle then
					mop(player, spot, puddle :: Part)
					break
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		stopMopping(player)
	end)

	local function place(spot: Puddles.Spot)
		local puddle = PuddleServer.makePuddle(spot, cfg)
		puddle.Parent = folder
		puddles[spot.Id] = puddle
		PuddleServer.setDripping(leaks[spot.Id], spot.Kind, true, dropOf[spot.Id])
	end

	-- a new round: no puddles, every spot counts down again
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			clearAll()
		end
	end)

	-- when the timer runs out one puddle appears at a random free spot, then the timer starts again
	-- (not while the day changes, not in training)
	task.spawn(function()
		while true do
			task.wait(SPAWN_CHECK)
			if day.isRunning() and not GameMode.tutorial() then
				local delay = Puddles.respawnDelay(rng:NextNumber(), cfg)
				local spot
				spot, nextAt = Puddles.spawnStep(nextAt, os.clock(), spots, puddles, rng:NextNumber(), delay)
				if spot then
					place(spot)
				end
			end
		end
	end)

	-- walking through a puddle trips you; standing in a toxic one also hurts
	local lastTrip: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player: Player)
		lastTrip[player] = nil
	end)
	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(TRIP_CHECK)
			local now = os.clock()
			local dt = now - last
			last = now
			if next(puddles) ~= nil then
				for _, player in Players:GetPlayers() do
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					-- standing in a toxic puddle hurts (a hazmat suit protects)
					if root and root:IsA("BasePart") and humanoid and Reach.isAlive(character) then
						local inToxic = false
						for _, puddle in puddles do
							if Puddles.isToxic(puddle:GetAttribute("PuddleKind"), cfg) and Puddles.stepsIn(puddle.Position, root.Position, cfg) then
								inToxic = true
								break
							end
						end
						local damage = Puddles.toxicDamage(inToxic, player:GetAttribute("RadiationSuit") ~= nil, dt, cfg)
						if damage > 0 then
							humanoid:TakeDamage(damage)
						end
					end
					if root and root:IsA("BasePart") and Reach.isAlive(character) and Puddles.canTrip(lastTrip[player], now, cfg) then
						for _, puddle in puddles do
							if Puddles.stepsIn(puddle.Position, root.Position, cfg) then
								lastTrip[player] = now
								effects:FireClient(player, "Trip", cfg.TripSeconds, cfg.SlideSpeed)
								SoundServer.playTrip(root)
								local kind = cfg.Kinds[puddle:GetAttribute("PuddleKind")]
								notice:FireAllClients(string.format("%s slipped in a %s!", player.DisplayName, string.lower(if kind then kind.Label else "puddle")))
								break
							end
						end
					end
				end
			end
		end
	end)
end

return PuddleServer
