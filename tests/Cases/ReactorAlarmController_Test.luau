-- Tests for the client ReactorAlarmController: the red alarm plate under the day timer and the
-- pulsing red lamps.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local StarterPlayer = game:GetService("StarterPlayer")
	local Config = require(ReplicatedStorage.Shared.Config)
	local Palette = require(ReplicatedStorage.Shared.Palette)
	local Controller = require(StarterPlayer.StarterPlayerScripts.Client.ReactorAlarmController)
	local expect = t.expect

	local cfg = Config.ReactorAlarm

	t.test("makeBanner: a hidden red alarm plate (AlertPlate) right under the day timer, like the fire's", function()
		local banner = Controller.makeBanner()
		expect.equal(banner.Gui.Name, "ReactorAlarmGui")
		expect.falsy(banner.Gui.Enabled)
		expect.equal(banner.Gui.DisplayOrder, Config.AlertPlates.DisplayOrder) -- under the windows
		expect.equal(banner.Plate.Position.Y.Offset, Config.AlertPlates.Top)
		expect.equal(banner.Plate.BackgroundColor3, Palette.AlarmRed)
		banner.Gui:Destroy()
	end)

	t.test("showBanner: the plate's text at its height, pulsing with the red lamps; hidden without text", function()
		local banner = Controller.makeBanner()
		Controller.showBanner(banner, "REACTOR CRITICAL: TEMPERATURE", 0, 58)
		expect.truthy(banner.Gui.Enabled)
		expect.equal(banner.Message.Text, "REACTOR CRITICAL: TEMPERATURE")
		local a = banner.Plate.BackgroundColor3
		Controller.showBanner(banner, "REACTOR CRITICAL: TEMPERATURE", cfg.PulseSeconds / 2, 58)
		expect.truthy(banner.Plate.BackgroundColor3 ~= a)
		Controller.showBanner(banner, "", 0, 58)
		expect.falsy(banner.Gui.Enabled)
		banner.Gui:Destroy()
	end)

	t.test("no pop-up in the middle of the screen any more", function()
		expect.equal(Controller.makePopup, nil)
		expect.equal(Controller.enqueue, nil)
	end)

	local function lamp(parent: Instance): (Part, PointLight)
		local part = Instance.new("Part")
		part.Color = Color3.fromRGB(255, 200, 135)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 178, 105)
		light.Brightness = 0.8
		light.Parent = part
		part.Parent = parent
		return part, light
	end

	t.test("lamps: alarm turns every lamp red and pulsing, restore puts the old look back", function()
		local folder = Instance.new("Folder")
		local part, light = lamp(folder)
		local lamps = Controller.collectLamps(folder)
		expect.equal(#lamps, 1)
		Controller.applyAlarm(lamps, 1, cfg)
		expect.equal(light.Color, cfg.LightColor)
		expect.near(light.Brightness, cfg.LightHigh, 1e-6)
		expect.equal(part.Color, cfg.LampHigh)
		Controller.applyAlarm(lamps, 0, cfg)
		expect.near(light.Brightness, cfg.LightLow, 1e-6)
		Controller.restore(lamps)
		expect.equal(light.Color, Color3.fromRGB(255, 178, 105))
		expect.near(light.Brightness, 0.8, 1e-6)
		expect.equal(part.Color, Color3.fromRGB(255, 200, 135))
		folder:Destroy()
	end)

	t.test("lamps: a light whose parent is not a part only changes the light", function()
		local folder = Instance.new("Folder")
		local attachment = Instance.new("Attachment")
		local light = Instance.new("SpotLight")
		light.Parent = attachment
		attachment.Parent = folder
		local lamps = Controller.collectLamps(folder)
		expect.equal(#lamps, 1)
		Controller.applyAlarm(lamps, 0.5, cfg)
		expect.equal(light.Color, cfg.LightColor)
		Controller.restore(lamps)
		expect.equal(#Controller.collectLamps(nil), 0)
		folder:Destroy()
	end)
	t.test("applyAlarm with the fire's lamp look turns the lamps orange", function()
		local part = Instance.new("Part")
		local light = Instance.new("PointLight")
		light.Parent = part
		local lamps = Controller.collectLamps(part)
		local fire = Config.Fire.Lamp
		Controller.applyAlarm(lamps, 1, fire)
		expect.equal(light.Color, fire.LightColor)
		expect.near(light.Brightness, fire.LightHigh)
		expect.equal(part.Color, fire.LampHigh)
		part:Destroy()
	end)
end
