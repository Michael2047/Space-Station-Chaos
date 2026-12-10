-- Tests for ReplicatedStorage.Shared.Shift: the end of a shift and its end screen.
-- User's choice, 2026-12-07: no goal day any more, the shift goes on until it is lost; the score is
-- the days survived. Lost by a meltdown, everyone dead (no revive) or bankruptcy (the evening's fines
-- bigger than the team's money and nobody paid the debt off in time). The end screen: GAME OVER,
-- what happened, the days survived, TOTAL and the personal record (no line per day), then
-- PLAY AGAIN / EXIT TO LOBBY. A new shift starts when everyone still here pressed PLAY AGAIN; after
-- Config.Shift.DecisionSeconds (60 s) without that, everyone goes to the lobby.
-- Space Station Chaos (user, 2026-12-10): the score is the distance from Earth (Shared.Flight):
-- TOTAL DISTANCE instead of the days survived, the record in km, and a new way to lose: OutOfFuel.
return function(t)
	local Shift = require(game:GetService("ReplicatedStorage").Shared.Shift)
	local expect = t.expect

	-- days survived (the score)

	t.test("there is no goal day any more", function()
		expect.equal(Shift.isWon, nil)
	end)

	t.test("daysSurvived: a meltdown or everyone dead does not count the day it happened on", function()
		expect.equal(Shift.daysSurvived(4, "Meltdown"), 3)
		expect.equal(Shift.daysSurvived(1, "AllDead"), 0)
		expect.equal(Shift.daysSurvived(nil, "Meltdown"), 0)
		expect.equal(Shift.daysSurvived(0 / 0, "AllDead"), 0)
	end)

	-- bankruptcy comes in the evening, after the day was lived through
	t.test("daysSurvived: bankruptcy counts the day it happened on", function()
		expect.equal(Shift.daysSurvived(4, "Bankrupt"), 4)
		expect.equal(Shift.daysSurvived(1, "Bankrupt"), 1)
		expect.equal(Shift.daysSurvived(-2, "Bankrupt"), 0)
	end)

	-- one entry per day (DayServer keeps them for the end screen)

	t.test("dayEntry takes the day summary", function()
		local e = Shift.dayEntry(2, {
			Energy = 40100,
			Quota = 38000,
			Earned = 2005,
			Fine = 0,
			MandatoryDone = 2,
			MandatoryTotal = 2,
			OptionalDone = 2,
			OptionalTotal = 3,
		}, false)
		expect.equal(e.Day, 2)
		expect.equal(e.Energy, 40100)
		expect.equal(e.Quota, 38000)
		expect.equal(e.Earned, 2005)
		expect.equal(e.Fine, 0)
		expect.equal(e.MandatoryDone, 2)
		expect.equal(e.OptionalTotal, 3)
		expect.falsy(e.Unfinished)
	end)

	t.test("dayEntry cleans broken values to 0", function()
		local e = Shift.dayEntry(1, { Energy = 0 / 0, Earned = "x", Fine = -5 }, true)
		expect.equal(e.Energy, 0)
		expect.equal(e.Earned, 0)
		expect.equal(e.Fine, 0)
		expect.equal(e.MandatoryTotal, 0)
		expect.truthy(e.Unfinished)
		expect.equal(Shift.dayEntry(1, nil, false).Energy, 0)
	end)

	-- the unfinished last day counts its energy, not its money (it is never paid)
	t.test("totals add every day; the unfinished day adds only energy", function()
		local days = {
			Shift.dayEntry(1, { Energy = 36200, Earned = 1810, Fine = 0 }, false),
			Shift.dayEntry(2, { Energy = 30500, Earned = 1525, Fine = 300 }, false),
			Shift.dayEntry(3, { Energy = 12000, Earned = 600, Fine = 0 }, true),
		}
		local tot = Shift.totals(days)
		expect.equal(tot.Energy, 78700)
		expect.equal(tot.Earned, 3335)
		expect.equal(tot.Fines, 300)
	end)

	t.test("totals of junk is all 0", function()
		local tot = Shift.totals(nil)
		expect.equal(tot.Energy, 0)
		expect.equal(tot.Earned, 0)
		expect.equal(tot.Fines, 0)
		expect.equal(Shift.totals({ "x", 5 }).Energy, 0)
	end)

	-- lines (a monospaced font lines up the columns)

	-- the money of the whole mission (the energy is the TOTAL DISTANCE line now: no GJ for players)
	t.test("totalLine: the money earned, with and without fines", function()
		expect.equal(Shift.totalLine({ Energy = 118800, Earned = 5340, Fines = 300 }), "EARNED  +5,340   fines -300")
		expect.equal(Shift.totalLine({ Energy = 118800, Earned = 5340, Fines = 0 }), "EARNED  +5,340")
	end)

	t.test("distanceLine: TOTAL DISTANCE in km", function()
		expect.equal(Shift.distanceLine(482000), "TOTAL DISTANCE: 482,000 km")
		expect.equal(Shift.distanceLine(12345678), "TOTAL DISTANCE: 12.34M km")
		expect.equal(Shift.distanceLine(nil), "TOTAL DISTANCE: 0 km")
	end)

	-- title and subtitle

	t.test("there are no per-day lines any more", function()
		expect.equal(Shift.dayLine, nil)
	end)

	t.test("headline of a lost shift says what happened and on which day", function()
		local title, subtitle = Shift.headline("Meltdown", 4)
		expect.equal(title, "GAME OVER")
		expect.equal(subtitle, "Engine exploded on cycle 4")
		local _, dead = Shift.headline("AllDead", 2)
		expect.equal(dead, "Everyone died on cycle 2")
		local brokeTitle, broke = Shift.headline("Bankrupt", 5)
		expect.equal(brokeTitle, "SHIP BANKRUPT")
		expect.equal(broke, "Recalled on cycle 5: the debt was not paid")
	end)

	t.test("headline of a mission out of fuel", function()
		local title, subtitle = Shift.headline("OutOfFuel", 3)
		expect.equal(title, "GAME OVER")
		expect.equal(subtitle, "Out of fuel on cycle 3")
	end)

	t.test("daysSurvived: out of fuel does not count the day it happened on", function()
		expect.equal(Shift.daysSurvived(3, "OutOfFuel"), 2)
	end)

	t.test("headline of junk", function()
		local title, subtitle = Shift.headline(nil, nil)
		expect.equal(title, "GAME OVER")
		expect.equal(subtitle, "")
	end)

	-- the whole screen

	local function lostResult(overrides: { [string]: any }?)
		local r: { [string]: any } = {
			Reason = "Meltdown",
			Day = 2,
			Distance = 482000,
			Days = {
				Shift.dayEntry(1, {
					Energy = 36200,
					Quota = 35000,
					Earned = 1810,
					MandatoryDone = 2,
					MandatoryTotal = 2,
					OptionalDone = 1,
					OptionalTotal = 3,
				}, false),
				Shift.dayEntry(2, { Energy = 12000, Quota = 38000 }, true),
			},
		}
		for k, v in overrides or {} do
			r[k] = v
		end
		return r
	end

	t.test("summaryLines: TOTAL DISTANCE, a gap, the money and the record (no line per day)", function()
		local s = Shift.summaryLines(lostResult({ Best = 1250000, NewRecord = false }))
		expect.equal(s.Title, "GAME OVER")
		expect.equal(s.Subtitle, "Engine exploded on cycle 2")
		expect.deepEqual(s.Lines, {
			"TOTAL DISTANCE: 482,000 km",
			"",
			"EARNED  +1,810",
			"Your best: 1.25M km",
		})
	end)

	t.test("summaryLines: a bankrupt shift", function()
		local s = Shift.summaryLines(lostResult({ Reason = "Bankrupt", Day = 3 }))
		expect.equal(s.Title, "SHIP BANKRUPT")
		expect.equal(s.Subtitle, "Recalled on cycle 3: the debt was not paid")
		expect.equal(s.Lines[1], "TOTAL DISTANCE: 482,000 km")
		expect.equal(s.Stamp, "BANKRUPT")
	end)

	t.test("summaryLines: out of fuel", function()
		local s = Shift.summaryLines(lostResult({ Reason = "OutOfFuel", Day = 4 }))
		expect.equal(s.Title, "GAME OVER")
		expect.equal(s.Subtitle, "Out of fuel on cycle 4")
		expect.equal(s.Stamp, nil)
	end)

	-- an endless shift: the screen stays the same size however long it was
	t.test("summaryLines: 40 days still give 4 lines", function()
		local days = {}
		for d = 1, 40 do
			table.insert(days, Shift.dayEntry(d, { Energy = 1000, Earned = 10 }, false))
		end
		local s = Shift.summaryLines({ Reason = "AllDead", Day = 41, Days = days, Distance = 400000, Best = 400000, NewRecord = true })
		expect.equal(#s.Lines, 4)
		expect.equal(s.Lines[1], "TOTAL DISTANCE: 400,000 km")
		expect.equal(s.Lines[4], "NEW RECORD: 400,000 km!")
	end)

	t.test("summaryLines: only bankruptcy gets a stamp", function()
		expect.equal(Shift.summaryLines(lostResult()).Stamp, nil)
		expect.equal(Shift.summaryLines(lostResult({ Reason = "AllDead" })).Stamp, nil)
	end)

	t.test("summaryLines: NEW RECORD in km, never for 0 km", function()
		local s = Shift.summaryLines(lostResult({ Best = 482000, NewRecord = true }))
		expect.equal(s.Lines[#s.Lines], "NEW RECORD: 482,000 km!")
		local none = Shift.summaryLines(lostResult({ Best = 0, NewRecord = true }))
		expect.equal(none.Lines[#none.Lines], "Your best: 0 km")
	end)

	t.test("summaryLines without saved data has no record line", function()
		local s = Shift.summaryLines(lostResult())
		expect.equal(s.Lines[#s.Lines], "EARNED  +1,810")
	end)

	t.test("summaryLines: no GJ and no days for players any more", function()
		for _, line in Shift.summaryLines(lostResult({ Best = 5, NewRecord = false })).Lines do
			expect.equal(string.find(line, "GJ", 1, true), nil)
			expect.equal(string.find(line, "day", 1, true), nil)
		end
	end)

	t.test("summaryLines tolerates junk from the network", function()
		local s = Shift.summaryLines(nil)
		expect.equal(s.Title, "GAME OVER")
		expect.equal(#s.Lines, 0)
		local s2 = Shift.summaryLines({ Reason = "Meltdown", Day = "x", Days = "x" })
		expect.equal(s2.Title, "GAME OVER")
		expect.equal(s2.Lines[1], "TOTAL DISTANCE: 0 km")
		expect.equal(s2.Lines[3], "EARNED  +0")
	end)

	-- lines appear one by one

	t.test("visibleText shows the first lines only", function()
		local lines = { "a", "b", "c" }
		expect.equal(Shift.visibleText(lines, 0), "")
		expect.equal(Shift.visibleText(lines, 2), "a\nb")
		expect.equal(Shift.visibleText(lines, 9), "a\nb\nc")
	end)

	t.test("revealSeconds: one step per line", function()
		expect.near(Shift.revealSeconds(5, 0.8), 4)
		expect.equal(Shift.revealSeconds(0, 0.8), 0)
	end)

	-- The game-over scene plays first (GameOverScene.introSeconds): the time to choose must not
	-- shrink because of it.
	t.test("endsAt: the scene, then the lines, then the time to choose", function()
		local cfg = { RevealStepSeconds = 0.8, DecisionSeconds = 60 }
		expect.near(Shift.endsAt(100, 5, 7, cfg), 100 + 7 + 4 + 60)
		expect.near(Shift.endsAt(100, 5, 0, cfg), 100 + 4 + 60)
	end)

	-- PLAY AGAIN: a new shift when everyone still here pressed it

	t.test("allVoted only when every player here voted", function()
		local votes = { [1] = true }
		expect.truthy(Shift.allVoted(votes, { 1 }))
		expect.falsy(Shift.allVoted(votes, { 1, 2 }))
		votes[2] = true
		expect.truthy(Shift.allVoted(votes, { 1, 2 }))
	end)

	t.test("allVoted ignores votes of players who left, and is false for nobody", function()
		expect.truthy(Shift.allVoted({ [1] = true, [9] = true }, { 1 }))
		expect.falsy(Shift.allVoted({}, {}))
	end)

	t.test("countVotes counts only players here", function()
		expect.equal(Shift.countVotes({ [1] = true, [9] = true }, { 1, 2 }), 1)
	end)

	t.test("voteText", function()
		expect.equal(Shift.voteText(1, 3), "Waiting for the crew 1/3")
	end)

	-- the countdown under the buttons

	t.test("timeoutText: to the lobby, or a new shift without a lobby (Studio)", function()
		expect.equal(Shift.timeoutText(12.2, true), "Back to the lobby in 13 s")
		expect.equal(Shift.timeoutText(12.2, false), "New mission in 13 s")
		expect.equal(Shift.timeoutText(-1, true), "Back to the lobby in 0 s")
		expect.equal(Shift.timeoutText(nil, true), "")
		expect.equal(Shift.timeoutText(0 / 0, true), "")
	end)
end
