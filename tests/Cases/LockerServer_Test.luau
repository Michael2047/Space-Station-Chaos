-- Tests for ServerScriptService.Server.LockerServer: finding the lockers, their name signs,
-- distances, where items drop out and what the window shows.
return function(t)
	local LockerServer = require(game:GetService("ServerScriptService").Server.LockerServer)
	local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
	local expect = t.expect

	local function part(parent, name)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Parent = parent
		return p
	end

	-- findLockers: Locker1..LockerN in the Props folder, by number

	t.test("findLockers returns the lockers sorted by their number", function()
		local props = Instance.new("Folder")
		local l10 = part(props, "Locker10")
		local l2 = part(props, "Locker2")
		local l1 = part(props, "Locker1")
		part(props, "LockerSign")
		part(props, "Bed1")
		local found = LockerServer.findLockers(props)
		expect.equal(#found, 3)
		expect.equal(found[1], l1)
		expect.equal(found[2], l2)
		expect.equal(found[3], l10)
		props:Destroy()
	end)

	t.test("findLockers of nothing is empty", function()
		expect.equal(#LockerServer.findLockers(nil), 0)
	end)

	-- makeSign: the owner's name on the locker's door (its Front face, toward the room)

	t.test("makeSign puts a label on the front of the locker, once", function()
		local locker = part(nil, "Locker1")
		local label = LockerServer.makeSign(locker)
		expect.truthy(label:IsA("TextLabel"))
		local gui = label:FindFirstAncestorOfClass("SurfaceGui")
		expect.truthy(gui ~= nil)
		expect.equal((gui :: SurfaceGui).Face, Enum.NormalId.Front)
		expect.equal(LockerServer.makeSign(locker), label)
		locker:Destroy()
	end)

	t.test("makeSign: cream name with a dark outline, no plate, between the top vents and the handle", function()
		local locker = part(nil, "Locker1")
		locker.Size = Vector3.new(3, 8, 1.5)
		local label = LockerServer.makeSign(locker)
		expect.equal(label.BackgroundTransparency, 1)
		expect.equal(label.TextColor3, Palette.PaperCream)
		expect.equal(label.TextStrokeColor3, Palette.Outline)
		expect.equal(label.TextStrokeTransparency, 0)
		-- the locker model's top vents end 2.4 studs above its center, the handle starts 0.6 above it
		local top = 4 - (label.Position.Y.Scale - label.AnchorPoint.Y * label.Size.Y.Scale) * 8
		local bottom = top - label.Size.Y.Scale * 8
		expect.truthy(top <= 2.4)
		expect.truthy(bottom >= 0.6)
		-- the door is 2.76 of the locker's 3 studs wide: a long name keeps a margin inside it
		expect.truthy(label.Size.X.Scale * 3 <= 2.4)
		locker:Destroy()
	end)

	t.test("makeSign restyles a sign made the old way (black plate over the vents)", function()
		local locker = part(nil, "Locker1")
		local gui = Instance.new("SurfaceGui")
		gui.Name = "OwnerSign"
		gui.Parent = locker
		local old = Instance.new("TextLabel")
		old.BackgroundTransparency = 0
		old.Position = UDim2.fromScale(0.5, 0.08)
		old.Parent = gui
		local label = LockerServer.makeSign(locker)
		expect.equal(label, old)
		expect.equal(label.BackgroundTransparency, 1)
		expect.truthy(label.Position.Y.Scale > 0.2)
		locker:Destroy()
	end)

	-- drawSign: the owner's name on the door; a free locker shows nothing

	t.test("drawSign shows the owner's name and hides the sign on a free locker", function()
		local locker = part(nil, "Locker1")
		local label = LockerServer.makeSign(locker)
		LockerServer.drawSign(label, "Alice")
		expect.equal(label.Text, "Alice")
		expect.truthy(label.Visible)
		LockerServer.drawSign(label, nil)
		expect.equal(label.Text, "")
		expect.falsy(label.Visible)
		LockerServer.drawSign(label, "Bob") -- assigned again: the name comes back
		expect.equal(label.Text, "Bob")
		expect.truthy(label.Visible)
		locker:Destroy()
	end)

	-- distanceToBox: 0 inside or touching, grows outside

	t.test("distanceToBox is 0 inside and the gap outside", function()
		local box = part(nil, "Locker1")
		box.Size = Vector3.new(3, 8, 1.5)
		box.CFrame = CFrame.new(0, 4, 0)
		expect.near(LockerServer.distanceToBox(box, Vector3.new(0, 4, 0)), 0)
		expect.near(LockerServer.distanceToBox(box, Vector3.new(0, 4, -2.75)), 2, 1e-4)
		expect.near(LockerServer.distanceToBox(box, Vector3.new(1.5, 4, 0)), 0, 1e-4)
		box:Destroy()
	end)

	-- dropCFrame: items fall out in front of the locker, spread out, above the floor

	t.test("dropCFrame is in front of the locker and different for each item", function()
		local locker = part(nil, "Locker1")
		locker.Size = Vector3.new(3, 8, 1.5)
		locker.CFrame = CFrame.new(0, 5, 0) -- front (-Z) faces the room
		local a = LockerServer.dropCFrame(locker, 1).Position
		local b = LockerServer.dropCFrame(locker, 2).Position
		expect.truthy(a.Z < -0.75) -- outside the front face
		expect.truthy(a.Y < locker.Position.Y) -- low, near the floor
		expect.truthy(a.Y > locker.Position.Y - locker.Size.Y / 2) -- but above it
		expect.truthy((a - b).Magnitude > 0.3)
		locker:Destroy()
	end)

	-- handsCFrame: where an item taken out appears. Never in front of the player: they face the
	-- locker, so that spot is inside it and physics would throw the item away. Inside the
	-- character instead (held items do not collide with players); the client floats it from there.

	t.test("handsCFrame is straight above the player's root, at chest height", function()
		local root = CFrame.new(10, 4, 20) * CFrame.Angles(0, math.rad(90), 0)
		local at = LockerServer.handsCFrame(root).Position
		expect.near(at.X, 10, 1e-4)
		expect.near(at.Z, 20, 1e-4)
		expect.truthy(at.Y > 4 and at.Y < 6.5)
	end)

	-- slotLabels: what the window shows, "" for an empty slot (remotes drop nil holes)

	t.test("slotLabels lists every slot with a label or an empty string", function()
		local labels = LockerServer.slotLabels({ [2] = "x", [4] = "y" }, 4, function(item)
			return string.upper(item)
		end)
		expect.deepEqual(labels, { "", "X", "", "Y" })
	end)
end
