--!strict
-- Power Money on the server. Counts the energy the reactor sells to the grid (nothing during a
-- blackout), completes the "ProduceEnergy" task when the quota is reached, pays the reward of a
-- finished optional day task at once, adds the earnings and fines (missed quota, missed mandatory
-- tasks) to the day summary in the evening and pays the team the next morning.
-- Bankrupt (the fines bigger than the money + earnings, Economy.debt): before the next morning the
-- bail-out window (runBailout, Shared.Bankruptcy) gives Config.Economy.BailoutSeconds to pay the
-- debt off with Robux team money, else the shift is lost ("Bankrupt").
-- Rules and numbers: Shared.Economy and Config.Economy.
-- The same energy moves the ship away from Earth (Shared.Flight, user 2026-12-10): the quota stays MJ
-- inside, players see km (the task's progress, Distance). No energy in a blackout: the ship stands.
-- Planets on the route (Config.Flight.Planets): a notice to everyone when one is passed; past it the
-- ship is faster. Players see honest km: what was really flown, and a plan that grows past a planet.
--
-- Replicated to clients as attributes of ReplicatedStorage.DayState (clients only read them):
--   Money (team balance), EarnedToday (paid next morning), EnergyToday, Quota (MJ),
--   Distance (km from Earth this mission), CycleDistance (km this cycle),
--   FineTonight (the fine if the day ended now: the forecast under the money, the bankrupt window),
--   Debt and BailoutEndsAt (server time) while the station is bankrupt; DebtPaid after a part is paid

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bankruptcy = require(ReplicatedStorage.Shared.Bankruptcy)
local Config = require(ReplicatedStorage.Shared.Config)
local Difficulty = require(ReplicatedStorage.Shared.Difficulty)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Flight = require(ReplicatedStorage.Shared.Flight)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Storm = require(ReplicatedStorage.Shared.Storm)

local QUOTA_TASK = "ProduceEnergy"

export type DayApi = {
	completeTask: (string, Player?) -> (),
	setProgress: (string, string?) -> (),
	onDayEnding: (() -> { [string]: any }?) -> (),
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
	taskDone: RBXScriptSignal, -- (mandatory, player?, taskId, reward)
	missedFine: () -> number,
	onBeforeMorning: (() -> string?) -> (), -- may yield; a reason ends the shift instead of a morning
}

local EconomyServer = {}

export type Api = {
	money: () -> number,
	spend: (number) -> boolean,
	earn: (number) -> boolean,
	gift: (number) -> boolean,
	isBailout: () -> boolean, -- the bankrupt window is open (team money from Robux comes at once)
	moneyByMorning: () -> number, -- balance + the day's earnings - the fine so far (Economy.moneyByMorning)
	distance: () -> number, -- km from Earth this mission
}

-- What the bail-out window needs (passed in, so it is testable with a fake clock).
export type BailoutDeps = {
	seconds: number, -- Config.Economy.BailoutSeconds
	debt: () -> number, -- Economy.debt right now (goes down with team money)
	now: () -> number,
	wait: (number) -> (),
	opened: (number, number) -> (), -- (endsAt, debt): show the window
	changed: (number) -> (), -- (debt) every check while it is open
	closed: () -> (), -- hide it (paid or not)
	restarted: ((number, number) -> ())?, -- (endsAt, paid so far): a part was paid, the time starts again
}

local BAILOUT_STEP = 0.25

-- The bankrupt window before the next morning. No debt: returns nil at once. Otherwise waits up to
-- `seconds` for the debt to be paid off: nil (the morning comes) or "Bankrupt" (the shift is lost).
-- A broken callback never keeps the window open or ends the shift by itself.
function EconomyServer.runBailout(deps: BailoutDeps): "Bankrupt"?
	local function call(fn: (...any) -> (), ...: any)
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("[Economy] bail-out: " .. tostring(err))
		end
	end
	local debt = deps.debt()
	if Bankruptcy.status(debt, 0, math.huge) == "Paid" then
		return nil
	end
	local endsAt = deps.now() + deps.seconds
	call(deps.opened, endsAt, debt)
	local startDebt = debt
	local status = Bankruptcy.status(debt, deps.now(), endsAt)
	while status == "Waiting" do
		deps.wait(math.min(BAILOUT_STEP, math.max(0, endsAt - deps.now())))
		local before = debt
		debt = deps.debt()
		local newEnd = Bankruptcy.restartEndsAt(before, debt, deps.now(), endsAt, deps.seconds)
		if newEnd ~= endsAt then
			endsAt = newEnd
			if deps.restarted then
				call(deps.restarted, endsAt, startDebt - debt)
			end
		end
		call(deps.changed, debt)
		status = Bankruptcy.status(debt, deps.now(), endsAt)
	end
	call(deps.closed)
	return if status == "Bankrupt" then "Bankrupt" else nil
end

export type MorningNotice = { Text: string, Delay: number, Seconds: number? }

-- The morning's notices: what was paid (paidText, nil if nothing), then a new tier of difficulty
-- (Shared.Difficulty, user 2026-12-07). Notices replace each other, so the tier comes NoticeDelaySeconds
-- later and stays NoticeSeconds.
-- flight: Config.Flight (the new tier's plan in km)
function EconomyServer.morningNotices(newDay: number, paidText: string?, difficulty: any, flight: any?, distance: number?): { MorningNotice }
	local list: { MorningNotice } = {}
	if paidText then
		table.insert(list, { Text = paidText, Delay = 0 })
	end
	local tier = Difficulty.morningText(newDay, difficulty, flight, distance)
	if tier then
		table.insert(list, { Text = tier, Delay = if paidText then difficulty.NoticeDelaySeconds else 0, Seconds = difficulty.NoticeSeconds })
	end
	return list
end

-- The day's summary for the end-of-day screen: a copy (the pending day stays as it is) marked
-- Bankrupt when the evening leaves a debt (user, 2026-12-07: then no end-of-day screen, straight to
-- the station's gate with the bail-out window). Training has no bankruptcy.
-- With the flight: the mission's and the cycle's distance for the route row, the plan in km for the
-- quota row (flightCfg: Config.Flight).
function EconomyServer.daySummary(summary: { [string]: any }, debt: number, training: boolean, flight: Flight.State?, flightCfg: any?): { [string]: any }
	local out = table.clone(summary)
	out.Bankrupt = not training and debt > 0
	if flight then
		out.Distance = flight.Distance
		out.CycleDistance = flight.CycleDistance
		out.PlanDistance = Flight.planKm(flight, summary.Energy, summary.Quota, flightCfg)
	end
	return out
end

-- The quota task's progress: "120,000 / 350,000 km": the km really flown this cycle / the plan
-- (Flight.planKm: past a planet the missing energy gives more km, so the plan grows).
function EconomyServer.progressText(state: Economy.State, flight: Flight.State, flightCfg: any): string
	return Flight.progressText(flight.CycleDistance, Flight.planKm(flight, state.Energy, state.Quota, flightCfg))
end

-- The engine's energy (MJ) for flying in dt seconds, from FacilityState: none in a blackout, less while
-- the shields are up (stormCfg: Config.Storm).
function EconomyServer.tickEnergy(facility: Instance, dt: number, stormCfg: any): number
	local energy = Economy.energyStep(facility:GetAttribute("Power"), dt, facility:GetAttribute("Blackout") == true)
	return energy * Storm.thrustShare(facility:GetAttribute("ShieldsUp"), stormCfg)
end

-- One tick's energy (MJ): into the day's quota and into the ship's distance; after the evening (the
-- day closed) neither. Returns the km added.
function EconomyServer.addEnergy(state: Economy.State, flight: Flight.State, energy: number, flightCfg: any): number
	if state.Pending ~= nil then
		return 0
	end
	if not Economy.quotaMet(state) then
		flight.PlanKm = Flight.planKm(flight, state.Energy, state.Quota, flightCfg) -- kept once it is met
	end
	Economy.addEnergy(state, energy)
	return Flight.addEnergy(flight, energy, flightCfg)
end

-- The flight at the morning of `newDay`: day 1 is a new mission (back at Earth), else a new cycle.
function EconomyServer.morningFlight(flight: Flight.State, newDay: number): Flight.State
	if newDay <= 1 then
		return Flight.newState()
	end
	Flight.startCycle(flight)
	return flight
end

function EconomyServer.start(day: DayApi): Api
	local cfg = Config.Economy
	local dayState = ReplicatedStorage.DayState
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local rng = Random.new()

	local state = Economy.newState(cfg)
	local flight = Flight.newState()
	if GameMode.tutorial() then
		state.Quota = Config.Tutorial.Quota -- training: a small quota that fills during the missions
	end
	local quotaDone = false
	local bailout = false
	local training = GameMode.tutorial()

	local function publish()
		dayState:SetAttribute("Money", state.Money)
		dayState:SetAttribute("EarnedToday", Economy.earnedToday(state, cfg))
		dayState:SetAttribute("EnergyToday", state.Energy)
		dayState:SetAttribute("Quota", state.Quota)
		dayState:SetAttribute("Distance", flight.Distance)
		dayState:SetAttribute("CycleDistance", flight.CycleDistance)
		-- the training has no bankruptcy: no fine forecast there
		dayState:SetAttribute("FineTonight", if training then nil else Economy.fineNow(state, cfg, day.missedFine()))
		day.setProgress(QUOTA_TASK, EconomyServer.progressText(state, flight, Config.Flight))
	end

	day.onDayEnding(function()
		local summary = Economy.closeDay(state, cfg, day.missedFine())
		publish()
		return EconomyServer.daySummary(summary :: any, Economy.debt(state), training, flight, Config.Flight)
	end)

	-- bankrupt: the window before the next morning (the training has no next morning)
	day.onBeforeMorning(function(): string?
		if GameMode.tutorial() then
			return nil
		end
		return EconomyServer.runBailout({
			seconds = cfg.BailoutSeconds,
			debt = function(): number
				return Economy.debt(state)
			end,
			now = function(): number
				return workspace:GetServerTimeNow()
			end,
			wait = function(dt: number)
				task.wait(dt)
			end,
			opened = function(endsAt: number, debt: number)
				bailout = true
				dayState:SetAttribute("Debt", debt)
				dayState:SetAttribute("BailoutEndsAt", endsAt)
				notice:FireAllClients(Bankruptcy.noticeText(debt, cfg.BailoutSeconds))
			end,
			changed = function(debt: number)
				dayState:SetAttribute("Debt", debt)
			end,
			restarted = function(endsAt: number, paid: number)
				dayState:SetAttribute("BailoutEndsAt", endsAt) -- a part paid: 20 s again to buy the rest
				dayState:SetAttribute("DebtPaid", paid)
			end,
			closed = function()
				bailout = false
				local paid = Economy.debt(state) <= 0
				dayState:SetAttribute("Debt", nil)
				dayState:SetAttribute("DebtPaid", nil)
				dayState:SetAttribute("BailoutEndsAt", nil)
				if paid then
					notice:FireAllClients(Bankruptcy.paidText())
				end
			end,
		})
	end)

	day.dayStarted:Connect(function(newDay: number)
		local paid = Economy.startDay(state, newDay, rng:NextNumber(), cfg)
		flight = EconomyServer.morningFlight(flight, newDay)
		quotaDone = false
		publish()
		local paidText = if paid then Economy.morningText(newDay, paid) else nil
		for _, n in EconomyServer.morningNotices(newDay, paidText, cfg.Difficulty, Config.Flight, flight.Distance) do
			task.delay(n.Delay, function()
				notice:FireAllClients(n.Text, n.Seconds)
			end)
		end
	end)

	-- an optional day task pays its reward at once (DayServer's notice already says how much)
	day.taskDone:Connect(function(_mandatory: boolean, _player: Player?, _taskId: string, reward: number?)
		if Economy.reward(state, reward) then
			publish()
		end
	end)

	publish()

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(cfg.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			if day.isRunning() then
				local before = flight.Distance
				EconomyServer.addEnergy(state, flight, EconomyServer.tickEnergy(facility, dt, Config.Storm), Config.Flight)
				for _, text in Flight.flybyTexts(before, flight.Distance, Config.Flight) do
					notice:FireAllClients(text) -- a planet passed: the ship is faster from now on
				end
				if not quotaDone and Economy.quotaMet(state) then
					quotaDone = true
					day.completeTask(QUOTA_TASK, nil)
				end
				publish()
			end
		end
	end)

	return {
		-- the team's balance right now
		money = function(): number
			return state.Money
		end,
		-- adds money from outside the reactor (selling sealed waste); false for a bad amount
		earn = function(amount: number): boolean
			local ok = Economy.earn(state, amount)
			if ok then
				publish()
			end
			return ok
		end,
		-- money from the Robux shop: the balance only, not the day's report
		gift = function(amount: number): boolean
			local ok = Economy.gift(state, amount)
			if ok then
				publish()
			end
			return ok
		end,
		isBailout = function(): boolean
			return bailout
		end,
		moneyByMorning = function(): number
			return Economy.moneyByMorning(state, cfg, day.missedFine())
		end,
		distance = function(): number
			return flight.Distance
		end,
		-- takes money (e.g. an order); false and nothing taken without enough of it
		spend = function(amount: number): boolean
			local ok = Economy.spend(state, amount)
			if ok then
				publish()
			end
			return ok
		end,
	}
end

return EconomyServer
