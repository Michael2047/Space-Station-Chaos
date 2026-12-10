-- Tests for ReplicatedStorage.Shared.DayCycle: the day timer, bedtime and ending the day.
return function(t)
	local DayCycle = require(game:GetService("ReplicatedStorage").Shared.DayCycle)
	local expect = t.expect

	local alice = { Name = "Alice" }
	local bob = { Name = "Bob" }
	local carol = { Name = "Carol" }

	-- encodeTasks / decodeTasks: the day's tasks go to clients as one text attribute

	local TASKS = {
		{ Id = "ProduceEnergy", Title = "Produce the energy quota", Mandatory = true, Done = false },
		{ Id = "CheckReactor", Title = "Check the reactor", Mandatory = true, Done = true, DoneBy = "Ivan" },
		{ Id = "InspectCameras", Title = "Inspect all cameras", Mandatory = false, Done = false },
	}

	t.test("encodeTasks and decodeTasks keep title, kind, done and progress, not who did it", function()
		local list = DayCycle.decodeTasks(DayCycle.encodeTasks(TASKS, { ProduceEnergy = "12.3 / 35.0 GJ" }))
		expect.equal(#list, 3)
		expect.equal(list[1].Title, "Produce the energy quota")
		expect.equal(list[1].Mandatory, true)
		expect.equal(list[1].Done, false)
		expect.equal(list[1].Progress, "12.3 / 35.0 GJ")
		expect.equal(list[2].Done, true)
		expect.equal(list[2].DoneBy, nil)
		expect.equal(list[3].Mandatory, false)
		expect.equal(list[3].Progress, nil)
	end)

	-- the minimap puts a marker where each task is done, by its Id
	t.test("encodeTasks and decodeTasks keep the task Id", function()
		local list = DayCycle.decodeTasks(DayCycle.encodeTasks(TASKS, nil))
		expect.equal(list[1].Id, "ProduceEnergy")
		expect.equal(list[3].Id, "InspectCameras")
		local broken = DayCycle.decodeTasks('[{"Title":"Fix it","Id":5}]')
		expect.equal(broken[1].Id, nil)
	end)

	t.test("encodeTasks without progress works", function()
		local list = DayCycle.decodeTasks(DayCycle.encodeTasks(TASKS, nil))
		expect.equal(#list, 3)
		expect.equal(list[1].Progress, nil)
	end)

	t.test("decodeTasks of nothing or broken text is an empty list", function()
		expect.equal(#DayCycle.decodeTasks(nil), 0)
		expect.equal(#DayCycle.decodeTasks("not json {"), 0)
		expect.equal(#DayCycle.decodeTasks(5), 0)
		expect.equal(#DayCycle.decodeTasks('{"a":1}'), 0) -- not a list
	end)

	t.test("decodeTasks skips entries without a title", function()
		local list = DayCycle.decodeTasks('[{"Title":"Fix it","Mandatory":true},{"Mandatory":true},5]')
		expect.equal(#list, 1)
		expect.equal(list[1].Title, "Fix it")
	end)

	-- daysSurvived / calendarText: the calendar in the living quarters counts finished days

	t.test("daysSurvived is 0 on day 1 and grows every morning", function()
		expect.equal(DayCycle.daysSurvived(1), 0)
		expect.equal(DayCycle.daysSurvived(2), 1)
		expect.equal(DayCycle.daysSurvived(10), 9)
	end)

	t.test("daysSurvived of a broken day is 0", function()
		expect.equal(DayCycle.daysSurvived(0), 0)
		expect.equal(DayCycle.daysSurvived(nil), 0)
		expect.equal(DayCycle.daysSurvived(0 / 0), 0)
		expect.equal(DayCycle.daysSurvived(2.7), 1)
	end)

	t.test("calendarText shows the title above the number", function()
		expect.equal(DayCycle.calendarText(1), "CYCLES SURVIVED\n0")
		expect.equal(DayCycle.calendarText(4), "CYCLES SURVIVED\n3")
	end)

	-- phase: the day runs until DayEndsAt, then bedtime until BedtimeEndsAt.

	t.test("phase is Work before the day timer runs out", function()
		expect.equal(DayCycle.phase(100, 420, 450), "Work")
		expect.equal(DayCycle.phase(419.9, 420, 450), "Work")
	end)

	t.test("phase is Bedtime from 0:00 until bedtime ends", function()
		expect.equal(DayCycle.phase(420, 420, 450), "Bedtime")
		expect.equal(DayCycle.phase(449.9, 420, 450), "Bedtime")
	end)

	t.test("phase is Over after bedtime", function()
		expect.equal(DayCycle.phase(450, 420, 450), "Over")
	end)

	-- canLieDown: beds open only at bedtime.

	t.test("canLieDown is Ok on a free bed at bedtime", function()
		expect.equal(DayCycle.canLieDown(true, nil, alice, false), "Ok")
	end)

	t.test("canLieDown is TooEarly before the day timer runs out", function()
		expect.equal(DayCycle.canLieDown(false, nil, alice, false), "TooEarly")
	end)

	t.test("canLieDown is Occupied when someone else is in the bed", function()
		expect.equal(DayCycle.canLieDown(true, bob, alice, false), "Occupied")
	end)

	-- Pressing your own bed again means getting up.
	t.test("canLieDown is GetUp for the player already in this bed", function()
		expect.equal(DayCycle.canLieDown(true, alice, alice, true), "GetUp")
	end)

	-- One player, one bed.
	t.test("canLieDown is AlreadyInBed when the player lies in another bed", function()
		expect.equal(DayCycle.canLieDown(true, nil, alice, true), "AlreadyInBed")
	end)

	-- Nobody can lie down while the day is switching.
	t.test("canLieDown is Busy during the day change", function()
		expect.equal(DayCycle.canLieDown(true, nil, alice, false, true), "Busy")
	end)

	-- shouldEndDay: at bedtime, when everyone alive sleeps or bedtime runs out.

	t.test("shouldEndDay when every living player sleeps", function()
		expect.truthy(DayCycle.shouldEndDay(2, 2, 425, 450))
	end)

	t.test("shouldEndDay waits while someone is awake and bedtime is left", function()
		expect.falsy(DayCycle.shouldEndDay(1, 2, 449, 450))
	end)

	t.test("shouldEndDay when bedtime runs out, even if nobody sleeps", function()
		expect.truthy(DayCycle.shouldEndDay(0, 3, 450, 450))
		expect.truthy(DayCycle.shouldEndDay(1, 3, 460, 450))
	end)

	-- Everyone dead: wait for the bedtime timer, do not end the day at once.
	t.test("shouldEndDay waits for the timer when nobody is alive", function()
		expect.falsy(DayCycle.shouldEndDay(0, 0, 430, 450))
		expect.truthy(DayCycle.shouldEndDay(0, 0, 450, 450))
	end)

	-- tiredPlayers: living players who were not in a bed when the day ended.

	t.test("tiredPlayers lists the awake living players", function()
		local tired = DayCycle.tiredPlayers({ alice, bob, carol }, { [bob] = true })
		expect.deepEqual(tired, { alice, carol })
	end)

	t.test("tiredPlayers is empty when everyone slept", function()
		expect.equal(#DayCycle.tiredPlayers({ alice }, { [alice] = true }), 0)
		expect.equal(#DayCycle.tiredPlayers({}, {}), 0)
	end)

	-- formatClock: M:SS, rounded up so 0:00 means the time is really over.

	t.test("formatClock shows minutes and seconds", function()
		expect.equal(DayCycle.formatClock(420), "7:00")
		expect.equal(DayCycle.formatClock(65), "1:05")
		expect.equal(DayCycle.formatClock(0.2), "0:01")
		expect.equal(DayCycle.formatClock(0), "0:00")
	end)

	t.test("formatClock never shows negative time", function()
		expect.equal(DayCycle.formatClock(-5), "0:00")
	end)

	t.test("formatClock tolerates broken input", function()
		expect.equal(DayCycle.formatClock(nil), "--:--")
		expect.equal(DayCycle.formatClock(0 / 0), "--:--")
	end)

	-- timerText: the timer in the top center of the screen.

	t.test("timerText counts down the day", function()
		expect.equal(DayCycle.timerText(100, 420, 450), "5:20")
	end)

	t.test("timerText shows bedtime and its countdown", function()
		expect.equal(DayCycle.timerText(425, 420, 450), "BEDTIME! Go to bed  0:25")
	end)

	t.test("timerText after bedtime shows 0:00", function()
		expect.equal(DayCycle.timerText(455, 420, 450), "BEDTIME! Go to bed  0:00")
	end)

	-- training (user, 2026-12-07): the timer shows but stands still (DayState.DayFrozenSeconds)
	t.test("timerText of a frozen day shows the frozen time", function()
		expect.equal(DayCycle.timerText(100, nil, nil, 420), "7:00")
		expect.equal(DayCycle.timerText(100, 420, 450, 60), "5:20") -- a running day wins
		expect.equal(DayCycle.timerText(100, nil, nil, "x"), "")
	end)

	-- Attributes may not have arrived yet on the client (or the day is changing).
	t.test("timerText is empty without times", function()
		expect.equal(DayCycle.timerText(100, nil, nil), "")
		expect.equal(DayCycle.timerText(100, 420, nil), "")
	end)

	-- tiredText: shown under the timer while the player is Tired.

	t.test("tiredText shows the time left", function()
		expect.equal(DayCycle.tiredText(100, 142), "TIRED: no sprint  0:42")
	end)

	t.test("tiredText is empty when not tired", function()
		expect.equal(DayCycle.tiredText(100, nil), "")
		expect.equal(DayCycle.tiredText(100, 100), "")
		expect.equal(DayCycle.tiredText(100, 50), "")
		expect.equal(DayCycle.tiredText(100, "x"), "")
	end)

	-- The plain text between days became the animated screen (Shared.DaySummary, 2026-12-02).
	t.test("summaryText is gone (replaced by DaySummary)", function()
		expect.equal((DayCycle :: any).summaryText, nil)
	end)
end
