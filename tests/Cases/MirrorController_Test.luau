-- Tests for StarterPlayerScripts.Client.MirrorController: the washroom mirror's fake reflection
-- (a ViewportFrame on the mirror's face showing the room and the players reflected).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local MirrorController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.MirrorController)
	local Mirror = require(ReplicatedStorage.Shared.Mirror)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect
	local cfg = Config.Mirror

	local function mirrorPart(): Part
		local part = Instance.new("Part")
		part.Name = "Mirror"
		part.Size = Vector3.new(3, 2.2, 0.1)
		part.CFrame = CFrame.new(70, 6.6, 45.5)
		return part
	end

	t.test("makeGui puts a ViewportFrame with its own camera and world on the mirror's front face", function()
		local part = mirrorPart()
		local ui = MirrorController.makeGui(part, cfg)
		expect.truthy(ui.Gui:IsA("SurfaceGui"))
		expect.equal(ui.Gui.Face, Enum.NormalId.Front)
		expect.equal(ui.Gui.Adornee, part)
		expect.truthy(ui.View:IsA("ViewportFrame"))
		expect.equal(ui.View.Size, UDim2.fromScale(1, 1))
		expect.equal(ui.View.CurrentCamera, ui.Camera)
		expect.truthy(ui.World:IsA("WorldModel"))
		expect.equal(ui.World.Parent, ui.View)
		-- the canvas keeps the mirror's shape
		expect.near(ui.Gui.CanvasSize.X / ui.Gui.CanvasSize.Y, 3 / 2.2, 0.01)
		ui.Gui:Destroy()
		part:Destroy()
	end)

	t.test("roomParts: visible parts in front of the mirror, not the mirror itself, nothing behind or huge", function()
		local part = mirrorPart()
		local plane = Mirror.planeOf(part)
		local root = Instance.new("Folder")
		part.Parent = root
		local function add(name: string, pos: Vector3, size: Vector3?, transparency: number?)
			local p = Instance.new("Part")
			p.Name = name
			p.Position = pos
			p.Size = size or Vector3.new(1, 1, 1)
			p.Transparency = transparency or 0
			p.Parent = root
			return p
		end
		add("Sink", Vector3.new(70, 4, 44))
		add("Behind", Vector3.new(70, 4, 48))
		add("Hidden", Vector3.new(71, 4, 42), nil, 1)
		add("Huge", Vector3.new(70, 0, 40), Vector3.new(500, 1, 500))
		add("LongWall", Vector3.new(70 + cfg.HalfWidth + 10, 8, 30), Vector3.new(40, 16, 1))
		local found = {}
		for _, p in MirrorController.roomParts(root, plane, part, cfg) do
			found[p.Name] = true
		end
		expect.truthy(found.Sink)
		expect.truthy(found.LongWall) -- its centre is off to the side, but it reaches the view
		expect.falsy(found.Behind)
		expect.falsy(found.Hidden)
		expect.falsy(found.Huge)
		expect.falsy(found.Mirror)
		root:Destroy()
	end)

	t.test("copyReflected: an anchored copy behind the mirror, without scripts or prompts", function()
		local part = mirrorPart()
		local plane = Mirror.planeOf(part)
		local world = Instance.new("WorldModel")
		local source = Instance.new("Part")
		source.Position = Vector3.new(70, 4, 43.45)
		local prompt = Instance.new("ProximityPrompt")
		prompt.Parent = source
		local copy = MirrorController.copyReflected(source, plane, world)
		expect.truthy(copy ~= nil)
		expect.equal(copy.Parent, world)
		expect.truthy(copy.Anchored)
		expect.near((copy.Position - Vector3.new(70, 4, 47.45)).Magnitude, 0, 1e-4)
		expect.equal(copy:FindFirstChildOfClass("ProximityPrompt"), nil)
		world:Destroy()
		source:Destroy()
		part:Destroy()
	end)

	t.test("copyReflected: decals and textures on the Right / Left faces swap (the copy's X axis is turned)", function()
		local part = mirrorPart()
		local plane = Mirror.planeOf(part)
		local world = Instance.new("WorldModel")
		local source = Instance.new("Part")
		source.Position = Vector3.new(66, 4, 40)
		local faces = { Enum.NormalId.Right, Enum.NormalId.Left, Enum.NormalId.Top, Enum.NormalId.Front }
		for _, face in faces do
			local texture = Instance.new("Texture")
			texture.Name = face.Name
			texture.Face = face
			texture.Parent = source
		end
		local copy = MirrorController.copyReflected(source, plane, world) :: BasePart
		expect.equal((copy:FindFirstChild("Right") :: Texture).Face, Enum.NormalId.Left)
		expect.equal((copy:FindFirstChild("Left") :: Texture).Face, Enum.NormalId.Right)
		expect.equal((copy:FindFirstChild("Top") :: Texture).Face, Enum.NormalId.Top)
		expect.equal((copy:FindFirstChild("Front") :: Texture).Face, Enum.NormalId.Front)
		-- the textured side still faces the same way in the world, reflected
		local function normal(cf: CFrame, face: Enum.NormalId): Vector3
			return cf:VectorToWorldSpace(Vector3.fromNormalId(face))
		end
		local want = normal(source.CFrame, Enum.NormalId.Right)
		want = want - 2 * want:Dot(plane.LookVector) * plane.LookVector
		expect.near((normal(copy.CFrame, Enum.NormalId.Left) - want).Magnitude, 0, 1e-4)
		world:Destroy()
		source:Destroy()
		part:Destroy()
	end)
end
