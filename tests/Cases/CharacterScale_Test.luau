-- Tests for ReplicatedStorage.Shared.CharacterScale: the player's character is built bigger than the
-- default R6 body (Config.Character.Scale), so the first-person eye sits right for the map (doors
-- are 10 studs tall). The camera keeps its normal place in the head; the body and hitbox grow.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local CharacterScale = require(ReplicatedStorage.Shared.CharacterScale)
	local expect = t.expect

	-- a small stand-in body: a root part, a head and a Humanoid
	local function makeCharacter(): Model
		local model = Instance.new("Model")
		model.Name = "ScaleTestDummy"
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		root.Anchored = true
		root.CFrame = CFrame.new(0, 500, 0)
		root.Parent = model
		local head = Instance.new("Part")
		head.Name = "Head"
		head.Size = Vector3.new(2, 1, 1)
		head.Anchored = true
		head.CFrame = CFrame.new(0, 501.5, 0)
		head.Parent = model
		Instance.new("Humanoid").Parent = model
		model.PrimaryPart = root
		model.Parent = workspace
		return model
	end

	t.test("Config.Character.Scale makes the player bigger, but still fits a doorway", function()
		local scale = Config.Character.Scale
		expect.equal(type(scale), "number")
		expect.truthy(scale > 1)
		-- an R6 body is 5 tall: it must stay under the 10-stud doorways
		expect.truthy(5 * scale < 10)
	end)

	t.test("the raised camera is gone: no Config.Camera, no EyeHeight module", function()
		expect.equal(Config.Camera, nil)
		expect.equal(ReplicatedStorage.Shared:FindFirstChild("EyeHeight"), nil)
		expect.equal(game:GetService("StarterPlayer").StarterCharacterScripts:FindFirstChild("EyeHeight"), nil)
	end)

	t.test("eyeHeight is the R6 eye height times the scale", function()
		expect.near(CharacterScale.eyeHeight(1), 4.5, 1e-4)
		expect.near(CharacterScale.eyeHeight(1.5), 6.75, 1e-4)
		expect.near(CharacterScale.eyeHeight(2), 9, 1e-4)
	end)

	t.test("apply scales the whole character", function()
		local model = makeCharacter()
		expect.truthy(CharacterScale.apply(model, 1.5))
		expect.near(model:GetScale(), 1.5, 1e-4)
		expect.near(model.Head.Size.Y, 1.5, 1e-4)
		model:Destroy()
	end)

	t.test("apply twice does not grow the character twice", function()
		local model = makeCharacter()
		CharacterScale.apply(model, 1.5)
		CharacterScale.apply(model, 1.5)
		expect.near(model:GetScale(), 1.5, 1e-4)
		expect.near(model.Head.Size.Y, 1.5, 1e-4)
		model:Destroy()
	end)

	t.test("apply refuses a missing character, one without a Humanoid and a bad scale", function()
		expect.falsy(CharacterScale.apply(nil, 1.5))
		local bare = Instance.new("Model")
		expect.falsy(CharacterScale.apply(bare, 1.5))
		bare:Destroy()
		local model = makeCharacter()
		for _, bad in { 0, -1, 0 / 0, math.huge } do
			expect.falsy(CharacterScale.apply(model, bad))
		end
		expect.falsy(CharacterScale.apply(model, "big" :: any))
		expect.near(model:GetScale(), 1, 1e-4)
		model:Destroy()
	end)

	-- In a running game every spawned character has the configured size.
	t.test("spawned characters are Config.Character.Scale big", function()
		for _, player in game:GetService("Players"):GetPlayers() do
			local character = player.Character
			if character and player:HasAppearanceLoaded() then
				expect.near(character:GetScale(), Config.Character.Scale, 1e-3)
			end
		end
	end)
end
