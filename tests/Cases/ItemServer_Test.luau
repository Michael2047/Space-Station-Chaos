-- Tests for ServerScriptService.Server.ItemServer helpers: making items and finding an item
-- from any part of it (what the mouse points at).
return function(t)
	local ItemServer = require(game:GetService("ServerScriptService").Server.ItemServer)
	local expect = t.expect

	-- makeSealedBox: what comes out of the packaging machine

	t.test("makeSealedBox makes a closed box item of the sealed kind with its worth", function()
		for _, kind in { "SealedWoodenContainer", "SealedContaminationContainer" } do
			local box = ItemServer.makeSealedBox(kind, CFrame.new(1, 2, 3), 30)
			expect.truthy(box:IsA("Model"))
			expect.truthy(box.PrimaryPart ~= nil)
			expect.equal(box.PrimaryPart:GetAttribute("ItemKind"), kind)
			expect.equal(box.PrimaryPart:GetAttribute("Worth"), 30)
			expect.truthy(box:FindFirstChild("Lid") ~= nil) -- closed, unlike an open container
			expect.equal(ItemServer.findItemRoot(box.Lid), box.PrimaryPart)
			expect.near((box.PrimaryPart.Position - Vector3.new(1, 2, 3)).Magnitude, 0, 1e-4)
			box:Destroy()
		end
	end)

	t.test("makeSealedBox parts are welded to the base and not anchored", function()
		local box = ItemServer.makeSealedBox("SealedWoodenContainer", CFrame.new(), 0)
		for _, part in box:GetDescendants() do
			if part:IsA("BasePart") then
				expect.falsy(part.Anchored)
				if part ~= box.PrimaryPart then
					expect.truthy(part:FindFirstChildOfClass("WeldConstraint") ~= nil)
				end
			end
		end
		box:Destroy()
	end)

	-- makeRod

	t.test("makeRod makes a fresh fuel rod item", function()
		local rod = ItemServer.makeRod(CFrame.new(1, 2, 3), false)
		expect.truthy(rod:IsA("BasePart"))
		expect.equal(rod:GetAttribute("ItemKind"), "FuelRod")
		expect.equal(rod:GetAttribute("Spent"), false)
		expect.falsy(rod.Anchored)
		expect.near((rod.Position - Vector3.new(1, 2, 3)).Magnitude, 0)
		rod:Destroy()
	end)

	t.test("makeRod makes a spent rod that looks different", function()
		local fresh, spent = ItemServer.makeRod(CFrame.new(), false), ItemServer.makeRod(CFrame.new(), true)
		expect.equal(spent:GetAttribute("Spent"), true)
		expect.truthy(fresh.Color ~= spent.Color)
		fresh:Destroy()
		spent:Destroy()
	end)

	-- makeSuit: a folded hazmat suit item that remembers its radiation

	t.test("makeSuit keeps the radiation and glows above the limit", function()
		local hot = ItemServer.makeSuit(CFrame.new(), 85)
		expect.equal(hot:GetAttribute("ItemKind"), "HazmatSuit")
		expect.equal(hot:GetAttribute("Radiation"), 85)
		expect.truthy(hot:FindFirstChildWhichIsA("PointLight", true) ~= nil)
		local clean = ItemServer.makeSuit(CFrame.new(), 0)
		expect.equal(clean:FindFirstChildWhichIsA("PointLight", true), nil)
		hot:Destroy()
		clean:Destroy()
	end)

	t.test("makeSuit has a Wear prompt", function()
		local suit = ItemServer.makeSuit(CFrame.new(), 0)
		local prompt = suit:FindFirstChildOfClass("ProximityPrompt")
		expect.truthy(prompt ~= nil)
		expect.equal(prompt.ActionText, "Wear")
		suit:Destroy()
	end)

	-- The left mouse button grabs items; a click on the prompt bubble must not put the suit on.
	t.test("makeSuit's Wear prompt is not clickable (E only)", function()
		local suit = ItemServer.makeSuit(CFrame.new(), 0)
		expect.falsy(suit:FindFirstChildOfClass("ProximityPrompt").ClickablePrompt)
		suit:Destroy()
	end)

	-- setSuitGlow follows the suit's radiation when it changes

	t.test("setSuitGlow turns the glow on and off", function()
		local suit = ItemServer.makeSuit(CFrame.new(), 0)
		suit:SetAttribute("Radiation", 90)
		ItemServer.setSuitGlow(suit)
		expect.truthy(suit:FindFirstChildWhichIsA("PointLight", true) ~= nil)
		suit:SetAttribute("Radiation", 10)
		ItemServer.setSuitGlow(suit)
		expect.equal(suit:FindFirstChildWhichIsA("PointLight", true), nil)
		suit:Destroy()
	end)

	-- findItemRoot: the part the mouse points at can be the item or any part of a model item

	t.test("findItemRoot of a single-part item is the part", function()
		local rod = ItemServer.makeRod(CFrame.new(), false)
		expect.equal(ItemServer.findItemRoot(rod), rod)
		rod:Destroy()
	end)

	t.test("findItemRoot of a part inside a model item is the model's root", function()
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root:SetAttribute("ItemKind", "ContaminationContainer")
		root.Parent = model
		model.PrimaryPart = root
		local wall = Instance.new("Part")
		wall.Parent = model
		expect.equal(ItemServer.findItemRoot(wall), root)
		expect.equal(ItemServer.findItemRoot(root), root)
		model:Destroy()
	end)

	t.test("findItemRoot is nil for map parts and nothing", function()
		local wall = Instance.new("Part")
		expect.equal(ItemServer.findItemRoot(wall), nil)
		expect.equal(ItemServer.findItemRoot(nil), nil)
		wall:Destroy()
	end)

	-- isItemKind: only known kinds count (a client could point at anything)

	t.test("isItemKind knows the item kinds from Config", function()
		expect.truthy(ItemServer.isItemKind("FuelRod"))
		expect.truthy(ItemServer.isItemKind("HazmatSuit"))
		expect.truthy(ItemServer.isItemKind("ContaminationContainer"))
		expect.falsy(ItemServer.isItemKind("SuitBin")) -- replaced by the contamination container
		expect.falsy(ItemServer.isItemKind("Wall"))
		expect.falsy(ItemServer.isItemKind(nil))
	end)

	-- shielding: what a contamination container holds neither radiates nor glows

	t.test("shieldsContents only for the contamination container", function()
		expect.truthy(ItemServer.shieldsContents("ContaminationContainer"))
		expect.falsy(ItemServer.shieldsContents("WoodenContainer"))
		expect.falsy(ItemServer.shieldsContents("FuelRod"))
		expect.falsy(ItemServer.shieldsContents(nil))
	end)

	t.test("setSuitGlow keeps a shielded hot suit dark", function()
		local suit = ItemServer.makeSuit(CFrame.new(), 95)
		expect.truthy(suit:FindFirstChildWhichIsA("PointLight", true) ~= nil)
		suit:SetAttribute("Shielded", true)
		ItemServer.setSuitGlow(suit)
		expect.equal(suit:FindFirstChildWhichIsA("PointLight", true), nil)
		suit:SetAttribute("Shielded", nil)
		ItemServer.setSuitGlow(suit)
		expect.truthy(suit:FindFirstChildWhichIsA("PointLight", true) ~= nil)
		suit:Destroy()
	end)

	-- collectItems: every item root in the world, also items inside a container that itself lives
	-- in the items folder (bug: they were missed, so they neither radiated nor glowed correctly)

	t.test("collectItems finds loose items, containers and what is inside them, once each", function()
		local folder = Instance.new("Folder")
		local rod = ItemServer.makeRod(CFrame.new(), false)
		rod.Parent = folder
		local container = ItemServer.makeContainer("ContaminationContainer", CFrame.new())
		container.Parent = folder
		local suit = ItemServer.makeSuit(CFrame.new(), 90)
		suit.Parent = container -- inside the container, as putIn does it
		local list = ItemServer.collectItems(folder, {}, { [suit] = container.PrimaryPart })
		local seen = {}
		for _, item in list do
			seen[item] = (seen[item] or 0) + 1
		end
		expect.equal(seen[rod], 1)
		expect.equal(seen[container.PrimaryPart], 1)
		expect.equal(seen[suit], 1)
		expect.equal(#list, 3)
		folder:Destroy()
	end)

	t.test("collectItems includes map items and skips destroyed ones", function()
		local folder = Instance.new("Folder")
		local mapItem = ItemServer.makeRod(CFrame.new(), false)
		mapItem.Parent = workspace
		local gone = ItemServer.makeSuit(CFrame.new(), 0) -- never parented: destroyed
		local list = ItemServer.collectItems(folder, { [mapItem] = CFrame.new() }, { [gone] = mapItem })
		expect.equal(#list, 1)
		expect.equal(list[1], mapItem)
		mapItem:Destroy()
		folder:Destroy()
	end)

	-- spawn markers: invisible map parts where an item appears at the start of every round

	t.test("findSpawnMarkers returns parts with a known SpawnItem kind", function()
		local folder = Instance.new("Folder")
		local good = Instance.new("Part")
		good:SetAttribute("SpawnItem", "ContaminationContainer")
		good.Parent = folder
		local unknown = Instance.new("Part")
		unknown:SetAttribute("SpawnItem", "Rocket")
		unknown.Parent = folder
		local plain = Instance.new("Part")
		plain.Parent = folder
		local markers = ItemServer.findSpawnMarkers(folder)
		expect.equal(#markers, 1)
		expect.equal(markers[1].Part, good)
		expect.equal(markers[1].Kind, "ContaminationContainer")
		folder:Destroy()
	end)

	t.test("findSpawnMarkers of nothing is empty", function()
		expect.equal(#ItemServer.findSpawnMarkers(nil), 0)
	end)

	-- fuel types: the rod remembers its fuel; each type looks different

	t.test("makeRod remembers the fuel type, basic Uranium 235 by default", function()
		local basic = ItemServer.makeRod(CFrame.new(), false)
		local pu = ItemServer.makeRod(CFrame.new(), false, "Pu239")
		expect.equal(basic:GetAttribute("FuelType"), "U235")
		expect.equal(pu:GetAttribute("FuelType"), "Pu239")
		expect.truthy(basic.Color ~= pu.Color)
		basic:Destroy()
		pu:Destroy()
	end)

	-- A rod taken out early remembers how much fuel it has left.
	t.test("makeRod remembers leftover fuel, full by default", function()
		local full = ItemServer.makeRod(CFrame.new(), false, "U238")
		local used = ItemServer.makeRod(CFrame.new(), false, "U238", 64)
		expect.equal(full:GetAttribute("Fuel"), 100)
		expect.equal(used:GetAttribute("Fuel"), 64)
		full:Destroy()
		used:Destroy()
	end)

	t.test("itemLabel shows leftover fuel of a partly used rod", function()
		local used = ItemServer.makeRod(CFrame.new(), false, "U238", 64.4)
		local full = ItemServer.makeRod(CFrame.new(), false, "U238")
		expect.equal(ItemServer.itemLabel(used), "Uranium 238 rod 64%")
		expect.equal(ItemServer.itemLabel(full), "Uranium 238 rod") -- a full rod needs no %
		used:Destroy()
		full:Destroy()
	end)

	t.test("makeRod falls back to Uranium 235 for an unknown fuel type", function()
		local rod = ItemServer.makeRod(CFrame.new(), false, "Banana")
		expect.equal(rod:GetAttribute("FuelType"), "U235")
		rod:Destroy()
	end)

	-- makeShopItem: everything the ordering terminal sells becomes a real item

	t.test("makeShopItem makes every catalog item", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		for _, entry in Config.Shop.Catalog do
			local item = ItemServer.makeShopItem(entry, CFrame.new(0, 10, 0))
			local root = ItemServer.findItemRoot(item)
			expect.truthy(root ~= nil)
			expect.equal(root:GetAttribute("ItemKind"), entry.Item)
			expect.falsy(root.Anchored)
			item:Destroy()
		end
	end)

	t.test("makeShopItem gives fuel rods their fuel type", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		for _, entry in Config.Shop.Catalog do
			if entry.Item == "FuelRod" then
				local rod = ItemServer.makeShopItem(entry, CFrame.new())
				expect.equal(rod:GetAttribute("FuelType"), entry.FuelType)
				rod:Destroy()
			end
		end
	end)

	-- markBody: a dead character becomes a carryable item (ItemKind on its root part)
	local function fakeCharacter(): (Model, BasePart, BasePart)
		local character = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Parent = character
		local arm = Instance.new("Part")
		arm.Name = "Left Arm"
		arm.Parent = character
		local head = Instance.new("Part")
		head.Name = "Head"
		head.Parent = character
		character.PrimaryPart = head -- like the game's R6 characters
		return character, root, arm
	end

	t.test("markBody makes the character an item: any limb finds the root part", function()
		local character, root, arm = fakeCharacter()
		expect.equal(ItemServer.findItemRoot(arm), nil) -- a living character is not an item
		ItemServer.markBody(root)
		expect.equal(root:GetAttribute("ItemKind"), "Body")
		expect.equal(character.PrimaryPart, root) -- carried, outlined and checked by the root part
		expect.equal(ItemServer.findItemRoot(arm), root)
		expect.equal(ItemServer.findItemRoot(character:FindFirstChild("Head")), root)
		expect.equal(ItemServer.findItemRoot(root), root)
		character:Destroy()
	end)

	t.test("markBody of a loose part (no model) only sets the kind", function()
		local part = Instance.new("Part")
		ItemServer.markBody(part)
		expect.equal(part:GetAttribute("ItemKind"), "Body")
		part:Destroy()
	end)

	t.test("markBody of nil does nothing", function()
		ItemServer.markBody(nil)
	end)

	-- A hazmat suit from the shop is a clean, wearable suit, like one from the locker.
	t.test("makeShopItem makes a clean wearable hazmat suit", function()
		local ReplicatedStorage = game:GetService("ReplicatedStorage")
		local Config = require(ReplicatedStorage.Shared.Config)
		local Carry = require(ReplicatedStorage.Shared.Carry)
		local suit = ItemServer.makeShopItem({ Item = "HazmatSuit" }, CFrame.new()) :: BasePart
		expect.equal(suit:GetAttribute("ItemKind"), "HazmatSuit")
		expect.equal(suit:GetAttribute("Radiation"), 0)
		expect.truthy(suit:FindFirstChild("WearPrompt", true) ~= nil)
		expect.falsy(suit:FindFirstChild("RadiationGlow"))
		-- suits are carried or worn, never pocketed into the inventory
		expect.falsy(suit:FindFirstChild("PickupPrompt", true))
		-- it goes back into the hazmat locker like any clean suit
		expect.equal(Carry.lockerAccepts(0, suit:GetAttribute("Radiation"), Config.Items), "Ok")
		suit:Destroy()
	end)

	-- Containers from the shop are models with a root part, like the suit bin.
	t.test("makeShopItem builds containers as open boxes", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		for _, entry in Config.Shop.Catalog do
			if Config.Items.Kinds[entry.Item].Capacity then
				local item = ItemServer.makeShopItem(entry, CFrame.new())
				expect.truthy(item:IsA("Model"))
				expect.truthy(item.PrimaryPart ~= nil)
				item:Destroy()
			end
		end
	end)

	-- medicine, food and tools go into the inventory: an E "Pick up" prompt (keyboard only: the
	-- left mouse button grabs). Eating is F on the selected slot, so there is no Use prompt any more.

	t.test("inventory items from the shop have an E Pick up prompt, no Use prompt", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local pickable = { Tablets = true, Bandage = true, Adrenaline = true, Banana = true, Juice = true, FireExtinguisher = true, Defibrillator = true }
		for _, entry in Config.Shop.Catalog do
			if pickable[entry.Item] then
				local item = ItemServer.makeShopItem(entry, CFrame.new())
				local prompt = item:FindFirstChild("PickupPrompt")
				expect.truthy(prompt ~= nil and prompt:IsA("ProximityPrompt"))
				expect.equal(prompt.ActionText, "Pick up")
				expect.equal(prompt.KeyboardKeyCode, Enum.KeyCode.E)
				expect.equal(prompt.ObjectText, ItemServer.itemLabel(item))
				expect.equal(prompt.MaxActivationDistance, Config.Inventory.PickupRange)
				expect.falsy(prompt.ClickablePrompt)
				expect.equal(item:FindFirstChild("UsePrompt"), nil)
				item:Destroy()
			end
		end
	end)

	t.test("addPickupPrompt adds the prompt once", function()
		local part = Instance.new("Part")
		part:SetAttribute("ItemKind", "Banana")
		local first = ItemServer.addPickupPrompt(part)
		expect.equal(ItemServer.addPickupPrompt(part), first)
		local count = 0
		for _, child in part:GetChildren() do
			if child:IsA("ProximityPrompt") then
				count += 1
			end
		end
		expect.equal(count, 1)
		part:Destroy()
	end)

	-- kitchenette food: coffee and snacks are made the same way as shop goods

	t.test("coffee and snacks are items with a Pick up prompt", function()
		for _, kind in { "Coffee", "Chips", "ChocolateBar", "ReadyMeal" } do
			local item = ItemServer.makeShopItem({ Item = kind }, CFrame.new())
			expect.equal(item:GetAttribute("ItemKind"), kind)
			expect.equal(item:FindFirstChild("PickupPrompt").ActionText, "Pick up")
			item:Destroy()
		end
	end)

	t.test("perishable food starts fresh, snacks do not spoil", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local meal = ItemServer.makeShopItem({ Item = "ReadyMeal" }, CFrame.new())
		expect.equal(meal:GetAttribute("Perishable"), true)
		expect.equal(meal:GetAttribute("FreshLeft"), Config.Kitchen.Spoil.FreshSeconds)
		local chips = ItemServer.makeShopItem({ Item = "Chips" }, CFrame.new())
		expect.equal(chips:GetAttribute("Perishable"), nil)
		meal:Destroy()
		chips:Destroy()
	end)

	t.test("itemLabel shows spoiled, warm and fresh food", function()
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new())
		expect.equal(ItemServer.itemLabel(banana), "Banana")
		banana:SetAttribute("FreshLeft", 210)
		expect.equal(ItemServer.itemLabel(banana), "Banana (fresh 50%)")
		banana:SetAttribute("Spoiled", true)
		expect.equal(ItemServer.itemLabel(banana), "Spoiled Banana")
		local meal = ItemServer.makeShopItem({ Item = "ReadyMeal" }, CFrame.new())
		meal:SetAttribute("Warm", true)
		expect.equal(ItemServer.itemLabel(meal), "Warm Ready meal")
		banana:Destroy()
		meal:Destroy()
	end)

	-- After spoiling or heating, the food looks different and its prompt names it.
	t.test("refreshFood recolors the food and renames its prompt", function()
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new())
		local freshColor = banana.Color
		banana:SetAttribute("Spoiled", true)
		ItemServer.refreshFood(banana)
		expect.truthy(banana.Color ~= freshColor)
		expect.equal(banana.PickupPrompt.ObjectText, "Spoiled Banana")
		local meal = ItemServer.makeShopItem({ Item = "ReadyMeal" }, CFrame.new())
		local coldColor = meal.Color
		meal:SetAttribute("Warm", true)
		ItemServer.refreshFood(meal)
		expect.truthy(meal.Color ~= coldColor)
		expect.equal(meal.PickupPrompt.ObjectText, "Warm Ready meal")
		banana:Destroy()
		meal:Destroy()
	end)

	t.test("items that do not go in the inventory have no Pick up prompt", function()
		local rod = ItemServer.makeRod(CFrame.new(), false)
		expect.equal(rod:FindFirstChild("PickupPrompt"), nil)
		expect.equal(rod:FindFirstChild("UsePrompt"), nil)
		rod:Destroy()
	end)

	t.test("makePeel makes a banana peel item (not for the inventory)", function()
		local peel = ItemServer.makePeel(CFrame.new(1, 2, 3))
		expect.equal(peel:GetAttribute("ItemKind"), "BananaPeel")
		expect.equal(peel:FindFirstChild("PickupPrompt"), nil)
		peel:Destroy()
	end)

	-- the fire extinguisher: a full charge, a powder spray that is off until used

	t.test("a new fire extinguisher is full and has a spray, switched off", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Shop = require(game:GetService("ReplicatedStorage").Shared.Shop)
		local ext = ItemServer.makeShopItem(Shop.findItem("FireExtinguisher", Config.Shop), CFrame.new())
		expect.equal(ext:GetAttribute("Charge"), Config.Extinguisher.Capacity)
		local spray = ext:FindFirstChildWhichIsA("ParticleEmitter", true)
		expect.truthy(spray ~= nil)
		expect.falsy(spray.Enabled)
		ext:Destroy()
	end)

	t.test("itemLabel shows how full an extinguisher is", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Shop = require(game:GetService("ReplicatedStorage").Shared.Shop)
		local ext = ItemServer.makeShopItem(Shop.findItem("FireExtinguisher", Config.Shop), CFrame.new())
		expect.equal(ItemServer.itemLabel(ext), "Fire extinguisher 100%")
		ext:SetAttribute("Charge", 0)
		expect.equal(ItemServer.itemLabel(ext), "Fire extinguisher empty")
		ext:Destroy()
	end)

	-- itemLabel: the name shown when looking at an item

	t.test("itemLabel names items, fuel rods by their fuel", function()
		local suit = ItemServer.makeSuit(CFrame.new(), 0)
		local pu = ItemServer.makeRod(CFrame.new(), false, "Pu239")
		local spent = ItemServer.makeRod(CFrame.new(), true, "U238")
		expect.equal(ItemServer.itemLabel(suit), "Hazmat suit")
		expect.equal(ItemServer.itemLabel(pu), "Plutonium rod")
		expect.equal(ItemServer.itemLabel(spent), "Spent Uranium 238 rod")
		suit:Destroy()
		pu:Destroy()
		spent:Destroy()
	end)

	-- the mop: a model item (stick + head) with wipes left; it breaks into a stick and a cloth

	t.test("makeMop makes a new mop with all its wipes, clean", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local mop = ItemServer.makeMop(CFrame.new())
		local root = ItemServer.findItemRoot(mop)
		expect.truthy(root ~= nil)
		expect.equal(root:GetAttribute("ItemKind"), "Mop")
		expect.equal(root:GetAttribute("Uses"), Config.Puddles.MopDurability)
		expect.falsy(root:GetAttribute("Contaminated"))
		expect.equal(root:FindFirstChild("RadiationGlow"), nil)
		expect.equal(ItemServer.itemLabel(root), "Mop 5/5")
		mop:Destroy()
	end)

	t.test("makeMop parts are welded together and not anchored", function()
		local mop = ItemServer.makeMop(CFrame.new())
		local head = mop:FindFirstChild("MopHead")
		expect.truthy(head ~= nil)
		expect.truthy(head:FindFirstChildOfClass("WeldConstraint") ~= nil)
		for _, part in mop:GetDescendants() do
			if part:IsA("BasePart") then
				expect.falsy(part.Anchored)
			end
		end
		mop:Destroy()
	end)

	t.test("makeMop keeps wipes left and contamination; a contaminated mop glows", function()
		local mop = ItemServer.makeMop(CFrame.new(), 2, true)
		local root = mop.PrimaryPart
		expect.equal(root:GetAttribute("Uses"), 2)
		expect.truthy(root:GetAttribute("Contaminated"))
		expect.truthy(root:FindFirstChild("RadiationGlow") ~= nil)
		expect.equal(ItemServer.itemLabel(root), "Contaminated mop 2/5")
		mop:Destroy()
	end)

	t.test("makeMopStick is an ordinary stick item", function()
		local stick = ItemServer.makeMopStick(CFrame.new())
		expect.equal(stick:GetAttribute("ItemKind"), "MopStick")
		expect.falsy(stick:GetAttribute("Contaminated"))
		expect.equal(ItemServer.itemLabel(stick), "Mop stick")
		stick:Destroy()
	end)

	t.test("makeMopCloth: clean, or contaminated and glowing", function()
		local clean = ItemServer.makeMopCloth(CFrame.new(), false)
		local dirty = ItemServer.makeMopCloth(CFrame.new(), true)
		expect.equal(clean:GetAttribute("ItemKind"), "MopCloth")
		expect.falsy(clean:GetAttribute("Contaminated"))
		expect.equal(clean:FindFirstChild("RadiationGlow"), nil)
		expect.equal(ItemServer.itemLabel(clean), "Mop cloth")
		expect.truthy(dirty:GetAttribute("Contaminated"))
		expect.truthy(dirty:FindFirstChild("RadiationGlow") ~= nil)
		expect.equal(ItemServer.itemLabel(dirty), "Contaminated mop cloth")
		clean:Destroy()
		dirty:Destroy()
	end)

	t.test("setContaminationGlow: on when contaminated, off when shielded or clean", function()
		local cloth = ItemServer.makeMopCloth(CFrame.new(), true)
		cloth:SetAttribute("Shielded", true) -- inside a contamination container
		ItemServer.setContaminationGlow(cloth)
		expect.equal(cloth:FindFirstChild("RadiationGlow"), nil)
		cloth:SetAttribute("Shielded", nil)
		ItemServer.setContaminationGlow(cloth)
		expect.truthy(cloth:FindFirstChild("RadiationGlow") ~= nil)
		cloth:SetAttribute("Contaminated", nil)
		ItemServer.setContaminationGlow(cloth)
		expect.equal(cloth:FindFirstChild("RadiationGlow"), nil)
		cloth:Destroy()
	end)

	t.test("contaminateMop marks a clean mop, recolors its head and makes it glow", function()
		local clean = ItemServer.makeMop(CFrame.new())
		local dirty = ItemServer.makeMop(CFrame.new(), 5, true)
		ItemServer.contaminateMop(clean.PrimaryPart)
		expect.truthy(clean.PrimaryPart:GetAttribute("Contaminated"))
		expect.truthy(clean.PrimaryPart:FindFirstChild("RadiationGlow") ~= nil)
		expect.equal(clean.MopHead.Color, dirty.MopHead.Color)
		clean:Destroy()
		dirty:Destroy()
	end)

	-- the mop's Blender look (ServerStorage.ItemModels.Mop: Body + Cloth, pivot = the stick centre)
	local function fakeMopModel(): Model
		local model = Instance.new("Model")
		model.Name = "Mop"
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(5, 0.3, 0.3)
		body.Parent = model
		local cloth = Instance.new("Part")
		cloth.Name = "Cloth"
		cloth.Size = Vector3.new(0.6, 0.6, 0.6)
		cloth.CFrame = CFrame.new(-2.9, 0, 0)
		cloth.Color = Color3.fromRGB(10, 10, 10)
		cloth.Parent = model
		model.WorldPivot = CFrame.new()
		return model
	end

	t.test("makeMop with a model wears it and hides the plain stick and head", function()
		local template = fakeMopModel()
		local mop = ItemServer.makeMop(CFrame.new(1, 2, 3), nil, false, template)
		local look = mop.PrimaryPart:FindFirstChild("Look")
		expect.truthy(look ~= nil)
		expect.truthy(look:FindFirstChild("Cloth") ~= nil)
		expect.equal(mop.PrimaryPart.Transparency, 1)
		expect.equal(mop.MopHead.Transparency, 1)
		expect.near((look.Cloth.Position - Vector3.new(1 - 2.9, 2, 3)).Magnitude, 0, 1e-3)
		expect.equal(#template:GetChildren(), 2) -- the template is not changed
		mop:Destroy()
		template:Destroy()
	end)

	t.test("the mop model's cloth takes the head's colour: clean, dirty, and dirty after contaminateMop", function()
		local template = fakeMopModel()
		local clean = ItemServer.makeMop(CFrame.new(), nil, false, template)
		local dirty = ItemServer.makeMop(CFrame.new(), 5, true, template)
		expect.equal(clean.PrimaryPart.Look.Cloth.Color, clean.MopHead.Color)
		expect.equal(dirty.PrimaryPart.Look.Cloth.Color, dirty.MopHead.Color)
		expect.truthy(clean.PrimaryPart.Look.Cloth.Color ~= dirty.PrimaryPart.Look.Cloth.Color)
		ItemServer.contaminateMop(clean.PrimaryPart)
		expect.equal(clean.PrimaryPart.Look.Cloth.Color, dirty.PrimaryPart.Look.Cloth.Color)
		clean:Destroy()
		dirty:Destroy()
		template:Destroy()
	end)

	t.test("the mop has a Pick up prompt on its stick; the broken parts do not", function()
		local mop = ItemServer.makeMop(CFrame.new())
		local prompt = mop.PrimaryPart:FindFirstChild("PickupPrompt")
		expect.truthy(prompt ~= nil)
		expect.equal(prompt.ObjectText, "Mop 5/5")
		local stick = ItemServer.makeMopStick(CFrame.new())
		local cloth = ItemServer.makeMopCloth(CFrame.new(), false)
		expect.equal(stick:FindFirstChild("PickupPrompt"), nil)
		expect.equal(cloth:FindFirstChild("PickupPrompt"), nil)
		mop:Destroy()
		stick:Destroy()
		cloth:Destroy()
	end)

	t.test("makeShopItem makes the mop as a new mop", function()
		local mop = ItemServer.makeShopItem({ Item = "Mop" }, CFrame.new())
		expect.truthy(mop:IsA("Model"))
		expect.equal(mop.PrimaryPart:GetAttribute("ItemKind"), "Mop")
		mop:Destroy()
	end)

	-- the fuel capsule look: a Studio model (Body, Outline, Glass, Fuel) welded onto the rod's
	-- invisible root part; the root keeps all the item logic

	-- a stand-in for ServerStorage.ItemModels.FuelCapsule: an upright capsule 1 x 3 x 1
	local function fakeCapsule(): Model
		local model = Instance.new("Model")
		model.Name = "FuelCapsule"
		for name, info in { Body = { 3, 0 }, Outline = { 3.1, 0 }, Glass = { 2, 0 }, Fuel = { 1.8, -0.2 } } do
			local p = Instance.new("Part")
			p.Name = name
			p.Size = Vector3.new(1, info[1], 1)
			p.CFrame = CFrame.new(10, 20 + info[2], 30) -- away from the origin on purpose
			p.Parent = model
		end
		return model
	end

	t.test("rodLook: fresh rods glow in their fuel's color, spent ones are dull with wisps", function()
		local u235 = ItemServer.rodLook(false, "U235")
		local u238 = ItemServer.rodLook(false, "U238")
		local pu = ItemServer.rodLook(false, "Pu239")
		local spent = ItemServer.rodLook(true, "Pu239")
		expect.truthy(u235.Neon and u235.Light and not u235.Wisps)
		expect.truthy(u235.Glow ~= u238.Glow and u238.Glow ~= pu.Glow and u235.Glow ~= pu.Glow)
		expect.equal(u235.Glow, ItemServer.fuelColor("U235"))
		expect.falsy(spent.Neon)
		expect.falsy(spent.Light)
		expect.truthy(spent.Wisps)
		expect.equal(spent.Glow, ItemServer.SPENT_COLOR)
		expect.truthy(spent.GlassTransparency < u235.GlassTransparency) -- cloudy glass
	end)

	t.test("rodLook: unknown or missing fuel type looks like Uranium 235", function()
		expect.equal(ItemServer.rodLook(false, nil).Glow, ItemServer.rodLook(false, "U235").Glow)
		expect.equal(ItemServer.rodLook(false, "Banana").Glow, ItemServer.rodLook(false, "U235").Glow)
	end)

	t.test("dressRod welds the capsule onto an invisible root, lying along the root's X axis", function()
		local root = Instance.new("Part")
		root.CFrame = CFrame.new(1, 2, 3)
		expect.truthy(ItemServer.dressRod(root, fakeCapsule()))
		local look = root:FindFirstChild("Look")
		expect.truthy(look ~= nil and look:IsA("Model"))
		expect.equal(root.Transparency, 1)
		-- the root takes the capsule's size: 3 long (X), 1 x 1 across
		expect.near(root.Size.X, 3.1, 1e-3)
		expect.near(root.Size.Y, 1, 1e-3)
		expect.near(root.Size.Z, 1, 1e-3)
		for _, name in { "Body", "Outline", "Glass", "Fuel" } do
			local part = look:FindFirstChild(name) :: BasePart
			expect.truthy(part ~= nil)
			expect.falsy(part.CanCollide)
			expect.falsy(part.CanTouch)
			expect.truthy(part.Massless)
			expect.falsy(part.Anchored)
			local weld = part:FindFirstChildOfClass("WeldConstraint")
			expect.truthy(weld ~= nil and weld.Part0 == root and weld.Part1 == part)
			-- the capsule's height runs along the root's X axis, centred on the root
			expect.near(math.abs(part.CFrame.UpVector:Dot(root.CFrame.RightVector)), 1, 1e-3)
		end
		local fuel = look.Fuel :: BasePart
		expect.near((root.CFrame:PointToObjectSpace(fuel.Position) - Vector3.new(-0.2, 0, 0)).Magnitude, 0, 1e-3)
		-- clicking any part of the capsule finds the rod
		root:SetAttribute("ItemKind", "FuelRod")
		expect.equal(ItemServer.findItemRoot(look.Body), root)
		root:Destroy()
	end)

	t.test("dressRod without a capsule model leaves the rod as a plain visible part", function()
		local root = Instance.new("Part")
		root.Size = Vector3.new(4, 0.8, 0.8)
		expect.falsy(ItemServer.dressRod(root, nil))
		expect.equal(root:FindFirstChild("Look"), nil)
		expect.equal(root.Transparency, 0)
		expect.equal(root.Size, Vector3.new(4, 0.8, 0.8))
		root:Destroy()
	end)

	t.test("dressRod does not change the template model", function()
		local template = fakeCapsule()
		local root = Instance.new("Part")
		ItemServer.dressRod(root, template)
		expect.equal(#template:GetChildren(), 4)
		expect.equal((template.Fuel :: BasePart).Position, Vector3.new(10, 19.8, 30))
		root:Destroy()
		template:Destroy()
	end)

	t.test("paintRod colors the capsule's fuel by the look and can hide it", function()
		local root = Instance.new("Part")
		ItemServer.dressRod(root, fakeCapsule())
		local look = root.Look
		ItemServer.paintRod(root, false, "Pu239")
		expect.equal((look.Fuel :: BasePart).Color, ItemServer.fuelColor("Pu239"))
		expect.equal((look.Fuel :: BasePart).Material, Enum.Material.Neon)
		local light = look.Fuel:FindFirstChildOfClass("PointLight")
		expect.truthy(light ~= nil and light.Enabled)
		expect.equal((look.Body :: BasePart).Transparency, 0)

		ItemServer.paintRod(root, true, "Pu239")
		expect.equal((look.Fuel :: BasePart).Color, ItemServer.SPENT_COLOR)
		expect.truthy((look.Fuel :: BasePart).Material ~= Enum.Material.Neon)
		expect.falsy(look.Fuel:FindFirstChildOfClass("PointLight").Enabled)
		local wisps = look.Fuel:FindFirstChildOfClass("ParticleEmitter")
		expect.truthy(wisps ~= nil and wisps.Enabled)

		ItemServer.paintRod(root, false, "U235", false) -- hidden (an empty reactor slot)
		for _, part in look:GetChildren() do
			expect.equal((part :: BasePart).Transparency, 1)
		end
		expect.falsy(look.Fuel:FindFirstChildOfClass("PointLight").Enabled)
		root:Destroy()
	end)

	t.test("paintRod on a rod without a capsule colors the rod itself (old look)", function()
		local root = Instance.new("Part")
		ItemServer.paintRod(root, false, "U238")
		expect.equal(root.Color, ItemServer.fuelColor("U238"))
		expect.equal(root.Material, Enum.Material.Neon)
		ItemServer.paintRod(root, true, "U238")
		expect.equal(root.Color, ItemServer.SPENT_COLOR)
		ItemServer.paintRod(root, false, "U238", false)
		expect.equal(root.Transparency, 1)
		root:Destroy()
	end)

	t.test("capsuleSize: the rod's size with a capsule model, the plain rod's size without", function()
		local template = fakeCapsule()
		local size = ItemServer.capsuleSize(template)
		expect.near(size.X, 3.1, 1e-3) -- the capsule's height lies along X
		expect.near(size.Y, 1, 1e-3)
		expect.near(size.Z, 1, 1e-3)
		expect.equal(ItemServer.capsuleSize(nil), Vector3.new(4, 0.8, 0.8))
		template:Destroy()
	end)

	t.test("makeRod with a capsule model: invisible root with the capsule, same item data", function()
		local template = fakeCapsule()
		local rod = ItemServer.makeRod(CFrame.new(1, 2, 3), true, "U238", nil, template)
		expect.equal(rod:GetAttribute("ItemKind"), "FuelRod")
		expect.equal(rod:GetAttribute("Spent"), true)
		expect.equal(rod:GetAttribute("FuelType"), "U238")
		expect.equal(rod.Transparency, 1)
		expect.equal((rod.Look.Fuel :: BasePart).Color, ItemServer.SPENT_COLOR)
		expect.near((rod.Position - Vector3.new(1, 2, 3)).Magnitude, 0, 1e-4)
		rod:Destroy()
		template:Destroy()
	end)

	-- dressItem: any item model from ServerStorage.ItemModels welded onto the item's root by the
	-- model's pivot (the root keeps the item logic and collisions, its own looks are hidden)

	-- a stand-in model: a body 1 stud above the pivot, the pivot away from the origin
	local function fakeModel(): Model
		local model = Instance.new("Model")
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(2, 1, 1)
		body.CFrame = CFrame.new(50, 51, 50)
		body.Parent = model
		local outline = Instance.new("Part")
		outline.Name = "Outline"
		outline.Size = Vector3.new(2.1, 1.1, 1.1)
		outline.CFrame = body.CFrame
		outline.Parent = model
		model.WorldPivot = CFrame.new(50, 50, 50)
		return model
	end

	t.test("dressItem welds the model onto the root by its pivot and hides the root", function()
		local root = Instance.new("Part")
		root.CFrame = CFrame.new(1, 2, 3) * CFrame.Angles(0, math.rad(90), 0)
		local extra = Instance.new("Part")
		expect.truthy(ItemServer.dressItem(root, fakeModel(), { extra }))
		local look = root:FindFirstChild("Look")
		expect.truthy(look ~= nil and look:IsA("Model"))
		expect.equal(root.Transparency, 1)
		expect.equal(extra.Transparency, 1)
		expect.truthy(root.CanCollide) -- the root still collides
		local body = look:FindFirstChild("Body") :: BasePart
		-- 1 stud above the pivot -> 1 stud above the root, turned with it
		expect.near((root.CFrame:PointToObjectSpace(body.Position) - Vector3.new(0, 1, 0)).Magnitude, 0, 1e-4)
		expect.near(body.CFrame.RightVector:Dot(root.CFrame.RightVector), 1, 1e-4)
		for _, part in look:GetChildren() do
			local p = part :: BasePart
			expect.falsy(p.CanCollide)
			expect.falsy(p.CanTouch)
			expect.falsy(p.Anchored)
			expect.truthy(p.Massless)
			local weld = p:FindFirstChildOfClass("WeldConstraint")
			expect.truthy(weld ~= nil and weld.Part0 == root)
		end
		root:SetAttribute("ItemKind", "Tablets")
		expect.equal(ItemServer.findItemRoot(body), root)
		root:Destroy()
		extra:Destroy()
	end)

	t.test("dressItem without a model changes nothing", function()
		local root = Instance.new("Part")
		local extra = Instance.new("Part")
		expect.falsy(ItemServer.dressItem(root, nil, { extra }))
		expect.equal(root.Transparency, 0)
		expect.equal(extra.Transparency, 0)
		expect.equal(root:FindFirstChild("Look"), nil)
		root:Destroy()
		extra:Destroy()
	end)

	t.test("itemTemplate finds a model by item kind, nil for unknown names", function()
		expect.equal(ItemServer.itemTemplate("NoSuchItemModel"), nil)
		expect.equal(ItemServer.itemTemplate(nil), nil)
	end)

	t.test("makeContainer with a model hides the old box and its painted label", function()
		local box = ItemServer.makeContainer("WoodenContainer", CFrame.new(), fakeModel())
		local base = box.PrimaryPart :: BasePart
		expect.truthy(base:FindFirstChild("Look") ~= nil)
		for _, part in box:GetChildren() do
			if part:IsA("BasePart") then
				expect.equal(part.Transparency, 1)
				expect.truthy(part.CanCollide) -- the walls still hold items in
				expect.equal(part:FindFirstChildOfClass("SurfaceGui"), nil)
			end
		end
		box:Destroy()
	end)

	t.test("makeSealedBox with a model hides the old box and its painted label", function()
		local box = ItemServer.makeSealedBox("SealedWoodenContainer", CFrame.new(), 10, fakeModel())
		expect.truthy(box.PrimaryPart:FindFirstChild("Look") ~= nil)
		for _, part in box:GetChildren() do
			if part:IsA("BasePart") then
				expect.equal(part.Transparency, 1)
				expect.equal(part:FindFirstChildOfClass("SurfaceGui"), nil)
			end
		end
		box:Destroy()
	end)

	t.test("refreshFood on food with a model: a spoiled or warm effect instead of a tint", function()
		local banana = ItemServer.makeShopItem({ Item = "Banana" }, CFrame.new(), fakeModel()) :: BasePart
		expect.truthy(banana:FindFirstChild("Look") ~= nil)
		banana:SetAttribute("Spoiled", true)
		ItemServer.refreshFood(banana)
		local fx = banana:FindFirstChild("FoodState") :: ParticleEmitter
		expect.truthy(fx ~= nil and fx.Enabled)
		local spoiledColor = fx.Color.Keypoints[1].Value
		banana:SetAttribute("Spoiled", nil)
		banana:SetAttribute("Warm", true)
		ItemServer.refreshFood(banana)
		expect.truthy(fx.Enabled)
		expect.truthy(fx.Color.Keypoints[1].Value ~= spoiledColor)
		banana:SetAttribute("Warm", nil)
		ItemServer.refreshFood(banana)
		expect.falsy(fx.Enabled)
		banana:Destroy()
	end)
end
