-- Tests for ReplicatedStorage.Shared.Reach: server-side distance from a character to a device.
return function(t)
	local Reach = require(game:GetService("ReplicatedStorage").Shared.Reach)
	local expect = t.expect

	-- Builds a minimal character (not parented to workspace, so nothing spawns).
	local function makeCharacter(position, health)
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Position = position
		root.Parent = model
		model.PrimaryPart = root
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = model
		if health then
			humanoid.Health = health
		end
		return model
	end

	t.test("getDistance measures from the root part", function()
		local character = makeCharacter(Vector3.new(0, 0, 0))
		expect.near(Reach.getDistance(character, Vector3.new(3, 4, 0)), 5)
		character:Destroy()
	end)

	t.test("getDistance is nil without a character", function()
		expect.equal(Reach.getDistance(nil, Vector3.zero), nil)
	end)

	t.test("getDistance is nil without a root part", function()
		local model = Instance.new("Model")
		Instance.new("Humanoid").Parent = model
		expect.equal(Reach.getDistance(model, Vector3.zero), nil)
		model:Destroy()
	end)

	-- A dead player cannot use devices.
	t.test("getDistance is nil for a dead character", function()
		local character = makeCharacter(Vector3.zero, 0)
		expect.equal(Reach.getDistance(character, Vector3.zero), nil)
		character:Destroy()
	end)

	t.test("isAlive", function()
		local alive = makeCharacter(Vector3.zero)
		local dead = makeCharacter(Vector3.zero, 0)
		expect.truthy(Reach.isAlive(alive))
		expect.falsy(Reach.isAlive(dead))
		expect.falsy(Reach.isAlive(nil))
		alive:Destroy()
		dead:Destroy()
	end)
end
