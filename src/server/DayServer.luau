--!strict
-- Day cycle on the server: day counter, day timer, the day's tasks, beds, ending the day.
-- The timer runs Config.Day.LengthSeconds; at 0:00 bedtime starts and the beds open for
-- Config.Day.BedtimeSeconds. The day ends when every living player sleeps or bedtime runs out;
-- living players who were not in a bed become Tired for the start of the next day.
--
-- Replicated to clients as attributes of ReplicatedStorage.DayState:
--   Day, MandatoryLeft, DayEndsAt, BedtimeEndsAt (server times, nil while the day is changing),
--   Tasks (the day's tasks as JSON for the HUD list: DayCycle.encodeTasks),
--   RoundOver (true during the end-of-shift screen), RoundOverEndsAt (server time nobody-chose ends it),
--   PlayAgainVotes / PlayAgainNeeded (players who pressed PLAY AGAIN / players here)
-- Remote DayEvent (server -> client): ("DayEnd", day, summary), ("DayStart", day),
--   ("RoundOver", day, result) with result a Shift.Result (per player: their own record)
-- Remote ShiftEvent (client -> server): ("PlayAgain") during the end-of-shift screen.
-- The shift (Shared.Shift, Config.Shift): no goal day, it goes on until it is lost: a meltdown or
-- everyone dead or out of fuel (endRound, FlightServer), or a check before the next morning (onBeforeMorning: bankruptcy). Then the end screen: a new shift when everyone here pressed PLAY AGAIN,
-- otherwise after the time everyone goes to the lobby (when there is one) and a new round starts.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DayCycle = require(ReplicatedStorage.Shared.DayCycle)
local DaySummary = require(ReplicatedStorage.Shared.DaySummary)
local Difficulty = require(ReplicatedStorage.Shared.Difficulty)
local DayTasks = require(ReplicatedStorage.Shared.DayTasks)
local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Shift = require(ReplicatedStorage.Shared.Shift)
local TaskBoardServer = require(script.Parent.TaskBoardServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local BED_RANGE = 8 -- studs, how close you must be to press a bed
local LOOP_INTERVAL = 0.25

local DayServer = {}

-- Lying on the mattress: head toward the bed's -X side (the pillow), face up.
function DayServer.lieCFrame(bed: BasePart): CFrame
	local offset = CFrame.fromMatrix(Vector3.new(0, bed.Size.Y / 2 + 1, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0))
	return bed.CFrame * offset
end

-- Standing next to the bed (on its +Z side), upright, facing away from the bed.
function DayServer.wakeCFrame(bed: BasePart): CFrame
	local pos = bed.CFrame:PointToWorldSpace(Vector3.new(0, 1.5, bed.Size.Z / 2 + 3))
	local away = bed.CFrame.LookVector * -1
	return CFrame.lookAt(pos, pos + Vector3.new(away.X, 0, away.Z))
end

-- Takes a sitter off their seat (a bunk seat from BunkServer) by removing the seat's weld, so the body
-- can be moved onto the bed. Nothing happens when seat is nil.
function DayServer.leaveSeat(seat: BasePart?)
	local weld = seat and seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
end

-- The player attribute Sleeping (true while in a bed, nil awake): the client plays the lullaby with it.
function DayServer.markSleeping(player: Instance?, sleeping: boolean)
	if player then
		player:SetAttribute("Sleeping", if sleeping then true else nil)
	end
end

function DayServer.getBeds(folder: Instance?): { BasePart }
	local beds = {}
	if folder == nil then
		return beds
	end
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^Bed%d+$") then
			table.insert(beds, child)
		end
	end
	table.sort(beds, function(a, b)
		local na: number = tonumber(a.Name:sub(4)) or 0
		local nb: number = tonumber(b.Name:sub(4)) or 0
		return na < nb
	end)
	return beds
end

-- Studio only (DayStudioSkip): the day's timer jumps so the day ends in secondsLeft (broken or
-- negative: now); bedtime follows it. Returns the new dayEndsAt, bedtimeEndsAt.
function DayServer.skipTimes(now: number, secondsLeft: any, bedtimeSeconds: number): (number, number)
	local left = if type(secondsLeft) == "number" and secondsLeft == secondsLeft then math.max(0, secondsLeft) else 0
	return now + left, now + left + bedtimeSeconds
end

-- How many random mandatory tasks `day` has: its tier of difficulty's (Shared.Difficulty).
function DayServer.mandatoryPicks(day: number, difficulty: any): number
	return Difficulty.tier(day, difficulty).MandatoryPicks
end

-- How long the end-of-day screen stays before the morning checks. A bankrupt evening has no screen:
-- only the camera's flight to the station's gate (approachSeconds), then the bail-out window opens.
function DayServer.summaryWait(summary: any, cfg: any, approachSeconds: number): number
	if type(summary) == "table" and summary.Bankrupt == true then
		return approachSeconds
	end
	return DaySummary.longestSeconds(cfg)
end

-- The checks before the next morning (onBeforeMorning), in order: the first real Shift reason ends
-- the shift. A broken check is skipped (it never ends a shift by mistake).
local REASONS = { Meltdown = true, AllDead = true, Bankrupt = true, OutOfFuel = true }
function DayServer.firstLoss(checks: { () -> string? }): Shift.Reason?
	for _, check in checks do
		local ok, reason = pcall(check)
		if not ok then
			warn("[Day] before-morning check failed: " .. tostring(reason))
		elseif type(reason) == "string" and REASONS[reason] then
			return reason :: Shift.Reason
		end
	end
	return nil
end

-- What the end screen gets (DayEvent "RoundOver", Shift.Result): the team's distance (km from Earth,
-- the score: DayState.Distance) and the player's own fields (`extras`: Best, NewRecord) on top.
function DayServer.roundResult(reason: Shift.Reason, day: number, days: { Shift.DayEntry }, distance: any, extras: { [string]: any }?): { [string]: any }
	local km = if type(distance) == "number" and distance == distance and distance > 0 and distance ~= math.huge then distance else 0
	local result: { [string]: any } = { Reason = reason, Day = day, Days = days, Distance = km }
	for key, value in extras or {} do
		result[key] = value
	end
	return result
