-- Tests for ReplicatedStorage.Shared.Lobby: the lobby rooms for 1/2/3/4 players.
-- A room waits until it has its number of players on the pad, then counts down
-- Config.Lobby.CountdownSeconds; anyone stepping off resets it. At 0 the first players to step
-- on (as many as the room holds) are sent to a private station server.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Lobby = require(game:GetService("ReplicatedStorage").Shared.Lobby)
	local expect = t.expect
	local countdown = Config.Lobby.CountdownSeconds

	-- config

	t.test("config has rooms for 1, 2, 3 and 4 players", function()
		local sizes = Config.Lobby.RoomSizes
		expect.equal(#sizes, 4)
		for i = 1, 4 do
			expect.equal(sizes[i], i)
		end
	end)

	t.test("config numbers are sane", function()
		expect.truthy(Config.Lobby.CountdownSeconds > 0)
		expect.truthy(Config.Lobby.PadHeight > 0)
		expect.truthy(Config.Lobby.CrewWaitSeconds > 0)
		expect.equal(type(Config.Lobby.GamePlaceId), "number")
		expect.equal(type(Config.Lobby.LobbyPlaceId), "number")
	end)

	-- standing on a pad

	local padCFrame = CFrame.new(10, 1, 20)
	local padSize = Vector3.new(8, 1, 8)

	t.test("a point above the pad is on it", function()
		expect.truthy(Lobby.isOnPad(Vector3.new(10, 4, 20), padCFrame, padSize, 10))
		expect.truthy(Lobby.isOnPad(Vector3.new(13.9, 4, 16.1), padCFrame, padSize, 10))
	end)

	t.test("a point beside the pad is not on it", function()
		expect.falsy(Lobby.isOnPad(Vector3.new(14.5, 4, 20), padCFrame, padSize, 10))
		expect.falsy(Lobby.isOnPad(Vector3.new(10, 4, 25), padCFrame, padSize, 10))
	end)

	t.test("a point far above or below the pad is not on it", function()
		expect.falsy(Lobby.isOnPad(Vector3.new(10, 20, 20), padCFrame, padSize, 10))
		expect.falsy(Lobby.isOnPad(Vector3.new(10, -3, 20), padCFrame, padSize, 10))
	end)

	t.test("a turned pad uses its own sides", function()
		local turned = CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(45), 0)
		local long = Vector3.new(20, 1, 2)
		local alongX = turned:PointToWorldSpace(Vector3.new(9, 3, 0))
		expect.truthy(Lobby.isOnPad(alongX, turned, long, 10))
		expect.falsy(Lobby.isOnPad(Vector3.new(9, 3, 0), turned, long, 10))
	end)

	-- who stepped on first

	t.test("entry order keeps the players already there and adds new ones at the end", function()
		local order = Lobby.syncOrder({ "a", "b" }, { "c", "b", "a" })
		expect.equal(#order, 3)
		expect.equal(order[1], "a")
		expect.equal(order[2], "b")
		expect.equal(order[3], "c")
	end)

	t.test("entry order forgets players who stepped off", function()
		local order = Lobby.syncOrder({ "a", "b", "c" }, { "c", "a" })
		expect.equal(#order, 2)
		expect.equal(order[1], "a")
		expect.equal(order[2], "c")
	end)

	t.test("the crew is the first players to step on, as many as the room holds", function()
		local crew = Lobby.pickCrew({ "a", "b", "c" }, 2)
		expect.equal(#crew, 2)
		expect.equal(crew[1], "a")
		expect.equal(crew[2], "b")
		expect.equal(#Lobby.pickCrew({ "a" }, 3), 1)
	end)

	-- the room's countdown

	t.test("a new room waits", function()
		local room = Lobby.newRoom(2)
		expect.equal(room.Size, 2)
		expect.equal(room.EndsAt, nil)
		expect.falsy(room.Launching)
	end)

	t.test("a room that is not full keeps waiting", function()
		local room = Lobby.newRoom(3)
		expect.equal(Lobby.step(room, 2, 100), nil)
		expect.equal(room.EndsAt, nil)
	end)

	t.test("a full room starts the countdown", function()
		local room = Lobby.newRoom(2)
		expect.equal(Lobby.step(room, 2, 100), nil)
		expect.near(room.EndsAt, 100 + countdown)
	end)

	t.test("the countdown keeps its end time while the room stays full", function()
		local room = Lobby.newRoom(2)
		Lobby.step(room, 2, 100)
		Lobby.step(room, 2, 101)
		expect.near(room.EndsAt, 100 + countdown)
	end)

	t.test("someone stepping off resets the countdown", function()
		local room = Lobby.newRoom(2)
		Lobby.step(room, 2, 100)
		Lobby.step(room, 1, 101)
		expect.equal(room.EndsAt, nil)
		Lobby.step(room, 2, 102)
		expect.near(room.EndsAt, 102 + countdown)
	end)

	t.test("at the end of the countdown the room launches once", function()
		local room = Lobby.newRoom(1)
		Lobby.step(room, 1, 100)
		expect.equal(Lobby.step(room, 1, 100 + countdown - 0.1), nil)
		expect.equal(Lobby.step(room, 1, 100 + countdown), "Launch")
		expect.truthy(room.Launching)
		expect.equal(room.EndsAt, nil)
		expect.equal(Lobby.step(room, 1, 200), nil) -- busy sending the crew
	end)

	t.test("more players than seats still launch (the first ones go)", function()
		local room = Lobby.newRoom(2)
		Lobby.step(room, 3, 100)
		expect.equal(Lobby.step(room, 3, 100 + countdown), "Launch")
	end)

	t.test("after the launch the room waits again", function()
		local room = Lobby.newRoom(1)
		Lobby.step(room, 1, 100)
		Lobby.step(room, 1, 100 + countdown)
		Lobby.launched(room)
		expect.falsy(room.Launching)
		expect.equal(Lobby.step(room, 0, 110), nil)
		expect.equal(room.EndsAt, nil)
	end)

	t.test("a failed launch shows an error for a while", function()
		local room = Lobby.newRoom(1)
		Lobby.fail(room, "TELEPORT FAILED", 100)
		expect.falsy(room.Launching)
		expect.equal(Lobby.signView(room, 0, 101).Text, "TELEPORT FAILED")
		expect.equal(Lobby.signView(room, 0, 100 + Config.Lobby.ErrorSeconds).State, "Waiting")
	end)

	-- rooms on the lobby map: Workspace.Lobby.Rooms.Room<n> { Pad (CrewSize attribute), Sign }

	local function makeRoom(parent: Instance, name: string, size: any, withSign: boolean)
		local model = Instance.new("Model")
		model.Name = name
		local pad = Instance.new("Part")
		pad.Name = "Pad"
		pad:SetAttribute("CrewSize", size)
		pad.Parent = model
		if withSign then
			local sign = Instance.new("Part")
			sign.Name = "Sign"
			sign.Parent = model
		end
		model.Parent = parent
		return model
	end

	t.test("findRooms returns the rooms sorted by crew size", function()
		local folder = Instance.new("Folder")
		makeRoom(folder, "Room3", 3, true)
		makeRoom(folder, "Room1", 1, true)
		makeRoom(folder, "Room2", 2, true)
		local rooms = Lobby.findRooms(folder)
		expect.equal(#rooms, 3)
		expect.equal(rooms[1].Size, 1)
		expect.equal(rooms[3].Size, 3)
		expect.equal(rooms[1].Pad.Name, "Pad")
		expect.equal(rooms[1].Sign.Name, "Sign")
		folder:Destroy()
	end)

	t.test("findRooms skips broken rooms", function()
		local folder = Instance.new("Folder")
		makeRoom(folder, "NoSign", 2, false)
		makeRoom(folder, "BadSize", "two", true)
		makeRoom(folder, "TooBig", 9, true)
		makeRoom(folder, "Zero", 0, true)
		makeRoom(folder, "Good", 4, true)
		local rooms = Lobby.findRooms(folder)
		expect.equal(#rooms, 1)
		expect.equal(rooms[1].Size, 4)
		folder:Destroy()
	end)

	t.test("findRooms of a missing folder is empty", function()
		expect.equal(#Lobby.findRooms(nil), 0)
	end)

	-- the TUTORIAL pad by the spawn (decided 2026-11-29): a room whose Pad has Mode = "Tutorial".
	-- Always one player (CrewSize may be left out), sent to a training shift.

	t.test("findRooms finds the tutorial pad: one player, Mode Tutorial", function()
		local folder = Instance.new("Folder")
		makeRoom(folder, "Room2", 2, true)
		local tutorial = makeRoom(folder, "Tutorial", nil, true)
		tutorial.Pad:SetAttribute("Mode", "Tutorial")
		local rooms = Lobby.findRooms(folder)
		expect.equal(#rooms, 2)
		expect.equal(rooms[1].Mode, "Tutorial")
		expect.equal(rooms[1].Size, 1)
		expect.equal(rooms[2].Mode, nil)
		folder:Destroy()
	end)

	t.test("a tutorial pad is always for one player, whatever its CrewSize says", function()
		local folder = Instance.new("Folder")
		local tutorial = makeRoom(folder, "Tutorial", 3, true)
		tutorial.Pad:SetAttribute("Mode", "Tutorial")
		expect.equal(Lobby.findRooms(folder)[1].Size, 1)
		folder:Destroy()
	end)

	t.test("signHeadline: a huge number + PLAYER(S) for the gates, TUTORIAL for the training pad", function()
		local one = Lobby.signHeadline({ Size = 1 })
		expect.equal(one.Top, "1")
		expect.equal(one.Bottom, "PLAYER")
		local three = Lobby.signHeadline({ Size = 3 })
		expect.equal(three.Top, "3")
		expect.equal(three.Bottom, "PLAYERS")
		local tutorial = Lobby.signHeadline({ Size = 1, Mode = "Tutorial" })
		expect.equal(tutorial.Top, "TUTORIAL")
		expect.equal(tutorial.Bottom, "LEARN TO PLAY")
	end)

	t.test("teleportData: CrewSize; the tutorial also sends Mode (the station reads it: Crew.readMode)", function()
		local Crew = require(game:GetService("ReplicatedStorage").Shared.Crew)
		local normal = Lobby.teleportData(nil, 3)
		expect.equal(normal.CrewSize, 3)
		expect.equal(normal.Mode, nil)
		local tutorial = Lobby.teleportData("Tutorial", 1)
		expect.equal(tutorial.CrewSize, 1)
		expect.equal(Crew.readMode(tutorial), "Tutorial")
		expect.falsy(Crew.readMode(normal) == "Tutorial")
	end)

	-- the TUTORIAL / PLAY menu on joining the lobby: once ever (user's choice 2026-11-29). PLAY counts
	-- as skipping the tutorial (like SKIP TRAINING); it can still be played on the TUTORIAL pad.

	t.test("shouldShowMenu: until the tutorial is done or skipped", function()
		expect.truthy(Lobby.shouldShowMenu(nil, true)) -- a brand new player (no save yet)
		expect.truthy(Lobby.shouldShowMenu({ TutorialDone = false }, true))
		expect.falsy(Lobby.shouldShowMenu({ TutorialDone = true }, true))
	end)

	t.test("shouldShowMenu: the save could not be read -> shown (the choice is harmless)", function()
		expect.truthy(Lobby.shouldShowMenu(nil, false))
		expect.truthy(Lobby.shouldShowMenu({ TutorialDone = true }, false))
	end)

	t.test("markTutorialDone keeps the rest of the save (stats, purchases, the station's lock)", function()
		local saved = Lobby.markTutorialDone({
			TutorialDone = false,
			BestDays = 5,
			Lock = { Session = "abc", At = 100 },
		})
		expect.truthy(saved.TutorialDone)
		expect.equal(saved.BestDays, 5)
		expect.equal(saved.Lock.Session, "abc")
		expect.truthy(Lobby.markTutorialDone(nil).TutorialDone) -- a new player gets a fresh save
	end)

	-- the sign above the pad

	-- the status line under the big number (one short line, State drives its color)

	t.test("signView: an empty pad says where to stand", function()
		local view = Lobby.signView(Lobby.newRoom(4), 0, 100)
		expect.equal(view.State, "Waiting")
		expect.equal(view.Text, "STAND ON THE PAD")
	end)

	t.test("signView: a half-full pad counts the players", function()
		local view = Lobby.signView(Lobby.newRoom(4), 3, 100)
		expect.equal(view.State, "Waiting")
		expect.equal(view.Text, "WAITING 3 / 4")
	end)

	t.test("signView: the countdown in whole seconds, never 0", function()
		local room = Lobby.newRoom(2)
		Lobby.step(room, 2, 100)
		local view = Lobby.signView(room, 2, 100)
		expect.equal(view.State, "Countdown")
		expect.equal(view.Text, "STARTING IN " .. math.ceil(countdown))
		expect.equal(Lobby.signView(room, 2, 100 + countdown - 0.5).Text, "STARTING IN 1")
		expect.equal(Lobby.signView(room, 2, 100 + countdown + 3).Text, "STARTING IN 1") -- late tick: not 0
	end)

	t.test("signView: GO! while the crew is sent", function()
		local room = Lobby.newRoom(1)
		Lobby.step(room, 1, 100)
		Lobby.step(room, 1, 100 + countdown)
		local view = Lobby.signView(room, 1, 100 + countdown)
		expect.equal(view.State, "Launching")
		expect.equal(view.Text, "GO!")
	end)

	t.test("signView: an error beats the countdown and shows its message", function()
		local room = Lobby.newRoom(2)
		Lobby.fail(room, "TELEPORT FAILED", 100)
		Lobby.step(room, 2, 100.5)
		local view = Lobby.signView(room, 2, 101)
		expect.equal(view.State, "Error")
		expect.equal(view.Text, "TELEPORT FAILED")
	end)

	t.test("stateColor: yellow waiting, green countdown, blue launching, red error", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		expect.equal(Lobby.stateColor("Waiting", nil), Palette.HazardYellow)
		expect.equal(Lobby.stateColor("Countdown", nil), Palette.StatusGreen)
		expect.equal(Lobby.stateColor("Launching", nil), Palette.ReactorBlue)
		expect.equal(Lobby.stateColor("Error", nil), Palette.AlarmRed)
	end)

	t.test("stateColor: the training pad waits in blue (not a yellow gate)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		expect.equal(Lobby.stateColor("Waiting", "Tutorial"), Palette.ReactorBlue)
		expect.equal(Lobby.stateColor("Error", "Tutorial"), Palette.AlarmRed)
		expect.equal(Lobby.stateColor("Nonsense", nil), Palette.HazardYellow) -- unknown: the safe default
	end)

	-- the blast door behind a gate: rises on launch, stays open, comes down again

	t.test("doorOpen: closed when it was never opened or the time is before the opening", function()
		expect.equal(Lobby.doorOpen(nil, 100), 0)
		expect.equal(Lobby.doorOpen(100, 99), 0)
	end)

	t.test("doorOpen: rises over DoorRiseSeconds, holds, then closes", function()
		local rise = Config.Lobby.DoorRiseSeconds
		local hold = Config.Lobby.DoorOpenSeconds
		expect.near(Lobby.doorOpen(100, 100), 0)
		expect.near(Lobby.doorOpen(100, 100 + rise / 2), 0.5)
		expect.near(Lobby.doorOpen(100, 100 + rise), 1)
		expect.near(Lobby.doorOpen(100, 100 + hold), 1)
		expect.near(Lobby.doorOpen(100, 100 + hold + rise / 2), 0.5)
		expect.near(Lobby.doorOpen(100, 100 + hold + rise), 0)
		expect.near(Lobby.doorOpen(100, 100 + hold + rise + 50), 0)
	end)

	t.test("doorPivot: the closed pivot lifted by the door's height times how open it is", function()
		local closed = CFrame.new(5, 2, 7) * CFrame.Angles(0, math.rad(90), 0)
		expect.equal(Lobby.doorPivot(closed, 10, 0), closed)
		local half = Lobby.doorPivot(closed, 10, 0.5)
		expect.near(half.Position.Y, 7)
		expect.near(half.Position.X, 5)
		expect.near(Lobby.doorPivot(closed, 10, 1).Position.Y, 12)
		expect.truthy(Lobby.doorPivot(closed, 10, 1).LookVector:FuzzyEq(closed.LookVector)) -- not turned
	end)

	t.test("gateParts: the lamps (any part named Lamp) and the door of a room", function()
		local model = Instance.new("Model")
		local lampA = Instance.new("Part")
		lampA.Name = "Lamp"
		lampA.Parent = model
		local fixture = Instance.new("Model")
		fixture.Parent = model
		local lampB = Instance.new("Part")
		lampB.Name = "Lamp"
		lampB.Parent = fixture
		local door = Instance.new("Model")
		door.Name = "Door"
		door.Parent = model
		local parts = Lobby.gateParts(model)
		expect.equal(#parts.Lamps, 2)
		expect.equal(parts.Door, door)
		model:Destroy()
	end)

	t.test("gateParts: a room without lamps or a door (the training pad) is fine", function()
		local model = Instance.new("Model")
		local parts = Lobby.gateParts(model)
		expect.equal(#parts.Lamps, 0)
		expect.equal(parts.Door, nil)
		model:Destroy()
	end)

	t.test("doorRise: the Rise attribute (the wall slot is shorter than the door), else the door's height", function()
		local part = Instance.new("Part")
		part.Size = Vector3.new(8, 10, 0.6)
		expect.equal(Lobby.doorRise(part), 10)
		part:SetAttribute("Rise", 7.6)
		expect.equal(Lobby.doorRise(part), 7.6)
		part:SetAttribute("Rise", -3) -- nonsense: back to the height
		expect.equal(Lobby.doorRise(part), 10)
		part:SetAttribute("Rise", "high")
		expect.equal(Lobby.doorRise(part), 10)
		local model = Instance.new("Model")
		local leaf = Instance.new("Part")
		leaf.Size = Vector3.new(8, 9, 0.6)
		leaf.Parent = model
		expect.near(Lobby.doorRise(model), 9)
		part:Destroy()
		model:Destroy()
	end)

	t.test("door config: it is fully up before it starts to close", function()
		expect.truthy(Config.Lobby.DoorRiseSeconds > 0)
		expect.truthy(Config.Lobby.DoorOpenSeconds > Config.Lobby.DoorRiseSeconds)
	end)

	-- the barrier around a pad: players on the pad can't walk (or jump) off by accident,
	-- players outside walk in freely (collision groups); leaving = LEAVE button / Q

	t.test("barrier config: a gap outside the pad, too high to jump, a leave step", function()
		local c = Config.Lobby
		expect.truthy(c.BarrierGap >= 1) -- a root inside the pad never has its body in the wall
		expect.truthy(c.BarrierHeight >= 10) -- higher than a jump
		expect.truthy(c.BarrierGlowHeight > 0 and c.BarrierGlowHeight <= c.BarrierHeight)
		expect.truthy(c.BarrierThickness > 0)
		expect.truthy(c.LeaveStep > 0)
		expect.equal(c.BarrierGroup, "PadBarrier")
		expect.equal(c.OnPadGroup, "OnPad")
	end)

	t.test("barrierWalls: four walls around the pad, gap outside its edge, standing on its top", function()
		local padCF = CFrame.new(10, 0.1, -24)
		local walls = Lobby.barrierWalls(padCF, Vector3.new(10, 0.2, 10), 1, 14, 0.4)
		expect.equal(#walls, 4)
		local inner = 5 + 1 -- half the pad + gap
		for _, w in walls do
			local p = w.CFrame.Position
			expect.near(p.Y - w.Size.Y / 2, 0.2, 1e-4) -- bottom on the pad top
			expect.near(w.Size.Y, 14, 1e-4)
			local dx, dz = math.abs(p.X - 10), math.abs(p.Z + 24)
			-- each wall's inner face sits exactly 'inner' from the centre on its own axis
			local alongX = dx > dz
			local d = if alongX then dx else dz
			local thick = if alongX then w.Size.X else w.Size.Z
			expect.near(d - thick / 2, inner, 1e-4)
			expect.near(thick, 0.4, 1e-4)
		end
	end)

	t.test("barrierWalls: the walls close the corners (each long enough to touch its neighbours)", function()
		local walls = Lobby.barrierWalls(CFrame.new(), Vector3.new(10, 0.2, 10), 1, 14, 0.4)
		local outer = 5 + 1 + 0.4
		local longest = 0
		for _, w in walls do
			longest = math.max(longest, w.Size.X, w.Size.Z)
		end
		expect.near(longest, outer * 2, 1e-4)
	end)

	t.test("barrierWalls: a turned pad gets walls turned with it", function()
		local padCF = CFrame.new(0, 0.1, 0) * CFrame.Angles(0, math.rad(-90), 0)
		local walls = Lobby.barrierWalls(padCF, Vector3.new(10, 0.2, 6), 1, 14, 0.4)
		for _, w in walls do
			local l = padCF:PointToObjectSpace(w.CFrame.Position)
			-- in the pad's own space the walls sit beside its 10 x 6 box
			expect.truthy(math.abs(math.abs(l.X) - (5 + 1 + 0.2)) < 1e-3 or math.abs(math.abs(l.Z) - (3 + 1 + 0.2)) < 1e-3)
		end
	end)

	t.test("leaveSpot: in front of the pad (hall side, +Z), outside the barrier, above the floor", function()
		local spot = Lobby.leaveSpot(CFrame.new(10, 0.1, -24), Vector3.new(10, 0.2, 10), 1.4, 3)
		expect.near(spot.X, 10, 1e-4)
		expect.near(spot.Z, -24 + 5 + 1.4 + 3, 1e-4)
		expect.truthy(spot.Y > 0.2)
		-- a turned pad: the same distance from its world extent
		local turned = Lobby.leaveSpot(CFrame.new(0, 0.1, 0) * CFrame.Angles(0, math.rad(90), 0), Vector3.new(10, 0.2, 6), 1.4, 3)
		expect.near(turned.Z, 5 + 1.4 + 3, 1e-3)
	end)

	t.test("mayLeave: only a player on a pad, and not while the crew is being sent", function()
		local room = Lobby.newRoom(2)
		expect.truthy(Lobby.mayLeave(room, true))
		expect.falsy(Lobby.mayLeave(room, false)) -- not on this pad
		room.Launching = true
		expect.falsy(Lobby.mayLeave(room, true))
		Lobby.launched(room)
		expect.truthy(Lobby.mayLeave(room, true))
	end)

	t.test("padArea: everything inside the barrier counts as on the pad (else a player touching the wall is 'off' and unlocked, and walks through)", function()
		local padSize = Vector3.new(10, 0.2, 10)
		local area = Lobby.padArea(padSize, 1)
		expect.near(area.X, 12, 1e-4)
		expect.near(area.Z, 12, 1e-4)
		expect.near(area.Y, 0.2, 1e-4)
		local padCF = CFrame.new(0, 0.1, 0)
		-- a root pressed against the wall: half the pad + gap - half a root (0.5) from the centre
		local touching = Vector3.new(0, 3, 5 + 1 - 0.5)
		expect.falsy(Lobby.isOnPad(touching, padCF, padSize, 10)) -- the bug: the bare pad says "off"
		expect.truthy(Lobby.isOnPad(touching, padCF, area, 10))
		expect.falsy(Lobby.isOnPad(Vector3.new(0, 3, 6.5), padCF, area, 10)) -- outside the wall
	end)

	-- gems in the lobby (read from the save; the station writes them)

	t.test("gemsOf: the saved gems, 0 for a new player or a broken save", function()
		expect.equal(Lobby.gemsOf({ Gems = 9 }), 9)
		expect.equal(Lobby.gemsOf(nil), 0)
		expect.equal(Lobby.gemsOf({ Gems = "x" }), 0)
	end)

	t.test("stationHolds: a fresh station lock means its last save may still come", function()
		local lockSeconds = 150
		expect.truthy(Lobby.stationHolds({ Lock = { Session = "s", At = 1000 } }, 1010, lockSeconds))
		expect.falsy(Lobby.stationHolds({ Lock = { Session = "s", At = 1000 } }, 1200, lockSeconds)) -- a crashed server's
		expect.falsy(Lobby.stationHolds({ Gems = 3 }, 1010, lockSeconds))
		expect.falsy(Lobby.stationHolds(nil, 1010, lockSeconds))
	end)
end
