-- Tests for StarterPlayerScripts.Client.LockerController: the personal locker window.
return function(t)
	local LockerController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.LockerController)
	local expect = t.expect

	t.test("makeGui builds a hidden window with a button for every slot", function()
		local ui = LockerController.makeGui(8)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.equal(#ui.Slots, 8)
		expect.truthy(ui.Slots[1]:IsA("TextButton"))
		expect.truthy(ui.Close:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- The fridge reuses the window with its own title and name.
	t.test("makeGui takes a title and a gui name", function()
		local ui = LockerController.makeGui(8, "FRIDGE", "FridgeGui")
		expect.equal(ui.Gui.Name, "FridgeGui")
		expect.equal(ui.Title.Text, "FRIDGE")
		ui.Gui:Destroy()
		local locker = LockerController.makeGui(8)
		expect.equal(locker.Gui.Name, "LockerGui")
		expect.truthy(string.find(locker.Title.Text, "MY LOCKER", 1, true) ~= nil)
		locker.Gui:Destroy()
	end)

	-- first person locks the mouse; a visible Modal button frees it so the slots can be clicked
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = LockerController.makeGui(8)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- The mouse arrow shows only while the window is open; in first person the dot is the cursor.
	t.test("showCursor shows the arrow only while the window is open", function()
		local input = { MouseIconEnabled = false }
		LockerController.showCursor(input, true)
		expect.truthy(input.MouseIconEnabled)
		LockerController.showCursor(input, false)
		expect.falsy(input.MouseIconEnabled)
	end)

	-- E again closes the window: while it is open the locker prompts are hidden (so E does not
	-- open it again or ask about a neighbour's locker) and E / the gamepad prompt button close it.

	t.test("findPrompts finds the prompt of every locker", function()
		local props = Instance.new("Folder")
		local function locker(name, withPrompt)
			local part = Instance.new("Part")
			part.Name = name
			if withPrompt then
				Instance.new("ProximityPrompt").Parent = part
			end
			part.Parent = props
			return part
		end
		locker("Locker1", true)
		locker("Locker2", true)
		locker("Locker3", false)
		locker("Bed1", true) -- not a locker
		expect.equal(#LockerController.findPrompts(props), 2)
		expect.equal(#LockerController.findPrompts(nil), 0)
		props:Destroy()
	end)

	t.test("setPromptsShown hides the prompts while the window is open and brings them back", function()
		local a, b = Instance.new("ProximityPrompt"), Instance.new("ProximityPrompt")
		LockerController.setPromptsShown({ a, b }, false)
		expect.falsy(a.Enabled)
		expect.falsy(b.Enabled)
		LockerController.setPromptsShown({ a, b }, true)
		expect.truthy(a.Enabled)
		expect.truthy(b.Enabled)
		a:Destroy()
		b:Destroy()
	end)

	t.test("isCloseKey is E or the gamepad prompt button", function()
		expect.truthy(LockerController.isCloseKey(Enum.KeyCode.E))
		expect.truthy(LockerController.isCloseKey(Enum.KeyCode.ButtonX))
		expect.falsy(LockerController.isCloseKey(Enum.KeyCode.W))
		expect.falsy(LockerController.isCloseKey(nil))
	end)

	t.test("showSlots writes item names and Empty", function()
		local ui = LockerController.makeGui(3)
		LockerController.showSlots(ui, { "Banana", "", "Fuel rod" })
		expect.equal(ui.Slots[1].Text, "Banana")
		expect.equal(ui.Slots[2].Text, "Empty")
		expect.equal(ui.Slots[3].Text, "Fuel rod")
		ui.Gui:Destroy()
	end)

	t.test("showSlots treats missing or broken labels as empty", function()
		local ui = LockerController.makeGui(2)
		LockerController.showSlots(ui, { 5 :: any })
		expect.equal(ui.Slots[1].Text, "Empty")
		expect.equal(ui.Slots[2].Text, "Empty")
		ui.Gui:Destroy()
	end)
end
