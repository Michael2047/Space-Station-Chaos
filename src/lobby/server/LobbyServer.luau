--!strict
-- The lobby place: rooms for 1/2/3/4 players (Workspace.Lobby.Rooms, see Lobby.findRooms).
-- Every tick each room counts the players standing on its pad (Lobby.step); a launch sends the
-- first Size players to a fresh reserved server of the station with TeleportData { CrewSize }.
-- The big wall sign above the pad shows the crew size and its status, the pad has the number painted
-- on it (Shared.LobbySign); the pad, every part named Lamp and the blast door (child "Door") follow the state (Lobby.gateParts).
-- The TUTORIAL pad (Pad attribute Mode = "Tutorial") sends one player to a training shift.
-- The TUTORIAL / PLAY menu: shown once ever, while the save says the tutorial is not done.
-- Gems: read from the same save on "Ready" into the player's "Gems" attribute (the client's
-- Shared.GemCounter shows it); only the station gives gems, the lobby never writes them.
-- Remote LobbyEvent:
--   client -> server: ("Ready") the menu can be shown, ("Tutorial"), ("Play"), ("Leave") step off a pad
--   server -> client: ("Menu"), ("Close"), ("Failed")
-- The pad barrier: a wall around each pad (Lobby.barrierWalls) that stops only characters standing
-- on a pad (collision groups Config.Lobby.OnPadGroup / BarrierGroup), so others walk in freely and
-- nobody walks or jumps off by accident. While someone is on the pad a see-through wall in the pad's
-- color shows. The player attribute OnPad tells the client to show LEAVE [Q]; "Leave" is checked
-- here (Lobby.mayLeave) and puts the player in front of the pad.

local DataStoreService = game:GetService("DataStoreService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Lobby = require(ReplicatedStorage.Shared.Lobby)
local Leaderboard = require(ReplicatedStorage.Shared.Leaderboard)
local LeaderboardBoard = require(ReplicatedStorage.Shared.LeaderboardBoard)
local LobbySign = require(ReplicatedStorage.Shared.LobbySign)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)
local Stores = require(ReplicatedStorage.Shared.Stores)
local RemoteGuard = require(script.Parent.RemoteGuard) -- src/server/RemoteGuard.luau (lobby.project.json)

local TICK = 0.2

local LobbyServer = {}

-- The two records boards (Shared.LeaderboardBoard): reread every Config.Leaderboard.RefreshSeconds;
-- a failed read keeps what the board shows.
function LobbyServer.startBoards(folder: Instance?)
	local cfg = Config.Leaderboard
	local parts = LeaderboardBoard.find(folder and folder:FindFirstChild("Leaderboards"))
	if parts.AllTime == nil or parts.Week == nil then
		warn("[Lobby] no records boards in Workspace.Lobby.Leaderboards (AllTime, Week)")
		return
	end
	local boards = {
		{ Ui = LeaderboardBoard.build(parts.AllTime :: BasePart, "ALL TIME", cfg.TopCount), Week = false },
		{ Ui = LeaderboardBoard.build(parts.Week :: BasePart, "THIS WEEK", cfg.TopCount), Week = true },
	}
	local nameCache: { [number]: string } = {}
	task.spawn(function()
		while true do
			local names = Leaderboard.storeNames(cfg, os.time())
			for _, board in boards do
				local ok, store = pcall(function()
					return DataStoreService:GetOrderedDataStore(Stores.live(if board.Week then names.Week else names.AllTime))
				end)
				local rows = if ok then Leaderboard.top(store, cfg) else nil
				if rows then
					LeaderboardBoard.draw(board.Ui, rows, Leaderboard.names(rows, nameCache, function(id: number)
						return Players:GetNameFromUserIdAsync(id)
					end))
				end
			end
			task.wait(cfg.RefreshSeconds)
		end
	end)
end

