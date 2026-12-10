-- Tests for ReplicatedStorage.Shared.TaskBoard: what the corkboard in the kitchenette shows
-- (one paper note per task of the day, pinned on the cork).
return function(t)
	local TaskBoard = require(game:GetService("ReplicatedStorage").Shared.TaskBoard)
	local expect = t.expect

	local TASKS = {
		{ Id = "Cams", Title = "Inspect all cameras", Mandatory = false, Done = false },
		{ Id = "Quota", Title = "Produce the energy quota", Mandatory = true, Done = false },
		{ Id = "Check", Title = "Check the reactor", Mandatory = true, Done = true, DoneBy = "Alice" },
		{ Id = "Waste", Title = "Sell sealed waste", Mandatory = false, Done = true, DoneBy = nil },
	}

	-- notes: one note per task, mandatory first

	t.test("notes puts mandatory tasks first and keeps the order inside each group", function()
		local notes = TaskBoard.notes(TASKS)
		expect.equal(#notes, 4)
		expect.equal(notes[1].Id, "Quota")
		expect.equal(notes[2].Id, "Check")
		expect.equal(notes[3].Id, "Cams")
		expect.equal(notes[4].Id, "Waste")
	end)

	t.test("notes copies title, kind and who finished the task", function()
		local notes = TaskBoard.notes(TASKS)
		expect.equal(notes[2].Title, "Check the reactor")
		expect.truthy(notes[2].Mandatory)
		expect.truthy(notes[2].Done)
		expect.equal(notes[2].DoneBy, "Alice")
		expect.falsy(notes[3].Mandatory)
		expect.falsy(notes[3].Done)
	end)

	t.test("notes adds the progress text of a task (the energy quota)", function()
		local notes = TaskBoard.notes(TASKS, { Quota = "12.3 / 35.0 GJ" })
		expect.equal(notes[1].Progress, "12.3 / 35.0 GJ")
		expect.equal(notes[2].Progress, nil)
	end)

	t.test("notes of an empty or missing list is empty", function()
		expect.equal(#TaskBoard.notes({}), 0)
		expect.equal(#TaskBoard.notes(nil :: any), 0)
	end)

	-- grid: columns and rows for the notes (at most 4 in a row, rows as even as possible)

	t.test("grid puts up to 4 notes in one row", function()
		for n = 1, 4 do
			local cols, rows = TaskBoard.grid(n)
			expect.equal(cols, n)
			expect.equal(rows, 1)
		end
	end)

	t.test("grid splits 5 to 8 notes into two rows", function()
		local cols, rows = TaskBoard.grid(5)
		expect.equal(cols, 3)
		expect.equal(rows, 2)
		cols, rows = TaskBoard.grid(8)
		expect.equal(cols, 4)
		expect.equal(rows, 2)
	end)

	t.test("grid fits every note for long lists", function()
		for n = 1, 20 do
			local cols, rows = TaskBoard.grid(n)
			expect.truthy(cols * rows >= n)
			expect.truthy(cols <= 4)
			expect.truthy(cols * (rows - 1) < n) -- no empty last row
		end
	end)

	t.test("grid of zero notes is one empty cell", function()
		local cols, rows = TaskBoard.grid(0)
		expect.equal(cols, 1)
		expect.equal(rows, 1)
	end)

	-- tilt: every note hangs a little crooked, the same way every time

	t.test("tilt is small, never straight, and the same for the same note", function()
		for i = 1, 12 do
			local a = TaskBoard.tilt(i)
			expect.truthy(math.abs(a) >= 1 and math.abs(a) <= TaskBoard.MAX_TILT)
			expect.equal(TaskBoard.tilt(i), a)
		end
	end)

	t.test("tilt alternates so neighbours lean different ways", function()
		for i = 1, 11 do
			expect.truthy(TaskBoard.tilt(i) * TaskBoard.tilt(i + 1) < 0)
		end
	end)

	-- texts

	t.test("headerText names the day", function()
		expect.equal(TaskBoard.headerText(4), "CYCLE 4 TASKS")
		expect.equal(TaskBoard.headerText(nil :: any), "CYCLE ? TASKS")
	end)

	t.test("doneByText is the player's name, or nothing when no player did it", function()
		expect.equal(TaskBoard.doneByText("Alice"), "Alice")
		expect.equal(TaskBoard.doneByText(nil), "")
		expect.equal(TaskBoard.doneByText(""), "")
	end)
end
