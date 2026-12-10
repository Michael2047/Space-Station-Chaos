--!strict
-- What is saved for a player between visits (PlayerDataServer). Pure logic, no services.
--   ReviveCredits  Robux revives kept for a later death (Shared.Death)
--   BestDays       most days survived in one round (kept; the record shown is BestDistance)
--   BestDistance   the farthest one mission got from Earth, whole km (user, 2026-12-10: the record)
--   RoundsPlayed   rounds the player was in when the round ended
--   Meltdowns      of those, rounds that ended in a meltdown
--   ShiftsWon      old: rounds won when a shift had a goal day (kept in saves, no longer grows)
--   MvpDays        days the player was the MVP of the day (Shared.Mvp)
--   TutorialDone   the first-time tutorial was finished or skipped (Shared.Tutorial)
--   Gems           the lobby currency: Config.Gems.PerDay per day survived in a finished game
--   Purchases      newest granted Robux purchase ids (a purchase is never granted twice)
--   Lock           the server that has the player now: { Session, At (os.time) }
-- Power Money and upgrades belong to one shift and are not saved. Numbers: Config.Saves.

export type Lock = { Session: string, At: number }
export type Profile = {
	Version: number,
	ReviveCredits: number,
	BestDays: number,
	BestDistance: number,
	RoundsPlayed: number,
	Meltdowns: number,
	ShiftsWon: number,
	MvpDays: number,
	TutorialDone: boolean,
	Gems: number,
	Purchases: { string },
	Lock: Lock?,
}
export type RoundEnd = "Meltdown" | "AllDead" | "Bankrupt" | "OutOfFuel"

local PlayerData = {}

PlayerData.VERSION = 1

local function count(value: any): number
	if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return 0
	end
	return math.max(0, math.floor(value))
end

function PlayerData.newProfile(): Profile
	return {
		Version = PlayerData.VERSION,
		ReviveCredits = 0,
		BestDays = 0,
		BestDistance = 0,
		RoundsPlayed = 0,
		Meltdowns = 0,
		ShiftsWon = 0,
		MvpDays = 0,
		TutorialDone = false,
		Gems = 0,
		Purchases = {},
		Lock = nil,
	}
end

function PlayerData.keyFor(userId: number): string
	return "Player_" .. tostring(userId)
end

-- Whatever the DataStore returned (nil on a first visit, maybe old or broken) -> a valid new table.
function PlayerData.sanitize(raw: any): Profile
	local p = PlayerData.newProfile()
	if type(raw) ~= "table" then
		return p
	end
	p.ReviveCredits = count(raw.ReviveCredits)
	p.BestDays = count(raw.BestDays)
	p.BestDistance = count(raw.BestDistance)
	p.RoundsPlayed = count(raw.RoundsPlayed)
	p.Meltdowns = count(raw.Meltdowns)
	p.ShiftsWon = count(raw.ShiftsWon)
	p.MvpDays = count(raw.MvpDays)
	p.TutorialDone = raw.TutorialDone == true
	p.Gems = count(raw.Gems)
	if type(raw.Purchases) == "table" then
		for _, id in raw.Purchases do
			if type(id) == "string" and id ~= "" then
				table.insert(p.Purchases, id)
			end
		end
	end
	local lock = raw.Lock
	if type(lock) == "table" and type(lock.Session) == "string" and type(lock.At) == "number" then
		p.Lock = { Session = lock.Session, At = lock.At }
	end
	return p
end

-- A new morning: days survived so far may be a new record (day 1 = 0 days).
function PlayerData.recordDay(profile: Profile, day: any)
	local survived = count(day) - 1
	if survived > profile.BestDays then
		profile.BestDays = survived
	end
end

-- The ship got `km` from Earth: the record keeps the farthest (whole km).
function PlayerData.recordDistance(profile: Profile, km: any)
	local whole = count(km)
	if whole > profile.BestDistance then
		profile.BestDistance = whole
	end
end

-- The round ended after `survived` days (Shift.daysSurvived: bankruptcy counts its last day) and
-- `distance` km from Earth (nil: not known, the record stays).
function PlayerData.recordRound(profile: Profile, survived: any, reason: RoundEnd, distance: any?)
	local days = count(survived)
	if days > profile.BestDays then
		profile.BestDays = days
	end
	PlayerData.recordDistance(profile, distance)
	profile.RoundsPlayed += 1
	if reason == "Meltdown" then
		profile.Meltdowns += 1
	end
end

-- `survived` (days, or km) beats the best from before the round (0 is never a record; whole units).
function PlayerData.isNewRecord(bestBefore: any, survived: any): boolean
	local days = count(survived)
	return days > 0 and days > count(bestBefore)
end

-- Gems for a finished game: cfg.PerDay (Config.Gems) for each day survived.
function PlayerData.gemsForRound(survived: any, cfg: any): number
	return count(survived) * count(cfg.PerDay)
end

-- Adds gems (never takes any away).
function PlayerData.addGems(profile: Profile, gems: any)
	profile.Gems += count(gems)
end

function PlayerData.setTutorialDone(profile: Profile)
	profile.TutorialDone = true
end

function PlayerData.addMvpDay(profile: Profile)
	profile.MvpDays += 1
end

function PlayerData.setCredits(profile: Profile, credits: any)
	profile.ReviveCredits = count(credits)
end

function PlayerData.hasPurchase(profile: Profile, purchaseId: string): boolean
	return table.find(profile.Purchases, purchaseId) ~= nil
end

-- Remember a granted purchase; only the newest `max` ids are kept.
function PlayerData.addPurchase(profile: Profile, purchaseId: string, max: number)
	if PlayerData.hasPurchase(profile, purchaseId) then
		return
	end
	table.insert(profile.Purchases, purchaseId)
	while #profile.Purchases > max do
		table.remove(profile.Purchases, 1)
	end
end

-- Take the player for this server (sessionId). Refused while another server's lock is fresh
-- (younger than lockSeconds), unless force (the last load attempt: that server is stuck).
function PlayerData.claim(profile: Profile, sessionId: string, now: number, lockSeconds: number, force: boolean?): boolean
	local lock = profile.Lock
	if lock and lock.Session ~= sessionId and now - lock.At < lockSeconds and not force then
		return false
	end
	profile.Lock = { Session = sessionId, At = now }
	return true
end

function PlayerData.ownsLock(profile: Profile, sessionId: string): boolean
	return profile.Lock ~= nil and (profile.Lock :: Lock).Session == sessionId
end

function PlayerData.release(profile: Profile, sessionId: string)
	if PlayerData.ownsLock(profile, sessionId) then
		profile.Lock = nil
	end
end

-- A copy of the profile to write (the live profile keeps changing while the save runs).
function PlayerData.toSave(profile: Profile): Profile
	local copy = PlayerData.sanitize(profile)
	copy.Lock = if profile.Lock then { Session = profile.Lock.Session, At = profile.Lock.At } else nil
	return copy
end

return PlayerData
