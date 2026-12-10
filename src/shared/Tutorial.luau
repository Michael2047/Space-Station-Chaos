--!strict
-- The training shift (the tutorial chosen in the lobby). Pure logic, no services.
-- Steps: Config.Tutorial.Steps = { Id, Text, Until, Target?, Setup?, Title?, Areas?, Look? }.
--   Until   what the step waits for:
--             "Next"             the NEXT button
--             "Task:<id>"        a day task is done
--             "Valve" / "Pressure" / "Rod" / "Sealed" / "Sold"   one-off events (the valve game won,
--                                pressure released, a rod put into a slot, a box sealed by the packaging
--                                machine, a sealed box sold on the sale pad)
--             "DayEnd"           the day ended (the player slept: the end-of-day screen is up)
--             "HoldRod" / "SuitOn" / "Washed" / "BlackoutFixed"   states the server checks
--             "Reach"            the player came within Config.Tutorial.ReachDistance of the Target
--   Target  where the floor arrows lead: a map path from Workspace.Ship, or
--           "Incident:<Attribute>" = the broken one of a Config.Minimap.Incidents entry
--   Setup   what TutorialServer does when the step starts (a breakdown, high pressure, open the beds)
--   Areas   a step of the HUD tour (user, 2026-12-07): the HUD parts it lights up (their TourArea
--           attribute; {} = none, the window in the middle); Title heads its text window. The player
--           stands still during the tour; BACK goes to the previous tour step.
--   Look    what the client outlines in the world: a map path or a list of them (the shower head and
--           its button); "Tag:<name>" = an object made during the game with that CollectionService
--           tag (the box of trash)
-- A step already done when it comes up is skipped (skipDone).

export type Step = {
	Id: string,
	Text: string,
	Until: string,
	Target: string?,
	Setup: string?,
	Title: string?,
	Areas: { string }?,
	Look: (string | { string })?,
	Buy: { string }?, -- the order step: catalog ids the shop window lights up (shopHints)
}
-- What the server sees right now for one player.
export type Seen = {
	DoneTasks: { [string]: boolean },
	HoldingRod: boolean,
	SuitOn: boolean,
	Body: number?, -- body radiation (%)
	Blackout: boolean?,
	NearTarget: boolean?, -- within ReachDistance of the step's target
}

-- Ordered: one order at the terminal had every Config.Tutorial.OrderKinds kind (orderCovers);
-- Racked: a rod was put on the fuel rod rack
local ONE_OFF = {
	Next = true,
	Valve = true,
	Pressure = true,
	Rod = true,
	Sealed = true,
	Sold = true,
	DayEnd = true,
	Ordered = true,
	Racked = true,
}
local STATES = { HoldRod = true, SuitOn = true, Washed = true, BlackoutFixed = true, Reach = true }
local SETUPS = {
	HighPressure = true,
	Irradiate = true,
	SpawnWaste = true,
	BreakWiring = true,
	Blackout = true,
	OpenBeds = true,
	OrderMoney = true, -- the team gets Config.Tutorial.OrderMoney to order with
}

local Tutorial = {}

function Tutorial.isKnownEvent(event: any): boolean
	if type(event) ~= "string" then
		return false
	end
	return ONE_OFF[event] == true or STATES[event] == true or string.match(event, "^Task:.+$") ~= nil
end

function Tutorial.isKnownSetup(setup: any): boolean
	return type(setup) == "string" and SETUPS[setup] == true
end

function Tutorial.isFinished(index: number, steps: { Step }): boolean
	return index > #steps
end

-- The step `index` is on; the next one when `event` is what it waits for.
function Tutorial.advance(index: number, event: any, steps: { Step }): number
	local step = steps[index]
	if step and step.Until == event then
		return index + 1
	end
	return index
end

function Tutorial.needsSetup(step: Step?): boolean
	return step ~= nil and step.Setup ~= nil
end

-- Done by what the server sees right now? (One-off events and NEXT never are.)
function Tutorial.isSatisfied(step: Step?, seen: Seen): boolean
	if step == nil then
		return false
	end
	local untilEvent = step.Until
	if untilEvent == "HoldRod" then
		return seen.HoldingRod
	elseif untilEvent == "SuitOn" then
		return seen.SuitOn
	elseif untilEvent == "Washed" then
		return type(seen.Body) == "number" and seen.Body <= 0
	elseif untilEvent == "BlackoutFixed" then
		return seen.Blackout == false
	elseif untilEvent == "Reach" then
		return seen.NearTarget == true
	end
	local task = string.match(untilEvent, "^Task:(.+)$")
	return task ~= nil and seen.DoneTasks[task] == true
