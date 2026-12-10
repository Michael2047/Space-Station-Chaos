--!strict
-- The LEAVE [Q] button a player sees while standing inside a pad's barrier (the barrier keeps them
-- from walking off by accident). The lobby client shows it while the server's OnPad attribute is
-- set; pressing it (or Config.Lobby.LeaveKey) only asks the server ("Leave"), which checks it.

local Config = require(script.Parent.Config)

local LobbyLeave = {}

export type Ui = { Gui: ScreenGui, Button: TextButton }

-- kit: the station's PanelKit (src/client/PanelKit.luau)
function LobbyLeave.makeGui(kit: any): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "LobbyLeaveGui"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 10

	local button = Instance.new("TextButton")
	button.Name = "Leave"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.new(0.5, 0, 1, -40)
	button.Size = UDim2.fromOffset(220, 56)
	button.Text = "LEAVE [Q]"
	button.TextSize = 26
	kit.button(button)
	button.Parent = gui

	return { Gui = gui, Button = button }
end

function LobbyLeave.isLeaveKey(keyCode: Enum.KeyCode?): boolean
	return keyCode ~= nil and keyCode == Config.Lobby.LeaveKey
end

function LobbyLeave.setShown(ui: Ui, shown: boolean)
	ui.Gui.Enabled = shown
end

return LobbyLeave
