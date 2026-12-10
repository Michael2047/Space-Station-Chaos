--!strict
-- Physical items on the server: fuel rods, hazmat suits and containers (the suit bin).
-- A player holds one item at a time with the left mouse button: the client asks ("Grab" / "Release"
-- over Remotes.CarryEvent), the server checks reach and that the item is free, then gives the
-- holder's client the item's physics so it can float it in front of them smoothly. The server
-- drops it again if it gets too far from its holder (never trust the client).
-- An item released over an open container drops into it and travels with it.
--
-- Items: BaseParts with an ItemKind attribute (a Model item has it on its PrimaryPart).
-- Spawned items live in Workspace.Ship.Items; map items (the suit bin) stay where they are
-- built and go back home on a new round.
-- Attributes: Holder (UserId while held), LastHolder (UserId of who dropped it), InContainer (true while inside a container),
-- OnRack (fresh rods waiting on the rack, anchored), Spent (fuel rods), Radiation (suits).
-- Player attribute CarryingHeavy: true while holding a heavy item (SprintServer slows them down).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local Inventory = require(ReplicatedStorage.Shared.Inventory)
local Kitchen = require(ReplicatedStorage.Shared.Kitchen)
local Radiation = require(ReplicatedStorage.Shared.Radiation)
local RemoteGuard = require(script.Parent.RemoteGuard)

local HELD_GROUP, PLAYER_GROUP = "HeldItems", "Players"
local FRESH_COLOR = Color3.fromRGB(70, 255, 60)
local SPENT_COLOR = Color3.fromRGB(110, 107, 60) -- dull olive
local SUIT_COLOR = Color3.fromRGB(235, 200, 30)
local GLOW_COLOR = Color3.fromRGB(110, 255, 90)
local CHECK_INTERVAL = 0.2

export type Api = {
	folder: Folder,
	spawn: (any) -> any, -- puts a made item (a part, or a model item) into the world
	list: () -> { BasePart }, -- every item root in the world
	owns: (BasePart) -> boolean, -- an item in the world that ItemServer looks after (not a stray part)
	holderOf: (BasePart) -> Player?,
	heldBy: (Player) -> BasePart?,
	release: (Player) -> (),
	destroyItem: (BasePart) -> (),
	contentsOf: (BasePart) -> { BasePart }, -- the items inside a container
	putIn: (BasePart, BasePart) -> boolean, -- an item into a container (the training shift's box of trash)
	stash: (BasePart) -> boolean, -- out of the world into storage (personal lockers)
	stashed: () -> { BasePart }, -- every stashed item root (lockers, inventories): the fuel check counts them
	give: (Player, BasePart, CFrame) -> boolean, -- a stashed item back, into the player's hands
	place: (BasePart, CFrame) -> (), -- a stashed item back into the world, lying at `cframe`
	resetRound: () -> (), -- new round: loose items gone, containers home and empty
	-- an item made by `make` appears now and again at the start of every round (anchored until grabbed)
	addStartItem: (make: () -> Instance) -> (),
	-- a dead player's body (its HumanoidRootPart) can be carried until the character is gone
	addBody: (BasePart) -> (),
}

local ItemServer = {}

function ItemServer.isItemKind(kind: any): boolean
	return type(kind) == "string" and Config.Items.Kinds[kind] ~= nil
end

-- The item root for whatever the mouse points at: the part itself, or the PrimaryPart of the
-- model item it belongs to. nil for anything that is not an item.
function ItemServer.findItemRoot(instance: Instance?): BasePart?
	return Carry.findItemRoot(instance, Config.Items.Kinds)
end

-- each fuel type glows in its own color (spent rods all look burnt out); greens/blues/pinks picked
-- so they still read as that colour on Neon (Neon brightens a lime green into yellow)
local FUEL_COLORS = {
	U235 = FRESH_COLOR,
	U238 = Color3.fromRGB(111, 230, 255),
	Pu239 = Color3.fromRGB(255, 92, 200),
}
ItemServer.SPENT_COLOR = SPENT_COLOR

-- The glow of a fuel type (unknown or nil: basic Uranium 235).
function ItemServer.fuelColor(fuelType: string?): Color3
	return FUEL_COLORS[fuelType or "U235"] or FRESH_COLOR
end

-- The fuel capsule look (ServerStorage.ItemModels.FuelCapsule: Body, Outline, Glass, Fuel, built in
-- Blender, art/fuel-capsule). A rod is still one invisible part with all the item logic; the
-- capsule's parts are welded onto it in a "Look" model. Without the model the rod stays a plain
-- glowing cylinder (unit tests, or a place that has no ItemModels).
export type RodLook = { Glow: Color3, Neon: boolean, Light: boolean, Wisps: boolean, GlassTransparency: number }

local PLAIN_ROD_SIZE = Vector3.new(4, 0.8, 0.8)
local LOOK_TURN = CFrame.Angles(0, 0, -math.pi / 2) -- the capsule's height (its Y) along the rod's X axis
local WISP_COLOR = Color3.fromRGB(166, 255, 77)

-- How a rod's fuel looks: glowing in its fuel's colour, or spent (dull, cloudy glass, toxic wisps,
-- since a spent rod radiates twice as much as a fresh one).
function ItemServer.rodLook(spent: boolean, fuelType: string?): RodLook
	if spent then
		return { Glow = SPENT_COLOR, Neon = false, Light = false, Wisps = true, GlassTransparency = 0.3 }
	end
	return { Glow = ItemServer.fuelColor(fuelType), Neon = true, Light = true, Wisps = false, GlassTransparency = 0.6 }
end

function ItemServer.capsuleTemplate(): Model?
	local folder = ServerStorage:FindFirstChild("ItemModels")
	local model = folder and folder:FindFirstChild("FuelCapsule")
	return if model and model:IsA("Model") then model else nil
end

-- The rod part's size: the capsule lying along X, or the plain cylinder without a model.
function ItemServer.capsuleSize(template: Model?): Vector3
	if template == nil then
		return PLAIN_ROD_SIZE
	end
	local _, size = template:GetBoundingBox()
	return Vector3.new(size.Y, size.X, size.Z)
end

-- Welds a copy of the capsule onto `root` (at root's current CFrame) and hides root itself.
-- false (and root untouched) when there is no capsule model.
function ItemServer.dressRod(root: BasePart, template: Model?): boolean
	if template == nil then
		return false
	end
	local boxCFrame = template:GetBoundingBox()
	if root:IsA("Part") then
		root.Shape = Enum.PartType.Block
	end
	root.Size = ItemServer.capsuleSize(template)
	local look = Instance.new("Model")
	look.Name = "Look"
	for _, source in template:GetChildren() do
		if source:IsA("BasePart") then
			local part = source:Clone()
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.Massless = true
			part.CFrame = root.CFrame * LOOK_TURN * boxCFrame:ToObjectSpace(source.CFrame)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = part
			weld.Parent = part
			part.Parent = look
		end
	end
	look.Parent = root
	root.Transparency = 1
	return true
end

local function makeWisps(): ParticleEmitter
	local wisps = Instance.new("ParticleEmitter")
	wisps.Name = "SpentWisps"
	wisps.Color = ColorSequence.new(WISP_COLOR)
	wisps.LightEmission = 0.4
	wisps.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 0.45) })
	wisps.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
	wisps.Lifetime = NumberRange.new(1, 1.8)
	wisps.Rate = 4
	wisps.Speed = NumberRange.new(0.4, 0.8)
	wisps.SpreadAngle = Vector2.new(25, 25)
	return wisps
