-- Tests for ReplicatedStorage.Shared.Mvp: the best player of the day (user's choice, 2026-11-29).
-- Points (Config.Mvp.Points): mandatory task 3, optional task 2, defibrillator revive 3, valve opened 2,
-- pressure released 2, fuel rod into the reactor 1. Shown in the evening summary; the MVP wears a
-- crown the next day. Playing alone: no MVP. A tie: whoever reached the top score first.
return function(t)
	local Mvp = require(game:GetService("ReplicatedStorage").Shared.Mvp)
	local expect = t.expect

	local CFG = {
		MinPlayers = 2,
		Points = { MandatoryTask = 3, OptionalTask = 2, Revive = 3, Valve = 2, Pressure = 2, Rod = 1 },
	}

	t.test("a new board has no points", function()
		local b = Mvp.newBoard()
		expect.equal(Mvp.pointsOf(b, 1), 0)
	end)

	t.test("pointsFor reads the config, unknown actions give 0", function()
		expect.equal(Mvp.pointsFor("MandatoryTask", CFG), 3)
		expect.equal(Mvp.pointsFor("Rod", CFG), 1)
		expect.equal(Mvp.pointsFor("Dance", CFG), 0)
		expect.equal(Mvp.pointsFor(nil, CFG), 0)
	end)

	t.test("taskAction: mandatory or optional", function()
		expect.equal(Mvp.taskAction(true), "MandatoryTask")
		expect.equal(Mvp.taskAction(false), "OptionalTask")
	end)

	t.test("award adds the action's points", function()
		local b = Mvp.newBoard()
		expect.truthy(Mvp.award(b, 1, "Valve", CFG))
		Mvp.award(b, 1, "Rod", CFG)
		expect.equal(Mvp.pointsOf(b, 1), 3)
	end)

	t.test("award of an unknown action changes nothing", function()
		local b = Mvp.newBoard()
		expect.falsy(Mvp.award(b, 1, "Dance", CFG))
		expect.equal(Mvp.pointsOf(b, 1), 0)
	end)

	-- picking the MVP among the players still in the server

	t.test("pick: the most points wins", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 1, "Rod", CFG)
		Mvp.award(b, 2, "MandatoryTask", CFG)
		local id, points = Mvp.pick(b, { 1, 2 }, CFG)
		expect.equal(id, 2)
		expect.equal(points, 3)
	end)

	t.test("pick: a tie goes to who reached the top score first", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 1, "Valve", CFG) -- 1 has 2 first
		Mvp.award(b, 2, "Rod", CFG)
		Mvp.award(b, 2, "Rod", CFG) -- 2 reaches 2 later
		expect.equal((Mvp.pick(b, { 1, 2 }, CFG)), 1)
	end)

	t.test("pick: a tie is decided by when the final score was reached, not the first point", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 2, "Rod", CFG) -- 2 scores first (1)...
		Mvp.award(b, 1, "Valve", CFG) -- ...1 reaches 2
		Mvp.award(b, 2, "Rod", CFG) -- 2 reaches 2 only now
		expect.equal((Mvp.pick(b, { 1, 2 }, CFG)), 1)
	end)

	t.test("pick: nobody when playing alone", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 1, "MandatoryTask", CFG)
		expect.equal(Mvp.pick(b, { 1 }, CFG), nil)
	end)

	t.test("pick: nobody when nobody scored", function()
		expect.equal(Mvp.pick(Mvp.newBoard(), { 1, 2 }, CFG), nil)
	end)

	t.test("pick: a player who left can't be the MVP", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 9, "MandatoryTask", CFG) -- left the server
		Mvp.award(b, 1, "Rod", CFG)
		expect.equal((Mvp.pick(b, { 1, 2 }, CFG)), 1)
	end)

	t.test("reset clears the board for a new day", function()
		local b = Mvp.newBoard()
		Mvp.award(b, 1, "Valve", CFG)
		Mvp.reset(b)
		expect.equal(Mvp.pointsOf(b, 1), 0)
		expect.equal(Mvp.pick(b, { 1, 2 }, CFG), nil)
	end)

	-- The evening screen shows the MVP as a face in a circle now (Shared.DaySummary).
	t.test("summaryLine is gone (replaced by DaySummary)", function()
		expect.equal((Mvp :: any).summaryLine, nil)
	end)
end
