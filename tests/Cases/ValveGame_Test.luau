-- Tests for ReplicatedStorage.Shared.ValveGame: the basement valve mini game. A/D turn the valve's
-- needle on a dial (-MaxAngle..MaxAngle); the green zone drives along the dial and turns at random.
-- Keeping the needle in it fills a bar (it drains outside); a full bar opens the valve. The zone's path
-- comes from a seed, so client and server see the same zone; the server refuses a bar filled too fast.
return function(t)
	local ValveGame = require(game:GetService("ReplicatedStorage").Shared.ValveGame)
	local expect = t.expect

	local CFG = {
		TurnSpeed = 100, -- degrees per second
		ZoneWidth = 20, -- degrees
		MaxAngle = 135,
		MinJump = 60,
		ZoneSpeed = 50, -- degrees per second
		TurnMinSeconds = 1,
		TurnMaxSeconds = 2,
		TurnChance = 0.6,
		FillSeconds = 5,
		DrainRate = 0.5,
		LagTolerance = 0.25,
	}

	-- turn: the needle moves with A / D and stops at the ends of the dial

	t.test("turn moves the needle by speed * time", function()
		expect.near(ValveGame.turn(0, 1, 0.5, CFG), 50)
		expect.near(ValveGame.turn(0, -1, 0.5, CFG), -50)
		expect.near(ValveGame.turn(10, 0, 0.5, CFG), 10)
	end)

	t.test("turn stops at the ends of the dial", function()
		expect.equal(ValveGame.turn(130, 1, 1, CFG), 135)
		expect.equal(ValveGame.turn(-130, -1, 1, CFG), -135)
	end)

	t.test("turn: a broken time is no movement, a broken angle starts from 0", function()
		expect.equal(ValveGame.turn(10, 1, 0 / 0, CFG), 10)
		expect.equal(ValveGame.turn(10, 1, -1, CFG), 10)
		expect.near(ValveGame.turn(0 / 0, 1, 0.1, CFG), 10)
		expect.equal(ValveGame.turn(0 / 0, 0, 0.1, CFG), 0)
	end)

	-- inZone: the needle is inside the green zone (edges included)

	t.test("inZone", function()
		expect.truthy(ValveGame.inZone(40, 40, CFG))
		expect.truthy(ValveGame.inZone(50, 40, CFG))
		expect.truthy(ValveGame.inZone(30, 40, CFG))
		expect.falsy(ValveGame.inZone(51, 40, CFG))
		expect.falsy(ValveGame.inZone(0 / 0, 40, CFG))
	end)

	-- pickZone: a new zone on the dial, at least MinJump away from the last one

	t.test("pickZone keeps the whole zone on the dial", function()
		for _, roll in { 0, 0.25, 0.5, 0.75, 0.9999 } do
			local center = ValveGame.pickZone(roll, nil, CFG)
			expect.truthy(center - 10 >= -135 and center + 10 <= 135)
		end
	end)

	t.test("pickZone jumps at least MinJump away from the last zone", function()
		for _, previous in { -120, -40, 0, 40, 120 } do
			for _, roll in { 0, 0.1, 0.3, 0.5, 0.7, 0.9, 0.9999 } do
				local center = ValveGame.pickZone(roll, previous, CFG)
				expect.truthy(math.abs(center - previous) >= 60 - 1e-6)
				expect.truthy(center - 10 >= -135 - 1e-6 and center + 10 <= 135 + 1e-6)
			end
		end
	end)

	t.test("pickZone treats a broken roll as 0", function()
		expect.equal(ValveGame.pickZone(0 / 0, nil, CFG), ValveGame.pickZone(0, nil, CFG))
	end)

	-- rand01: the same numbers from the same seed on every machine

	t.test("rand01 is in 0..1, repeatable, and differs between steps and seeds", function()
		local seen = {}
		for k = 0, 50 do
			local r = ValveGame.rand01(12345, k)
			expect.truthy(r >= 0 and r < 1)
			expect.equal(ValveGame.rand01(12345, k), r)
			seen[math.floor(r * 10)] = true
		end
		local buckets = 0
		for _ in seen do
			buckets += 1
		end
		expect.truthy(buckets >= 7) -- spread over the range, not stuck
		expect.truthy(ValveGame.rand01(1, 3) ~= ValveGame.rand01(2, 3))
		expect.truthy(ValveGame.rand01(7, 1) ~= ValveGame.rand01(7, 2))
	end)

	t.test("rand01 survives broken input", function()
		local r = ValveGame.rand01(0 / 0, -5)
		expect.truthy(r >= 0 and r < 1)
	end)

	-- zoneAt: where the moving zone is t seconds after the start

	local function onDial(z: number): boolean
		return z - CFG.ZoneWidth / 2 >= -CFG.MaxAngle - 1e-6 and z + CFG.ZoneWidth / 2 <= CFG.MaxAngle + 1e-6
	end

	t.test("zoneAt starts at least MinJump from the needle (0) and stays on the dial", function()
		for seed = 1, 40 do
			local z0 = ValveGame.zoneAt(seed, 0, CFG)
			expect.truthy(math.abs(z0) >= CFG.MinJump - 1e-6)
			for i = 0, 300 do
				expect.truthy(onDial(ValveGame.zoneAt(seed, i * 0.1, CFG)))
			end
		end
	end)

	t.test("zoneAt moves at ZoneSpeed: never faster, and it does move", function()
		for seed = 1, 20 do
			local moved = 0
			local prev = ValveGame.zoneAt(seed, 0, CFG)
			for i = 1, 200 do
				local z = ValveGame.zoneAt(seed, i * 0.05, CFG)
				expect.truthy(math.abs(z - prev) <= CFG.ZoneSpeed * 0.05 + 1e-6)
				moved += math.abs(z - prev)
				prev = z
			end
			-- always moving (a turn or bounce inside a sample hides a little of the path)
			expect.truthy(moved > CFG.ZoneSpeed * 10 * 0.8)
		end
	end)

	t.test("zoneAt turns around sometimes (not a straight run to an edge)", function()
		local turned = false
		for seed = 1, 20 do
			local dirs = {}
			local prev = ValveGame.zoneAt(seed, 0, CFG)
			for i = 1, 100 do
				local z = ValveGame.zoneAt(seed, i * 0.1, CFG)
				local d = if z > prev then 1 else -1
				-- a turn away from the edges is a random turn, not a bounce
				if #dirs > 0 and dirs[#dirs] ~= d and onDial(z + 2 * CFG.ZoneSpeed * 0.1) and onDial(z - 2 * CFG.ZoneSpeed * 0.1) then
					turned = true
				end
				table.insert(dirs, d)
				prev = z
			end
		end
		expect.truthy(turned)
	end)

	t.test("zoneAt is the same for the same seed and time (client and server agree)", function()
		expect.equal(ValveGame.zoneAt(99, 7.25, CFG), ValveGame.zoneAt(99, 7.25, CFG))
		expect.truthy(ValveGame.zoneAt(99, 3, CFG) ~= ValveGame.zoneAt(100, 3, CFG))
	end)

	t.test("zoneAt of a broken or negative time is the start", function()
		local z0 = ValveGame.zoneAt(5, 0, CFG)
		expect.equal(ValveGame.zoneAt(5, -3, CFG), z0)
		expect.equal(ValveGame.zoneAt(5, 0 / 0, CFG), z0)
		expect.equal(ValveGame.zoneAt(5, math.huge, CFG), z0)
	end)

	-- fill: the bar grows in the zone and drains (slower) outside

	t.test("fill grows by dt in the zone and drains by dt * DrainRate outside", function()
		expect.near(ValveGame.fill(1, true, 0.5, CFG), 1.5)
		expect.near(ValveGame.fill(1, false, 0.5, CFG), 0.75)
	end)

	t.test("fill stays between 0 and FillSeconds", function()
		expect.equal(ValveGame.fill(4.9, true, 1, CFG), 5)
		expect.equal(ValveGame.fill(0.1, false, 1, CFG), 0)
	end)

	t.test("fill ignores broken numbers", function()
		expect.equal(ValveGame.fill(2, true, 0 / 0, CFG), 2)
		expect.equal(ValveGame.fill(2, true, -1, CFG), 2)
		expect.equal(ValveGame.fill(0 / 0, true, 0.5, CFG), 0.5)
	end)

	t.test("isFull at FillSeconds", function()
		expect.truthy(ValveGame.isFull(5, CFG))
		expect.falsy(ValveGame.isFull(4.99, CFG))
		expect.falsy(ValveGame.isFull(0 / 0, CFG))
	end)

	-- the server's session and its check of the win

	t.test("newSession keeps the seed and the start time", function()
		local s = ValveGame.newSession(100, 4242)
		expect.equal(s.Seed, 4242)
		expect.equal(s.Start, 100)
	end)

	t.test("finish: Done once FillSeconds could have passed, TooFast before", function()
		local s = ValveGame.newSession(100, 1)
		expect.equal(ValveGame.finish(s, 102, CFG), "TooFast")
		expect.equal(ValveGame.finish(s, 105, CFG), "Done")
		expect.equal(ValveGame.finish(s, 104.8, CFG), "Done") -- within the lag tolerance
		expect.equal(ValveGame.finish(s, 104.7, CFG), "TooFast")
		expect.equal(ValveGame.finish(s, 0 / 0, CFG), "TooFast")
	end)

	-- texts on the basement screen above the pipes

	local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
	local GREEN, YELLOW, RED = Palette.StatusGreen:ToHex(), Palette.HazardYellow:ToHex(), Palette.AlarmRed:ToHex()
	local PIPES = { PipeWarning = 0.85, PipeDanger = 0.7 }

	local function plain(text: string): string
		return (text:gsub("<[^>]+>", ""))
	end

	t.test("statusText says what the valve does and how clean the pipes are, in plain words", function()
		expect.equal(plain(ValveGame.statusText(25.2, 0.784, PIPES)), "COOLING VALVE: OPEN 0:26\nPIPES CLEAN: 78%")
		expect.equal(plain(ValveGame.statusText(0, 1, PIPES)), "COOLING VALVE: CLOSED\nPIPES CLEAN: 100%")
		expect.equal(plain(ValveGame.statusText(nil, nil, PIPES)), "COOLING VALVE: CLOSED\nPIPES CLEAN: --")
	end)

	t.test("statusText colors: open green, closed yellow; pipes green, yellow, red as they clog", function()
		local open = ValveGame.statusText(25, 1, PIPES)
		expect.truthy(open:find('<font color="#' .. GREEN .. '">OPEN 0:25</font>', 1, true) ~= nil)
		local closed = ValveGame.statusText(0, 1, PIPES)
		expect.truthy(closed:find('<font color="#' .. YELLOW .. '">CLOSED</font>', 1, true) ~= nil)
		expect.truthy(closed:find('<font color="#' .. GREEN .. '">100%</font>', 1, true) ~= nil)
		expect.truthy(ValveGame.statusText(0, 0.8, PIPES):find('<font color="#' .. YELLOW .. '">80%</font>', 1, true) ~= nil)
		expect.truthy(ValveGame.statusText(0, 0.65, PIPES):find('<font color="#' .. RED .. '">65%</font>', 1, true) ~= nil)
	end)

	t.test("Config.Valve has the pipe color limits, warning above danger", function()
		local cfg = require(game:GetService("ReplicatedStorage").Shared.Config).Valve
		expect.truthy(type(cfg.PipeWarning) == "number" and type(cfg.PipeDanger) == "number")
		expect.truthy(cfg.PipeWarning > cfg.PipeDanger)
	end)
end