end

-- Paints a rod (dressed or plain) for its fuel; visible = false hides it (an empty reactor slot).
function ItemServer.paintRod(root: BasePart, spent: boolean, fuelType: string?, visible: boolean?)
	local look = ItemServer.rodLook(spent, fuelType)
	local show = visible ~= false
	root.Color = look.Glow
	local capsule = root:FindFirstChild("Look")
	if capsule == nil then
		root.Material = if look.Neon then Enum.Material.Neon else Enum.Material.Metal
		root.Transparency = if show then 0 else 1
		return
	end
	root.Transparency = 1
	for _, part in capsule:GetChildren() do
		if part:IsA("BasePart") then
			part.Transparency = if not show then 1 elseif part.Name == "Glass" then look.GlassTransparency else 0
		end
	end
	local fuel = capsule:FindFirstChild("Fuel")
	if fuel and fuel:IsA("BasePart") then
		fuel.Color = look.Glow
		fuel.Material = if look.Neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		local light = fuel:FindFirstChildOfClass("PointLight") or Instance.new("PointLight")
		light.Color = look.Glow
		light.Range = 7
		light.Brightness = 1.5
		light.Enabled = show and look.Light
		light.Parent = fuel
		local wisps = fuel:FindFirstChildOfClass("ParticleEmitter") or makeWisps()
		wisps.Enabled = show and look.Wisps
		wisps.Parent = fuel
	end
end

-- fuelType: a key of Config.FuelTypes (default and fallback: basic Uranium 235)
-- fuelLeft: % left in a rod taken out of the reactor early (default: a fresh rod, 100)
-- template: the capsule model (default: ServerStorage.ItemModels.FuelCapsule)
function ItemServer.makeRod(cframe: CFrame, spent: boolean, fuelType: string?, fuelLeft: number?, template: Model?): BasePart
	local fuel = if fuelType and Config.FuelTypes[fuelType] then fuelType else "U235"
	local rod = Instance.new("Part")
	rod.Name = if spent then "SpentFuelRod" else "FuelRod"
	rod.Shape = Enum.PartType.Cylinder
	rod.Size = PLAIN_ROD_SIZE
	rod.CFrame = cframe
	ItemServer.dressRod(rod, template or ItemServer.capsuleTemplate())
	ItemServer.paintRod(rod, spent, fuel)
	rod:SetAttribute("ItemKind", "FuelRod")
	rod:SetAttribute("Spent", spent)
	rod:SetAttribute("FuelType", fuel)
	if not spent then
		rod:SetAttribute("Fuel", if type(fuelLeft) == "number" then fuelLeft else 100)
	end
	return rod
end

-- Item models built in Blender (art/), one per item kind in ServerStorage.ItemModels. Each model's
-- pivot marks the spot that goes onto the item's root (the base centre for containers, the
-- middle for small items). nil when there is no model (tests, a place without ItemModels).
function ItemServer.itemTemplate(name: string?): Model?
	if type(name) ~= "string" then
		return nil
	end
	local folder = ServerStorage:FindFirstChild("ItemModels")
	local model = folder and folder:FindFirstChild(name)
	return if model and model:IsA("Model") then model else nil
end

