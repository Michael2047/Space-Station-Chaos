-- Tests for ReplicatedStorage.Shared.ServerRepair: the server-room memory minigame. The left screen
-- lights buttons of a 3x3 grid in a sequence; the player presses the same buttons in the same order
-- on the right screen. A wrong press starts the same sequence over.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ServerRepair = require(game:GetService("ReplicatedStorage").Shared.ServerRepair)
	local expect = t.expect
	local cfg = Config.ServerRepair

	local function rolls(list: { number }): () -> number
		local i = 0
		return function(): number
			i = math.min(i + 1, #list)
			return list[i]
		end
	end

	-- sequenceLength: 3 buttons, one more every DaysPerExtra days

	t.test("sequenceLength is StartLength, +1 every DaysPerExtra days", function()
		expect.equal(ServerRepair.sequenceLength(1, cfg), 3)
		expect.equal(ServerRepair.sequenceLength(5, cfg), 3)
		expect.equal(ServerRepair.sequenceLength(6, cfg), 4)
		expect.equal(ServerRepair.sequenceLength(10, cfg), 4)
		expect.equal(ServerRepair.sequenceLength(11, cfg), 5)
		expect.equal(ServerRepair.sequenceLength(26, cfg), 8)
	end)

	t.test("sequenceLength treats a broken day as day 1", function()
		expect.equal(ServerRepair.sequenceLength(0, cfg), 3)
		expect.equal(ServerRepair.sequenceLength(nil, cfg), 3)
		expect.equal(ServerRepair.sequenceLength(0 / 0, cfg), 3)
	end)

	-- newSequence: buttons 1..9, the same one may come back but never twice in a row

	t.test("newSequence has the asked length with buttons 1..Buttons", function()
		local sequence = ServerRepair.newSequence(6, cfg.Buttons, Random.new(3))
		expect.equal(#sequence, 6)
		for _, button in sequence do
			expect.truthy(button >= 1 and button <= cfg.Buttons and button == math.floor(button))
		end
	end)

	t.test("newSequence never lights the same button twice in a row", function()
		-- the rolls would pick button 5 three times: the second and third pick move on
		local sequence = ServerRepair.newSequence(3, 9, rolls({ 0.5, 0.5, 0.5 }))
		for i = 2, #sequence do
			expect.truthy(sequence[i] ~= sequence[i - 1])
		end
		local rng = Random.new(7)
		for _ = 1, 200 do
			local s = ServerRepair.newSequence(8, 9, rng)
			for i = 2, #s do
				expect.truthy(s[i] ~= s[i - 1])
			end
		end
	end)

	t.test("newSequence may bring a button back later (5, 2, 5)", function()
		-- first: 1 + floor(roll * 9); after that a roll picks one of the 8 others (the previous
		-- button is skipped): 0.5 -> 5, then 0.15 -> 2, then 0.4 -> 4th other than 2 = 5
		local sequence = ServerRepair.newSequence(3, 9, rolls({ 0.5, 0.15, 0.4 }))
		expect.deepEqual(sequence, { 5, 2, 5 })
	end)

	-- press: the server's judge of every press on the right screen

	t.test("press accepts the buttons in order and says Done after the last", function()
		local session = ServerRepair.newSession({ 4, 1, 9 })
		expect.equal(ServerRepair.press(session, 4), "Next")
		expect.equal(ServerRepair.press(session, 1), "Next")
		expect.equal(ServerRepair.press(session, 9), "Done")
	end)

	t.test("a wrong press says Wrong and starts the same sequence over", function()
		local session = ServerRepair.newSession({ 4, 1, 9 })
		expect.equal(ServerRepair.press(session, 4), "Next")
		expect.equal(ServerRepair.press(session, 2), "Wrong")
		expect.deepEqual(session.Sequence, { 4, 1, 9 }) -- the same sequence
		expect.equal(session.Progress, 0)
		expect.equal(ServerRepair.press(session, 4), "Next") -- from the start again
	end)

	t.test("press ignores broken input from the client and does not count it as a mistake", function()
		local session = ServerRepair.newSession({ 4, 1, 9 })
		ServerRepair.press(session, 4)
		expect.equal(ServerRepair.press(session, "4" :: any), "Ignored")
		expect.equal(ServerRepair.press(session, 0), "Ignored")
		expect.equal(ServerRepair.press(session, 10), "Ignored")
		expect.equal(ServerRepair.press(session, 1.5), "Ignored")
		expect.equal(session.Progress, 1)
	end)

	t.test("a finished session takes no more presses", function()
		local session = ServerRepair.newSession({ 2, 3, 4 })
		ServerRepair.press(session, 2)
		ServerRepair.press(session, 3)
		ServerRepair.press(session, 4)
		expect.equal(ServerRepair.press(session, 2), "Ignored")
	end)

	-- litAt: which button the left screen lights at a time after the show starts

	t.test("litAt: nothing before StartDelay, then each button for LitSeconds with a gap", function()
		local seq = { 4, 1, 9 }
		local step = cfg.LitSeconds + cfg.GapSeconds
		expect.equal(ServerRepair.litAt(0, seq, cfg), nil)
		expect.equal(ServerRepair.litAt(cfg.StartDelay - 0.05, seq, cfg), nil)
		expect.equal(ServerRepair.litAt(cfg.StartDelay + 0.05, seq, cfg), 4)
		expect.equal(ServerRepair.litAt(cfg.StartDelay + cfg.LitSeconds + cfg.GapSeconds / 2, seq, cfg), nil) -- the gap
		expect.equal(ServerRepair.litAt(cfg.StartDelay + step + 0.05, seq, cfg), 1)
		expect.equal(ServerRepair.litAt(cfg.StartDelay + 2 * step + 0.05, seq, cfg), 9)
		expect.equal(ServerRepair.litAt(cfg.StartDelay + 3 * step + 0.05, seq, cfg), nil) -- over
	end)

	t.test("showSeconds is when the last button goes dark", function()
		local step = cfg.LitSeconds + cfg.GapSeconds
		expect.near(ServerRepair.showSeconds(3, cfg), cfg.StartDelay + 2 * step + cfg.LitSeconds)
		expect.near(ServerRepair.showSeconds(0, cfg), cfg.StartDelay)
	end)

	-- pickServer: which of the servers breaks

	t.test("pickServer picks one of the servers", function()
		expect.equal(ServerRepair.pickServer(6, rolls({ 0 })), 1)
		expect.equal(ServerRepair.pickServer(6, rolls({ 0.999 })), 6)
		expect.equal(ServerRepair.pickServer(6, rolls({ 0.5 })), 4)
		local rng = Random.new(5)
		for _ = 1, 100 do
			local i = ServerRepair.pickServer(6, rng)
			expect.truthy(i >= 1 and i <= 6)
		end
	end)
end
