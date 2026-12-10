-- Tests for StarterPlayerScripts.Client.BlackoutController: the red BLACKOUT line at the bottom.
-- In the training shift it sits above the tutorial panel (which covered it, seen 2026-11-28).
return function(t)
	local BlackoutController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.BlackoutController)
	local TutorialController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.TutorialController)
	local expect = t.expect

	t.test("linePosition: the usual spot in a normal game", function()
		local p = BlackoutController.linePosition(false)
		expect.near(p.Y.Scale, 1)
		expect.equal(p.Y.Offset, -90)
	end)

	t.test("linePosition: above the tutorial panel in the training shift", function()
		local panel = TutorialController.makeGui().Panel
		local p = BlackoutController.linePosition(true)
		-- the line's bottom (AnchorPoint Y = 1) is higher than the panel's top on any screen height
		for _, height in { 600, 793, 1080, 1440 } do
			local lineBottom = p.Y.Scale * height + p.Y.Offset
			local panelTop = panel.Position.Y.Scale * height + panel.Position.Y.Offset - panel.Size.Y.Offset
			expect.truthy(lineBottom < panelTop)
		end
		panel.Parent:Destroy()
	end)
end