function LobbyServer.start()
	local folder = workspace:WaitForChild("Lobby", 10)
	LobbyServer.startBoards(folder)
	local rooms = Lobby.findRooms(folder and folder:FindFirstChild("Rooms"))
	if #rooms == 0 then
		warn("[Lobby] no rooms found in Workspace.Lobby.Rooms")
		return
	end

	-- players being teleported: not counted on any pad until they leave or the teleport fails
	local leaving: { [Player]: boolean } = {}
	Players.PlayerRemoving:Connect(function(player)
		leaving[player] = nil
	end)
	TeleportService.TeleportInitFailed:Connect(function(player: Player, result, message)
		leaving[player] = nil
		warn("[Lobby] teleport failed for " .. player.Name .. ": " .. tostring(result) .. " " .. tostring(message))
	end)

	type Entry = {
		parts: Lobby.RoomParts,
		room: Lobby.Room,
		order: { Player },
		headline: Lobby.Headline,
		sign: LobbySign.Ui,
		painted: TextLabel,
		gate: Lobby.GateParts,
		doorClosed: CFrame?,
		doorHeight: number,
		openedAt: number?,
		shownState: string?,
		glow: { BasePart },
		glowShown: boolean,
	}
	local entries: { Entry } = {}
	for _, parts in rooms do
		local gate = Lobby.gateParts(parts.Model)
		local door = gate.Door
		table.insert(entries, {
			parts = parts,
			room = Lobby.newRoom(parts.Size),
			order = {},
			headline = Lobby.signHeadline(parts),
			sign = LobbySign.build(parts.Sign),
			painted = LobbySign.paintPad(parts.Pad, Lobby.signHeadline(parts).Top),
			gate = gate,
			doorClosed = if door then door:GetPivot() else nil,
			doorHeight = if door then Lobby.doorRise(door) else 0,
			openedAt = nil,
			shownState = nil,
			glow = {},
			glowShown = false,
		})
	end

	-- the barriers (built here, not on the map: the pad's size and place decide them)
	local L = Config.Lobby
	pcall(function()
		PhysicsService:RegisterCollisionGroup(L.BarrierGroup)
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(L.OnPadGroup)
	end)
	PhysicsService:CollisionGroupSetCollidable(L.BarrierGroup, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(L.BarrierGroup, L.OnPadGroup, true)
	for _, entry in entries do
		local pad = entry.parts.Pad
		local old = entry.parts.Model:FindFirstChild("Barrier")
		if old then
			old:Destroy()
		end
		local barrier = Instance.new("Folder")
		barrier.Name = "Barrier"
		for _, wall in Lobby.barrierWalls(pad.CFrame, pad.Size, L.BarrierGap, L.BarrierHeight, L.BarrierThickness) do
			local p = Instance.new("Part")
			p.Name = "Wall"
			p.Anchored = true
			p.CFrame, p.Size = wall.CFrame, wall.Size
			p.Transparency = 1
			p.CanQuery, p.CanTouch, p.CastShadow = false, false, false
			p.CollisionGroup = L.BarrierGroup
			p.Parent = barrier
		end
		for _, wall in Lobby.barrierWalls(pad.CFrame, pad.Size, L.BarrierGap, L.BarrierGlowHeight, L.BarrierThickness) do
			local p = Instance.new("Part")
			p.Name = "Glow"
			p.Anchored = true
			p.CFrame, p.Size = wall.CFrame, wall.Size
			p.Material = Enum.Material.Neon
			p.Color = Lobby.stateColor("Waiting", entry.parts.Mode)
			p.Transparency = 1 -- shown while someone is on the pad
			p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
			p.Parent = barrier
			table.insert(entry.glow, p)
		end
		barrier.Parent = entry.parts.Model
	end

	local function showGlow(entry: Entry, count: number, color: Color3)
		local shown = count > 0
		for _, p in entry.glow do
			p.Color = color
		end
		if shown == entry.glowShown then
			return
		end
		entry.glowShown = shown
		for _, p in entry.glow do
			p.Transparency = if shown then L.BarrierGlowTransparency else 1
		end
	end

	-- characters standing on a pad collide with the barrier walls (the walls let everyone else through)
	local locked: { [Player]: Model } = {}
	local function setLocked(player: Player, character: Model?, on: boolean)
		if character then
			for _, d in character:GetDescendants() do
				if d:IsA("BasePart") then
					d.CollisionGroup = if on then L.OnPadGroup else "Default"
				end
			end
		end
		locked[player] = if on then character else nil
		player:SetAttribute("OnPad", on)
	end
	Players.PlayerRemoving:Connect(function(player)
		locked[player] = nil
	end)

	-- pad + lamps in the state color (only when the state changes)
	local function paint(entry: Entry, state: string)
		if entry.shownState == state then
			return
		end
		entry.shownState = state
		local mode = entry.parts.Mode
		local color = Lobby.stateColor(state, mode)
		entry.parts.Pad.Color = color
		for _, lamp in entry.gate.Lamps do
			lamp.Color = color
			for _, light in lamp:GetChildren() do
				if light:IsA("Light") then
					light.Color = color
				end
			end
		end
	end

	local function moveDoor(entry: Entry, now: number)
		local door, closed = entry.gate.Door, entry.doorClosed
		if door == nil or closed == nil or entry.openedAt == nil then
			return
		end
		local open = Lobby.doorOpen(entry.openedAt, now)
		door:PivotTo(Lobby.doorPivot(closed, entry.doorHeight, open))
		if open <= 0 and now > (entry.openedAt :: number) + Config.Lobby.DoorOpenSeconds then
			entry.openedAt = nil -- down again: stop moving it
		end
	end

	local function playersOn(pad: BasePart): { Player }
		local inside = {}
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if
				root
				and humanoid
				and humanoid.Health > 0
				and not leaving[player]
				and Lobby.isOnPad(root.Position, pad.CFrame, Lobby.padArea(pad.Size, Config.Lobby.BarrierGap), Config.Lobby.PadHeight)
			then
				table.insert(inside, player)
			end
		end
		return inside
	end

	-- sends players to a fresh reserved station server; false if the teleport could not start
	local function send(crew: { Player }, mode: string?): boolean
		for _, player in crew do
			leaving[player] = true
		end
		local options = Instance.new("TeleportOptions")
		options.ShouldReserveServer = true
		options:SetTeleportData(Lobby.teleportData(mode, #crew))
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(Config.Lobby.GamePlaceId, crew, options)
		end)
		if not ok then
			warn("[Lobby] could not send the crew: " .. tostring(err))
			for _, player in crew do
				leaving[player] = nil
			end
		end
		return ok
	end

	local function launch(entry: Entry)
		local crew = Lobby.pickCrew(entry.order, entry.room.Size)
		task.spawn(function()
			if send(crew, entry.parts.Mode) then
				entry.openedAt = workspace:GetServerTimeNow() -- the door lifts only for a crew that is really sent
				Lobby.launched(entry.room)
			else
				Lobby.fail(entry.room, "TELEPORT FAILED", workspace:GetServerTimeNow())
			end
		end)
	end

	-- the TUTORIAL / PLAY menu
	local remote = ReplicatedStorage.Remotes.LobbyEvent :: RemoteEvent
	local asked: { [Player]: boolean } = {} -- "Ready" counts once per visit
	local menuOpen: { [Player]: boolean } = {}
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		if menuOpen[player] then
			remote:FireClient(player, "Failed") -- the menu's buttons work again
		end
	end)
	local store: DataStore? = nil
	local okStore = pcall(function()
		store = DataStoreService:GetDataStore(Stores.live(Config.Saves.StoreName))
	end)
	Players.PlayerRemoving:Connect(function(player)
		asked[player] = nil
		menuOpen[player] = nil
	end)

	local function readSave(player: Player): (any, boolean)
		local raw, readOk = nil, false
		if okStore and store then
			readOk = pcall(function()
				raw = (store :: DataStore):GetAsync(PlayerData.keyFor(player.UserId))
			end)
		end
		return raw, readOk
	end

	-- The gems counter (Shared.GemCounter shows the player's "Gems" attribute). Right after a game
	-- the station may still be writing its last save (its lock is fresh) or the read may fail: read
	-- again every Config.Gems.RereadSeconds, up to Config.Gems.Rereads times.
	local function showGems(player: Player, raw: any, readOk: boolean)
		if readOk and player.Parent then
			player:SetAttribute("Gems", Lobby.gemsOf(raw))
		end
		local function settled(r: any, ok: boolean): boolean
			return ok and not Lobby.stationHolds(r, os.time(), Config.Saves.LockSeconds)
		end
		if settled(raw, readOk) then
			return
		end
		task.spawn(function()
			for _ = 1, Config.Gems.Rereads do
				task.wait(Config.Gems.RereadSeconds)
				if player.Parent == nil then
					return
				end
				local again, ok = readSave(player)
				if ok then
					player:SetAttribute("Gems", Lobby.gemsOf(again))
				end
				if settled(again, ok) then
					return
				end
			end
		end)
	end

	RemoteGuard.connect(remote, function(player: Player, kind: any)
		if kind == "Ready" and not asked[player] then
			asked[player] = true
			local raw, readOk = readSave(player)
			showGems(player, raw, readOk)
			if player.Parent and Lobby.shouldShowMenu(raw, readOk) then
				menuOpen[player] = true
				remote:FireClient(player, "Menu")
			end
		elseif kind == "Tutorial" and menuOpen[player] and not leaving[player] then
			if not send({ player }, "Tutorial") then
				remote:FireClient(player, "Failed")
			end
		elseif kind == "Leave" then
			for _, entry in entries do
				if Lobby.mayLeave(entry.room, table.find(entry.order, player) ~= nil) then
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					if character and root then
						local pad = entry.parts.Pad
						setLocked(player, character, false)
						local spot = Lobby.leaveSpot(pad.CFrame, pad.Size, L.BarrierGap + L.BarrierThickness, L.LeaveStep)
						character:PivotTo(CFrame.lookAt(spot, spot + Vector3.new(0, 0, 1)))
					end
					break
				end
			end
		elseif kind == "Play" and menuOpen[player] then
			menuOpen[player] = nil
			remote:FireClient(player, "Close")
			-- PLAY counts as skipping the tutorial: the menu never shows again (user's choice)
			if okStore and store then
				local ok, err = pcall(function()
					(store :: DataStore):UpdateAsync(PlayerData.keyFor(player.UserId), function(old: any): any
						return Lobby.markTutorialDone(old)
					end)
				end)
				if not ok then
					warn("[Lobby] could not save the menu choice: " .. tostring(err))
				end
			end
		end
	end)

	while true do
		local now = workspace:GetServerTimeNow()
		local onAnyPad: { [Player]: boolean } = {}
		for _, entry in entries do
			local inside = playersOn(entry.parts.Pad)
			for _, player in inside do
				onAnyPad[player] = true
			end
			entry.order = Lobby.syncOrder(entry.order, inside)
			if Lobby.step(entry.room, #inside, now) == "Launch" then
				launch(entry)
			end
			local view = Lobby.signView(entry.room, #inside, now)
			LobbySign.show(entry.sign, entry.headline, view, entry.parts.Mode)
			paint(entry, view.State)
			showGlow(entry, #inside, Lobby.stateColor(view.State, entry.parts.Mode))
			moveDoor(entry, now)
		end
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local on = onAnyPad[player] == true
			if on and locked[player] ~= character then
				setLocked(player, character, true)
			elseif not on and locked[player] ~= nil then
				setLocked(player, locked[player], false)
			end
		end
		task.wait(TICK)
	end
end

return LobbyServer
