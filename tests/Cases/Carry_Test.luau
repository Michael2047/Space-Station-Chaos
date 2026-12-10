-- Tests for ReplicatedStorage.Shared.Carry: grabbing, holding and dropping physical items,
-- fuel slots, containers and the hazmat locker.
return function(t)
	local Carry = require(game:GetService("ReplicatedStorage").Shared.Carry)
	local expect = t.expect

	local CFG = {
		GrabRange = 10,
		HoldDistance = 5,
		HoldMaxDistance = 12,
		InsertRange = 3,
		WallPadding = 1,
		GhostDistance = 4,
		ContainerDropMargin = 2,
		LockerCapacity = 10,
		CleanSuitBelow = 1,
		CrosshairSize = 6,
		CrosshairHoverSize = 12,
		TapSeconds = 0.25,
	}

	-- tapOrHold: an item that opens (the delivery box) opens on a short click, a longer press grabs it

	t.test("tapOrHold: a short press is a tap, a longer one a hold", function()
		expect.equal(Carry.tapOrHold(0.1, CFG), "Tap")
		expect.equal(Carry.tapOrHold(0.24, CFG), "Tap")
		expect.equal(Carry.tapOrHold(0.25, CFG), "Hold") -- the limit itself already grabs
		expect.equal(Carry.tapOrHold(2, CFG), "Hold")
	end)

	t.test("tapOrHold treats broken times as a tap", function()
		expect.equal(Carry.tapOrHold(-1, CFG), "Tap")
		expect.equal(Carry.tapOrHold(0 / 0, CFG), "Tap")
	end)

	t.test("opensOnTap only for items that open", function()
		local kinds = { DeliveryBox = { Opens = true }, FuelRod = {} }
		expect.truthy(Carry.opensOnTap("DeliveryBox", kinds))
		expect.falsy(Carry.opensOnTap("FuelRod", kinds))
		expect.falsy(Carry.opensOnTap(nil, kinds))
	end)

	-- crosshairSize: the dot in the middle of the screen grows over an item you can grab

	t.test("crosshairSize grows over a grabbable item", function()
		expect.equal(Carry.crosshairSize(false, false, CFG), 6)
		expect.equal(Carry.crosshairSize(true, false, CFG), 12)
	end)

	-- While holding something the dot stays small (the hands are full).
	t.test("crosshairSize stays small while holding an item", function()
		expect.equal(Carry.crosshairSize(true, true, CFG), 6)
		expect.equal(Carry.crosshairSize(false, true, CFG), 6)
	end)

	-- canGrab: a free item within reach, one item per player

	t.test("canGrab a free item in reach with empty hands", function()
		expect.equal(Carry.canGrab(nil, false, 4, CFG), "Ok")
		expect.equal(Carry.canGrab(nil, false, 10, CFG), "Ok") -- the range itself counts
	end)

	t.test("canGrab refuses an item someone else holds", function()
		expect.equal(Carry.canGrab(12345, false, 4, CFG), "Taken")
	end)

	t.test("canGrab refuses a second item", function()
		expect.equal(Carry.canGrab(nil, true, 4, CFG), "HandsFull")
	end)

	t.test("canGrab refuses an item too far away or without a character", function()
		expect.equal(Carry.canGrab(nil, false, 10.1, CFG), "TooFar")
		expect.equal(Carry.canGrab(nil, false, nil, CFG), "TooFar")
		expect.equal(Carry.canGrab(nil, false, 0 / 0, CFG), "TooFar")
	end)

	-- holdTarget: where a held item floats, in front of the player along the camera's look

	t.test("holdTarget is HoldDistance in front along the look direction", function()
		local target = Carry.holdTarget(Vector3.new(0, 5, 0), Vector3.new(0, 0, -2), CFG)
		expect.near((target - Vector3.new(0, 5, -5)).Magnitude, 0)
	end)

	t.test("holdTarget without a look direction stays at the origin", function()
		local target = Carry.holdTarget(Vector3.new(1, 2, 3), Vector3.zero, CFG)
		expect.near((target - Vector3.new(1, 2, 3)).Magnitude, 0)
	end)

	-- clampToHit: the held item never floats behind a wall (nor gets pushed through one)

	t.test("clampToHit keeps the target when nothing is in the way", function()
		local target = Carry.clampToHit(Vector3.zero, Vector3.new(0, 0, -5), nil, CFG)
		expect.near((target - Vector3.new(0, 0, -5)).Magnitude, 0)
	end)

	t.test("clampToHit stops in front of a wall", function()
		local target = Carry.clampToHit(Vector3.zero, Vector3.new(0, 0, -5), Vector3.new(0, 0, -3), CFG)
		expect.near((target - Vector3.new(0, 0, -2)).Magnitude, 0) -- WallPadding 1 in front of the wall
	end)

	t.test("clampToHit never goes behind the origin", function()
		local target = Carry.clampToHit(Vector3.zero, Vector3.new(0, 0, -5), Vector3.new(0, 0, -0.5), CFG)
		expect.near((target - Vector3.zero).Magnitude, 0)
	end)

	-- shouldGhost: a held item stuck on a corner, far from where it should be, slips through

	t.test("shouldGhost only when far from the target", function()
		expect.falsy(Carry.shouldGhost(3.9, CFG))
		expect.truthy(Carry.shouldGhost(4.1, CFG))
		expect.falsy(Carry.shouldGhost(nil, CFG))
	end)

	-- isHoldValid: the server drops an item that got too far from its holder (the client moves it)

	t.test("isHoldValid while the item stays near the holder", function()
		expect.truthy(Carry.isHoldValid(Vector3.new(0, 0, 11), Vector3.zero, CFG))
		expect.truthy(Carry.isHoldValid(Vector3.new(0, 0, 12), Vector3.zero, CFG))
		expect.falsy(Carry.isHoldValid(Vector3.new(0, 0, 13), Vector3.zero, CFG))
	end)

	t.test("isHoldValid is false without a holder position", function()
		expect.falsy(Carry.isHoldValid(Vector3.zero, nil, CFG))
	end)

	-- nearestFreeSlot: a fresh rod close to an empty fuel slot goes in by itself

	local SLOTS = {
		{ Position = Vector3.new(0, 0, 0), Free = false },
		{ Position = Vector3.new(4, 0, 0), Free = true },
		{ Position = Vector3.new(6, 0, 0), Free = true },
	}

	t.test("nearestFreeSlot picks the closest free slot in range", function()
		expect.equal(Carry.nearestFreeSlot(Vector3.new(5.5, 0, 0), SLOTS, CFG), 3)
		expect.equal(Carry.nearestFreeSlot(Vector3.new(4.5, 0, 0), SLOTS, CFG), 2)
	end)

	t.test("nearestFreeSlot ignores taken slots", function()
		expect.equal(Carry.nearestFreeSlot(Vector3.new(1.5, 0, 0), SLOTS, CFG), 2) -- slot 1 (closer) is taken, 2 is 2.5 away
		expect.equal(Carry.nearestFreeSlot(Vector3.new(-0.5, 0, 0), SLOTS, CFG), nil) -- 4.5 away, out of range
	end)

	t.test("nearestFreeSlot is nil when everything is full or far", function()
		expect.equal(Carry.nearestFreeSlot(Vector3.new(50, 0, 0), SLOTS, CFG), nil)
		expect.equal(Carry.nearestFreeSlot(Vector3.zero, {}, CFG), nil)
	end)

	-- containers

	t.test("containerAccepts while there is room, never another container", function()
		expect.truthy(Carry.containerAccepts(0, 6, false))
		expect.truthy(Carry.containerAccepts(5, 6, false))
		expect.falsy(Carry.containerAccepts(6, 6, false))
		expect.falsy(Carry.containerAccepts(0, 6, true))
	end)

	-- An item released over the open top (or inside) of a container drops into it.
	t.test("isOverOpening inside the footprint, from the floor up to a margin above the top", function()
		local cf, size = CFrame.new(0, 2, 0), Vector3.new(4, 4, 4) -- top at y = 4
		expect.truthy(Carry.isOverOpening(cf, size, Vector3.new(1, 3, -1), CFG))
		expect.truthy(Carry.isOverOpening(cf, size, Vector3.new(0, 5.5, 0), CFG))
		expect.falsy(Carry.isOverOpening(cf, size, Vector3.new(0, 6.5, 0), CFG)) -- too high
		expect.falsy(Carry.isOverOpening(cf, size, Vector3.new(2.5, 3, 0), CFG)) -- beside it
		expect.falsy(Carry.isOverOpening(cf, size, Vector3.new(0, -0.5, 0), CFG)) -- below it
	end)

	t.test("containerSlotOffset gives different places inside the box", function()
		local size = Vector3.new(4, 3, 4)
		local seen = {}
		for i = 1, 6 do
			local offset = Carry.containerSlotOffset(i, size)
			expect.truthy(math.abs(offset.X) < size.X / 2 and math.abs(offset.Z) < size.Z / 2)
			expect.truthy(math.abs(offset.Y) < size.Y / 2)
			local key = string.format("%.2f,%.2f,%.2f", offset.X, offset.Y, offset.Z)
			expect.equal(seen[key], nil)
			seen[key] = true
		end
	end)

	-- hazmat locker

	t.test("lockerAccepts a clean suit when there is room", function()
		expect.equal(Carry.lockerAccepts(6, 0, CFG), "Ok")
		expect.equal(Carry.lockerAccepts(9, 0.9, CFG), "Ok") -- shown as 0 %: still clean
	end)

	t.test("lockerAccepts refuses a dirty suit", function()
		expect.equal(Carry.lockerAccepts(6, 1, CFG), "Dirty")
		expect.equal(Carry.lockerAccepts(6, 0 / 0, CFG), "Dirty")
	end)

	t.test("lockerAccepts refuses when the locker is full", function()
		expect.equal(Carry.lockerAccepts(10, 0, CFG), "Full")
	end)

	-- the locker's E prompt shows how many suits it holds (there is no sign on the locker)
	t.test("lockerPromptText shows stored and capacity", function()
		expect.equal(Carry.lockerPromptText(6, 10), "Hazmat suits 6/10")
		expect.equal(Carry.lockerPromptText(0, 10), "Hazmat suits 0/10")
		expect.equal(Carry.lockerPromptText(10, 10), "Hazmat suits 10/10")
	end)

	t.test("lockerPromptText shows ? for a count that is not a number", function()
		expect.equal(Carry.lockerPromptText(nil, 10), "Hazmat suits ?/10")
		expect.equal(Carry.lockerPromptText("6", 10), "Hazmat suits ?/10")
		expect.equal(Carry.lockerPromptText(0 / 0, 10), "Hazmat suits ?/10")
	end)

	-- speedLimit: the slowest of Tired and carrying something heavy, nil = no limit

	t.test("speedLimit picks the slowest limit", function()
		expect.equal(Carry.speedLimit(12, nil), 12)
		expect.equal(Carry.speedLimit(nil, 11), 11)
		expect.equal(Carry.speedLimit(12, 10), 10)
		expect.equal(Carry.speedLimit(nil, nil), nil)
	end)

	-- highlightTarget: what the hover outline goes round (the visible part of an item)

	t.test("highlightTarget: a plain part item outlines itself", function()
		local part = Instance.new("Part")
		expect.equal(Carry.highlightTarget(part), part)
		part:Destroy()
	end)

	t.test("highlightTarget: a model item outlines the whole model", function()
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Parent = model
		model.PrimaryPart = root
		expect.equal(Carry.highlightTarget(root), model)
		model:Destroy()
	end)

	t.test("highlightTarget: an item with a Look model (invisible root) outlines the Look", function()
		local root = Instance.new("Part")
		local look = Instance.new("Model")
		look.Name = "Look"
		look.Parent = root
		expect.equal(Carry.highlightTarget(root), look)
		root:Destroy()
	end)

	t.test("highlightTarget: nil stays nil", function()
		expect.equal(Carry.highlightTarget(nil), nil)
	end)

	-- dead bodies: carried like an item, but they dangle, show no name and never get stored

	local KINDS = {
		Body = { Label = "Body", Dangles = true, NoLabel = true, NoStore = true },
		FuelRod = { Label = "Fuel rod" },
	}

	t.test("dangles: only kinds marked Dangles hang loose (no turning with the player)", function()
		expect.truthy(Carry.dangles("Body", KINDS))
		expect.falsy(Carry.dangles("FuelRod", KINDS))
		expect.falsy(Carry.dangles("Banana", KINDS))
		expect.falsy(Carry.dangles(nil, KINDS))
		expect.falsy(Carry.dangles(5, KINDS))
	end)

	t.test("showsLabel: no floating name for NoLabel kinds", function()
		expect.falsy(Carry.showsLabel("Body", KINDS))
		expect.truthy(Carry.showsLabel("FuelRod", KINDS))
		expect.truthy(Carry.showsLabel(nil, KINDS))
	end)

	t.test("canStore: bodies never go into containers, lockers or the inventory", function()
		expect.falsy(Carry.canStore("Body", KINDS))
		expect.truthy(Carry.canStore("FuelRod", KINDS))
		expect.falsy(Carry.canStore("Banana", KINDS)) -- unknown kind: safest is no
		expect.falsy(Carry.canStore(nil, KINDS))
	end)

	-- setGhost: a stuck held item passes through walls; letting go puts each part back as it was
	-- (a body's root part was never solid and must not become solid)

	local function ghostParts()
		local solid = Instance.new("Part")
		solid.CanCollide = true
		local loose = Instance.new("Part")
		loose.CanCollide = false
		local inside = Instance.new("Part")
		inside.CanCollide = false
		inside:SetAttribute("InContainer", true)
		return { solid, loose, inside }, solid, loose, inside
	end

	t.test("setGhost on makes every part pass through, off restores each one", function()
		local parts, solid, loose, inside = ghostParts()
		local saved = {}
		Carry.setGhost(parts, true, saved)
		expect.falsy(solid.CanCollide)
		expect.falsy(loose.CanCollide)
		Carry.setGhost(parts, false, saved)
		expect.truthy(solid.CanCollide)
		expect.falsy(loose.CanCollide) -- was not solid before: stays that way
		expect.falsy(inside.CanCollide)
		expect.equal(next(saved), nil)
	end)

	t.test("setGhost on twice still restores the original", function()
		local parts, solid = ghostParts()
		local saved = {}
		Carry.setGhost(parts, true, saved)
		Carry.setGhost(parts, true, saved)
		Carry.setGhost(parts, false, saved)
		expect.truthy(solid.CanCollide)
	end)

	t.test("setGhost off without on changes nothing", function()
		local parts, solid, loose = ghostParts()
		Carry.setGhost(parts, false, {})
		expect.truthy(solid.CanCollide)
		expect.falsy(loose.CanCollide)
	end)

	t.test("setGhost leaves items inside a container alone", function()
		local parts, _, _, inside = ghostParts()
		inside.CanCollide = true
		local saved = {}
		Carry.setGhost(parts, true, saved)
		expect.truthy(inside.CanCollide)
	end)
end