-- Welds a copy of `template` onto `root` (at root's current CFrame, by the template's pivot) as a
-- "Look" model and hides root and `hide` (the item's old plain parts keep colliding).
-- false (nothing changed) without a template.
function ItemServer.dressItem(root: BasePart, template: Model?, hide: { BasePart }?): boolean
	if template == nil then
		return false
	end
	local pivot = template:GetPivot()
	local look = Instance.new("Model")
	look.Name = "Look"
	for _, source in template:GetDescendants() do
		if source:IsA("BasePart") then
			local part = source:Clone()
			for _, child in part:GetChildren() do
				if not (child:IsA("Decal") or child:IsA("Texture") or child:IsA("SurfaceAppearance")) then
					child.Parent = nil
				end
			end
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = true -- the mouse finds the item through its model
			part.Massless = true
			part.CFrame = root.CFrame * pivot:ToObjectSpace(source.CFrame)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = part
			weld.Parent = part
			part.Parent = look
		end
	end
	look.Parent = root
	root.Transparency = 1
	for _, part in hide or {} do
		part.Transparency = 1
	end
	return true
end

-- The name shown when looking at an item (fuel rods by their fuel).
function ItemServer.itemLabel(item: Instance): string
	return Carry.itemLabel(item, Config)
end

-- simple looks for the goods from the ordering terminal (size, color, material, shape)
local LOOKS: { [string]: { Size: Vector3, Color: Color3, Material: Enum.Material, Shape: Enum.PartType? } } = {
	Tablets = { Size = Vector3.new(0.9, 0.5, 0.6), Color = Color3.fromRGB(240, 240, 245), Material = Enum.Material.SmoothPlastic },
	Bandage = { Size = Vector3.new(0.6, 0.9, 0.9), Color = Color3.fromRGB(235, 225, 210), Material = Enum.Material.Fabric, Shape = Enum.PartType.Cylinder },
	Adrenaline = { Size = Vector3.new(1.2, 0.35, 0.35), Color = Color3.fromRGB(220, 40, 50), Material = Enum.Material.SmoothPlastic, Shape = Enum.PartType.Cylinder },
	Banana = { Size = Vector3.new(1.4, 0.4, 0.4), Color = Color3.fromRGB(250, 220, 50), Material = Enum.Material.SmoothPlastic, Shape = Enum.PartType.Cylinder },
	Juice = { Size = Vector3.new(0.6, 1.0, 0.6), Color = Color3.fromRGB(255, 150, 40), Material = Enum.Material.SmoothPlastic },
	ReadyMeal = { Size = Vector3.new(1.4, 0.5, 1.0), Color = Color3.fromRGB(225, 225, 215), Material = Enum.Material.SmoothPlastic },
	Coffee = { Size = Vector3.new(0.6, 0.7, 0.6), Color = Color3.fromRGB(110, 70, 45), Material = Enum.Material.SmoothPlastic, Shape = Enum.PartType.Cylinder },
	Chips = { Size = Vector3.new(0.9, 1.1, 0.35), Color = Color3.fromRGB(230, 60, 50), Material = Enum.Material.Foil },
	ChocolateBar = { Size = Vector3.new(1.1, 0.2, 0.5), Color = Color3.fromRGB(95, 55, 35), Material = Enum.Material.SmoothPlastic },
	FireExtinguisher = { Size = Vector3.new(2.5, 1, 1), Color = Color3.fromRGB(200, 25, 25), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder },
	Defibrillator = { Size = Vector3.new(1.6, 0.9, 1.2), Color = Color3.fromRGB(240, 190, 30), Material = Enum.Material.SmoothPlastic },
}

local CONTAINER_LOOKS = {
	ContaminationContainer = { Wall = Color3.fromRGB(70, 90, 70), Base = Color3.fromRGB(40, 45, 40), Material = Enum.Material.Metal, Label = "☢ CONTAMINATED" },
	WoodenContainer = { Wall = Color3.fromRGB(150, 105, 60), Base = Color3.fromRGB(110, 75, 40), Material = Enum.Material.Wood, Label = "WASTE" },
}

-- An open-top box (base + 4 walls welded together), the same build as the suit bin.
-- template: its look (default: ServerStorage.ItemModels[kind]); the plain box stays for collisions.
function ItemServer.makeContainer(kind: string, cframe: CFrame, template: Model?): Model
	local look = CONTAINER_LOOKS[kind] or CONTAINER_LOOKS.WoodenContainer
	local model = Instance.new("Model")
	model.Name = kind
	local size, height, t = 3.4, 2.4, 0.25
	local function part(name: string, partSize: Vector3, offset: Vector3, color: Color3): BasePart
		local p = Instance.new("Part")
		p.Name = name
		p.Size = partSize
		p.CFrame = cframe * CFrame.new(offset)
		p.Color = color
		p.Material = look.Material
		p.Parent = model
		return p
	end
	local base = part("Base", Vector3.new(size, 0.3, size), Vector3.zero, look.Base)
	base:SetAttribute("ItemKind", kind)
	local y = 0.15 + height / 2
	local walls = {
		part("WallN", Vector3.new(size, height, t), Vector3.new(0, y, -size / 2 + t / 2), look.Wall),
		part("WallS", Vector3.new(size, height, t), Vector3.new(0, y, size / 2 - t / 2), look.Wall),
		part("WallW", Vector3.new(t, height, size - 2 * t), Vector3.new(-size / 2 + t / 2, y, 0), look.Wall),
		part("WallE", Vector3.new(t, height, size - 2 * t), Vector3.new(size / 2 - t / 2, y, 0), look.Wall),
	}
	for _, wall in walls do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = base
		weld.Part1 = wall
		weld.Parent = wall
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 0.4)
	label.Position = UDim2.fromScale(0, 0.3)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.Text = look.Label
	label.Parent = gui
	gui.Parent = walls[2]
	model.PrimaryPart = base
	if ItemServer.dressItem(base, template or ItemServer.itemTemplate(kind), walls) then
		gui.Parent = nil -- the model has its own label
	end
	return model
end

local SEALED_LOOKS = {
	SealedWoodenContainer = { Body = Color3.fromRGB(105, 72, 40), Lid = Color3.fromRGB(70, 48, 28), Material = Enum.Material.Wood, Label = "SEALED WASTE" },
	SealedContaminationContainer = { Body = Color3.fromRGB(45, 62, 45), Lid = Color3.fromRGB(28, 34, 28), Material = Enum.Material.Metal, Label = "☢ SEALED" },
}

-- A closed box from the packaging machine: the same footprint as the open container, with a
-- lid. worth: what it sells for on the sale pad (0 for a wrong or empty box).
function ItemServer.makeSealedBox(kind: string, cframe: CFrame, worth: number, template: Model?): Model
	local look = SEALED_LOOKS[kind] or SEALED_LOOKS.SealedWoodenContainer
	local model = Instance.new("Model")
	model.Name = kind
	local size, height = 3.4, 2.4
	local function part(name: string, partSize: Vector3, offset: Vector3, color: Color3): BasePart
		local p = Instance.new("Part")
		p.Name = name
		p.Size = partSize
		p.CFrame = cframe * CFrame.new(offset)
		p.Color = color
		p.Material = look.Material
		p.Parent = model
		return p
	end
	local base = part("Base", Vector3.new(size, 0.3, size), Vector3.zero, look.Lid)
	base:SetAttribute("ItemKind", kind)
	base:SetAttribute("Worth", worth)
	local body = part("Body", Vector3.new(size - 0.1, height, size - 0.1), Vector3.new(0, 0.15 + height / 2, 0), look.Body)
	local lid = part("Lid", Vector3.new(size + 0.2, 0.3, size + 0.2), Vector3.new(0, 0.15 + height + 0.15, 0), look.Lid)
	for _, piece in { body, lid } do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = base
		weld.Part1 = piece
		weld.Parent = piece
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 0.4)
	label.Position = UDim2.fromScale(0, 0.3)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(255, 220, 60)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.Text = look.Label
	label.Parent = gui
	gui.Parent = body
	model.PrimaryPart = base
	if ItemServer.dressItem(base, template or ItemServer.itemTemplate(kind), { body, lid }) then
		gui.Parent = nil
	end
	return model
