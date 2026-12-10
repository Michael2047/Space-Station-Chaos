-- Tests for StarterPlayerScripts.Client.SceneryController: the client copies the scenery template
-- (ReplicatedStorage.Scenery) once and puts it into / takes it out of the world as the player steps
-- out of / back into the station.
return function(t)
	local SceneryController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.SceneryController)
	local expect = t.expect

	local function template()
		local model = Instance.new("Model")
		model.Name = "Scenery"
		local part = Instance.new("Part")
		part.Name = "Mountain"
		part.Parent = model
		local ripples = Instance.new("Folder")
		ripples.Name = "Ripples"
		ripples.Parent = model
		return model
	end

	t.test("setVisible: the first show copies the template into the world, the template stays put", function()
		local tpl = template()
		local world = Instance.new("Folder")
		local copy = SceneryController.setVisible(nil, tpl, true, world)
		expect.truthy(copy ~= nil and copy ~= tpl)
		expect.equal(copy.Parent, world)
		expect.equal(tpl.Parent, nil)
		expect.truthy(copy:FindFirstChild("Mountain") ~= nil)
		world:Destroy()
		tpl:Destroy()
	end)

	t.test("setVisible: hiding takes the copy out of the world but keeps it for next time", function()
		local tpl = template()
		local world = Instance.new("Folder")
		local copy = SceneryController.setVisible(nil, tpl, true, world)
		local again = SceneryController.setVisible(copy, tpl, false, world)
		expect.equal(again, copy)
		expect.equal(copy.Parent, nil)
		local shown = SceneryController.setVisible(again, tpl, true, world)
		expect.equal(shown, copy) -- no second copy
		expect.equal(copy.Parent, world)
		expect.equal(#world:GetChildren(), 1)
		world:Destroy()
		tpl:Destroy()
	end)

	t.test("setVisible: hiding before anything was shown copies nothing", function()
		local tpl = template()
		local world = Instance.new("Folder")
		expect.equal(SceneryController.setVisible(nil, tpl, false, world), nil)
		expect.equal(#world:GetChildren(), 0)
		world:Destroy()
		tpl:Destroy()
	end)

	t.test("setVisible: no template means nothing to show", function()
		local world = Instance.new("Folder")
		expect.equal(SceneryController.setVisible(nil, nil, true, world), nil)
		expect.equal(#world:GetChildren(), 0)
		world:Destroy()
	end)

	t.test("collectRipples: reads each ripple's segment from its attributes, skips broken ones", function()
		local folder = Instance.new("Folder")
		local good = Instance.new("Part")
		good:SetAttribute("SegStart", Vector3.new(0, 1, 0))
		good:SetAttribute("SegEnd", Vector3.new(10, 1, 0))
		good:SetAttribute("Phase", 3)
		good.Parent = folder
		local broken = Instance.new("Part")
		broken:SetAttribute("SegStart", Vector3.new(0, 1, 0))
		broken.Parent = folder
		local list = SceneryController.collectRipples(folder)
		expect.equal(#list, 1)
		expect.equal(list[1].Part, good)
		expect.near(list[1].Length, 10)
		expect.near(list[1].Phase, 3)
		folder:Destroy()
	end)

	t.test("collectRipples: no folder gives an empty list", function()
		expect.equal(#SceneryController.collectRipples(nil), 0)
	end)
end
