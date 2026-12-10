-- Tests for ReplicatedStorage.Shared.Power: which breaker trips and what a blackout cuts.
return function(t)
	local Power = require(game:GetService("ReplicatedStorage").Shared.Power)
	local expect = t.expect

	local CFG = {
		PumpsDuringBlackout = 0.3,
	}

	-- pickBreaker: which of the substation breakers trips

	t.test("pickBreaker maps the roll to a breaker number", function()
		expect.equal(Power.pickBreaker(0, 2), 1)
		expect.equal(Power.pickBreaker(0.49, 2), 1)
		expect.equal(Power.pickBreaker(0.5, 2), 2)
		expect.equal(Power.pickBreaker(0.999, 2), 2)
	end)

	t.test("pickBreaker stays in range for edge rolls", function()
		expect.equal(Power.pickBreaker(1, 2), 2)
		expect.equal(Power.pickBreaker(-0.5, 2), 1)
		expect.equal(Power.pickBreaker(0.7, 1), 1)
	end)

	-- pumpFactor: cooling pumps lose power in a blackout

	t.test("pumpFactor", function()
		expect.equal(Power.pumpFactor(false, CFG), 1)
		expect.equal(Power.pumpFactor(true, CFG), 0.3)
	end)

	-- the backup generator keeps the pumps at full power in a blackout
	t.test("pumpFactor with the backup generator", function()
		expect.equal(Power.pumpFactor(true, CFG, true), 1)
		expect.equal(Power.pumpFactor(false, CFG, true), 1)
		expect.equal(Power.pumpFactor(true, CFG, false), 0.3)
	end)

	-- statusText: the line at the bottom of the screen during a blackout

	t.test("statusText shows how long the power is off", function()
		expect.equal(Power.statusText(65), "BLACKOUT! Reset the breaker in the power room  (1:05)")
		expect.equal(Power.statusText(0), "BLACKOUT! Reset the breaker in the power room  (0:00)")
	end)

	t.test("statusText tolerates broken time", function()
		expect.equal(Power.statusText(nil), "BLACKOUT! Reset the breaker in the power room")
		expect.equal(Power.statusText(-3), "BLACKOUT! Reset the breaker in the power room  (0:00)")
	end)
end
