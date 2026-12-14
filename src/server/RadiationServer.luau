--!strict
-- Player radiation on the server. Every Config.Radiation.TickSeconds it adds radiation from zones,
-- a carried fuel rod, things radiating nearby (hot suits, rods lying around) and the building
-- background while the ventilation is broken (VentilationServer), solar storms (StormServer), cleans players
-- under the shower and hurts fully contaminated bodies. Rules: Shared.Radiation.
-- Also runs the hazmat suits: the locker hands out folded suit items (and takes clean ones back),
-- E on a suit item puts it on, G (Remotes.CarryEvent "TakeOffSuit") takes it off anywhere.
--
-- Map parts it uses (built in Studio):
--   Workspace.Ship.RadiationZones          invisible parts with a Zone attribute (Config.Radiation.Zones)
--   Rooms.Decontamination.Props.HazmatLocker       hands out suits; its E prompt shows how many it holds
-- The showers (DeconServer) wash the body only while their water runs (decon.isWashed).
--
-- Replicated as player attributes (clients only read them):
--   RadiationSuit (% on the worn suit, nil = no suit), RadiationBody (% on the body)
-- Death resets a player's radiation (new character, no suit); sleeping does not.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(ReplicatedStorage.Shared.Hud)
local ItemServer = require(script.Parent.ItemServer)
local Puddles = require(ReplicatedStorage.Shared.Puddles)
local Radiation = require(ReplicatedStorage.Shared.Radiation)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local Ventilation = require(ReplicatedStorage.Shared.Ventilation)
local VentilationServer = require(script.Parent.VentilationServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local HELMET = "HazmatHelmet"
local STORED_CLOTHES = "HazmatStoredClothes"
local ORIGINAL_COLOR = "HazmatOriginalColor"
local GLOW_COLOR = Color3.fromRGB(110, 255, 90)

export type Zone = { Part: BasePart, Zone: string }
export type DayApi = { dayStarted: RBXScriptSignal }
export type VentilationApi = { brokenFor: () -> number? }

local RadiationServer = {}

RadiationServer.SUIT_COLOR = Color3.fromRGB(235, 200, 30)

function RadiationServer.getZones(folder: Instance?): { Zone }
	local zones = {}
	if folder == nil then
		return zones
	end
	for _, child in folder:GetChildren() do
		local zone = child:GetAttribute("Zone")
		if child:IsA("BasePart") and type(zone) == "string" then
			table.insert(zones, { Part = child, Zone = zone })
		end
	end
	return zones
end

-- Which rod an item is: "Fresh" / "Spent", nil for anything else.
function RadiationServer.rodKindOf(item: Instance?): Radiation.RodKind?
	if item == nil or item:GetAttribute("ItemKind") ~= "FuelRod" then
		return nil
	end
	return if item:GetAttribute("Spent") == true then "Spent" else "Fresh"
end

-- The locker has no sign: the suit count is in its E prompt. Removes the door Sign and the old
-- floating CountBoard if a copy of the place still has them.
function RadiationServer.removeLockerSigns(locker: BasePart)
	for _, name in { "Sign", "CountBoard" } do
		local old = locker:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
end

-- The E prompt that hands out suits (the one on the locker, or a new one).
function RadiationServer.lockerPrompt(locker: BasePart, range: number): ProximityPrompt
	local prompt = locker:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ActionText = "Take hazmat suit"
	prompt.MaxActivationDistance = range
	prompt.RequiresLineOfSight = false
	prompt.Parent = locker
	return prompt
end

-- The suit count, shown above the prompt's action.
function RadiationServer.drawLockerPrompt(prompt: ProximityPrompt, count: number, capacity: number)
	prompt.ObjectText = Carry.lockerPromptText(count, capacity)
end

-- Whether an item radiates to the players around it: not inside a contamination container
-- (Shielded), and a fresh rod not while it waits on the rack (a spent rod on the rack still does).
function RadiationServer.canRadiate(item: Instance): boolean
	if item:GetAttribute("Shielded") == true then
		return false
	end
	return item:GetAttribute("OnRack") ~= true or item:GetAttribute("Spent") == true
end

-- Toxic puddles (PuddleServer tags them) radiate `rate` around them; ones already mopped up don't.
function RadiationServer.puddleEmitters(puddles: { Instance }, rate: number): { { Position: Vector3, Rate: number, Owner: Player? } }
	local list = {}
	for _, puddle in puddles do
		if puddle:IsA("BasePart") and puddle.Parent ~= nil then
			table.insert(list, { Position = puddle.Position, Rate = rate, Owner = nil })
		end
	end
	return list
end

local function setGlow(part: BasePart, on: boolean)
	local light = part:FindFirstChild("RadiationGlow")
	if on and light == nil then
		local glow = Instance.new("PointLight")
		glow.Name = "RadiationGlow"
		glow.Color = GLOW_COLOR
		glow.Brightness = 2
		glow.Range = Config.Radiation.SuitEmitRange
		glow.Parent = part
	elseif not on and light then
		light:Destroy()
	end
end

-- Where each worn suit piece (ServerStorage.ItemModels.WornSuit, built in Blender) goes on a
-- character: the body part it is welded to, where on it, and how much to scale it for that body
-- (pieces are made for a default blocky body). Works for R15 and R6; missing parts are skipped.
local function clampScale(x: number): number
	return math.clamp(x, 0.6, 1.6)
end
local function gearSpots(character: Model): { { Piece: string, Part: BasePart, CFrame: CFrame, Scale: number } }
	local spots = {}
	local function part(name: string): BasePart?
		local p = character:FindFirstChild(name)
		return if p and p:IsA("BasePart") then p else nil
	end
	local function add(piece: string, p: BasePart?, offset: (BasePart, number) -> CFrame, scale: (BasePart) -> number)
		if p then
			local s = clampScale(scale(p))
			table.insert(spots, { Piece = piece, Part = p, CFrame = p.CFrame * offset(p, s), Scale = s })
		end
	end
	local function center(): CFrame return CFrame.identity end
	add("Hood", part("Head"), center, function(p) return p.Size.Y / 1.2 end)
	local r15 = part("UpperTorso") ~= nil or part("LowerTorso") ~= nil
	for _, side in { "Left", "Right" } do
		local turn = if side == "Right" then CFrame.Angles(0, math.pi, 0) else CFrame.identity -- thumbs inwards
		if r15 then
			add("Glove", part(side .. "Hand"), function() return turn end, function(p) return p.Size.X end)
			add("Boot", part(side .. "Foot"), function(p, s) return CFrame.new(0, -p.Size.Y / 2 + 0.55 * s, 0) end, function(p) return p.Size.X end)
		else
			add("Glove", part(side .. " Arm"), function(p) return CFrame.new(0, -p.Size.Y / 2 + 0.45, 0) * turn end, function(p) return p.Size.X end)
			add("Boot", part(side .. " Leg"), function(p, s) return CFrame.new(0, -p.Size.Y / 2 + 0.55 * s, 0) end, function(p) return p.Size.X end)
		end
	end
	if r15 then
		add("Belt", part("LowerTorso"), center, function(p) return p.Size.X / 2 end)
		add("Backpack", part("UpperTorso"), function(p) return CFrame.new(0, 0.1, p.Size.Z / 2) end, function(p) return p.Size.X / 2 end)
	else
		add("Belt", part("Torso"), function(p) return CFrame.new(0, -p.Size.Y / 2 + 0.25, 0) end, function(p) return p.Size.X / 2 end)
		add("Backpack", part("Torso"), function(p) return CFrame.new(0, 0.1, p.Size.Z / 2) end, function(p) return p.Size.X / 2 end)
	end
	return spots
end

-- The worn suit pieces welded onto the body, all in one model named HELMET (undressSuit removes it).
local function attachGear(character: Model, gear: Model)
	local holder = Instance.new("Model")
	holder.Name = HELMET
	for _, spot in gearSpots(character) do
		local template = gear:FindFirstChild(spot.Piece)
		if template and template:IsA("Model") then
			local piece = template:Clone()
			piece:ScaleTo(spot.Scale)
			piece:PivotTo(spot.CFrame)
			for _, d in piece:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = false
					d.CanCollide = false
					d.CanQuery = false
					d.CanTouch = false
					d.Massless = true
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = spot.Part
					weld.Part1 = d
					weld.Parent = d
				end
			end
			piece.Parent = holder
		end
	end
	holder.Parent = character
end

-- Yellow body (clothes put away so the color shows) and the worn suit: hood, gloves, boots, belt
-- and filter backpack (gear: the model, default ServerStorage.ItemModels.WornSuit). Without the
-- model, a plain helmet with a dark visor.
function RadiationServer.dressSuit(character: Model?, gear: Model?)
	if character == nil then
		return
	end
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			if part:GetAttribute(ORIGINAL_COLOR) == nil then
				part:SetAttribute(ORIGINAL_COLOR, part.Color)
			end
			part.Color = RadiationServer.SUIT_COLOR
		end
	end
	local stored = character:FindFirstChild(STORED_CLOTHES) or Instance.new("Folder")
	stored.Name = STORED_CLOTHES
	stored.Parent = character
	for _, item in character:GetChildren() do
		if item:IsA("Clothing") or item:IsA("ShirtGraphic") or item:IsA("Accessory") then
			item.Parent = stored -- clothing only shows as a direct child of the character; hats and hair would poke through the hood
		end
	end
	if character:FindFirstChild(HELMET) ~= nil then
		return
	end
	local wornSuit = gear or ItemServer.itemTemplate("WornSuit")
	if wornSuit then
		attachGear(character, wornSuit)
		return
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local helmet = Instance.new("Part")
		helmet.Name = HELMET
		helmet.Shape = Enum.PartType.Ball
		helmet.Size = Vector3.new(2.6, 2.6, 2.6)
		helmet.Color = RadiationServer.SUIT_COLOR
		helmet.Material = Enum.Material.SmoothPlastic
		helmet.CanCollide = false
		helmet.CanQuery = false
		helmet.CanTouch = false
		helmet.Massless = true
		helmet.CFrame = head.CFrame
		local visor = Instance.new("Part")
		visor.Name = "Visor"
		visor.Size = Vector3.new(1.8, 0.8, 0.3)
		visor.Color = Color3.fromRGB(20, 30, 40)
		visor.Material = Enum.Material.Glass
		visor.Transparency = 0.2
		visor.CanCollide = false
		visor.CanQuery = false
		visor.CanTouch = false
		visor.Massless = true
		visor.CFrame = head.CFrame * CFrame.new(0, 0.15, -1.2)
		local visorWeld = Instance.new("WeldConstraint")
		visorWeld.Part0 = helmet
		visorWeld.Part1 = visor
		visorWeld.Parent = visor
		visor.Parent = helmet
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = helmet
		weld.Parent = helmet
		helmet.Parent = character
	end
end

function RadiationServer.undressSuit(character: Model?)
	if character == nil then
		return
	end
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") then
			local original = part:GetAttribute(ORIGINAL_COLOR)
			if typeof(original) == "Color3" then
				part.Color = original
			end
			part:SetAttribute(ORIGINAL_COLOR, nil)
		end
	end
	local stored = character:FindFirstChild(STORED_CLOTHES)
	if stored then
		for _, item in stored:GetChildren() do
			item.Parent = character
		end
		stored:Destroy()
	end
	local helmet = character:FindFirstChild(HELMET)
	if helmet then
		helmet:Destroy()
	end
end

-- Distance from a point to the surface of a box part (0 inside it).
local function distanceToBox(part: BasePart, point: Vector3): number
	local p = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	local outside = Vector3.new(
		math.max(0, math.abs(p.X) - half.X),
		math.max(0, math.abs(p.Y) - half.Y),
		math.max(0, math.abs(p.Z) - half.Z)
	)
	return outside.Magnitude
end

export type Api = { body: (Player) -> number?, setBody: (Player, number) -> () }

export type StormApi = { rate: (position: Vector3) -> number }
export type DeconApi = { isWashed: (position: Vector3) -> boolean }

-- ventilation: nil when there is no ventilation unit on the map (no background then)
-- decon: the showers (DeconServer); nil = nobody can wash off radiation
-- storm: the solar storm's radiation at a place (StormServer), the main source; nil = no storms
function RadiationServer.start(day: DayApi, items: ItemServer.Api, ventilation: VentilationApi?, decon: DeconApi?, storm: StormApi?): Api
	local cfg = Config.Radiation
	local itemsCfg = Config.Items
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local remote = ReplicatedStorage.Remotes.CarryEvent :: RemoteEvent

	local base = workspace:WaitForChild("Ship", 10)
	local zones = RadiationServer.getZones(base and base:FindFirstChild("RadiationZones"))
	if #zones == 0 then
		warn("[Radiation] no zones in Ship.RadiationZones, rooms are not radioactive")
	end
	local rooms = base and base:FindFirstChild("Rooms")
	local deconRoom = rooms and rooms:FindFirstChild("Decontamination")
	local props = deconRoom and deconRoom:FindFirstChild("Props")

	local states: { [Player]: Radiation.State } = {}
	local lastCough: { [Player]: number } = {} -- os.clock() of the last cough, while the body is sick

	local function publish(player: Player, state: Radiation.State)
		player:SetAttribute("RadiationSuit", state.Suit)
		player:SetAttribute("RadiationBody", state.Body)
		local character = player.Character
		local helmet = character and character:FindFirstChild(HELMET)
		if helmet and helmet:IsA("BasePart") then
			setGlow(helmet, Radiation.isEmitting(state.Suit, cfg))
		end
	end

	local function reset(player: Player)
		local state = Radiation.newState()
		states[player] = state
		publish(player, state)
	end

	local function watch(player: Player)
		reset(player)
		player.CharacterAdded:Connect(function()
			reset(player) -- death (or a new round) gives a clean character without a suit
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
		lastCough[player] = nil
	end)

	local function rootOf(character: Model?): BasePart?
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root else nil
	end

	-- hazmat locker: holds up to LockerCapacity suits, hands one out per press, takes clean ones back
	local locker = props and props:FindFirstChild("HazmatLocker")
	local lockerCount = itemsCfg.LockerStartSuits
	local lockerPrompt: ProximityPrompt? = nil
	local function drawLocker()
		if lockerPrompt then
			RadiationServer.drawLockerPrompt(lockerPrompt, lockerCount, itemsCfg.LockerCapacity)
		end
	end
	if locker and locker:IsA("BasePart") then
		RadiationServer.removeLockerSigns(locker)
		local prompt = RadiationServer.lockerPrompt(locker, cfg.UseRange)
		lockerPrompt = prompt
		drawLocker()
		prompt.Triggered:Connect(function(player: Player)
			local distance = Reach.getDistance(player.Character, locker.Position)
			if distance == nil or distance > cfg.UseRange then
				return
			end
			if lockerCount <= 0 then
				notice:FireClient(player, "The hazmat locker is empty")
				return
			end
			lockerCount -= 1
			drawLocker()
			SoundServer.play(locker, "Locker")
			-- out of the locker's front (its +X face), far enough not to go straight back in
			local front = locker.CFrame.RightVector
			local spot = locker.Position + front * (locker.Size.X / 2 + itemsCfg.LockerRange + 1.5)
			spot = Vector3.new(spot.X, locker.Position.Y - locker.Size.Y / 2 + 0.5, spot.Z)
			items.spawn(ItemServer.makeSuit(CFrame.new(spot), 0))
		end)
	else
		warn("[Radiation] no HazmatLocker in Decontamination.Props, players can't get suits")
	end

	-- a new round starts with the locker's start stock (no daily refill: the shop comes later)
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			lockerCount = itemsCfg.LockerStartSuits
			drawLocker()
		end
	end)

	-- E on a suit item: put it on (with whatever radiation it already has)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local suit = prompt.Parent
		if prompt.Name ~= "WearPrompt" or suit == nil or not suit:IsA("BasePart") or suit:GetAttribute("ItemKind") ~= "HazmatSuit" then
			return
		end
		local state = states[player]
		local distance = Reach.getDistance(player.Character, suit.Position)
		if state == nil or distance == nil or distance > cfg.UseRange then
			return
		end
		local holder = items.holderOf(suit)
		if holder and holder ~= player then
			notice:FireClient(player, "Someone is holding that suit")
			return
		end
		if state.Suit ~= nil then
			notice:FireClient(player, "You already wear a suit: take it off first (G)")
			return
		end
		local radiation = suit:GetAttribute("Radiation")
		Radiation.wear(state)
		state.Suit = if type(radiation) == "number" then math.clamp(radiation, 0, cfg.Max) else 0
		items.destroyItem(suit)
		RadiationServer.dressSuit(player.Character)
		publish(player, state)
		-- the wearer sees no suit (first person): a zipper and a message say it is on
		SoundServer.play(rootOf(player.Character), "SuitOn")
		notice:FireClient(player, Hud.suitOnText())
	end)

	-- G: take the suit off anywhere; it drops in front of the player's feet as an item
	RemoteGuard.connect(remote, function(player: Player, action: any)
		if action ~= "TakeOffSuit" then
			return
		end
		local state = states[player]
		local root = rootOf(player.Character)
		if state == nil or root == nil or not Reach.isAlive(player.Character) then
			return
		end
		local level = Radiation.takeOff(state)
		if level == nil then
			notice:FireClient(player, "You are not wearing a suit")
			return
		end
		RadiationServer.undressSuit(player.Character)
		publish(player, state)
		SoundServer.play(root, "SuitOff")
		local spot = root.Position + root.CFrame.LookVector * 2.5 - Vector3.new(0, 2, 0)
		items.spawn(ItemServer.makeSuit(CFrame.new(spot) * (root.CFrame - root.Position), level))
	end)

	local warnedDirty: { [BasePart]: boolean } = {}

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(cfg.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			local reading = facility:GetAttribute("Radiation")
			local brokenFor = if ventilation then ventilation.brokenFor() else nil

			-- everything that radiates around it: hot worn suits, hot suit items, rods (not on the rack)
			local emitters: { { Position: Vector3, Rate: number, Owner: Player? } } = {}
			for player, state in states do
				local root = rootOf(player.Character)
				if root and Radiation.isEmitting(state.Suit, cfg) then
					table.insert(emitters, { Position = root.Position, Rate = cfg.SuitEmitRate, Owner = player })
				end
			end
			for _, item in items.list() do
				local kind = item:GetAttribute("ItemKind")
				if kind == "HazmatSuit" then
					ItemServer.setSuitGlow(item)
					if Radiation.isEmitting(item:GetAttribute("Radiation"), cfg) and RadiationServer.canRadiate(item) then
						table.insert(emitters, { Position = item.Position, Rate = cfg.SuitEmitRate, Owner = nil })
					end
					-- a clean suit carried to (or dropped by) the locker goes back in
					if locker and locker:IsA("BasePart") and distanceToBox(locker, item.Position) <= itemsCfg.LockerRange then
						local decision = Carry.lockerAccepts(lockerCount, item:GetAttribute("Radiation"), itemsCfg)
						local holder = items.holderOf(item)
						if decision == "Ok" then
							lockerCount += 1
							drawLocker()
							items.destroyItem(item)
							SoundServer.play(locker, "StoreItem")
						elseif not warnedDirty[item] then
							warnedDirty[item] = true
							if holder then
								notice:FireClient(
									holder,
									if decision == "Dirty" then "Only clean suits go back in the locker" else "The locker is full"
								)
							end
						end
					else
						warnedDirty[item] = nil
					end
				elseif item:GetAttribute("Contaminated") == true then
					ItemServer.setContaminationGlow(item) -- a mop or cloth: glows only, does not radiate
				elseif kind == "FuelRod" and RadiationServer.canRadiate(item) then
					local rate = Radiation.lyingRodRate(RadiationServer.rodKindOf(item), cfg)
					table.insert(emitters, { Position = item.Position, Rate = rate, Owner = items.holderOf(item) })
				end
			end
			-- toxic puddles on the floor (PuddleServer)
			for _, emitter in RadiationServer.puddleEmitters(CollectionService:GetTagged(Puddles.TOXIC_TAG), Config.Puddles.ToxicEmitRate) do
				table.insert(emitters, emitter)
			end

			for player, state in states do
				local character = player.Character
				local root = rootOf(character)
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if root and humanoid and humanoid.Health > 0 then
					local position = root.Position
					local zoneRates = {}
					for _, zone in zones do
						if Radiation.isInside(zone.Part.CFrame, zone.Part.Size, position) then
							table.insert(zoneRates, Radiation.zoneRate(zone.Zone, reading, cfg))
						end
					end
					local near = {}
					for _, emitter in emitters do
						if emitter.Owner ~= player then -- your own suit or rod counts differently
							table.insert(near, { Distance = (emitter.Position - position).Magnitude, Rate = emitter.Rate })
						end
					end
					local rod = RadiationServer.rodKindOf(items.heldBy(player))
					local inBuilding = brokenFor ~= nil and VentilationServer.isInBuilding(zones, position, Config.Ventilation.ZoneName)
					local background = Ventilation.backgroundRate(brokenFor, inBuilding, Config.Ventilation)
					local outside = if storm then storm.rate(position) else 0
					Radiation.absorb(state, (Radiation.exposure(zoneRates, rod, near, cfg) + background + outside) * dt, cfg)

					-- only a shower with its water running washes (DeconServer)
					if decon and decon.isWashed(position) then
						Radiation.clean(state, cfg.ShowerCleanPerSecond * dt)
					end

					local hurt = Radiation.damage(state.Body, dt, cfg)
					if hurt > 0 and not GameMode.tutorial() then -- training: radiation never kills
						humanoid:TakeDamage(hurt)
					end
					publish(player, state)

					-- a sick body coughs, heard nearby
					if Radiation.coughDue(state.Body, lastCough[player], now, cfg) then
						lastCough[player] = now
						SoundServer.play(character:FindFirstChild("Head") or root, "Cough")
					elseif not Radiation.coughDue(state.Body, nil, now, cfg) then
						lastCough[player] = nil -- well again: the next time it starts with a cough
					end
				else
					lastCough[player] = nil
				end
			end
		end
	end)

	return {
		-- the player's body radiation (%), nil for an unknown player
		body = function(player: Player): number?
			local state = states[player]
			return state and state.Body
		end,
		-- sets the body radiation (tablets); the suit is not touched
		setBody = function(player: Player, value: number)
			local state = states[player]
			if state then
				state.Body = math.clamp(value, 0, cfg.Max)
				publish(player, state)
			end
		end,
	}
end

return RadiationServer
