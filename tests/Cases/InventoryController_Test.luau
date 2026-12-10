-- Tests for StarterPlayerScripts.Client.InventoryController: the 6 slots at the bottom centre of
-- the screen, the hint over them and the mop's progress bar.
return function(t)
	local InventoryController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.InventoryController)
	local expect = t.expect

	t.test("makeGui builds 6 numbered slots at the bottom centre", function()
		local ui = InventoryController.makeGui(6)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.ResetOnSpawn)
		expect.equal(#ui.Slots, 6)
		expect.equal(ui.Bar.AnchorPoint, Vector2.new(0.5, 1))
		expect.equal(ui.Bar.Position.X.Scale, 0.5)
		expect.equal(ui.Bar.Position.Y.Scale, 1)
		for i, slot in ui.Slots do
			expect.truthy(slot.Button:IsA("TextButton"))
			expect.equal(slot.Number.Text, tostring(i))
			expect.equal(slot.Label.Text, "")
		end
		expect.truthy(ui.Hint:IsA("TextLabel"))
		expect.falsy(ui.MopBar.Visible)
		ui.Gui:Destroy()
	end)

	-- phones (user, 2026-12-08): smaller slots, hidden while a game window is open
	t.test("makeGui with a slot size: smaller slots, the bar and the hint follow", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local size = Config.Inventory.TouchSlotSize
		local ui = InventoryController.makeGui(6, size)
		for _, slot in ui.Slots do
			expect.equal(slot.Button.Size, UDim2.fromOffset(size, size))
		end
		expect.equal(ui.Bar.Size.Y.Offset, size)
		expect.truthy(ui.Bar.Size.X.Offset < InventoryController.makeGui(6).Bar.Size.X.Offset)
		-- the hint sits right over the slots
		expect.truthy(ui.Hint.Position.Y.Offset > -(size + 40))
		ui.Gui:Destroy()
	end)

	t.test("barShown: hidden while a game window is open", function()
		expect.truthy(InventoryController.barShown(false))
		expect.falsy(InventoryController.barShown(true))
	end)

	t.test("drawSlots shows labels and highlights the selected slot", function()
		local ui = InventoryController.makeGui(6)
		local labels = { "Banana", nil, "Mop 5/5" }
		InventoryController.drawSlots(ui, labels, 3)
		expect.equal(ui.Slots[1].Label.Text, "Banana")
		expect.equal(ui.Slots[2].Label.Text, "")
		expect.equal(ui.Slots[3].Label.Text, "Mop 5/5")
		expect.truthy(ui.Slots[3].Stroke.Thickness > ui.Slots[1].Stroke.Thickness)
		InventoryController.drawSlots(ui, labels, nil)
		expect.equal(ui.Slots[3].Stroke.Thickness, ui.Slots[1].Stroke.Thickness)
		ui.Gui:Destroy()
	end)

	-- the held item in first person: a local copy in front of the camera (bottom right)

	local function heldItem(size: Vector3, withSpray: boolean): (Model, Part)
		local hand = Instance.new("Part") -- outside the copy, like the character's hand
		local model = Instance.new("Model")
		model.Name = "HeldItem"
		local root = Instance.new("Part")
		root.Size = size
		root.Parent = model
		model.PrimaryPart = root
		local weld = Instance.new("Weld")
		weld.Name = "HandWeld"
		weld.Part0 = hand
		weld.Part1 = root
		weld.Parent = root
		if withSpray then
			local nozzle = Instance.new("Attachment")
			nozzle.Name = "Nozzle"
			nozzle.Parent = root
			local spray = Instance.new("ParticleEmitter")
			spray.Name = "Spray"
			spray.Enabled = false
			spray.Parent = nozzle
		end
		return model, hand
	end

	t.test("makeViewModel copies the held item, anchored, without the hand weld", function()
		local model, hand = heldItem(Vector3.new(1, 1, 1), false)
		local view = InventoryController.makeViewModel(model)
		expect.equal(view.Name, "ViewItem")
		expect.truthy(view.PrimaryPart ~= nil)
		expect.equal(view:FindFirstChild("HandWeld", true), nil)
		for _, d in view:GetDescendants() do
			if d:IsA("BasePart") then
				expect.truthy(d.Anchored)
				expect.falsy(d.CanCollide)
				expect.falsy(d.CanQuery)
				expect.falsy(d.CanTouch)
				expect.falsy(d.CastShadow)
			end
		end
		expect.truthy(model.PrimaryPart:FindFirstChild("HandWeld") ~= nil) -- the original is untouched
		model:Destroy()
		hand:Destroy()
		view:Destroy()
	end)

	t.test("makeViewModel shrinks a long item (the mop) to fit the screen", function()
		local model, hand = heldItem(Vector3.new(5, 0.3, 0.3), false)
		local view = InventoryController.makeViewModel(model)
		local _, size = view:GetBoundingBox()
		expect.truthy(math.max(size.X, size.Y, size.Z) <= InventoryController.VIEW_MAX_SIZE + 1e-3)
		model:Destroy()
		hand:Destroy()
		view:Destroy()
	end)

	t.test("makeViewModel leaves a small item its size", function()
		local model, hand = heldItem(Vector3.new(1.4, 0.4, 0.4), false)
		local view = InventoryController.makeViewModel(model)
		local _, size = view:GetBoundingBox()
		expect.near(size.X, 1.4, 1e-3)
		model:Destroy()
		hand:Destroy()
		view:Destroy()
	end)

	t.test("viewOffset puts the item low on the right, in front of the camera", function()
		local offset = InventoryController.viewOffset("Banana", { Banana = {} })
		expect.truthy(offset.Position.X > 0) -- right
		expect.truthy(offset.Position.Y < 0) -- low
		expect.truthy(offset.Position.Z < 0) -- in front (the camera looks -Z)
	end)

	t.test("viewOffset holds long tools upright", function()
		local kinds = { Mop = { HoldUpright = true }, Banana = {} }
		expect.truthy(InventoryController.viewOffset("Mop", kinds).RightVector.Y > 0.9)
		expect.truthy(math.abs(InventoryController.viewOffset("Banana", kinds).RightVector.Y) < 0.5)
		expect.truthy(math.abs(InventoryController.viewOffset(nil, kinds).RightVector.Y) < 0.5)
	end)

	-- The server marks the hand copy Spraying; on our own screen the spray comes from the copy in
	-- front of the camera only (the hand's spray is switched off locally, no double spray).
	t.test("syncSpray follows the hand copy's Spraying and silences the hand's own spray", function()
		local model, hand = heldItem(Vector3.new(2.5, 1, 1), true)
		local view = InventoryController.makeViewModel(model)
		local spray = view:FindFirstChild("Spray", true) :: ParticleEmitter
		local handSpray = model:FindFirstChild("Spray", true) :: ParticleEmitter
		expect.falsy(spray.Enabled)
		model:SetAttribute("Spraying", true)
		handSpray.Enabled = true -- as the server switches it on
		InventoryController.syncSpray(model, view)
		expect.truthy(spray.Enabled)
		expect.falsy(handSpray.Enabled)
		model:SetAttribute("Spraying", nil)
		InventoryController.syncSpray(model, view)
		expect.falsy(spray.Enabled)
		model:Destroy()
		hand:Destroy()
		view:Destroy()
	end)

	t.test("readSlots reads the slots the server published on the player", function()
		local fake = Instance.new("Folder")
		fake:SetAttribute("InvSlot1", "Banana")
		fake:SetAttribute("InvKind1", "Banana")
		fake:SetAttribute("InvSlot4", "Mop 3/5")
		fake:SetAttribute("InvKind4", "Mop")
		fake:SetAttribute("InvSelected", 4)
		local labels, kinds, selected = InventoryController.readSlots(fake, 6)
		expect.equal(labels[1], "Banana")
		expect.equal(labels[2], nil)
		expect.equal(kinds[4], "Mop")
		expect.equal(selected, 4)
		fake:SetAttribute("InvSelected", "4") -- broken: nothing selected
		local _, _, none = InventoryController.readSlots(fake, 6)
		expect.equal(none, nil)
		fake:Destroy()
	end)

	-- the mop in first person: the cloth in front, the stick rising to the hand at the bottom right

	local function heldMop(): (Model, Part)
		local model, hand = heldItem(Vector3.new(5, 0.3, 0.3), false)
		local head = Instance.new("Part")
		head.Name = "MopHead"
		head.Size = Vector3.new(0.6, 0.8, 1.6)
		head.CFrame = model.PrimaryPart.CFrame * CFrame.new(-2.8, 0, 0)
		head.Parent = model
		return model, hand
	end

	t.test("makeViewModel pivots a mop at its cloth, so the cloth is where viewOffset puts it", function()
		local model, hand = heldMop()
		local view = InventoryController.makeViewModel(model)
		local cloth = view:FindFirstChild("MopHead") :: BasePart
		expect.near((view:GetPivot().Position - cloth.Position).Magnitude, 0, 1e-3)
		model:Destroy()
		hand:Destroy()
		view:Destroy()
	end)

	local MOP_KINDS = { Mop = { HoldUpright = true, MopView = true } }
	local SWING = { MopSwingsPerSecond = 2, MopSwingWidth = 0.35 }

	t.test("viewOffset of the mop: the cloth low in front, the stick rising toward the camera on the right", function()
		local offset = InventoryController.viewOffset("Mop", MOP_KINDS, nil, SWING)
		expect.truthy(offset.Position.Y < -0.5) -- low
		expect.truthy(offset.Position.Z < -1.5) -- well in front: in view
		expect.truthy(math.abs(offset.Position.X) < 0.8) -- near the middle
		-- the stick (+X from the cloth) goes right, down and toward the camera, out of the bottom-right corner
		expect.truthy(offset.RightVector.X > 0.3)
		expect.truthy(offset.RightVector.Z > 0.3)
		expect.truthy(offset.RightVector.Y < 0)
	end)

	t.test("viewOffset of the mop sweeps the cloth side to side while mopping", function()
		local idle = InventoryController.viewOffset("Mop", MOP_KINDS, nil, SWING)
		local quarter = 1 / SWING.MopSwingsPerSecond / 4
		local left = InventoryController.viewOffset("Mop", MOP_KINDS, quarter, SWING)
		local right = InventoryController.viewOffset("Mop", MOP_KINDS, 3 * quarter, SWING)
		expect.near(math.abs(left.Position.X - idle.Position.X), SWING.MopSwingWidth, 1e-3)
		expect.near(math.abs(right.Position.X - idle.Position.X), SWING.MopSwingWidth, 1e-3)
		expect.truthy((left.Position.X - idle.Position.X) * (right.Position.X - idle.Position.X) < 0) -- both ways
		expect.near((InventoryController.viewOffset("Mop", MOP_KINDS, 0, SWING).Position - idle.Position).Magnitude, 0, 1e-3)
	end)
end
