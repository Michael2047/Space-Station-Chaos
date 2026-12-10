--!strict
-- The day's task list (mandatory + optional). Pure logic, no services.
-- Every morning roll picks the day's list: the fixed tasks + random picks from the mandatory and
-- optional pools (Config.Tasks). Reward: Power Money paid when the task is done (optional tasks);
-- Fine: taken next morning when it is still not done (mandatory tasks except the quota).

export type Definition = { Id: string, Title: string, Mandatory: boolean, Reward: number?, Fine: number? }
export type Task = {
	Id: string,
	Title: string,
	Mandatory: boolean,
	Done: boolean,
	DoneBy: string?,
	Reward: number?,
	Fine: number?,
}
export type Summary = { MandatoryDone: number, MandatoryTotal: number, OptionalDone: number, OptionalTotal: number }
-- Config.Tasks: what roll reads
export type RollConfig = {
	Fixed: { Definition }?,
	MandatoryPool: { Definition }?,
	OptionalPool: { Definition }?,
	MandatoryPicks: number?,
	OptionalPicks: number?,
}

local DayTasks = {}

local function money(value: any): number
	return if type(value) == "number" and value == value and value > 0 and value ~= math.huge then value else 0
end

local function fromDefinition(def: Definition): Task
	return {
		Id = def.Id,
		Title = def.Title,
		Mandatory = def.Mandatory,
		Done = false,
		DoneBy = nil,
		Reward = def.Reward,
		Fine = def.Fine,
	}
end

function DayTasks.newDay(definitions: { Definition }): { Task }
	local tasks, ids = {}, {}
	for i, def in definitions do
		assert(not ids[def.Id], "duplicate task id " .. tostring(def.Id))
		ids[def.Id] = true
		tasks[i] = fromDefinition(def)
	end
	return tasks
end

-- Adds a task that appears during the day (e.g. when the servers break). false if it is already there.
function DayTasks.add(tasks: { Task }, def: Definition): boolean
	for _, task in tasks do
		if task.Id == def.Id then
			return false
		end
	end
	table.insert(tasks, fromDefinition(def))
	return true
end

-- `count` definitions from `pool` at random (rng: a Random), kept in the pool's order. Tasks in
-- `avoid` (yesterday's) are taken only when the others are not enough.
local function pick(pool: { Definition }?, count: any, rng: Random, avoid: { [string]: boolean }?): { Definition }
	local n = if type(count) == "number" and count == count then math.floor(count) else 0
	if pool == nil or n <= 0 then
		return {}
	end
	local fresh, old = {}, {}
	for i, def in pool do
		table.insert(if avoid and avoid[def.Id] then old else fresh, i)
	end
	local chosen: { number } = {}
	for _, group in { fresh, old } do
		while #chosen < n and #group > 0 do
			table.insert(chosen, table.remove(group, rng:NextInteger(1, #group)) :: number)
		end
	end
	table.sort(chosen)
	local defs = {}
	for _, i in chosen do
		table.insert(defs, pool[i])
	end
	return defs
end

-- The day's definitions: cfg.Fixed, then MandatoryPicks from MandatoryPool, then OptionalPicks from
-- OptionalPool. avoid = yesterday's task ids, so two days in a row differ when the pool allows.
-- mandatoryPicks: instead of cfg.MandatoryPicks (the tier of difficulty's, Shared.Difficulty).
function DayTasks.roll(cfg: RollConfig, rng: Random, avoid: { [string]: boolean }?, mandatoryPicks: number?): { Definition }
	local defs = {}
	for _, def in cfg.Fixed or {} do
		table.insert(defs, def)
	end
	for _, def in pick(cfg.MandatoryPool, mandatoryPicks or cfg.MandatoryPicks, rng, avoid) do
		table.insert(defs, def)
	end
	for _, def in pick(cfg.OptionalPool, cfg.OptionalPicks, rng, avoid) do
		table.insert(defs, def)
	end
	return defs
end

-- The definitions of these ids, in the list's order, from Fixed and both pools (the training's
-- fixed day: Config.Tutorial.Tasks). Unknown ids and repeats are skipped.
function DayTasks.pick(cfg: RollConfig, ids: { string }): { Definition }
	local byId: { [string]: Definition } = {}
	for _, list in { cfg.Fixed or {}, cfg.MandatoryPool or {}, cfg.OptionalPool or {} } do
		for _, def in list do
			byId[def.Id] = def
		end
	end
	local defs, taken = {}, {}
	for _, id in ids do
		local def = byId[id]
		if def and not taken[id] then
			taken[id] = true
			table.insert(defs, def)
		end
	end
	return defs
end

-- The ids of a day's tasks (tomorrow's roll avoids them).
function DayTasks.ids(tasks: { Task }): { [string]: boolean }
	local ids = {}
	for _, task in tasks do
		ids[task.Id] = true
	end
	return ids
end

-- Power Money for finishing the task `id` (0 without a reward or for an unknown task).
function DayTasks.rewardOf(tasks: { Task }, id: any): number
	for _, task in tasks do
		if task.Id == id then
			return money(task.Reward)
		end
	end
	return 0
end

-- The fine for the tasks still not done (evening).
function DayTasks.missedFine(tasks: { Task }): number
	local total = 0
	for _, task in tasks do
		if not task.Done then
			total += money(task.Fine)
		end
	end
	return total
end

-- The notice everyone sees when a task is done: "Task done: Mop up a puddle (Bob) +40 Power Money".
function DayTasks.doneText(title: string, playerName: string?, reward: number): string
	local text = "Task done: " .. title
	if playerName then
		text ..= " (" .. playerName .. ")"
	end
	if money(reward) > 0 then
		text ..= string.format(" +%d Power Money", math.floor(reward))
	end
	return text
end

-- The day task an action of another system finishes (Config.Tasks.ActionTasks, e.g. Rod), or nil.
function DayTasks.forAction(map: { [string]: string }?, action: any): string?
	if map == nil or type(action) ~= "string" then
		return nil
	end
	return map[action]
end

-- Returns true only when this call finished the task (the first player keeps the credit).
function DayTasks.complete(tasks: { Task }, id: any, playerName: string?): boolean
	for _, task in tasks do
		if task.Id == id then
			if task.Done then
				return false
			end
			task.Done = true
			task.DoneBy = playerName
			return true
		end
	end
	return false
end

function DayTasks.summarize(tasks: { Task }): Summary
	local s = { MandatoryDone = 0, MandatoryTotal = 0, OptionalDone = 0, OptionalTotal = 0 }
	for _, task in tasks do
		if task.Mandatory then
			s.MandatoryTotal += 1
			s.MandatoryDone += if task.Done then 1 else 0
		else
			s.OptionalTotal += 1
			s.OptionalDone += if task.Done then 1 else 0
		end
	end
	return s
end

function DayTasks.mandatoryLeft(tasks: { Task }): number
	local s = DayTasks.summarize(tasks)
	return s.MandatoryTotal - s.MandatoryDone
end

return DayTasks
