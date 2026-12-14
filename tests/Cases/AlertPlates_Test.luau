-- Tests for ReplicatedStorage.Shared.AlertPlates: where the alarm plates (reactor, fire) go under
-- the day timer, and how far the status lines below them move down.
return function(t)
	local AlertPlates = require(game:GetService("ReplicatedStorage").Shared.AlertPlates)
	local expect = t.expect

	local CFG = { Top = 58, Height = 36, Gap = 6 }

	t.test("layout: no plates, nothing moves", function()
		local l = AlertPlates.layout(false, false, CFG)
		expect.equal(l.Reactor, nil)
		expect.equal(l.Fire, nil)
		expect.equal(l.Shift, 0)
	end)

	t.test("layout: one plate goes right under the timer, the status lines one plate lower", function()
		local reactor = AlertPlates.layout(true, false, CFG)
		expect.equal(reactor.Reactor, 58)
		expect.equal(reactor.Fire, nil)
		expect.equal(reactor.Shift, 42)
		local fire = AlertPlates.layout(false, true, CFG)
		expect.equal(fire.Fire, 58)
		expect.equal(fire.Reactor, nil)
		expect.equal(fire.Shift, 42)
	end)

	t.test("layout: both plates, the reactor on top, the fire under it", function()
		local l = AlertPlates.layout(true, true, CFG)
		expect.equal(l.Reactor, 58)
		expect.equal(l.Fire, 100)
		expect.equal(l.Shift, 84)
	end)

	-- the solar storm's plate (user, 2026-12-14) goes under the others
	t.test("layout: the storm's plate is the lowest", function()
		local alone = AlertPlates.layout(false, false, CFG, true)
		expect.equal(alone.Storm, 58)
		expect.equal(alone.Shift, 42)
		local all = AlertPlates.layout(true, true, CFG, true)
		expect.equal(all.Fire, 100)
		expect.equal(all.Storm, 142)
		expect.equal(all.Shift, 126)
		expect.equal(AlertPlates.layout(true, true, CFG).Storm, nil)
	end)
end
