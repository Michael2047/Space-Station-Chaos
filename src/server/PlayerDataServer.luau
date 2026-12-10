--!strict
-- Player saves between visits (rules: Shared.PlayerData, numbers: Config.Saves).
-- Saved: Robux revives kept for later, stats (best days, rounds played, meltdowns) and gems (the
-- lobby currency, given when a game ends and saved at once).
--   * loaded when a player joins (retries; waits while another server still holds the player)
--   * saved every Config.Saves.AutosaveSeconds, when the player leaves and when the server shuts down
--   * data that did not load is never saved (an empty profile must not wipe the real one)
--   * a Robux revive kept as a credit counts only once it is saved (grantCredit), so DeathServer
--     answers ProcessReceipt with PurchaseGranted only then
-- newService has the DataStore logic with its dependencies passed in (tested with a fake store);
-- start wires it to Players, the day and the round.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)
local Stores = require(ReplicatedStorage.Shared.Stores)

export type Store = {
	UpdateAsync: (any, string, (any) -> any) -> any,
}
export type ServiceOptions = {
	store: Store?, -- nil: DataStores unavailable (nothing loads, nothing is saved)
	sessionId: string, -- this server
	now: () -> number, -- os.time: the lock time is compared across servers
	wait: (number) -> (),
	cfg: {
		LoadAttempts: number,
		SaveAttempts: number,
		RetrySeconds: number,
		LockSeconds: number,
		MaxPurchaseIds: number,
	},
}
export type Service = {
	load: (number) -> PlayerData.Profile?,
	save: (number, boolean) -> boolean,
	get: (number) -> PlayerData.Profile?,
	isLoaded: (number) -> boolean,
	loadedUserIds: () -> { number },
	grantCredit: (number, string, number) -> boolean,
	recordPurchase: (number, string) -> boolean, -- yields: true once saved
	hasPurchase: (number, string) -> boolean,
	setCredits: (number, number) -> (),
	recordDay: (number, number) -> (),
	recordRound: (number, number, PlayerData.RoundEnd) -> Record?, -- nil when not loaded
	startRound: (number) -> (), -- a new round: NEW RECORD compares with the best from now
	addMvpDay: (number) -> (),
	setTutorialDone: (number) -> (),
	awardGems: (number, number, any) -> number, -- (userId, days survived, Config.Gems): gems given, saved at once
}

-- The personal record for the shift summary.
export type Record = { Best: number, NewRecord: boolean }

-- What DeathServer and others use.
export type Api = {
	loaded: RBXScriptSignal, -- (player, profile) once the player's data has loaded
	get: (Player) -> PlayerData.Profile?,
	grantCredit: (Player, string, number) -> boolean, -- yields: true once saved
	recordPurchase: (Player, string) -> boolean, -- a Robux shop purchase id (yields: true once saved)
	hasPurchase: (Player, string) -> boolean,
	setCredits: (Player, number) -> (),
	addMvpDay: (Player) -> (), -- the player was the MVP of the day
	setTutorialDone: (Player) -> (),
}

export type DayApi = {
	dayStarted: RBXScriptSignal, -- (day)
	-- provider(survived, reason) when a round ends: per player extras for the summary screen
	onRoundEnding: ((number, PlayerData.RoundEnd) -> { [Player]: { [string]: any } }) -> (),
}

local PlayerDataServer = {}

-- The DataStore refuses us for good (Studio without "Enable Studio Access to API Services"):
-- trying again never helps.
function PlayerDataServer.isForbidden(err: any): boolean
	local text = tostring(err or "")
	-- errors can come with "Script:line: " in front, so "403: " may be anywhere
	return err ~= nil and (string.find(text, "%f[%d]403: ") ~= nil or string.find(text, "StudioAccessToApisNotAllowed", 1, true) ~= nil)
end

