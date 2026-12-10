-- Tests for StarterPlayerScripts.Client.EffectController: getting up after slipping.
return function(t)
	local EffectController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.EffectController)
	local expect = t.expect

	-- After a slip the player lies at least `minSeconds`; after that they stay down until they
	-- try to move (W/A/S/D, the thumbstick) or jump (Space).

	t.test("shouldGetUp never before the minimum time, even while pressing keys", function()
		expect.falsy(EffectController.shouldGetUp(0.5, 2, true, true))
		expect.falsy(EffectController.shouldGetUp(1.99, 2, true, false))
	end)

	t.test("shouldGetUp after the minimum time only when the player moves or jumps", function()
		expect.truthy(EffectController.shouldGetUp(2, 2, true, false))
		expect.truthy(EffectController.shouldGetUp(5, 2, false, true))
		expect.falsy(EffectController.shouldGetUp(5, 2, false, false)) -- no input: keeps lying
		expect.falsy(EffectController.shouldGetUp(60, 2, false, false))
	end)

	t.test("shouldGetUp treats a broken time as not yet", function()
		expect.falsy(EffectController.shouldGetUp(0 / 0, 2, true, true))
		expect.falsy(EffectController.shouldGetUp(nil :: any, 2, true, true))
	end)
end
