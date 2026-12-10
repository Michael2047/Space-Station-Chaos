-- Tests for ReplicatedStorage.Shared.PlayerData: what is saved for a player between visits
-- (user's choice, 2026-11-28): saved Robux revives and personal stats (best days survived, rounds
-- played, meltdowns, shifts won (2026-11-29)). Power Money and upgrades are NOT saved (they belong to one shift).
-- Also the session lock (one server writes a player's data at a time) and granted purchase ids.
return function(t)
	local PlayerData = require(game:GetService("ReplicatedStorage").Shared.PlayerData)
	local expect = t.expect

	-- a new profile

	t.test("a new profile starts empty", function()
		local p = PlayerData.newProfile()
		expect.equal(p.Version, PlayerData.VERSION)
		expect.equal(p.ReviveCredits, 0)
		expect.equal(p.BestDays, 0)
		expect.equal(p.RoundsPlayed, 0)
		expect.equal(p.Meltdowns, 0)
		expect.equal(p.ShiftsWon, 0)
		expect.equal(p.MvpDays, 0)
		expect.equal(p.TutorialDone, false)
		expect.equal(#p.Purchases, 0)
		expect.equal(p.Lock, nil)
	end)

	t.test("keyFor uses the user id", function()
		expect.equal(PlayerData.keyFor(123), "Player_123")
	end)

	-- sanitize: whatever comes out of the DataStore becomes a valid profile

	t.test("sanitize of nil (a first visit) is a new profile", function()
		expect.deepEqual(PlayerData.sanitize(nil), PlayerData.newProfile())
	end)

	t.test("sanitize keeps good values", function()
		local p = PlayerData.sanitize({
			Version = 1,
			ReviveCredits = 2,
			BestDays = 7,
			RoundsPlayed = 5,
			Meltdowns = 3,
			ShiftsWon = 1,
			MvpDays = 4,
			TutorialDone = true,
			Purchases = { "a", "b" },
			Lock = { Session = "s1", At = 100 },
		})
		expect.equal(p.ReviveCredits, 2)
		expect.equal(p.BestDays, 7)
		expect.equal(p.RoundsPlayed, 5)
		expect.equal(p.Meltdowns, 3)
		expect.equal(p.ShiftsWon, 1)
		expect.equal(p.MvpDays, 4)
		expect.equal(p.TutorialDone, true)
		expect.deepEqual(p.Purchases, { "a", "b" })
		expect.equal(p.Lock.Session, "s1")
		expect.equal(p.Lock.At, 100)
	end)

	t.test("sanitize fixes broken numbers (wrong type, negative, NaN, fractions, inf)", function()
		local p = PlayerData.sanitize({
			ReviveCredits = "lots",
			BestDays = -4,
			RoundsPlayed = 0 / 0,
			Meltdowns = 2.7,
			ShiftsWon = -1,
		})
		expect.equal(p.ReviveCredits, 0)
		expect.equal(p.BestDays, 0)
		expect.equal(p.RoundsPlayed, 0)
		expect.equal(p.Meltdowns, 2)
		expect.equal(p.ShiftsWon, 0)
		expect.equal(PlayerData.sanitize({ BestDays = math.huge }).BestDays, 0)
	end)

	t.test("sanitize of a non-table is a new profile", function()
		expect.deepEqual(PlayerData.sanitize("junk"), PlayerData.newProfile())
		expect.deepEqual(PlayerData.sanitize(42), PlayerData.newProfile())
	end)

	t.test("sanitize drops bad purchase ids and a broken lock", function()
		local p = PlayerData.sanitize({ Purchases = { "ok", 5, "", false }, Lock = { Session = 1 } })
		expect.deepEqual(p.Purchases, { "ok" })
		expect.equal(p.Lock, nil)
		expect.deepEqual(PlayerData.sanitize({ Purchases = "x" }).Purchases, {})
	end)

	t.test("sanitize does not share tables with the input", function()
		local raw = { Purchases = { "a" } }
		local p = PlayerData.sanitize(raw)
		table.insert(p.Purchases, "b")
		expect.equal(#raw.Purchases, 1)
	end)

	-- stats

	t.test("recordDay keeps the best days survived (day 1 = 0 days)", function()
		local p = PlayerData.newProfile()
		PlayerData.recordDay(p, 1)
		expect.equal(p.BestDays, 0)
		PlayerData.recordDay(p, 4)
		expect.equal(p.BestDays, 3)
		PlayerData.recordDay(p, 2) -- a later, shorter round does not lower the record
		expect.equal(p.BestDays, 3)
	end)

	t.test("recordDay ignores broken input", function()
		local p = PlayerData.newProfile()
		PlayerData.recordDay(p, nil)
		PlayerData.recordDay(p, 0 / 0)
		PlayerData.recordDay(p, math.huge)
		expect.equal(p.BestDays, 0)
	end)

	-- recordRound gets the days survived (Shift.daysSurvived: a won shift counts its last day)
	t.test("recordRound: a meltdown counts a round and a meltdown", function()
		local p = PlayerData.newProfile()
		PlayerData.recordRound(p, 5, "Meltdown")
		expect.equal(p.RoundsPlayed, 1)
		expect.equal(p.Meltdowns, 1)
		expect.equal(p.ShiftsWon, 0)
		expect.equal(p.BestDays, 5)
	end)

	t.test("recordRound: everyone dead counts a round but not a meltdown", function()
		local p = PlayerData.newProfile()
		PlayerData.recordRound(p, 1, "AllDead")
		expect.equal(p.RoundsPlayed, 1)
		expect.equal(p.Meltdowns, 0)
		expect.equal(p.BestDays, 1)
	end)

	-- the shift has no goal day any more (2026-12-07): ShiftsWon stays in old saves, never grows
	t.test("recordRound: bankruptcy counts a round and its days, no win, no meltdown", function()
		local p = PlayerData.newProfile()
		PlayerData.recordRound(p, 9, "Bankrupt")
		expect.equal(p.RoundsPlayed, 1)
		expect.equal(p.ShiftsWon, 0)
		expect.equal(p.Meltdowns, 0)
		expect.equal(p.BestDays, 9)
	end)

	t.test("recordRound keeps a better old record", function()
		local p = PlayerData.newProfile()
		p.BestDays = 6
		PlayerData.recordRound(p, 2, "Meltdown")
		expect.equal(p.BestDays, 6)
	end)

	-- the record in km (user, 2026-12-10): the farthest a mission got from Earth (Shared.Flight)
	t.test("BestDistance: a new profile has 0 km, old saves without it too", function()
		expect.equal(PlayerData.newProfile().BestDistance, 0)
		expect.equal(PlayerData.sanitize({ BestDays = 4 }).BestDistance, 0)
		expect.equal(PlayerData.sanitize({ BestDistance = 482000.7 }).BestDistance, 482000) -- whole km
		expect.equal(PlayerData.sanitize({ BestDistance = -5 }).BestDistance, 0)
		expect.equal(PlayerData.sanitize({ BestDistance = "far" }).BestDistance, 0)
	end)

	t.test("recordDistance keeps the farthest whole km", function()
		local p = PlayerData.newProfile()
		PlayerData.recordDistance(p, 350000.9)
		expect.equal(p.BestDistance, 350000)
		PlayerData.recordDistance(p, 1000) -- a later, shorter flight does not lower the record
		expect.equal(p.BestDistance, 350000)
		PlayerData.recordDistance(p, nil)
		PlayerData.recordDistance(p, 0 / 0)
		PlayerData.recordDistance(p, math.huge)
		expect.equal(p.BestDistance, 350000)
	end)

	t.test("recordRound also records the mission's distance", function()
		local p = PlayerData.newProfile()
		PlayerData.recordRound(p, 2, "OutOfFuel", 720000)
		expect.equal(p.BestDistance, 720000)
		expect.equal(p.RoundsPlayed, 1)
		expect.equal(p.Meltdowns, 0)
		PlayerData.recordRound(p, 1, "Meltdown", 10)
		expect.equal(p.BestDistance, 720000)
		PlayerData.recordRound(p, 1, "Meltdown", nil) -- no distance: the record stays
		expect.equal(p.BestDistance, 720000)
	end)

	t.test("toSave keeps BestDistance", function()
		local p = PlayerData.newProfile()
		p.BestDistance = 99000
		expect.equal(PlayerData.toSave(p).BestDistance, 99000)
	end)

	-- a new record: more days than the best before this round (and at least 1)
	t.test("isNewRecord", function()
		expect.truthy(PlayerData.isNewRecord(3, 4))
		expect.falsy(PlayerData.isNewRecord(4, 4))
		expect.falsy(PlayerData.isNewRecord(5, 4))
		expect.falsy(PlayerData.isNewRecord(0, 0))
		expect.truthy(PlayerData.isNewRecord(0, 1))
		expect.falsy(PlayerData.isNewRecord(nil, nil))
	end)

	t.test("isNewRecord works for km too (whole km)", function()
		expect.truthy(PlayerData.isNewRecord(350000, 350001.5))
		expect.falsy(PlayerData.isNewRecord(350000, 350000.9))
		expect.falsy(PlayerData.isNewRecord(0, 0.5))
	end)

	-- MVP of the day (2026-11-29): how many days the player was the MVP
	t.test("addMvpDay counts one more MVP day", function()
		local p = PlayerData.newProfile()
		PlayerData.addMvpDay(p)
		PlayerData.addMvpDay(p)
		expect.equal(p.MvpDays, 2)
		expect.equal(PlayerData.sanitize({ MvpDays = -3 }).MvpDays, 0)
	end)

	-- the first-time tutorial is shown once (2026-11-29)
	t.test("TutorialDone: only true counts", function()
		expect.equal(PlayerData.sanitize({ TutorialDone = "yes" }).TutorialDone, false)
		local p = PlayerData.newProfile()
		PlayerData.setTutorialDone(p)
		expect.equal(p.TutorialDone, true)
		expect.equal(PlayerData.toSave(p).TutorialDone, true)
	end)

	-- revive credits

	t.test("setCredits stores a whole number, never below 0", function()
		local p = PlayerData.newProfile()
		PlayerData.setCredits(p, 3)
		expect.equal(p.ReviveCredits, 3)
		PlayerData.setCredits(p, -1)
		expect.equal(p.ReviveCredits, 0)
		PlayerData.setCredits(p, 0 / 0)
		expect.equal(p.ReviveCredits, 0)
	end)

	-- granted purchases: a Robux revive saved as a credit is never granted twice

	t.test("addPurchase remembers a purchase id", function()
		local p = PlayerData.newProfile()
		expect.falsy(PlayerData.hasPurchase(p, "x"))
		PlayerData.addPurchase(p, "x", 10)
		expect.truthy(PlayerData.hasPurchase(p, "x"))
	end)

	t.test("addPurchase keeps only the newest ids", function()
		local p = PlayerData.newProfile()
		for i = 1, 5 do
			PlayerData.addPurchase(p, "id" .. i, 3)
		end
		expect.deepEqual(p.Purchases, { "id3", "id4", "id5" })
	end)

	t.test("addPurchase of the same id twice keeps one", function()
		local p = PlayerData.newProfile()
		PlayerData.addPurchase(p, "x", 10)
		PlayerData.addPurchase(p, "x", 10)
		expect.equal(#p.Purchases, 1)
	end)

	-- session lock: while a server has the player, another server must not overwrite their data

	t.test("claim takes a free profile", function()
		local p = PlayerData.newProfile()
		expect.truthy(PlayerData.claim(p, "s1", 100, 150))
		expect.equal(p.Lock.Session, "s1")
		expect.equal(p.Lock.At, 100)
	end)

	t.test("claim refuses a fresh lock of another server", function()
		local p = PlayerData.newProfile()
		PlayerData.claim(p, "s1", 100, 150)
		expect.falsy(PlayerData.claim(p, "s2", 200, 150))
		expect.equal(p.Lock.Session, "s1")
	end)

	t.test("claim takes over a stale lock (that server crashed)", function()
		local p = PlayerData.newProfile()
		PlayerData.claim(p, "s1", 100, 150)
		expect.truthy(PlayerData.claim(p, "s2", 251, 150))
		expect.equal(p.Lock.Session, "s2")
	end)

	t.test("claim by the same server refreshes the lock time", function()
		local p = PlayerData.newProfile()
		PlayerData.claim(p, "s1", 100, 150)
		expect.truthy(PlayerData.claim(p, "s1", 140, 150))
		expect.equal(p.Lock.At, 140)
	end)

	t.test("claim with force takes even a fresh lock", function()
		local p = PlayerData.newProfile()
		PlayerData.claim(p, "s1", 100, 150)
		expect.truthy(PlayerData.claim(p, "s2", 110, 150, true))
		expect.equal(p.Lock.Session, "s2")
	end)

	t.test("ownsLock and release", function()
		local p = PlayerData.newProfile()
		expect.falsy(PlayerData.ownsLock(p, "s1"))
		PlayerData.claim(p, "s1", 100, 150)
		expect.truthy(PlayerData.ownsLock(p, "s1"))
		expect.falsy(PlayerData.ownsLock(p, "s2"))
		PlayerData.release(p, "s2") -- another server cannot release it
		expect.truthy(PlayerData.ownsLock(p, "s1"))
		PlayerData.release(p, "s1")
		expect.equal(p.Lock, nil)
	end)

	-- what a save writes: the stored profile with this server's fields on top

	t.test("toSave copies the fields this server owns", function()
		local mine = PlayerData.newProfile()
		mine.ReviveCredits = 2
		mine.BestDays = 9
		mine.RoundsPlayed = 4
		mine.Meltdowns = 1
		mine.ShiftsWon = 3
		PlayerData.addPurchase(mine, "p1", 10)
		local saved = PlayerData.toSave(mine)
		expect.equal(saved.ReviveCredits, 2)
		expect.equal(saved.BestDays, 9)
		expect.equal(saved.RoundsPlayed, 4)
		expect.equal(saved.Meltdowns, 1)
		expect.equal(saved.ShiftsWon, 3)
		expect.deepEqual(saved.Purchases, { "p1" })
		table.insert(saved.Purchases, "p2") -- a copy: changing it does not touch the live profile
		expect.equal(#mine.Purchases, 1)
	end)

	-- Gems: the lobby currency, 1 per day survived in a finished game (user, 2026-12-09)

	t.test("a new profile has no gems; sanitize keeps gems and cleans junk", function()
		expect.equal(PlayerData.newProfile().Gems, 0)
		expect.equal(PlayerData.sanitize({ Gems = 12 }).Gems, 12)
		expect.equal(PlayerData.sanitize({ Gems = -3 }).Gems, 0)
		expect.equal(PlayerData.sanitize({ Gems = 2.7 }).Gems, 2)
		expect.equal(PlayerData.sanitize({ Gems = "lots" }).Gems, 0)
		expect.equal(PlayerData.sanitize({ Gems = 0 / 0 }).Gems, 0)
		expect.equal(PlayerData.sanitize({ Gems = math.huge }).Gems, 0)
		expect.equal(PlayerData.toSave(PlayerData.sanitize({ Gems = 5 })).Gems, 5)
	end)

	t.test("gemsForRound: PerDay gems for each day survived, nothing for 0 days or junk", function()
		local cfg = { PerDay = 1 }
		expect.equal(PlayerData.gemsForRound(5, cfg), 5)
		expect.equal(PlayerData.gemsForRound(1, cfg), 1)
		expect.equal(PlayerData.gemsForRound(0, cfg), 0)
		expect.equal(PlayerData.gemsForRound(-2, cfg), 0)
		expect.equal(PlayerData.gemsForRound(nil, cfg), 0)
		expect.equal(PlayerData.gemsForRound(3, { PerDay = 2 }), 6)
	end)

	t.test("addGems adds a whole, positive number of gems", function()
		local p = PlayerData.newProfile()
		PlayerData.addGems(p, 3)
		PlayerData.addGems(p, 2)
		expect.equal(p.Gems, 5)
		PlayerData.addGems(p, -4) -- never takes gems away
		PlayerData.addGems(p, 0 / 0)
		expect.equal(p.Gems, 5)
	end)
end