end

local SPOILED_TINT = Color3.fromRGB(95, 125, 40)
local WARM_TINT = Color3.fromRGB(255, 140, 70)

local FOOD_FX = {
	Spoiled = { Color = Color3.fromRGB(150, 210, 70), Rate = 3, Speed = 0.6 }, -- a green stink rising
	Warm = { Color = Color3.fromRGB(235, 235, 230), Rate = 5, Speed = 1.2 }, -- steam
}

-- Food after it spoiled or was heated: tinted green (spoiled) or orange (warm), and its E prompt
-- names it ("Spoiled Banana"). Food with a model (it cannot be tinted) gets a green stink or steam
-- rising from it instead. Call it whenever Spoiled or Warm changes.
function ItemServer.refreshFood(item: BasePart)
	local state = if item:GetAttribute("Spoiled") == true then "Spoiled" elseif item:GetAttribute("Warm") == true then "Warm" else nil
	if item:FindFirstChild("Look") then
		local fx = item:FindFirstChild("FoodState") :: ParticleEmitter?
		if fx == nil and state then
			local emitter = Instance.new("ParticleEmitter")
			emitter.Name = "FoodState"
			emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
			emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 0.6) })
			emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
			emitter.Lifetime = NumberRange.new(1, 1.6)
			emitter.SpreadAngle = Vector2.new(15, 15)
			emitter.EmissionDirection = Enum.NormalId.Top
			emitter.Parent = item
			fx = emitter
		end
		if fx then
			local cfg = state and FOOD_FX[state]
			fx.Enabled = cfg ~= nil
			if cfg then
				fx.Color = ColorSequence.new(cfg.Color)
				fx.Rate = cfg.Rate
				fx.Speed = NumberRange.new(cfg.Speed)
			end
		end
	end
	local look = LOOKS[item:GetAttribute("ItemKind")]
	if look then
		if item:GetAttribute("Spoiled") == true then
			item.Color = look.Color:Lerp(SPOILED_TINT, 0.7)
		elseif item:GetAttribute("Warm") == true then
			item.Color = look.Color:Lerp(WARM_TINT, 0.45)
		else
			item.Color = look.Color
		end
	end
	local prompt = item:FindFirstChild("PickupPrompt")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.ObjectText = Carry.itemLabel(item, Config)
	end
end

