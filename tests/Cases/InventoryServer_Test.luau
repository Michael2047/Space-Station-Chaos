-- Tests for ServerScriptService.Server.InventoryServer helpers: the copy of the selected item in
-- the hand, how it is held, and the slots published to the client (player attributes).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local InventoryServer = require(game:GetService("ServerScriptService").Server.InventoryServer)
	local ItemServer = require(game:GetService("ServerScriptService").Server.ItemServer)
	local Inventory = require(ReplicatedStorage.Shared.Inventory)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	-- makeHandVisual: a look-only copy (no item logic, no prompts, no collisions)

	t.test("makeHandVisual copies a part item without its item logic", function()
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new(5, 5, 5))
		local visual = InventoryServer.makeHandVisual(banana)
		expect.truthy(visual:IsA("Model"))
		expect.equal(visual.Name, "HeldItem")
		expect.truthy(visual.PrimaryPart ~= nil)
		for _, d in visual:GetDescendants() do
			expect.falsy(d:IsA("ProximityPrompt"))
			expect.equal(d:GetAttribute("ItemKind"), nil)
			if d:IsA("BasePart") then
				expect.falsy(d.CanCollide)
				expect.falsy(d.CanQuery)
				expect.falsy(d.CanTouch)
				expect.falsy(d.Anchored)
				expect.truthy(d.Massless)
			end
		end
		expect.equal(banana:GetAttribute("ItemKind"), "Banana") -- the real item is untouched
		expect.truthy(banana:FindFirstChild("PickupPrompt") ~= nil)
		banana:Destroy()
		visual:Destroy()
	end)

	t.test("makeHandVisual copies a model item (the mop) with its root as PrimaryPart", function()
		local mop = ItemServer.makeMop(CFrame.new())
		local visual = InventoryServer.makeHandVisual(mop.PrimaryPart)
		expect.equal(visual.PrimaryPart.Name, "Stick")
		expect.truthy(visual:FindFirstChild("MopHead", true) ~= nil)
		for _, d in visual:GetDescendants() do
			expect.equal(d:GetAttribute("ItemKind"), nil)
		end
		mop:Destroy()
		visual:Destroy()
	end)

	t.test("makeHandVisual keeps the extinguisher's spray, switched off", function()
		local ext = ItemServer.makeShopItem({ Item = "FireExtinguisher" }, CFrame.new())
		local visual = InventoryServer.makeHandVisual(ext)
		local spray = visual:FindFirstChild("Spray", true)
		expect.truthy(spray ~= nil and spray:IsA("ParticleEmitter"))
		expect.falsy(spray.Enabled)
		expect.truthy(visual:FindFirstChild("Nozzle", true) ~= nil)
		ext:Destroy()
		visual:Destroy()
	end)

	-- handOf: the right hand (R15) or right arm (R6)

	t.test("handOf finds the right hand or the right arm", function()
		local r15 = Instance.new("Model")
		local hand = Instance.new("Part")
		hand.Name = "RightHand"
		hand.Parent = r15
		expect.equal(InventoryServer.handOf(r15), hand)
		local r6 = Instance.new("Model")
		local arm = Instance.new("Part")
		arm.Name = "Right Arm"
		arm.Parent = r6
		expect.equal(InventoryServer.handOf(r6), arm)
		expect.equal(InventoryServer.handOf(Instance.new("Model")), nil)
		expect.equal(InventoryServer.handOf(nil), nil)
		r15:Destroy()
		r6:Destroy()
	end)

	-- gripOffset: long tools stand upright in the hand, small things lie in it

	t.test("gripOffset holds the extinguisher and the mop upright", function()
		expect.near(InventoryServer.gripOffset("Mop", Config.Items.Kinds).RightVector.Y, 1, 1e-4)
		expect.near(InventoryServer.gripOffset("FireExtinguisher", Config.Items.Kinds).RightVector.Y, 1, 1e-4)
		expect.near(InventoryServer.gripOffset("Banana", Config.Items.Kinds).RightVector.Y, 0, 1e-4)
		expect.near(InventoryServer.gripOffset(nil, Config.Items.Kinds).RightVector.Y, 0, 1e-4)
	end)

	-- attach: the copy is welded to the hand and travels with the character

	t.test("attach welds the copy to the hand inside the character", function()
		local character = Instance.new("Model")
		local hand = Instance.new("Part")
		hand.Name = "RightHand"
		hand.Parent = character
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new())
		local visual = InventoryServer.makeHandVisual(banana)
		expect.truthy(InventoryServer.attach(character, visual, "Banana"))
		expect.equal(visual.Parent, character)
		local weld = visual.PrimaryPart:FindFirstChild("HandWeld")
		expect.truthy(weld ~= nil and weld:IsA("Weld"))
		expect.equal(weld.Part0, hand)
		expect.equal(weld.Part1, visual.PrimaryPart)
		character:Destroy()
		banana:Destroy()
	end)

	t.test("attach fails without a hand and leaves the copy alone", function()
		local character = Instance.new("Model")
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new())
		local visual = InventoryServer.makeHandVisual(banana)
		expect.falsy(InventoryServer.attach(character, visual, "Banana"))
		expect.equal(visual.Parent, nil)
		character:Destroy()
		banana:Destroy()
		visual:Destroy()
	end)

	-- publish: what the client draws in the slots (labels, kinds, the selected slot)

	t.test("publish writes every slot's label and kind and the selection", function()
		local target = Instance.new("Folder")
		local s = Inventory.newState(6)
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new())
		local mop = ItemServer.makeMop(CFrame.new())
		Inventory.add(s, banana)
		Inventory.add(s, mop.PrimaryPart)
		Inventory.select(s, 2)
		InventoryServer.publish(target, s)
		expect.equal(target:GetAttribute("InvSlot1"), "Banana")
		expect.equal(target:GetAttribute("InvKind1"), "Banana")
		expect.equal(target:GetAttribute("InvSlot2"), "Mop 5/5")
		expect.equal(target:GetAttribute("InvKind2"), "Mop")
		expect.equal(target:GetAttribute("InvSlot3"), nil)
		expect.equal(target:GetAttribute("InvSelected"), 2)
		-- emptied again
		Inventory.clear(s)
		InventoryServer.publish(target, s)
		expect.equal(target:GetAttribute("InvSlot1"), nil)
		expect.equal(target:GetAttribute("InvKind2"), nil)
		expect.equal(target:GetAttribute("InvSelected"), nil)
		target:Destroy()
		banana:Destroy()
		mop:Destroy()
	end)

	-- liveSelected: the selected item, unless another system destroyed it meanwhile (then the slot
	-- is cleared, so Q never tries to put a destroyed item back into the world)

	t.test("liveSelected gives the selected item while it exists", function()
		local s = Inventory.newState(6)
		local part = Instance.new("Part")
		part.Parent = workspace
		Inventory.add(s, part)
		Inventory.select(s, 1)
		expect.equal(InventoryServer.liveSelected(s), part)
		expect.equal(s.Slots[1], part)
		part:Destroy()
	end)

	t.test("liveSelected clears a destroyed item from its slot", function()
		local s = Inventory.newState(6)
		local part = Instance.new("Part")
		part.Parent = workspace
		Inventory.add(s, part)
		Inventory.select(s, 1)
		part:Destroy()
		expect.equal(InventoryServer.liveSelected(s), nil)
		expect.equal(s.Slots[1], nil)
		expect.equal(s.Selected, 1) -- the slot stays selected, now empty
		expect.equal(InventoryServer.liveSelected(Inventory.newState(6)), nil)
	end)

	-- freeForWorld: an item taken off the wall mount (or anchored as a round's start item) must
	-- fall and be free again when dropped

	t.test("freeForWorld unanchors the item and forgets the wall mount", function()
		local ext = ItemServer.makeShopItem({ Item = "FireExtinguisher" }, CFrame.new())
		ext.Anchored = true
		ext:SetAttribute("OnMount", true)
		ext:SetAttribute("AwayFromMount", true)
		ext:SetAttribute("Holder", 5)
		InventoryServer.freeForWorld(ext)
		expect.falsy(ext.Anchored)
		expect.equal(ext:GetAttribute("OnMount"), nil)
		expect.equal(ext:GetAttribute("AwayFromMount"), nil)
		expect.equal(ext:GetAttribute("Holder"), nil)
		local mop = ItemServer.makeMop(CFrame.new())
		for _, part in mop:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = true
			end
		end
		InventoryServer.freeForWorld(mop.PrimaryPart)
		for _, part in mop:GetDescendants() do
			if part:IsA("BasePart") then
				expect.falsy(part.Anchored)
			end
		end
		ext:Destroy()
		mop:Destroy()
	end)
end
