-- Tests for ServerScriptService.Server.DeconServer: finding the showers, water effects,
-- curtains and bench seats in the decontamination room.
return function(t)
	local DeconServer = require(game:GetService("ServerScriptService").Server.DeconServer)
	local expect = t.expect

	local CFG = {
		ShowerSeconds = 5,
		ButtonRange = 6,
		CurtainRange = 6,
		CurtainOpenWidth = 1.2,
		CurtainFoldThickness = 0.3,
		BenchSeats = 3,
		SitRange = 6,
	}

	local function part(parent, name)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Parent = parent
		return p
	end

	local function stall(parent, name, withButton, withCurtain)
		local model = Instance.new("Model")
		model.Name = name
		model.Parent = parent
		part(model, "ShowerHead")
		if withButton then
			part(model, "Button")
		end
		if withCurtain then
			part(model, "Curtain")
		end
		return model
	end

	-- findShowers: every model in Props.Showers with a ShowerHead

	t.test("findShowers finds each stall with its head, button and curtain", function()
		local props = Instance.new("Folder")
		local showers = Instance.new("Folder")
		showers.Name = "Showers"
		showers.Parent = props
		local a = stall(showers, "Shower1", true, true)
		stall(showers, "Shower2", true, false)
		local found = DeconServer.findShowers(props)
		expect.equal(#found, 2)
		local first = if found[1].Model == a then found[1] else found[2]
		expect.equal(first.Head, a.ShowerHead)
		expect.equal(first.Button, a.Button)
		expect.equal(first.Curtain, a.Curtain)
		local second = if found[1].Model == a then found[2] else found[1]
		expect.equal(second.Curtain, nil)
		props:Destroy()
	end)

	t.test("findShowers skips models without a head and a missing folder", function()
		expect.equal(#DeconServer.findShowers(nil), 0)
		local props = Instance.new("Folder")
		expect.equal(#DeconServer.findShowers(props), 0)
		local showers = Instance.new("Folder")
		showers.Name = "Showers"
		showers.Parent = props
		local empty = Instance.new("Model")
		empty.Name = "NoHead"
		empty.Parent = showers
		expect.equal(#DeconServer.findShowers(props), 0)
		props:Destroy()
	end)

	-- makeWater: falling water under the head, off until the button is pressed

	t.test("makeWater adds disabled emitters below the head", function()
		local head = part(nil, "ShowerHead")
		local emitters = DeconServer.makeWater(head)
		expect.truthy(#emitters >= 1)
		for _, emitter in emitters do
			expect.truthy(emitter:IsA("ParticleEmitter"))
			expect.falsy(emitter.Enabled)
			expect.truthy(emitter:IsDescendantOf(head))
		end
		-- calling it again reuses the same emitters, never doubles them
		local again = DeconServer.makeWater(head)
		expect.equal(#again, #emitters)
		head:Destroy()
	end)

	t.test("setWater turns every emitter on and off", function()
		local head = part(nil, "ShowerHead")
		local emitters = DeconServer.makeWater(head)
		DeconServer.setWater(emitters, true)
		for _, emitter in emitters do
			expect.truthy(emitter.Enabled)
		end
		DeconServer.setWater(emitters, false)
		for _, emitter in emitters do
			expect.falsy(emitter.Enabled)
		end
		head:Destroy()
	end)

	-- applyCurtain: resizes the curtain part between closed and bunched open

	t.test("applyCurtain opens and closes the curtain part", function()
		local curtain = part(nil, "Curtain")
		curtain.Size = Vector3.new(9.5, 6.8, 0.1)
		curtain.CFrame = CFrame.new(81, 5, 6)
		local closedCF, closedSize = curtain.CFrame, curtain.Size
		DeconServer.applyCurtain(curtain, closedCF, closedSize, true, CFG)
		expect.near(curtain.Size.X, CFG.CurtainOpenWidth)
		expect.equal(curtain:GetAttribute("Open"), true)
		DeconServer.applyCurtain(curtain, closedCF, closedSize, false, CFG)
		expect.near(curtain.Size.X, 9.5)
		expect.near(curtain.Position.X, 81)
		expect.equal(curtain:GetAttribute("Open"), false)
		curtain:Destroy()
	end)

	-- makeSeats: invisible seats on top of the bench, facing away from its back (+X of the bench)

	t.test("makeSeats puts BenchSeats seats on top of the bench", function()
		local bench = part(nil, "Bench")
		bench.Size = Vector3.new(12, 1.5, 2)
		bench.CFrame = CFrame.new(0, 2, 0)
		local seats = DeconServer.makeSeats(bench, CFG)
		expect.equal(#seats, 3)
		for _, seat in seats do
			expect.truthy(seat:IsA("Seat"))
			expect.truthy(seat.Anchored)
			expect.falsy(seat.CanCollide)
			expect.falsy(seat.CanTouch) -- no sitting down by walking into it
			expect.equal(seat.Transparency, 1)
			expect.truthy(seat.Position.Y > bench.Position.Y + bench.Size.Y / 2 - 0.01)
			expect.truthy(seat:FindFirstChildOfClass("ProximityPrompt") ~= nil)
		end
		expect.near(seats[1].Position.X, -4)
		expect.near(seats[3].Position.X, 4)
		-- calling it again does not add more seats
		expect.equal(#DeconServer.makeSeats(bench, CFG), 3)
		bench:Destroy()
	end)

	t.test("makeSeats follows a turned bench and faces where the bench faces", function()
		local bench = part(nil, "Bench")
		bench.Size = Vector3.new(12, 1.5, 2) -- long along its own X
		bench.CFrame = CFrame.new(0, 2, 0) * CFrame.Angles(0, math.rad(-90), 0) -- now long along world Z
		local seats = DeconServer.makeSeats(bench, CFG)
		expect.near(seats[1].Position.X, 0)
		expect.near(math.abs(seats[1].Position.Z), 4)
		for _, seat in seats do
			expect.near(seat.CFrame.LookVector:Dot(bench.CFrame.LookVector), 1, 1e-4)
		end
		bench:Destroy()
	end)

	-- pressButton: the shower button starts the water only if the player has a shower left today

	t.test("pressButton starts the water for the player's first shower of the day", function()
		local Decontamination = require(game:GetService("ReplicatedStorage").Shared.Decontamination)
		local shower = Decontamination.newShower()
		local used = {}
		expect.truthy(DeconServer.pressButton(shower, used, 101, 1, 100, CFG))
		expect.truthy(Decontamination.isRunning(shower, 101))
	end)

	t.test("pressButton does nothing for a player who already showered today", function()
		local Decontamination = require(game:GetService("ReplicatedStorage").Shared.Decontamination)
		local used = {}
		DeconServer.pressButton(Decontamination.newShower(), used, 101, 1, 100, CFG)
		local other = Decontamination.newShower()
		expect.falsy(DeconServer.pressButton(other, used, 101, 1, 200, CFG))
		expect.falsy(Decontamination.isRunning(other, 200))
		-- another player still has their shower
		expect.truthy(DeconServer.pressButton(other, used, 202, 1, 200, CFG))
		expect.truthy(Decontamination.isRunning(other, 200))
	end)

	t.test("pressButton cannot restart a running shower after the player's shower is used up", function()
		local Decontamination = require(game:GetService("ReplicatedStorage").Shared.Decontamination)
		local shower = Decontamination.newShower()
		local used = {}
		DeconServer.pressButton(shower, used, 101, 1, 100, CFG)
		DeconServer.pressButton(shower, used, 101, 1, 104, CFG)
		expect.falsy(Decontamination.isRunning(shower, 105)) -- still ends at 100 + ShowerSeconds
	end)

	-- the real map: the shower guide sign tells players about the daily limit

	t.test("the shower guide sign hangs on the decontamination room's east wall, facing into the room", function()
		local sign = workspace.Ship.Decor.PropModels:FindFirstChild("ShowerGuideSign")
		expect.truthy(sign ~= nil)
		local cf, size = sign:GetBoundingBox()
		-- the ship (1.5x, 2026-12-10): inside the room (wall faces at x 18.5 .. 47.5), beside the engine
		-- room door (z -4.5 .. 4.5), between the shower rows on the north and south walls
		expect.truthy(cf.X > 41 and cf.X < 47.5 and math.abs(cf.Z) > 5 and math.abs(cf.Z) < 21)
		expect.truthy(cf.X + size.Z / 2 <= 47.5 + 1e-3) -- not sunk into the wall
		expect.near(cf.LookVector.X, -1, 1e-3) -- its picture faces the corridor door
		expect.truthy(cf.Y - size.Y / 2 > 6) -- above the green wall stripe
	end)

	t.test("the bench seats rest you", function()
		local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
		local bench = part(nil, "Bench")
		bench.Size = Vector3.new(12, 1.5, 2)
		for _, seat in DeconServer.makeSeats(bench, CFG) do
			expect.truthy(Exhaustion.restsOn(seat))
		end
		bench:Destroy()
	end)
end