-- Items that go into the inventory (Config.Items.Kinds[...].Inventory): an E "Pick up" prompt on
-- the item root (keyboard only: the left mouse button carries). InventoryServer handles it.
-- Adds it once; returns the prompt.
function ItemServer.addPickupPrompt(root: BasePart): ProximityPrompt
	local existing = root:FindFirstChild("PickupPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ObjectText = Carry.itemLabel(root, Config)
	prompt.ActionText = "Pick up"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = Config.Inventory.PickupRange
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = false
	prompt.Parent = root
	return prompt
end

-- A mop or its cloth that wiped a toxic puddle (Contaminated) glows like a dirty suit; dark inside
-- a contamination container (Shielded) and once clean. Call it when either attribute changes.
function ItemServer.setContaminationGlow(item: BasePart)
	local hot = item:GetAttribute("Contaminated") == true and item:GetAttribute("Shielded") ~= true
	local light = item:FindFirstChild("RadiationGlow")
	if hot and light == nil then
		local glow = Instance.new("PointLight")
		glow.Name = "RadiationGlow"
		glow.Color = GLOW_COLOR
		glow.Brightness = 2
		glow.Range = Config.Radiation.SuitEmitRange
		glow.Parent = item
	elseif not hot and light then
		light:Destroy()
	end
end

local STICK_COLOR = Color3.fromRGB(150, 110, 70)
local CLOTH_COLOR = Color3.fromRGB(200, 200, 190)
local DIRTY_CLOTH_COLOR = Color3.fromRGB(150, 190, 90)
local STICK_SIZE = Vector3.new(5, 0.3, 0.3) -- a cylinder: its length along X

-- The mop: a wooden stick (the root, along X) with a cloth head at its -X end (the bottom when
-- held upright). usesLeft: puddles it still cleans (default: a new mop, Config.Puddles.MopDurability).
-- contaminated: it wiped a toxic puddle (glows, its cloth is toxic waste).
-- template: its look (default: ServerStorage.ItemModels.Mop; its Cloth part takes the head's colour).
function ItemServer.makeMop(cframe: CFrame, usesLeft: number?, contaminated: boolean?, template: Model?): Model
	local model = Instance.new("Model")
	model.Name = "Mop"
	local stick = Instance.new("Part")
	stick.Name = "Stick"
	stick.Shape = Enum.PartType.Cylinder
	stick.Size = STICK_SIZE
	stick.CFrame = cframe
	stick.Color = STICK_COLOR
	stick.Material = Enum.Material.Wood
	stick:SetAttribute("ItemKind", "Mop")
	stick:SetAttribute("Uses", if type(usesLeft) == "number" then usesLeft else Config.Puddles.MopDurability)
	if contaminated then
		stick:SetAttribute("Contaminated", true)
	end
	stick.Parent = model
	local head = Instance.new("Part")
	head.Name = "MopHead"
	head.Size = Vector3.new(0.6, 0.8, 1.6)
	head.CFrame = cframe * CFrame.new(-STICK_SIZE.X / 2 - 0.3, 0, 0)
	head.Color = if contaminated then DIRTY_CLOTH_COLOR else CLOTH_COLOR
	head.Material = Enum.Material.Fabric
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = stick
	weld.Part1 = head
	weld.Parent = head
	model.PrimaryPart = stick
	if ItemServer.dressItem(stick, template or ItemServer.itemTemplate("Mop"), { head }) then
		local cloth = stick.Look:FindFirstChild("Cloth")
		if cloth and cloth:IsA("BasePart") then
			cloth.Color = head.Color
		end
	end
	ItemServer.setContaminationGlow(stick)
	ItemServer.addPickupPrompt(stick)
	return model
end

-- A mop that just wiped a toxic puddle: contaminated for good (its head turns green, it glows).
function ItemServer.contaminateMop(root: BasePart)
	root:SetAttribute("Contaminated", true)
	local head = root.Parent and root.Parent:FindFirstChild("MopHead")
	if head and head:IsA("BasePart") then
		head.Color = DIRTY_CLOTH_COLOR
	end
	local look = root:FindFirstChild("Look")
	local cloth = look and look:FindFirstChild("Cloth")
	if cloth and cloth:IsA("BasePart") then
		cloth.Color = DIRTY_CLOTH_COLOR
	end
	ItemServer.setContaminationGlow(root)
end

-- What is left of a broken mop: the stick (always general waste)...
function ItemServer.makeMopStick(cframe: CFrame): BasePart
	local stick = Instance.new("Part")
	stick.Name = "MopStick"
	stick.Shape = Enum.PartType.Cylinder
	stick.Size = STICK_SIZE
	stick.CFrame = cframe
	stick.Color = STICK_COLOR
	stick.Material = Enum.Material.Wood
	stick:SetAttribute("ItemKind", "MopStick")
	return stick
end

-- ...and the cloth: general waste, or toxic waste (glowing) if the mop wiped a toxic puddle.
function ItemServer.makeMopCloth(cframe: CFrame, contaminated: boolean): BasePart
	local cloth = Instance.new("Part")
	cloth.Name = "MopCloth"
	cloth.Size = Vector3.new(1.6, 0.3, 1.2)
	cloth.CFrame = cframe
	cloth.Color = if contaminated then DIRTY_CLOTH_COLOR else CLOTH_COLOR
	cloth.Material = Enum.Material.Fabric
	cloth:SetAttribute("ItemKind", "MopCloth")
	if contaminated then
		cloth:SetAttribute("Contaminated", true)
	end
	ItemServer.setContaminationGlow(cloth)
	return cloth
end

-- Any good from the ordering terminal (an entry of Config.Shop.Catalog) as a real item.
-- template: the item's look (default: ServerStorage.ItemModels[kind]).
function ItemServer.makeShopItem(entry: any, cframe: CFrame, template: Model?): Instance
	local kind = entry.Item
	if kind == "FuelRod" then
		return ItemServer.makeRod(cframe, false, entry.FuelType)
	elseif kind == "Mop" then
		return ItemServer.makeMop(cframe)
	elseif kind == "HazmatSuit" then
		return ItemServer.makeSuit(cframe, 0, template) -- a new, clean suit
	end
	if Config.Items.Kinds[kind] and Config.Items.Kinds[kind].Capacity then
		return ItemServer.makeContainer(kind, cframe)
	end
	local look = LOOKS[kind] or LOOKS.Tablets
	local item = Instance.new("Part")
	item.Name = kind
	item.Size = look.Size
	item.Shape = look.Shape or Enum.PartType.Block
	item.Color = look.Color
	item.Material = look.Material
	item.CFrame = cframe
	item:SetAttribute("ItemKind", kind)
	-- food that spoils: fresh for Config.Kitchen.Spoil.FreshSeconds (KitchenServer counts it down)
	if Kitchen.isPerishable(kind, Config.Kitchen) then
		item:SetAttribute("Perishable", true)
		item:SetAttribute("FreshLeft", Config.Kitchen.Spoil.FreshSeconds)
		CollectionService:AddTag(item, "Perishable")
	end
	-- fire extinguisher: a full charge and a powder spray from its nozzle (off until used)
	if kind == "FireExtinguisher" then
		item:SetAttribute("Charge", Config.Extinguisher.Capacity)
		local nozzle = Instance.new("Attachment")
		nozzle.Name = "Nozzle"
		nozzle.Position = Vector3.new(item.Size.X / 2 - 0.2, 0, -item.Size.Z / 2)
		nozzle.Parent = item
		local spray = Instance.new("ParticleEmitter")
		spray.Name = "Spray"
		spray.Enabled = false
		spray.EmissionDirection = Enum.NormalId.Front -- forward, where the holder looks
		spray.Texture = "rbxasset://textures/particles/smoke_main.dds" -- a powder cloud, not sparkles
		spray.Color = ColorSequence.new(Color3.fromRGB(215, 218, 222))
		spray.LightEmission = 0
		spray.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 4.5) })
		spray.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.7, 0.5), NumberSequenceKeypoint.new(1, 1) })
		spray.Rotation = NumberRange.new(0, 360)
		spray.RotSpeed = NumberRange.new(-60, 60)
		spray.Lifetime = NumberRange.new(0.6, 0.9)
		spray.Speed = NumberRange.new(14, 18)
		spray.SpreadAngle = Vector2.new(12, 12)
		spray.Rate = 80
		spray.Drag = 2
		spray.Parent = nozzle
	end
	-- medicine, food and tools: E picks them up into the inventory (F / right mouse button use them there)
	if Inventory.isPickable(kind, Config.Items.Kinds) then
		ItemServer.addPickupPrompt(item)
	end
	ItemServer.dressItem(item, template or ItemServer.itemTemplate(kind))
	return item
end

-- What is left of an eaten banana: slippery when lying on the floor.
function ItemServer.makePeel(cframe: CFrame): BasePart
	local peel = Instance.new("Part")
	peel.Name = "BananaPeel"
	peel.Size = Vector3.new(1.2, 0.15, 1.2)
	peel.Color = Color3.fromRGB(230, 200, 60)
	peel.Material = Enum.Material.SmoothPlastic
	peel.CFrame = cframe
	peel:SetAttribute("ItemKind", "BananaPeel")
	return peel
end

-- Every item root in the world, each once: loose items in the folder (a model item counts by its
-- root), map items still there, and items inside containers (they live in the container's model,
-- which may itself be in the folder).
function ItemServer.collectItems(
	folder: Instance,
	mapItems: { [BasePart]: any },
	containerOf: { [BasePart]: any }
): { BasePart }
	local all, seen = {}, {}
	local function add(root: BasePart?)
		if root and root.Parent and not seen[root] then
			seen[root] = true
			table.insert(all, root)
		end
	end
	for _, child in folder:GetChildren() do
		add(ItemServer.findItemRoot(child))
	end
	for root in mapItems do
		add(root)
	end
	for item in containerOf do
		add(item)
	end
	return all
end