end

-- Why a round ended (Shift.Reason). endRound(nil) = "Meltdown".
export type RoundEnd = Shift.Reason
-- provider(survived, reason, distance km) -> extra summary fields per player (PlayerDataServer: Best,
-- NewRecord)
export type RoundProvider = (number, RoundEnd, number) -> { [Player]: { [string]: any } }?

export type Api = {
	completeTask: (string, Player?) -> (), -- other systems finish day tasks with it (nil = no player)
	addTask: (DayTasks.Definition) -> boolean, -- a task that appears during the day (gone the next morning)
	missedFine: () -> number, -- the fine for today's mandatory tasks not done yet (DayTasks.missedFine)
	setProgress: (string, string?) -> (), -- text after a task on the corkboard (e.g. the energy quota)
	onDayEnding: (() -> { [string]: any }?) -> (), -- extra fields for the day summary (called each evening)
	-- after the end-of-day screen, before the next morning (may yield): a Shift reason ends the shift
	onBeforeMorning: (() -> string?) -> (),
	isRunning: () -> boolean, -- false while the day is changing or a round restarts
	-- a lost shift: the summary, then everyone respawns on day 1 (yields until the new round).
	-- Called while a round is already ending: just waits for that one.
	endRound: (RoundEnd?) -> (),
	onRoundEnding: (RoundProvider) -> (), -- extras for the shift summary (called when a round ends)
	isRoundOver: () -> boolean, -- true during the shift summary
	dayStarted: RBXScriptSignal, -- (day) every morning, also on day 1 of a new round
	-- (mandatory, player?, taskId, reward) a task was just finished (MVP points, training, the reward)
	taskDone: RBXScriptSignal,
	getDay: () -> number,
	-- training only (user, 2026-12-07): the beds open when the tutorial gets to its last step (the day
	-- timer never runs out there), and the day's end fires dayEnded instead of starting a next morning
	openBeds: () -> (),
	dayEnded: RBXScriptSignal,
}

