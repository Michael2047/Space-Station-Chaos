-- Tests for ReplicatedStorage.Shared.PowerPanel: the reactor power slider in the Control Room.
return function(t)
	local PowerPanel = require(game:GetService("ReplicatedStorage").Shared.PowerPanel)
	local expect = t.expect

	-- sliderValue: mouse position on the bar -> power 0..1 in whole steps

	t.test("sliderValue maps the bar to 0..1 and rounds to the step", function()
		expect.near(PowerPanel.sliderValue(150, 100, 100, 0.1), 0.5)
		expect.near(PowerPanel.sliderValue(134, 100, 100, 0.1), 0.3)
		expect.near(PowerPanel.sliderValue(136, 100, 100, 0.1), 0.4)
		expect.equal(PowerPanel.sliderValue(20, 100, 100, 0.1), 0)
		expect.equal(PowerPanel.sliderValue(900, 100, 100, 0.1), 1)
	end)

	t.test("sliderValue of a bar without width is 0", function()
		expect.equal(PowerPanel.sliderValue(150, 100, 0, 0.1), 0)
	end)

	-- isCooldownOver: a slider sends many values; the server takes at most one per cooldown

	t.test("isCooldownOver", function()
		expect.truthy(PowerPanel.isCooldownOver(nil, 10, 0.2))
		expect.falsy(PowerPanel.isCooldownOver(10, 10.1, 0.2))
		expect.truthy(PowerPanel.isCooldownOver(10, 10.2, 0.2))
	end)

	-- texts

	t.test("percentText", function()
		expect.equal(PowerPanel.percentText(0.5), "50%")
		expect.equal(PowerPanel.percentText(1), "100%")
		expect.equal(PowerPanel.percentText(nil), "--")
	end)

	t.test("infoText shows the output and the wear speed", function()
		expect.equal(PowerPanel.infoText(120.4, 1), "OUTPUT: 120 MW    WEAR: x1.0")
		expect.equal(PowerPanel.infoText(nil, 2), "OUTPUT: -- MW    WEAR: x2.0")
		expect.equal(PowerPanel.infoText(0, nil), "OUTPUT: 0 MW    WEAR: x--")
	end)
end
