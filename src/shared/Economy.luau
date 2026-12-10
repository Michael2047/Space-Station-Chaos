--!strict
-- Power Money: the reactor's energy is sold to the grid, the team shares one wallet.
-- Pure logic, no services; all numbers come from Config.Economy, random rolls are passed in.
--
-- Over a round: newState -> addEnergy (every tick) -> closeDay (evening: count earnings and fine)
--   -> startDay (morning: pay out, raise the quota) -> ...
-- Energy is in MJ (1 MW for 1 s = 1 MJ), shown to players as GJ.

-- Sales: money from selling sealed waste that day; Bonus: rewards for optional day tasks. Both are in
-- the balance already (earn, reward); the summary only reports them for the end-of-day screen.
-- Fine: the whole fine (missed quota + missed mandatory tasks); TaskFine: the tasks' part of it.
export type Summary = {
	Energy: number,
	Quota: number,
	Earned: number,
	Fine: number,
	TaskFine: number,
	Sales: number,
	Bonus: number,
}
export type Paid = { Earned: number, Fine: number, TaskFine: number, Net: number }
export type State = {
	Money: number, -- the team's balance
	Energy: number, -- MJ produced today
	Quota: number, -- MJ the team must produce today
	Sales: number, -- money from outside the reactor today (earn)
	Bonus: number, -- rewards for optional day tasks today (reward)
	Pending: Summary?, -- the closed day, paid out next morning
}

local Difficulty = require(script.Parent.Difficulty)
local Economy = {}

local EPSILON = 1e-9 -- guards against float rounding like 0.99999999 money

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function number(value: any): number
	return if isFinite(value) then value else 0
end

-- Energy (MJ) delivered in dt seconds. Nothing during a blackout: the grid is disconnected.
function Economy.energyStep(power: any, dt: any, blackout: boolean): number
	if blackout or not isFinite(power) or not isFinite(dt) or power <= 0 or dt <= 0 then
		return 0
	end
	return power * dt
end

-- Whole Power Money for an amount of energy, rounded down.
function Economy.moneyFor(energy: any, cfg: any): number
	local e = number(energy)
	if e <= 0 then
		return 0
	end
	return math.floor(e * cfg.MoneyPerMegajoule + EPSILON)
end

-- Fine for a missed quota: the money value of the missing energy times ShortfallFineMultiplier.
function Economy.fine(energy: any, quota: number, cfg: any): number
	local shortfall = quota - math.max(0, number(energy))
	if shortfall <= 0 then
		return 0
	end
	return math.ceil(shortfall * cfg.MoneyPerMegajoule * cfg.ShortfallFineMultiplier - EPSILON)
end

-- Morning payout: earnings minus the fine; the balance never goes below 0.
function Economy.payout(balance: any, earned: any, fine: any): number
	return math.max(0, number(balance) + number(earned) - number(fine))
end

function Economy.formatEnergy(energy: any): string
	if not isFinite(energy) then
		return "-- GJ"
	end
	return string.format("%.1f GJ", energy / 1000)
end

function Economy.formatMoney(amount: any): string
	if not isFinite(amount) then
		return "--"
	end
	local text = tostring(math.floor(amount))
	local sign, digits = text:match("^(-?)(%d+)$")
	if digits == nil then
		return text
	end
	local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if grouped:sub(1, 1) == "," then
		grouped = grouped:sub(2)
	end
	return sign .. grouped
end

-- "12.3 / 35.0 GJ": next to the quota task on the corkboard.
function Economy.progressText(energy: any, quota: any): string
	local done = (Economy.formatEnergy(energy):gsub(" GJ$", ""))
	return done .. " / " .. Economy.formatEnergy(quota)
end

function Economy.newState(cfg: any): State
	return { Money = cfg.StartMoney, Energy = 0, Quota = Difficulty.tier(1, cfg.Difficulty).Quota, Sales = 0, Bonus = 0, Pending = nil }
end

-- Adds produced energy; ignored once the day is closed (day change screen).
function Economy.addEnergy(state: State, energy: any)
	if state.Pending ~= nil then
		return
	end
	local e = number(energy)
	if e > 0 then
		state.Energy += e
	end
end

-- The ordering terminal takes money; false (and nothing changes) without enough of it.
function Economy.spend(state: State, amount: any): boolean
	if not isFinite(amount) or amount <= 0 or amount > state.Money then
		return false
	end
	state.Money -= amount
	return true
end

-- Money from outside the reactor (selling sealed waste); false and nothing added for a bad amount.
function Economy.earn(state: State, amount: any): boolean
	if not isFinite(amount) or amount <= 0 then
		return false
	end
	state.Money += amount
	state.Sales += amount
	return true
end

-- A finished optional day task pays at once (DayTasks Reward); false and nothing added for a bad amount.
function Economy.reward(state: State, amount: any): boolean
	if not isFinite(amount) or amount <= 0 then
		return false
	end
	state.Money += amount
	state.Bonus += amount
	return true
end

