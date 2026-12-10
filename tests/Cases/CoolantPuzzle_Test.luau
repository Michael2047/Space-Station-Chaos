-- Tests for ReplicatedStorage.Shared.CoolantPuzzle: the basement water-level minigame. Three
-- containers hold whole divisions of water (0 = empty .. Divisions = full). Picking one container
-- and then another pours one division from the first into the second, until all hold the same.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local CoolantPuzzle = require(game:GetService("ReplicatedStorage").Shared.CoolantPuzzle)
	local expect = t.expect
	local cfg = Config.Coolant
	local D = cfg.Divisions

	-- a roll that returns the given numbers in turn (then repeats the last one)
	local function rolls(list: { number }): () -> number
		local i = 0
		return function(): number
			i = math.min(i + 1, #list)
			return list[i]
		end
	end

	local function sum(levels: { number }): number
		local s = 0
		for _, level in levels do
			s += level
		end
		return s
	end

	-- newLevels: each container is empty, full or partly filled, in whole divisions

	t.test("newLevels makes Containers whole levels from 0 to Divisions", function()
		local levels = CoolantPuzzle.newLevels(Random.new(1), cfg)
		expect.equal(#levels, cfg.Containers)
		for _, level in levels do
			expect.equal(level, math.floor(level))
			expect.truthy(level >= 0 and level <= D)
		end
	end)

	-- roll < 1/3: empty, < 2/3: full, else partly filled (the next roll picks 1 .. Divisions - 1)
	t.test("newLevels picks empty, full and partial from the rolls", function()
		-- 0 + 5 + 4 = 9: splits evenly over 3 containers, so it is a fair puzzle
		local levels = CoolantPuzzle.newLevels(rolls({ 0.1, 0.5, 0.9, 0.99 }), cfg)
		expect.deepEqual(levels, { 0, D, D - 1 })
	end)

	t.test("newLevels never hands out a puzzle that is solved already", function()
		-- all empty, then all full: both are solved already, so it rolls again
		local levels = CoolantPuzzle.newLevels(rolls({ 0.1, 0.1, 0.1, 0.5, 0.5, 0.5, 0.1, 0.5, 0.9, 0.99 }), cfg)
		expect.falsy(CoolantPuzzle.isSolved(levels))
	end)

	-- the total must split into equal whole levels, or it could never be solved
	t.test("newLevels rolls again when the water cannot be split evenly", function()
		-- 0 + 5 + 1 = 6 splits (2 each); 0 + 5 + 2 = 7 does not
		local levels = CoolantPuzzle.newLevels(rolls({ 0.1, 0.5, 0.9, 0.3, 0.1, 0.5, 0.9, 0.01 }), cfg)
		expect.equal(sum(levels) % cfg.Containers, 0)
		expect.deepEqual(levels, { 0, D, 1 })
	end)

	t.test("newLevels with rolls that never make a fair puzzle still gives one", function()
		local levels = CoolantPuzzle.newLevels(rolls({ 0.1 }), cfg) -- always empty
		expect.equal(#levels, cfg.Containers)
		expect.falsy(CoolantPuzzle.isSolved(levels))
		expect.equal(sum(levels) % cfg.Containers, 0)
	end)

	t.test("many random puzzles are all unsolved, fair and solvable", function()
		local rng = Random.new(42)
		for _ = 1, 300 do
			local levels = CoolantPuzzle.newLevels(rng, cfg)
			expect.falsy(CoolantPuzzle.isSolved(levels))
			expect.equal(sum(levels) % cfg.Containers, 0)
			local target = CoolantPuzzle.target(levels)
			expect.truthy(target >= 0 and target <= D and target == math.floor(target))
		end
	end)

	-- target: the same amount in every container

	t.test("target is the average level", function()
		expect.equal(CoolantPuzzle.target({ 0, 5, 4 }), 3)
		expect.equal(CoolantPuzzle.target({ 2, 2, 2 }), 2)
		expect.equal(CoolantPuzzle.target({}), 0)
	end)

	-- pour: one division from one container into another

	t.test("pour moves one division from the first container into the second", function()
		local levels = { 5, 0, 4 }
		expect.truthy(CoolantPuzzle.pour(levels, 1, 2, D))
		expect.deepEqual(levels, { 4, 1, 4 })
	end)

	t.test("pour does nothing from an empty container or into a full one", function()
		local levels = { 0, 5, 4 }
		expect.falsy(CoolantPuzzle.pour(levels, 1, 3, D)) -- the first is empty
		expect.falsy(CoolantPuzzle.pour(levels, 3, 2, D)) -- the second is full
		expect.deepEqual(levels, { 0, 5, 4 })
	end)

	t.test("pour refuses broken input from the client and changes nothing", function()
		local levels = { 5, 0, 4 }
		expect.falsy(CoolantPuzzle.pour(levels, 1, 1, D)) -- into itself
		expect.falsy(CoolantPuzzle.pour(levels, 0, 2, D))
		expect.falsy(CoolantPuzzle.pour(levels, 1, 4, D))
		expect.falsy(CoolantPuzzle.pour(levels, 1.5, 2, D))
		expect.falsy(CoolantPuzzle.pour(levels, "1" :: any, 2, D))
		expect.falsy(CoolantPuzzle.pour(levels, nil :: any, 2, D))
		expect.deepEqual(levels, { 5, 0, 4 })
	end)

	t.test("the total amount of water never changes", function()
		local levels = { 5, 0, 4 }
		CoolantPuzzle.pour(levels, 1, 2, D)
		CoolantPuzzle.pour(levels, 3, 2, D)
		CoolantPuzzle.pour(levels, 2, 1, D)
		expect.equal(sum(levels), 9)
	end)

	t.test("isPair accepts two different containers only", function()
		expect.truthy(CoolantPuzzle.isPair(1, 2, 3))
		expect.truthy(CoolantPuzzle.isPair(3, 1, 3))
		expect.falsy(CoolantPuzzle.isPair(2, 2, 3))
		expect.falsy(CoolantPuzzle.isPair(0, 1, 3))
		expect.falsy(CoolantPuzzle.isPair(1, 4, 3))
		expect.falsy(CoolantPuzzle.isPair(nil, 1, 3))
		expect.falsy(CoolantPuzzle.isPair(1.5, 1, 3))
	end)

	-- isSolved: every container holds the same

	t.test("isSolved when every container holds the same", function()
		expect.truthy(CoolantPuzzle.isSolved({ 3, 3, 3 }))
		expect.falsy(CoolantPuzzle.isSolved({ 3, 2, 4 }))
		expect.falsy(CoolantPuzzle.isSolved({ 0, 5, 4 }))
	end)

	t.test("isSolved is false for an empty list", function()
		expect.falsy(CoolantPuzzle.isSolved({}))
	end)

	-- a short real game: 0, 5, 4 -> 3 each in three pours
	t.test("a puzzle can be played to the end", function()
		local levels = { 0, 5, 4 }
		CoolantPuzzle.pour(levels, 2, 1, D)
		CoolantPuzzle.pour(levels, 2, 1, D)
		expect.falsy(CoolantPuzzle.isSolved(levels))
		CoolantPuzzle.pour(levels, 3, 1, D)
		expect.deepEqual(levels, { 3, 3, 3 })
		expect.truthy(CoolantPuzzle.isSolved(levels))
	end)

	-- needsBalancing: the minigame appears when the pipes clog below ShowBelowFlow

	t.test("needsBalancing below ShowBelowFlow only", function()
		expect.falsy(CoolantPuzzle.needsBalancing(1, cfg))
		expect.falsy(CoolantPuzzle.needsBalancing(cfg.ShowBelowFlow, cfg))
		expect.truthy(CoolantPuzzle.needsBalancing(cfg.ShowBelowFlow - 0.01, cfg))
		expect.truthy(CoolantPuzzle.needsBalancing(0.6, cfg))
		expect.falsy(CoolantPuzzle.needsBalancing(nil, cfg))
		expect.falsy(CoolantPuzzle.needsBalancing(0 / 0, cfg))
	end)

	t.test("levelText shows divisions out of the total", function()
		expect.equal(CoolantPuzzle.levelText(3, 5), "3 / 5")
		expect.equal(CoolantPuzzle.levelText(0, 5), "0 / 5")
	end)
end
