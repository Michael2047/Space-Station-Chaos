-- Tests for the client FireController: the fire banner at the top of the screen and the orange
-- screen edges that glow near a fire.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local StarterPlayer = game:GetService("StarterPlayer")
	local Config = require(ReplicatedStorage.Shared.Config)
	local Palette = require(ReplicatedStorage.Shared.Palette)
	local Controller = require(StarterPlayer.StarterPlayerScripts.Client.FireController)
	local expect = t.expect

	local cfg = Config.Fire

	-- the banner

	t.test("makeBanner: a hidden orange alarm plate (AlertPlate) right under the day timer", function()
		local banner = Controller.makeBanner()
		expect.truthy(banner.Gui:IsA("ScreenGui"))
		expect.equal(banner.Gui.Name, "FireBannerGui")
		expect.falsy(banner.Gui.Enabled)
		expect.equal(banner.Gui.DisplayOrder, Config.AlertPlates.DisplayOrder) -- under the windows
		expect.equal(banner.Plate.Position.Y.Offset, Config.AlertPlates.Top)
		expect.equal(banner.Plate.BackgroundColor3, Palette.RustOrange)
		local stroke = banner.Plate:FindFirstChildOfClass("UIStroke")
		expect.truthy(stroke ~= nil and stroke.Color == Palette.Outline)
		expect.equal(banner.Plate:FindFirstChild("StripesTop", true), nil) -- not the hazard plate any more
		banner.Gui:Destroy()
	end)

	t.test("showBanner: shows the text while there is one, hides it without", function()
		local banner = Controller.makeBanner()
		Controller.showBanner(banner, "FIRE: SERVER ROOM", 0, 100)
		expect.truthy(banner.Gui.Enabled)
		expect.equal(banner.Message.Text, "FIRE: SERVER ROOM")
		expect.equal(banner.Plate.Position.Y.Offset, 100) -- under the reactor's plate
		Controller.showBanner(banner, "", 0, 58)
		expect.falsy(banner.Gui.Enabled)
		banner.Gui:Destroy()
	end)

	t.test("showBanner: the plate pulses with the orange lamps", function()
		local banner = Controller.makeBanner()
		Controller.showBanner(banner, "FIRE: SERVER ROOM", 0, 58)
		local a = banner.Plate.BackgroundColor3
		Controller.showBanner(banner, "FIRE: SERVER ROOM", Config.Fire.Lamp.PulseSeconds / 2, 58)
		expect.truthy(banner.Plate.BackgroundColor3 ~= a)
		banner.Gui:Destroy()
	end)

	-- the screen edges

	t.test("makeEdges: four orange edges round the screen, invisible at first, never in the way", function()
		local edges = Controller.makeEdges()
		expect.truthy(edges.Gui.IgnoreGuiInset)
		expect.equal(#edges.Sides, 4)
		for _, side in edges.Sides do
			expect.equal(side.BackgroundColor3, Palette.RustOrange)
			expect.equal(side.BackgroundTransparency, 1)
			expect.falsy(side.Active)
			expect.truthy(side:FindFirstChildOfClass("UIGradient") ~= nil)
		end
		expect.truthy(edges.Gui.DisplayOrder < 10) -- under the HUD
		edges.Gui:Destroy()
	end)

	t.test("setHeat: stronger the closer the fire, pulsing; gone at 0", function()
		local edges = Controller.makeEdges()
		Controller.setHeat(edges, 1, 0)
		local close = 1 - edges.Sides[1].BackgroundTransparency
		expect.truthy(close > 0 and close <= cfg.EdgeMaxOpacity + 1e-6)
		Controller.setHeat(edges, 0.3, 0)
		local far = 1 - edges.Sides[1].BackgroundTransparency
		expect.truthy(far > 0 and far < close)
		Controller.setHeat(edges, 0, 0)
		expect.equal(edges.Sides[1].BackgroundTransparency, 1)
		-- the pulse: the same heat looks different half a pulse later
		Controller.setHeat(edges, 1, 0)
		local a = edges.Sides[1].BackgroundTransparency
		Controller.setHeat(edges, 1, cfg.EdgePulseSeconds / 2)
		expect.truthy(edges.Sides[1].BackgroundTransparency ~= a)
		edges.Gui:Destroy()
	end)

	-- nearestDistance: how far the nearest fire is

	t.test("nearestDistance to the closest fire box, nil without fires", function()
		local folder = Instance.new("Folder")
		expect.equal(Controller.nearestDistance(folder, Vector3.zero), nil)
		local a = Instance.new("Part")
		a.Size = Vector3.new(2, 2, 2)
		a.CFrame = CFrame.new(10, 0, 0)
		a.Parent = folder
		local b = Instance.new("Part")
		b.Size = Vector3.new(2, 2, 2)
		b.CFrame = CFrame.new(0, 0, 5)
		b.Parent = folder
		expect.near(Controller.nearestDistance(folder, Vector3.zero) :: number, 4)
		expect.equal(Controller.nearestDistance(nil, Vector3.zero), nil)
		folder:Destroy()
	end)
end
