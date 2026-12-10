-- Tests for ReplicatedStorage.Shared.Wires: the server-room wiring puzzle and when the servers break.
return function(t)
	local Wires = require(game:GetService("ReplicatedStorage").Shared.Wires)
	local expect = t.expect

	local COLORS = { "Red", "Blue", "Yellow", "Green" }

	-- a fake random: always picks the lowest allowed number (repeatable shuffles)
	local function lowest(min: number, _max: number): number
		return min
	end
	-- a fake random that never moves anything (Fisher-Yates with j = i keeps the order)
	local function keep(_min: number, max: number): number
		return max
	end

	local function sorted(list)
		local copy = table.clone(list)
		table.sort(copy)
		return copy
	end

	-- newPuzzle: both sides hold every color once, in a mixed-up order

	t.test("newPuzzle uses every color once on each side", function()
		local p = Wires.newPuzzle(COLORS, lowest)
		expect.deepEqual(sorted(p.Left), sorted(COLORS))
		expect.deepEqual(sorted(p.Right), sorted(COLORS))
	end)

	t.test("newPuzzle never puts the right side in the same order as the left", function()
		-- keep() would leave both sides untouched; the puzzle must still be mixed up
		local p = Wires.newPuzzle(COLORS, keep)
		local same = true
		for i = 1, #COLORS do
			if p.Left[i] ~= p.Right[i] then
				same = false
			end
		end
		expect.falsy(same)
	end)

	t.test("newPuzzle does not change the color list it was given", function()
		local colors = table.clone(COLORS)
		Wires.newPuzzle(colors, lowest)
		expect.deepEqual(colors, COLORS)
	end)

	t.test("newPuzzle with one color works", function()
		local p = Wires.newPuzzle({ "Red" }, lowest)
		expect.deepEqual(p.Left, { "Red" })
		expect.deepEqual(p.Right, { "Red" })
	end)

	t.test("newPuzzle with no colors throws", function()
		expect.throws(function()
			Wires.newPuzzle({}, lowest)
		end)
	end)

	-- connect: the server checks every wire the client says it connected

	local function fixed()
		return { Left = { "Red", "Blue", "Yellow", "Green" }, Right = { "Green", "Red", "Blue", "Yellow" } }
	end

	t.test("connect accepts matching colors", function()
		local p, links = fixed(), {}
		expect.truthy(Wires.connect(p, links, 1, 2)) -- Red -> Red
		expect.equal(links[1], 2)
	end)

	t.test("connect refuses different colors", function()
		local p, links = fixed(), {}
		expect.falsy(Wires.connect(p, links, 1, 1)) -- Red -> Green
		expect.equal(links[1], nil)
	end)

	t.test("connect refuses a wire that is already connected", function()
		local p, links = fixed(), {}
		Wires.connect(p, links, 1, 2)
		expect.falsy(Wires.connect(p, links, 1, 2))
	end)

	t.test("connect refuses broken input from the client", function()
		local p, links = fixed(), {}
		expect.falsy(Wires.connect(p, links, nil, 2))
		expect.falsy(Wires.connect(p, links, 1, "2"))
		expect.falsy(Wires.connect(p, links, 0, 1))
		expect.falsy(Wires.connect(p, links, 5, 1))
		expect.falsy(Wires.connect(p, links, 1.5, 2))
		expect.falsy(Wires.connect(p, links, 0 / 0, 2))
		expect.falsy(Wires.connect(p, links, math.huge, 2))
		expect.equal(next(links), nil)
	end)

	-- isSolved: all wires connected

	t.test("isSolved only when every wire is connected", function()
		local p, links = fixed(), {}
		expect.falsy(Wires.isSolved(p, links))
		Wires.connect(p, links, 1, 2)
		Wires.connect(p, links, 2, 3)
		Wires.connect(p, links, 3, 4)
		expect.falsy(Wires.isSolved(p, links))
		Wires.connect(p, links, 4, 1)
		expect.truthy(Wires.isSolved(p, links))
	end)
end
