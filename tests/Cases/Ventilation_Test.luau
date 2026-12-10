-- Tests for ReplicatedStorage.Shared.Ventilation: the clogged propeller and the radiation background.
return function(t)
	local Ventilation = require(game:GetService("ReplicatedStorage").Shared.Ventilation)
	local expect = t.expect

	-- a fake random that always returns the middle of the range (repeatable)
	local function middle(min: number, max: number): number
		return (min + max) / 2
	end
	local function lowest(min: number, _max: number): number
		return min
	end
	local function highest(_min: number, max: number): number
		return max
	end

	local CFG = {
		TrashCount = 5,
		TrashMinDistance = 0.35,
		TrashMaxDistance = 0.75,
		TrashAngleJitter = 15,
		BackgroundStart = 0.1,
		BackgroundPerMinute = 0.1,
		BackgroundMax = 0.5,
	}

	-- newClog: pieces of trash spread around the propeller

	t.test("newClog makes the asked number of pieces", function()
		expect.equal(#Ventilation.newClog(5, middle, CFG), 5)
		expect.equal(#Ventilation.newClog(1, middle, CFG), 1)
	end)

	t.test("newClog spreads the pieces evenly around the circle", function()
		local clog = Ventilation.newClog(4, middle, CFG)
		expect.near(clog[1].Angle, 0)
		expect.near(clog[2].Angle, 90)
		expect.near(clog[3].Angle, 180)
		expect.near(clog[4].Angle, 270)
	end)

	t.test("newClog keeps pieces inside the propeller (distance range from the config)", function()
		for _, random in { lowest, middle, highest } do
			for _, piece in Ventilation.newClog(5, random, CFG) do
				expect.truthy(piece.Distance >= CFG.TrashMinDistance and piece.Distance <= CFG.TrashMaxDistance)
				expect.truthy(piece.Distance < 1) -- 1 = the propeller's edge
			end
		end
	end)

	t.test("newClog jitters angles at most by TrashAngleJitter", function()
		local low = Ventilation.newClog(4, lowest, CFG)
		local high = Ventilation.newClog(4, highest, CFG)
		expect.near(low[2].Angle, 90 - CFG.TrashAngleJitter)
		expect.near(high[2].Angle, 90 + CFG.TrashAngleJitter)
	end)

	t.test("newClog with no pieces throws", function()
		expect.throws(function()
			Ventilation.newClog(0, middle, CFG)
		end)
	end)

	-- pull: one piece removed; input comes from the client, anything odd is refused

	t.test("pull removes a piece once", function()
		local clog = Ventilation.newClog(3, middle, CFG)
		local removed = {}
		expect.truthy(Ventilation.pull(clog, removed, 2))
		expect.falsy(Ventilation.pull(clog, removed, 2)) -- already out
		expect.truthy(removed[2])
	end)

	t.test("pull refuses bad indexes", function()
		local clog = Ventilation.newClog(3, middle, CFG)
		local removed = {}
		for _, bad in { 0, 4, -1, 1.5, "1", nil, 0 / 0, math.huge, {} } do
			expect.falsy(Ventilation.pull(clog, removed, bad))
		end
		expect.equal(next(removed), nil)
	end)

	t.test("isCleared only when every piece is out", function()
		local clog = Ventilation.newClog(3, middle, CFG)
		local removed = {}
		expect.falsy(Ventilation.isCleared(clog, removed))
		Ventilation.pull(clog, removed, 1)
		Ventilation.pull(clog, removed, 3)
		expect.falsy(Ventilation.isCleared(clog, removed))
		Ventilation.pull(clog, removed, 2)
		expect.truthy(Ventilation.isCleared(clog, removed))
	end)

	-- backgroundRate: % per second inside the building while the ventilation is broken

	t.test("no background while the ventilation works", function()
		expect.equal(Ventilation.backgroundRate(nil, true, CFG), 0)
	end)

	t.test("no background outside the building", function()
		expect.equal(Ventilation.backgroundRate(120, false, CFG), 0)
	end)

	t.test("background starts at BackgroundStart and grows every minute", function()
		expect.near(Ventilation.backgroundRate(0, true, CFG), 0.1)
		expect.near(Ventilation.backgroundRate(30, true, CFG), 0.15)
		expect.near(Ventilation.backgroundRate(60, true, CFG), 0.2)
		expect.near(Ventilation.backgroundRate(180, true, CFG), 0.4)
	end)

	t.test("background stops growing at BackgroundMax", function()
		expect.near(Ventilation.backgroundRate(240, true, CFG), 0.5)
		expect.near(Ventilation.backgroundRate(10000, true, CFG), 0.5)
	end)

	t.test("background with odd time counts as just broken", function()
		expect.near(Ventilation.backgroundRate(-5, true, CFG), 0.1)
		expect.near(Ventilation.backgroundRate(0 / 0, true, CFG), 0.1)
	end)
end