end

-- Is a point within `distance` studs of the target (straight line)? Unknown positions never are.
function Tutorial.isNear(position: Vector3?, target: Vector3?, distance: number): boolean
	if position == nil or target == nil then
		return false
	end
	return (position - target).Magnitude <= distance
end

-- A step of the HUD tour (it lights up parts of the screen).
function Tutorial.isTour(step: Step?): boolean
	return step ~= nil and step.Areas ~= nil
end

-- BACK: the previous step, only from a tour step to a tour step (never out of the tour).
function Tutorial.back(index: number, steps: { Step }): number
	if Tutorial.isTour(steps[index]) and Tutorial.isTour(steps[index - 1]) then
		return index - 1
	end
	return index
end

-- The tour page of step `index`: (its number among the tour steps, how many there are), nil when
-- it is not a tour step.
function Tutorial.tourPage(index: number, steps: { Step }): (number?, number)
	local page, pages = nil, 0
	for i, step in steps do
		if Tutorial.isTour(step) then
			pages += 1
			if i == index then
				page = pages
			end
		end
	end
	return page, pages
end

function Tutorial.skipDone(index: number, steps: { Step }, seen: Seen): number
	while Tutorial.isSatisfied(steps[index], seen) do
		index += 1
	end
	return index
end

-- Ids of done tasks from the HUD list (DayCycle.decodeTasks).
function Tutorial.doneTasks(tasks: { any }): { [string]: boolean }
	local done = {}
	for _, task in tasks do
		if type(task) == "table" and type(task.Id) == "string" and task.Done == true then
			done[task.Id] = true
		end
	end
	return done
end

-- The map path the arrows lead to. facility: FacilityState attributes (TrippedBreaker, BrokenServer).
function Tutorial.targetPath(step: Step?, facility: { [string]: any }, incidents: { any }): string?
	if step == nil or type(step.Target) ~= "string" then
		return nil
	end
	local attribute = string.match(step.Target, "^Incident:(.+)$")
	if attribute == nil then
		return step.Target
	end
	for _, incident in incidents do
		if incident.Attribute == attribute then
			local index = incident.IndexAttribute and facility[incident.IndexAttribute]
			local targets = incident.Targets
			if type(index) == "number" and targets[index] then
				return targets[index]
			end
			return targets[1]
		end
	end
	return nil
end

-- What a step outlines: its Look as a list ({} = nothing).
function Tutorial.lookPaths(step: Step?): { string }
	local look = step and step.Look
	if type(look) == "string" then
		return { look }
	elseif type(look) == "table" then
		return table.clone(look)
	end
	return {}
end

-- The CollectionService tag of a "Tag:<name>" look; nil for a map path.
function Tutorial.lookTag(look: any): string?
	if type(look) ~= "string" then
		return nil
	end
	return string.match(look, "^Tag:(.+)$")
end

-- Does an order (catalog ids) hold at least one item of every wanted kind (Config.Shop.Catalog Item)?
function Tutorial.orderCovers(ids: { string }?, catalog: { any }, kinds: { string }): boolean
	if type(ids) ~= "table" then
		return false
	end
	local kindOf = {}
	for _, item in catalog do
		kindOf[item.Id] = item.Item
	end
	local have = {}
	for _, id in ids do
		local kind = kindOf[id]
		if kind then
			have[kind] = true
		end
	end
	for _, kind in kinds do
		if not have[kind] then
			return false
		end
	end
	return #kinds > 0
end

-- What the shop window lights up on a step with Buy (catalog ids): the ones whose item kind is not in
-- the cart yet (a set of ids; any fuel rod in the cart does for a rod). {} on other steps.
function Tutorial.shopHints(step: Step?, cart: { [string]: number }, catalog: { any }): { [string]: boolean }
	local hints = {}
	local buy = step and step.Buy
	if type(buy) ~= "table" then
		return hints
	end
	local kindOf = {}
	for _, item in catalog do
		kindOf[item.Id] = item.Item
	end
	local inCart = {}
	for id, quantity in cart do
		if kindOf[id] and type(quantity) == "number" and quantity > 0 then
			inCart[kindOf[id]] = true
		end
	end
	for _, id in buy do
		if kindOf[id] and not inCart[kindOf[id]] then
			hints[id] = true
		end
	end
	return hints
end

function Tutorial.waitsForNext(step: Step?): boolean
	return step ~= nil and step.Until == "Next"
end

function Tutorial.progressText(index: number, total: number): string
	return string.format("TRAINING %d/%d", index, total)
end

return Tutorial
