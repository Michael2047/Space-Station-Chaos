-- Tests for ServerScriptService.Server.PuddleServer helpers: the puddle part and the broken mop.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local CollectionService = game:GetService("CollectionService")
	local PuddleServer = require(game:GetService("ServerScriptService").Server.PuddleServer)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local WATER = { Id = "W", Kind = "Water", Position = Vector3.new(10, 0, 20) }
	local TOXIC = { Id = "T", Kind = "Toxic", Position = Vector3.new(-5, -11, 3) }

	-- makePuddle: a flat, anchored puddle on the floor

	t.test("makePuddle lies flat on the floor at the spot, anchored, not in the way", function()
		local puddle = PuddleServer.makePuddle(WATER, Config.Puddles)
		expect.truthy(puddle.Anchored)
		expect.falsy(puddle.CanCollide)
		expect.near(puddle.Position.X, 10)
		expect.near(puddle.Position.Z, 20)
		expect.truthy(puddle.Position.Y > 0 and puddle.Position.Y < 0.2) -- just above the floor
		expect.near(puddle.CFrame.RightVector.Y, 1, 1e-4) -- the cylinder's axis points up
		expect.equal(puddle:GetAttribute("PuddleKind"), "Water")
		expect.equal(puddle:GetAttribute("PuddleId"), "W")
		puddle:Destroy()
	end)

	-- mopping is now the right mouse button with the mop selected in the inventory: no E prompt,
	-- but the client's aim ray must find the puddle
	t.test("makePuddle has no E prompt and can be aimed at", function()
		local puddle = PuddleServer.makePuddle(WATER, Config.Puddles)
		expect.equal(puddle:FindFirstChildWhichIsA("ProximityPrompt", true), nil)
		expect.truthy(puddle.CanQuery)
		puddle:Destroy()
	end)

	-- findPuddle: the puddle part the client aims at (the server only trusts its own parts)
	t.test("puddleOf finds the puddle a part belongs to, nil for anything else", function()
		local puddle = PuddleServer.makePuddle(WATER, Config.Puddles)
		expect.equal(PuddleServer.puddleOf(puddle), puddle)
		local other = Instance.new("Part")
		expect.equal(PuddleServer.puddleOf(other), nil)
		expect.equal(PuddleServer.puddleOf(nil), nil)
		expect.equal(PuddleServer.puddleOf("puddle"), nil)
		puddle:Destroy()
		other:Destroy()
	end)

	t.test("a water puddle neither glows nor radiates", function()
		local puddle = PuddleServer.makePuddle(WATER, Config.Puddles)
		expect.equal(puddle:FindFirstChild("RadiationGlow"), nil)
		expect.falsy(CollectionService:HasTag(puddle, PuddleServer.TOXIC_TAG))
		puddle:Destroy()
	end)

	t.test("a toxic puddle glows and is tagged to radiate", function()
		local puddle = PuddleServer.makePuddle(TOXIC, Config.Puddles)
		expect.truthy(puddle:FindFirstChild("RadiationGlow") ~= nil)
		expect.truthy(CollectionService:HasTag(puddle, PuddleServer.TOXIC_TAG))
		puddle:Destroy()
	end)

	-- brokenParts: what is left of a mop after its last wipe

	t.test("brokenParts: a stick and a clean cloth from a clean mop", function()
		local stick, cloth = PuddleServer.brokenParts(CFrame.new(0, 5, 0), false)
		expect.equal(stick:GetAttribute("ItemKind"), "MopStick")
		expect.equal(cloth:GetAttribute("ItemKind"), "MopCloth")
		expect.falsy(cloth:GetAttribute("Contaminated"))
		expect.truthy((stick.Position - cloth.Position).Magnitude > 0.5) -- not inside each other
		stick:Destroy()
		cloth:Destroy()
	end)

	t.test("brokenParts: the cloth of a contaminated mop is contaminated, the stick never", function()
		local stick, cloth = PuddleServer.brokenParts(CFrame.new(), true)
		expect.falsy(stick:GetAttribute("Contaminated"))
		expect.truthy(cloth:GetAttribute("Contaminated"))
		expect.truthy(cloth:FindFirstChild("RadiationGlow") ~= nil)
		stick:Destroy()
		cloth:Destroy()
	end)

	-- leaking pipes: map parts with a LeakSpot attribute (the spot id) drip while that spot's puddle lies

	t.test("findLeaks maps each spot id to its leak part, anywhere under the root", function()
		local root = Instance.new("Folder")
		local pipe = Instance.new("Model")
		pipe.Parent = root
		local a = Instance.new("Part")
		a:SetAttribute("LeakSpot", "ServersLeak")
		a.Parent = pipe
		local b = Instance.new("Part")
		b:SetAttribute("LeakSpot", "GarbageLeak")
		b.Parent = root
		local plain = Instance.new("Part")
		plain.Parent = root
		local notAPart = Instance.new("Folder")
		notAPart:SetAttribute("LeakSpot", "Bogus")
		notAPart.Parent = root
		local leaks = PuddleServer.findLeaks(root)
		expect.equal(leaks.ServersLeak, a)
		expect.equal(leaks.GarbageLeak, b)
		expect.equal(leaks.Bogus, nil)
		root:Destroy()
	end)

	t.test("findLeaks without a root finds nothing", function()
		expect.equal(next(PuddleServer.findLeaks(nil)), nil)
	end)

	t.test("setDripping turns the drips on and off without piling up emitters", function()
		local leak = Instance.new("Part")
		PuddleServer.setDripping(leak, "Water", true)
		PuddleServer.setDripping(leak, "Water", true)
		local count = 0
		for _, c in leak:GetChildren() do
			if c:IsA("ParticleEmitter") then
				count += 1
			end
		end
		expect.equal(count, 1)
		local drips = leak:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter
		expect.truthy(drips.Enabled)
		PuddleServer.setDripping(leak, "Water", false)
		expect.falsy(drips.Enabled)
		leak:Destroy()
	end)

	t.test("setDripping: water drips and toxic drips have different colours", function()
		local w, t2 = Instance.new("Part"), Instance.new("Part")
		PuddleServer.setDripping(w, "Water", true)
		PuddleServer.setDripping(t2, "Toxic", true)
		local cw = (w:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter).Color.Keypoints[1].Value
		local ct = (t2:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter).Color.Keypoints[1].Value
		expect.truthy(cw ~= ct)
		w:Destroy()
		t2:Destroy()
	end)

	t.test("setDripping on a missing leak part does nothing", function()
		PuddleServer.setDripping(nil, "Water", true) -- must not error
		expect.truthy(true)
	end)

	-- the drops stop at the floor under the leak, so they never fall through it into a room below

	local function fallOf(drips: ParticleEmitter, speed: number): number
		local life = drips.Lifetime.Max
		return speed * life + 0.5 * -drips.Acceleration.Y * life * life
	end

	t.test("setDripping with a height: the drops fall that far and no further", function()
		local leak = Instance.new("Part")
		PuddleServer.setDripping(leak, "Toxic", true, 7)
		local drips = leak:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter
		expect.near(fallOf(drips, drips.Speed.Min), 7, 1e-3) -- the slowest drop reaches the floor
		expect.truthy(fallOf(drips, drips.Speed.Max) < 7 + 1) -- the fastest one ends just under its surface
		leak:Destroy()
	end)

	t.test("setDripping with a new height updates the drops of an existing emitter", function()
		local leak = Instance.new("Part")
		PuddleServer.setDripping(leak, "Water", true, 13)
		PuddleServer.setDripping(leak, "Water", true, 7)
		local drips = leak:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter
		expect.near(fallOf(drips, drips.Speed.Min), 7, 1e-3)
		leak:Destroy()
	end)

	t.test("the real map: every leak hangs over its own puddle spot with nothing in between", function()
		local PuddleSpots = require(ReplicatedStorage.Shared.PuddleSpots)
		local leaks = PuddleServer.findLeaks(workspace.Ship)
		for _, spot in PuddleSpots.Spots do
			local leak = leaks[spot.Id]
			if leak then
				expect.near(leak.Position.X, spot.Position.X, 0.5)
				expect.near(leak.Position.Z, spot.Position.Z, 0.5)
				local params = RaycastParams.new()
				params.FilterDescendantsInstances = { leak.Parent :: Instance, workspace.Ship:FindFirstChild("Puddles") :: Instance }
				params.FilterType = Enum.RaycastFilterType.Exclude
				local hit = workspace:Raycast(leak.Position, Vector3.new(0, -60, 0), params)
				if hit == nil or math.abs(hit.Position.Y - spot.Position.Y) > 0.2 then
					error(spot.Id .. ": the first thing under the leak is " .. (hit and (hit.Instance:GetFullName() .. " at y " .. hit.Position.Y) or "nothing") .. ", not its spot's floor")
				end
			end
		end
	end)
end