function PlayerDataServer.newService(opts: ServiceOptions): Service
	local cfg = opts.cfg
	local store = opts.store
	local session = opts.sessionId
	local profiles: { [number]: PlayerData.Profile } = {}
	local saving: { [number]: boolean } = {}
	local bestAtRoundStart: { [number]: number } = {}

	local function load(userId: number): PlayerData.Profile?
		if store == nil then
			return nil
		end
		local key = PlayerData.keyFor(userId)
		for attempt = 1, cfg.LoadAttempts do
			local force = attempt == cfg.LoadAttempts -- the other server is stuck: take the player
			local claimed: PlayerData.Profile? = nil
			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old: any): any
					local profile = PlayerData.sanitize(old)
					if not PlayerData.claim(profile, session, opts.now(), cfg.LockSeconds, force) then
						claimed = nil
						return nil -- held by another server: write nothing, try again later
					end
					claimed = profile
					return PlayerData.toSave(profile)
				end)
			end)
			if ok and claimed then
				profiles[userId] = claimed
				bestAtRoundStart[userId] = (claimed :: PlayerData.Profile).BestDistance
				return claimed
			end
			if not ok then
				warn(string.format("[Saves] load %d failed (try %d): %s", userId, attempt, tostring(err)))
				if PlayerDataServer.isForbidden(err) then
					return nil
				end
			end
			if attempt < cfg.LoadAttempts then
				opts.wait(cfg.RetrySeconds)
			end
		end
		return nil
	end

	-- release: the player leaves (the lock is freed and the profile forgotten).
	local function save(userId: number, release: boolean): boolean
		while saving[userId] do -- an autosave still running finishes first
			task.wait()
		end
		local profile = profiles[userId]
		if store == nil or profile == nil then
			return false
		end
		saving[userId] = true
		local key = PlayerData.keyFor(userId)
		local done = false
		for attempt = 1, cfg.SaveAttempts do
			local wrote, stolen = false, false
			local written: PlayerData.Profile? = nil
			local ok, err = pcall(function()
				store:UpdateAsync(key, function(old: any): any
					local stored = PlayerData.sanitize(old)
					if stored.Lock and stored.Lock.Session ~= session then
						stolen = true
						return nil -- another server has the player now: its data wins
					end
					local out = PlayerData.toSave(profile)
					out.Lock = if release then nil else { Session = session, At = opts.now() }
					written = out
					wrote = true
					return out
				end)
			end)
			if ok and stolen then
				warn(string.format("[Saves] %d is held by another server: not saved", userId))
				profiles[userId] = nil
				break
			end
			if ok and wrote then
				profile.Lock = (written :: PlayerData.Profile).Lock
				done = true
				break
			end
			if not ok then
				warn(string.format("[Saves] save %d failed (try %d): %s", userId, attempt, tostring(err)))
			end
			if attempt < cfg.SaveAttempts then
				opts.wait(cfg.RetrySeconds)
			end
		end
		if release then
			profiles[userId] = nil
			bestAtRoundStart[userId] = nil
		end
		saving[userId] = nil
		return done
	end

	local function grantCredit(userId: number, purchaseId: string, credits: number): boolean
		local profile = profiles[userId]
		if profile == nil then
			return false
		end
		local oldCredits = profile.ReviveCredits
		local oldPurchases = table.clone(profile.Purchases)
		PlayerData.setCredits(profile, credits)
		PlayerData.addPurchase(profile, purchaseId, cfg.MaxPurchaseIds)
		if save(userId, false) then
			return true
		end
		profile.ReviveCredits = oldCredits
		profile.Purchases = oldPurchases
		return false
	end

	-- A Robux shop purchase given at once: its id is saved so another server never gives it again.
	-- The id stays in memory even if the save fails (this server still never gives it twice).
	local function recordPurchase(userId: number, purchaseId: string): boolean
		local profile = profiles[userId]
		if profile == nil then
			return false
		end
		PlayerData.addPurchase(profile, purchaseId, cfg.MaxPurchaseIds)
		return save(userId, false)
	end

	-- Gems for a finished game, saved at once so the lobby sees them right after the game. A failed
	-- save keeps them in memory: the autosave / leave save writes them.
	local function awardGems(userId: number, survived: number, gemsCfg: any): number
		local profile = profiles[userId]
		if profile == nil then
			return 0
		end
		local gems = PlayerData.gemsForRound(survived, gemsCfg)
		if gems <= 0 then
			return 0
		end
		PlayerData.addGems(profile, gems)
		save(userId, false)
		return gems
	end

	return {
		load = load,
		save = save,
		awardGems = awardGems,
		get = function(userId: number): PlayerData.Profile?
			return profiles[userId]
		end,
		isLoaded = function(userId: number): boolean
			return profiles[userId] ~= nil
		end,
		loadedUserIds = function(): { number }
			local ids = {}
			for id in profiles do
				table.insert(ids, id)
			end
			return ids
		end,
		grantCredit = grantCredit,
		recordPurchase = recordPurchase,
		hasPurchase = function(userId: number, purchaseId: string): boolean
			local profile = profiles[userId]
			return profile ~= nil and PlayerData.hasPurchase(profile, purchaseId)
		end,
		setCredits = function(userId: number, credits: number)
			local profile = profiles[userId]
			if profile then
				PlayerData.setCredits(profile, credits)
			end
		end,
		-- a new morning: the days so far and the km so far (nil: not known) may be a new record
		recordDay = function(userId: number, day: number, distance: number?)
			local profile = profiles[userId]
			if profile then
				PlayerData.recordDay(profile, day)
				PlayerData.recordDistance(profile, distance)
			end
		end,
		-- the record shown is km (user, 2026-12-10): Best = BestDistance, NewRecord against the
		-- best from before the round
		recordRound = function(userId: number, survived: number, reason: PlayerData.RoundEnd, distance: number?): Record?
			local profile = profiles[userId]
			if profile == nil then
				return nil
			end
			PlayerData.recordRound(profile, survived, reason, distance)
			return {
				Best = profile.BestDistance,
				NewRecord = PlayerData.isNewRecord(bestAtRoundStart[userId], distance),
			}
		end,
		setTutorialDone = function(userId: number)
			local profile = profiles[userId]
			if profile then
				PlayerData.setTutorialDone(profile)
			end
		end,
		addMvpDay = function(userId: number)
			local profile = profiles[userId]
			if profile then
				PlayerData.addMvpDay(profile)
			end
		end,
		startRound = function(userId: number)
			local profile = profiles[userId]
			if profile then
				bestAtRoundStart[userId] = profile.BestDistance
			end
		end,
	}
