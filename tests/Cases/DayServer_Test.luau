-- Tests for ServerScriptService.Server.DayServer helpers: bed positions (the corkboard: TaskBoardServer_Test).
return function(t)
	local DayServer = require(game:GetService("ServerScriptService").Server.DayServer)
	local expect = t.expect

	-- Bed positions

	local function makeBed()
		local bed = Instance.new("Part")
		bed.Size = Vector3.new(8, 1.5, 4)
		bed.CFrame = CFrame.new(-95, 2.25, -22)
		return bed
	end

	t.test("lieCFrame lies on top of the bed, head toward -X (the pillow side)", function()
		local bed = makeBed()
		local cf = DayServer.lieCFrame(bed)
		expect.near(cf.Position.X, -95, 1e-4)
		expect.near(cf.Position.Z, -22, 1e-4)
		expect.truthy(cf.Position.Y > 3) -- above the mattress top
		expect.near(cf.UpVector:Dot(Vector3.new(-1, 0, 0)), 1, 1e-4) -- head points to the pillow
		expect.near(cf.LookVector:Dot(Vector3.yAxis), 1, 1e-4) -- face looks at the ceiling
		bed:Destroy()
	end)

	-- Follows the bed when it is rotated in the map.
	t.test("lieCFrame follows a rotated bed", function()
		local bed = makeBed()
		bed.CFrame = CFrame.new(0, 2.25, 0) * CFrame.Angles(0, math.rad(90), 0)
		local cf = DayServer.lieCFrame(bed)
		expect.near(cf.UpVector:Dot(-bed.CFrame.RightVector), 1, 1e-4)
		bed:Destroy()
	end)

	t.test("wakeCFrame stands beside the bed, upright", function()
		local bed = makeBed()
		local cf = DayServer.wakeCFrame(bed)
		expect.truthy(math.abs(cf.Position.Z - -22) > bed.Size.Z / 2) -- not inside the bed
		expect.near(cf.UpVector.Y, 1, 1e-4)
		bed:Destroy()
	end)

	-- getBeds: Bed1..BedN, not frames or pillows

	t.test("getBeds returns parts named Bed<number>, sorted", function()
		local folder = Instance.new("Folder")
		for _, name in { "Bed2", "BedFrame1", "Pillow1", "Bed1", "Bed10" } do
			local p = Instance.new("Part")
			p.Name = name
			p.Parent = folder
		end
		local names = {}
		for i, bed in DayServer.getBeds(folder) do
			names[i] = bed.Name
		end
		expect.deepEqual(names, { "Bed1", "Bed2", "Bed10" })
		folder:Destroy()
	end)

	t.test("getBeds of a missing folder is empty", function()
		expect.equal(#DayServer.getBeds(nil), 0)
	end)

	-- findCorkboard: the kitchenette board part, not the prop library's Corkboard model

	t.test("findCorkboard skips a Corkboard model and finds the board part", function()
		local base = Instance.new("Model")
		local decor = Instance.new("Folder")
		decor.Name = "Decor"
		decor.Parent = base
		local sample = Instance.new("Model") -- Decor.PropModels.Corkboard, found first before
		sample.Name = "Corkboard"
		sample.Parent = decor
		local rooms = Instance.new("Folder")
		rooms.Name = "Rooms"
		rooms.Parent = base
		local board = Instance.new("Part")
		board.Name = "Corkboard"
		board.Parent = rooms
		expect.equal(DayServer.findCorkboard(base), board)
		base:Destroy()
	end)

	t.test("findCorkboard is nil with no board part or no base", function()
		local base = Instance.new("Model")
		local sample = Instance.new("Model")
		sample.Name = "Corkboard"
		sample.Parent = base
		expect.equal(DayServer.findCorkboard(base), nil)
		expect.equal(DayServer.findCorkboard(nil), nil)
		base:Destroy()
	end)

	-- a player sitting on a bunk seat (BunkServer) who presses Sleep is taken off the seat first
	t.test("leaveSeat removes the seat's weld so the body can be moved onto the bed", function()
		local seat = Instance.new("Seat")
		local weld = Instance.new("Weld")
		weld.Name = "SeatWeld"
		weld.Parent = seat
		DayServer.leaveSeat(seat)
		expect.equal(seat:FindFirstChild("SeatWeld"), nil)
		seat:Destroy()
	end)

	t.test("leaveSeat when not sitting does nothing", function()
		DayServer.leaveSeat(nil) -- no error
		expect.truthy(true)
	end)

	-- the client plays the lullaby while its player sleeps: the server says so on the player
	t.test("markSleeping sets the Sleeping attribute and clears it (no false left behind)", function()
		local player = Instance.new("Folder") -- stands in for a Player: only its attributes are used
		DayServer.markSleeping(player, true)
		expect.equal(player:GetAttribute("Sleeping"), true)
		DayServer.markSleeping(player, false)
		expect.equal(player:GetAttribute("Sleeping"), nil)
		DayServer.markSleeping(player, false) -- twice: still nothing
		expect.equal(player:GetAttribute("Sleeping"), nil)
		player:Destroy()
	end)

	t.test("markSleeping with no player does nothing", function()
		DayServer.markSleeping(nil, true) -- no error
		expect.truthy(true)
	end)

	-- Before the next morning (user, 2026-12-07): checks may end the shift (bankruptcy). The first one
	-- that gives a reason wins; a broken check never ends the shift.

	t.test("firstLoss: nil when every check lets the morning come", function()
		expect.equal(DayServer.firstLoss({}), nil)
		expect.equal(DayServer.firstLoss({ function() return nil end }), nil)
	end)

	t.test("firstLoss: the first reason", function()
		local second = false
		local reason = DayServer.firstLoss({
			function() return "Bankrupt" end,
			function()
				second = true
				return "Meltdown"
			end,
		})
		expect.equal(reason, "Bankrupt")
		expect.falsy(second)
	end)

	t.test("firstLoss: a broken check is skipped", function()
		local reason = DayServer.firstLoss({
			function() error("oops") end,
			function() return "Bankrupt" end,
		})
		expect.equal(reason, "Bankrupt")
		expect.equal(DayServer.firstLoss({ function() return "Won" end }), nil) -- not a real reason
	end)

	t.test("firstLoss: out of fuel is a real reason", function()
		expect.equal(DayServer.firstLoss({ function() return "OutOfFuel" end }), "OutOfFuel")
	end)

	-- roundResult: what the end screen gets (DayEvent "RoundOver"): the team's distance and the
	-- player's own fields (record) on top (user, 2026-12-10: TOTAL DISTANCE)
	t.test("roundResult: reason, day, days, the distance and the player's extras", function()
		local days = { { Day = 1 } }
		local r = DayServer.roundResult("OutOfFuel", 3, days, 482000, { Best = 500000, NewRecord = false })
		expect.equal(r.Reason, "OutOfFuel")
		expect.equal(r.Day, 3)
		expect.equal(r.Days, days)
		expect.equal(r.Distance, 482000)
		expect.equal(r.Best, 500000)
		expect.equal(r.NewRecord, false)
	end)

	t.test("roundResult: a broken distance is 0 km, no extras is fine", function()
		expect.equal(DayServer.roundResult("Meltdown", 1, {}, nil, nil).Distance, 0)
		expect.equal(DayServer.roundResult("Meltdown", 1, {}, 0 / 0, nil).Distance, 0)
		expect.equal(DayServer.roundResult("Meltdown", 1, {}, -3, nil).Distance, 0)
		expect.equal(DayServer.roundResult("Meltdown", 1, {}, 12, nil).Best, nil)
	end)

	-- Studio only (to try the end of a day without waiting 7 minutes): the timer jumps to secondsLeft
	t.test("skipTimes: the day ends in secondsLeft, bedtime after it", function()
		local dayEnds, bedEnds = DayServer.skipTimes(1000, 100, 30)
		expect.equal(dayEnds, 1100)
		expect.equal(bedEnds, 1130)
	end)

	t.test("skipTimes: negative or broken seconds end the day now", function()
		local dayEnds, bedEnds = DayServer.skipTimes(1000, -5, 30)
		expect.equal(dayEnds, 1000)
		expect.equal(bedEnds, 1030)
		local d2 = DayServer.skipTimes(1000, 0 / 0, 30)
		expect.equal(d2, 1000)
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby and no "DAY N COMPLETE" screen; straight to the
	-- station's gate with the bail-out window, then the closing
	t.test("summaryWait: the end-of-day screen's time, none on a bankrupt evening", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local DaySummary = require(game:GetService("ReplicatedStorage").Shared.DaySummary)
		local full = DaySummary.longestSeconds(Config.DaySummary)
		-- bankrupt: no screen, only the camera's flight to the gate before the window opens
		expect.equal(DayServer.summaryWait({}, Config.DaySummary, 3.5), full)
		expect.equal(DayServer.summaryWait(nil, Config.DaySummary, 3.5), full)
		expect.equal(DayServer.summaryWait({ Bankrupt = true }, Config.DaySummary, 3.5), 3.5)
	end)
	-- the tier of difficulty sets how many random mandatory tasks a day has (user, 2026-12-07)
	t.test("mandatoryPicks: the day's tier's count", function()
		local D = { DaysPerTier = 3, Tiers = { { MandatoryPicks = 1 }, { MandatoryPicks = 2 }, { MandatoryPicks = 4 } } }
		expect.equal(DayServer.mandatoryPicks(1, D), 1)
		expect.equal(DayServer.mandatoryPicks(4, D), 2)
		expect.equal(DayServer.mandatoryPicks(40, D), 4)
	end)
end
