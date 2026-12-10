--!strict
-- World records of the distance from Earth (user, 2026-12-10: km instead of the days survived of
-- 2026-12-07): one table for everyone (the crew size does not
-- matter, every player of a crew gets the same km), ALL TIME and THIS WEEK (weeks start Monday
-- 00:00 UTC, each week its own OrderedDataStore), top 10 on two boards in the lobby
-- (Shared.LeaderboardBoard), the player's world rank on the end screen.
-- Keys are user ids, values whole km; a value is written only when it is bigger.
-- The stores are passed in (OrderedDataStores on the servers, fakes in tests); nothing here throws.

local Flight = require(script.Parent.Flight)

local Leaderboard = {}

local FIRST_MONDAY = 345600 -- 1970-01-05 00:00 UTC
local WEEK = 604800

export type Row = { Rank: number, UserId: number, Km: number }
export type Entry = { UserId: number, Best: number, Flown: number } -- Best: the record, Flown: this mission

local function whole(v: any): number?
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return nil
	end
	return math.floor(v)
end

function Leaderboard.weekIndex(unixTime: number): number
	return (math.floor(unixTime) - FIRST_MONDAY) // WEEK
end

function Leaderboard.storeNames(cfg: any, unixTime: number): { AllTime: string, Week: string }
	return { AllTime = cfg.AllTimeStore, Week = cfg.WeekStorePrefix .. Leaderboard.weekIndex(unixTime) }
end

-- The value to write over `old`, or nil to keep it (UpdateAsync cancels on nil).
function Leaderboard.better(old: any, new: any): number?
	local n = whole(new)
	if n == nil or n < 1 then
		return nil
	end
	local o = whole(old)
	if o ~= nil and o >= n then
		return nil
	end
	return n
end

-- Board rows from a sorted page ({ key, value }); broken entries are skipped.
function Leaderboard.rows(page: { any }?, count: number): { Row }
	local list: { Row } = {}
	for _, item in page or {} do
		if #list >= count then
			break
		end
		local id = tonumber(item.key)
		local km = whole(item.value)
		if id and id == math.floor(id) and km then
			table.insert(list, { Rank = #list + 1, UserId = id, Km = km })
		end
	end
	return list
end

function Leaderboard.rankOf(page: { any }?, userId: number): number?
	for _, row in Leaderboard.rows(page, math.huge) do
		if row.UserId == userId then
			return row.Rank
		end
	end
	return nil
end

local function place(rank: number?, pageSize: number): string
	return if rank then "#" .. rank else pageSize .. "+"
end

function Leaderboard.rankText(allTime: number?, week: number?, pageSize: number): string
	return string.format("World rank: %s  ·  This week: %s", place(allTime, pageSize), place(week, pageSize))
end

function Leaderboard.distanceText(km: number): string
	return Flight.formatDistance(km)
end

function Leaderboard.avatar(userId: number): string
	return string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", userId)
end

-- What the station sends at a mission's end: every player with a save (best(userId) = the record),
-- `flown` = the mission's km (whole km on the boards).
function Leaderboard.entries(players: { Player }, flown: number, best: (number) -> number?): { Entry }
	local list: { Entry } = {}
	local km = whole(flown) or 0
	for _, p in players do
		local b = best(p.UserId)
		if b ~= nil then
			table.insert(list, { UserId = p.UserId, Best = b, Flown = km })
		end
	end
	return list
end

local function update(store: any, userId: number, value: number)
	local ok, err = pcall(function()
		store:UpdateAsync(tostring(userId), function(old: any): any
			return Leaderboard.better(old, value)
		end)
	end)
	if not ok then
		warn(string.format("[Leaderboard] write %d failed: %s", userId, tostring(err)))
	end
end

-- All time gets the record, the week this mission's km.
function Leaderboard.submit(allTime: any, week: any, entries: { Entry })
	for _, e in entries do
		update(allTime, e.UserId, e.Best)
		update(week, e.UserId, e.Flown)
	end
end

local function page(store: any, size: number): { any }?
	local ok, result = pcall(function()
		return store:GetSortedAsync(false, size):GetCurrentPage()
	end)
	if not ok then
		warn("[Leaderboard] read failed: " .. tostring(result))
		return nil
	end
	return result
end

-- Each player's rank line (one read of each store); no line for players on neither page.
function Leaderboard.ranks(allTime: any, week: any, userIds: { number }, cfg: any): { [number]: string }
	local texts: { [number]: string } = {}
	local allPage = page(allTime, cfg.RankPageSize)
	local weekPage = page(week, cfg.RankPageSize)
	if allPage == nil or weekPage == nil then
		return texts
	end
	for _, id in userIds do
		local a, w = Leaderboard.rankOf(allPage, id), Leaderboard.rankOf(weekPage, id)
		if a or w then
			texts[id] = Leaderboard.rankText(a, w, cfg.RankPageSize)
		end
	end
	return texts
end

-- The board's rows, or nil when the store fails (the board keeps what it shows).
function Leaderboard.top(store: any, cfg: any): { Row }?
	local p = page(store, cfg.TopCount)
	return if p then Leaderboard.rows(p, cfg.TopCount) else nil
end

-- Names for the rows: the cache first, else lookup(userId) (Players:GetNameFromUserIdAsync); a failed
-- lookup is tried again next time.
function Leaderboard.names(rows: { Row }, cache: { [number]: string }, lookup: (number) -> string): { [number]: string }
	local names: { [number]: string } = {}
	for _, row in rows do
		local id = row.UserId
		if cache[id] == nil then
			local ok, name = pcall(lookup, id)
			if ok and type(name) == "string" then
				cache[id] = name
			end
		end
		names[id] = cache[id]
	end
	return names
end

return Leaderboard
