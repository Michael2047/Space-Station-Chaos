--!strict
-- The basement coolant minigame: three containers hold whole divisions of water (0 = empty ..
-- cfg.Divisions = full). Picking one container and then another pours one division from the first
-- into the second, until every container holds the same: the average, shown as a target line.
-- Pouring never adds or removes water, so a puzzle whose total splits evenly can always be solved.
-- Pure logic, no services; numbers: Config.Coolant (cfg).

local CoolantPuzzle = {}

local MAX_TRIES = 30 -- rolls before newLevels gives up on random levels and picks a fixed fair puzzle

-- A roll is a Random or a function returning 0 <= n < 1 (tests pass their own numbers).
local function rollWith(roll: any): () -> number
	if typeof(roll) == "Random" then
		return function(): number
			return roll:NextNumber()
		end
	end
	return roll
end

local function sum(levels: { number }): number
	local s = 0
	for _, level in levels do
		s += level
	end
	return s
end

-- Fair: not solved already, and the water splits into equal whole levels.
local function isFair(levels: { number }): boolean
	return not CoolantPuzzle.isSolved(levels) and sum(levels) % #levels == 0
end

-- New random levels: each container is empty, full or partly filled (1 .. Divisions - 1).
-- Never one that is solved already or whose water cannot be split evenly.
function CoolantPuzzle.newLevels(roll: any, cfg: any): { number }
	local nextRoll = rollWith(roll)
	local full = cfg.Divisions
	for _ = 1, MAX_TRIES do
		local levels = {}
		for i = 1, cfg.Containers do
			local kind = nextRoll()
			if kind < 1 / 3 then
				levels[i] = 0
			elseif kind < 2 / 3 then
				levels[i] = full
			else
				levels[i] = 1 + math.min(full - 2, math.floor(nextRoll() * (full - 1)))
			end
		end
		if isFair(levels) then
			return levels
		end
	end
	-- the rolls kept making unfair puzzles: one empty, one full, the last one whatever makes it fair
	local levels = { 0, full }
	for i = 3, cfg.Containers do
		levels[i] = 0
	end
	for extra = 0, full do
		levels[cfg.Containers] = extra
		if isFair(levels) then
			break
		end
	end
	return levels
end

-- The level every container needs: the average.
function CoolantPuzzle.target(levels: { number }): number
	return if #levels > 0 then sum(levels) / #levels else 0
end

-- Are from and to two different containers of `count`? (Client input: anything may come in.)
function CoolantPuzzle.isPair(from: any, to: any, count: number): boolean
	local function valid(i: any): boolean
		return type(i) == "number" and i == math.floor(i) and i >= 1 and i <= count
	end
	return valid(from) and valid(to) and from ~= to
end

-- Pours one division from one container into another (a container holds up to `full`).
-- false when it cannot: broken input, the first one is empty or the second one is full.
function CoolantPuzzle.pour(levels: { number }, from: any, to: any, full: number): boolean
	if not CoolantPuzzle.isPair(from, to, #levels) or levels[from] <= 0 or levels[to] >= full then
		return false
	end
	levels[from] -= 1
	levels[to] += 1
	return true
end

-- Solved: every container holds the same.
function CoolantPuzzle.isSolved(levels: { number }): boolean
	if #levels == 0 then
		return false
	end
	for _, level in levels do
		if level ~= levels[1] then
			return false
		end
	end
	return true
end

-- Do the pipes need the minigame? Pipe flow (PipeEfficiency) below ShowBelowFlow.
function CoolantPuzzle.needsBalancing(flow: any, cfg: any): boolean
	return type(flow) == "number" and flow == flow and flow < cfg.ShowBelowFlow
end

-- "3 / 5" under a container.
function CoolantPuzzle.levelText(level: number, full: number): string
	return string.format("%d / %d", level, full)
end

return CoolantPuzzle
