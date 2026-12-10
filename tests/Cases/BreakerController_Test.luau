-- Tests for StarterPlayerScripts.Client.BreakerController: the breaker mini game window. Three rows
-- L1..L3, each a slider (drag) and a dial with a green zone and a needle; a MAIN lever button.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local BreakerGame = require(ReplicatedStorage.Shared.BreakerGame)
	local BreakerController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.BreakerController)
	local expect = t.expect
	local cfg = Config.Breaker

	local function controller()
		return BreakerController
	end

	t.test("makeGui builds a hidden window with a row per phase and a MAIN lever", function()
		local ui = controller().makeGui(cfg)
		expect.falsy(ui.Gui.Enabled)
		expect.equal(#ui.Rows, cfg.Phases)
		for i, row in ui.Rows do
			expect.equal(row.Label.Text, "L" .. i)
			expect.truthy(row.Track:IsA("GuiObject"))
			expect.truthy(row.Needle:IsDescendantOf(row.Dial))
			expect.truthy(row.Zone:IsDescendantOf(row.Dial))
		end
		expect.equal(ui.Lever.Text, "MAIN")
		ui.Gui:Destroy()
	end)

	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = controller().makeGui(cfg)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("the green zone sits on the dial at Target, ZoneWidth wide", function()
		local ui = controller().makeGui(cfg)
		local zone = ui.Rows[1].Zone
		expect.near(zone.Size.X.Scale, cfg.ZoneWidth)
		expect.near(zone.Position.X.Scale, cfg.Target)
		expect.near(zone.AnchorPoint.X, 0.5)
		ui.Gui:Destroy()
	end)

	t.test("sliderShare: the mouse along the track as 0..1, clamped", function()
		local c = controller()
		expect.near(c.sliderShare(150, 100, 200), 0.25)
		expect.near(c.sliderShare(50, 100, 200), 0)
		expect.near(c.sliderShare(400, 100, 200), 1)
		expect.near(c.sliderShare(150, 100, 0), 0) -- a track with no width yet
	end)

	t.test("draw puts knobs and needles where they belong; a needle in the zone is green", function()
		local c = controller()
		local ui = c.makeGui(cfg)
		local offsets = { 0, 0, 0 }
		local solved = BreakerGame.solve({ 0.1, 0.2, 0.3 }, cfg)
		c.draw(ui, { 0.1, 0.2, 0.3 }, solved, cfg)
		local needles = BreakerGame.needles({ 0.1, 0.2, 0.3 }, solved, cfg)
		for i, row in ui.Rows do
			expect.near(row.Knob.Position.X.Scale, solved[i])
			expect.near(row.Needle.Position.X.Scale, BreakerGame.gaugeShare(needles[i]))
			expect.equal(row.Needle.BackgroundColor3, c.IN_ZONE)
		end
		c.draw(ui, offsets, { 0, 0, 0 }, cfg) -- every needle at 0: far left, not green
		for _, row in ui.Rows do
			expect.near(row.Needle.Position.X.Scale, 0)
			expect.equal(row.Needle.BackgroundColor3, c.OUT_ZONE)
		end
		ui.Gui:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = BreakerController.makeGui(cfg)
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "BreakerGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		expect.truthy(window:FindFirstChild("Led") ~= nil) -- the status lamp
		ui.Gui:Destroy()
	end)
end
