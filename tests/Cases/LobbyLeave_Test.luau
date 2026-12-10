-- Tests for ReplicatedStorage.Shared.LobbyLeave: the LEAVE [Q] button a player sees while standing
-- inside a pad's barrier (the barrier keeps them from walking off by accident; user's choice
-- 2026-12-06: leave with the button or the Q key).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local LobbyLeave = require(ReplicatedStorage.Shared.LobbyLeave)
	local Config = require(ReplicatedStorage.Shared.Config)
	local Palette = require(ReplicatedStorage.Shared.Palette)
	local PanelKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.PanelKit)
	local expect = t.expect

	t.test("makeGui: a hidden screen with a LEAVE [Q] button, kept over respawns", function()
		local ui = LobbyLeave.makeGui(PanelKit)
		expect.equal(ui.Gui.Name, "LobbyLeaveGui")
		expect.falsy(ui.Gui.Enabled)
		expect.falsy(ui.Gui.ResetOnSpawn)
		expect.truthy(ui.Button:IsDescendantOf(ui.Gui))
		expect.equal(ui.Button.Text, "LEAVE [Q]")
		expect.equal(ui.Button.BackgroundColor3, Palette.HazardYellow) -- yellow = can be pressed
		ui.Gui:Destroy()
	end)

	t.test("the leave key is Q, from the config", function()
		expect.equal(Config.Lobby.LeaveKey, Enum.KeyCode.Q)
		expect.truthy(LobbyLeave.isLeaveKey(Enum.KeyCode.Q))
		expect.falsy(LobbyLeave.isLeaveKey(Enum.KeyCode.E))
		expect.falsy(LobbyLeave.isLeaveKey(nil))
	end)

	t.test("setShown: shows / hides the screen", function()
		local ui = LobbyLeave.makeGui(PanelKit)
		LobbyLeave.setShown(ui, true)
		expect.truthy(ui.Gui.Enabled)
		LobbyLeave.setShown(ui, false)
		expect.falsy(ui.Gui.Enabled)
		ui.Gui:Destroy()
	end)
end
