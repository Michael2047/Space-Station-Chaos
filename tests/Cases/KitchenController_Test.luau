-- Tests for StarterPlayerScripts.Client.KitchenController: the vending machine window.
return function(t)
	local KitchenController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.KitchenController)
	local expect = t.expect

	local SNACKS = {
		{ Id = "Chips", Item = "Chips", Name = "Chips", Price = 15 },
		{ Id = "ChocolateBar", Item = "ChocolateBar", Name = "Chocolate bar", Price = 15 },
	}

	t.test("makeVendingGui builds a hidden window with a button for every snack", function()
		local ui = KitchenController.makeVendingGui(SNACKS)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Buttons.Chips:IsA("TextButton"))
		expect.equal(ui.Buttons.ChocolateBar.Text, "Chocolate bar  -  15 PM")
		ui.Gui:Destroy()
	end)

	-- first person locks the mouse; a visible Modal button frees it so the snacks can be clicked
	t.test("the vending window frees the mouse (Modal close button)", function()
		local ui = KitchenController.makeVendingGui(SNACKS)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- Buttons sit one under the other, none on top of another.
	t.test("snack buttons do not overlap", function()
		local ui = KitchenController.makeVendingGui(SNACKS)
		local a, b = ui.Buttons.Chips, ui.Buttons.ChocolateBar
		expect.truthy(b.Position.Y.Offset >= a.Position.Y.Offset + a.Size.Y.Offset)
		ui.Gui:Destroy()
	end)
end
