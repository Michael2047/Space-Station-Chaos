--!strict
-- Fires on the server. Only a breakdown starts one: when a system in Config.Fire.Systems breaks
-- (its Fault attribute in FacilityState turns true), a fire starts on the broken map object (the
-- tripped breaker, the broken server rack, the wire panel, the ventilation unit) with the chance
-- Shared.Fire.chance gives for the day. Never in the training shift. One fire per system at a time.
-- A fire burns until it is put out with a fire extinguisher (ExtinguisherServer's `sprayed`:
-- PutOutSeconds of powder; left alone it grows back). Repairing the system does not put it out.
-- Everyone within BurnRange of the burning object takes DamagePerSecond (a hazmat suit does not help).
-- Everyone gets an alarm (Remotes.Notice) when it starts and when it is put out.
-- FacilityState attributes (clients only read them; the minimap marks fires with them):
--   Fire_<Id>    true while the system's fire burns
--   FireAt_<Id>  which of the system's Targets burns (its number)
-- The fires live in Workspace.Fires: an invisible box over the burning object with flames,
-- embers, smoke, a warm flickering light and a crackling loop. Rules: Shared.Fire.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Fire = require(ReplicatedStorage.Shared.Fire)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Palette = require(ReplicatedStorage.Shared.Palette)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)

-- the look at full strength (setIntensity scales it down while it is being put out)
local FLAME_RATE = 72 -- per 4x4 studs of floor under the fire
local EMBER_RATE = 15
local SMOKE_RATE = 10
local LIGHT_BRIGHTNESS = 2.5
local LIGHT_RANGE = 16
local MIN_LOOK = 0.15 -- a fire almost out still shows a little flame
local MIN_SIZE = 1 -- studs: a flat wall panel still gets a body for the flames to come out of
local PADDING = 2 -- studs the fire's box is bigger than the object (1 on every side): flames born in
-- that shell show in front of the object (the ones inside it are hidden by its own walls)

export type DayApi = { isRunning: () -> boolean, dayStarted: RBXScriptSignal, getDay: () -> number }
export type ExtinguisherApi = { sprayed: RBXScriptSignal }

type Burning = {
	System: Fire.System,
	Part: BasePart,
	Box: CFrame,
	Size: Vector3,
	Strength: number,
	LastSprayed: number,
	Sprayer: Player?,
}

local FireServer = {}

-- The instance at a dotted path under root ("Rooms.PowerRoom.Props.BreakerT1"), nil if missing.
function FireServer.resolve(root: Instance?, path: string): Instance?
	local current = root
	for name in path:gmatch("[^%.]+") do
		if current == nil then
			return nil
		end
		current = current:FindFirstChild(name)
	end
	return current
end

-- Where and how big the burning object is: a part's own box, a model's bounding box.
function FireServer.boxOf(instance: Instance?): (CFrame?, Vector3?)
	if instance == nil then
		return nil, nil
	end
	if instance:IsA("BasePart") then
		return instance.CFrame, instance.Size
	end
	if instance:IsA("Model") and instance:FindFirstChildWhichIsA("BasePart", true) then
		local cframe, size = instance:GetBoundingBox()
		return cframe, size
	end
	return nil, nil
end

local function emitter(name: string, props: { [string]: any }, parent: Instance): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = name
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

-- The fire's body: an invisible box round the burning object that nothing touches, with chunky
-- flames in the station's palette (yellow -> orange -> red) all round it, embers, dark smoke and a
-- warm light.
function FireServer.makeFire(cframe: CFrame, size: Vector3): BasePart
	local part = Instance.new("Part")
	part.Name = "Fire"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(
		math.max(size.X, MIN_SIZE) + PADDING,
		math.max(size.Y, MIN_SIZE) + PADDING,
		math.max(size.Z, MIN_SIZE) + PADDING
	)
	part.CFrame = cframe
	local floor = math.max(1, part.Size.X * part.Size.Z / 16)
	part:SetAttribute("FlameRate", FLAME_RATE * floor)

	emitter("Flames", {
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Palette.HazardYellow),
			ColorSequenceKeypoint.new(0.5, Palette.RustOrange),
			ColorSequenceKeypoint.new(1, Palette.AlarmRed),
		}),
		LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3.2), NumberSequenceKeypoint.new(0.6, 2.4), NumberSequenceKeypoint.new(1, 0.6) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, 0.15), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.6, 1),
		Speed = NumberRange.new(3, 6),
		SpreadAngle = Vector2.new(10, 10),
		Rotation = NumberRange.new(-20, 20),
		RotSpeed = NumberRange.new(-40, 40),
		EmissionDirection = Enum.NormalId.Top,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Rate = FLAME_RATE * floor,
	}, part)
	emitter("Embers", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Palette.HazardYellow),
		LightEmission = 1,
		Size = NumberSequence.new(0.25),
		Lifetime = NumberRange.new(0.8, 1.4),
		Speed = NumberRange.new(5, 9),
		SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(0, 2, 0),
		EmissionDirection = Enum.NormalId.Top,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Rate = EMBER_RATE,
	}, part)
	emitter("Smoke", {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Palette.Graphite),
		LightEmission = 0,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 7) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(2, 3),
		Speed = NumberRange.new(3, 5),
		SpreadAngle = Vector2.new(15, 15),
		RotSpeed = NumberRange.new(-30, 30),
		EmissionDirection = Enum.NormalId.Top,
		Rate = SMOKE_RATE,
	}, part)
	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = Palette.RustOrange
	light.Brightness = LIGHT_BRIGHTNESS
	light.Range = LIGHT_RANGE
	light.Shadows = true
	light.Parent = part
	return part
