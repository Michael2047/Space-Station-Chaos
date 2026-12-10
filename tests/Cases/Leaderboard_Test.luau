-- Tests for ReplicatedStorage.Shared.Leaderboard: the world records of the distance from Earth
-- (user, 2026-12-10: km instead of days survived; first version 2026-12-07): one table for everyone (crew size does not matter), ALL TIME and THIS WEEK (from
-- Monday 00:00 UTC), top 10 on two boards in the lobby, the player's world rank on the end screen.
-- Stored in OrderedDataStores (Config.Leaderboard); the stores are passed in, so fakes work here.
return function(t)
	local Leaderboard = require(game:GetService("ReplicatedStorage").Shared.Leaderboard)
	local expect = t.expect

	local CFG = { AllTimeStore = "BestDistance_v1", WeekStorePrefix = "BestDistanceWeek_", TopCount = 10, RankPageSize = 100 }
	local MONDAY0 = 345600 -- 1970-01-05 00:00 UTC, the first Monday after the epoch
	local WEEK = 604800

	-- an OrderedDataStore stand-in: UpdateAsync / GetSortedAsync(false, size) -> pages
	local function fakeStore(data: { [string]: number }?, broken: boolean?)
		local store = { Data = data or {}, Reads = 0 }
		function store:UpdateAsync(key: string, fn: (any) -> any)
			if broken then
				error("403: no API access")
			end
			local new = fn(self.Data[key])
			if new ~= nil then
				self.Data[key] = new
			end
		end
		function store:GetSortedAsync(ascending: boolean, size: number)
			if broken then
				error("403: no API access")
			end
			self.Reads += 1
			local list = {}
			for k, v in self.Data do
				table.insert(list, { key = k, value = v })
			end
			table.sort(list, function(a, b)
				return if ascending then a.value < b.value else a.value > b.value
			end)
			local page = {}
			for i = 1, math.min(size, #list) do
				page[i] = list[i]
			end
			return { GetCurrentPage = function()
				return page
			end }
		end
		return store
	end

	t.test("weekIndex: weeks start on Monday 00:00 UTC", function()
		expect.equal(Leaderboard.weekIndex(MONDAY0), 0)
		expect.equal(Leaderboard.weekIndex(MONDAY0 - 1), -1)
		expect.equal(Leaderboard.weekIndex(MONDAY0 + WEEK * 2900 + 5), 2900)
		expect.equal(Leaderboard.weekIndex(MONDAY0 + WEEK * 2901 - 1), 2900) -- Sunday 23:59:59
	end)

	t.test("storeNames: the all-time store and this week's", function()
		local names = Leaderboard.storeNames(CFG, MONDAY0 + WEEK * 2900 + 10)
		expect.equal(names.AllTime, "BestDistance_v1")
		expect.equal(names.Week, "BestDistanceWeek_2900")
	end)

	t.test("better: only a bigger whole number of km is written", function()
		expect.equal(Leaderboard.better(nil, 5), 5)
		expect.equal(Leaderboard.better(7, 5), nil)
		expect.equal(Leaderboard.better(5, 7), 7)
		expect.equal(Leaderboard.better(5, 5), nil)
		expect.equal(Leaderboard.better(nil, 0), nil) -- 0 km: not on the board
		expect.equal(Leaderboard.better(nil, 0 / 0), nil)
		expect.equal(Leaderboard.better(nil, 4.7), 4)
		expect.equal(Leaderboard.better("x", 3), 3) -- a broken old value is replaced
	end)

	t.test("rows: rank, user id and km from a sorted page; broken entries skipped; top N", function()
		local page = { { key = "11", value = 900000 }, { key = "oops", value = 8 }, { key = "22", value = 7 }, { key = "33", value = 0 / 0 }, { key = "44", value = 2 } }
		local rows = Leaderboard.rows(page, 2)
		expect.equal(#rows, 2)
		expect.deepEqual(rows[1], { Rank = 1, UserId = 11, Km = 900000 })
		expect.deepEqual(rows[2], { Rank = 2, UserId = 22, Km = 7 })
		expect.equal(#Leaderboard.rows(page, 10), 3)
		expect.equal(#Leaderboard.rows(nil, 10), 0)
	end)

	t.test("rankOf: the player's place in the page, nil when not in it", function()
		local page = { { key = "11", value = 9 }, { key = "22", value = 7 }, { key = "44", value = 2 } }
		expect.equal(Leaderboard.rankOf(page, 22), 2)
		expect.equal(Leaderboard.rankOf(page, 99), nil)
	end)

	t.test("rankText: both places; outside the fetched page shows N+", function()
		expect.equal(Leaderboard.rankText(57, 3, 100), "World rank: #57  ·  This week: #3")
		expect.equal(Leaderboard.rankText(nil, 3, 100), "World rank: 100+  ·  This week: #3")
	end)

	t.test("distanceText: the board's km (Shared.Flight.formatDistance)", function()
		expect.equal(Leaderboard.distanceText(482000), "482,000 km")
		expect.equal(Leaderboard.distanceText(12345678), "12.34M km")
		expect.equal(Leaderboard.daysText, nil) -- no days on the boards any more
	end)

	t.test("avatar: a head shot content id for the user", function()
		expect.equal(Leaderboard.avatar(11), "rbxthumb://type=AvatarHeadShot&id=11&w=150&h=150")
	end)

	-- the station at a mission's end: everyone's km go in, then each player's ranks
	t.test("submit: the week gets the mission's km, all time the record; only bigger ones", function()
		local all = fakeStore({ ["11"] = 9 })
		local week = fakeStore({ ["11"] = 2 })
		Leaderboard.submit(all, week, { { UserId = 11, Best = 9, Flown = 4 }, { UserId = 22, Best = 6, Flown = 6 } })
		expect.equal(all.Data["11"], 9)
		expect.equal(all.Data["22"], 6)
		expect.equal(week.Data["11"], 4)
		expect.equal(week.Data["22"], 6)
	end)

	t.test("ranks: each player's text from one read of each store", function()
		local all = fakeStore({ ["11"] = 9, ["22"] = 6, ["33"] = 12 })
		local week = fakeStore({ ["11"] = 4, ["22"] = 6 })
		local texts = Leaderboard.ranks(all, week, { 11, 22, 77 }, CFG)
		expect.equal(texts[11], "World rank: #2  ·  This week: #2")
		expect.equal(texts[22], "World rank: #3  ·  This week: #1")
		expect.equal(texts[77], nil) -- no record anywhere: no line
		expect.equal(all.Reads, 1)
		expect.equal(week.Reads, 1)
	end)

	t.test("submit and ranks never throw when the stores fail (Studio without API access)", function()
		local bad = fakeStore(nil, true)
		Leaderboard.submit(bad, bad, { { UserId = 11, Best = 9, Flown = 4 } })
		expect.deepEqual(Leaderboard.ranks(bad, bad, { 11 }, CFG), {})
	end)

	t.test("top: the board's rows from a store; a failing store gives nil (keep the old board)", function()
		local all = fakeStore({ ["11"] = 9, ["22"] = 6 })
		local rows = Leaderboard.top(all, CFG) :: { any }
		expect.equal(#rows, 2)
		expect.equal(rows[1].UserId, 11)
		expect.equal(Leaderboard.top(fakeStore(nil, true), CFG), nil)
	end)
	t.test("names: looks up only unknown players, once; a failed lookup is not cached", function()
		local cache = { [11] = "alice" }
		local asked = {}
		local names = Leaderboard.names({ { Rank = 1, UserId = 11, Km = 9 }, { Rank = 2, UserId = 22, Km = 7 }, { Rank = 3, UserId = 33, Km = 1 } }, cache, function(id: number)
			table.insert(asked, id)
			if id == 33 then
				error("HTTP 500")
			end
			return "bob"
		end)
		expect.deepEqual(asked, { 22, 33 })
		expect.equal(names[11], "alice")
		expect.equal(names[22], "bob")
		expect.equal(names[33], nil)
		expect.equal(cache[22], "bob")
		expect.equal(cache[33], nil)
	end)

	t.test("entries: each player's record and this mission's whole km; players without a save left out", function()
		local list = Leaderboard.entries({ { UserId = 11 }, { UserId = 22 } } :: any, 480000.6, function(id: number)
			return if id == 11 then 900000 else nil
		end)
		expect.deepEqual(list, { { UserId = 11, Best = 900000, Flown = 480000 } })
	end)
end