-- A contamination container shields what is inside it (Config.Items.Kinds[...].Shielded).
function ItemServer.shieldsContents(kind: any): boolean
	local kindCfg = type(kind) == "string" and Config.Items.Kinds[kind]
	return kindCfg ~= nil and kindCfg ~= false and kindCfg.Shielded == true
end

-- Invisible map parts with a SpawnItem attribute: that item appears there every round.
function ItemServer.findSpawnMarkers(folder: Instance?): { { Part: BasePart, Kind: string } }
	local markers = {}
	if folder == nil then
		return markers
	end
	for _, d in folder:GetDescendants() do
		local kind = d:GetAttribute("SpawnItem")
		if d:IsA("BasePart") and ItemServer.isItemKind(kind) then
			table.insert(markers, { Part = d, Kind = kind :: string })
		end
	end
	return markers
end

function ItemServer.setSuitGlow(suit: BasePart)
	local hot = Radiation.isEmitting(suit:GetAttribute("Radiation"), Config.Radiation)
		and suit:GetAttribute("Shielded") ~= true -- dark inside a contamination container
	local light = suit:FindFirstChild("RadiationGlow")
	if hot and light == nil then
		local glow = Instance.new("PointLight")
		glow.Name = "RadiationGlow"
		glow.Color = GLOW_COLOR
		glow.Brightness = 2
		glow.Range = Config.Radiation.SuitEmitRange
		glow.Parent = suit
	elseif not hot and light then
		light:Destroy()
	end
end

-- A dead character becomes a carryable item: the ItemKind goes on its root part, which also
-- becomes the model's PrimaryPart (R6 characters start with the Head), so clicking any limb finds
-- it and the whole body is outlined and carried. A revive loads a fresh character without it.
function ItemServer.markBody(root: BasePart?)
	if root == nil then
		return
	end
	local character = root.Parent
	if character and character:IsA("Model") then
		character.PrimaryPart = root
	end
	root:SetAttribute("ItemKind", "Body")
end

-- A folded hazmat suit; it remembers its radiation and can be worn (E).
function ItemServer.makeSuit(cframe: CFrame, radiation: number, template: Model?): BasePart
	local suit = Instance.new("Part")
	suit.Name = "HazmatSuit"
	suit.Size = Vector3.new(2.2, 0.6, 1.6)
	suit.CFrame = cframe
	suit.Color = SUIT_COLOR
	suit.Material = Enum.Material.Fabric
	suit:SetAttribute("ItemKind", "HazmatSuit")
	suit:SetAttribute("Radiation", radiation)
	ItemServer.setSuitGlow(suit)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "WearPrompt"
	prompt.ObjectText = "Hazmat suit"
	prompt.ActionText = "Wear"
	prompt.MaxActivationDistance = Config.Radiation.UseRange
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = false -- the left mouse button grabs items; wearing is E only
	prompt.Parent = suit
	ItemServer.dressItem(suit, template or ItemServer.itemTemplate("HazmatSuit"))
	return suit
end

local function assemblyParts(root: BasePart): { BasePart }
	local parts = { root }
	local model = root.Parent
	if model and model:IsA("Model") and model.PrimaryPart == root then
		parts = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
			end
		end
	end
	return parts
end

local function setGroup(root: BasePart, group: string)
	for _, part in assemblyParts(root) do
		part.CollisionGroup = group
	end
end

-- The box of an item: the model's bounding box for model items, the part itself otherwise.
local function boxOf(root: BasePart): (CFrame, Vector3)
	local model = root.Parent
	if model and model:IsA("Model") and model.PrimaryPart == root then
		return model:GetBoundingBox()
	end
	return root.CFrame, root.Size
end

local function setupCollisionGroups()
	for _, group in { HELD_GROUP, PLAYER_GROUP } do
		if not PhysicsService:IsCollisionGroupRegistered(group) then
			PhysicsService:RegisterCollisionGroup(group)
		end
	end
	-- a held item does not push its holder (or anyone else) around
	PhysicsService:CollisionGroupSetCollidable(HELD_GROUP, PLAYER_GROUP, false)
	local function tag(character: Model)
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") then
				d.CollisionGroup = PLAYER_GROUP
			end
		end
		character.DescendantAdded:Connect(function(d)
			if d:IsA("BasePart") then
				d.CollisionGroup = PLAYER_GROUP
			end
		end)
	end
	local function watch(player: Player)
		if player.Character then
			tag(player.Character)
		end
		player.CharacterAdded:Connect(tag)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

