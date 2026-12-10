-- Tests for ReplicatedStorage.Shared.Darts: dartboard scoring, the server's scatter, throw checks,
-- the exhaustion relief of a round and board coordinates.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Darts = require(ReplicatedStorage.Shared.Darts)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect
	local cfg = Config.Darts
	local R = cfg.ScoreRadius

	-- a point at a fraction of the scoring radius, `deg` degrees clockwise from the top
	local function at(fraction: number, deg: number): (number, number)
		local a = math.rad(deg)
		return math.sin(a) * fraction * R, math.cos(a) * fraction * R
	end
	local function scoreAt(fraction: number, deg: number): (number, string)
		local x, y = at(fraction, deg)
		return Darts.score(x, y, cfg)
	end

	-- score

	t.test("score: the bull is 50, the outer bull 25", function()
		local points, label = Darts.score(0, 0, cfg)
		expect.equal(points, 50)
		expect.equal(label, "Bull")
		points, label = scoreAt((cfg.Rings.Bull + cfg.Rings.OuterBull) / 2, 45)
		expect.equal(points, 25)
		expect.equal(label, "Outer bull")
	end)

	t.test("score: singles by sector (20 at the top, 6 at the right, 3 at the bottom, 11 at the left)", function()
		local single = (cfg.Rings.OuterBull + cfg.Rings.TrebleIn) / 2
		for deg, want in { [0] = 20, [90] = 6, [180] = 3, [270] = 11, [18] = 1, [342] = 5 } do
			local x, y = at(single, deg)
			local points, label = Darts.score(x, y, cfg)
			expect.equal(points, want)
			expect.equal(label, tostring(want))
		end
	end)

	t.test("score: the sector edge is 9 degrees either side of the top", function()
		local single = (cfg.Rings.OuterBull + cfg.Rings.TrebleIn) / 2
		expect.equal((scoreAt(single, 8.5)), 20)
		expect.equal((scoreAt(single, 9.5)), 1)
		expect.equal((scoreAt(single, 351.5)), 20)
		expect.equal((scoreAt(single, 350.5)), 5)
	end)

	t.test("score: treble ring triples, double ring doubles", function()
		local points, label = scoreAt((cfg.Rings.TrebleIn + cfg.Rings.TrebleOut) / 2, 0)
		expect.equal(points, 60)
		expect.equal(label, "T20")
		points, label = scoreAt((cfg.Rings.DoubleIn + 1) / 2, 90)
		expect.equal(points, 12)
		expect.equal(label, "D6")
	end)

	t.test("score: outside the scoring radius, or a broken point, is a miss", function()
		for _, p in { { R * 1.01, 0 }, { 0, -R * 2 } } do
			local points, label = Darts.score(p[1], p[2], cfg)
			expect.equal(points, 0)
			expect.equal(label, "Miss")
		end
		expect.equal((Darts.score(0 / 0, 0, cfg)), 0)
		expect.equal((Darts.score(nil :: any, 0, cfg)), 0)
		expect.equal((Darts.score(math.huge, 0, cfg)), 0)
	end)

	-- spread and scatter

	t.test("spread grows with exhaustion: Spread fresh, Spread + ExhaustedSpread at Max", function()
		local max = Config.Exhaustion.Max
		expect.near(Darts.spread(0, max, cfg), cfg.Spread)
		expect.near(Darts.spread(max, max, cfg), cfg.Spread + cfg.ExhaustedSpread)
		expect.near(Darts.spread(max / 2, max, cfg), cfg.Spread + cfg.ExhaustedSpread / 2)
		expect.near(Darts.spread(nil :: any, max, cfg), cfg.Spread)
		expect.near(Darts.spread(max * 3, max, cfg), cfg.Spread + cfg.ExhaustedSpread)
	end)

	t.test("scatter moves the aim by at most the spread, none for a zero random radius", function()
		local x, y = Darts.scatter(0.1, 0.2, 0.3, 0, 0.5)
		expect.near(x, 0.1)
		expect.near(y, 0.2)
		x, y = Darts.scatter(0, 0, 0.3, 1, 0.25) -- full radius, a quarter turn
		expect.near(math.sqrt(x * x + y * y), 0.3, 1e-6)
		for _, r in { 0, 0.3, 0.7, 1 } do
			for _, a in { 0, 0.4, 0.9 } do
				local sx, sy = Darts.scatter(0, 0, 0.3, r, a)
				expect.truthy(math.sqrt(sx * sx + sy * sy) <= 0.3 + 1e-9)
			end
		end
	end)

	-- the client's aim

	t.test("clampAim keeps the aim inside AimLimit and refuses broken numbers", function()
		local x, y = Darts.clampAim(0.2, -0.1, cfg)
		expect.near(x, 0.2)
		expect.near(y, -0.1)
		x, y = Darts.clampAim(cfg.AimLimit * 4, 0, cfg)
		expect.near(x, cfg.AimLimit)
		expect.near(y, 0)
		expect.equal(Darts.clampAim(0 / 0, 0, cfg), nil)
		expect.equal(Darts.clampAim(0, math.huge, cfg), nil)
		expect.equal(Darts.clampAim("1" :: any, 0, cfg), nil)
	end)

	-- canThrow

	t.test("canThrow: only the player at the board, with darts left, close enough, not too fast", function()
		local session = { DartsLeft = 3, LastThrow = 0 }
		local now = 100
		expect.equal(Darts.canThrow(session, now, cfg.ThrowRange - 1, cfg), "Ok")
		expect.equal(Darts.canThrow(nil, now, 1, cfg), "NotPlaying")
		expect.equal(Darts.canThrow({ DartsLeft = 0, LastThrow = 0 }, now, 1, cfg), "NoDarts")
		expect.equal(Darts.canThrow(session, now, cfg.ThrowRange + 1, cfg), "TooFar")
		expect.equal(Darts.canThrow(session, now, nil, cfg), "TooFar")
		expect.equal(Darts.canThrow({ DartsLeft = 2, LastThrow = now - cfg.ThrowCooldown / 2 }, now, 1, cfg), "TooSoon")
		expect.equal(Darts.canThrow({ DartsLeft = 2, LastThrow = now - cfg.ThrowCooldown }, now, 1, cfg), "Ok")
	end)

	-- relief

	t.test("relief: ReliefBase plus ReliefPerPoint per point, at most ReliefMax", function()
		expect.near(Darts.relief(0, nil, 0, cfg), cfg.ReliefBase)
		expect.near(Darts.relief(40, nil, 0, cfg), math.min(cfg.ReliefMax, cfg.ReliefBase + 40 * cfg.ReliefPerPoint))
		expect.near(Darts.relief(1000, nil, 0, cfg), cfg.ReliefMax)
		expect.near(Darts.relief(-5, nil, 0, cfg), cfg.ReliefBase)
	end)

	t.test("relief: nothing again before ReliefCooldown has passed", function()
		expect.equal(Darts.relief(60, 100, 100 + cfg.ReliefCooldown - 1, cfg), 0)
		expect.truthy(Darts.relief(60, 100, 100 + cfg.ReliefCooldown, cfg) > 0)
	end)

	-- board coordinates (the Dartboard part's -X face is its front; x right, y up as seen from there)

	t.test("toBoard / toWorld: the front face centre is (0, 0); x points right as seen from the front", function()
		local board = CFrame.new(-55.69, 7, -40) -- unturned: the front looks to world -X
		local depth = 0.3 / 2
		local x, y = Darts.toBoard(board, Vector3.new(-55.69 - depth, 7, -40))
		expect.near(x, 0)
		expect.near(y, 0)
		x, y = Darts.toBoard(board, Vector3.new(-55.69 - depth, 7.5, -39.8)) -- looking +X, +Z is right
		expect.near(x, 0.2)
		expect.near(y, 0.5)
		local p = Darts.toWorld(board, 0.2, 0.5, depth)
		expect.near((p - Vector3.new(-55.69 - depth, 7.5, -39.8)).Magnitude, 0, 1e-5)
	end)

	t.test("rayToBoard: where a ray from the front meets the board face; nil from behind or parallel", function()
		local board = CFrame.new(0, 5, 0)
		local depth = 0.15
		local x, y = Darts.rayToBoard(board, depth, Vector3.new(-7, 5.3, 0.4), Vector3.new(1, 0, 0))
		expect.near(x :: number, 0.4)
		expect.near(y :: number, 0.3)
		expect.equal(Darts.rayToBoard(board, depth, Vector3.new(7, 5, 0), Vector3.new(1, 0, 0)), nil) -- behind
		expect.equal(Darts.rayToBoard(board, depth, Vector3.new(-7, 5, 0), Vector3.new(0, 0, 1)), nil) -- parallel
	end)

	t.test("config: rings grow outwards and fit in the board", function()
		local r = cfg.Rings
		expect.truthy(0 < r.Bull and r.Bull < r.OuterBull and r.OuterBull < r.TrebleIn)
		expect.truthy(r.TrebleIn < r.TrebleOut and r.TrebleOut < r.DoubleIn and r.DoubleIn < 1)
		expect.truthy(cfg.DartsPerRound >= 1)
		expect.truthy(cfg.ThrowRange >= cfg.PromptRange)
	end)
end
