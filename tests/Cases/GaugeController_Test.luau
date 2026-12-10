-- Tests for StarterPlayerScripts.Client.GaugeController: the pressure release window.
return function(t)
	local GaugeController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.GaugeController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with a gauge, zone, needle and progress", function()
		local ui = GaugeController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Bar:IsA("GuiObject"))
		expect.truthy(ui.Zone:IsA("GuiObject"))
		expect.truthy(ui.Needle:IsA("GuiObject"))
		expect.truthy(ui.Progress:IsA("TextLabel"))
		expect.truthy(ui.Release:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- first person locks the mouse; a visible Modal button frees it so the player can click
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = GaugeController.makeGui()
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- the zone and needle are placed by scale on the bar (0..1)
	t.test("placeZone and placeNeedle put them on the bar", function()
		local ui = GaugeController.makeGui()
		GaugeController.placeZone(ui, 0.5, 0.2)
		expect.near(ui.Zone.Position.X.Scale, 0.4)
		expect.near(ui.Zone.Size.X.Scale, 0.2)
		GaugeController.placeNeedle(ui, 0.75)
		expect.near(ui.Needle.Position.X.Scale, 0.75)
		ui.Gui:Destroy()
	end)

	-- isPress: the click counts when the button goes DOWN (mouse) or the finger touches the screen.
	-- Waiting for the release added ~0.1-0.15 s, the whole time the needle spends in the zone.
	t.test("isPress for a mouse press and a touch", function()
		expect.truthy(GaugeController.isPress({ UserInputType = Enum.UserInputType.MouseButton1 }))
		expect.truthy(GaugeController.isPress({ UserInputType = Enum.UserInputType.Touch }))
	end)

	t.test("isPress ignores other input", function()
		expect.falsy(GaugeController.isPress({ UserInputType = Enum.UserInputType.MouseButton2 }))
		expect.falsy(GaugeController.isPress({ UserInputType = Enum.UserInputType.MouseMovement }))
		expect.falsy(GaugeController.isPress({ UserInputType = Enum.UserInputType.Keyboard }))
	end)

	-- a big target for fingers: tapping the gauge itself counts, not only the button
	t.test("the gauge bar takes presses too", function()
		local ui = GaugeController.makeGui()
		expect.truthy(ui.Bar.Active)
		ui.Gui:Destroy()
	end)

	-- the window draws above the rest of the HUD (day label, radiation bar)
	t.test("the window is above the other HUD", function()
		local ui = GaugeController.makeGui()
		expect.truthy(ui.Gui.DisplayOrder > 0)
		ui.Gui:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = GaugeController.makeGui()
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "GaugeGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)
end
