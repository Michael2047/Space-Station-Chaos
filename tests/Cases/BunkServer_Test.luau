-- Tests for ServerScriptService.Server.BunkServer: a climbable ladder and touch seats on every bunk bed,
-- and getting up from them puts you on the floor in front of the bed.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local BunkServer = require(game:GetService("ServerScriptService").Server.BunkServer)
	local expect = t.expect
	local cfg = Config.Bunk

	local SIZE = Vector3.new(10.5, 1.5, 5.25)

	-- a bunk (Bed1 below, Bed2 on top) standing on a floor part, far from the map
	local function makeBunk(): (Folder, Part, Part)
		local folder = Instance.new("Folder")
		local floor = Instance.new("Part")
		floor.Name = "Floor"
		floor.Anchored = true
		floor.Size = Vector3.new(40, 1, 40)
		floor.CFrame = CFrame.new(500, 1.5, 500)
		floor.Parent = folder
		local function bed(name: string, y: number): Part
			local p = Instance.new("Part")
			p.Name = name
			p.Anchored = true
			p.Size = SIZE
			p.CFrame = CFrame.new(500, y, 500)
			p.Parent = folder
			return p
		end
		local lower, upper = bed("Bed1", 3.25), bed("Bed2", 10)
		folder.Parent = workspace
		return folder, lower, upper
	end

	t.test("build puts an invisible climbable ladder and two touch seats on a bunk", function()
		local folder, lower, upper = makeBunk()
		local made = BunkServer.build(folder, cfg)
		expect.equal(made.ladders, 1)
		local ladder = folder:FindFirstChild("BunkLadder", true)
		expect.truthy(ladder ~= nil and ladder:IsA("TrussPart"))
		expect.equal(ladder.Transparency, 1)
		expect.truthy(ladder.CanCollide)
		expect.truthy(ladder.Anchored)
		expect.falsy(ladder.CanQuery) -- the item raycast looks through it
		expect.near(ladder.Position.Y - ladder.Size.Y / 2, 2, 1e-3) -- found the floor
		local top = upper:FindFirstChild("BunkSeat")
		local low = lower:FindFirstChild("BunkSeat")
		-- walking into the lower bunk: an invisible zone over the mattress sits you down (the R6 legs
		-- that reach the seat do not reliably sit you by touch)
		local zone = lower:FindFirstChild("BunkSitZone")
		expect.truthy(zone ~= nil and zone:IsA("BasePart"))
		expect.equal(zone.Transparency, 1)
		expect.falsy(zone.CanCollide)
		expect.truthy(zone.CanTouch)
		expect.falsy(zone.CanQuery)
		expect.truthy(zone.Position.Y - zone.Size.Y / 2 >= lower.Position.Y + lower.Size.Y / 2 - 1e-3) -- above the mattress
		expect.truthy(zone.Position.Y + zone.Size.Y / 2 <= upper.Position.Y - upper.Size.Y / 2) -- below the top bunk
		for _, seat in { top, low } do
			expect.truthy(seat ~= nil and seat:IsA("Seat"))
			expect.equal(seat.Transparency, 1)
			expect.falsy(seat.CanCollide)
			expect.falsy(seat.CanQuery)
			expect.equal(typeof(seat:GetAttribute("StandUpAt")), "CFrame")
		end
		expect.truthy(top.CanTouch) -- reaching the top of the ladder sits you down
		expect.falsy(low.CanTouch) -- the climber's swinging legs must not sit them on the lower bunk; the zone does it
		folder:Destroy()
	end)

	t.test("build twice does not double anything", function()
		local folder = makeBunk()
		BunkServer.build(folder, cfg)
		BunkServer.build(folder, cfg)
		local ladders, seats = 0, 0
		for _, d in folder:GetDescendants() do
			if d.Name == "BunkLadder" then
				ladders += 1
			elseif d.Name == "BunkSeat" then
				seats += 1
			end
		end
		expect.equal(ladders, 1)
		expect.equal(seats, 2)
		folder:Destroy()
	end)

	t.test("standUpTarget: where a player who leaves the seat goes, unless they are lying in a bed", function()
		local folder, lower = makeBunk()
		BunkServer.build(folder, cfg)
		local seat = lower:FindFirstChild("BunkSeat") :: Seat
		local at = seat:GetAttribute("StandUpAt")
		expect.equal(BunkServer.standUpTarget(seat, false), at)
		expect.equal(BunkServer.standUpTarget(seat, true), nil) -- DayServer anchored them on a bed
		folder:Destroy()
	end)

	t.test("canSit: only a free, switched-on seat and a living player who is not sitting yet", function()
		expect.truthy(BunkServer.canSit(false, false, 100, false))
		expect.falsy(BunkServer.canSit(true, false, 100, false)) -- seat paused
		expect.falsy(BunkServer.canSit(false, true, 100, false)) -- someone is on it
		expect.falsy(BunkServer.canSit(false, false, 0, false)) -- dead
		expect.falsy(BunkServer.canSit(false, false, 100, true)) -- already sitting
	end)

	t.test("isBody: the zone reacts to the torso, head and root only, not limbs or hats", function()
		expect.truthy(BunkServer.isBody("Torso"))
		expect.truthy(BunkServer.isBody("Head"))
		expect.truthy(BunkServer.isBody("HumanoidRootPart"))
		expect.falsy(BunkServer.isBody("Left Leg"))
		expect.falsy(BunkServer.isBody("Right Arm"))
		expect.falsy(BunkServer.isBody("Handle"))
	end)

	t.test("pause turns the seat off for a moment, so you don't drop straight back onto it", function()
		local seat = Instance.new("Seat")
		BunkServer.pause(seat, 0.1)
		expect.truthy(seat.Disabled)
		task.wait(0.3)
		expect.falsy(seat.Disabled)
		seat:Destroy()
	end)

	t.test("sitting on either bunk rests you", function()
		local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
		local folder, lower, upper = makeBunk()
		BunkServer.build(folder, cfg)
		expect.truthy(Exhaustion.restsOn(lower:FindFirstChild("BunkSeat")))
		expect.truthy(Exhaustion.restsOn(upper:FindFirstChild("BunkSeat")))
		folder:Destroy()
	end)
end
