--!strict
-- The substation breaker mini game (PowerServer / BreakerController). Pure logic, no services.
-- Three phases, each with a slider (0..1) and a needle. Linked phases: a slider moves its own needle
-- and, Link times as much, the other needles:
--   needle[i] = offset[i] + (slider[i] + Link * (sum of the other sliders)) / (1 + (Phases - 1) * Link)
-- (all sliders full move every needle by exactly 1). Every needle within ZoneWidth / 2 of Target,
-- then the MAIN lever: power is back. The lever pulled too early: an electric shock and a new puzzle.
-- The client draws the needles from the offsets; the server keeps them and judges the lever.
-- Numbers: Config.Breaker (cfg).

export type Puzzle = { Offsets: { number }, Start: { number } }
export type Session = { Offsets: { number }, OpenedAt: number }
export type PullResult = "Done" | "Shock" | "TooFast" | "Invalid"

local BreakerGame = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- A roll is a Random or a function returning 0 <= n < 1 (tests pass their own numbers).
local function rollWith(roll: any): () -> number
	if typeof(roll) == "Random" then
		return function(): number
			return roll:NextNumber()
		end
	end
	return roll
end

local function weight(cfg: any): number
	return 1 + (cfg.Phases - 1) * cfg.Link
end

function BreakerGame.needles(offsets: { number }, sliders: { number }, cfg: any): { number }
	local total = 0
	for _, s in sliders do
		total += s
	end
	local w = weight(cfg)
	local result = {}
	for i, offset in offsets do
		local own = sliders[i] or 0
		result[i] = offset + (own + cfg.Link * (total - own)) / w
	end
	return result
end

function BreakerGame.inZone(value: any, cfg: any): boolean
	return isFinite(value) and math.abs(value - cfg.Target) <= cfg.ZoneWidth / 2
end

function BreakerGame.validSliders(sliders: any, cfg: any): boolean
	if type(sliders) ~= "table" or #sliders ~= cfg.Phases then
		return false
	end
	local count = 0
	for _ in sliders do
		count += 1
	end
	if count ~= cfg.Phases then
		return false
	end
	for _, s in sliders do
		if not isFinite(s) or s < 0 or s > 1 then
			return false
		end
	end
	return true
end

function BreakerGame.isBalanced(offsets: { number }, sliders: { number }, cfg: any): boolean
	for _, needle in BreakerGame.needles(offsets, sliders, cfg) do
		if not BreakerGame.inZone(needle, cfg) then
			return false
		end
	end
	return true
end

-- The sliders that put every needle exactly on the Target.
function BreakerGame.solve(offsets: { number }, cfg: any): { number }
	-- y[i] = (Target - offset[i]) * w = (1 - Link) * s[i] + Link * S, where S = sum of s
	local w = weight(cfg)
	local ys = {}
	local sumY = 0
	for i, offset in offsets do
		ys[i] = (cfg.Target - offset) * w
		sumY += ys[i]
	end
	local total = sumY / w
	local result = {}
	for i, y in ys do
		result[i] = (y - cfg.Link * total) / (1 - cfg.Link)
	end
	return result
end

-- A fair start: no needle in the green zone.
local function farOff(offsets: { number }, sliders: { number }, cfg: any): boolean
	for _, needle in BreakerGame.needles(offsets, sliders, cfg) do
		if BreakerGame.inZone(needle, cfg) then
			return false
		end
	end
	return true
end

function BreakerGame.newPuzzle(roll: any, cfg: any): Puzzle
	local nextRoll = rollWith(roll)
	-- the answer first (inside SolutionMin..SolutionMax), then the offsets that make it the answer
	local solution = {}
	for i = 1, cfg.Phases do
		solution[i] = cfg.SolutionMin + math.clamp(nextRoll(), 0, 1) * (cfg.SolutionMax - cfg.SolutionMin)
	end
	local offsets = {}
	local zero = {}
	for i = 1, cfg.Phases do
		zero[i] = 0
	end
	local moved = BreakerGame.needles(zero, solution, cfg)
	for i = 1, cfg.Phases do
		offsets[i] = cfg.Target - moved[i]
	end
	for _ = 1, cfg.StartTries do
		local start = {}
		for i = 1, cfg.Phases do
			start[i] = math.clamp(nextRoll(), 0, 1)
		end
		if farOff(offsets, start, cfg) then
			return { Offsets = offsets, Start = start }
		end
	end
	-- unlucky rolls: every slider to the same end, the one farther from the answer on average. All
	-- move the same way, so every needle moves at least SolutionMin off the Target.
	local total = 0
	for _, s in solution do
		total += s
	end
	local edge = if total > cfg.Phases / 2 then 0 else 1
	local start = {}
	for i = 1, cfg.Phases do
		start[i] = edge
	end
	return { Offsets = offsets, Start = start }
end

function BreakerGame.newSession(puzzle: Puzzle, now: number): Session
	return { Offsets = table.clone(puzzle.Offsets), OpenedAt = now }
end

-- The MAIN lever with these sliders at server time `now`.
function BreakerGame.pull(session: Session, sliders: any, now: number, cfg: any): PullResult
	if not BreakerGame.validSliders(sliders, cfg) then
		return "Invalid"
	end
	if now - session.OpenedAt < cfg.MinSeconds then
		return "TooFast"
	end
	return if BreakerGame.isBalanced(session.Offsets, sliders, cfg) then "Done" else "Shock"
end

-- Where a needle is drawn on its dial (0 = left end, 1 = right end).
function BreakerGame.gaugeShare(value: any): number
	if not isFinite(value) then
		return 0
	end
	return math.clamp(value, 0, 1)
end

return BreakerGame
