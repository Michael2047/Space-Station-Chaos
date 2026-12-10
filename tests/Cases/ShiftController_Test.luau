-- Tests for StarterPlayerScripts.Client.ShiftController: the end-of-shift screen. Over the game-over
-- scene (GameOverController) a station panel appears when the intro is over: a title, the days
-- appearing one by one, then PLAY AGAIN / EXIT TO LOBBY with the vote and the countdown under them.
return function(t)
	local ShiftController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ShiftController)
	local expect = t.expect

	t.test("makeGui builds a hidden screen with a station panel, the texts and both buttons", function()
		local ui = ShiftController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Window:IsA("Frame") and ui.Title:IsDescendantOf(ui.Window))
		expect.truthy(ui.PlayAgain:IsDescendantOf(ui.Window))
		expect.truthy(ui.Title:IsA("TextLabel"))
		expect.truthy(ui.Subtitle:IsA("TextLabel"))
		expect.truthy(ui.Lines:IsA("TextLabel"))
		expect.truthy(ui.PlayAgain:IsA("TextButton"))
		expect.truthy(ui.Exit:IsA("TextButton"))
		expect.equal(ui.PlayAgain.Text, "PLAY AGAIN")
		expect.equal(ui.Exit.Text, "EXIT TO LOBBY")
		ui.Gui:Destroy()
	end)

	-- columns of the day lines line up only in a monospaced font
	t.test("the day lines use a monospaced font", function()
		local ui = ShiftController.makeGui()
		expect.truthy(string.find(ui.Lines.FontFace.Family, "RobotoMono", 1, true) ~= nil)
		ui.Gui:Destroy()
	end)

	-- The scene plays behind the screen: nothing may black it out (user, 2026-12-02).
	t.test("no full-screen frame hides the scene behind the panel", function()
		local ui = ShiftController.makeGui()
		for _, f in ui.Gui:GetChildren() do
			if f:IsA("GuiObject") and f.Size.X.Scale >= 1 and f.Size.Y.Scale >= 1 then
				expect.truthy(f.BackgroundTransparency >= 0.4)
			end
		end
		ui.Gui:Destroy()
	end)

	-- The panel waits for the intro (the explosion, the camera pulling back).
	t.test("begin keeps the panel hidden; showPanel shows it", function()
		local ui = ShiftController.makeGui()
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "", Lines = {} })
		expect.truthy(ui.Gui.Enabled)
		expect.falsy(ui.Window.Visible)
		ShiftController.showPanel(ui)
		expect.truthy(ui.Window.Visible)
		ui.Gui:Destroy()
	end)

	-- first person locks the mouse; the screen must free it to press the buttons
	t.test("the buttons free the mouse (Modal)", function()
		local ui = ShiftController.makeGui()
		expect.truthy(ui.PlayAgain.Modal)
		ui.Gui:Destroy()
	end)

	t.test("begin shows the title, no lines and no buttons yet", function()
		local ui = ShiftController.makeGui()
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "Engine exploded on cycle 2", Lines = { "a", "b" } })
		expect.truthy(ui.Gui.Enabled)
		expect.equal(ui.Title.Text, "GAME OVER")
		expect.equal(ui.Subtitle.Text, "Engine exploded on cycle 2")
		expect.equal(ui.Lines.Text, "")
		expect.falsy(ui.Buttons.Visible)
		ui.Gui:Destroy()
	end)

	-- bankruptcy (2026-12-07): its own title and a red BANKRUPT stamp on the panel
	t.test("showPanel puts the summary's stamp on the panel in red; no stamp otherwise", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = ShiftController.makeGui()
		ShiftController.begin(ui, { Title = "SHIP BANKRUPT", Subtitle = "", Lines = {}, Stamp = "BANKRUPT" })
		ShiftController.showPanel(ui)
		local stamp = ui.Window:FindFirstChild("Stamp") :: TextLabel
		expect.truthy(stamp ~= nil and stamp.Visible)
		expect.equal(stamp.Text, "BANKRUPT")
		expect.equal(stamp.TextColor3, Palette.AlarmRed)
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "", Lines = {} })
		ShiftController.showPanel(ui)
		expect.falsy(stamp.Visible)
		ui.Gui:Destroy()
	end)

	t.test("reveal shows the first lines", function()
		local ui = ShiftController.makeGui()
		local summary = { Title = "GAME OVER", Subtitle = "", Lines = { "a", "b", "c" } }
		ShiftController.begin(ui, summary)
		ShiftController.reveal(ui, summary, 2)
		expect.equal(ui.Lines.Text, "a\nb")
		ui.Gui:Destroy()
	end)

	t.test("showChoice: both buttons with a lobby, only PLAY AGAIN without one (Studio)", function()
		local ui = ShiftController.makeGui()
		ShiftController.showChoice(ui, true)
		expect.truthy(ui.Buttons.Visible)
		expect.truthy(ui.PlayAgain.Visible)
		expect.truthy(ui.Exit.Visible)
		ShiftController.showChoice(ui, false)
		expect.truthy(ui.PlayAgain.Visible)
		expect.falsy(ui.Exit.Visible)
		ui.Gui:Destroy()
	end)

	t.test("draw: the vote after PLAY AGAIN and the countdown", function()
		local ui = ShiftController.makeGui()
		ShiftController.showChoice(ui, true)
		ShiftController.draw(ui, { Voted = true, Votes = 1, Needed = 3, SecondsLeft = 41.5, ToLobby = true })
		expect.falsy(ui.PlayAgain.Visible) -- pressed: it turns into the waiting line
		expect.equal(ui.Status.Text, "Waiting for the crew 1/3")
		expect.equal(ui.Countdown.Text, "Back to the lobby in 42 s")
		ui.Gui:Destroy()
	end)

	t.test("draw before voting shows the button and how many already pressed", function()
		local ui = ShiftController.makeGui()
		ShiftController.showChoice(ui, false)
		ShiftController.draw(ui, { Voted = false, Votes = 1, Needed = 2, SecondsLeft = 10, ToLobby = false })
		expect.truthy(ui.PlayAgain.Visible)
		expect.equal(ui.Status.Text, "Waiting for the crew 1/2")
		expect.equal(ui.Countdown.Text, "New mission in 10 s")
		ShiftController.draw(ui, { Voted = false, Votes = 0, Needed = 2, SecondsLeft = 10, ToLobby = false })
		expect.equal(ui.Status.Text, "") -- nobody pressed yet: no waiting line
		ui.Gui:Destroy()
	end)

	t.test("draw after EXIT TO LOBBY hides both buttons; a failed exit shows a message", function()
		local ui = ShiftController.makeGui()
		ShiftController.showChoice(ui, true)
		ShiftController.draw(ui, { Leaving = true, Votes = 1, Needed = 2, SecondsLeft = 5, ToLobby = true })
		expect.falsy(ui.PlayAgain.Visible)
		expect.falsy(ui.Exit.Visible)
		expect.equal(ui.Status.Text, "Returning to the lobby...")
		ShiftController.showChoice(ui, true)
		ShiftController.draw(ui, { Message = "Could not reach the lobby, try again", Votes = 1, Needed = 2, ToLobby = true })
		expect.truthy(ui.Exit.Visible)
		expect.equal(ui.Status.Text, "Could not reach the lobby, try again")
		ui.Gui:Destroy()
	end)

	t.test("the screen is above the dead player's screen", function()
		local ui = ShiftController.makeGui()
		expect.truthy(ui.Gui.DisplayOrder > 40) -- DeathController
		ui.Gui:Destroy()
	end)

	t.test("hide hides the screen", function()
		local ui = ShiftController.makeGui()
		ShiftController.begin(ui, { Title = "x", Subtitle = "", Lines = {} })
		ShiftController.hide(ui)
		expect.falsy(ui.Gui.Enabled)
		ui.Gui:Destroy()
	end)
	-- the mouse arrow: the game hides it (first person: the dot is the cursor), the buttons
	-- (Modal) only free the mouse, so the screen must show the arrow itself

	t.test("syncCursor shows the arrow once the buttons are there", function()
		local ui = ShiftController.makeGui()
		local input = { MouseIconEnabled = false }
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "", Lines = {} })
		ShiftController.syncCursor(input, ui)
		expect.falsy(input.MouseIconEnabled) -- only the scene so far
		ShiftController.showPanel(ui)
		ShiftController.showChoice(ui, true)
		ShiftController.syncCursor(input, ui)
		expect.truthy(input.MouseIconEnabled)
		ui.Gui:Destroy()
	end)

	t.test("syncCursor turns the arrow back on if something else hid it (the dead screen closing)", function()
		local ui = ShiftController.makeGui()
		local input = { MouseIconEnabled = true }
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "", Lines = {} })
		ShiftController.showChoice(ui, false)
		input.MouseIconEnabled = false -- DeathController: revived at the round's end
		ShiftController.syncCursor(input, ui)
		expect.truthy(input.MouseIconEnabled)
		ui.Gui:Destroy()
	end)

	t.test("hideCursor hides the arrow again for first person when the screen goes", function()
		local ui = ShiftController.makeGui()
		local input = { MouseIconEnabled = false }
		ShiftController.begin(ui, { Title = "GAME OVER", Subtitle = "", Lines = {} })
		ShiftController.showChoice(ui, true)
		ShiftController.syncCursor(input, ui)
		ShiftController.hide(ui)
		ShiftController.hideCursor(input)
		expect.falsy(input.MouseIconEnabled)
		ui.Gui:Destroy()
	end)
	-- the world rank (user, 2026-12-07): comes a moment after the shift's end (the server asks the
	-- records first), a line under the stats; nothing when it never comes
	t.test("showRank: the rank line under the stats; hidden until it comes", function()
		local ui = ShiftController.makeGui()
		expect.falsy(ui.Rank.Visible)
		ShiftController.showRank(ui, "World rank: #57  ·  This week: #3")
		expect.truthy(ui.Rank.Visible)
		expect.equal(ui.Rank.Text, "World rank: #57  ·  This week: #3")
		ShiftController.showRank(ui, nil)
		expect.falsy(ui.Rank.Visible)
		ui.Gui:Destroy()
	end)
end