-- What the day needs from SprintServer to make players Tired.
export type TiredApi = {
	makeTired: (Player, number) -> (),
	clearTired: () -> (),
}

-- What the day needs from CrewServer: send everyone to the lobby after the summary.
-- sendAll returns false when there is no lobby (Studio): the round just starts over.
export type LobbyApi = {
	sendAll: () -> boolean,
}

-- The kitchenette corkboard part. Not just the first "Corkboard" in the base: the prop library
-- (Decor.PropModels) keeps a Corkboard model too, and finding that left the board blank.
function DayServer.findCorkboard(base: Instance?): BasePart?
	if base == nil then
		return nil
	end
	for _, d in base:GetDescendants() do
		if d.Name == "Corkboard" and d:IsA("BasePart") then
			return d
		end
	end
	return nil
end

function DayServer.start(tired: TiredApi?, lobby: LobbyApi?): Api
	local state = ReplicatedStorage.DayState
	local dayStartedEvent = Instance.new("BindableEvent")
	local taskDoneEvent = Instance.new("BindableEvent")
	local dayEndedEvent = Instance.new("BindableEvent")
	local dayEvent = ReplicatedStorage.Remotes.DayEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	local rng = Random.new()
	-- the day's list: fixed tasks + random picks; avoid = yesterday's tasks (none on day 1). Training:
	-- every mandatory task in a fixed order, no optional ones (Config.Tutorial.Tasks)
	local function rollTasks(avoid: { [string]: boolean }?, forDay: number): { DayTasks.Task }
		if GameMode.tutorial() then
			return DayTasks.newDay(DayTasks.pick(Config.Tasks, Config.Tutorial.Tasks))
		end
		return DayTasks.newDay(DayTasks.roll(Config.Tasks, rng, avoid, DayServer.mandatoryPicks(forDay, Config.Difficulty)))
	end
	local day = 1
	local tasks = rollTasks(nil, 1)
	local progress: { [string]: string } = {}
	local summaryProviders: { () -> { [string]: any }? } = {}
	local morningChecks: { () -> string? } = {}
	local roundProviders: { RoundProvider } = {}
	local shiftDays: { Shift.DayEntry } = {} -- every finished day of the shift, for its end screen
	local votes: { [number]: boolean } = {} -- PLAY AGAIN by UserId
	local roundId = 0 -- +1 every time a round ends
	local roundOver = false
	local changingDay = false
	local dayEndsAt = 0
	local bedtimeEndsAt = 0
	local bedtimeAnnounced = false
	local bedsOpen = false -- training: the tutorial opened the beds (openBeds)
	local sleepers: { [Player]: BasePart } = {} -- player -> bed
	local occupants: { [BasePart]: Player } = {} -- bed -> player

	local function startTimer()
		if GameMode.tutorial() then
			-- a training shift: the day never ends (no timer on the HUD: DayEndsAt is not published)
			dayEndsAt, bedtimeEndsAt, bedtimeAnnounced = math.huge, math.huge, false
			return
		end
		dayEndsAt = workspace:GetServerTimeNow() + Config.Day.LengthSeconds
		bedtimeEndsAt = dayEndsAt + Config.Day.BedtimeSeconds
		bedtimeAnnounced = false
	end
	startTimer()

	local base = workspace:WaitForChild("Ship", 10)
	local quarters = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("CrewQuarters")
	local beds = DayServer.getBeds(quarters and quarters:FindFirstChild("Props"))
	if #beds == 0 then
		warn("[Day] no beds found in CrewQuarters.Props, the day can't end")
	end
	-- the calendar on the living quarters wall: days survived
	local calendar = quarters and quarters:FindFirstChild("Props") and quarters.Props:FindFirstChild("Calendar")
	local calendarLabel = calendar and calendar:FindFirstChildWhichIsA("TextLabel", true)
	if calendarLabel == nil then
		warn("[Day] no Calendar TextLabel in CrewQuarters.Props, days survived are not shown")
	end
	local corkboard = DayServer.findCorkboard(base)
	local corkGui: SurfaceGui? = nil
	if corkboard then
		corkGui = TaskBoardServer.setup(corkboard)
	else
		warn("[Day] no Corkboard part, tasks are shown only on screen")
	end
	local function drawCorkboard()
		if corkGui then
			TaskBoardServer.draw(corkGui, day, tasks, progress)
		end
	end

	local function publish()
		state:SetAttribute("Day", day)
		state:SetAttribute("MandatoryLeft", DayTasks.mandatoryLeft(tasks))
		local frozen = changingDay or dayEndsAt == math.huge
		state:SetAttribute("DayEndsAt", if frozen then nil else dayEndsAt)
		state:SetAttribute("BedtimeEndsAt", if frozen then nil else bedtimeEndsAt)
		-- training: the timer shows a whole day, standing still (DayCycle.timerText)
		local standing = dayEndsAt == math.huge and not changingDay
		state:SetAttribute("DayFrozenSeconds", if standing then Config.Day.LengthSeconds else nil)
		state:SetAttribute("Tasks", DayCycle.encodeTasks(tasks, progress))
		drawCorkboard()
		if calendarLabel then
			calendarLabel.Text = DayCycle.calendarText(day)
		end
	end

	local function isBedtime(): boolean
		return bedsOpen or DayCycle.phase(workspace:GetServerTimeNow(), dayEndsAt, bedtimeEndsAt) ~= "Work"
	end

	local function rootOf(player: Player): BasePart?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root else nil
	end

	local function getUp(player: Player, standAt: CFrame?)
		local bed = sleepers[player]
		if bed then
			sleepers[player] = nil
			occupants[bed] = nil
		end
		DayServer.markSleeping(player, false)
		local root = rootOf(player)
		if root then
			root.Anchored = false
			local target = standAt or (bed and DayServer.wakeCFrame(bed))
			if target and player.Character then
				player.Character:PivotTo(target)
			end
		end
	end

	local function lieDown(player: Player, bed: BasePart)
		local root = rootOf(player)
		if root == nil or player.Character == nil then
			return
		end
		sleepers[player] = bed
		occupants[bed] = player
		DayServer.markSleeping(player, true)
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		DayServer.leaveSeat(humanoid and humanoid.SeatPart)
		root.Anchored = true
		player.Character:PivotTo(DayServer.lieCFrame(bed))
	end

	local prompts: { [BasePart]: ProximityPrompt } = {}
	local function refreshBed(bed: BasePart)
		local prompt = prompts[bed]
		local occupant = occupants[bed]
		prompt.ActionText = if occupant then "Get up" else "Sleep"
		prompt.ObjectText = if occupant then "Bed (" .. occupant.DisplayName .. ")" else "Bed"
	end

	for _, bed in beds do
		local prompt = bed:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
		prompt.MaxActivationDistance = BED_RANGE
		prompt.RequiresLineOfSight = false
		prompt.Parent = bed
		prompts[bed] = prompt
		refreshBed(bed)

		prompt.Triggered:Connect(function(player: Player)
			local occupant = occupants[bed]
			-- the sleeper is anchored on the bed, so only a nearby awake player needs the range check
			if occupant ~= player then
				local distance = Reach.getDistance(player.Character, bed.Position)
				if distance == nil or distance > BED_RANGE then
					return
				end
			end
			local decision = DayCycle.canLieDown(isBedtime(), occupant, player, sleepers[player] ~= nil, changingDay)
			if decision == "Ok" then
				lieDown(player, bed)
			elseif decision == "GetUp" then
				getUp(player)
			elseif decision == "TooEarly" then
				notice:FireClient(player, "You can sleep when the cycle timer runs out")
			elseif decision == "Occupied" then
				notice:FireClient(player, "This bed is taken")
			end
			refreshBed(bed)
		end)
	end

	local function forget(player: Player)
		local bed = sleepers[player]
		if bed then
			sleepers[player] = nil
			occupants[bed] = nil
			refreshBed(bed)
		end
		DayServer.markSleeping(player, false)
	end
	Players.PlayerRemoving:Connect(forget)
	Players.PlayerAdded:Connect(function(player: Player)
		player.CharacterRemoving:Connect(function()
			forget(player)
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterRemoving:Connect(function()
			forget(player)
		end)
	end

	local function alivePlayers(): { Player }
		local alive = {}
		for _, player in Players:GetPlayers() do
			if Reach.isAlive(player.Character) then
				table.insert(alive, player)
			end
		end
		return alive
	end

	local finishRound: (RoundEnd) -> ()

	local function endDay()
		changingDay = true
		local tiredPlayers = DayCycle.tiredPlayers(alivePlayers(), sleepers)
		local summary: { [string]: any } = DayTasks.summarize(tasks) :: any
		for _, provider in summaryProviders do
			local ok, extra = pcall(provider)
			if ok and type(extra) == "table" then
				for key, value in extra do
					summary[key] = value
				end
			elseif not ok then
				warn("[Day] summary provider failed: " .. tostring(extra))
			end
		end
		local training = GameMode.tutorial()
		if training then
			summary.Training = true -- no optional tasks on the screen
		end
		table.insert(shiftDays, Shift.dayEntry(day, summary, false))
		publish()
		dayEvent:FireAllClients("DayEnd", day, summary)
		if training then
			-- the training ends here: the end-of-day screen stays up with BACK TO LOBBY (TutorialServer),
			-- no next morning (the day stays "changing", so nothing more happens on the station)
			dayEndedEvent:Fire(day)
			return
		end
		task.wait(DayServer.summaryWait(summary, Config.DaySummary, Config.GameOver.Closing.ApproachSeconds)) -- the end-of-day screen with every row

		local lost = DayServer.firstLoss(morningChecks) -- bankrupt: the bail-out window runs here
		if lost then
			finishRound(lost) -- instead of the next morning
			return
		end

		-- wake everyone up next to the beds, healed; players who were awake get the free beds' spots
		local spare = {}
		for _, bed in beds do
			if occupants[bed] == nil then
				table.insert(spare, bed)
			end
		end
		local nextSpare = 0
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				humanoid.Health = humanoid.MaxHealth
				local bed = sleepers[player]
				if bed == nil and #beds > 0 then
					local pool = if #spare > 0 then spare else beds -- more players than beds: share spots
					nextSpare += 1
					bed = pool[(nextSpare - 1) % #pool + 1]
				end
				getUp(player, bed and DayServer.wakeCFrame(bed))
			end
		end
		for sleeper in sleepers do
			DayServer.markSleeping(sleeper, false)
		end
		table.clear(sleepers)
		table.clear(occupants)
		for _, bed in beds do
			refreshBed(bed)
		end

		day += 1
		tasks = rollTasks(DayTasks.ids(tasks), day)
		table.clear(progress)
		startTimer()
		changingDay = false
		publish()
		-- missed bedtime: slower and no sprint at the start of the new day (only those still here).
		-- Before dayStarted, so its listeners see who is Tired (TiredUntil) = who did not sleep.
		if tired then
			for _, player in tiredPlayers do
				if player.Parent == Players then
					tired.makeTired(player, Config.Tired.Seconds)
				end
			end
		end
		dayEvent:FireAllClients("DayStart", day)
		dayStartedEvent:Fire(day)
		for _, player in tiredPlayers do
			if player.Parent == Players and tired then
				notice:FireClient(player, "You did not sleep: you are Tired")
			end
		end
	end

	local function userIds(): { number }
		local ids = {}
		for _, player in Players:GetPlayers() do
			table.insert(ids, player.UserId)
		end
		return ids
	end
	local function publishVotes()
		local ids = userIds()
		state:SetAttribute("PlayAgainVotes", if roundOver then Shift.countVotes(votes, ids) else nil)
		state:SetAttribute("PlayAgainNeeded", if roundOver then #ids else nil)
	end

	-- The shift is over (changingDay is already true): the end screen, then a new round from day 1
	-- (everyone pressed PLAY AGAIN), or everyone to the lobby first (the time ran out).
	finishRound = function(reason: RoundEnd)
		roundId += 1
		roundOver = true
		table.clear(votes)
		for sleeper in sleepers do
			DayServer.markSleeping(sleeper, false) -- no lullaby over the end-of-shift screen
		end
		local survived = Shift.daysSurvived(day, reason)
		local distance = DayServer.roundResult(reason, day, {}, state:GetAttribute("Distance"), nil).Distance
		local days = table.clone(shiftDays)
		if reason ~= "Bankrupt" then -- bankrupt: that day was finished (it is in shiftDays already)
			-- the day it was lost on (its money is never paid: no closeDay)
			local partial: { [string]: any } = DayTasks.summarize(tasks) :: any
			partial.Energy = state:GetAttribute("EnergyToday")
			partial.Quota = state:GetAttribute("Quota")
			table.insert(days, Shift.dayEntry(day, partial, true))
		end
		local extras: { [Player]: { [string]: any } } = {}
		for _, provider in roundProviders do
			local ok, perPlayer = pcall(provider, survived, reason, distance)
			if ok and type(perPlayer) == "table" then
				for player, fields in perPlayer do
					extras[player] = extras[player] or {}
					for key, value in fields do
						extras[player][key] = value
					end
				end
			elseif not ok then
				warn("[Day] round provider failed: " .. tostring(perPlayer))
			end
		end

		-- the game-over scene, then TOTAL DISTANCE + gap + money + record appear one by one, then the
		-- time to choose
		local intro = GameOverScene.introSeconds(Config.GameOver, reason)
		local endsAt = Shift.endsAt(workspace:GetServerTimeNow(), 4, intro, Config.Shift)
		publish()
		state:SetAttribute("RoundOver", true) -- CrewServer allows "Exit to lobby" only now
		state:SetAttribute("RoundOverEndsAt", endsAt)
		publishVotes()
		for _, player in Players:GetPlayers() do
			dayEvent:FireClient(player, "RoundOver", day, DayServer.roundResult(reason, day, days, distance, extras[player]))
		end

		local everyoneAgain = false
		while workspace:GetServerTimeNow() < endsAt do
			local ids = userIds()
			if #ids == 0 then
				break -- everyone left: the server closes
			end
			if Shift.allVoted(votes, ids) then
				everyoneAgain = true
				break
			end
			publishVotes() -- someone left: fewer needed
			task.wait(0.25)
		end
		if not everyoneAgain and lobby and #userIds() > 0 then
			local ok, err = pcall(lobby.sendAll)
			if not ok then
				warn("[Day] sending everyone to the lobby failed: " .. tostring(err))
			end
		end

		for sleeper in sleepers do
			DayServer.markSleeping(sleeper, false)
		end
		table.clear(sleepers)
		table.clear(occupants)
		for _, bed in beds do
			refreshBed(bed)
		end
		for _, player in Players:GetPlayers() do
			task.spawn(function()
				local ok, err = pcall(function()
					player:LoadCharacter()
				end)
				if not ok then
					warn("[Day] could not respawn " .. player.Name .. ": " .. tostring(err))
				end
			end)
		end

		day = 1
		tasks = rollTasks(nil, 1)
		table.clear(progress)
		table.clear(shiftDays)
		table.clear(votes)
		if tired then
			tired.clearTired()
		end
		startTimer()
		roundOver = false
		changingDay = false
		state:SetAttribute("RoundOver", nil)
		state:SetAttribute("RoundOverEndsAt", nil)
		publishVotes()
		publish()
		dayEvent:FireAllClients("DayStart", day)
		dayStartedEvent:Fire(day)
	end

	-- A lost shift (meltdown, everyone dead, out of fuel).
	local function endRound(reason: RoundEnd?)
		local myRound = roundId
		local alreadyOver = roundOver
		while changingDay do -- a day change already in progress finishes first
			task.wait(0.1)
		end
		if alreadyOver or roundId ~= myRound then
			return -- a round ended meanwhile (e.g. the shift was won): the new one goes on
		end
		changingDay = true
		finishRound(reason or "Meltdown")
	end

	-- PLAY AGAIN: only during the end screen, once per player (checked here, not on the client)
	local shiftEvent = ReplicatedStorage.Remotes.ShiftEvent :: RemoteEvent
	RemoteGuard.connect(shiftEvent, function(player: Player, action: any)
		if action ~= "PlayAgain" or not roundOver or votes[player.UserId] then
			return
		end
		votes[player.UserId] = true
		publishVotes()
	end)

	task.spawn(function()
		while true do
			task.wait(LOOP_INTERVAL)
			if not changingDay then
				local now = workspace:GetServerTimeNow()
				if bedsOpen or DayCycle.phase(now, dayEndsAt, bedtimeEndsAt) ~= "Work" then
					if not bedtimeAnnounced and not bedsOpen then -- training: the tutorial says it
						bedtimeAnnounced = true
						notice:FireAllClients(
							string.format("The cycle is over! Go to bed (%d s)", Config.Day.BedtimeSeconds)
						)
					end
					local alive = alivePlayers()
					local sleeping = 0
					for _, player in alive do
						if sleepers[player] then
							sleeping += 1
						end
					end
					if DayCycle.shouldEndDay(sleeping, #alive, now, bedtimeEndsAt) then
						endDay()
					end
				end
			end
		end
	end)

	-- Studio only: try the end of a day without waiting for it
	-- (execute_luau: ServerStorage.DayStudioSkip:Invoke(100) = the day ends in 100 s)
	if RunService:IsStudio() and not GameMode.tutorial() then
		local skip = Instance.new("BindableFunction")
		skip.Name = "DayStudioSkip"
		skip.OnInvoke = function(secondsLeft: number): string
			if changingDay then
				return "the cycle is changing"
			end
			dayEndsAt, bedtimeEndsAt = DayServer.skipTimes(workspace:GetServerTimeNow(), secondsLeft, Config.Day.BedtimeSeconds)
			bedtimeAnnounced = false
			publish()
			return "ok"
		end
		skip.Parent = game:GetService("ServerStorage")
	end

	publish()

	local function completeTask(id: string, player: Player?)
		if changingDay then
			return
		end
		local name = if player then player.DisplayName else nil
		if DayTasks.complete(tasks, id, name) then
			publish()
			for _, task in tasks do
				if task.Id == id then
					local reward = DayTasks.rewardOf(tasks, task.Id)
					notice:FireAllClients(DayTasks.doneText(task.Title, name, reward))
					taskDoneEvent:Fire(task.Mandatory, player, task.Id, reward)
				end
			end
		end
	end

	local function addTask(def: DayTasks.Definition): boolean
		if changingDay or not DayTasks.add(tasks, def) then
			return false
		end
		publish()
		notice:FireAllClients("New task: " .. def.Title)
		return true
	end

	return {
		completeTask = completeTask,
		addTask = addTask,
		missedFine = function(): number
			return DayTasks.missedFine(tasks)
		end,
		setProgress = function(id: string, text: string?)
			if progress[id] == text then
				return
			end
			progress[id] = text
			state:SetAttribute("Tasks", DayCycle.encodeTasks(tasks, progress))
			drawCorkboard()
		end,
		onDayEnding = function(provider: () -> { [string]: any }?)
			table.insert(summaryProviders, provider)
		end,
		onBeforeMorning = function(check: () -> string?)
			table.insert(morningChecks, check)
		end,
		isRunning = function(): boolean
			return not changingDay
		end,
		endRound = endRound,
		onRoundEnding = function(provider: RoundProvider)
			table.insert(roundProviders, provider)
		end,
		isRoundOver = function(): boolean
			return roundOver
		end,
		dayStarted = dayStartedEvent.Event,
		taskDone = taskDoneEvent.Event,
		getDay = function(): number
			return day
		end,
		openBeds = function()
			if GameMode.tutorial() then -- a real shift opens the beds only when the timer runs out
				bedsOpen = true
			end
		end,
		dayEnded = dayEndedEvent.Event,
	}
end

return DayServer
