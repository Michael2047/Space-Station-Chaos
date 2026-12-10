-- Tests for ReplicatedStorage.Shared.Decontamination: shower timers, washing, curtains, bench seats.
return function(t)
	local Decontamination = require(game:GetService("ReplicatedStorage").Shared.Decontamination)
	local expect = t.expect

	local CFG = {
		ShowerSeconds = 5,
		ButtonRange = 6,
		CurtainRange = 6,
		CurtainOpenWidth = 1.2,
		CurtainFoldThickness = 0.3,
		BenchSeats = 3,
		SitRange = 6,
		ShowersPerDay = 1,
	}
	local RAD = { ShowerRadius = 3 }

	-- newShower / startWater / isRunning: the button pours water for ShowerSeconds

	t.test("a new shower is off", function()
		local s = Decontamination.newShower()
		expect.falsy(Decontamination.isRunning(s, 0))
		expect.falsy(Decontamination.isRunning(s, 1000))
	end)

	t.test("startWater runs the shower for ShowerSeconds", function()
		local s = Decontamination.newShower()
		Decontamination.startWater(s, 100, CFG)
		expect.truthy(Decontamination.isRunning(s, 100))
		expect.truthy(Decontamination.isRunning(s, 104.9))
		expect.falsy(Decontamination.isRunning(s, 105))
		expect.falsy(Decontamination.isRunning(s, 200))
	end)

	t.test("pressing again while it runs restarts the full time", function()
		local s = Decontamination.newShower()
		Decontamination.startWater(s, 100, CFG)
		Decontamination.startWater(s, 103, CFG)
		expect.truthy(Decontamination.isRunning(s, 107.5))
		expect.falsy(Decontamination.isRunning(s, 108))
	end)

	t.test("startWater ignores a broken clock", function()
		local s = Decontamination.newShower()
		Decontamination.startWater(s, 0 / 0, CFG)
		expect.falsy(Decontamination.isRunning(s, 0))
		Decontamination.startWater(s, math.huge, CFG)
		expect.falsy(Decontamination.isRunning(s, math.huge))
		expect.falsy(Decontamination.isRunning(s, nil :: any))
	end)

	t.test("remaining counts down to 0", function()
		local s = Decontamination.newShower()
		expect.equal(Decontamination.remaining(s, 10), 0)
		Decontamination.startWater(s, 10, CFG)
		expect.near(Decontamination.remaining(s, 12), 3)
		expect.equal(Decontamination.remaining(s, 20), 0)
	end)

	-- isWashed: below a shower head that has water running

	local HEAD = Vector3.new(80, 9, 0)
	local UNDER = Vector3.new(81, 3, 1)

	t.test("isWashed under a running shower", function()
		expect.truthy(Decontamination.isWashed({ { Position = HEAD, Running = true } }, UNDER, RAD))
	end)

	t.test("isWashed is false under a shower that is off", function()
		expect.falsy(Decontamination.isWashed({ { Position = HEAD, Running = false } }, UNDER, RAD))
	end)

	t.test("isWashed is false away from the running shower", function()
		local heads = {
			{ Position = HEAD, Running = false },
			{ Position = Vector3.new(90, 9, 0), Running = true },
		}
		expect.falsy(Decontamination.isWashed(heads, UNDER, RAD))
		expect.truthy(Decontamination.isWashed(heads, Vector3.new(90, 3, 0), RAD))
	end)

	t.test("isWashed with no showers is false", function()
		expect.falsy(Decontamination.isWashed({}, UNDER, RAD))
	end)

	-- inReach: server-side distance checks for buttons, curtains, seats

	t.test("inReach within range only", function()
		expect.truthy(Decontamination.inReach(0, 6))
		expect.truthy(Decontamination.inReach(6, 6))
		expect.falsy(Decontamination.inReach(6.01, 6))
	end)

	t.test("inReach is false without a distance (no living character)", function()
		expect.falsy(Decontamination.inReach(nil, 6))
		expect.falsy(Decontamination.inReach(0 / 0, 6))
		expect.falsy(Decontamination.inReach("1" :: any, 6))
	end)

	-- curtainShape: closed spans the whole opening; open is bunched at the local -X end

	local CLOSED_CF = CFrame.new(81, 5, 6)
	local CLOSED_SIZE = Vector3.new(9.5, 6.8, 0.1)

	t.test("a closed curtain keeps the closed shape", function()
		local cf, size = Decontamination.curtainShape(CLOSED_CF, CLOSED_SIZE, false, CFG)
		expect.equal(cf, CLOSED_CF)
		expect.equal(size, CLOSED_SIZE)
	end)

	t.test("an open curtain is bunched at the -X end, same height", function()
		local cf, size = Decontamination.curtainShape(CLOSED_CF, CLOSED_SIZE, true, CFG)
		expect.near(size.X, CFG.CurtainOpenWidth)
		expect.near(size.Y, CLOSED_SIZE.Y)
		expect.near(size.Z, CFG.CurtainFoldThickness)
		-- its -X edge stays where the closed curtain's -X edge is
		-- (positions are 32-bit floats in Roblox: compare to 1e-4)
		expect.near(cf.Position.X - size.X / 2, CLOSED_CF.Position.X - CLOSED_SIZE.X / 2, 1e-4)
		expect.near(cf.Position.Y, CLOSED_CF.Position.Y, 1e-4)
		expect.near(cf.Position.Z, CLOSED_CF.Position.Z, 1e-4)
	end)

	t.test("an open curtain follows the curtain's rotation", function()
		local turned = CFrame.new(81, 5, 6) * CFrame.Angles(0, math.rad(90), 0)
		local cf = Decontamination.curtainShape(turned, CLOSED_SIZE, true, CFG)
		-- local -X of a curtain turned 90 degrees points along world +Z
		local shift = (CLOSED_SIZE.X - CFG.CurtainOpenWidth) / 2
		expect.near(cf.Position.X, 81, 1e-4)
		expect.near(cf.Position.Z, 6 + shift, 1e-4)
	end)

	t.test("an open curtain is never wider than the closed one", function()
		local narrow = Vector3.new(1, 6.8, 0.1)
		local _, size = Decontamination.curtainShape(CLOSED_CF, narrow, true, CFG)
		expect.near(size.X, 1)
	end)

	t.test("curtainPromptText tells what pressing does", function()
		expect.equal(Decontamination.curtainPromptText(true), "Close curtain")
		expect.equal(Decontamination.curtainPromptText(false), "Open curtain")
	end)

	-- seatOffsets: seats evenly along the bench, centered

	t.test("seatOffsets spreads seats evenly along the bench", function()
		local offsets = Decontamination.seatOffsets(12, 3)
		expect.equal(#offsets, 3)
		expect.near(offsets[1], -4)
		expect.near(offsets[2], 0)
		expect.near(offsets[3], 4)
	end)

	t.test("seatOffsets with one seat is the middle", function()
		local offsets = Decontamination.seatOffsets(12, 1)
		expect.equal(#offsets, 1)
		expect.near(offsets[1], 0)
	end)

	t.test("seatOffsets with no seats or a bad count is empty", function()
		expect.equal(#Decontamination.seatOffsets(12, 0), 0)
		expect.equal(#Decontamination.seatOffsets(12, -2), 0)
		expect.equal(#Decontamination.seatOffsets(12, nil :: any), 0)
	end)

	-- canSit: free seat within reach

	t.test("canSit on a free seat in reach", function()
		expect.truthy(Decontamination.canSit(false, 3, CFG))
	end)

	t.test("canSit is false on a taken seat or out of reach", function()
		expect.falsy(Decontamination.canSit(true, 3, CFG))
		expect.falsy(Decontamination.canSit(false, 10, CFG))
		expect.falsy(Decontamination.canSit(false, nil, CFG))
	end)

	-- tryUseShower: each player may start the water ShowersPerDay times a day (counts by UserId)

	t.test("tryUseShower allows the first shower of the day and refuses the next", function()
		local used = {}
		expect.truthy(Decontamination.tryUseShower(used, 101, 1))
		expect.falsy(Decontamination.tryUseShower(used, 101, 1))
		expect.falsy(Decontamination.tryUseShower(used, 101, 1))
		expect.equal(used[101], 1) -- a refused try is not counted
	end)

	t.test("tryUseShower counts every player on their own", function()
		local used = {}
		expect.truthy(Decontamination.tryUseShower(used, 101, 1))
		expect.truthy(Decontamination.tryUseShower(used, 202, 1))
		expect.falsy(Decontamination.tryUseShower(used, 202, 1))
	end)

	t.test("tryUseShower allows as many showers as the limit", function()
		local used = {}
		expect.truthy(Decontamination.tryUseShower(used, 101, 2))
		expect.truthy(Decontamination.tryUseShower(used, 101, 2))
		expect.falsy(Decontamination.tryUseShower(used, 101, 2))
	end)

	t.test("tryUseShower refuses with no limit or a broken one", function()
		expect.falsy(Decontamination.tryUseShower({}, 101, 0))
		expect.falsy(Decontamination.tryUseShower({}, 101, 0 / 0))
		expect.falsy(Decontamination.tryUseShower({}, 101, nil :: any))
	end)

	t.test("a new day (an emptied table) gives everyone their shower back", function()
		local used = {}
		Decontamination.tryUseShower(used, 101, 1)
		table.clear(used)
		expect.truthy(Decontamination.tryUseShower(used, 101, 1))
	end)

	-- showerLimit: training players may wash as often as they need (the Wash step must not get stuck)

	t.test("showerLimit is ShowersPerDay on a normal shift", function()
		expect.equal(Decontamination.showerLimit(false, CFG), 1)
	end)

	t.test("showerLimit has no limit on a training server", function()
		expect.equal(Decontamination.showerLimit(true, CFG), math.huge)
		expect.truthy(Decontamination.tryUseShower({}, 101, Decontamination.showerLimit(true, CFG)))
	end)

	t.test("usedUpText tells the player to come back tomorrow, in English", function()
		local text = Decontamination.usedUpText()
		expect.equal(type(text), "string")
		expect.truthy(string.find(string.lower(text), "tomorrow", 1, true))
	end)
end
