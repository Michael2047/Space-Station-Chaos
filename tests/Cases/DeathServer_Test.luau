-- Tests for ServerScriptService.Server.DeathServer helpers: the body's defibrillator prompt and
-- where a revived player wakes up.
return function(t)
	local DeathServer = require(game:GetService("ServerScriptService").Server.DeathServer)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	t.test("makeBodyPrompt: a hold-E prompt with the dead player's name", function()
		local root = Instance.new("Part")
		local prompt = DeathServer.makeBodyPrompt(root, "Alex")
		expect.equal(prompt.Parent, root)
		expect.equal(prompt.Name, "RevivePrompt")
		expect.equal(prompt.ObjectText, "Alex (dead)")
		expect.equal(prompt.ActionText, "Use defibrillator")
		expect.equal(prompt.HoldDuration, Config.Death.DefibHoldSeconds)
		expect.equal(prompt.MaxActivationDistance, Config.Death.DefibRange)
		root:Destroy()
	end)

	t.test("makeBodyPrompt twice keeps one prompt", function()
		local root = Instance.new("Part")
		DeathServer.makeBodyPrompt(root, "Alex")
		DeathServer.makeBodyPrompt(root, "Alex")
		local count = 0
		for _, child in root:GetChildren() do
			if child:IsA("ProximityPrompt") then
				count += 1
			end
		end
		expect.equal(count, 1)
		root:Destroy()
	end)

	-- a revived player wakes up next to a bed in the Living Quarters (roll picks the bed)
	t.test("wakeSpot stands next to one of the beds", function()
		local props = Instance.new("Folder")
		local beds = {}
		for i = 1, 2 do
			local bed = Instance.new("Part")
			bed.Name = "Bed" .. i
			bed.Size = Vector3.new(7, 2, 4)
			bed.Position = Vector3.new(i * 20, 0, 0)
			bed.Parent = props
			beds[i] = bed
		end
		local first = DeathServer.wakeSpot(props, 0)
		local last = DeathServer.wakeSpot(props, 0.999)
		expect.truthy(first ~= nil and last ~= nil)
		expect.truthy((first.Position - beds[1].Position).Magnitude < 10)
		expect.truthy((last.Position - beds[2].Position).Magnitude < 10)
		props:Destroy()
	end)

	t.test("wakeSpot is nil without beds", function()
		expect.equal(DeathServer.wakeSpot(nil, 0), nil)
		local props = Instance.new("Folder")
		expect.equal(DeathServer.wakeSpot(props, 0), nil)
		props:Destroy()
	end)

	-- without auto respawn the dead stay dead until revived
	t.test("the respawn time is so long that nobody comes back by themselves", function()
		expect.truthy(DeathServer.NO_RESPAWN_SECONDS >= 1e6)
	end)

	-- processReceipt: a Robux revive purchase. "Granted" tells Roblox it is done (never offered again),
	-- "NotProcessedYet" makes Roblox offer it again later (e.g. when the player joins, data loads).
	local Death = require(game:GetService("ReplicatedStorage").Shared.Death)
	local PRODUCT = 555

	local function deps(overrides: { [string]: any }?)
		local log = { revived = 0, credited = 0, granted = {} }
		local d = {
			productId = PRODUCT,
			online = true,
			hasPurchase = function(_id: string)
				return false
			end,
			grantCredit = function(id: string, credits: number)
				table.insert(log.granted, { id = id, credits = credits })
				return true
			end,
			revive = function()
				log.revived += 1
			end,
			credited = function()
				log.credited += 1
			end,
		}
		for k, v in overrides or {} do
			d[k] = v
		end
		return d, log
	end

	t.test("processReceipt: a dead buyer is revived", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		local d, log = deps()
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }, d), "Granted")
		expect.equal(log.revived, 1)
		expect.equal(#log.granted, 0) -- used at once: nothing to save
	end)

	t.test("processReceipt: a living buyer gets a credit, granted once saved", function()
		local s = Death.newState()
		local d, log = deps()
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }, d), "Granted")
		expect.equal(Death.credits(s, 1), 1)
		expect.equal(log.granted[1].id, "p1")
		expect.equal(log.granted[1].credits, 1)
		expect.equal(log.credited, 1)
	end)

	t.test("processReceipt: a credit that could not be saved is undone and not granted", function()
		local s = Death.newState()
		local d, log = deps({
			grantCredit = function()
				return false
			end,
		})
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }, d), "NotProcessedYet")
		expect.equal(Death.credits(s, 1), 0)
		expect.equal(log.credited, 0)
	end)

	t.test("processReceipt: a purchase already saved on any server is just granted", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		local d, log = deps({
			hasPurchase = function(id: string)
				return id == "p1"
			end,
		})
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }, d), "Granted")
		expect.equal(log.revived, 0)
		expect.equal(Death.credits(s, 1), 0)
	end)

	t.test("processReceipt: another product or no product waits", function()
		local s = Death.newState()
		local d = deps()
		expect.equal(DeathServer.processReceipt(s, { ProductId = 999, PlayerId = 1, PurchaseId = "p1" }, d), "NotProcessedYet")
		local none = deps({ productId = 0 })
		expect.equal(DeathServer.processReceipt(s, { ProductId = 0, PlayerId = 1, PurchaseId = "p1" }, none), "NotProcessedYet")
	end)

	t.test("processReceipt: a buyer not in the server waits", function()
		local s = Death.newState()
		local d, log = deps({ online = false })
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }, d), "NotProcessedYet")
		expect.equal(Death.credits(s, 1), 0)
		expect.equal(log.revived, 0)
	end)

	t.test("processReceipt: a missing purchase id waits", function()
		local s = Death.newState()
		local d = deps()
		expect.equal(DeathServer.processReceipt(s, { ProductId = PRODUCT, PlayerId = 1 }, d), "NotProcessedYet")
	end)

	t.test("processReceipt: the same purchase twice on this server is granted once", function()
		local s = Death.newState()
		local d, log = deps()
		local info = { ProductId = PRODUCT, PlayerId = 1, PurchaseId = "p1" }
		DeathServer.processReceipt(s, info, d)
		expect.equal(DeathServer.processReceipt(s, info, d), "Granted")
		expect.equal(Death.credits(s, 1), 1)
		expect.equal(log.credited, 1)
	end)

	-- ragdoll: a dead body goes limp and falls over (an R6 character, like the game's)

	local function makeR6(): Model
		local character = Instance.new("Model")
		character.Name = "Body"
		local function part(name: string, size: Vector3, collide: boolean): BasePart
			local p = Instance.new("Part")
			p.Name = name
			p.Size = size
			p.CanCollide = collide
			p.Parent = character
			return p
		end
		local root = part("HumanoidRootPart", Vector3.new(2, 2, 1), true)
		local torso = part("Torso", Vector3.new(2, 2, 1), true)
		local limbs = {
			part("Head", Vector3.new(2, 1, 1), true),
			part("Left Arm", Vector3.new(1, 2, 1), false),
			part("Right Arm", Vector3.new(1, 2, 1), false),
			part("Left Leg", Vector3.new(1, 2, 1), false),
			part("Right Leg", Vector3.new(1, 2, 1), false),
		}
		local function motor(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame, parent: Instance)
			local m = Instance.new("Motor6D")
			m.Name = name
			m.Part0, m.Part1, m.C0, m.C1 = part0, part1, c0, c1
			m.Parent = parent
		end
		motor("RootJoint", root, torso, CFrame.new(), CFrame.new(), root)
		motor("Neck", torso, limbs[1], CFrame.new(0, 1, 0), CFrame.new(0, -0.5, 0), torso)
		motor("Left Shoulder", torso, limbs[2], CFrame.new(-1, 0.5, 0), CFrame.new(0.5, 0.5, 0), torso)
		motor("Right Shoulder", torso, limbs[3], CFrame.new(1, 0.5, 0), CFrame.new(-0.5, 0.5, 0), torso)
		motor("Left Hip", torso, limbs[4], CFrame.new(-1, -1, 0), CFrame.new(-0.5, 1, 0), torso)
		motor("Right Hip", torso, limbs[5], CFrame.new(1, -1, 0), CFrame.new(0.5, 1, 0), torso)
		Instance.new("Humanoid").Parent = character
		return character
	end

	t.test("ragdoll swaps every limb joint for a loose ball socket at the same place", function()
		local body = makeR6()
		DeathServer.ragdoll(body)
		local shoulder = body.Torso:FindFirstChild("Left Shoulder") :: Motor6D
		expect.falsy(shoulder.Enabled)
		local socket = body.Torso:FindFirstChild("RagdollSocket_Left Shoulder") :: BallSocketConstraint
		expect.truthy(socket ~= nil and socket:IsA("BallSocketConstraint"))
		expect.truthy(socket.LimitsEnabled)
		expect.truthy(socket.TwistLimitsEnabled)
		expect.equal(socket.Attachment0.Parent, body.Torso)
		expect.equal(socket.Attachment1.Parent, body["Left Arm"])
		expect.equal(socket.Attachment0.CFrame, CFrame.new(-1, 0.5, 0))
		expect.equal(socket.Attachment1.CFrame, CFrame.new(0.5, 0.5, 0))
		local sockets = 0
		for _, d in body:GetDescendants() do
			if d:IsA("BallSocketConstraint") then
				sockets += 1
			end
		end
		expect.equal(sockets, 5) -- neck, 2 shoulders, 2 hips
		body:Destroy()
	end)

	t.test("ragdoll keeps the root joint: the root part rides along with the torso", function()
		local body = makeR6()
		DeathServer.ragdoll(body)
		expect.truthy((body.HumanoidRootPart:FindFirstChild("RootJoint") :: Motor6D).Enabled)
		expect.falsy(body.HumanoidRootPart.CanCollide) -- would hold the body upright
		expect.truthy(body.HumanoidRootPart.Massless)
		body:Destroy()
	end)

	t.test("ragdoll makes the limbs solid so they lie on the floor and can be bumped", function()
		local body = makeR6()
		DeathServer.ragdoll(body)
		for _, name in { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" } do
			expect.truthy((body:FindFirstChild(name) :: BasePart).CanCollide)
		end
		body:Destroy()
	end)

	t.test("ragdoll twice does not add a second set of sockets", function()
		local body = makeR6()
		DeathServer.ragdoll(body)
		DeathServer.ragdoll(body)
		local sockets = 0
		for _, d in body:GetDescendants() do
			if d:IsA("BallSocketConstraint") then
				sockets += 1
			end
		end
		expect.equal(sockets, 5)
		body:Destroy()
	end)

	t.test("ragdoll of nothing or a model without joints does nothing", function()
		DeathServer.ragdoll(nil)
		local empty = Instance.new("Model")
		DeathServer.ragdoll(empty)
		expect.equal(#empty:GetChildren(), 0)
		empty:Destroy()
	end)

	-- revived with a defibrillator: up where the body lies (user, 2026-12-09), not by a bed

	t.test("bodySpot: upright over the body, standing on the floor under it", function()
		local lying = CFrame.new(10, 1, -4) * CFrame.Angles(math.rad(90), 0, 0) -- a ragdoll on its back
		local spot = DeathServer.bodySpot(lying, Vector3.new(10, 0, -4), 3)
		expect.near(spot.Position.X, 10)
		expect.near(spot.Position.Z, -4)
		expect.near(spot.Position.Y, 3) -- floor + stand height
		expect.near(spot.UpVector.Y, 1) -- standing, not lying
	end)

	t.test("bodySpot keeps the way the body faced (only its turn)", function()
		local turned = CFrame.new(0, 1, 0) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(30), 0, 0)
		local spot = DeathServer.bodySpot(turned, Vector3.zero, 3)
		local want = (CFrame.Angles(0, math.rad(90), 0)).LookVector
		expect.near(spot.LookVector.X, want.X, 1e-4)
		expect.near(spot.LookVector.Z, want.Z, 1e-4)
		expect.near(spot.LookVector.Y, 0, 1e-4)
	end)

	t.test("bodySpot: a body facing straight up or down still gives a good spot (no NaN)", function()
		local faceUp = CFrame.new(5, 1, 5) * CFrame.Angles(math.rad(90), 0, 0) -- LookVector straight up
		local spot = DeathServer.bodySpot(faceUp, nil, 3)
		expect.truthy(spot.Position.X == spot.Position.X and spot.LookVector.X == spot.LookVector.X)
		expect.near(spot.UpVector.Y, 1)
		expect.near(spot.Position.Y, 4) -- no floor found: the body's height + stand height
	end)

	t.test("floorUnder: the top of the floor under the body, characters ignored", function()
		local floor = Instance.new("Part")
		floor.Anchored = true
		floor.Size = Vector3.new(20, 1, 20)
		floor.Position = Vector3.new(500, 100, 500)
		floor.Parent = workspace
		local other = Instance.new("Part") -- stands in for a teammate's character between body and floor
		other.Anchored = true
		other.Size = Vector3.new(4, 1, 4)
		other.Position = Vector3.new(500, 101.5, 500)
		other.Parent = workspace
		local hit = DeathServer.floorUnder(Vector3.new(500, 103, 500), { other })
		expect.truthy(hit ~= nil)
		expect.near((hit :: Vector3).Y, 100.5)
		expect.equal(DeathServer.floorUnder(Vector3.new(900, 103, 900), {}), nil) -- nothing under it
		floor:Destroy()
		other:Destroy()
	end)

	t.test("Config.Death.ReviveStandHeight puts a character's root above the floor", function()
		expect.truthy(Config.Death.ReviveStandHeight >= 2.5 and Config.Death.ReviveStandHeight <= 4)
	end)

	-- a fresh character stands upright: from its root down to its feet (R6 has HipHeight 0, R15 and
	-- scaled characters differ, so it is measured, not taken from HipHeight)
	local function rig(rootY: number, legBottom: number): Model
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		root.CFrame = CFrame.new(0, rootY, 0)
		root.Parent = model
		local leg = Instance.new("Part")
		leg.Name = "Left Leg"
		leg.Size = Vector3.new(1, rootY - 1 - legBottom, 1) -- from under the root down to the feet
		leg.CFrame = CFrame.new(0, (rootY - 1 + legBottom) / 2, 0)
		leg.Parent = model
		model.PrimaryPart = root
		Instance.new("Humanoid").Parent = model
		return model
	end

	t.test("standHeight: from the character's root down to its feet (an R6 with HipHeight 0 too)", function()
		local r6 = rig(4, 0) -- root at 4, feet at 0
		expect.near(DeathServer.standHeight(r6), 4)
		local scaled = rig(15.9, 12) -- a bigger character standing elsewhere: 3.9 tall to its root
		expect.near(DeathServer.standHeight(scaled), 3.9, 1e-4)
		r6:Destroy()
		scaled:Destroy()
	end)

	t.test("standHeight without a humanoid or root: Config.Death.ReviveStandHeight", function()
		local model = Instance.new("Model")
		expect.equal(DeathServer.standHeight(model), Config.Death.ReviveStandHeight)
		expect.equal(DeathServer.standHeight(nil), Config.Death.ReviveStandHeight)
		model:Destroy()
	end)

	t.test("standUp: scales the fresh character first, then stands its feet on the ground spot", function()
		local body = rig(4, 0) -- 4 tall to its root at scale 1
		body.PrimaryPart = body:FindFirstChild("Left Leg") :: BasePart -- the game's characters pivot on the Head, not the root
		DeathServer.standUp(body, CFrame.new(10, 1, -6), 1.3)
		local root = body:FindFirstChild("HumanoidRootPart") :: BasePart
		expect.near(root.Position.X, 10, 1e-3)
		expect.near(root.Position.Z, -6, 1e-3)
		expect.near(root.Position.Y, 1 + 4 * 1.3, 1e-3) -- the scaled body's feet on the floor
		local box, size = body:GetBoundingBox()
		expect.near(box.Position.Y - size.Y / 2, 1, 1e-3)
		body:Destroy()
	end)
end
