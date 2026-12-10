-- Tests for StarterPlayerScripts.Client.PowerPanelController: the reactor power window.
return function(t)
	local PowerPanelController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.PowerPanelController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with a slider", function()
		local ui = PowerPanelController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Bar:IsA("Frame"))
		expect.truthy(ui.Fill:IsA("Frame"))
		ui.Gui:Destroy()
	end)

	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = PowerPanelController.makeGui()
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("draw fills the bar and writes the setting", function()
		local ui = PowerPanelController.makeGui()
		PowerPanelController.draw(ui, 0.7, 168, 1.6)
		expect.near(ui.Fill.Size.X.Scale, 0.7)
		expect.equal(ui.Value.Text, "REACTOR POWER: 70%")
		expect.equal(ui.Info.Text, "OUTPUT: 168 MW    WEAR: x1.6")
		ui.Gui:Destroy()
	end)

	-- user, 2026-12-07: the power window stayed open next to the next task's window. It closes when
	-- another game window opens after it; one that was already open does not shut it.
	t.test("otherOpened: true only for a game window that opened since the last look", function()
		local GameWindow = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.GameWindow)
		local root = Instance.new("Folder")
		local ui = PowerPanelController.makeGui()
		ui.Gui.Parent = root
		ui.Gui.Enabled = true
		local shop = Instance.new("ScreenGui")
		GameWindow.mark(shop)
		shop.Enabled = true
		shop.Parent = root -- open before the power window: it stays
		local seen = GameWindow.asSet(GameWindow.openOnes(root, ui.Gui))
		local opened
		opened, seen = PowerPanelController.otherOpened(seen, root, ui.Gui)
		expect.falsy(opened)
		local cctv = Instance.new("ScreenGui")
		cctv.Parent = root
		GameWindow.setOpen(cctv, true) -- the CCTV view starts
		opened, seen = PowerPanelController.otherOpened(seen, root, ui.Gui)
		expect.truthy(opened)
		opened = PowerPanelController.otherOpened(seen, root, ui.Gui)
		expect.falsy(opened)
		root:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = PowerPanelController.makeGui()
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "PowerPanelGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)
end
