-- Tests for ServerScriptService.Server.LightingServer: lamps get their zone's look before the
-- blackout code saves them.
return function(t)
	local LightingServer = require(game:GetService("ServerScriptService").Server.LightingServer)
	local expect = t.expect

	local CFG = {
		DefaultZone = "Industrial",
		Zones = {
			Industrial = { Color = Color3.fromRGB(200, 230, 255), LampColor = Color3.fromRGB(230, 240, 255), Brightness = 1.1, Shadows = true },
			Basement = { Color = Color3.fromRGB(255, 128, 50), LampColor = Color3.fromRGB(255, 150, 80), Brightness = 0.5, Range = 22, Shadows = false },
		},
		FlickerEvery = 10,
		CoreColor = Color3.fromRGB(100, 230, 255),
	}

	local function makeLamp(zone: string?): (Part, PointLight)
		local lamp = Instance.new("Part")
		lamp.Color = Color3.new(1, 1, 1)
		if zone then
			lamp:SetAttribute("LightZone", zone)
		end
		local light = Instance.new("PointLight")
		light.Range = 30
		light.Brightness = 0.8
		light.Parent = lamp
		return lamp, light
	end

	t.test("applyLamp gives a lamp its zone's look", function()
		local lamp, light = makeLamp("Basement")
		expect.truthy(LightingServer.applyLamp(lamp, CFG))
		expect.equal(light.Color, CFG.Zones.Basement.Color)
		expect.near(light.Brightness, 0.5)
		expect.equal(light.Range, 22)
		expect.equal(light.Shadows, false)
		expect.equal(lamp.Color, CFG.Zones.Basement.LampColor)
		expect.near(light:GetAttribute("BaseBrightness") :: number, 0.5)
		lamp:Destroy()
	end)

	t.test("applyLamp keeps the range when the zone has none", function()
		local lamp, light = makeLamp(nil) -- default Industrial
		expect.truthy(LightingServer.applyLamp(lamp, CFG))
		expect.equal(light.Range, 30)
		expect.equal(light.Shadows, true)
		expect.near(light.Brightness, 1.1)
		lamp:Destroy()
	end)

	t.test("applyLamp leaves Keep lamps alone but stores their brightness", function()
		local lamp, light = makeLamp("Keep")
		expect.falsy(LightingServer.applyLamp(lamp, CFG))
		expect.near(light.Brightness, 0.8)
		expect.equal(lamp.Color, Color3.new(1, 1, 1))
		expect.near(light:GetAttribute("BaseBrightness") :: number, 0.8)
		lamp:Destroy()
	end)

	t.test("applyLamp sets a flicker phase only on flickering lamps", function()
		local lamp, light = makeLamp(nil)
		lamp:SetAttribute("Flicker", true)
		LightingServer.applyLamp(lamp, CFG)
		local phase = light:GetAttribute("FlickerPhase")
		expect.equal(type(phase), "number")
		local other, otherLight = makeLamp(nil)
		LightingServer.applyLamp(other, CFG)
		expect.equal(otherLight:GetAttribute("FlickerPhase"), nil)
		lamp:Destroy()
		other:Destroy()
	end)

	t.test("applyLamp works without a light or a part", function()
		local lamp = Instance.new("Part")
		expect.falsy(LightingServer.applyLamp(lamp, CFG))
		expect.falsy(LightingServer.applyLamp(nil, CFG))
		lamp:Destroy()
	end)

	t.test("applyLamp handles a light in a model lamp", function()
		local model = Instance.new("Model")
		model:SetAttribute("LightZone", "Basement")
		local bulb = Instance.new("Part")
		bulb.Parent = model
		local light = Instance.new("PointLight")
		light.Parent = bulb
		expect.truthy(LightingServer.applyLamp(model, CFG))
		expect.near(light.Brightness, 0.5)
		expect.equal(bulb.Color, CFG.Zones.Basement.LampColor)
		model:Destroy()
	end)

	t.test("applyCore colors the reactor glow ring and its light", function()
		local ring = Instance.new("Part")
		local light = Instance.new("PointLight")
		light.Parent = ring
		LightingServer.applyCore(ring, CFG)
		expect.equal(ring.Color, CFG.CoreColor)
		expect.equal(light.Color, CFG.CoreColor)
		ring:Destroy()
		LightingServer.applyCore(nil, CFG) -- no error
	end)
end
