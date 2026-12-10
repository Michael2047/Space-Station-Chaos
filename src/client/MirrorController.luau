--!strict
-- The washroom mirror's fake reflection (client only, nothing to cheat). A SurfaceGui on the front
-- of Rooms.Toilet.Props.Mirror holds a ViewportFrame: the room in front of the mirror is copied
-- into it once, reflected through the mirror (Shared.Mirror), and the players near it are copied
-- and moved every frame. Its camera sits at your eye looking at the mirror, so the reflection moves
-- as you move. Drawn only while you are within Config.Mirror.ViewRange.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Mirror = require(ReplicatedStorage.Shared.Mirror)

export type Ui = { Gui: SurfaceGui, View: ViewportFrame, Camera: Camera, World: WorldModel }

local MirrorController = {}

-- The SurfaceGui (front face, adorned to the mirror; parent it to PlayerGui) with a ViewportFrame
-- that fills it, its own camera and a WorldModel for the copies.
function MirrorController.makeGui(mirror: BasePart, cfg: any): Ui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "MirrorGui"
	gui.Face = Enum.NormalId.Front
	gui.Adornee = mirror
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(mirror.Size.X, mirror.Size.Y) * cfg.PixelsPerStud
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	local view = Instance.new("ViewportFrame")
	view.Name = "Reflection"
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundColor3 = Color3.fromRGB(40, 48, 56)
	view.BorderSizePixel = 0
	view.Ambient = cfg.Ambient
	view.LightColor = Color3.fromRGB(255, 244, 225)
	view.Parent = gui
	local camera = Instance.new("Camera")
	camera.Parent = view
	view.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	world.Parent = view
	return { Gui = gui, View = view, Camera = camera, World = world }
end

-- The parts the mirror shows: visible, not too big, reaching the space in front of it
-- (Mirror.showsBox), not the mirror;
-- at most MaxParts, the biggest first.
function MirrorController.roomParts(root: Instance, plane: CFrame, mirror: BasePart, cfg: any): { BasePart }
	local list = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d ~= mirror and d.Transparency < 1 and not d:IsA("Terrain") then
			local s = d.Size
			if math.max(s.X, s.Y, s.Z) <= cfg.MaxPartSize and Mirror.showsBox(plane, d.CFrame, s, cfg) then
				table.insert(list, d)
			end
		end
	end
	table.sort(list, function(a, b)
		return a.Size.Magnitude > b.Size.Magnitude
	end)
	while #list > cfg.MaxParts do
		table.remove(list)
	end
	return list
end

-- Keeps only what draws a part (decals, textures, meshes, surface looks) on a copy. A reflected
-- copy has its X axis turned (Mirror.reflectCFrame), so what was on its Right face is now on its
-- Left face and the other way round.
local SWAP = { [Enum.NormalId.Right] = Enum.NormalId.Left, [Enum.NormalId.Left] = Enum.NormalId.Right }
local function strip(copy: Instance)
	for _, child in copy:GetChildren() do
		if not (child:IsA("Decal") or child:IsA("Texture") or child:IsA("SpecialMesh") or child:IsA("SurfaceAppearance")) then
			child:Destroy()
		elseif child:IsA("Decal") then -- a Texture is a Decal too
			child.Face = SWAP[child.Face] or child.Face
		end
	end
end

-- An anchored, non-colliding copy of `part` reflected through the mirror, in `world`; nil when the
-- part can't be copied.
function MirrorController.copyReflected(part: BasePart, plane: CFrame, world: Instance): BasePart?
	local wasArchivable = part.Archivable
	part.Archivable = true
	local copy = part:Clone()
	part.Archivable = wasArchivable
	if copy == nil then
		return nil
	end
	strip(copy)
	copy.Anchored = true
	copy.CanCollide, copy.CanTouch, copy.CanQuery = false, false, false
	copy.CFrame = Mirror.reflectCFrame(plane, part.CFrame)
	copy.Parent = world
	return copy
end

-- The mirror part, once it has streamed in (nil until then).
local function findMirror(base: Instance): BasePart?
	local rooms = base:FindFirstChild("Rooms")
	local toilet = rooms and rooms:FindFirstChild("Toilet")
	local props = toilet and toilet:FindFirstChild("Props")
	local mirror = props and props:FindFirstChild("Mirror")
	return if mirror and mirror:IsA("BasePart") then mirror else nil
end

-- Draws the reflection on `mirror` until it streams out (or leaves the map).
local function run(base: Instance, mirror: BasePart, cfg: any)
	local player = Players.LocalPlayer
	local plane = Mirror.planeOf(mirror)
	local ui = MirrorController.makeGui(mirror, cfg)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	-- the room: copied when you first come near (the map streams in around you), and once more a
	-- little later for the parts that arrived after
	local room: Model? = nil
	local builtAt: number? = nil
	local rebuilt = false
	local function build()
		if room then
			room:Destroy()
		end
		local model = Instance.new("Model")
		model.Name = "Room"
		for _, part in MirrorController.roomParts(base, plane, mirror, cfg) do
			MirrorController.copyReflected(part, plane, model)
		end
		model.Parent = ui.World
		room = model
		builtAt = os.clock()
	end

	-- the players: a copy of each character near the mirror, its parts moved every frame
	local copies: { [Model]: { [BasePart]: BasePart } } = {}
	local function dropCopy(character: Model)
		local parts = copies[character]
		if parts then
			for _, copy in parts do
				copy:Destroy()
			end
			copies[character] = nil
		end
	end
	local function copyOf(character: Model): { [BasePart]: BasePart }
		local parts = copies[character]
		if parts == nil then
			parts = {}
			for _, d in character:GetDescendants() do
				if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
					local copy = MirrorController.copyReflected(d, plane, ui.World)
					if copy then
						parts[d] = copy
					end
				end
			end
			copies[character] = parts
		end
		return parts :: { [BasePart]: BasePart }
	end

	local connection = RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		local eye = camera and camera.CFrame.Position
		local near = eye ~= nil and (eye - plane.Position).Magnitude <= cfg.ViewRange
		local cf, fov = nil, nil
		if near then
			cf, fov = Mirror.camera(plane, eye :: Vector3, mirror.Size.Y, cfg)
		end
		ui.Gui.Enabled = cf ~= nil
		if cf == nil then
			return
		end
		if room == nil or (not rebuilt and builtAt and os.clock() - builtAt > 3) then
			rebuilt = room ~= nil
			build()
		end
		ui.Camera.CFrame = cf :: CFrame
		ui.Camera.FieldOfView = fov :: number
		local seen: { [Model]: boolean } = {}
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if character and root and root:IsA("BasePart") and Mirror.shows(plane, root.Position, cfg) then
				seen[character] = true
				for source, copy in copyOf(character) do
					if source.Parent then
						copy.CFrame = Mirror.reflectCFrame(plane, source.CFrame)
						copy.Transparency = source.Transparency
					end
				end
			end
		end
		for character in copies do
			if not seen[character] or character.Parent == nil then
				dropCopy(character)
			end
		end
	end)

	while mirror:IsDescendantOf(workspace) do
		task.wait(1)
	end
	connection:Disconnect()
	ui.Gui:Destroy()
end

function MirrorController.start()
	local cfg = Config.Mirror
	local base = workspace:WaitForChild("Ship", 15)
	if base == nil then
		return
	end
	while true do
		local mirror = findMirror(base)
		if mirror then
			run(base, mirror, cfg)
		end
		task.wait(1)
	end
end

return MirrorController
