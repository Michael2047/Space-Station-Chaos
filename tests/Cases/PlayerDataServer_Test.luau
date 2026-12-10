-- Tests for ServerScriptService.Server.PlayerDataServer.newService: loading and saving a player's
-- profile through a DataStore (a fake one here): retries, the session lock, never overwriting data
-- that did not load, and a Robux revive credit that counts only once it is really saved.
return function(t)
	local PlayerDataServer = require(game:GetService("ServerScriptService").Server.PlayerDataServer)
	local PlayerData = require(game:GetService("ReplicatedStorage").Shared.PlayerData)
	local expect = t.expect

	local CFG = {
		LoadAttempts = 3,
		SaveAttempts = 3,
		RetrySeconds = 1,
		LockSeconds = 150,
		MaxPurchaseIds = 50,
	}

	-- A DataStore stand-in: UpdateAsync like Roblox (a nil result cancels the write).
	-- failNext = how many next calls throw (DataStore down).
	local function fakeStore()
		local store = { data = {}, failNext = 0, calls = 0 }
		function store:UpdateAsync(key: string, transform: (any) -> any): any
			self.calls += 1
			if self.failNext > 0 then
				self.failNext -= 1
				error("DataStore request failed")
			end
			local old = self.data[key]
			local copy = if old ~= nil then PlayerData.sanitize(old) else nil
			local new = transform(copy)
			if new == nil then
				return old
			end
			self.data[key] = new
			return new
		end
		return store
	end

	local function service(store, sessionId: string?, clock: { now: number }?)
		local c = clock or { now = 1000 }
		local waited = {}
		local s = PlayerDataServer.newService({
			store = store,
			sessionId = sessionId or "s1",
			now = function()
				return c.now
			end,
			wait = function(seconds: number)
				table.insert(waited, seconds)
				c.now += seconds
			end,
			cfg = CFG,
		})
		return s, waited, c
	end

	local KEY = PlayerData.keyFor(7)

	-- loading

	t.test("load of a new player: an empty profile, locked by this server", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		expect.truthy(p ~= nil)
		expect.equal(p.ReviveCredits, 0)
		expect.truthy(s.isLoaded(7))
		expect.equal(store.data[KEY].Lock.Session, "s1")
	end)

	t.test("load reads what was saved before", function()
		local store = fakeStore()
		store.data[KEY] = { Version = 1, ReviveCredits = 2, BestDays = 5 }
		local s = service(store)
		local p = s.load(7)
		expect.equal(p.ReviveCredits, 2)
		expect.equal(p.BestDays, 5)
	end)

	t.test("load retries when the DataStore fails", function()
		local store = fakeStore()
		store.failNext = 2
		local s, waited = service(store)
		expect.truthy(s.load(7) ~= nil)
		expect.equal(#waited, 2)
	end)

	t.test("load gives up after LoadAttempts: nil and not loaded", function()
		local store = fakeStore()
		store.failNext = 99
		local s = service(store)
		expect.equal(s.load(7), nil)
		expect.falsy(s.isLoaded(7))
		expect.equal(store.calls, CFG.LoadAttempts)
	end)

	-- Studio without "Enable Studio Access to API Services": retrying never helps
	t.test("load does not retry when DataStores are not allowed (403)", function()
		local store = fakeStore()
		function store:UpdateAsync()
			self.calls += 1
			error("403: Cannot write to DataStore from studio if API access is not enabled.")
		end
		local s, waited = service(store)
		expect.equal(s.load(7), nil)
		expect.equal(store.calls, 1)
		expect.equal(#waited, 0)
	end)

	t.test("isForbidden spots the no-access error", function()
		expect.truthy(PlayerDataServer.isForbidden("403: Cannot write to DataStore from studio"))
		expect.truthy(PlayerDataServer.isForbidden("StudioAccessToApisNotAllowed: ..."))
		expect.truthy(PlayerDataServer.isForbidden("Server.X:12: 403: Cannot write")) -- with a place in front
		expect.falsy(PlayerDataServer.isForbidden("502: API Services rejected request"))
		expect.falsy(PlayerDataServer.isForbidden("Server.X:1403: oops")) -- line 1403 is not a 403
		expect.falsy(PlayerDataServer.isForbidden(nil))
	end)

	t.test("load waits while another server holds the player, then gets them", function()
		local store = fakeStore()
		store.data[KEY] = { Lock = { Session = "old", At = 1000 } }
		local s, waited, clock = service(store, "s1", { now = 1000 })
		-- the old server saves and releases after our first try
		local original = store.UpdateAsync
		local tries = 0
		function store:UpdateAsync(key, transform)
			tries += 1
			if tries == 2 then
				self.data[KEY] = { ReviveCredits = 1 } -- released, with its last save
			end
			return original(self, key, transform)
		end
		local p = s.load(7)
		expect.truthy(p ~= nil)
		expect.equal(p.ReviveCredits, 1)
		expect.equal(#waited, 1)
		expect.equal(store.data[KEY].Lock.Session, "s1")
		expect.truthy(clock.now > 1000)
	end)

	t.test("load takes over a lock that never goes away on the last attempt", function()
		local store = fakeStore()
		store.data[KEY] = { ReviveCredits = 3, Lock = { Session = "stuck", At = 1000 } }
		local s = service(store, "s1", { now = 1000 })
		local p = s.load(7)
		expect.truthy(p ~= nil)
		expect.equal(p.ReviveCredits, 3) -- the data is kept, only the lock moves
		expect.equal(store.data[KEY].Lock.Session, "s1")
	end)

	-- saving

	t.test("save writes the profile and keeps the lock", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		p.BestDays = 4
		expect.truthy(s.save(7, false))
		expect.equal(store.data[KEY].BestDays, 4)
		expect.equal(store.data[KEY].Lock.Session, "s1")
	end)

	t.test("save with release frees the lock and forgets the player", function()
		local store = fakeStore()
		local s = service(store)
		s.load(7)
		expect.truthy(s.save(7, true))
		expect.equal(store.data[KEY].Lock, nil)
		expect.falsy(s.isLoaded(7))
	end)

	t.test("save of a player whose data did not load writes nothing", function()
		local store = fakeStore()
		store.data[KEY] = { ReviveCredits = 5 }
		store.failNext = 99
		local s = service(store)
		s.load(7)
		store.failNext = 0
		expect.falsy(s.save(7, true))
		expect.equal(store.data[KEY].ReviveCredits, 5) -- not wiped by an empty profile
	end)

	t.test("save does not overwrite data another server took over", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		store.data[KEY] = { ReviveCredits = 9, Lock = { Session = "other", At = 1000 } }
		p.ReviveCredits = 1
		expect.falsy(s.save(7, false))
		expect.equal(store.data[KEY].ReviveCredits, 9)
	end)

	t.test("save retries when the DataStore fails", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		p.Meltdowns = 2
		store.failNext = 2
		expect.truthy(s.save(7, false))
		expect.equal(store.data[KEY].Meltdowns, 2)
	end)

	t.test("save refreshes the lock time (autosave keeps the lock fresh)", function()
		local store = fakeStore()
		local s, _, clock = service(store)
		s.load(7)
		clock.now = 1100
		s.save(7, false)
		expect.equal(store.data[KEY].Lock.At, 1100)
	end)

	-- a Robux revive kept for later: counts only when it is saved

	t.test("grantCredit saves the credit and the purchase id", function()
		local store = fakeStore()
		local s = service(store)
		s.load(7)
		expect.truthy(s.grantCredit(7, "buy1", 1))
		expect.equal(store.data[KEY].ReviveCredits, 1)
		expect.truthy(PlayerData.hasPurchase(PlayerData.sanitize(store.data[KEY]), "buy1"))
		expect.truthy(s.hasPurchase(7, "buy1"))
	end)

	t.test("grantCredit that cannot be saved is undone", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		store.failNext = 99
		expect.falsy(s.grantCredit(7, "buy1", 1))
		expect.equal(p.ReviveCredits, 0)
		expect.falsy(s.hasPurchase(7, "buy1"))
	end)

	t.test("grantCredit for a player not loaded fails", function()
		local s = service(fakeStore())
		expect.falsy(s.grantCredit(7, "buy1", 1))
	end)

	-- a Robux shop purchase used at once: only its id is saved (never granted twice on another server)

	t.test("recordPurchase saves the purchase id", function()
		local store = fakeStore()
		local s = service(store)
		s.load(7)
		expect.truthy(s.recordPurchase(7, "shop1"))
		expect.truthy(PlayerData.hasPurchase(PlayerData.sanitize(store.data[KEY]), "shop1"))
		expect.truthy(s.hasPurchase(7, "shop1"))
	end)

	t.test("recordPurchase that cannot be saved: false, but the id stays in memory (this server never grants it twice)", function()
		local store = fakeStore()
		local s = service(store)
		s.load(7)
		store.failNext = 99
		expect.falsy(s.recordPurchase(7, "shop1"))
		expect.truthy(s.hasPurchase(7, "shop1"))
	end)

	t.test("recordPurchase for a player not loaded fails", function()
		local s = service(fakeStore())
		expect.falsy(s.recordPurchase(7, "shop1"))
	end)

	-- the rest of the API

	t.test("setCredits / recordDay / recordRound change the loaded profile", function()
		local s = service(fakeStore())
		local p = s.load(7)
		s.setCredits(7, 2)
		s.recordDay(7, 3)
		s.recordRound(7, 5, "Meltdown")
		expect.equal(p.ReviveCredits, 2)
		expect.equal(p.BestDays, 5)
		expect.equal(p.RoundsPlayed, 1)
		expect.equal(p.Meltdowns, 1)
	end)

	-- the summary screen shows the personal best and NEW RECORD, in km (user, 2026-12-10)
	t.test("recordDay saves the distance so far as the record during the round", function()
		local s = service(fakeStore())
		local p = s.load(7)
		s.recordDay(7, 3, 700000)
		expect.equal(p.BestDays, 2)
		expect.equal(p.BestDistance, 700000)
		s.recordDay(7, 4, nil) -- no distance: the record stays
		expect.equal(p.BestDistance, 700000)
	end)

	t.test("recordRound returns the best km and whether this round beat the best before it", function()
		local store = fakeStore()
		store.data[KEY] = { BestDistance = 300000 }
		local s = service(store)
		s.load(7)
		s.recordDay(7, 5, 400000) -- mornings raise the saved best during the round already
		local rec = s.recordRound(7, 4, "Meltdown", 482000)
		expect.equal(rec.Best, 482000)
		expect.truthy(rec.NewRecord) -- beats the 300,000 km from before the round
	end)

	t.test("recordRound: not farther than before the round is no record", function()
		local store = fakeStore()
		store.data[KEY] = { BestDistance = 900000 }
		local s = service(store)
		s.load(7)
		local rec = s.recordRound(7, 2, "AllDead", 120000)
		expect.equal(rec.Best, 900000)
		expect.falsy(rec.NewRecord)
	end)

	t.test("startRound: the next round compares with the best after this one", function()
		local s = service(fakeStore())
		s.load(7)
		s.recordRound(7, 4, "Meltdown", 500000)
		s.startRound(7)
		local rec = s.recordRound(7, 4, "Meltdown", 500000)
		expect.falsy(rec.NewRecord) -- equal to the record, not above it
	end)

	t.test("changes for a player not loaded are ignored (no error)", function()
		local s = service(fakeStore())
		s.setCredits(7, 2)
		s.recordDay(7, 3)
		expect.equal(s.recordRound(7, 5, "Meltdown"), nil)
		s.startRound(7)
		expect.equal(s.get(7), nil)
		expect.falsy(s.hasPurchase(7, "x"))
	end)

	t.test("setTutorialDone for a loaded player, ignored otherwise", function()
		local s = service(fakeStore())
		local p = s.load(7)
		s.setTutorialDone(7)
		expect.equal(p.TutorialDone, true)
		s.setTutorialDone(8) -- not loaded: no error
	end)

	t.test("addMvpDay counts for a loaded player, is ignored otherwise", function()
		local s = service(fakeStore())
		local p = s.load(7)
		s.addMvpDay(7)
		expect.equal(p.MvpDays, 1)
		s.addMvpDay(8) -- not loaded: no error
		expect.equal(s.get(8), nil)
	end)

	t.test("loadedUserIds lists the players with loaded data", function()
		local s = service(fakeStore())
		s.load(7)
		s.load(8)
		local ids = s.loadedUserIds()
		table.sort(ids)
		expect.deepEqual(ids, { 7, 8 })
	end)

	-- gems for a finished game

	t.test("awardGems gives PerDay gems per day survived to a loaded player and saves them", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		expect.equal(s.awardGems(7, 4, { PerDay = 1 }), 4)
		expect.equal(p.Gems, 4)
		expect.equal(store.data[KEY].Gems, 4) -- saved at once: the lobby reads it right after the game
		expect.equal(store.data[KEY].Lock.Session, "s1") -- the player is still here: the lock stays
		expect.equal(s.awardGems(7, 2, { PerDay = 1 }), 2)
		expect.equal(store.data[KEY].Gems, 6)
	end)

	t.test("awardGems: 0 days gives nothing; a player not loaded gets nothing (no error)", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		local calls = store.calls
		expect.equal(s.awardGems(7, 0, { PerDay = 1 }), 0)
		expect.equal(p.Gems, 0)
		expect.equal(store.calls, calls) -- nothing to save
		expect.equal(s.awardGems(8, 5, { PerDay = 1 }), 0)
	end)

	t.test("awardGems keeps the gems in memory when the save fails (the leave save writes them)", function()
		local store = fakeStore()
		local s = service(store)
		local p = s.load(7)
		store.failNext = 99
		expect.equal(s.awardGems(7, 3, { PerDay = 1 }), 3)
		expect.equal(p.Gems, 3)
		store.failNext = 0
		s.save(7, true)
		expect.equal(store.data[KEY].Gems, 3)
	end)

	-- roundGems: who gets gems when a game ends

	t.test("roundGems: none in the training shift, PerDay per day survived otherwise", function()
		expect.equal(PlayerDataServer.roundGems(3, false, { PerDay = 1 }), 3)
		expect.equal(PlayerDataServer.roundGems(3, true, { PerDay = 1 }), 0)
		expect.equal(PlayerDataServer.roundGems(0, false, { PerDay = 1 }), 0)
	end)
end
