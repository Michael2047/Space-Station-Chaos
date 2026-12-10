-- Tests for ServerScriptService.Server.ToiletServer helpers: finding the toilet room fixtures,
-- the seats on the toilets, the sounds, the water from the sink tap, the poop and the pee stream.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ToiletServer = require(game:GetService("ServerScriptService").Server.ToiletServer)
	local Toilet = require(game:GetService("ReplicatedStorage").Shared.Toilet)
	local expect = t.expect
	local cfg = Config.Toilet

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = Vector3.new(2, 2, 2)
		p.Anchored = true
		p.Parent = parent
		return p
	end

	-- findFixtures

	t.test("findFixtures pairs each toilet with its tank by number", function()
		local props = Instance.new("Folder")
		local bowl1, tank1 = part("Toilet1", props), part("ToiletTank1", props)
		local bowl2 = part("Toilet2", props)
		local found = ToiletServer.findFixtures(props)
		expect.equal(#found.Toilets, 2)
		table.sort(found.Toilets, function(a, b)
			return a.Bowl.Name < b.Bowl.Name
		end)
		expect.equal(found.Toilets[1].Bowl, bowl1)
		expect.equal(found.Toilets[1].Tank, tank1)
		expect.equal(found.Toilets[2].Bowl, bowl2)
		expect.equal(found.Toilets[2].Tank, nil)
		props:Destroy()
	end)

	t.test("findFixtures finds urinals, stall doors, the sink and its tap", function()
		local props = Instance.new("Folder")
		local urinal = part("Urinal", props)
		local door1, door2 = part("StallDoor1", props), part("StallDoor2", props)
		local sink, faucet = part("Sink", props), part("Faucet", props)
		part("StallWall", props)
		part("Mirror", props)
		local found = ToiletServer.findFixtures(props)
		expect.equal(#found.Urinals, 1)
		expect.equal(found.Urinals[1], urinal)
		expect.equal(#found.Doors, 2)
		expect.truthy(table.find(found.Doors, door1) ~= nil and table.find(found.Doors, door2) ~= nil)
		expect.equal(found.Sink, sink)
		expect.equal(found.Faucet, faucet)
		expect.equal(#found.Toilets, 0)
		props:Destroy()
	end)

	-- A fixture built as a model counts by its PrimaryPart (a urinal may be several parts).
	t.test("findFixtures uses the PrimaryPart of a model", function()
		local props = Instance.new("Folder")
		local model = Instance.new("Model")
		model.Name = "Urinal"
		local body = part("Body", model)
		model.PrimaryPart = body
		model.Parent = props
		expect.equal(ToiletServer.findFixtures(props).Urinals[1], body)
		props:Destroy()
	end)

	t.test("findFixtures of nothing is empty", function()
		local found = ToiletServer.findFixtures(nil)
		expect.equal(#found.Toilets, 0)
		expect.equal(#found.Urinals, 0)
		expect.equal(#found.Doors, 0)
		expect.equal(found.Sink, nil)
	end)

	-- seats

	t.test("makeSeat puts an invisible seat with a Sit prompt on the bowl", function()
		local bowl = part("Toilet1")
		bowl.Position = Vector3.new(0, 1, 0)
		local tank = part("ToiletTank1")
		tank.Position = Vector3.new(0, 2, -2)
		local seat = ToiletServer.makeSeat(bowl, tank, cfg)
		expect.truthy(seat:IsA("Seat"))
		expect.equal(seat.Transparency, 1)
		expect.falsy(seat.CanCollide)
		expect.falsy(seat.CanTouch) -- walking into the toilet does not sit you down
		expect.truthy(seat.Anchored)
		expect.truthy(seat.CFrame.LookVector.Z > 0.99)
		local prompt = seat:FindFirstChild("SitPrompt", true) :: ProximityPrompt
		expect.truthy(prompt ~= nil)
		-- the prompt hangs above the toilet, not down on the seat
		local spot = prompt.Parent
		expect.truthy(spot ~= nil and spot:IsA("Attachment") and spot.Parent == seat)
		expect.truthy((spot :: Attachment).WorldPosition.Y > seat.Position.Y + 1.5)
		expect.equal(prompt.ActionText, "Sit")
		expect.equal(prompt.MaxActivationDistance, cfg.SitRange)
		expect.equal(ToiletServer.makeSeat(bowl, tank, cfg), seat) -- calling again reuses it
		bowl:Destroy()
		tank:Destroy()
	end)

	-- doors

	-- The handle is a part inside the door: it has to swing with the door, not stay in the air.
	t.test("moveDoor moves the parts inside the door along with it", function()
		local door = part("StallDoor1")
		door.CFrame = CFrame.new(0, 5, 0)
		local handle = part("Handle", door)
		handle.CFrame = door.CFrame * CFrame.new(1, 0, -0.2)
		local offset = door.CFrame:ToObjectSpace(handle.CFrame)
		local target = CFrame.new(3, 5, 2) * CFrame.Angles(0, math.rad(100), 0)
		ToiletServer.moveDoor(door, target)
		expect.near((door.Position - target.Position).Magnitude, 0, 1e-4)
		local expected = target * offset
		expect.near((handle.Position - expected.Position).Magnitude, 0, 1e-4)
		expect.near(handle.CFrame.LookVector:Dot(expected.LookVector), 1, 1e-4)
		door:Destroy()
	end)

	-- sounds and water

	t.test("makeSound adds the sound once to the part", function()
		local p = part("ToiletTank1")
		local sound = ToiletServer.makeSound(p, "FlushSound", cfg.FlushSoundId)
		expect.truthy(sound:IsA("Sound"))
		expect.equal(sound.SoundId, cfg.FlushSoundId)
		expect.equal(sound.Parent, p)
		expect.equal(ToiletServer.makeSound(p, "FlushSound", cfg.FlushSoundId), sound)
		p:Destroy()
	end)

	t.test("makeTapWater is a short stream from under the tap, off at first", function()
		local faucet = part("Faucet")
		local emitters = ToiletServer.makeTapWater(faucet)
		expect.truthy(#emitters >= 1)
		for _, e in emitters do
			expect.falsy(e.Enabled)
			expect.truthy(e.Lifetime.Max < 0.2) -- only down to the basin, not through it
		end
		expect.equal(#ToiletServer.makeTapWater(faucet), #emitters)
		faucet:Destroy()
	end)

	-- poop

	t.test("makePoop is a brown item brick that falls (not anchored)", function()
		local at = CFrame.new(1, 2, 3)
		local poop = ToiletServer.makePoop(at, cfg)
		expect.equal(poop:GetAttribute("ItemKind"), "Poop")
		expect.truthy(Config.Items.Kinds[poop:GetAttribute("ItemKind")] ~= nil)
		expect.falsy(poop.Anchored) -- drops into the bowl's water
		expect.near((poop.Size - cfg.Poop.Size).Magnitude, 0, 1e-4)
		expect.near((poop.Position - at.Position).Magnitude, 0, 1e-4)
		expect.truthy(poop.Color.R > poop.Color.G and poop.Color.G > poop.Color.B) -- brown
		poop:Destroy()
	end)

	-- the hollow bowl: the solid bowl part stops colliding, invisible boxes round a hole take over

	local function bowlPart(at: Vector3): Part
		local bowl = part("Toilet1")
		bowl.Size = Vector3.new(2, 1.8, 2.5)
		bowl.Position = at
		bowl.Transparency = 1
		return bowl
	end

	t.test("makeBowlColliders: invisible boxes in place of the solid bowl, made once", function()
		local bowl = bowlPart(Vector3.new(0, 0.9, 0))
		local colliders = ToiletServer.makeBowlColliders(bowl, cfg)
		expect.equal(#colliders, 5)
		expect.falsy(bowl.CanCollide)
		-- the poop lies inside the bowl part's box now: the grab ray must look through the bowl part
		expect.falsy(bowl.CanQuery)
		local shapes = Toilet.bowlColliders(bowl.Size, cfg)
		for i, c in colliders do
			expect.truthy(c:IsDescendantOf(bowl))
			expect.truthy(c.Anchored and c.CanCollide)
			expect.equal(c.Transparency, 1)
			expect.falsy(c.CanQuery) -- grabbing the poop looks through them
			expect.falsy(c.CanTouch)
			expect.near((c.Size - shapes[i].Size).Magnitude, 0, 1e-4)
			expect.near((c.Position - (bowl.CFrame * shapes[i].Offset).Position).Magnitude, 0, 1e-4)
		end
		local again = ToiletServer.makeBowlColliders(bowl, cfg)
		expect.equal(#again, 5)
		expect.equal(#bowl:GetChildren(), 5) -- no second set
		bowl:Destroy()
	end)

	-- with physics: dropped where the server drops it, a poop falls in and lies half in the water
	t.test("a poop dropped into the bowl comes to rest half under the water", function()
		local bowl = bowlPart(Vector3.new(0, 300.9, 400))
		bowl.Parent = workspace
		ToiletServer.makeBowlColliders(bowl, cfg)
		local poop = ToiletServer.makePoop(Toilet.poopDropCFrame(bowl.CFrame, bowl.Size, {}, cfg), cfg)
		poop.Parent = workspace
		task.wait(1.5)
		local water = bowl.Position.Y + Toilet.waterHeight(bowl.Size, cfg)
		local h = cfg.Poop.Size.Y
		local bottom, top = poop.Position.Y - h / 2, poop.Position.Y + h / 2
		local ok = bottom < water - 0.05 and top > water + 0.05 and Toilet.isInBowl(poop.Position, bowl.CFrame, bowl.Size)
		poop:Destroy()
		bowl:Destroy()
		expect.truthy(ok)
	end)

	-- what the grab ray (CarryController) sees when a player looks down into the bowl
	t.test("a ray from above into the bowl hits the poop lying in the water", function()
		local bowl = bowlPart(Vector3.new(0, 300.9, 420))
		bowl.Parent = workspace
		ToiletServer.makeBowlColliders(bowl, cfg)
		local at = Toilet.poopDropCFrame(bowl.CFrame, bowl.Size, {}, cfg) * CFrame.new(0, -cfg.Bowl.DropGap, 0)
		local poop = ToiletServer.makePoop(at, cfg)
		poop.Anchored = true -- where it comes to rest
		poop.Parent = workspace
		local eye = bowl.Position + Vector3.new(0, 4, 2.5)
		local hit = workspace:Raycast(eye, (poop.Position - eye).Unit * 10)
		local got = hit and hit.Instance
		poop:Destroy()
		bowl:Destroy()
		expect.equal(got, poop)
	end)

	-- Everyone near the toilet would see a normal prompt: this one starts off and only the
	-- player sitting there turns it on, on their own screen (ToiletController).
	t.test("makePoopPrompt adds a Poop prompt to the seat, off at first, once", function()
		local seat = Instance.new("Seat")
		local prompt = ToiletServer.makePoopPrompt(seat, cfg)
		expect.equal(prompt.Name, "PoopPrompt")
		expect.equal(prompt.ActionText, "Poop")
		expect.falsy(prompt.Enabled)
		expect.truthy(prompt:IsDescendantOf(seat))
		expect.equal(ToiletServer.makePoopPrompt(seat, cfg), prompt)
		seat:Destroy()
	end)

	-- In first person a seated player looks ahead: a prompt on the seat itself is under the screen
	-- and Roblox does not show it. It hangs in front of them instead, a little below eye level.
	t.test("the Poop prompt hangs in front of the seated player, where they look", function()
		local seat = Instance.new("Seat")
		seat.CFrame = CFrame.new(0, 3, 0) -- looks -Z
		local prompt = ToiletServer.makePoopPrompt(seat, cfg)
		local spot = prompt.Parent
		expect.truthy(spot ~= nil and spot:IsA("Attachment"))
		expect.equal(spot.Parent, seat)
		local p = (spot :: Attachment).Position
		expect.truthy(p.Z < -1) -- in front
		expect.truthy(p.Y > 0.5 and p.Y < 3) -- above the seat, below the eyes
		expect.truthy(prompt.MaxActivationDistance > p.Magnitude + 1.5) -- reachable from the head
		seat:Destroy()
	end)

	t.test("poopsInBowl finds loose poop in this bowl only, not held, not other items", function()
		local bowl = part("Toilet1")
		bowl.Size = Vector3.new(2, 1.8, 2.5)
		bowl.CFrame = CFrame.new(0, 0.9, 0)
		local inBowl = ToiletServer.makePoop(CFrame.new(0, 1.8, 0), cfg)
		local held = ToiletServer.makePoop(CFrame.new(0.3, 1.9, 0), cfg)
		local onFloor = ToiletServer.makePoop(CFrame.new(5, 0.2, 0), cfg)
		local peel = part("BananaPeel")
		peel.Position = Vector3.new(0, 1.8, 0.5)
		peel:SetAttribute("ItemKind", "BananaPeel")
		local found = ToiletServer.poopsInBowl({ inBowl, held, onFloor, peel }, bowl, function(item)
			return item == held
		end, cfg)
		expect.equal(#found, 1)
		expect.equal(found[1], inBowl)
		for _, p in { bowl, inBowl, held, onFloor, peel } do
			p:Destroy()
		end
	end)

	-- pee

	-- In first person the camera hides everything inside your own character, so the stream lives
	-- on its own invisible part outside the character, welded to the root part (moves with you).
	t.test("startStream puts a curved yellow beam on a part welded to the root, outside the character", function()
		local character = Instance.new("Model")
		local root = part("HumanoidRootPart", character)
		root.Anchored = false
		character.Parent = workspace
		local stream = ToiletServer.startStream(root, cfg)
		expect.truthy(stream:IsA("BasePart"))
		expect.falsy(stream:IsDescendantOf(character))
		expect.equal(stream.Transparency, 1)
		expect.falsy(stream.CanCollide)
		expect.falsy(stream.CanQuery)
		expect.falsy(stream.CanTouch)
		expect.truthy(stream.Massless)
		local weld = stream:FindFirstChildOfClass("WeldConstraint")
		expect.truthy(weld ~= nil)
		expect.truthy((weld.Part0 == root and weld.Part1 == stream) or (weld.Part0 == stream and weld.Part1 == root))
		local beam = stream:FindFirstChildOfClass("Beam")
		expect.truthy(beam ~= nil)
		expect.equal(beam.Attachment0.Parent, stream)
		expect.equal(beam.Attachment1.Parent, stream)
		expect.truthy(beam.CurveSize0 > 0)
		expect.equal(beam.Enabled, cfg.Pee.ShowStream) -- drawn only when switched on in the config
		local color = beam.Color.Keypoints[1].Value
		expect.truthy(color.R > 0.8 and color.G > 0.7 and color.B < 0.5) -- yellow
		expect.truthy(stream:FindFirstChildOfClass("Sound") ~= nil)
		ToiletServer.stopStream(root)
		expect.equal(stream.Parent, nil)
		character:Destroy()
	end)

	-- Peeing again while the stream runs starts it over; the old stream's timer must not stop the
	-- new one.
	t.test("startStream again replaces the stream; stopping the old one leaves the new one", function()
		local root = part("HumanoidRootPart")
		root.Parent = workspace
		local first = ToiletServer.startStream(root, cfg)
		local second = ToiletServer.startStream(root, cfg)
		expect.equal(first.Parent, nil)
		expect.truthy(second.Parent ~= nil)
		ToiletServer.stopStream(root, first) -- the first stream's timer
		expect.truthy(second.Parent ~= nil)
		ToiletServer.stopStream(root, second)
		expect.equal(second.Parent, nil)
		ToiletServer.stopStream(root) -- stopping twice is fine
		root:Destroy()
	end)

	t.test("at a urinal the stream lands on it and leaves nothing behind", function()
		local root = part("HumanoidRootPart")
		root.CFrame = CFrame.lookAt(Vector3.new(93.6, 4, 41), Vector3.new(96, 4, 41))
		root.Parent = workspace
		local urinal = part("Body")
		urinal.Size = Vector3.new(1.2, 2.2, 1.6)
		urinal.CFrame = CFrame.new(95.9, 3.5, 41)
		local stream = ToiletServer.startStream(root, cfg, urinal)
		local beam = stream:FindFirstChildOfClass("Beam") :: Beam
		expect.equal(beam.Attachment0.Parent, stream) -- starts at the body
		expect.equal(beam.Attachment1.Parent, urinal) -- lands on the urinal
		expect.near(beam.Attachment1.WorldPosition.X, 95.9 - 0.6, 1e-3)
		ToiletServer.stopStream(root)
		local left = 0
		for _, child in urinal:GetChildren() do
			if child:IsA("Attachment") then
				left += 1
			end
		end
		expect.equal(left, 0)
		root:Destroy()
		urinal:Destroy()
	end)

	t.test("the stream goes away when the player's root part does", function()
		local root = part("HumanoidRootPart")
		root.Parent = workspace
		local stream = ToiletServer.startStream(root, cfg)
		root:Destroy()
		task.wait()
		expect.equal(stream.Parent, nil)
	end)

	-- urinal: Flush high up, Pee lower down, so the two prompts do not cover each other

	-- F eats the selected food (inventory), so peeing moved to R
	t.test("makePeePrompt is on R, never F", function()
		local spot = Instance.new("Attachment")
		local prompt = ToiletServer.makePeePrompt(spot, cfg)
		expect.equal(prompt.Name, "PeePrompt")
		expect.equal(prompt.ActionText, "Pee")
		expect.equal(prompt.KeyboardKeyCode, Enum.KeyCode.R)
		expect.equal(prompt.Parent, spot)
		spot:Destroy()
	end)

	t.test("urinalSpots puts the Flush spot well above the Pee spot", function()
		local body = part("Body")
		body.Size = Vector3.new(1.2, 2.2, 1.6)
		body.CFrame = CFrame.new(0, 3.5, 0)
		local flush, pee = ToiletServer.urinalSpots(body)
		expect.equal(flush.Parent, body)
		expect.equal(pee.Parent, body)
		expect.truthy(flush.WorldPosition.Y >= pee.WorldPosition.Y + 1.5)
		expect.truthy(flush.WorldPosition.Y > body.Position.Y + body.Size.Y / 2) -- above the urinal
		local again = ToiletServer.urinalSpots(body)
		expect.equal(again, flush) -- once
		body:Destroy()
	end)

	-- toilets: a button on top of the tank flushes (no prompt that covers the poop)

	t.test("makeFlushButton puts a clickable button on top of the tank, once", function()
		local tank = part("ToiletTank1")
		tank.Size = Vector3.new(2, 3.5, 1)
		tank.CFrame = CFrame.new(81, 2.75, 27)
		local button = ToiletServer.makeFlushButton(tank, cfg)
		local top = 2.75 + 3.5 / 2
		expect.near(button.Position.X, 81, 1e-3)
		expect.near(button.Position.Z, 27, 1e-3)
		-- sits on the top, sunk a little: no face exactly on the tank's top face (flicker)
		local cf, size = button.CFrame, button.Size
		local halfY = (math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z) / 2
		expect.truthy(button.Position.Y - halfY < top - 0.01)
		expect.truthy(button.Position.Y + halfY > top + 0.05)
		expect.truthy(halfY * 2 < 0.5) -- a flat button, standing up (not a wheel on its side)
		expect.truthy(button.Anchored)
		local click = button:FindFirstChildOfClass("ClickDetector")
		expect.truthy(click ~= nil)
		expect.equal(click.MaxActivationDistance, cfg.UseRange)
		expect.equal(ToiletServer.makeFlushButton(tank, cfg), button)
		tank:Destroy()
	end)

	-- The stream can be switched on again in the config (Pee.ShowStream) without other changes.
	t.test("startStream draws the beam when ShowStream is on, hides it when off", function()
		local root = part("HumanoidRootPart")
		root.Parent = workspace
		local on = table.clone(cfg) :: any
		on.Pee = table.clone(cfg.Pee)
		on.Pee.ShowStream = true
		local stream = ToiletServer.startStream(root, on)
		expect.truthy((stream:FindFirstChildOfClass("Beam") :: Beam).Enabled)
		local off = table.clone(cfg) :: any
		off.Pee = table.clone(cfg.Pee)
		off.Pee.ShowStream = false
		stream = ToiletServer.startStream(root, off)
		expect.falsy((stream:FindFirstChildOfClass("Beam") :: Beam).Enabled)
		expect.truthy(stream:FindFirstChildOfClass("Sound") ~= nil) -- the sound still plays
		ToiletServer.stopStream(root)
		root:Destroy()
	end)

	t.test("the toilet seat does not rest you", function()
		local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
		local bowl = part("Toilet1")
		local tank = part("ToiletTank1")
		tank.Position = Vector3.new(0, 2, -2)
		expect.falsy(Exhaustion.restsOn(ToiletServer.makeSeat(bowl, tank, cfg)))
		bowl:Destroy()
		tank:Destroy()
	end)
end
