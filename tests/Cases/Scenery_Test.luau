-- Tests for ReplicatedStorage.Shared.Scenery: the meadow, mountains and river around the station are
-- drawn only by clients that are outside (or about to step out), so nobody inside pays for them and
-- the server never touches them. Config.Scenery holds the zones and timings.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Scenery = require(ReplicatedStorage.Shared.Scenery)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local BOX = { Min = Vector3.new(0, 0, 0), Max = Vector3.new(10, 10, 10) }
	local OTHER = { Min = Vector3.new(100, 0, 100), Max = Vector3.new(110, 10, 110) }

	t.test("Config.Scenery: positive poll and hide delay", function()
		local c = Config.Scenery
		expect.truthy(c.PollInterval > 0 and c.PollInterval <= 1)
		expect.truthy(c.HideDelay > 0)
		expect.truthy(c.RippleSpeed > 0)
	end)

	-- the ship (user, 2026-12-10): there is no meadow in space; the stars are the sky box, so no
	-- zone puts the old station's scenery into the world
	t.test("Config.Scenery has no zones on the ship", function()
		expect.equal(#Config.Scenery.Zones, 0)
		expect.falsy(Scenery.inZone(Vector3.new(0, 4, 0), Config.Scenery.Zones))
	end)

	t.test("inZone: inside, on the edge and outside a box", function()
		expect.truthy(Scenery.inZone(Vector3.new(5, 5, 5), { BOX }))
		expect.truthy(Scenery.inZone(Vector3.new(10, 0, 10), { BOX }))
		expect.falsy(Scenery.inZone(Vector3.new(10.1, 5, 5), { BOX }))
		expect.falsy(Scenery.inZone(Vector3.new(5, -1, 5), { BOX }))
	end)

	t.test("inZone: any of several boxes counts", function()
		expect.truthy(Scenery.inZone(Vector3.new(105, 5, 105), { BOX, OTHER }))
		expect.falsy(Scenery.inZone(Vector3.new(50, 5, 50), { BOX, OTHER }))
	end)

	t.test("inZone: no position or no zones is never inside", function()
		expect.falsy(Scenery.inZone(nil, { BOX }))
		expect.falsy(Scenery.inZone(Vector3.new(5, 5, 5), {}))
		expect.falsy(Scenery.inZone(Vector3.new(5, 5, 5), nil))
	end)

	t.test("anyInZone: the body or the camera (CCTV view of the substation) is enough", function()
		local zones = { BOX }
		expect.truthy(Scenery.anyInZone({ Vector3.new(50, 0, 50), Vector3.new(1, 1, 1) }, zones))
		expect.truthy(Scenery.anyInZone({ nil :: any, Vector3.new(1, 1, 1) }, zones))
		expect.falsy(Scenery.anyInZone({ Vector3.new(50, 0, 50) }, zones))
		expect.falsy(Scenery.anyInZone({}, zones))
	end)

	t.test("shouldShow: shows at once when inside", function()
		expect.truthy(Scenery.shouldShow(true, 100, nil, 3))
		expect.truthy(Scenery.shouldShow(true, 100, 0, 3))
	end)

	t.test("shouldShow: keeps showing for HideDelay after leaving, then hides", function()
		expect.truthy(Scenery.shouldShow(false, 102, 100, 3))
		expect.truthy(Scenery.shouldShow(false, 102.99, 100, 3))
		expect.falsy(Scenery.shouldShow(false, 103, 100, 3))
		expect.falsy(Scenery.shouldShow(false, 500, 100, 3))
	end)

	t.test("shouldShow: never been inside means hidden", function()
		expect.falsy(Scenery.shouldShow(false, 100, nil, 3))
	end)

	t.test("shouldShow: a zero delay hides the moment you leave", function()
		expect.falsy(Scenery.shouldShow(false, 100, 100, 0))
	end)

	t.test("rippleDistance: moves with time and wraps around the segment length", function()
		expect.near(Scenery.rippleDistance(0, 0, 10, 2), 0)
		expect.near(Scenery.rippleDistance(0, 1, 10, 2), 2)
		expect.near(Scenery.rippleDistance(3, 1, 10, 2), 5)
		expect.near(Scenery.rippleDistance(0, 6, 10, 2), 2) -- 12 wraps to 2
		expect.near(Scenery.rippleDistance(9, 1, 10, 2), 1) -- 11 wraps to 1
	end)

	t.test("rippleDistance: a zero or broken length stays at the start", function()
		expect.near(Scenery.rippleDistance(3, 5, 0, 2), 0)
		expect.near(Scenery.rippleDistance(3, 5, -4, 2), 0)
		expect.near(Scenery.rippleDistance(3, 5, 0 / 0, 2), 0)
	end)
end
