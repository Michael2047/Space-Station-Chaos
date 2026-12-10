--!strict
-- Server room wiring: the wire-connecting puzzle. Pure logic, no
-- services; random numbers are passed in so tests are repeatable.
--
-- A puzzle has the same colors on both sides in a different order. A wire is connected by
-- dragging from a left end (index into Left) to the right end (index into Right) of the same color.

export type Puzzle = { Left: { string }, Right: { string } }
export type Links = { [number]: number } -- left index -> right index

local Wires = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function isIndex(value: any, count: number): boolean
	return isFinite(value) and value % 1 == 0 and value >= 1 and value <= count
end

-- randomInteger(min, max) -> a whole number in min..max (e.g. Random:NextInteger)
local function shuffled(list: { string }, randomInteger: (number, number) -> number): { string }
	local copy = table.clone(list)
	for i = #copy, 2, -1 do
		local j = math.clamp(randomInteger(1, i), 1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	return copy
end

function Wires.newPuzzle(colors: { string }, randomInteger: (number, number) -> number): Puzzle
	assert(#colors > 0, "a wire puzzle needs at least one color")
	local left = shuffled(colors, randomInteger)
	local right = shuffled(colors, randomInteger)
	if #right > 1 then
		local same = true
		for i = 1, #left do
			if left[i] ~= right[i] then
				same = false
				break
			end
		end
		if same then -- straight wires are no puzzle: move every right end one place down
			table.insert(right, 1, table.remove(right) :: string)
		end
	end
	return { Left = left, Right = right }
end

-- Connects one wire if the colors match and neither end is used yet. Input comes from the
-- client, so anything odd is refused.
function Wires.connect(puzzle: Puzzle, links: Links, left: any, right: any): boolean
	local count = #puzzle.Left
	if not isIndex(left, count) or not isIndex(right, #puzzle.Right) then
		return false
	end
	if links[left] ~= nil then
		return false
	end
	for _, usedRight in links do
		if usedRight == right then
			return false
		end
	end
	if puzzle.Left[left] ~= puzzle.Right[right] then
		return false
	end
	links[left] = right
	return true
end

function Wires.isSolved(puzzle: Puzzle, links: Links): boolean
	for i = 1, #puzzle.Left do
		if links[i] == nil then
			return false
		end
	end
	return true
end

return Wires
