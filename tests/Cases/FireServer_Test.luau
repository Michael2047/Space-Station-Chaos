-- Tests for ServerScriptService.Server.FireServer helpers: finding what burns, the fire's look.
return function(t)
	local FireServer = require(game:GetService("ServerScriptService").Server.FireServer)
	local expect = t.expect

	-- resolve: the broken object at a dotted map path

	t.test("resolve follows a dotted path, nil when something is missing", function()
		local root = Instance.new("Folder")
		local rooms = Instance.new("Folder")
		rooms.Name = "Rooms"
		rooms.Parent = root
		local panel = Instance.new("Part")
		panel.Name = "WirePanel"
		panel.Parent = rooms
		expect.equal(FireServer.resolve(root, "Rooms.WirePanel"), panel)
		expect.equal(FireServer.resolve(root, "Rooms.Nope"), nil)
		expect.equal(FireServer.resolve(nil, "Rooms.WirePanel"), nil)
		root:Destroy()
	end)

	-- boxOf: where and how big the burning thing is

	t.test("boxOf a part is its own box", function()
		local part = Instance.new("Part")
		part.Size = Vector3.new(4, 9, 4)
		part.CFrame = CFrame.new(1, 2, 3)
		local cf, size = FireServer.boxOf(part)
		expect.truthy(cf ~= nil)
		expect.near(((cf :: CFrame).Position - Vector3.new(1, 2, 3)).Magnitude, 0)
		expect.near(((size :: Vector3) - Vector3.new(4, 9, 4)).Magnitude, 0)
		part:Destroy()
	end)

	t.test("boxOf a model is its bounding box; nothing for an empty model or nil", function()
		local model = Instance.new("Model")
		local a = Instance.new("Part")
		a.Size = Vector3.new(2, 2, 2)
		a.CFrame = CFrame.new(0, 0, 0)
		a.Parent = model
		local b = Instance.new("Part")
		b.Size = Vector3.new(2, 2, 2)
		b.CFrame = CFrame.new(4, 0, 0)
		b.Parent = model
		local cf, size = FireServer.boxOf(model)
		expect.near(((cf :: CFrame).Position - Vector3.new(2, 0, 0)).Magnitude, 0)
		expect.near((size :: Vector3).X, 6)
		expect.equal(FireServer.boxOf(Instance.new("Model")), nil)
		expect.equal(FireServer.boxOf(nil), nil)
		expect.equal(FireServer.boxOf(Instance.new("Folder")), nil)
		model:Destroy()
	end)

	-- makeFire: an invisible box over the burning thing with flames, smoke and a warm light

	t.test("makeFire covers the box and cannot be touched, hit or grabbed", function()
		local fire = FireServer.makeFire(CFrame.new(0, 5, 0), Vector3.new(4, 9, 4))
		expect.equal(fire.Name, "Fire")
		expect.equal(fire.Transparency, 1)
		expect.truthy(fire.Anchored)
		expect.falsy(fire.CanCollide)
		expect.falsy(fire.CanQuery)
		expect.falsy(fire.CanTouch)
		expect.near((fire.Position - Vector3.new(0, 5, 0)).Magnitude, 0)
		-- 1 stud bigger on every side than the object: flames in that shell show in front of it
		expect.near(fire.Size.X, 6)
		expect.near(fire.Size.Y, 11)
		fire:Destroy()
	end)

	t.test("makeFire: the flames come from the whole box, on every side of the object", function()
		local fire = FireServer.makeFire(CFrame.new(), Vector3.new(4, 4, 4))
		expect.equal(fire.Flames.ShapeStyle, Enum.ParticleEmitterShapeStyle.Volume)
		expect.equal(fire.Embers.ShapeStyle, Enum.ParticleEmitterShapeStyle.Volume)
		fire:Destroy()
	end)

	t.test("makeFire has flames, embers, smoke and a light", function()
		local fire = FireServer.makeFire(CFrame.new(), Vector3.new(2, 2, 2))
		expect.truthy(fire:FindFirstChild("Flames") and fire.Flames:IsA("ParticleEmitter"))
		expect.truthy(fire:FindFirstChild("Embers") and fire.Embers:IsA("ParticleEmitter"))
		expect.truthy(fire:FindFirstChild("Smoke") and fire.Smoke:IsA("ParticleEmitter"))
		expect.truthy(fire:FindFirstChild("Glow") and fire.Glow:IsA("PointLight"))
		fire:Destroy()
	end)

	t.test("makeFire on a flat wall panel still gets a body for the flames", function()
		local fire = FireServer.makeFire(CFrame.new(), Vector3.new(4, 3, 0.5))
		expect.truthy(fire.Size.Z >= 1)
		fire:Destroy()
	end)

	-- setIntensity: the flames shrink while the fire is being put out

	t.test("setIntensity scales the flames and the light, keeps a little fire until out", function()
		local fire = FireServer.makeFire(CFrame.new(), Vector3.new(4, 4, 4))
		FireServer.setIntensity(fire, 1)
		local fullRate = fire.Flames.Rate
		local fullLight = fire.Glow.Brightness
		FireServer.setIntensity(fire, 0.5)
		expect.truthy(fire.Flames.Rate < fullRate and fire.Flames.Rate > 0)
		expect.truthy(fire.Glow.Brightness < fullLight and fire.Glow.Brightness > 0)
		FireServer.setIntensity(fire, 0.01)
		expect.truthy(fire.Flames.Rate > 0)
		FireServer.setIntensity(fire, 0)
		expect.equal(fire.Flames.Rate, 0)
		expect.falsy(fire.Glow.Enabled)
		fire:Destroy()
	end)
end
