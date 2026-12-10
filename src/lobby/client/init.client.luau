-- The lobby place's client (lobby.project.json): the TUTORIAL / PLAY menu (Shared.LobbyMenu, drawn
-- with the station's PanelKit).
-- LobbyServer decides whether to show it (once ever) after "Ready"; the buttons only ask the server.
-- LEAVE [Q] (Shared.LobbyLeave): shown while the server's OnPad attribute says we stand inside a
-- pad's barrier; it only asks the server to let us out ("Leave").
-- The gems counter (Shared.GemCounter), top right: only here, the station place has none.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LobbyMenu = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LobbyMenu"))
local LobbyLeave = require(ReplicatedStorage.Shared:WaitForChild("LobbyLeave"))
local PanelKit = require(script:WaitForChild("PanelKit")) -- src/client/PanelKit.luau (lobby.project.json)

-- quiet background music: Config.Music.LobbySongs in random order (src/client/MusicController.luau)
task.spawn(function()
	require(script:WaitForChild("MusicController")).startLobby()
end)

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("LobbyEvent") :: RemoteEvent

local ui = LobbyMenu.makeGui(PanelKit)
ui.Gui.Parent = player:WaitForChild("PlayerGui")
local busy = false

ui.Tutorial.Activated:Connect(function()
	if busy then
		return
	end
	busy = true
	PanelKit.play(ui.Window, "Click")
	LobbyMenu.setBusy(ui, "TELEPORTING...")
	remote:FireServer("Tutorial")
end)

ui.Play.Activated:Connect(function()
	if busy then
		return
	end
	busy = true
	PanelKit.play(ui.Window, "Click")
	remote:FireServer("Play")
end)

remote.OnClientEvent:Connect(function(kind: any)
	if kind == "Menu" then
		busy = false
		LobbyMenu.setBusy(ui, nil)
		ui.Gui.Enabled = true
	elseif kind == "Close" then
		ui.Gui.Enabled = false
	elseif kind == "Failed" then
		busy = false
		LobbyMenu.setBusy(ui, nil)
		ui.Status.Text = "TELEPORT FAILED, TRY AGAIN"
		PanelKit.flashError(ui.Window)
	end
end)

-- LEAVE [Q] while standing on a pad
local leave = LobbyLeave.makeGui(PanelKit)
leave.Gui.Parent = player:WaitForChild("PlayerGui")
local function askLeave()
	if leave.Gui.Enabled then
		PanelKit.play(ui.Window, "Click") -- the menu window holds the panel sounds
		remote:FireServer("Leave")
	end
end
local function refreshLeave()
	LobbyLeave.setShown(leave, player:GetAttribute("OnPad") == true)
end
player:GetAttributeChangedSignal("OnPad"):Connect(refreshLeave)
refreshLeave()
leave.Button.Activated:Connect(askLeave)
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if not processed and LobbyLeave.isLeaveKey(input.KeyCode) then
		askLeave()
	end
end)

-- the gems counter, top right (lobby only): shows the "Gems" attribute LobbyServer sets from the save
local GemCounter = require(ReplicatedStorage.Shared:WaitForChild("GemCounter"))
local gems = GemCounter.makeGui()
gems.Gui.Parent = player:WaitForChild("PlayerGui")
GemCounter.autoScale(gems, workspace.CurrentCamera)
GemCounter.bind(gems, player)

remote:FireServer("Ready")