end

-- 0..1: the flames and the light shrink while the fire is being put out; 0 = out.
function FireServer.setIntensity(part: BasePart, k: number)
	local on = k > 0
	local look = if on then math.max(k, MIN_LOOK) else 0
	local flames = part:FindFirstChild("Flames") :: ParticleEmitter?
	if flames then
		local full = part:GetAttribute("FlameRate")
		flames.Rate = (if type(full) == "number" then full else FLAME_RATE) * look
	end
	local embers = part:FindFirstChild("Embers") :: ParticleEmitter?
	if embers then
		embers.Rate = EMBER_RATE * look
	end
	local smoke = part:FindFirstChild("Smoke") :: ParticleEmitter?
	if smoke then
		smoke.Rate = SMOKE_RATE * (if on then 1 else 0) -- the smoke stays until it is out
	end
	local glow = part:FindFirstChild("Glow") :: PointLight?
	if glow then
		glow.Enabled = on
		glow.Brightness = LIGHT_BRIGHTNESS * look
	end
end

function FireServer.start(day: DayApi, extinguisher: ExtinguisherApi)
	local cfg = Config.Fire
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local rng = Random.new()
	local base = workspace:WaitForChild("Ship", 10)

	local folder = Instance.new("Folder")
	folder.Name = "Fires"
	folder.Parent = workspace

	local burning: { [string]: Burning } = {} -- system id -> its fire

	local function putOut(id: string, byPlayer: Player?)
		local fire = burning[id]
		if fire == nil then
			return
		end
		burning[id] = nil
		SoundServer.stopLoop(fire.Part, "Fire")
		fire.Part:Destroy()
		facility:SetAttribute(Fire.attribute(id), nil)
		facility:SetAttribute(Fire.indexAttribute(id), nil)
		if byPlayer then
			notice:FireAllClients("Fire put out by " .. byPlayer.DisplayName)
		end
	end

	local function ignite(system: Fire.System, index: any)
		local path = Fire.targetPath(system, index)
		local target = path and FireServer.resolve(base, path)
		local box, size = FireServer.boxOf(target)
		if box == nil or size == nil then
			warn("[Fire] nothing to burn at " .. tostring(path))
			return
		end
		local part = FireServer.makeFire(box, size)
		part.Parent = folder
		burning[system.Id] = {
			System = system,
			Part = part,
			Box = box,
			Size = size,
			Strength = cfg.PutOutSeconds,
			LastSprayed = -math.huge,
			Sprayer = nil,
		}
		SoundServer.loop(part, "Fire")
		facility:SetAttribute(Fire.indexAttribute(system.Id), if type(index) == "number" then index else nil)
		facility:SetAttribute(Fire.attribute(system.Id), true)
		notice:FireAllClients(Fire.alertText(system))
	end

	-- a breakdown: maybe a fire on the broken object
	for _, system in cfg.Systems :: { Fire.System } do
		local fault = system.Fault
		if fault == nil then
			continue
		end
		facility:GetAttributeChangedSignal(fault):Connect(function()
			if facility:GetAttribute(fault) ~= true then
				return
			end
			task.wait() -- the breakdown sets which object broke (IndexAttribute) right after the fault
			if facility:GetAttribute(fault) ~= true or burning[system.Id] or GameMode.tutorial() or not day.isRunning() then
				return
			end
			if Fire.shouldIgnite(day.getDay(), rng:NextNumber(), cfg) then
				ignite(system, if system.IndexAttribute then facility:GetAttribute(system.IndexAttribute) else nil)
			end
		end)
	end

	-- the powder: every tick of spraying, from the nozzle to where it ends
	extinguisher.sprayed:Connect(function(player: Player, from: Vector3, to: Vector3)
		local now = os.clock()
		for _, fire in burning do
			if Fire.sprayHits(from, to, fire.Box, fire.Size, cfg) then
				fire.LastSprayed = now
				fire.Sprayer = player
			end
		end
	end)

	-- a new round starts without fires
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			for id in burning do
				putOut(id, nil)
			end
		end
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(cfg.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			if next(burning) == nil or not day.isRunning() then
				continue
			end

			for id, fire in burning do
				local sprayed = now - fire.LastSprayed <= cfg.SprayGraceSeconds
				fire.Strength = Fire.step(fire.Strength, sprayed, dt, cfg)
				if Fire.isOut(fire.Strength) then
					local sprayer = fire.Sprayer
					putOut(id, if sprayer and sprayer.Parent == Players then sprayer else nil)
				else
					FireServer.setIntensity(fire.Part, Fire.intensity(fire.Strength, cfg))
					-- a flicker: the light breathes a little every tick
					local glow = fire.Part:FindFirstChild("Glow") :: PointLight?
					if glow then
						glow.Brightness *= 0.85 + rng:NextNumber() * 0.3
					end
				end
			end

			-- burns: once a tick, however many fires are near
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if root and root:IsA("BasePart") and humanoid and Reach.isAlive(character) then
					for _, fire in burning do
						if Fire.burns(root.Position, fire.Box, fire.Size, cfg) then
							humanoid:TakeDamage(Fire.damage(dt, cfg))
							break
						end
					end
				end
			end
		end
	end)
end

return FireServer
