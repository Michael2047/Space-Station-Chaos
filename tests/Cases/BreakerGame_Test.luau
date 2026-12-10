-- Tests for ReplicatedStorage.Shared.BreakerGame: the substation breaker mini game (decided 2026-11-28).
-- Three phases L1..L3, each with a slider (0..1) and a needle. A slider moves its own needle and a
-- little the other two (linked phases). All three needles in the green zone, then the MAIN lever:
-- power is back. The lever pulled too early: an electric shock (damage) and the needles fly apart
-- (a new puzzle).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local BreakerGame = require(game:GetService("ReplicatedStorage").Shared.BreakerGame)
	local expect = t.expect
	local cfg = Config.Breaker

	local function rolls(list: { number }): () -> number
		local i = 0
		return function(): number
			i = (i % #list) + 1
			return list[i]
		end
	end

	-- needles: linked phases

	t.test("a slider moves its own needle more than the other two", function()
		local offsets = { 0, 0, 0 }
		local still = BreakerGame.needles(offsets, { 0.5, 0.5, 0.5 }, cfg)
		local moved = BreakerGame.needles(offsets, { 0.8, 0.5, 0.5 }, cfg)
		local own = moved[1] - still[1]
		local other2 = moved[2] - still[2]
		local other3 = moved[3] - still[3]
		expect.truthy(own > 0)
		expect.truthy(other2 > 0 and other2 < own)
		expect.near(other2, other3)
	end)

	t.test("the needle is offset + the weighted sliders", function()
		local needles = BreakerGame.needles({ 0.1, -0.2, 0 }, { 0, 0, 0 }, cfg)
		expect.near(needles[1], 0.1)
		expect.near(needles[2], -0.2)
		expect.near(needles[3], 0)
		-- all sliders full: every needle moves by exactly 1 (own share + both linked shares)
		local full = BreakerGame.needles({ 0, 0, 0 }, { 1, 1, 1 }, cfg)
		for i = 1, 3 do
			expect.near(full[i], 1)
		end
	end)

	-- the green zone

	t.test("inZone: within half a ZoneWidth of the Target", function()
		expect.truthy(BreakerGame.inZone(cfg.Target, cfg))
		expect.truthy(BreakerGame.inZone(cfg.Target + cfg.ZoneWidth / 2 - 0.001, cfg))
		expect.falsy(BreakerGame.inZone(cfg.Target + cfg.ZoneWidth / 2 + 0.001, cfg))
		expect.falsy(BreakerGame.inZone(cfg.Target - cfg.ZoneWidth, cfg))
		expect.falsy(BreakerGame.inZone(0 / 0, cfg))
	end)

	-- a new puzzle always has an answer, and never starts already solved

	t.test("newPuzzle has a solution with every slider in 0..1", function()
		for _, list in { { 0.1, 0.9, 0.4, 0.6, 0.2, 0.7 }, { 0, 0, 0, 0.99, 0.99, 0.99 }, { 0.5 } } do
			local puzzle = BreakerGame.newPuzzle(rolls(list), cfg)
			expect.equal(#puzzle.Offsets, cfg.Phases)
			local solution = BreakerGame.solve(puzzle.Offsets, cfg)
			for _, s in solution do
				expect.truthy(s >= 0 and s <= 1)
			end
			expect.truthy(BreakerGame.isBalanced(puzzle.Offsets, solution, cfg))
		end
	end)

	-- (a live test started with 2 of 3 needles already green: too easy)
	t.test("newPuzzle starts with no needle in the green zone, start sliders in 0..1", function()
		local lists = { { 0.1, 0.9, 0.4, 0.6, 0.2, 0.7 }, { 0.5 }, { 0.3, 0.3, 0.3 }, { 0.99, 0, 0 }, { 0, 0.99, 0.99 } }
		local rng = Random.new(42)
		for _ = 1, 200 do
			table.insert(lists, { rng:NextNumber(), rng:NextNumber(), rng:NextNumber(), rng:NextNumber() })
		end
		for _, list in lists do
			local puzzle = BreakerGame.newPuzzle(rolls(list), cfg)
			expect.equal(#puzzle.Start, cfg.Phases)
			for _, s in puzzle.Start do
				expect.truthy(s >= 0 and s <= 1)
			end
			for _, needle in BreakerGame.needles(puzzle.Offsets, puzzle.Start, cfg) do
				expect.falsy(BreakerGame.inZone(needle, cfg))
			end
		end
	end)

	-- the fallback when every roll was unlucky: all sliders to one end, so no needle can stay green
	t.test("newPuzzle: unlucky rolls still give a start with no needle green", function()
		-- a constant roll makes every random start equal to the answer's own sliders
		for _, r in { 0, 0.2, 0.5, 0.8, 0.999 } do
			local puzzle = BreakerGame.newPuzzle(function()
				return r
			end, cfg)
			for _, needle in BreakerGame.needles(puzzle.Offsets, puzzle.Start, cfg) do
				expect.falsy(BreakerGame.inZone(needle, cfg))
			end
		end
	end)

	t.test("newPuzzle takes a Random too", function()
		local puzzle = BreakerGame.newPuzzle(Random.new(7), cfg)
		expect.equal(#puzzle.Offsets, cfg.Phases)
	end)

	-- sliders from the client are checked

	t.test("validSliders: exactly Phases finite numbers in 0..1", function()
		expect.truthy(BreakerGame.validSliders({ 0, 0.5, 1 }, cfg))
		expect.falsy(BreakerGame.validSliders({ 0, 0.5 }, cfg))
		expect.falsy(BreakerGame.validSliders({ 0, 0.5, 1, 1 }, cfg))
		expect.falsy(BreakerGame.validSliders({ 0, 0.5, 1.2 }, cfg))
		expect.falsy(BreakerGame.validSliders({ 0, 0 / 0, 1 }, cfg))
		expect.falsy(BreakerGame.validSliders({ 0, "1", 1 }, cfg))
		expect.falsy(BreakerGame.validSliders(nil, cfg))
		expect.falsy(BreakerGame.validSliders("x", cfg))
	end)

	-- the MAIN lever

	local function session(now: number)
		local puzzle = BreakerGame.newPuzzle(rolls({ 0.2, 0.8, 0.5, 0.1, 0.9, 0.3 }), cfg)
		return BreakerGame.newSession(puzzle, now), puzzle
	end

	t.test("pull with every needle in the zone: Done", function()
		local s, puzzle = session(100)
		expect.equal(BreakerGame.pull(s, BreakerGame.solve(puzzle.Offsets, cfg), 100 + cfg.MinSeconds, cfg), "Done")
	end)

	t.test("pull too early (a needle out of the zone): Shock", function()
		local s, puzzle = session(100)
		expect.equal(BreakerGame.pull(s, puzzle.Start, 100 + cfg.MinSeconds, cfg), "Shock")
	end)

	t.test("pull faster than a person could balance: TooFast (ignored, no shock)", function()
		local s, puzzle = session(100)
		expect.equal(BreakerGame.pull(s, BreakerGame.solve(puzzle.Offsets, cfg), 100 + cfg.MinSeconds / 2, cfg), "TooFast")
	end)

	t.test("pull with broken sliders: Invalid", function()
		local s = session(100)
		expect.equal(BreakerGame.pull(s, { 2, 2, 2 }, 200, cfg), "Invalid")
		expect.equal(BreakerGame.pull(s, nil, 200, cfg), "Invalid")
	end)

	-- the gauge on the screen

	t.test("gaugeShare keeps the needle on the dial", function()
		expect.near(BreakerGame.gaugeShare(0.4), 0.4)
		expect.near(BreakerGame.gaugeShare(-0.3), 0)
		expect.near(BreakerGame.gaugeShare(1.7), 1)
		expect.near(BreakerGame.gaugeShare(0 / 0), 0)
	end)

	-- numbers (user's choice: 15 HP per shock)

	t.test("Config.Breaker", function()
		expect.equal(cfg.Phases, 3)
		expect.equal(cfg.ShockDamage, 15)
		expect.truthy(cfg.Link > 0 and cfg.Link < 1)
		expect.truthy(cfg.ZoneWidth > 0 and cfg.ZoneWidth < 0.5)
		-- the fallback start moves every needle at least SolutionMin: that must leave the zone
		expect.truthy(cfg.SolutionMin > cfg.ZoneWidth / 2)
		expect.truthy(cfg.SolutionMin < cfg.SolutionMax and cfg.SolutionMax <= 1)
		expect.truthy(cfg.Target > 0 and cfg.Target < 1)
		expect.truthy(cfg.MinSeconds > 0)
		expect.truthy(cfg.UseRange > 0)
	end)
end
