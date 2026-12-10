-- Tests for ReplicatedStorage.Shared.GemCounter: the lobby's gem counter in the top right corner
-- (a plate like the station's money plate: the gem in a round badge, GEMS and the number). The
-- lobby server puts the saved count in the player's "Gems" attribute; the counter only shows it.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local GemCounter = require(ReplicatedStorage.Shared.GemCounter)
	local expect = t.expect

	-- text

	t.test("text: whole numbers with thousands separated, 0 for junk", function()
		expect.equal(GemCounter.text(0), "0")
		expect.equal(GemCounter.text(7), "7")
		expect.equal(GemCounter.text(1234), "1,234")
		expect.equal(GemCounter.text(1234567), "1,234,567")
		expect.equal(GemCounter.text(-5), "0")
		expect.equal(GemCounter.text(2.9), "2")
		expect.equal(GemCounter.text(nil), "0")
		expect.equal(GemCounter.text("9"), "0")
		expect.equal(GemCounter.text(0 / 0), "0")
	end)

	-- makeGui

	t.test("makeGui: a hidden ScreenGui in the top right corner with the gem picture, GEMS and the number", function()
		local ui = GemCounter.makeGui()
		expect.equal(ui.Gui.ClassName, "ScreenGui")
		expect.equal(ui.Gui.Name, "GemGui")
		expect.falsy(ui.Gui.ResetOnSpawn)
		expect.falsy(ui.Gui.Enabled) -- shown once the server says how many
		expect.equal(ui.Plate.AnchorPoint, Vector2.new(1, 0))
		expect.equal(ui.Plate.Position.X.Scale, 1)
		expect.equal(ui.Plate.Position.Y.Scale, 0)
		expect.equal(ui.Icon.ClassName, "ImageLabel")
		expect.equal(ui.Icon.Image, Config.Gems.Image)
		expect.equal(ui.Tag.Text, "GEMS")
		expect.equal(ui.Amount.Text, "0")
		ui.Gui:Destroy()
	end)

	-- bind: follows the player's Gems attribute

	t.test("bind: hidden until the Gems attribute arrives, then shows it and every change", function()
		local ui = GemCounter.makeGui()
		local holder = Instance.new("Folder") -- stands in for the Player
		local connection = GemCounter.bind(ui, holder)
		expect.falsy(ui.Gui.Enabled)
		holder:SetAttribute("Gems", 3)
		task.wait() -- attribute signals are deferred: they fire at the next resumption point
		expect.truthy(ui.Gui.Enabled)
		expect.equal(ui.Amount.Text, "3")
		holder:SetAttribute("Gems", 1500)
		task.wait()
		expect.equal(ui.Amount.Text, "1,500")
		connection:Disconnect()
		holder:Destroy()
		ui.Gui:Destroy()
	end)

	t.test("bind: an attribute already set shows at once", function()
		local ui = GemCounter.makeGui()
		local holder = Instance.new("Folder")
		holder:SetAttribute("Gems", 8)
		local connection = GemCounter.bind(ui, holder)
		expect.truthy(ui.Gui.Enabled)
		expect.equal(ui.Amount.Text, "8")
		connection:Disconnect()
		holder:Destroy()
		ui.Gui:Destroy()
	end)

	-- config

	t.test("Config.Gems: one gem per day survived and the uploaded gem picture", function()
		expect.equal(Config.Gems.PerDay, 1)
		expect.truthy(string.match(Config.Gems.Image, "^rbxassetid://%d+$") ~= nil)
		expect.truthy(Config.Gems.RereadSeconds > 0)
		expect.truthy(Config.Gems.Rereads >= 1)
	end)
end
