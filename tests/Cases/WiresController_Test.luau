-- Tests for StarterPlayerScripts.Client.WiresController: the wire-connecting window.
return function(t)
	local WiresController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.WiresController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with plugs on both sides", function()
		local ui = WiresController.makeGui(4)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.equal(#ui.Left, 4)
		expect.equal(#ui.Right, 4)
		expect.truthy(ui.Left[1]:IsA("GuiObject"))
		expect.truthy(ui.Close:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- first person locks the mouse; a visible Modal button frees it so the wires can be dragged
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = WiresController.makeGui(4)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- lineGeometry: a wire is a thin frame from one point to another
	t.test("lineGeometry of a horizontal line", function()
		local center, length, angle = WiresController.lineGeometry(Vector2.new(0, 0), Vector2.new(10, 0))
		expect.near(center.X, 5)
		expect.near(center.Y, 0)
		expect.near(length, 10)
		expect.near(angle, 0)
	end)

	t.test("lineGeometry of a line going down (screen Y grows down)", function()
		local center, length, angle = WiresController.lineGeometry(Vector2.new(0, 0), Vector2.new(0, 10))
		expect.near(center.Y, 5)
		expect.near(length, 10)
		expect.near(angle, 90)
	end)

	t.test("lineGeometry of a zero-length line", function()
		local _, length, angle = WiresController.lineGeometry(Vector2.new(3, 3), Vector2.new(3, 3))
		expect.near(length, 0)
		expect.near(angle, 0)
	end)

	-- indexAt: which plug the mouse was released over (boxes are screen rectangles)
	local BOXES = {
		{ Position = Vector2.new(100, 100), Size = Vector2.new(40, 20) },
		{ Position = Vector2.new(100, 150), Size = Vector2.new(40, 20) },
	}

	t.test("indexAt finds the plug under the point", function()
		expect.equal(WiresController.indexAt(Vector2.new(110, 110), BOXES), 1)
		expect.equal(WiresController.indexAt(Vector2.new(139, 169), BOXES), 2)
	end)

	t.test("indexAt is generous by a few pixels around a plug", function()
		expect.equal(WiresController.indexAt(Vector2.new(95, 110), BOXES), 1)
	end)

	t.test("indexAt is nil between and far from plugs", function()
		expect.equal(WiresController.indexAt(Vector2.new(120, 135), BOXES), nil)
		expect.equal(WiresController.indexAt(Vector2.new(0, 0), BOXES), nil)
		expect.equal(WiresController.indexAt(Vector2.new(0, 0), {}), nil)
	end)

	-- every color in the config has a screen color
	t.test("every wire color can be drawn", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		for _, name in Config.Wires.Colors do
			expect.equal(typeof(WiresController.COLORS[name]), "Color3")
		end
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = WiresController.makeGui(4)
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "WiresGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)
end
