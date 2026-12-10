--!strict
-- The station side of the lobby.
--  * Reserved server (a crew from the lobby): waitForCrew() yields until the whole crew loaded
--    (or Config.Lobby.CrewWaitSeconds ran out); init starts the station only after that.
--  * Public server while BounceToLobby is on: every player is sent to the lobby.
--  * During the shift summary a player may press "Exit to lobby" (CrewEvent "ExitToLobby"):
--    only that player leaves. When the summary ends, DayServer sends everyone (sendAll).
--
--  * A training shift (the lobby's TUTORIAL, TeleportData { Mode = "Tutorial" }; in Studio the
--    Workspace attribute StudioTutorial): CrewState.Tutorial = true before the station starts
--    (Shared.GameMode).
--
-- Replicated as attributes of ReplicatedStorage.CrewState:
--   Waiting (string "WAITING FOR CREW 2/3", nil when not waiting), CanExitToLobby (boolean),
--   Tutorial (true on a training shift)
-- Remote CrewEvent (client -> server): ("ExitToLobby"); (server -> client): ("ExitFailed")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Crew = require(ReplicatedStorage.Shared.Crew)
local RemoteGuard = require(script.Parent.RemoteGuard)

local EXIT_COOLDOWN = 3 -- seconds between two "Exit to lobby" presses of one player

local CrewServer = {}

export type Api = {
	kind: Crew.ServerKind,
	waitForCrew: () -> (),
	sendAll: () -> boolean, -- everyone to the lobby; false when there is none (Studio)
	sendOne: (Player) -> boolean, -- one player to the lobby; false when there is none (Studio)
}

local function teleportToLobby(players: { Player }): (boolean, string?)
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Config.Lobby.LobbyPlaceId, players)
	end)
	return ok, if ok then nil else tostring(err)
end

function CrewServer.start(): Api
	local state = ReplicatedStorage.CrewState
	local crewEvent = ReplicatedStorage.Remotes.CrewEvent :: RemoteEvent
	local dayState = ReplicatedStorage.DayState
	local kind = Crew.serverKind(game.PrivateServerId, game.PrivateServerOwnerId, RunService:IsStudio())
	state:SetAttribute("CanExitToLobby", Crew.canExitToLobby(kind, Config.Lobby))
	if kind == "Studio" and Crew.isTutorial(kind, nil, workspace:GetAttribute("StudioTutorial") == true) then
		state:SetAttribute("Tutorial", true)
	end

	if Crew.shouldBounce(kind, Config.Lobby) then
		local function bounce(player: Player)
			local ok, err = teleportToLobby({ player })
			if not ok then
				warn("[Crew] could not send " .. player.Name .. " to the lobby: " .. tostring(err))
			end
		end
		Players.PlayerAdded:Connect(bounce)
		for _, player in Players:GetPlayers() do
			task.spawn(bounce, player)
		end
	end

	-- "Exit to lobby": only during the shift summary (DayState.RoundOver), checked here, not on the client
	local lastExit: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player)
		lastExit[player] = nil
	end)
	RemoteGuard.connect(crewEvent, function(player: Player, action: any)
		if action ~= "ExitToLobby" then
			return
		end
		if not Crew.canExitToLobby(kind, Config.Lobby) or dayState:GetAttribute("RoundOver") ~= true then
			return
		end
		local now = os.clock()
		if lastExit[player] and now - lastExit[player] < EXIT_COOLDOWN then
			return
		end
		lastExit[player] = now
		local ok, err = teleportToLobby({ player })
		if not ok then
			warn("[Crew] exit to lobby failed for " .. player.Name .. ": " .. tostring(err))
			crewEvent:FireClient(player, "ExitFailed")
		end
	end)

	local function waitForCrew()
		if kind ~= "Reserved" then
			return
		end
		while #Players:GetPlayers() == 0 do
			Players.PlayerAdded:Wait()
		end
		local firstArrivedAt = os.clock()
		local expected: number? = nil
		for _, player in Players:GetPlayers() do
			local data = player:GetJoinData().TeleportData
			expected = Crew.readSize(data)
			if Crew.isTutorial(kind, data, false) then
				state:SetAttribute("Tutorial", true)
			end
			if expected then
				break
			end
		end
		while true do
			local arrived = #Players:GetPlayers()
			if Crew.ready(arrived, expected, firstArrivedAt, os.clock(), Config.Lobby.CrewWaitSeconds) then
				break
			end
			state:SetAttribute("Waiting", Crew.waitText(arrived, expected :: number))
			task.wait(0.25)
		end
		state:SetAttribute("Waiting", nil)
	end

	local function sendAll(): boolean
		local players = Players:GetPlayers()
		if not Crew.canExitToLobby(kind, Config.Lobby) or #players == 0 then
			return false
		end
		local ok, err = teleportToLobby(players)
		if not ok then
			warn("[Crew] could not send everyone to the lobby: " .. tostring(err))
		end
		return ok
	end

	local function sendOne(player: Player): boolean
		if not Crew.canExitToLobby(kind, Config.Lobby) then
			return false
		end
		local ok, err = teleportToLobby({ player })
		if not ok then
			warn("[Crew] could not send " .. player.Name .. " to the lobby: " .. tostring(err))
		end
		return ok
	end

	return { kind = kind, waitForCrew = waitForCrew, sendAll = sendAll, sendOne = sendOne }
end

return CrewServer
