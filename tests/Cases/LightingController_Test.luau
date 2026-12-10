-- Tests for the client LightingController: which lamps flicker and how a beacon turns.
return function(t)
	local StarterPlayer = game:GetService("StarterPlayer")
	local LightingController = require(StarterPlayer.StarterPlayerScripts.Client.LightingController)
	local expect = t.expect

	local function lamp(parent: Instance, flicker: boolean, withLight: boolean): Part
		local p = Instance.new("Part")
		if flicker then
			p:SetAttribute("Flicker", true)
		end
		if withLight then
			local light = Instance.new("PointLight")
			light:SetAttribute("BaseBrightness", 1.1)
			light:SetAttribute("FlickerPhase", 2)
			light.Parent = p
		end
		p.Parent = parent
		return p
	end

	t.test("handsOff: the flicker leaves the lamps alone in a power cut and in a reactor alarm", function()
		expect.falsy(LightingController.handsOff(false, false))
		expect.truthy(LightingController.handsOff(true, false))
		expect.truthy(LightingController.handsOff(false, true))
		expect.truthy(LightingController.handsOff(true, true))
	end)

	t.test("flickerTargets finds only flickering lamps with a light", function()
		local folder = Instance.new("Folder")
		local a = lamp(folder, true, true)
		lamp(folder, false, true)
		lamp(folder, true, false)
		local targets = LightingController.flickerTargets(folder)
		expect.equal(#targets, 1)
		expect.equal(targets[1].Lamp, a)
		expect.equal(targets[1].Base, 1.1)
		expect.equal(targets[1].Phase, 2)
		folder:Destroy()
	end)

	t.test("flickerTargets handles nil and a light without attributes", function()
		expect.equal(#LightingController.flickerTargets(nil), 0)
		local folder = Instance.new("Folder")
		local p = Instance.new("Part")
		p:SetAttribute("Flicker", true)
		local light = Instance.new("PointLight")
		light.Brightness = 0.7
		light.Parent = p
		p.Parent = folder
		local targets = LightingController.flickerTargets(folder)
		expect.equal(#targets, 1)
		expect.near(targets[1].Base, 0.7)
		expect.equal(targets[1].Phase, 0)
		folder:Destroy()
	end)

	t.test("rotorCFrame spins around the base's up axis and keeps the position", function()
		local base = CFrame.new(5, 10, -3)
		local cf = LightingController.rotorCFrame(base, 90)
		expect.near((cf.Position - base.Position).Magnitude, 0)
		-- the look vector (-Z) turns to -X after 90 degrees around +Y
		expect.near(cf.LookVector.X, -1, 1e-4)
		expect.near(cf.LookVector.Y, 0, 1e-4)
		local same = LightingController.rotorCFrame(base, 0)
		expect.near(same.LookVector.Z, -1, 1e-4)
	end)
end
