--!strict
-- The station side of the lobby (pure logic, used by CrewServer).
-- A crew from the lobby arrives in a reserved server with TeleportData { CrewSize = n }.
-- TeleportData passes through the client, so it is only a hint: it is clamped and only decides
-- how long the station waits before the first day.

local Config = require(script.Parent.Config)

local Crew = {}

export type ServerKind = "Studio" | "Reserved" | "Vip" | "Public"

type LobbyConfig = { LobbyPlaceId: number, BounceToLobby: boolean }

-- privateServerId / privateServerOwnerId: game.PrivateServerId / game.PrivateServerOwnerId
function Crew.serverKind(privateServerId: string, privateServerOwnerId: number, isStudio: boolean): ServerKind
	if isStudio then
		return "Studio"
	end
	if privateServerId ~= "" then
		return if privateServerOwnerId == 0 then "Reserved" else "Vip"
	end
	return "Public"
end

-- The crew size from a player's TeleportData, or nil if it is missing or broken.
function Crew.readSize(data: any): number?
	if type(data) ~= "table" then
		return nil
	end
	local size = data.CrewSize
	if type(size) ~= "number" or size ~= size then -- size ~= size: NaN
		return nil
	end
	local sizes = Config.Lobby.RoomSizes
	local biggest = sizes[#sizes]
	return math.clamp(math.floor(size + 0.5), 1, biggest)
end

-- expected nil = unknown crew size: start right away.
function Crew.ready(arrived: number, expected: number?, firstArrivedAt: number, now: number, waitSeconds: number): boolean
	if expected == nil or arrived >= expected then
		return true
	end
	return now - firstArrivedAt >= waitSeconds
end

function Crew.waitText(arrived: number, expected: number): string
	return string.format("WAITING FOR CREW %d/%d", arrived, expected)
end

-- Should a player landing on this server be sent to the lobby?
function Crew.shouldBounce(kind: ServerKind, cfg: LobbyConfig): boolean
	return kind == "Public" and cfg.BounceToLobby and cfg.LobbyPlaceId ~= 0
end

-- Can players go back to the lobby from this server (the "Exit to lobby" button)?
-- The lobby sends a training-shift player with TeleportData { Mode = "Tutorial" }.
function Crew.readMode(data: any): string?
	if type(data) == "table" and data.Mode == "Tutorial" then
		return "Tutorial"
	end
	return nil
end

-- A training shift: a reserved server from the lobby's TUTORIAL, or Studio with the test switch
-- (the place's Workspace attribute StudioTutorial).
function Crew.isTutorial(kind: ServerKind, data: any, studioSwitch: boolean): boolean
	if kind == "Studio" then
		return studioSwitch
	end
	return kind == "Reserved" and Crew.readMode(data) == "Tutorial"
end

function Crew.canExitToLobby(kind: ServerKind, cfg: LobbyConfig): boolean
	return kind ~= "Studio" and cfg.LobbyPlaceId ~= 0
end

return Crew
