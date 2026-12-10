-- Tests for ServerScriptService.Server.ExhaustionServer helpers: finding the couch and its seats.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ExhaustionServer = require(game:GetService("ServerScriptService").Server.ExhaustionServer)
	local expect = t.expect
	local cfg = Config.Exhaustion

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = Vector3.new(6, 1, 2.5)
		p.Anchored = true
		p.Parent = parent
		return p
	end

	t.test("findCouch finds a Couch part or the PrimaryPart of a Couch model", function()
		local props = Instance.new("Folder")
		local couch = part("Couch", props)
		expect.equal(ExhaustionServer.findCouch(props), couch)
		couch:Destroy()
		local model = Instance.new("Model")
		model.Name = "Couch"
		local seat = part("Seat", model)
		model.PrimaryPart = seat
		model.Parent = props
		expect.equal(ExhaustionServer.findCouch(props), seat)
		expect.equal(ExhaustionServer.findCouch(nil), nil)
		props:Destroy()
	end)

	t.test("makeCouchSeats puts CouchSeats invisible seats with a Sit prompt on it", function()
		local couch = part("Couch")
		local seats = ExhaustionServer.makeCouchSeats(couch, cfg)
		expect.equal(#seats, cfg.CouchSeats)
		for _, seat in seats do
			expect.equal(seat.Transparency, 1)
			expect.falsy(seat.CanCollide)
			expect.falsy(seat.CanTouch)
			local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
			expect.truthy(prompt ~= nil)
			expect.equal(prompt.ObjectText, "Couch")
			expect.equal(prompt.ActionText, "Sit")
			expect.equal(prompt.MaxActivationDistance, cfg.SitRange)
		end
		-- side by side along the couch, on its top
		expect.truthy(seats[1].Position.X < seats[#seats].Position.X)
		expect.truthy(seats[1].Position.Y > couch.Position.Y)
		-- calling again returns the same seats
		local again = ExhaustionServer.makeCouchSeats(couch, cfg)
		expect.equal(#again, #seats)
		expect.equal(again[1], seats[1])
		couch:Destroy()
	end)

	-- A seat faces the couch's front (its -Z side), where you sit down from.
	t.test("couch seats face the couch's front", function()
		local couch = part("Couch")
		couch.CFrame = CFrame.Angles(0, math.rad(90), 0)
		for _, seat in ExhaustionServer.makeCouchSeats(couch, cfg) do
			expect.near(seat.CFrame.LookVector:Dot(couch.CFrame.LookVector), 1, 1e-4)
		end
		couch:Destroy()
	end)

	t.test("couch seats rest you", function()
		local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
		local couch = part("Couch")
		for _, seat in ExhaustionServer.makeCouchSeats(couch, cfg) do
			expect.truthy(Exhaustion.restsOn(seat))
		end
		couch:Destroy()
	end)
end
