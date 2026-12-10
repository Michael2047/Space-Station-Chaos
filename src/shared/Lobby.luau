--!strict
-- Lobby rooms (pure logic, used by the lobby place's server).
-- A room is a pad for Size players. When at least Size players stand on it, a countdown of
-- Config.Lobby.CountdownSeconds starts; someone stepping off resets it. At 0 the room launches:
-- the first Size players to step on are sent to a private station server.

local Config = require(script.Parent.Config)
local Palette = require(script.Parent.Palette)
local PlayerData = require(script.Parent.PlayerData)

local Lobby = {}

export type Room = {
	Size: number,
	EndsAt: number?, -- server time the countdown ends; nil = waiting
	Launching: boolean, -- the crew is being teleported
	Error: string?, -- shown on the sign until ErrorUntil
	ErrorUntil: number?,
}

-- Is the point (a character's root) above the pad's top, within height studs?
function Lobby.isOnPad(position: Vector3, padCFrame: CFrame, padSize: Vector3, height: number): boolean
	local localPos = padCFrame:PointToObjectSpace(position)
	local top = padSize.Y / 2
	return math.abs(localPos.X) <= padSize.X / 2
		and math.abs(localPos.Z) <= padSize.Z / 2
		and localPos.Y >= top - 1
		and localPos.Y <= top + height
end

-- Keeps who stepped on first: old order minus those who left, then the new ones.
function Lobby.syncOrder<T>(order: { T }, inside: { T }): { T }
	local isInside: { [T]: boolean } = {}
	for _, who in inside do
		isInside[who] = true
	end
	local result: { T } = {}
	local seen: { [T]: boolean } = {}
	for _, who in order do
		if isInside[who] and not seen[who] then
			table.insert(result, who)
			seen[who] = true
		end
	end
	for _, who in inside do
		if not seen[who] then
			table.insert(result, who)
			seen[who] = true
		end
	end
	return result
end

function Lobby.pickCrew<T>(order: { T }, size: number): { T }
	local crew: { T } = {}
	for i = 1, math.min(size, #order) do
		crew[i] = order[i]
	end
	return crew
end

function Lobby.newRoom(size: number): Room
	return { Size = size, EndsAt = nil, Launching = false, Error = nil, ErrorUntil = nil }
end

-- One tick of a room with count players on its pad. Returns "Launch" once when the countdown ends.
function Lobby.step(room: Room, count: number, now: number): string?
	if room.Launching then
		return nil
	end
	if count < room.Size then
		room.EndsAt = nil
		return nil
	end
	if room.EndsAt == nil then
		room.EndsAt = now + Config.Lobby.CountdownSeconds
		return nil
	end
	if now >= (room.EndsAt :: number) then
		room.EndsAt = nil
		room.Launching = true
		room.Error = nil
		return "Launch"
	end
	return nil
end

-- The crew was sent: the room is free again.
function Lobby.launched(room: Room)
	room.Launching = false
	room.EndsAt = nil
end

-- The teleport failed: free the room and show why on the sign.
function Lobby.fail(room: Room, message: string, now: number)
	Lobby.launched(room)
	room.Error = message
	room.ErrorUntil = now + Config.Lobby.ErrorSeconds
end

export type RoomParts = { Model: Instance, Pad: BasePart, Sign: BasePart, Size: number, Mode: string? }

-- Rooms on the lobby map: children of folder with a Pad (attribute CrewSize = 1..biggest room)
-- and a Sign part. Broken rooms are skipped with a warning. Sorted by size.
-- The TUTORIAL pad: a Pad with the attribute Mode = "Tutorial" (always one player, CrewSize unused).
function Lobby.findRooms(folder: Instance?): { RoomParts }
	local rooms: { RoomParts } = {}
	if folder == nil then
		return rooms
	end
	local sizes = Config.Lobby.RoomSizes
	local biggest = sizes[#sizes]
	for _, model in folder:GetChildren() do
		local pad = model:FindFirstChild("Pad")
		local sign = model:FindFirstChild("Sign")
		local size = pad and pad:GetAttribute("CrewSize")
		local isTutorial = pad ~= nil and pad:GetAttribute("Mode") == "Tutorial"
		if isTutorial and pad and pad:IsA("BasePart") and sign and sign:IsA("BasePart") then
			table.insert(rooms, { Model = model, Pad = pad, Sign = sign, Size = 1, Mode = "Tutorial" })
		elseif
			pad
			and pad:IsA("BasePart")
			and sign
			and sign:IsA("BasePart")
			and type(size) == "number"
			and size == math.floor(size)
			and size >= 1
			and size <= biggest
		then
			table.insert(rooms, { Model = model, Pad = pad, Sign = sign, Size = size })
		else
			warn("[Lobby] room " .. model:GetFullName() .. " needs a Pad with CrewSize 1.." .. biggest .. " and a Sign")
		end
	end
	table.sort(rooms, function(a, b)
		if a.Size ~= b.Size then
			return a.Size < b.Size
		end
		return a.Mode == "Tutorial" and b.Mode ~= "Tutorial" -- the tutorial pad first among the 1-player ones
	end)
	return rooms
end

export type Headline = { Top: string, Bottom: string }

-- The big text on a pad's wall sign: the crew size as a huge number, or TUTORIAL for the training pad.
function Lobby.signHeadline(room: { Size: number, Mode: string? }): Headline
	if room.Mode == "Tutorial" then
		return { Top = "TUTORIAL", Bottom = "LEARN TO PLAY" }
	end
	return { Top = tostring(room.Size), Bottom = if room.Size == 1 then "PLAYER" else "PLAYERS" }
end

-- What the station server is told (Crew.readMode / waitForCrew read it).
function Lobby.teleportData(mode: string?, crewSize: number): { [string]: any }
	local data: { [string]: any } = { CrewSize = crewSize }
	if mode == "Tutorial" then
		data.Mode = "Tutorial"
	end
	return data
end

-- The TUTORIAL / PLAY menu shows once ever: until the tutorial is finished or skipped (PLAY skips
-- it). raw: the player's save; readOk false = it could not be read (then the menu shows).
function Lobby.shouldShowMenu(raw: any, readOk: boolean): boolean
	if not readOk then
		return true
	end
	return not PlayerData.sanitize(raw).TutorialDone
end

-- The player's gems in their save (the station gives them, the lobby only shows them).
function Lobby.gemsOf(raw: any): number
	return PlayerData.sanitize(raw).Gems
end

-- A station server still holds the player (a lock younger than lockSeconds): its last save, maybe
-- with new gems, may still be on its way, so the lobby reads again a little later.
function Lobby.stationHolds(raw: any, now: number, lockSeconds: number): boolean
	local lock = PlayerData.sanitize(raw).Lock
	return lock ~= nil and now - lock.At < lockSeconds
end

-- The save with TutorialDone set (the UpdateAsync transform; everything else kept as it was).
function Lobby.markTutorialDone(raw: any): PlayerData.Profile
	local profile = PlayerData.sanitize(raw)
	PlayerData.setTutorialDone(profile)
	return PlayerData.toSave(profile)
end

export type SignState = "Waiting" | "Countdown" | "Launching" | "Error"
export type SignView = { State: SignState, Text: string }

-- The one status line under a sign's big number (LobbySign draws it in the state color).
function Lobby.signView(room: Room, count: number, now: number): SignView
	if room.Launching then
		return { State = "Launching", Text = "GO!" }
	end
	if room.Error and room.ErrorUntil and now < room.ErrorUntil then
		return { State = "Error", Text = room.Error }
	end
	if room.EndsAt then
		return { State = "Countdown", Text = "STARTING IN " .. math.max(1, math.ceil(room.EndsAt - now)) }
	end
	if count == 0 then
		return { State = "Waiting", Text = "STAND ON THE PAD" }
	end
	return { State = "Waiting", Text = string.format("WAITING %d / %d", count, room.Size) }
end

-- The color of a pad, its sign's status bar and its lamp: yellow waiting (blue at the training pad),
-- green countdown, blue launching, red error.
function Lobby.stateColor(state: string, mode: string?): Color3
	if state == "Countdown" then
		return Palette.StatusGreen
	elseif state == "Launching" then
		return Palette.ReactorBlue
	elseif state == "Error" then
		return Palette.AlarmRed
	end
	return if mode == "Tutorial" then Palette.ReactorBlue else Palette.HazardYellow
end

export type GateParts = { Lamps: { BasePart }, Door: PVInstance? }

-- The parts of a room the server animates: every part named Lamp (recolored with the state) and
-- the blast door (child "Door", a part or a model) that rises on a launch. Both are optional.
function Lobby.gateParts(model: Instance): GateParts
	local lamps: { BasePart } = {}
	for _, d in model:GetDescendants() do
		if d.Name == "Lamp" and d:IsA("BasePart") then
			table.insert(lamps, d)
		end
	end
	local door = model:FindFirstChild("Door")
	return { Lamps = lamps, Door = if door and door:IsA("PVInstance") then door else nil }
end

-- How far the door goes up when open: its Rise attribute (the slot in the wall above may be shorter
-- than the door), else its own height.
function Lobby.doorRise(door: PVInstance): number
	local rise = door:GetAttribute("Rise")
	if type(rise) == "number" and rise > 0 then
		return rise
	end
	if door:IsA("BasePart") then
		return door.Size.Y
	elseif door:IsA("Model") then
		return door:GetExtentsSize().Y
	end
	return 0
end

-- Where the door goes: its closed pivot lifted straight up by height * open (0..1).
function Lobby.doorPivot(closed: CFrame, height: number, open: number): CFrame
	if open <= 0 then
		return closed
	end
	return closed + Vector3.new(0, height * open, 0)
end

-- How far the gate's blast door is up (0 closed .. 1 open), openedAt = when the launch started.
-- It rises over DoorRiseSeconds, stays up until DoorOpenSeconds, then comes down as fast.
function Lobby.doorOpen(openedAt: number?, now: number): number
	if openedAt == nil or now < openedAt then
		return 0
	end
	local rise = Config.Lobby.DoorRiseSeconds
	local t = now - openedAt
	if t < Config.Lobby.DoorOpenSeconds then
		return math.min(1, t / rise)
	end
	return math.clamp(1 - (t - Config.Lobby.DoorOpenSeconds) / rise, 0, 1)
end

export type Wall = { CFrame: CFrame, Size: Vector3 }

-- The four walls of a pad's barrier: gap outside the pad's edge, standing on its top, height tall.
-- The two walls across the pad's X axis are long enough to close the corners; the other two fit
-- between them (they touch, no overlap: nothing flickers).
function Lobby.barrierWalls(padCFrame: CFrame, padSize: Vector3, gap: number, height: number, thickness: number): { Wall }
	local hx, hz = padSize.X / 2 + gap, padSize.Z / 2 + gap
	local y = padSize.Y / 2 + height / 2
	local walls: { Wall } = {}
	for _, side in { -1, 1 } do
		table.insert(walls, {
			CFrame = padCFrame * CFrame.new(side * (hx + thickness / 2), y, 0),
			Size = Vector3.new(thickness, height, 2 * (hz + thickness)),
		})
		table.insert(walls, {
			CFrame = padCFrame * CFrame.new(0, y, side * (hz + thickness / 2)),
			Size = Vector3.new(2 * hx, height, thickness),
		})
	end
	return walls
end

-- Where LEAVE puts a player: in front of the pad on the hall side (+Z), outside (studs from the pad
-- edge to the barrier's outer face) plus step, a little above the pad top.
function Lobby.leaveSpot(padCFrame: CFrame, padSize: Vector3, outside: number, step: number): Vector3
	local r, u, l = padCFrame.RightVector, padCFrame.UpVector, padCFrame.LookVector
	local halfZ = math.abs(r.Z) * padSize.X / 2 + math.abs(u.Z) * padSize.Y / 2 + math.abs(l.Z) * padSize.Z / 2
	local pos = padCFrame.Position
	return Vector3.new(pos.X, pos.Y + padSize.Y / 2 + 3, pos.Z + halfZ + outside + step)
end

-- The box that counts as "on the pad": the pad plus the gap up to its barrier on every side. A
-- player pressed against the wall from inside is still on (and stays locked in, so the wall keeps
-- stopping them); a player who walks through it from outside is on as soon as they pass it.
function Lobby.padArea(padSize: Vector3, gap: number): Vector3
	return padSize + Vector3.new(2 * gap, 0, 2 * gap)
end

-- May a player leave this room's pad? Only if standing on it, and not while the crew is being sent.
function Lobby.mayLeave(room: Room, isOnThisPad: boolean): boolean
	return isOnThisPad and not room.Launching
end

return Lobby
