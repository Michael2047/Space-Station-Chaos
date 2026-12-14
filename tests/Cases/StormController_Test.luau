-- Tests for the client's StormController: the storm plate under the day timer.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local StarterPlayer = game:GetService("StarterPlayer")
	local StormController = require(StarterPlayer.StarterPlayerScripts.Client.StormController)
	local Palette = require(ReplicatedStorage.Shared.Palette)
	local expect = t.expect

	t.test("draw: hidden when calm, yellow in danger, blue behind the shields", function()
		local plate = StormController.makePlate()
		StormController.draw(plate, "Calm", nil, false, 100, 58)
		expect.falsy(plate.Gui.Enabled)
		StormController.draw(plate, "Warning", 120, false, 100, 100)
		expect.truthy(plate.Gui.Enabled)
		expect.equal(plate.Message.Text, "SOLAR STORM IN 0:20: HIDE IN CREW QUARTERS")
		expect.equal(plate.Plate.Position.Y.Offset, 100)
		expect.equal(StormController.plateColor(false), Palette.HazardYellow)
		expect.equal(StormController.plateColor(true), Palette.ReactorBlue)
		StormController.draw(plate, "Storm", 110, true, 100, 58)
		expect.equal(plate.Message.Text, "SOLAR STORM 0:10: SHIELDS UP")
		plate.Gui:Destroy()
	end)
end