-- Money from outside the game (the Robux shop's team money): the balance only, not the day's report.
function Economy.gift(state: State, amount: any): boolean
	if not isFinite(amount) or amount <= 0 then
		return false
	end
	state.Money += amount
	return true
end

-- After closeDay: how much the morning payout would go below 0 (the fine minus the money and the
-- day's earnings). More than 0: the station is bankrupt (Shared.Bankruptcy). Team money from the
-- Robux shop (gift) brings it down.
function Economy.debt(state: State): number
	local pending = state.Pending
	if pending == nil or not isFinite(pending.Fine) or not isFinite(pending.Earned) then
		return 0
	end
	local gap = pending.Fine - pending.Earned - number(state.Money)
	return if gap > 0 then math.ceil(gap - EPSILON) else 0
end

-- The whole fine if the day ended right now (the missed quota + taskFine: DayTasks.missedFine);
-- after the evening: the closed day's fine.
function Economy.fineNow(state: State, cfg: any, taskFine: any?): number
	if state.Pending ~= nil then
		return number(state.Pending.Fine)
	end
	local tasks = number(taskFine)
	tasks = if tasks > 0 then math.ceil(tasks - EPSILON) else 0
	return Economy.fine(state.Energy, state.Quota, cfg) + tasks
end

-- What the team will have next morning: the balance + the day's earnings - the fine if the day
-- ended now (after the evening: the closed day's). May be below 0 (then bankruptcy comes first).
-- The out-of-fuel check counts this money (user, 2026-12-10).
function Economy.moneyByMorning(state: State, cfg: any, taskFine: any?): number
	local pending = state.Pending
	local earned = if pending ~= nil then number(pending.Earned) else Economy.earnedToday(state, cfg)
	return number(state.Money) + earned - Economy.fineNow(state, cfg, taskFine)
end

export type ForecastMood = "Normal" | "Fine" | "Bankrupt"

-- The line under the team's money (user, 2026-12-07): without fines the day's pay as before; with
-- fines what is left tonight (money + earned - fine). Mood: Bankrupt when that goes below 0 within
-- the last alarmSeconds of the day (secondsLeft unknown: the alarm too), calm (Normal) before that.
function Economy.forecastText(money: any, earned: any, fine: any, secondsLeft: any?, alarmSeconds: number?): (string, ForecastMood)
	local e, f = math.max(0, number(earned)), math.max(0, number(fine))
	if f <= 0 then
		return "+" .. Economy.formatMoney(e) .. " today (paid in the morning)", "Normal"
	end
	local left = number(money) + e - f
	local text = string.format("This cycle: +%s - fines %s = %s", Economy.formatMoney(e), Economy.formatMoney(f), Economy.formatMoney(left))
	if left >= 0 then
		return text, "Fine"
	end
	local early = isFinite(secondsLeft) and alarmSeconds ~= nil and secondsLeft > alarmSeconds
	return text, if early then "Normal" else "Bankrupt"
end

function Economy.quotaMet(state: State): boolean
	return state.Energy >= state.Quota
end

function Economy.earnedToday(state: State, cfg: any): number
	return Economy.moneyFor(state.Energy, cfg)
end

-- Evening: counts the day's earnings and fine (taskFine: DayTasks.missedFine). The money is paid
-- next morning in startDay.
function Economy.closeDay(state: State, cfg: any, taskFine: any?): Summary
	local tasks = number(taskFine)
	tasks = if tasks > 0 then math.ceil(tasks - EPSILON) else 0
	local summary = {
		Energy = state.Energy,
		Quota = state.Quota,
		Earned = Economy.moneyFor(state.Energy, cfg),
		Fine = Economy.fine(state.Energy, state.Quota, cfg) + tasks,
		TaskFine = tasks,
		Sales = state.Sales,
		Bonus = state.Bonus,
	}
	state.Pending = summary
	return summary
end

-- Morning of `day`. Day 1 is a new round: everything starts over (returns nil).
-- Otherwise pays the closed day (returns what was paid, nil if no day was closed), sets the day's
-- quota from its tier of difficulty (Shared.Difficulty, roll 0..1: +-QuotaSpread) and starts
-- counting energy from 0.
function Economy.startDay(state: State, day: number, roll: any, cfg: any): Paid?
	if day <= 1 then
		local fresh = Economy.newState(cfg)
		state.Money, state.Energy, state.Quota, state.Pending = fresh.Money, fresh.Energy, fresh.Quota, nil
		state.Sales = 0
		state.Bonus = 0
		return nil
	end
	local paid: Paid? = nil
	local pending = state.Pending
	if pending then
		local before = state.Money
		state.Money = Economy.payout(before, pending.Earned, pending.Fine)
		paid = { Earned = pending.Earned, Fine = pending.Fine, TaskFine = pending.TaskFine, Net = state.Money - before }
	end
	state.Quota = Difficulty.quota(day, roll, cfg.Difficulty, cfg.QuotaRounding)
	state.Energy = 0
	state.Sales = 0
	state.Bonus = 0
	state.Pending = nil
	return paid
end

-- The morning notice when the closed day is paid: "Day 3: +400 Power Money, fine -100 for missed tasks".
function Economy.morningText(day: number, paid: Paid): string
	local text = string.format("Cycle %d: +%s Credits", day, Economy.formatMoney(paid.Earned))
	local fine = number(paid.Fine)
	if fine > 0 then
		local tasks = number(paid.TaskFine)
		local reason = if tasks <= 0 then "the missed quota" elseif tasks >= fine then "missed tasks" else "the missed quota and tasks"
		text ..= string.format(", fine -%s for %s", Economy.formatMoney(fine), reason)
	end
	return text
end

return Economy
