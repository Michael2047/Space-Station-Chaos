-- Tests for ReplicatedStorage.Shared.Extinguisher: charge, the spray and the wall mount.
return function(t)
	local Extinguisher = require(game:GetService("ReplicatedStorage").Shared.Extinguisher)
	local expect = t.expect

	local CFG = { Capacity = 15, SprayRange = 12, MountRange = 2 }

	-- charge: seconds of spray left

	t.test("drain uses up charge while spraying, never below 0", function()
		expect.near(Extinguisher.drain(15, 0.5, CFG), 14.5)
		expect.equal(Extinguisher.drain(0.2, 1, CFG), 0)
		expect.equal(Extinguisher.drain(0, 1, CFG), 0)
	end)

	t.test("drain ignores broken input", function()
		expect.equal(Extinguisher.drain(10, -1, CFG), 10)
		expect.equal(Extinguisher.drain(10, 0 / 0, CFG), 10)
		expect.equal(Extinguisher.drain(nil, 1, CFG), 0) -- no charge known: empty
	end)

	t.test("canSpray only with charge left", function()
		expect.truthy(Extinguisher.canSpray(0.1))
		expect.falsy(Extinguisher.canSpray(0))
		expect.falsy(Extinguisher.canSpray(nil))
		expect.falsy(Extinguisher.canSpray(0 / 0))
	end)

	t.test("percent of the full charge, rounded", function()
		expect.equal(Extinguisher.percent(15, CFG), 100)
		expect.equal(Extinguisher.percent(9, CFG), 60)
		expect.equal(Extinguisher.percent(0, CFG), 0)
		expect.equal(Extinguisher.percent(nil, CFG), 0)
	end)

	t.test("chargeText for the bar and the name", function()
		expect.equal(Extinguisher.chargeText(9, CFG), "60%")
		expect.equal(Extinguisher.chargeText(0, CFG), "empty")
	end)

	-- sprayEnd: where the spray reaches (FireServer checks it against fires)

	t.test("sprayEnd reaches SprayRange along the look without obstacles", function()
		local finish = Extinguisher.sprayEnd(Vector3.zero, Vector3.new(0, 0, -3), nil, CFG)
		expect.near((finish - Vector3.new(0, 0, -12)).Magnitude, 0)
	end)

	t.test("sprayEnd stops where it hits something", function()
		local finish = Extinguisher.sprayEnd(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 0, -4), CFG)
		expect.near((finish - Vector3.new(0, 0, -4)).Magnitude, 0)
	end)

	-- aimDirection: where the client says it looks (only a direction, so it is safe to use);
	-- anything broken falls back to the way the character faces

	t.test("aimDirection makes the client's look a unit vector", function()
		local d = Extinguisher.aimDirection(Vector3.new(0, 0, -5), Vector3.new(1, 0, 0))
		expect.near((d - Vector3.new(0, 0, -1)).Magnitude, 0)
	end)

	t.test("aimDirection falls back for broken input", function()
		local fallback = Vector3.new(1, 0, 0)
		expect.equal(Extinguisher.aimDirection(nil, fallback), fallback)
		expect.equal(Extinguisher.aimDirection("up", fallback), fallback)
		expect.equal(Extinguisher.aimDirection(Vector3.zero, fallback), fallback)
		expect.equal(Extinguisher.aimDirection(Vector3.new(0 / 0, 0, 1), fallback), fallback)
		expect.equal(Extinguisher.aimDirection(Vector3.new(math.huge, 0, 1), fallback), fallback)
	end)

	-- the wall mount: an extinguisher close to a free mount hangs itself up

	t.test("shouldMount when close to a free mount", function()
		expect.truthy(Extinguisher.shouldMount(Vector3.new(0, 0, 1.5), Vector3.zero, true, CFG))
		expect.falsy(Extinguisher.shouldMount(Vector3.new(0, 0, 2.5), Vector3.zero, true, CFG))
		expect.falsy(Extinguisher.shouldMount(Vector3.new(0, 0, 1), Vector3.zero, false, CFG)) -- taken
	end)
end
