-- Tests for ReplicatedStorage.Shared.Intercom: who may talk through the Control Room microphone.
return function(t)
	local Intercom = require(game:GetService("ReplicatedStorage").Shared.Intercom)
	local expect = t.expect

	-- Stand-ins for Player objects: only identity matters.
	local alice = { Name = "Alice" }
	local bob = { Name = "Bob" }

	local OK = { Blackout = false }

	-- isAvailable: speakers need electricity.

	t.test("isAvailable when power is on", function()
		expect.truthy(Intercom.isAvailable(OK))
		expect.truthy(Intercom.isAvailable({}))
	end)

	t.test("isAvailable is false during a blackout", function()
		expect.falsy(Intercom.isAvailable({ Blackout = true }))
	end)

	-- Server malfunction breaks cameras, not speakers.
	t.test("isAvailable ignores a server malfunction", function()
		expect.truthy(Intercom.isAvailable({ ServerMalfunction = true }))
	end)

	-- decideToggle: pressing the microphone prompt.

	t.test("decideToggle starts when nobody talks", function()
		expect.equal(Intercom.decideToggle(nil, alice, OK, 3, 8), "Start")
	end)

	t.test("decideToggle stops when the speaker presses again", function()
		expect.equal(Intercom.decideToggle(alice, alice, OK, 3, 8), "Stop")
	end)

	-- Only one microphone: a second player cannot cut in.
	t.test("decideToggle is Busy when someone else talks", function()
		expect.equal(Intercom.decideToggle(alice, bob, OK, 3, 8), "Busy")
	end)

	-- The speaker can always switch off, even in a blackout.
	t.test("decideToggle lets the speaker stop during a blackout", function()
		expect.equal(Intercom.decideToggle(alice, alice, { Blackout = true }, 3, 8), "Stop")
	end)

	t.test("decideToggle is Unavailable during a blackout", function()
		expect.equal(Intercom.decideToggle(nil, alice, { Blackout = true }, 3, 8), "Unavailable")
	end)

	t.test("decideToggle is TooFar for a distant player or no character", function()
		expect.equal(Intercom.decideToggle(nil, alice, OK, 9, 8), "TooFar")
		expect.equal(Intercom.decideToggle(nil, alice, OK, nil, 8), "TooFar")
	end)

	t.test("decideToggle with no requester is ignored", function()
		expect.equal(Intercom.decideToggle(nil, nil, OK, 3, 8), "Ignored")
	end)

	-- hasTalkedLongEnough: the optional task "Make an announcement".

	t.test("hasTalkedLongEnough after the required time on air", function()
		expect.falsy(Intercom.hasTalkedLongEnough(100, 104.9, 5))
		expect.truthy(Intercom.hasTalkedLongEnough(100, 105, 5))
	end)

	t.test("hasTalkedLongEnough is false when nobody is on air", function()
		expect.falsy(Intercom.hasTalkedLongEnough(nil, 200, 5))
	end)

	-- shouldStop: checked every tick while someone talks.

	t.test("shouldStop is false while the speaker stays near and power is on", function()
		expect.falsy(Intercom.shouldStop(OK, 3, 8, true))
	end)

	t.test("shouldStop when the speaker walks away", function()
		expect.truthy(Intercom.shouldStop(OK, 8.5, 8, true))
		expect.truthy(Intercom.shouldStop(OK, nil, 8, true))
	end)

	t.test("shouldStop on blackout", function()
		expect.truthy(Intercom.shouldStop({ Blackout = true }, 3, 8, true))
	end)

	t.test("shouldStop when the speaker died", function()
		expect.truthy(Intercom.shouldStop(OK, 3, 8, false))
	end)
end
