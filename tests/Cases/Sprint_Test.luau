-- Tests for ReplicatedStorage.Shared.Sprint: speed choice and server-side request handling.
return function(t)
	local Sprint = require(game:GetService("ReplicatedStorage").Shared.Sprint)
	local expect = t.expect

	local MOVEMENT = { WalkSpeed = 10, SprintSpeed = 20 }

	-- Stand-in for a Humanoid: only the fields Sprint uses.
	local function makeHumanoid(health)
		return { Health = health or 100, WalkSpeed = 10 }
	end

	-- getWalkSpeed

	-- Sprinting gives the sprint speed from config.
	t.test("getWalkSpeed returns sprint speed when sprinting", function()
		expect.equal(Sprint.getWalkSpeed(true, MOVEMENT), 20)
	end)

	-- Not sprinting gives the normal walk speed from config.
	t.test("getWalkSpeed returns walk speed when not sprinting", function()
		expect.equal(Sprint.getWalkSpeed(false, MOVEMENT), 10)
	end)

	-- A non-boolean flag is a programming error.
	t.test("getWalkSpeed throws on non-boolean flag", function()
		expect.throws(function()
			Sprint.getWalkSpeed(nil, MOVEMENT)
		end)
	end)

	-- Missing config is a programming error, not a silent 0 speed.
	t.test("getWalkSpeed throws on missing config", function()
		expect.throws(function()
			Sprint.getWalkSpeed(true, nil)
		end)
		expect.throws(function()
			Sprint.getWalkSpeed(true, { WalkSpeed = 10 })
		end)
	end)

	-- isValidRequest

	-- Only true/false are accepted from the client.
	t.test("isValidRequest accepts booleans only", function()
		expect.truthy(Sprint.isValidRequest(true))
		expect.truthy(Sprint.isValidRequest(false))
		expect.falsy(Sprint.isValidRequest(nil))
		expect.falsy(Sprint.isValidRequest(1))
		expect.falsy(Sprint.isValidRequest("true"))
		expect.falsy(Sprint.isValidRequest({}))
	end)

	-- handleRequest

	-- A valid request to sprint sets the humanoid to sprint speed.
	t.test("handleRequest sets sprint speed", function()
		local humanoid = makeHumanoid()
		expect.truthy(Sprint.handleRequest(humanoid, true, MOVEMENT))
		expect.equal(humanoid.WalkSpeed, 20)
	end)

	-- A valid request to stop sprinting returns to walk speed.
	t.test("handleRequest returns to walk speed", function()
		local humanoid = makeHumanoid()
		humanoid.WalkSpeed = 20
		expect.truthy(Sprint.handleRequest(humanoid, false, MOVEMENT))
		expect.equal(humanoid.WalkSpeed, 10)
	end)

	-- Garbage from a client is ignored and never throws or changes speed.
	t.test("handleRequest ignores invalid client values", function()
		local bads = table.pack(nil, 1, 999, "true", {})
		for i = 1, bads.n do
			local bad = bads[i]
			local humanoid = makeHumanoid()
			expect.falsy(Sprint.handleRequest(humanoid, bad, MOVEMENT))
			expect.equal(humanoid.WalkSpeed, 10)
		end
	end)

	-- A player without a character (respawning, just left) is ignored safely.
	t.test("handleRequest ignores missing humanoid", function()
		expect.falsy(Sprint.handleRequest(nil, true, MOVEMENT))
	end)

	-- Dead characters cannot change speed.
	t.test("handleRequest ignores dead humanoid", function()
		local humanoid = makeHumanoid(0)
		expect.falsy(Sprint.handleRequest(humanoid, true, MOVEMENT))
		expect.equal(humanoid.WalkSpeed, 10)
	end)

	-- Tired (did not go to bed): slower walking, no sprint.

	t.test("getWalkSpeed uses the tired speed, sprinting or not", function()
		expect.equal(Sprint.getWalkSpeed(true, MOVEMENT, 7), 7)
		expect.equal(Sprint.getWalkSpeed(false, MOVEMENT, 7), 7)
	end)

	t.test("handleRequest keeps a tired player at the tired speed", function()
		local humanoid = makeHumanoid()
		expect.truthy(Sprint.handleRequest(humanoid, true, MOVEMENT, 7))
		expect.equal(humanoid.WalkSpeed, 7)
	end)

	-- A broken tired speed must not stop the player.
	t.test("getWalkSpeed ignores a broken tired speed", function()
		expect.equal(Sprint.getWalkSpeed(true, MOVEMENT, 0 / 0), 20)
		expect.equal(Sprint.getWalkSpeed(true, MOVEMENT, -1), 20)
	end)

	-- speed multiplier (adrenaline): applies on top of walking, sprinting and the slow limits

	t.test("getWalkSpeed applies a multiplier", function()
		expect.near(Sprint.getWalkSpeed(false, MOVEMENT, nil, 1.1), 11)
		expect.near(Sprint.getWalkSpeed(true, MOVEMENT, nil, 1.1), 22)
		expect.near(Sprint.getWalkSpeed(true, MOVEMENT, 7, 1.1), 7.7) -- a limit is boosted too
	end)

	t.test("getWalkSpeed ignores a broken multiplier", function()
		expect.equal(Sprint.getWalkSpeed(false, MOVEMENT, nil, 0 / 0), 10)
		expect.equal(Sprint.getWalkSpeed(false, MOVEMENT, nil, -2), 10)
	end)

	t.test("handleRequest applies the multiplier", function()
		local humanoid = makeHumanoid()
		expect.truthy(Sprint.handleRequest(humanoid, true, MOVEMENT, nil, 1.1))
		expect.near(humanoid.WalkSpeed, 22)
	end)

	-- isTired: the player attribute TiredUntil holds a server time.

	t.test("isTired until the time runs out", function()
		expect.truthy(Sprint.isTired(160, 100))
		expect.falsy(Sprint.isTired(160, 160))
		expect.falsy(Sprint.isTired(160, 200))
	end)

	t.test("isTired is false without a valid time", function()
		expect.falsy(Sprint.isTired(nil, 100))
		expect.falsy(Sprint.isTired("160", 100))
		expect.falsy(Sprint.isTired(0 / 0, 100))
	end)
end
