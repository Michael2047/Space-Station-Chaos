-- Tests for StarterPlayerScripts.Client.TouchButtonsController: puts Roblox's on-screen action
-- buttons (ContextActionService) on their spots round the jump button and hides the ones that can't
-- be used now. User, 2026-12-08: Roblox kept putting Sprint over the jump button and Eat / Use off
-- the screen, because it remakes the buttons and forgets the position we gave them. User,
-- 2026-12-09: Sprint is big on the jump button's spot and lights up while held; Jump sits above it.
return function(t)
	local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
	local TouchButtonsController = require(Client.TouchButtonsController)
	local expect = t.expect

	local CFG = { Gap = 8, Margin = 4, Big = "Sprint", SprintOnColor = Color3.fromRGB(255, 197, 49), Slots = {
		Sprint = { 0, 0 },
		Jump = { 0, 1 },
		InventoryTool = { -1, 0 },
		InventoryEat = { 0, 2 },
	} }

	-- the touch gui of an iPhone 7: 666 x 316, the action button frame at (466, 158), the jump
	-- button's frame at (0, 0) and its home spot 70 px at (571, 226); Roblox's buttons 45 px
	local GEOMETRY = {
		Frame = Vector2.new(466, 158),
		JumpFrame = Vector2.new(0, 0),
		Home = Vector2.new(571, 226),
		HomeSize = Vector2.new(70, 70),
		Button = 45,
		Screen = Vector2.new(666, 316),
	}

	local function buttons()
		local list = {}
		for _, name in { "Sprint", "Jump", "InventoryTool", "InventoryEat" } do
			local b = Instance.new("ImageButton")
			b.Position = UDim2.fromOffset(123, 70) -- Roblox's own spot
			b.Size = UDim2.fromOffset(45, 45)
			list[name] = b
		end
		return list
	end

	local function destroy(list)
		for _, b in list do
			b:Destroy()
		end
	end

	t.test("apply: big Sprint on the jump button's spot, Jump small above it, in their frames' coordinates", function()
		local list = buttons()
		TouchButtonsController.apply(list, GEOMETRY, {}, CFG)
		-- Sprint: the action frame is at (466, 158)
		expect.equal(list.Sprint.Position, UDim2.fromOffset(571 - 466, 226 - 158))
		expect.equal(list.Sprint.Size, UDim2.fromOffset(70, 70))
		-- Jump: its own frame is at (0, 0); one gap above Sprint, a normal button
		local jump = list.Jump.Position
		expect.near(jump.X.Offset + 22.5, 571 + 35, 0.5)
		expect.near(jump.Y.Offset + 45 + 8, 226, 0.5)
		expect.equal(list.Jump.Size, UDim2.fromOffset(45, 45))
		-- Use: left of Sprint
		local use = list.InventoryTool.Position
		expect.truthy(466 + use.X.Offset + 45 <= 571)
		expect.equal(list.InventoryTool.Size, UDim2.fromOffset(45, 45)) -- size left alone
		destroy(list)
	end)

	t.test("apply: Sprint lights up while it is held and goes back after", function()
		local list = buttons()
		local white = list.Sprint.ImageColor3
		TouchButtonsController.apply(list, GEOMETRY, { Sprinting = true }, CFG)
		expect.equal(list.Sprint.ImageColor3, CFG.SprintOnColor)
		expect.equal(list.InventoryTool.ImageColor3, white) -- only Sprint
		TouchButtonsController.apply(list, GEOMETRY, { Sprinting = false }, CFG)
		expect.equal(list.Sprint.ImageColor3, white)
		destroy(list)
	end)

	t.test("apply: the jump button's visibility stays Roblox's", function()
		local list = buttons()
		list.Jump.Visible = false -- Roblox hid it (no jumping now)
		TouchButtonsController.apply(list, GEOMETRY, { WindowOpen = false }, CFG)
		expect.falsy(list.Jump.Visible)
		list.Jump.Visible = true
		TouchButtonsController.apply(list, GEOMETRY, { WindowOpen = true }, CFG)
		expect.truthy(list.Jump.Visible)
		destroy(list)
	end)

	t.test("apply: buttons that can't be used are hidden, the others shown", function()
		local list = buttons()
		TouchButtonsController.apply(list, GEOMETRY, { Use = "Consume" }, CFG)
		expect.truthy(list.Sprint.Visible)
		expect.truthy(list.InventoryEat.Visible)
		expect.falsy(list.InventoryTool.Visible) -- food in hand: nothing to spray or mop
		TouchButtonsController.apply(list, GEOMETRY, { Use = "Spray" }, CFG)
		expect.falsy(list.InventoryEat.Visible)
		expect.truthy(list.InventoryTool.Visible)
		destroy(list)
	end)

	t.test("apply: without a jump button the buttons keep their spot and size but still hide", function()
		local list = buttons()
		local noJump = table.clone(GEOMETRY)
		noJump.Home = nil
		TouchButtonsController.apply(list, noJump, {}, CFG)
		expect.equal(list.Sprint.Position, UDim2.fromOffset(123, 70))
		expect.equal(list.Sprint.Size, UDim2.fromOffset(45, 45))
		expect.falsy(list.InventoryEat.Visible)
		destroy(list)
	end)

	t.test("apply: an action with no slot is left alone", function()
		local list = buttons()
		local other = Instance.new("ImageButton")
		other.Position = UDim2.fromOffset(10, 10)
		list.SomethingElse = other
		TouchButtonsController.apply(list, GEOMETRY, {}, CFG)
		expect.equal(other.Position, UDim2.fromOffset(10, 10))
		expect.truthy(other.Visible)
		destroy(list)
	end)

	t.test("apply: a button over the HUD (Geometry.Blocked) goes to its low slot", function()
		local list = buttons()
		local cfg = table.clone(CFG)
		cfg.LowSlots = { InventoryEat = { -2, 0 } }
		local blocked = table.clone(GEOMETRY)
		blocked.Blocked = { { Pos = Vector2.new(400, 0), Size = Vector2.new(266, 150) } }
		TouchButtonsController.apply(list, blocked, { Use = "Consume" }, cfg)
		local eat = list.InventoryEat.Position
		local use = list.InventoryTool.Position
		expect.equal(eat.Y.Offset, use.Y.Offset) -- Sprint's row
		destroy(list)
	end)

	t.test("blockers: the visible HUD frames on the right, as rectangles", function()
		local gui = Instance.new("ScreenGui")
		local column = Instance.new("Frame")
		column.Name = "RightColumn"
		column.Parent = gui
		local hidden = Instance.new("Frame")
		hidden.Name = "RightColumn"
		hidden.Visible = false
		hidden.Parent = gui
		local list = TouchButtonsController.blockers({ column, hidden, nil })
		expect.equal(#list, 1)
		expect.equal(list[1].Pos, column.AbsolutePosition)
		expect.equal(list[1].Size, column.AbsoluteSize)
		gui:Destroy()
	end)

	t.test("state: reads the hand and the suit from the player's attributes", function()
		local holder = Instance.new("Folder")
		holder:SetAttribute("InvSelected", 2)
		holder:SetAttribute("InvKind2", "FireExtinguisher")
		holder:SetAttribute("RadiationSuit", 60)
		local s = TouchButtonsController.state(holder, false, true)
		expect.equal(s.Use, "Spray")
		expect.truthy(s.Holding)
		expect.truthy(s.Suit)
		expect.falsy(s.WindowOpen)
		expect.truthy(s.Sprinting)
		holder:SetAttribute("InvSelected", nil)
		holder:SetAttribute("RadiationSuit", nil)
		local empty = TouchButtonsController.state(holder, true, false)
		expect.equal(empty.Use, nil)
		expect.falsy(empty.Holding)
		expect.falsy(empty.Suit)
		expect.truthy(empty.WindowOpen)
		expect.falsy(empty.Sprinting)
		holder:Destroy()
	end)
end
