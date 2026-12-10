-- Tests for StarterPlayerScripts.Client.BunkController: the small "get down" hint while you sit on a
-- bunk seat (BunkServer).
return function(t)
	local BunkController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.BunkController)
	local expect = t.expect

	t.test("hintText: on a bunk seat, computers are told Space, phones the jump button", function()
		local pc = BunkController.hintText("BunkSeat", false)
		local phone = BunkController.hintText("BunkSeat", true)
		expect.truthy(pc ~= nil and string.find(pc, "Space", 1, true) ~= nil)
		expect.truthy(phone ~= nil and string.find(phone, "Jump", 1, true) ~= nil)
		expect.falsy(string.find(phone :: string, "Space", 1, true))
	end)

	t.test("hintText: nothing when not sitting or on another seat (chairs have their own)", function()
		expect.equal(BunkController.hintText(nil, false), nil)
		expect.equal(BunkController.hintText("SitSeat1", false), nil)
		expect.equal(BunkController.hintText("Seat", true), nil)
	end)

	t.test("makeHint: a small hidden label at the bottom middle of the screen", function()
		local gui = BunkController.makeHint()
		local label = gui:FindFirstChild("Hint", true)
		expect.truthy(label ~= nil and label:IsA("TextLabel"))
		expect.falsy(gui.Enabled)
		expect.near(label.AnchorPoint.X, 0.5)
		expect.near(label.Position.X.Scale, 0.5)
		expect.near(label.Position.Y.Scale, 1)
		expect.truthy(label.TextSize <= 16) -- small
		gui:Destroy()
	end)
end
