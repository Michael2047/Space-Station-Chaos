-- Tests for ReplicatedStorage.Shared.DayTasks: the day's mandatory and optional task list.
return function(t)
	local DayTasks = require(game:GetService("ReplicatedStorage").Shared.DayTasks)
	local expect = t.expect

	local DEFS = {
		{ Id = "CheckReactor", Title = "Check the reactor", Mandatory = true },
		{ Id = "Refuel", Title = "Refuel the reactor", Mandatory = true },
		{ Id = "InspectCameras", Title = "Inspect all cameras", Mandatory = false },
	}

	-- newDay

	t.test("newDay copies every definition as not done", function()
		local tasks = DayTasks.newDay(DEFS)
		expect.equal(#tasks, 3)
		for i, task in tasks do
			expect.equal(task.Id, DEFS[i].Id)
			expect.equal(task.Title, DEFS[i].Title)
			expect.equal(task.Mandatory, DEFS[i].Mandatory)
			expect.falsy(task.Done)
			expect.equal(task.DoneBy, nil)
		end
	end)

	-- A new day must not share state with the definitions or the previous day.
	t.test("newDay returns fresh tables", function()
		local day1 = DayTasks.newDay(DEFS)
		DayTasks.complete(day1, "CheckReactor", "Alice")
		local day2 = DayTasks.newDay(DEFS)
		expect.falsy(day2[1].Done)
		expect.equal(DEFS[1].Done, nil)
	end)

	t.test("newDay rejects duplicate ids", function()
		expect.throws(function()
			DayTasks.newDay({ { Id = "A", Title = "a", Mandatory = true }, { Id = "A", Title = "b", Mandatory = false } })
		end)
	end)

	-- complete

	t.test("complete marks the task done and remembers who did it", function()
		local tasks = DayTasks.newDay(DEFS)
		expect.truthy(DayTasks.complete(tasks, "Refuel", "Bob"))
		expect.truthy(tasks[2].Done)
		expect.equal(tasks[2].DoneBy, "Bob")
	end)

	-- The first player keeps the credit; completing twice changes nothing.
	t.test("complete of an already done task returns false and keeps the first player", function()
		local tasks = DayTasks.newDay(DEFS)
		DayTasks.complete(tasks, "Refuel", "Bob")
		expect.falsy(DayTasks.complete(tasks, "Refuel", "Alice"))
		expect.equal(tasks[2].DoneBy, "Bob")
	end)

	t.test("complete of an unknown task returns false", function()
		local tasks = DayTasks.newDay(DEFS)
		expect.falsy(DayTasks.complete(tasks, "Nope", "Bob"))
		expect.falsy(DayTasks.complete(tasks, nil, "Bob"))
	end)

	-- counts

	t.test("mandatoryLeft counts unfinished mandatory tasks only", function()
		local tasks = DayTasks.newDay(DEFS)
		expect.equal(DayTasks.mandatoryLeft(tasks), 2)
		DayTasks.complete(tasks, "InspectCameras", "A")
		expect.equal(DayTasks.mandatoryLeft(tasks), 2)
		DayTasks.complete(tasks, "CheckReactor", "A")
		expect.equal(DayTasks.mandatoryLeft(tasks), 1)
		DayTasks.complete(tasks, "Refuel", "A")
		expect.equal(DayTasks.mandatoryLeft(tasks), 0)
	end)

	t.test("mandatoryLeft of a day without mandatory tasks is 0", function()
		expect.equal(DayTasks.mandatoryLeft(DayTasks.newDay({})), 0)
	end)

	t.test("summarize counts done and total per kind", function()
		local tasks = DayTasks.newDay(DEFS)
		DayTasks.complete(tasks, "CheckReactor", "A")
		DayTasks.complete(tasks, "InspectCameras", "B")
		expect.deepEqual(DayTasks.summarize(tasks), {
			MandatoryDone = 1,
			MandatoryTotal = 2,
			OptionalDone = 1,
			OptionalTotal = 1,
		})
	end)

	-- add: a task that appears during the day (e.g. "Fix server wiring" when the servers break)

	t.test("add puts a new task at the end of the list", function()
		local tasks = DayTasks.newDay(DEFS)
		expect.truthy(DayTasks.add(tasks, { Id = "FixServerWiring", Title = "Fix server wiring", Mandatory = false }))
		expect.equal(#tasks, 4)
		expect.equal(tasks[4].Id, "FixServerWiring")
		expect.falsy(tasks[4].Done)
		expect.equal(DayTasks.summarize(tasks).OptionalTotal, 2)
	end)

	t.test("add does not add the same task twice (and keeps a done one done)", function()
		local tasks = DayTasks.newDay(DEFS)
		local def = { Id = "FixServerWiring", Title = "Fix server wiring", Mandatory = false }
		DayTasks.add(tasks, def)
		DayTasks.complete(tasks, "FixServerWiring", "A")
		expect.falsy(DayTasks.add(tasks, def))
		expect.equal(#tasks, 4)
		expect.truthy(tasks[4].Done)
	end)

	t.test("add does not change the definition it was given", function()
		local tasks = DayTasks.newDay({})
		local def = { Id = "X", Title = "X", Mandatory = false }
		DayTasks.add(tasks, def)
		DayTasks.complete(tasks, "X", "A")
		expect.equal(def.Done, nil)
	end)

	-- Reward / Fine: money for an optional task, fine for a missed mandatory one

	t.test("newDay and add copy Reward and Fine (nil when the definition has none)", function()
		local tasks = DayTasks.newDay({
			{ Id = "A", Title = "a", Mandatory = true, Fine = 100 },
			{ Id = "B", Title = "b", Mandatory = false, Reward = 40 },
		})
		expect.equal(tasks[1].Fine, 100)
		expect.equal(tasks[1].Reward, nil)
		expect.equal(tasks[2].Reward, 40)
		DayTasks.add(tasks, { Id = "C", Title = "c", Mandatory = false })
		expect.equal(tasks[3].Reward, nil)
		expect.equal(tasks[3].Fine, nil)
	end)

	t.test("missedFine adds up the fines of the tasks not done", function()
		local tasks = DayTasks.newDay({
			{ Id = "Quota", Title = "q", Mandatory = true }, -- no fine of its own here
			{ Id = "A", Title = "a", Mandatory = true, Fine = 100 },
			{ Id = "B", Title = "b", Mandatory = true, Fine = 100 },
			{ Id = "C", Title = "c", Mandatory = false, Reward = 40 },
		})
		expect.equal(DayTasks.missedFine(tasks), 200)
		DayTasks.complete(tasks, "A", "Bob")
		expect.equal(DayTasks.missedFine(tasks), 100)
		DayTasks.complete(tasks, "B", "Bob")
		expect.equal(DayTasks.missedFine(tasks), 0)
	end)

	t.test("missedFine ignores broken fines and an empty list", function()
		expect.equal(DayTasks.missedFine({}), 0)
		local tasks = DayTasks.newDay({
			{ Id = "A", Title = "a", Mandatory = true, Fine = -50 },
			{ Id = "B", Title = "b", Mandatory = true, Fine = 0 / 0 },
			{ Id = "C", Title = "c", Mandatory = true, Fine = math.huge },
		})
		expect.equal(DayTasks.missedFine(tasks), 0)
	end)

	t.test("rewardOf gives a task's reward, 0 for none or an unknown task", function()
		local tasks = DayTasks.newDay({
			{ Id = "A", Title = "a", Mandatory = false, Reward = 40 },
			{ Id = "B", Title = "b", Mandatory = false },
			{ Id = "C", Title = "c", Mandatory = false, Reward = -5 },
		})
		expect.equal(DayTasks.rewardOf(tasks, "A"), 40)
		expect.equal(DayTasks.rewardOf(tasks, "B"), 0)
		expect.equal(DayTasks.rewardOf(tasks, "C"), 0)
		expect.equal(DayTasks.rewardOf(tasks, "Nope"), 0)
	end)

	-- roll: the day's list = the fixed tasks + random picks from the mandatory and optional pools

	local function def(id: string, mandatory: boolean)
		return { Id = id, Title = id, Mandatory = mandatory }
	end
	local CFG = {
		Fixed = { def("Quota", true), def("Check", true) },
		MandatoryPool = { def("M1", true), def("M2", true), def("M3", true), def("M4", true) },
		OptionalPool = { def("O1", false), def("O2", false), def("O3", false), def("O4", false), def("O5", false) },
		MandatoryPicks = 1,
		OptionalPicks = 3,
	}
	local function ids(defs): { string }
		local out = {}
		for _, d in defs do
			table.insert(out, d.Id)
		end
		return out
	end
	local function count(defs, prefix: string): number
		local n = 0
		for _, d in defs do
			if d.Id:sub(1, #prefix) == prefix then
				n += 1
			end
		end
		return n
	end

	t.test("roll starts with the fixed tasks, then the picks", function()
		local defs = DayTasks.roll(CFG, Random.new(1))
		expect.equal(#defs, 6)
		expect.equal(defs[1].Id, "Quota")
		expect.equal(defs[2].Id, "Check")
		expect.equal(count(defs, "M"), 1)
		expect.equal(count(defs, "O"), 3)
		expect.equal(defs[3].Id:sub(1, 1), "M") -- mandatory pick before the optional ones
	end)

	t.test("roll never picks the same task twice and the list works with newDay", function()
		for seed = 1, 50 do
			local defs = DayTasks.roll(CFG, Random.new(seed))
			local seen = {}
			for _, d in defs do
				expect.falsy(seen[d.Id])
				seen[d.Id] = true
			end
			DayTasks.newDay(defs) -- would throw on a duplicate id
		end
	end)

	t.test("roll gives different days (not always the same picks)", function()
		local lists = {}
		for seed = 1, 30 do
			lists[table.concat(ids(DayTasks.roll(CFG, Random.new(seed))), ",")] = true
		end
		local different = 0
		for _ in lists do
			different += 1
		end
		expect.truthy(different > 3)
	end)

	t.test("roll avoids yesterday's picks while the pool has enough others", function()
		local avoid = { M1 = true, M2 = true, M3 = true, O1 = true, O2 = true }
		for seed = 1, 30 do
			local defs = DayTasks.roll(CFG, Random.new(seed), avoid)
			local picked = ids(defs)
			expect.equal(picked[3], "M4") -- the only mandatory one not done yesterday
			expect.deepEqual({ table.unpack(picked, 4) }, { "O3", "O4", "O5" }) -- pool order kept
		end
	end)

	t.test("roll falls back to yesterday's picks when the pool is too small", function()
		local avoid = { O1 = true, O2 = true, O3 = true, O4 = true }
		local defs = DayTasks.roll(CFG, Random.new(7), avoid)
		expect.equal(count(defs, "O"), 3)
		local hasO5 = false
		for _, d in defs do
			hasO5 = hasO5 or d.Id == "O5"
		end
		expect.truthy(hasO5)
	end)

	t.test("roll takes the whole pool when it asks for more than there is", function()
		local small = table.clone(CFG)
		small.OptionalPool = { def("O1", false), def("O2", false) }
		small.MandatoryPicks = 0
		local defs = DayTasks.roll(small, Random.new(3))
		expect.deepEqual(ids(defs), { "Quota", "Check", "O1", "O2" })
	end)

	t.test("roll with broken or missing counts and pools gives just the fixed tasks", function()
		local broken = { Fixed = CFG.Fixed, MandatoryPicks = -2, OptionalPicks = 0 / 0 }
		expect.deepEqual(ids(DayTasks.roll(broken, Random.new(1))), { "Quota", "Check" })
		expect.deepEqual(ids(DayTasks.roll({}, Random.new(1))), {})
	end)

	t.test("roll does not change the config", function()
		DayTasks.roll(CFG, Random.new(5), { M1 = true })
		expect.deepEqual(ids(CFG.MandatoryPool), { "M1", "M2", "M3", "M4" })
		expect.equal(#CFG.OptionalPool, 5)
	end)

	t.test("ids lists the day's task ids for tomorrow's roll", function()
		local tasks = DayTasks.newDay({ def("Quota", true), def("M2", true), def("O1", false) })
		expect.deepEqual(DayTasks.ids(tasks), { Quota = true, M2 = true, O1 = true })
		expect.deepEqual(DayTasks.ids({}), {})
	end)

	-- doneText: the notice everyone sees when a task is done

	t.test("doneText names the task, the player and the reward", function()
		expect.equal(DayTasks.doneText("Mop up a puddle", "Bob", 40), "Task done: Mop up a puddle (Bob) +40 Power Money")
		expect.equal(DayTasks.doneText("Check the reactor", "Bob", 0), "Task done: Check the reactor (Bob)")
		expect.equal(DayTasks.doneText("Produce the energy quota", nil, 0), "Task done: Produce the energy quota")
		expect.equal(DayTasks.doneText("Sell sealed waste", nil, 40), "Task done: Sell sealed waste +40 Power Money")
	end)

	-- forAction: which day task an action of another system finishes (MVP actions like "Rod")

	t.test("forAction maps an action to its task id, nil for others", function()
		local map = { Rod = "LoadFuelRod", Pressure = "CalibratePressure" }
		expect.equal(DayTasks.forAction(map, "Rod"), "LoadFuelRod")
		expect.equal(DayTasks.forAction(map, "Revive"), nil)
		expect.equal(DayTasks.forAction(nil, "Rod"), nil)
		expect.equal(DayTasks.forAction(map, nil), nil)
	end)

	-- pick: the training's fixed list (user, 2026-12-07): these tasks, in this order, from any pool
	t.test("pick takes the listed tasks in the list's order", function()
		local defs = DayTasks.pick(CFG, { "Check", "M3", "Quota", "O2" })
		expect.deepEqual(ids(defs), { "Check", "M3", "Quota", "O2" })
		expect.truthy(defs[2].Mandatory)
		expect.falsy(defs[4].Mandatory)
		expect.equal(#DayTasks.newDay(defs), 4)
	end)

	t.test("pick skips unknown ids and repeats", function()
		expect.deepEqual(ids(DayTasks.pick(CFG, { "Nope", "M1", "M1" })), { "M1" })
		expect.equal(#DayTasks.pick(CFG, {}), 0)
	end)
	-- the tier of difficulty sets how many mandatory tasks (Shared.Difficulty, user 2026-12-07)
	t.test("roll: mandatoryPicks overrides the config's count", function()
		local defs = DayTasks.roll(CFG, Random.new(4), nil, 3)
		local mandatory = 0
		for _, d in defs do
			mandatory += if d.Mandatory then 1 else 0
		end
		expect.equal(mandatory, 2 + 3) -- the fixed two + three picks
		expect.equal(#defs, 2 + 3 + 3)
	end)
end