end

-- Gems a game that ended after `survived` days gives each player: none in the training shift.
function PlayerDataServer.roundGems(survived: number, tutorial: boolean, gemsCfg: any): number
	return if tutorial then 0 else PlayerData.gemsForRound(survived, gemsCfg)
end

function PlayerDataServer.start(day: DayApi): Api
	local cfg = Config.Saves
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local loadedEvent = Instance.new("BindableEvent")

	local store: Store? = nil
	local ok, result = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore(Stores.live(cfg.StoreName))
	end)
	if ok then
		store = result :: any
	else
		warn("[Saves] DataStores unavailable, nothing is saved: " .. tostring(result))
	end

	local service = PlayerDataServer.newService({
		store = store,
		sessionId = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false),
		now = os.time,
		wait = function(seconds: number)
			task.wait(seconds)
		end,
		cfg = cfg,
	})

	local function onJoin(player: Player)
		local profile = service.load(player.UserId)
		if player.Parent ~= Players then
			service.save(player.UserId, true) -- left while loading: free the lock at once
			return
		end
		if profile == nil then
			notice:FireClient(player, "Your saved data could not be loaded: this visit will not be saved")
			return
		end
		loadedEvent:Fire(player, profile)
	end
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		service.save(player.UserId, true)
	end)

	task.spawn(function()
		while true do
			task.wait(cfg.AutosaveSeconds)
			for _, userId in service.loadedUserIds() do
				task.spawn(service.save, userId, false)
			end
		end
	end)

	game:BindToClose(function()
		local left = 0
		for _, userId in service.loadedUserIds() do
			left += 1
			task.spawn(function()
				service.save(userId, true)
				left -= 1
			end)
		end
		local deadline = os.clock() + 25 -- Roblox gives BindToClose 30 s
		while left > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)

	day.dayStarted:Connect(function(newDay: number)
		for _, player in Players:GetPlayers() do
			if newDay == 1 then
				service.startRound(player.UserId)
			else
				local distance = ReplicatedStorage.DayState:GetAttribute("Distance")
				service.recordDay(player.UserId, newDay, if type(distance) == "number" then distance else nil)
			end
		end
	end)
	-- the round's stats, and each player's record for the summary screen
	day.onRoundEnding(function(survived: number, reason: PlayerData.RoundEnd, distance: number)
		local extras: { [Player]: { [string]: any } } = {}
		local giveGems = PlayerDataServer.roundGems(survived, GameMode.tutorial(), Config.Gems) > 0
		for _, player in Players:GetPlayers() do
			local record = service.recordRound(player.UserId, survived, reason, distance)
			if record then
				extras[player] = { Best = record.Best, NewRecord = record.NewRecord }
			end
			if giveGems then
				task.spawn(service.awardGems, player.UserId, survived, Config.Gems) -- the save yields
			end
		end
		return extras
	end)

	return {
		loaded = loadedEvent.Event,
		get = function(player: Player): PlayerData.Profile?
			return service.get(player.UserId)
		end,
		grantCredit = function(player: Player, purchaseId: string, credits: number): boolean
			return service.grantCredit(player.UserId, purchaseId, credits)
		end,
		hasPurchase = function(player: Player, purchaseId: string): boolean
			return service.hasPurchase(player.UserId, purchaseId)
		end,
		recordPurchase = function(player: Player, purchaseId: string): boolean
			return service.recordPurchase(player.UserId, purchaseId)
		end,
		setCredits = function(player: Player, credits: number)
			service.setCredits(player.UserId, credits)
		end,
		addMvpDay = function(player: Player)
			service.addMvpDay(player.UserId)
		end,
		setTutorialDone = function(player: Player)
			service.setTutorialDone(player.UserId)
		end,
	}
end

return PlayerDataServer
