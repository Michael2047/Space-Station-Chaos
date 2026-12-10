-- Tests for ReplicatedStorage.Shared.Hud: what the HUD shows (task panel rows, the health, RAD and
-- sleep bars) and how big it is on small screens.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local Hud = require(ReplicatedStorage.Shared.Hud)
	local expect = t.expect
	local cfg = Config.Hud

	local TASKS = {
		{ Id = "ProduceEnergy", Title = "Produce the energy quota", Mandatory = true, Done = false, Progress = "12.7 / 35.0 GJ" },
		{ Id = "CheckReactor", Title = "Check the reactor", Mandatory = true, Done = true },
		{ Id = "InspectCameras", Title = "Inspect all cameras", Mandatory = false, Done = false },
	}

	local function kinds(rows): string
		local list = {}
		for _, row in rows do
			table.insert(list, row.Kind)
		end
		return table.concat(list, ",")
	end

	-- taskRows: the day, then the mandatory and the optional tasks, each under its heading

	t.test("taskRows: day, mandatory heading and tasks, optional heading and tasks", function()
		local rows = Hud.taskRows(1, TASKS)
		expect.equal(kinds(rows), "Day,Header,Task,Task,Header,Task")
		expect.equal(rows[1].Text, "Cycle 1")
		expect.equal(rows[2].Text, "Mandatory Tasks:")
		expect.equal(rows[5].Text, "Optional Tasks:")
		expect.equal(rows[3].Key, "ProduceEnergy")
		expect.equal(rows[4].Done, true)
		expect.equal(rows[6].Done, false)
	end)

	t.test("taskRows: an empty section says (none)", function()
		local rows = Hud.taskRows(2, { TASKS[1] })
		expect.equal(kinds(rows), "Day,Header,Task,Header,None")
		expect.equal(rows[5].Text, "(none)")
	end)

	t.test("taskRows: unknown day shows ?, a task without an Id is keyed by its title", function()
		local rows = Hud.taskRows(nil, { { Title = "Mop the floor", Mandatory = true, Done = false } })
		expect.equal(rows[1].Text, "Cycle ?")
		expect.equal(rows[3].Key, "Mop the floor")
	end)

	-- taskText: no [ ] in front; progress highlighted; a done task struck through and greyed

	t.test("taskText: an open task is just its title, no box in front", function()
		local text = Hud.taskText(TASKS[3])
		expect.equal(text, "Inspect all cameras")
	end)

	t.test("taskText: progress follows the title in a highlight colour", function()
		local text = Hud.taskText(TASKS[1])
		expect.truthy(text:find("^Produce the energy quota: <font color=\"#%x+\">12.7 / 35.0 GJ</font>$"))
	end)

	t.test("taskText: a done task is struck through and greyed", function()
		local text = Hud.taskText(TASKS[2])
		expect.truthy(text:find("<s>Check the reactor</s>", 1, true))
		expect.truthy(text:find('<font color="#', 1, true))
		expect.falsy(text:find("[", 1, true))
	end)

	t.test("taskText escapes rich text in titles and progress", function()
		local text = Hud.taskText({ Title = "Fix <b>wires</b> & fans", Mandatory = true, Done = false, Progress = "<1>" })
		expect.truthy(text:find("Fix &lt;b&gt;wires&lt;/b&gt; &amp; fans", 1, true))
		expect.truthy(text:find("&lt;1&gt;", 1, true))
	end)

	-- newlyDone: which tasks just got done (they flash green)

	t.test("newlyDone finds tasks that were open and are done now", function()
		local before = { { Id = "A", Title = "A", Mandatory = true, Done = false }, { Id = "B", Title = "B", Mandatory = false, Done = true } }
		local after = { { Id = "A", Title = "A", Mandatory = true, Done = true }, { Id = "B", Title = "B", Mandatory = false, Done = true } }
		local done = Hud.newlyDone(before, after)
		expect.truthy(done.A)
		expect.equal(done.B, nil) -- done earlier: no flash again
	end)

	t.test("newlyDone: nothing on the first list or for a task that was not there before", function()
		local after = { { Id = "A", Title = "A", Mandatory = true, Done = true } }
		expect.equal(next(Hud.newlyDone({}, after)), nil)
		local other = { { Id = "Z", Title = "Z", Mandatory = true, Done = false } }
		expect.equal(next(Hud.newlyDone(other, after)), nil)
	end)

	-- the bars

	t.test("share: value over max, kept in 0..1; broken input is 0", function()
		expect.near(Hud.share(85, 100), 0.85)
		expect.equal(Hud.share(150, 100), 1)
		expect.equal(Hud.share(-5, 100), 0)
		expect.equal(Hud.share(nil, 100), 0)
		expect.equal(Hud.share(0 / 0, 100), 0)
		expect.equal(Hud.share(5, 0), 0)
		expect.equal(Hud.share(5, math.huge), 0)
	end)

	t.test("healthText: whole hit points over the maximum, never 0 while alive", function()
		expect.equal(Hud.healthText(85, 100), "85 / 100")
		expect.equal(Hud.healthText(84.2, 100), "85 / 100")
		expect.equal(Hud.healthText(0.3, 100), "1 / 100")
		expect.equal(Hud.healthText(0, 100), "0 / 100")
		expect.equal(Hud.healthText(-10, 100), "0 / 100")
		expect.equal(Hud.healthText(nil, nil), "-- / --")
	end)

	t.test("healthLevel: good, low below half, critical below a quarter", function()
		expect.equal(Hud.healthLevel(1, cfg), "Good")
		expect.equal(Hud.healthLevel(cfg.HealthLowBelow, cfg), "Good")
		expect.equal(Hud.healthLevel(cfg.HealthLowBelow - 0.01, cfg), "Low")
		expect.equal(Hud.healthLevel(cfg.HealthCriticalBelow - 0.01, cfg), "Critical")
		expect.equal(Hud.healthLevel(0, cfg), "Critical")
	end)

	t.test("radiationText: the body, and the suit while wearing one", function()
		expect.equal(Hud.radiationText(nil, 15), "RAD: 15%")
		expect.equal(Hud.radiationText(60, 15), "RAD: 15% | SUIT: 60%")
		expect.equal(Hud.radiationText(0, nil), "RAD: 0% | SUIT: 0%")
		expect.equal(Hud.radiationText(nil, nil), "RAD: 0%")
	end)

	-- phones (user, 2026-12-08): the bars are as narrow as their text, so the suit line is short:
	-- the icon is a helmet then, the fill still shows the worse of body and suit
	t.test("radiationText compact: the body, or only the suit while wearing one", function()
		expect.equal(Hud.radiationText(nil, 15, true), "RAD: 15%")
		expect.equal(Hud.radiationText(60, 15, true), "SUIT 60%")
		expect.equal(Hud.radiationText(0, nil, true), "SUIT 0%")
		expect.equal(Hud.radiationText(nil, nil, true), "RAD: 0%")
		expect.equal(Hud.radiationText(60, 15, false), "RAD: 15% | SUIT: 60%") -- a computer: both
	end)

	t.test("radiationValue: the bar shows the worse of body and suit", function()
		expect.equal(Hud.radiationValue(nil, 15), 15)
		expect.equal(Hud.radiationValue(60, 15), 60)
		expect.equal(Hud.radiationValue(10, 40), 40)
		expect.equal(Hud.radiationValue(nil, nil), 0)
	end)

	-- the hazmat suit as the wearer sees it (visor, breathing, RAD icon, message)

	t.test("wearingSuit: the RadiationSuit attribute is a number while the suit is on", function()
		expect.truthy(Hud.wearingSuit(0))
		expect.truthy(Hud.wearingSuit(60))
		expect.falsy(Hud.wearingSuit(nil))
		expect.falsy(Hud.wearingSuit(0 / 0))
		expect.falsy(Hud.wearingSuit("60"))
	end)

	t.test("visorVisible: wearing, alive and looking through your own eyes", function()
		expect.truthy(Hud.visorVisible(10, true, Enum.CameraType.Custom))
		expect.falsy(Hud.visorVisible(nil, true, Enum.CameraType.Custom)) -- no suit
		expect.falsy(Hud.visorVisible(10, false, Enum.CameraType.Custom)) -- dead (spectating)
		expect.falsy(Hud.visorVisible(10, true, Enum.CameraType.Scriptable)) -- CCTV, cut scenes
	end)

	t.test("suitOnText tells how to take the suit off", function()
		local text = Hud.suitOnText()
		expect.truthy(text:find("Hazmat suit on", 1, true))
		expect.truthy(text:find("G", 1, true))
	end)

	-- the task panel folded to one line (T / a tap)

	t.test("taskSummary: the day and how many mandatory tasks are done", function()
		expect.equal(Hud.taskSummary(3, TASKS), "Cycle 3   Tasks 1/2")
		expect.equal(Hud.taskSummary(1, {}), "Cycle 1   Tasks 0/0")
		expect.equal(Hud.taskSummary(nil, TASKS), "Cycle ?   Tasks 1/2")
		expect.equal(Hud.taskSummary(0 / 0, nil :: any), "Cycle ?   Tasks 0/0")
		-- optional tasks do not count
		local optionalOnly = { { Title = "Inspect all cameras", Mandatory = false, Done = true } }
		expect.equal(Hud.taskSummary(2, optionalOnly), "Cycle 2   Tasks 0/0")
	end)

	t.test("toggleHint: the key, then Hide while open and Show while folded", function()
		expect.equal(Hud.toggleHint(false, Enum.KeyCode.T), "[T] Hide")
		expect.equal(Hud.toggleHint(true, Enum.KeyCode.T), "[T] Show")
		expect.equal(Hud.toggleHint(true, Enum.KeyCode.J), "[J] Show")
	end)

	t.test("tasksCollapsed: a key press flips it, a new day opens the panel", function()
		expect.equal(Hud.tasksCollapsed(false, "Toggle"), true)
		expect.equal(Hud.tasksCollapsed(true, "Toggle"), false)
		expect.equal(Hud.tasksCollapsed(true, "NewDay"), false)
		expect.equal(Hud.tasksCollapsed(false, "NewDay"), false)
		expect.equal(Hud.tasksCollapsed(true, "Other" :: any), true) -- anything else: unchanged
	end)

	-- phones (user, 2026-12-08): the task panel starts folded so it leaves room for the minimap
	-- under it; the first day seen on joining keeps it folded, a later new day opens it

	t.test("isPhone: a touch screen without a keyboard", function()
		expect.truthy(Hud.isPhone(true, false))
		expect.falsy(Hud.isPhone(true, true)) -- a touch laptop
		expect.falsy(Hud.isPhone(false, true))
		expect.falsy(Hud.isPhone(false, false)) -- a console
		expect.falsy(Hud.isPhone(nil :: any, nil :: any))
	end)

	t.test("startsCollapsed: folded at first on a phone, open on a computer", function()
		expect.truthy(Hud.startsCollapsed(true))
		expect.falsy(Hud.startsCollapsed(false))
	end)

	t.test("tasksCollapsed: joining (the first day seen) keeps the panel as it is", function()
		expect.equal(Hud.tasksCollapsed(true, "Join"), true)
		expect.equal(Hud.tasksCollapsed(false, "Join"), false)
	end)

	t.test("toggleHint on a phone: no key, just Show / Hide (a tap on the panel)", function()
		expect.equal(Hud.toggleHint(true, Enum.KeyCode.T, true), "Show")
		expect.equal(Hud.toggleHint(false, Enum.KeyCode.T, true), "Hide")
		expect.equal(Hud.toggleHint(true, Enum.KeyCode.T, false), "[T] Show")
	end)

	t.test("foldedWidth: the summary, a gap and the hint inside the padding, never wider than open", function()
		expect.equal(Hud.foldedWidth(150, 40, 10, 48, 400), 248)
		expect.equal(Hud.foldedWidth(150.2, 40, 10, 48, 400), 249) -- whole pixels, rounded up: no cut letters
		expect.equal(Hud.foldedWidth(500, 40, 10, 48, 400), 400) -- a very long line: the open width
		expect.equal(Hud.foldedWidth(150, 0, 10, 48, 400), 198) -- no hint: no gap either
		expect.equal(Hud.foldedWidth(0 / 0, 40, 10, 48, 400), 400) -- broken input: the open width
		expect.equal(Hud.foldedWidth(nil :: any, 40, 10, 48, 400), 400)
	end)

	-- scale: the HUD shrinks on short (phone) screens, never grows past its design size

	t.test("scale: 1 on a big screen, smaller on a short one, never below MinScale", function()
		expect.equal(Hud.scale(1080, cfg), 1)
		expect.equal(Hud.scale(cfg.DesignHeight, cfg), 1)
		expect.near(Hud.scale(cfg.DesignHeight * 0.8, cfg), 0.8)
		expect.equal(Hud.scale(100, cfg), cfg.MinScale)
		expect.equal(Hud.scale(nil, cfg), 1)
	end)
end
