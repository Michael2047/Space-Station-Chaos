-- Tests for StarterPlayerScripts.Client.SprintController. User, 2026-12-09: on a phone it was not
-- clear whether the Sprint button was held, so the touch buttons light Sprint up while it is
-- (TouchButtonsController reads SprintController.isSprinting).
return function(t)
	local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
	local SprintController = require(Client.SprintController)
	local expect = t.expect

	t.test("isSprinting: false before any Sprint press", function()
		expect.equal(SprintController.isSprinting(), false)
	end)
end
