-- Tests for StarterPlayerScripts.Client.ServerRepairController: the window with two 3x3 screens.
-- Left: shows the sequence (not clickable). Right: the player presses the buttons.
return function(t)
	local ServerRepairController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ServerRepairController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with two screens of 9 buttons", function()
		local ui = ServerRepairController.makeGui(9)
		expect.falsy(ui.Gui.Enabled)
		expect.equal(#ui.Show, 9)
		expect.equal(#ui.Press, 9)
		ui.Gui:Destroy()
	end)

	t.test("the left screen cannot be clicked, the right one can", function()
		local ui = ServerRepairController.makeGui(9)
		for _, button in ui.Show do
			expect.falsy(button:IsA("GuiButton"))
		end
		for _, button in ui.Press do
			expect.truthy(button:IsA("GuiButton"))
		end
		ui.Gui:Destroy()
	end)

	t.test("the left screen is left of the right one, and each is a 3x3 grid", function()
		local ui = ServerRepairController.makeGui(9)
		expect.truthy(ui.ShowScreen.Position.X.Offset + ui.ShowScreen.Size.X.Offset <= ui.PressScreen.Position.X.Offset)
		-- button 1 top left, 3 top right, 7 bottom left (reading order)
		local b1, b3, b7 = ui.Press[1], ui.Press[3], ui.Press[7]
		expect.truthy(b3.Position.X.Offset > b1.Position.X.Offset)
		expect.equal(b3.Position.Y.Offset, b1.Position.Y.Offset)
		expect.truthy(b7.Position.Y.Offset > b1.Position.Y.Offset)
		expect.equal(b7.Position.X.Offset, b1.Position.X.Offset)
		ui.Gui:Destroy()
	end)

	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = ServerRepairController.makeGui(9)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("light paints one button green, red or back to dark", function()
		local ui = ServerRepairController.makeGui(9)
		local dark = ui.Show[2].BackgroundColor3
		ServerRepairController.light(ui.Show, 2, "Green")
		local lit = ui.Show[2].BackgroundColor3
		expect.truthy(lit.G > 0.6 and lit.R < 0.5)
		expect.equal(ui.Show[1].BackgroundColor3, dark) -- only that one
		ServerRepairController.light(ui.Show, 2, "Red")
		expect.truthy(ui.Show[2].BackgroundColor3.R > 0.6)
		ServerRepairController.light(ui.Show, 2, nil)
		expect.equal(ui.Show[2].BackgroundColor3, dark)
		ServerRepairController.light(ui.Show, 99, "Green") -- no such button: nothing happens
		ui.Gui:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = ServerRepairController.makeGui(9)
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "ServerRepairGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		expect.truthy(window:FindFirstChild("Led") ~= nil) -- the status lamp
		ui.Gui:Destroy()
	end)
end
