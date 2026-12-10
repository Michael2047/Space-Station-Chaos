-- Tests for StarterPlayerScripts.Client.ValveController: the valve mini game window.
-- The game is first person (the mouse is locked), so the window must free the mouse while open.
return function(t)
	local ValveController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ValveController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with a dial, a needle and a zone", function()
		local ui = ValveController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Dial:IsA("Frame"))
		expect.truthy(ui.Needle:IsA("Frame"))
		expect.truthy(ui.Zone:IsA("Frame"))
		expect.truthy(ui.Close:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- A visible Modal button frees the mouse in first person (Roblox rule).
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = ValveController.makeGui()
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- The mouse arrow shows only while the window is open; in first person the dot is the cursor.
	t.test("showCursor shows the arrow only while the window is open", function()
		local input = { MouseIconEnabled = true }
		ValveController.showCursor(input, false)
		expect.falsy(input.MouseIconEnabled)
		ValveController.showCursor(input, true)
		expect.truthy(input.MouseIconEnabled)
	end)

	-- A / D (or the arrow keys) turn the valve: left -1, right +1, both or none 0
	t.test("direction from the keys held", function()
		expect.equal(ValveController.direction(true, false), -1)
		expect.equal(ValveController.direction(false, true), 1)
		expect.equal(ValveController.direction(true, true), 0)
		expect.equal(ValveController.direction(false, false), 0)
	end)

	t.test("drawDial turns the needle and the zone to their angles", function()
		local ui = ValveController.makeGui()
		ValveController.drawDial(ui, 40, -60, 0, false)
		expect.equal(ui.Needle.Rotation, 40)
		expect.equal(ui.Zone.Rotation, -60)
		ui.Gui:Destroy()
	end)

	t.test("drawDial shows how full the bar is, as a bar and in percent", function()
		local cfg = require(game:GetService("ReplicatedStorage").Shared.Config).Valve
		local ui = ValveController.makeGui()
		ValveController.drawDial(ui, 0, 0, cfg.FillSeconds / 2, true)
		expect.near(ui.HoldFill.Size.X.Scale, 0.5)
		expect.equal(ui.Progress.Text, "FLOW 50%")
		ValveController.drawDial(ui, 0, 0, cfg.FillSeconds * 3, true)
		expect.near(ui.HoldFill.Size.X.Scale, 1)
		expect.equal(ui.Progress.Text, "FLOW 100%")
		ValveController.drawDial(ui, 0, 0, 0, false)
		expect.equal(ui.Progress.Text, "FLOW 0%")
		ui.Gui:Destroy()
	end)

	t.test("drawDial: the needle glows green in the zone, cream outside", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = ValveController.makeGui()
		local line = ui.Needle:FindFirstChildOfClass("Frame") :: Frame
		ValveController.drawDial(ui, 0, 0, 1, true)
		expect.equal(line.BackgroundColor3, Palette.StatusGreen)
		ValveController.drawDial(ui, 90, 0, 1, false)
		expect.equal(line.BackgroundColor3, Palette.PaperCream)
		ui.Gui:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = ValveController.makeGui()
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "ValveGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- user, 2026-12-08: on a phone the valve could not be turned (A / D only). Two big hold
	-- buttons beside the dial turn it with a finger (or the mouse).
	t.test("makeGui: a turn-left and a turn-right button beside the dial, inside the window", function()
		local ui = ValveController.makeGui()
		local window = ui.Close.Parent :: Frame
		for _, b in { ui.TurnLeft, ui.TurnRight } do
			expect.truthy(b:IsA("TextButton"))
			expect.equal(b.Parent, window)
			expect.truthy(b.Size.X.Offset >= 56 and b.Size.Y.Offset >= 56) -- big enough for a thumb
			expect.equal(b.Position.X.Scale, 0) -- placed in window pixels
		end
		local w = window.Size.X.Offset
		local dialLeft = (w - ui.Dial.Size.X.Offset) / 2
		local dialRight = dialLeft + ui.Dial.Size.X.Offset
		expect.truthy(ui.TurnLeft.Position.X.Offset >= 0)
		expect.truthy(ui.TurnLeft.Position.X.Offset + ui.TurnLeft.Size.X.Offset <= dialLeft)
		expect.truthy(ui.TurnRight.Position.X.Offset >= dialRight)
		expect.truthy(ui.TurnRight.Position.X.Offset + ui.TurnRight.Size.X.Offset <= w)
		ui.Gui:Destroy()
	end)

	t.test("holdDirection: the keys or the buttons, left -1, right +1, both 0", function()
		expect.equal(ValveController.holdDirection({ KeyLeft = true }), -1)
		expect.equal(ValveController.holdDirection({ ButtonRight = true }), 1)
		expect.equal(ValveController.holdDirection({ KeyLeft = true, ButtonLeft = true }), -1)
		expect.equal(ValveController.holdDirection({ ButtonLeft = true, KeyRight = true }), 0)
		expect.equal(ValveController.holdDirection({}), 0)
	end)

	t.test("isPress: a mouse button or a finger starts a hold, nothing else", function()
		expect.truthy(ValveController.isPress(Enum.UserInputType.MouseButton1))
		expect.truthy(ValveController.isPress(Enum.UserInputType.Touch))
		expect.falsy(ValveController.isPress(Enum.UserInputType.MouseMovement))
		expect.falsy(ValveController.isPress(Enum.UserInputType.Keyboard))
	end)
end
