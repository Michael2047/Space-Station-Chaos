-- Tests for ServerScriptService.Server.DartsServer: the round at the dartboard (one player at a
-- time, the server's throw checks and scatter, the end of a round and its relief) and the darts
-- that stick in the board.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local DartsServer = require(game:GetService("ServerScriptService").Server.DartsServer)
	local Darts = require(ReplicatedStorage.Shared.Darts)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect
	local cfg = Config.Darts
	local MAX = Config.Exhaustion.Max

	-- players are only table keys here
	local alice = { Name = "Alice" } :: any
	local bob = { Name = "Bob" } :: any

	-- a throw at (x, y) from 5 studs, fresh, landing exactly on the aim (random radius 0)
	local function throw(g, player, x, y, now)
		return DartsServer.throw(g, player, x, y, 5, now, 0, MAX, 0, 0, cfg)
	end

	t.test("begin: the board takes one player at a time", function()
		local g = DartsServer.newGame()
		expect.equal(DartsServer.begin(g, alice, cfg), "Ok")
		expect.equal(DartsServer.begin(g, alice, cfg), "AlreadyPlaying")
		expect.equal(DartsServer.begin(g, bob, cfg), "Busy")
		expect.equal(g.Player, alice)
		expect.equal(g.Session.DartsLeft, cfg.DartsPerRound)
		expect.equal(g.Session.Total, 0)
	end)

	t.test("throw: scores where it lands, counts the darts and the total", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		local r = throw(g, alice, 0, 0, 10)
		expect.equal(r.Decision, "Ok")
		expect.equal(r.Points, 50)
		expect.equal(r.Label, "Bull")
		expect.equal(r.Left, cfg.DartsPerRound - 1)
		expect.equal(r.Total, 50)
		expect.falsy(r.Done)
		local x, y = 0, (cfg.Rings.OuterBull + cfg.Rings.TrebleIn) / 2 * cfg.ScoreRadius
		r = throw(g, alice, x, y, 10 + cfg.ThrowCooldown)
		expect.equal(r.Points, 20)
		expect.equal(r.Total, 70)
	end)

	t.test("throw: the last dart ends the round (Done) and no more darts are thrown", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		local now, r = 0, nil
		for _ = 1, cfg.DartsPerRound do
			now += cfg.ThrowCooldown
			r = throw(g, alice, 0, 0, now)
		end
		expect.truthy(r.Done)
		expect.equal(r.Left, 0)
		expect.equal(throw(g, alice, 0, 0, now + 10).Decision, "NoDarts")
	end)

	t.test("throw: refused for a player not at the board, too far, too soon or with a broken aim", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		expect.equal(throw(g, bob, 0, 0, 10).Decision, "NotPlaying")
		expect.equal(DartsServer.throw(g, alice, 0, 0, cfg.ThrowRange + 1, 10, 0, MAX, 0, 0, cfg).Decision, "TooFar")
		expect.equal(DartsServer.throw(g, alice, 0, 0, nil, 10, 0, MAX, 0, 0, cfg).Decision, "TooFar")
		expect.equal(throw(g, alice, 0 / 0, 0, 10).Decision, "BadAim")
		expect.equal(g.Session.DartsLeft, cfg.DartsPerRound) -- nothing used up so far
		expect.equal(throw(g, alice, 0, 0, 10).Decision, "Ok")
		expect.equal(throw(g, alice, 0, 0, 10 + cfg.ThrowCooldown / 2).Decision, "TooSoon")
	end)

	t.test("throw: the server scatters the aim, wider when exhausted", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		local fresh = DartsServer.throw(g, alice, 0, 0, 5, 1, 0, MAX, 1, 0, cfg) -- full radius, angle 0
		expect.near(fresh.X, Darts.spread(0, MAX, cfg))
		expect.near(fresh.Y, 0)
		local tired = DartsServer.throw(g, alice, 0, 0, 5, 1 + cfg.ThrowCooldown, MAX, MAX, 1, 0, cfg)
		expect.near(tired.X, cfg.Spread + cfg.ExhaustedSpread)
	end)

	t.test("throw: an aim far off the board is pulled back to AimLimit (a miss, not an error)", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		local r = throw(g, alice, 999, 0, 1)
		expect.equal(r.Decision, "Ok")
		expect.near(r.X, cfg.AimLimit)
		expect.equal(r.Label, "Miss")
	end)

	t.test("finish: a full round gives relief once per ReliefCooldown and frees the board", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		for i = 1, cfg.DartsPerRound do
			throw(g, alice, 0, 0, i * cfg.ThrowCooldown)
		end
		local relief, total = DartsServer.finish(g, alice, 100, cfg)
		expect.equal(total, 50 * cfg.DartsPerRound)
		expect.near(relief, Darts.relief(total, nil, 100, cfg))
		expect.equal(g.Player, nil)
		-- again straight away: a round, but no relief yet
		DartsServer.begin(g, alice, cfg)
		for i = 1, cfg.DartsPerRound do
			throw(g, alice, 0, 0, 100 + i * cfg.ThrowCooldown)
		end
		expect.equal((DartsServer.finish(g, alice, 110, cfg)), 0)
	end)

	t.test("finish: walking away mid-round frees the board with no relief; another player's finish does nothing", function()
		local g = DartsServer.newGame()
		DartsServer.begin(g, alice, cfg)
		throw(g, alice, 0, 0, 1)
		expect.equal((DartsServer.finish(g, bob, 2, cfg)), 0)
		expect.equal(g.Player, alice)
		expect.equal((DartsServer.finish(g, alice, 2, cfg)), 0)
		expect.equal(g.Player, nil)
		expect.equal(DartsServer.begin(g, bob, cfg), "Ok")
	end)

	-- the darts in the board

	local function fakeDart(): Model
		local model = Instance.new("Model")
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(0.1, 0.1, 1)
		body.Parent = model
		model.WorldPivot = CFrame.new()
		return model
	end

	t.test("stickDart: the dart's tip points into the board at the hit point, anchored, not colliding", function()
		local board = Instance.new("Part")
		board.Size = Vector3.new(0.3, 2, 2)
		board.CFrame = CFrame.new(-55.69, 7, -40)
		local template = fakeDart()
		local dart = DartsServer.stickDart(board, 0.2, 0.1, template)
		local pivot = dart:GetPivot()
		local front = Darts.toWorld(board.CFrame, 0.2, 0.1, board.Size.X / 2)
		-- looking (its -Z) into the board: towards world +X here
		expect.near((pivot.LookVector - Vector3.new(1, 0, 0)).Magnitude, 0, 1e-4)
		-- on the line through the hit point, in front of the face
		local off = pivot.Position - front
		expect.near(off.Y, 0, 1e-4)
		expect.near(off.Z, 0, 1e-4)
		expect.truthy(off.X < 0)
		for _, p in dart:GetDescendants() do
			if p:IsA("BasePart") then
				expect.truthy(p.Anchored)
				expect.falsy(p.CanCollide)
			end
		end
		dart:Destroy()
		template:Destroy()
		board:Destroy()
	end)

	t.test("stickDart works without a model (a plain dart part)", function()
		local board = Instance.new("Part")
		board.Size = Vector3.new(0.3, 2, 2)
		local dart = DartsServer.stickDart(board, 0, 0, nil)
		expect.truthy(dart:IsA("Model"))
		expect.truthy(#dart:GetChildren() >= 1)
		dart:Destroy()
		board:Destroy()
	end)

	t.test("findBoard finds the Dartboard part in the kitchenette props, nil without one", function()
		local props = Instance.new("Folder")
		expect.equal(DartsServer.findBoard(props), nil)
		expect.equal(DartsServer.findBoard(nil), nil)
		local board = Instance.new("Part")
		board.Name = "Dartboard"
		board.Parent = props
		expect.equal(DartsServer.findBoard(props), board)
		props:Destroy()
	end)
end
