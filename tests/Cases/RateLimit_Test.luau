-- Tests for ReplicatedStorage.Shared.RateLimit: how often a player may fire one RemoteEvent (a token
-- bucket: Burst at once, then Rate per second), and when a spammer gets kicked.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local RateLimit = require(ReplicatedStorage.Shared.RateLimit)
	local expect = t.expect

	local CFG = { Rate = 10, Burst = 5, KickDrops = 20, KickWindowSeconds = 10 }

	t.test("Config.RemoteGuard: 15 a second with a reserve of 30; a kick for 200 drops in 10 s", function()
		local cfg = Config.RemoteGuard
		expect.equal(cfg.Rate, 15)
		expect.equal(cfg.Burst, 30)
		expect.equal(cfg.KickDrops, 200)
		expect.equal(cfg.KickWindowSeconds, 10)
		expect.equal(type(cfg.KickMessage), "string")
		-- the busiest honest sender: the extinguisher's aim, 10 a second, plus a few clicks
		expect.truthy(cfg.Rate > 10)
	end)

	t.test("take: a full bucket lets Burst through at once, then refuses", function()
		local bucket = RateLimit.newBucket(CFG, 100)
		for _ = 1, 5 do
			expect.truthy(RateLimit.take(bucket, 100, CFG))
		end
		expect.falsy(RateLimit.take(bucket, 100, CFG))
	end)

	t.test("take: the bucket refills at Rate per second, never above Burst", function()
		local bucket = RateLimit.newBucket(CFG, 0)
		for _ = 1, 5 do
			RateLimit.take(bucket, 0, CFG)
		end
		expect.falsy(RateLimit.take(bucket, 0.05, CFG)) -- half a token back
		expect.truthy(RateLimit.take(bucket, 0.1, CFG)) -- one token
		-- a long quiet time: only Burst again
		local passed = 0
		for _ = 1, 20 do
			if RateLimit.take(bucket, 100, CFG) then
				passed += 1
			end
		end
		expect.equal(passed, 5)
	end)

	t.test("take: a steady Rate per second always passes", function()
		local bucket = RateLimit.newBucket(CFG, 0)
		for i = 1, 200 do
			expect.truthy(RateLimit.take(bucket, i / CFG.Rate, CFG))
		end
	end)

	t.test("take: time going backwards or broken gives nothing back", function()
		local bucket = RateLimit.newBucket(CFG, 50)
		for _ = 1, 5 do
			RateLimit.take(bucket, 50, CFG)
		end
		expect.falsy(RateLimit.take(bucket, 10, CFG))
		expect.falsy(RateLimit.take(bucket, 0 / 0, CFG))
		expect.falsy(RateLimit.take(bucket, math.huge, CFG))
		expect.truthy(RateLimit.take(bucket, 50.2, CFG)) -- still refills from the last good time
	end)

	-- drops: refused messages count towards a kick, inside KickWindowSeconds

	t.test("drop: kick only once KickDrops refused messages came within the window", function()
		local strikes = RateLimit.newStrikes()
		for i = 1, 19 do
			expect.falsy(RateLimit.drop(strikes, i * 0.1, CFG))
		end
		expect.truthy(RateLimit.drop(strikes, 2, CFG))
	end)

	t.test("drop: an old window is forgotten; a little spam now and then never kicks", function()
		local strikes = RateLimit.newStrikes()
		for i = 1, 19 do
			RateLimit.drop(strikes, i * 0.1, CFG)
		end
		expect.falsy(RateLimit.drop(strikes, 11, CFG)) -- a new window
		for minute = 1, 30 do
			for i = 1, 10 do
				expect.falsy(RateLimit.drop(strikes, 20 + minute * 60 + i * 0.01, CFG))
			end
		end
	end)
end
