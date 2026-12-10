-- Tests for ServerScriptService.Server.RadiationServer helpers: zones, carried rods, the suit look.
return function(t)
	local RadiationServer = require(game:GetService("ServerScriptService").Server.RadiationServer)
	local expect = t.expect

	-- getZones: parts in the RadiationZones folder with a Zone attribute

	t.test("getZones returns parts with a Zone attribute", function()
		local folder = Instance.new("Folder")
		local a = Instance.new("Part")
		a.Name = "ReactorHall"
		a:SetAttribute("Zone", "ReactorRoom")
		a.Parent = folder
		local b = Instance.new("Part")
		b.Name = "NoAttribute"
		b.Parent = folder
		local c = Instance.new("Folder")
		c:SetAttribute("Zone", "GarbageRoom") -- not a part
		c.Parent = folder
		local zones = RadiationServer.getZones(folder)
		expect.equal(#zones, 1)
		expect.equal(zones[1].Part, a)
		expect.equal(zones[1].Zone, "ReactorRoom")
		folder:Destroy()
	end)

	t.test("getZones of a missing folder is empty", function()
		expect.equal(#RadiationServer.getZones(nil), 0)
	end)

	-- removeLockerSigns: the locker has no sign or count board; the count is in its E prompt

	t.test("removeLockerSigns removes the door sign and the old floating count board", function()
		local locker = Instance.new("Part")
		local sign = Instance.new("SurfaceGui")
		sign.Name = "Sign"
		sign.Parent = locker
		local board = Instance.new("BillboardGui")
		board.Name = "CountBoard"
		board.Parent = locker
		local keep = Instance.new("Attachment")
		keep.Parent = locker
		RadiationServer.removeLockerSigns(locker)
		expect.equal(locker:FindFirstChild("Sign"), nil)
		expect.equal(locker:FindFirstChild("CountBoard"), nil)
		expect.equal(keep.Parent, locker)
		locker:Destroy()
	end)

	t.test("removeLockerSigns on a locker without signs changes nothing", function()
		local locker = Instance.new("Part")
		RadiationServer.removeLockerSigns(locker)
		expect.equal(#locker:GetChildren(), 0)
		locker:Destroy()
	end)

	-- lockerPrompt: the E prompt that hands out suits

	t.test("lockerPrompt makes the take-suit prompt on the locker, once", function()
		local locker = Instance.new("Part")
		local prompt = RadiationServer.lockerPrompt(locker, 8)
		expect.equal(prompt.Parent, locker)
		expect.equal(prompt.ActionText, "Take hazmat suit")
		expect.equal(prompt.MaxActivationDistance, 8)
		expect.falsy(prompt.RequiresLineOfSight)
		expect.equal(RadiationServer.lockerPrompt(locker, 8), prompt)
		expect.equal(#locker:GetChildren(), 1)
		locker:Destroy()
	end)

	t.test("drawLockerPrompt shows the suit count on the prompt", function()
		local locker = Instance.new("Part")
		local prompt = RadiationServer.lockerPrompt(locker, 8)
		RadiationServer.drawLockerPrompt(prompt, 6, 10)
		expect.equal(prompt.ObjectText, "Hazmat suits 6/10")
		RadiationServer.drawLockerPrompt(prompt, 0, 10)
		expect.equal(prompt.ObjectText, "Hazmat suits 0/10")
		locker:Destroy()
	end)

	-- rodKindOf: which rod an item is (fuel rods are physical items now, not tools)

	local function makeItem(kind, spent)
		local part = Instance.new("Part")
		part:SetAttribute("ItemKind", kind)
		part:SetAttribute("Spent", spent)
		return part
	end

	t.test("rodKindOf tells fresh and spent rods apart", function()
		local fresh, spent = makeItem("FuelRod", false), makeItem("FuelRod", true)
		expect.equal(RadiationServer.rodKindOf(fresh), "Fresh")
		expect.equal(RadiationServer.rodKindOf(spent), "Spent")
		fresh:Destroy()
		spent:Destroy()
	end)

	t.test("rodKindOf is nil for other items or nothing", function()
		local suit = makeItem("HazmatSuit", nil)
		expect.equal(RadiationServer.rodKindOf(suit), nil)
		expect.equal(RadiationServer.rodKindOf(nil), nil)
		suit:Destroy()
	end)

	-- canRadiate: items inside a contamination container (Shielded) radiate to nobody

	t.test("canRadiate is false for a shielded item", function()
		local rod = makeItem("FuelRod", true)
		expect.truthy(RadiationServer.canRadiate(rod))
		rod:SetAttribute("Shielded", true)
		expect.falsy(RadiationServer.canRadiate(rod))
		rod:Destroy()
	end)

	-- Fresh rods waiting on the rack do not radiate either.
	t.test("canRadiate is false for a fresh rod on the rack", function()
		local rod = makeItem("FuelRod", false)
		rod:SetAttribute("OnRack", true)
		expect.falsy(RadiationServer.canRadiate(rod))
		rod:Destroy()
	end)

	-- A spent rod put back on the rack keeps radiating (the rack is no way to hide it).
	t.test("canRadiate is true for a spent rod on the rack", function()
		local rod = makeItem("FuelRod", true)
		rod:SetAttribute("OnRack", true)
		expect.truthy(RadiationServer.canRadiate(rod))
		rod:SetAttribute("Shielded", true)
		expect.falsy(RadiationServer.canRadiate(rod))
		rod:Destroy()
	end)

	-- dressSuit / undressSuit: yellow body and a helmet, original colors back afterwards

	local function makeCharacter()
		local character = Instance.new("Model")
		for _, name in { "Head", "Torso", "Left Arm" } do
			local part = Instance.new("Part")
			part.Name = name
			part.Color = Color3.fromRGB(10, 20, 30)
			part.Parent = character
		end
		return character
	end

	t.test("dressSuit colors the body and adds a helmet", function()
		local character = makeCharacter()
		RadiationServer.dressSuit(character)
		expect.equal(character.Torso.Color, RadiationServer.SUIT_COLOR)
		expect.equal(character["Left Arm"].Color, RadiationServer.SUIT_COLOR)
		expect.truthy(character:FindFirstChild("HazmatHelmet"))
		character:Destroy()
	end)

	t.test("dressSuit twice adds only one helmet", function()
		local character = makeCharacter()
		RadiationServer.dressSuit(character)
		RadiationServer.dressSuit(character)
		local helmets = 0
		for _, child in character:GetChildren() do
			if child.Name == "HazmatHelmet" then
				helmets += 1
			end
		end
		expect.equal(helmets, 1)
		character:Destroy()
	end)

	t.test("undressSuit restores the colors and removes the helmet", function()
		local character = makeCharacter()
		RadiationServer.dressSuit(character)
		RadiationServer.undressSuit(character)
		expect.equal(character.Torso.Color, Color3.fromRGB(10, 20, 30))
		expect.equal(character:FindFirstChild("HazmatHelmet"), nil)
		character:Destroy()
	end)

	t.test("dressSuit and undressSuit tolerate a missing character", function()
		RadiationServer.dressSuit(nil)
		RadiationServer.undressSuit(nil)
	end)

	-- the worn suit model (ServerStorage.ItemModels.WornSuit): hood, gloves, boots, belt, backpack
	-- welded onto the matching body parts, for R6 and R15 characters

	local function fakeGear(): Model
		local gear = Instance.new("Model")
		gear.Name = "WornSuit"
		for _, name in { "Hood", "Glove", "Boot", "Belt", "Backpack" } do
			local piece = Instance.new("Model")
			piece.Name = name
			local p = Instance.new("Part")
			p.Name = name
			p.Size = Vector3.new(1, 1, 1)
			p.CFrame = CFrame.new(100, 100, 100)
			p.Parent = piece
			piece.WorldPivot = p.CFrame
			piece.Parent = gear
		end
		return gear
	end
	local function rig(names: { string }): Model
		local character = Instance.new("Model")
		for _, name in names do
			local part = Instance.new("Part")
			part.Name = name
			part.Size = Vector3.new(1, 1, 1)
			part.Parent = character
		end
		return character
	end
	local function weldedTo(helmet: Instance): { [string]: number }
		local counts = {}
		for _, d in helmet:GetDescendants() do
			if d:IsA("WeldConstraint") and d.Part0 then
				counts[d.Part0.Name] = (counts[d.Part0.Name] or 0) + 1
			end
		end
		return counts
	end

	t.test("dressSuit puts the worn suit pieces on an R6 character", function()
		local character = rig({ "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" })
		RadiationServer.dressSuit(character, fakeGear())
		local helmet = character:FindFirstChild("HazmatHelmet")
		expect.truthy(helmet ~= nil)
		local w = weldedTo(helmet)
		expect.equal(w.Head, 1)
		expect.equal(w["Left Arm"], 1)
		expect.equal(w["Right Arm"], 1)
		expect.equal(w["Left Leg"], 1)
		expect.equal(w["Right Leg"], 1)
		expect.equal(w.Torso, 2) -- belt and backpack
		for _, d in helmet:GetDescendants() do
			if d:IsA("BasePart") then
				expect.falsy(d.CanCollide)
				expect.falsy(d.Anchored)
				expect.truthy(d.Massless)
			end
		end
		character:Destroy()
	end)

	t.test("dressSuit puts the worn suit pieces on an R15 character", function()
		local character = rig({ "Head", "UpperTorso", "LowerTorso", "LeftHand", "RightHand", "LeftFoot", "RightFoot" })
		RadiationServer.dressSuit(character, fakeGear())
		local w = weldedTo(character:FindFirstChild("HazmatHelmet"))
		expect.equal(w.Head, 1)
		expect.equal(w.LeftHand, 1)
		expect.equal(w.RightHand, 1)
		expect.equal(w.LeftFoot, 1)
		expect.equal(w.RightFoot, 1)
		expect.equal(w.LowerTorso, 1)
		expect.equal(w.UpperTorso, 1)
		character:Destroy()
	end)

	t.test("undressSuit takes the worn suit pieces off", function()
		local character = rig({ "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" })
		RadiationServer.dressSuit(character, fakeGear())
		RadiationServer.undressSuit(character)
		expect.equal(character:FindFirstChild("HazmatHelmet"), nil)
		character:Destroy()
	end)

	t.test("dressSuit puts hats and hair away under the hood, undressSuit brings them back", function()
		local character = rig({ "Head", "Torso" })
		local hat = Instance.new("Accessory")
		hat.Name = "Hat"
		hat.Parent = character
		RadiationServer.dressSuit(character, fakeGear())
		expect.truthy(hat.Parent ~= character)
		RadiationServer.undressSuit(character)
		expect.equal(hat.Parent, character)
		character:Destroy()
	end)

	t.test("dressSuit with the worn suit skips body parts a character does not have", function()
		local character = rig({ "Head" })
		RadiationServer.dressSuit(character, fakeGear())
		local w = weldedTo(character:FindFirstChild("HazmatHelmet"))
		expect.equal(w.Head, 1)
		local total = 0
		for _, n in w do
			total += n
		end
		expect.equal(total, 1)
		character:Destroy()
	end)

	-- puddleEmitters: toxic puddles radiate around them

	t.test("puddleEmitters: one emitter per puddle still in the world, at its position", function()
		local a = Instance.new("Part")
		a.Position = Vector3.new(1, 2, 3)
		a.Parent = workspace
		local gone = Instance.new("Part") -- never parented: already mopped up
		local list = RadiationServer.puddleEmitters({ a, gone }, 0.2)
		expect.equal(#list, 1)
		expect.near((list[1].Position - Vector3.new(1, 2, 3)).Magnitude, 0)
		expect.equal(list[1].Rate, 0.2)
		expect.equal(list[1].Owner, nil)
		expect.equal(#RadiationServer.puddleEmitters({}, 0.2), 0)
		a:Destroy()
		gone:Destroy()
	end)
end
