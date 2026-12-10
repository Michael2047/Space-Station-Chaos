-- Tests for ReplicatedStorage.Shared.LobbyMenu: the TUTORIAL / PLAY window a new player sees once on
-- joining the lobby (lobby client). TUTORIAL: a solo training shift; PLAY: the normal game rooms.
return function(t)
	local LobbyMenu = require(game:GetService("ReplicatedStorage").Shared.LobbyMenu)
	local PanelKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.PanelKit)
	local expect = t.expect

	t.test("makeGui: a hidden window with TUTORIAL and PLAY buttons", function()
		local ui = LobbyMenu.makeGui(PanelKit)
		expect.falsy(ui.Gui.Enabled)
		expect.equal(ui.Tutorial.Text, "TUTORIAL")
		expect.equal(ui.Play.Text, "PLAY")
		expect.truthy(ui.Tutorial:IsDescendantOf(ui.Window))
		expect.truthy(ui.Play:IsDescendantOf(ui.Window))
		expect.falsy(ui.Gui.ResetOnSpawn)
		expect.truthy(ui.Gui.IgnoreGuiInset) -- the dim shade also covers the top bar strip
		ui.Gui:Destroy()
	end)

	t.test("the buttons free the mouse (Modal)", function()
		local ui = LobbyMenu.makeGui(PanelKit)
		expect.truthy(ui.Tutorial.Modal)
		ui.Gui:Destroy()
	end)

	-- the station-panel look (user approved the mockup 2026-12-06)

	t.test("looks like a station panel: title plate, KPP-01 tag, hazard stripe", function()
		local ui = LobbyMenu.makeGui(PanelKit)
		expect.equal(ui.Title.Text, "MISSION ASSIGNMENT")
		expect.equal(ui.Tag.Text, "KPP-01")
		expect.truthy(ui.Window:FindFirstChild("HazardStripe", true) ~= nil)
		ui.Gui:Destroy()
	end)

	t.test("TUTORIAL is Reactor Blue, PLAY is Hazard Yellow; nothing is pure white", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = LobbyMenu.makeGui(PanelKit)
		expect.equal(ui.Tutorial.BackgroundColor3, Palette.ReactorBlue)
		expect.equal(ui.Play.BackgroundColor3, Palette.HazardYellow)
		for _, d in ui.Gui:GetDescendants() do
			if d:IsA("TextLabel") or d:IsA("TextButton") then
				expect.falsy(d.TextColor3 == Color3.new(1, 1, 1))
			end
		end
		ui.Gui:Destroy()
	end)

	t.test("the hint points at the blue TUTORIAL pad (the lobby has no Training room any more)", function()
		local ui = LobbyMenu.makeGui(PanelKit)
		local all = ""
		for _, d in ui.Gui:GetDescendants() do
			if d:IsA("TextLabel") then
				all ..= d.Text .. " | "
			end
		end
		expect.truthy(string.find(all, "blue TUTORIAL pad", 1, true) ~= nil)
		expect.truthy(string.find(all, "Training room", 1, true) == nil)
		ui.Gui:Destroy()
	end)

	t.test("setBusy: while teleporting the buttons can't be pressed and the status says so", function()
		local ui = LobbyMenu.makeGui(PanelKit)
		LobbyMenu.setBusy(ui, "TELEPORTING...")
		expect.falsy(ui.Tutorial.Active)
		expect.falsy(ui.Play.Active)
		expect.equal(ui.Status.Text, "TELEPORTING...")
		LobbyMenu.setBusy(ui, nil)
		expect.truthy(ui.Tutorial.Active)
		expect.truthy(ui.Play.Active)
		expect.equal(ui.Status.Text, "")
		ui.Gui:Destroy()
	end)
end
