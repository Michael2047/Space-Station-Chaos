-- Tests for ReplicatedStorage.Shared.Cctv: when the CCTV monitor works and how cameras are cycled.
return function(t)
	local Cctv = require(game:GetService("ReplicatedStorage").Shared.Cctv)
	local expect = t.expect

	local OK = { Blackout = false, ServerMalfunction = false }

	-- isAvailable: CCTV is off during a blackout. A server malfunction only breaks the reactor
	-- dashboard (user's choice), the cameras keep working.

	t.test("isAvailable when power is on and servers work", function()
		expect.truthy(Cctv.isAvailable(OK))
		expect.truthy(Cctv.isAvailable({})) -- flags not set yet = nothing is broken
	end)

	t.test("isAvailable is false during a blackout", function()
		expect.falsy(Cctv.isAvailable({ Blackout = true, ServerMalfunction = false }))
	end)

	t.test("isAvailable stays true during a server malfunction", function()
		expect.truthy(Cctv.isAvailable({ Blackout = false, ServerMalfunction = true }))
	end)

	-- isValidStep: the client may only ask for the previous or next camera.

	t.test("isValidStep accepts only 1 and -1", function()
		expect.truthy(Cctv.isValidStep(1))
		expect.truthy(Cctv.isValidStep(-1))
		expect.falsy(Cctv.isValidStep(0))
		expect.falsy(Cctv.isValidStep(2))
		expect.falsy(Cctv.isValidStep(0.5))
		expect.falsy(Cctv.isValidStep(nil))
		expect.falsy(Cctv.isValidStep("1"))
		expect.falsy(Cctv.isValidStep(0 / 0))
	end)

	-- nextIndex wraps around both ends.

	t.test("nextIndex moves forward and back", function()
		expect.equal(Cctv.nextIndex(1, 4, 1), 2)
		expect.equal(Cctv.nextIndex(3, 4, -1), 2)
	end)

	t.test("nextIndex wraps from last to first and from first to last", function()
		expect.equal(Cctv.nextIndex(4, 4, 1), 1)
		expect.equal(Cctv.nextIndex(1, 4, -1), 4)
	end)

	t.test("nextIndex with one camera stays on it", function()
		expect.equal(Cctv.nextIndex(1, 1, 1), 1)
		expect.equal(Cctv.nextIndex(1, 1, -1), 1)
	end)

	-- A camera removed from the map can leave the index past the end: clamp back into range.
	t.test("nextIndex recovers when current is out of range", function()
		expect.equal(Cctv.nextIndex(9, 3, 1), 1)
	end)

	t.test("nextIndex throws when there are no cameras", function()
		expect.throws(function()
			Cctv.nextIndex(1, 0, 1)
		end)
	end)

	-- canView: the server decides whether a player may look through the cameras.

	t.test("canView allows a nearby player when CCTV works", function()
		local ok, reason = Cctv.canView(OK, 3, 5, 10)
		expect.truthy(ok)
		expect.equal(reason, nil)
	end)

	t.test("canView refuses when CCTV is down", function()
		local ok, reason = Cctv.canView({ Blackout = true }, 3, 5, 10)
		expect.falsy(ok)
		expect.equal(reason, "NoSignal")
	end)

	t.test("canView refuses when the map has no cameras", function()
		local ok, reason = Cctv.canView(OK, 0, 5, 10)
		expect.falsy(ok)
		expect.equal(reason, "NoCameras")
	end)

	t.test("canView refuses a player who is too far or has no character", function()
		local ok, reason = Cctv.canView(OK, 3, 10.5, 10)
		expect.falsy(ok)
		expect.equal(reason, "TooFar")
		ok, reason = Cctv.canView(OK, 3, nil, 10)
		expect.falsy(ok)
		expect.equal(reason, "TooFar")
	end)

	t.test("canView allows a player exactly at the range", function()
		expect.truthy((Cctv.canView(OK, 3, 10, 10)))
	end)

	-- hudText: the caption shown while looking through a camera.

	t.test("hudText shows camera number, total and name", function()
		expect.equal(Cctv.hudText("REACTOR CORE", 2, 4), "CAM 2/4  REACTOR CORE")
	end)

	-- Values come over the network from the server; garbage must not break the HUD.
	t.test("hudText tolerates bad values", function()
		expect.equal(Cctv.hudText(nil, nil, nil), "CAM ?/?  ")
		expect.equal(Cctv.hudText(5, "x", {}), "CAM ?/?  ")
	end)

	-- markSeen: the optional task "Inspect all cameras".

	t.test("markSeen reports true only when every camera was seen", function()
		local seen = {}
		expect.falsy(Cctv.markSeen(seen, 1, 3))
		expect.falsy(Cctv.markSeen(seen, 2, 3))
		expect.falsy(Cctv.markSeen(seen, 2, 3)) -- same camera twice does not count twice
		expect.truthy(Cctv.markSeen(seen, 3, 3))
	end)

	t.test("markSeen with one camera is done at once", function()
		expect.truthy(Cctv.markSeen({}, 1, 1))
	end)

	t.test("markSeen ignores indexes out of range", function()
		local seen = {}
		expect.falsy(Cctv.markSeen(seen, 5, 2))
		expect.falsy(Cctv.markSeen(seen, 1, 2))
	end)

	-- isCooldownOver: stops a client from spamming camera switches.

	t.test("isCooldownOver for the first request", function()
		expect.truthy(Cctv.isCooldownOver(nil, 100, 0.25))
	end)

	t.test("isCooldownOver blocks requests inside the cooldown", function()
		expect.falsy(Cctv.isCooldownOver(100, 100.1, 0.25))
		expect.truthy(Cctv.isCooldownOver(100, 100.25, 0.25))
	end)
end
