-- Tests for StarterPlayerScripts.Client.ControlRoomController: the notice line at the bottom.
return function(t)
	local ControlRoomController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ControlRoomController)
	local expect = t.expect

	-- a notice may ask to stay longer (a new tier of difficulty, user 2026-12-07), within limits
	t.test("noticeSeconds: the asked time within 1..15 s, else the usual 2.5 s", function()
		expect.near(ControlRoomController.noticeSeconds(nil), 2.5)
		expect.near(ControlRoomController.noticeSeconds(7), 7)
		expect.near(ControlRoomController.noticeSeconds(0.2), 1)
		expect.near(ControlRoomController.noticeSeconds(999), 15)
		expect.near(ControlRoomController.noticeSeconds(0 / 0), 2.5)
		expect.near(ControlRoomController.noticeSeconds("7"), 2.5)
	end)
	-- user, 2026-12-08: no way out of the CCTV view on a phone. Roblox draws at most 7 action
	-- buttons and the walking ones already take 5, so the CCTV view's Exit button never appeared.
	-- The view has its own PREV / EXIT / NEXT buttons now.
	t.test("makeGui: the CCTV view has its own PREV / EXIT / NEXT buttons, hidden at first", function()
		local ui = ControlRoomController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.truthy(ui.Buttons:IsA("Frame"))
		expect.falsy(ui.Buttons.Visible)
		expect.equal(ui.Prev.Text, "PREV")
		expect.equal(ui.Exit.Text, "EXIT")
		expect.equal(ui.Next.Text, "NEXT")
		for _, button in { ui.Prev, ui.Exit, ui.Next } do
			expect.truthy(button:IsA("TextButton"))
			expect.truthy(button:IsDescendantOf(ui.Buttons))
			expect.truthy(button.AbsoluteSize.Y >= 0) -- made, not parented to a screen yet
			expect.truthy(button.Size.Y.Offset >= 44) -- big enough for a thumb
		end
		ui.Gui:Destroy()
	end)

	t.test("makeGui: the buttons sit bottom centre, clear of the joystick and the jump button on a Galaxy A06", function()
		local ui = ControlRoomController.makeGui()
		local screen = Vector2.new(705, 338)
		local f = ui.Buttons
		local w, h = f.Size.X.Offset, f.Size.Y.Offset
		local left = f.Position.X.Scale * screen.X + f.Position.X.Offset - f.AnchorPoint.X * w
		local top = f.Position.Y.Scale * screen.Y + f.Position.Y.Offset - f.AnchorPoint.Y * h
		expect.truthy(left >= 110) -- the joystick ring (x 29..103 on the A06)
		expect.truthy(left + w <= 540) -- the jump button and the action buttons round it
		expect.truthy(top + h <= screen.Y)
		expect.truthy(top >= screen.Y / 2)
		ui.Gui:Destroy()
	end)

	t.test("captionText: key hints only where there is a keyboard", function()
		expect.equal(ControlRoomController.captionText("CAM 1/4", false), "CAM 1/4\n[Q] Prev   [E] Next   [X] Exit")
		expect.equal(ControlRoomController.captionText("CAM 1/4", true), "CAM 1/4")
	end)
end