function ItemServer.start(): Api
	local cfg = Config.Items
	local remote = ReplicatedStorage.Remotes.CarryEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	setupCollisionGroups()

	local base = workspace:WaitForChild("Ship", 10) or workspace
	local folder = Instance.new("Folder")
	folder.Name = "Items"
	folder.Parent = base
	-- items kept in personal lockers: out of the world (no physics, no radiation), not destroyed
	local stored = Instance.new("Folder")
	stored.Name = "StoredItems"
	stored.Parent = ServerStorage

	local holders: { [BasePart]: Player } = {}
	local held: { [Player]: BasePart } = {}
	local contents: { [BasePart]: { [number]: BasePart } } = {} -- container -> slot -> item
	local containerOf: { [BasePart]: BasePart } = {} -- item -> container
	local mapItems: { [BasePart]: CFrame } = {} -- map item -> home pivot
	local bodies: { [BasePart]: true } = {} -- dead players' bodies (root parts), carried in place

	-- map items (the suit bin) are built in Studio under Ship.Rooms
	local rooms = base:FindFirstChild("Rooms")
	if rooms then
		for _, d in rooms:GetDescendants() do
			if d:IsA("Model") then
				local primary = d.PrimaryPart
				if primary and ItemServer.isItemKind(primary:GetAttribute("ItemKind")) then
					mapItems[primary] = d:GetPivot()
					for _, part in assemblyParts(primary) do
						part.Anchored = false
					end
				end
			end
		end
	end

	local function isContainer(root: BasePart): boolean
		local kind = Config.Items.Kinds[root:GetAttribute("ItemKind")]
		return kind ~= nil and kind.Capacity ~= nil
	end

	local function list(): { BasePart }
		return ItemServer.collectItems(folder, mapItems, containerOf)
	end

	local function isOurs(root: BasePart): boolean
		return root:IsDescendantOf(folder)
			or mapItems[root] ~= nil
			or containerOf[root] ~= nil
			or (bodies[root] ~= nil and root:IsDescendantOf(workspace))
	end

	local function takeOut(item: BasePart)
		local container = containerOf[item]
		if container == nil then
			return
		end
		containerOf[item] = nil
		local slots = contents[container]
		if slots then
			for index, other in slots do
				if other == item then
					slots[index] = nil
				end
			end
		end
		local weld = item:FindFirstChild("ContainerWeld")
		if weld then
			weld:Destroy()
		end
		item.CanCollide = true
		item.Massless = false
		item:SetAttribute("InContainer", nil)
		item:SetAttribute("Shielded", nil) -- out of a contamination container: it radiates again
		item.Parent = folder
	end

	local function putIn(container: BasePart, item: BasePart): boolean
		local capacity = Config.Items.Kinds[container:GetAttribute("ItemKind")].Capacity
		local slots = contents[container] or {}
		contents[container] = slots
		local count = 0
		for _ in slots do
			count += 1
		end
		if not Carry.containerAccepts(count, capacity, isContainer(item)) then
			return false
		end
		local index = 1
		while slots[index] do
			index += 1
		end
		local cframe, size = boxOf(container)
		slots[index] = item
		containerOf[item] = container
		item.CanCollide = false
		item.Massless = true
		item.CFrame = cframe * CFrame.new(Carry.containerSlotOffset(index, size)) * (item.CFrame - item.Position)
		local weld = Instance.new("WeldConstraint")
		weld.Name = "ContainerWeld"
		weld.Part0 = container
		weld.Part1 = item
		weld.Parent = item
		item:SetAttribute("InContainer", true)
		-- a contamination container shields it: no radiation, no glow (RadiationServer / setSuitGlow)
		item:SetAttribute("Shielded", if ItemServer.shieldsContents(container:GetAttribute("ItemKind")) then true else nil)
		item.Parent = container.Parent and container.Parent:IsA("Model") and container.Parent or folder
		return true
	end

	local function removeAligners(root: BasePart)
		for _, name in { "CarryAttachment", "CarryAlign", "CarryOrient" } do
			local object = root:FindFirstChild(name)
			if object then
				object:Destroy()
			end
		end
	end

	local function release(player: Player)
		local root = held[player]
		if root == nil then
			return
		end
		held[player] = nil
		holders[root] = nil
		player:SetAttribute("CarryingHeavy", nil)
		if root.Parent == nil then
			return
		end
		root:SetAttribute("Holder", nil)
		root:SetAttribute("LastHolder", player.UserId) -- who dropped it (personal lockers)
		removeAligners(root)
		if bodies[root] then
			-- a body: back to a player body, moved by the server so everyone sees it lie the same way
			setGroup(root, PLAYER_GROUP)
			if root:CanSetNetworkOwnership() then
				root:SetNetworkOwner(nil)
			end
		else
			setGroup(root, "Default")
			if root:CanSetNetworkOwnership() then
				root:SetNetworkOwnershipAuto()
			end
		end
		-- dropped over an open container: it goes in (never a body)
		if not isContainer(root) and Carry.canStore(root:GetAttribute("ItemKind"), Config.Items.Kinds) then
			for _, container in list() do
				if container ~= root and isContainer(container) and holders[container] == nil then
					local cframe, size = boxOf(container)
					if Carry.isOverOpening(cframe, size, root.Position, cfg) then
						if putIn(container, root) then
							break
						else
							notice:FireClient(player, "The container is full")
						end
					end
				end
			end
		end
	end

	local function grab(player: Player, root: BasePart)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
			return
		end
		local cframe, size = boxOf(root)
		local closest = cframe:PointToWorldSpace(
			Vector3.new(
				math.clamp(cframe:PointToObjectSpace(rootPart.Position).X, -size.X / 2, size.X / 2),
				math.clamp(cframe:PointToObjectSpace(rootPart.Position).Y, -size.Y / 2, size.Y / 2),
				math.clamp(cframe:PointToObjectSpace(rootPart.Position).Z, -size.Z / 2, size.Z / 2)
			)
		)
		local decision = Carry.canGrab(holders[root], held[player] ~= nil, (closest - rootPart.Position).Magnitude, cfg)
		if decision ~= "Ok" then
			return
		end
		takeOut(root)
		root:SetAttribute("OnRack", nil)
		root:SetAttribute("OnMount", nil) -- taken off the wall mount
		for _, part in assemblyParts(root) do
			part.Anchored = false
		end
		holders[root] = player
		held[player] = root
		root:SetAttribute("Holder", player.UserId)
		setGroup(root, HELD_GROUP)

		local attachment = Instance.new("Attachment")
		attachment.Name = "CarryAttachment"
		attachment.Parent = root
		local align = Instance.new("AlignPosition")
		align.Name = "CarryAlign"
		align.Mode = Enum.PositionAlignmentMode.OneAttachment
		align.Attachment0 = attachment
		align.Position = root.Position
		align.MaxForce = 1e6
		align.Responsiveness = 35
		align.Parent = root
		-- held by one point: a body dangles and swings, everything else turns with the holder
		if not Carry.dangles(root:GetAttribute("ItemKind"), Config.Items.Kinds) then
			local orient = Instance.new("AlignOrientation")
			orient.Name = "CarryOrient"
			orient.Mode = Enum.OrientationAlignmentMode.OneAttachment
			orient.Attachment0 = attachment
			orient.CFrame = root.CFrame - root.Position
			orient.MaxTorque = 1e6
			orient.Responsiveness = 25
			orient.Parent = root
		end

		if root:CanSetNetworkOwnership() then
			root:SetNetworkOwner(player)
		end
		local kind = Config.Items.Kinds[root:GetAttribute("ItemKind")]
		if kind and kind.Heavy then
			player:SetAttribute("CarryingHeavy", true)
		end
	end

	RemoteGuard.connect(remote, function(player: Player, action: any, target: any)
		if action == "Grab" and typeof(target) == "Instance" then
			local root = ItemServer.findItemRoot(target)
			if root and isOurs(root) then
				grab(player, root)
			end
		elseif action == "Release" then
			release(player)
		end
	end)

	-- dying or leaving drops what you hold
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			release(player)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(release)

	-- the server checks every held item: still there, and still near its holder
	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			for player, root in held do
				local character = player.Character
				local rootPart = character and character:FindFirstChild("HumanoidRootPart")
				local position = if rootPart and rootPart:IsA("BasePart") then rootPart.Position else nil
				if root.Parent == nil or not Carry.isHoldValid(root.Position, position, cfg) then
					release(player)
				end
			end
		end
	end)

	local function destroyItem(root: BasePart)
		local holder = holders[root]
		if holder then
			release(holder)
		end
		takeOut(root)
		local slots = contents[root]
		if slots then
			for _, item in slots do
				containerOf[item] = nil
				item:Destroy()
			end
			contents[root] = nil
		end
		local model = root.Parent
		if model and model:IsA("Model") and model.PrimaryPart == root then
			model:Destroy()
		else
			root:Destroy()
		end
	end

	-- items that appear at the start of every round (e.g. the contamination container in
	-- decontamination): invisible marker parts with a SpawnItem attribute
	local markers = ItemServer.findSpawnMarkers(rooms)
	local startMakers: { () -> Instance } = {} -- items placed by code (addStartItem), e.g. the mop
	-- placed exactly (e.g. hanging on the wall mount): anchored until someone grabs it
	local function placeAnchored(item: Instance)
		for _, part in (if item:IsA("BasePart") then { item } else item:GetDescendants()) :: { Instance } do
			if part:IsA("BasePart") then
				part.Anchored = true
			end
		end
		item.Parent = folder
	end
	local function spawnStartItems()
		for _, marker in markers do
			local item: Instance = if marker.Kind == "FuelRod"
				then ItemServer.makeRod(marker.Part.CFrame, false)
				elseif Config.Items.Kinds[marker.Kind].Capacity then ItemServer.makeContainer(marker.Kind, marker.Part.CFrame)
				else ItemServer.makeShopItem({ Item = marker.Kind }, marker.Part.CFrame)
			placeAnchored(item)
		end
		for _, make in startMakers do
			placeAnchored(make())
		end
	end
	for _, marker in markers do
		marker.Part.Transparency = 1
		marker.Part.CanCollide = false
		marker.Part.CanQuery = false
		marker.Part.CanTouch = false
	end
	spawnStartItems()

	-- a dead player's body: carried like an item where it lies (it stays in the character model).
	-- Revived, a new round or the player leaving removes the character: whoever holds it lets go.
	local function addBody(root: BasePart)
		if bodies[root] then
			return
		end
		ItemServer.markBody(root)
		bodies[root] = true
		local connection: RBXScriptConnection? = nil
		connection = root.AncestryChanged:Connect(function()
			if root:IsDescendantOf(workspace) then
				return
			end
			local holder = holders[root]
			if holder then
				release(holder)
			end
			bodies[root] = nil
			if connection then
				connection:Disconnect()
			end
		end)
	end

	return {
		addBody = addBody,
		folder = folder,
		spawn = function(item: BasePart): BasePart
			item.Parent = folder
			return item
		end,
		list = list,
		stashed = function(): { BasePart }
			return ItemServer.collectItems(stored, {}, {})
		end,
		owns = isOurs,
		holderOf = function(root: BasePart): Player?
			return holders[root]
		end,
		heldBy = function(player: Player): BasePart?
			return held[player]
		end,
		release = release,
		destroyItem = destroyItem,
		-- the items inside a container (empty for anything else)
		putIn = putIn,
		contentsOf = function(container: BasePart): { BasePart }
			local list = {}
			for _, item in contents[container] or {} do
				table.insert(list, item)
			end
			return list
		end,
		-- takes an item out of the world without destroying it (a personal locker keeps it);
		-- false for map items and containers with things inside
		stash = function(root: BasePart): boolean
			if mapItems[root] ~= nil or (contents[root] and next(contents[root]) ~= nil) then
				return false
			end
			if not Carry.canStore(root:GetAttribute("ItemKind"), Config.Items.Kinds) then
				return false -- a body never leaves the world
			end
			local holder = holders[root]
			if holder then
				release(holder)
			end
			takeOut(root)
			removeAligners(root)
			root:SetAttribute("Holder", nil)
			root:SetAttribute("LastHolder", nil)
			root:SetAttribute("OnRack", nil)
			local model = root.Parent
			local instance: Instance = if model and model:IsA("Model") and model.PrimaryPart == root then model else root
			instance.Parent = stored
			return true
		end,
		-- puts a stashed item back into the world at `cframe`, straight into the player's hands;
		-- false when their hands are full (or they cannot hold it), the item then stays stashed
		give = function(player: Player, root: BasePart, cframe: CFrame): boolean
			if held[player] ~= nil then
				return false
			end
			local model = root.Parent
			local instance: Instance = if model and model:IsA("Model") and model.PrimaryPart == root then model else root
			if instance:IsA("Model") then
				instance:PivotTo(cframe)
			else
				(instance :: BasePart).CFrame = cframe
			end
			instance.Parent = folder
			grab(player, root)
			if held[player] ~= root then
				instance.Parent = stored
				return false
			end
			remote:FireClient(player, "Given", root) -- the client floats it like one it grabbed
			return true
		end,
		-- puts a stashed item back into the world, lying free at `cframe` (the microwave's tray)
		place = function(root: BasePart, cframe: CFrame)
			local model = root.Parent
			local instance: Instance = if model and model:IsA("Model") and model.PrimaryPart == root then model else root
			if instance:IsA("Model") then
				instance:PivotTo(cframe)
			else
				(instance :: BasePart).CFrame = cframe
			end
			instance.Parent = folder
		end,
		resetRound = function()
			for player in held do
				release(player)
			end
			for container, slots in contents do
				for _, item in slots do
					containerOf[item] = nil
					item:Destroy()
				end
				contents[container] = nil
			end
			folder:ClearAllChildren()
			spawnStartItems()
			for root, home in mapItems do
				local model = root.Parent
				if model and model:IsA("Model") then
					model:PivotTo(home)
					for _, part in assemblyParts(root) do
						part.AssemblyLinearVelocity = Vector3.zero
						part.AssemblyAngularVelocity = Vector3.zero
					end
				end
			end
		end,
		addStartItem = function(make: () -> Instance)
			table.insert(startMakers, make)
			placeAnchored(make())
		end,
	}
end

return ItemServer
