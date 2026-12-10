-- Tests for ServerScriptService.Server.SeatServer: invisible seats with a Sit prompt on sittable parts.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local SeatServer = require(game:GetService("ServerScriptService").Server.SeatServer)
	local expect = t.expect
	local cfg = Config.Seating

	local function chair(parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = "Chair1"
		p.Size = Vector3.new(2, 1.7, 2)
		p.CFrame = CFrame.new(0, 1.9, 0)
		p.Anchored = true
		p:SetAttribute("Sittable", 1)
		p:SetAttribute("SitFacing", Vector3.new(0, 0, 1))
		p:SetAttribute("SitHeight", 1.75)
		p.Parent = parent
		return p
	end

	t.test("makeSeats puts invisible, untouchable seats with a Sit prompt on the part", function()
		local p = chair()
		p:SetAttribute("Sittable", 2)
		p:SetAttribute("SitName", "Couch")
		local seats = SeatServer.makeSeats(p, cfg)
		expect.equal(#seats, 2)
		for _, seat in seats do
			expect.equal(seat.Parent, p)
			expect.equal(seat.Transparency, 1)
			expect.falsy(seat.CanCollide)
			expect.falsy(seat.CanTouch) -- walking into it does not sit you down
			expect.falsy(seat.CanQuery)
			expect.truthy(seat.Anchored)
			local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
			expect.truthy(prompt ~= nil)
			expect.equal(prompt.ActionText, "Sit")
			expect.equal(prompt.ObjectText, "Couch")
			expect.equal(prompt.MaxActivationDistance, cfg.SitRange)
		end
		p:Destroy()
	end)

	t.test("makeSeats on the same part again returns the seats already there", function()
		local p = chair()
		local seats = SeatServer.makeSeats(p, cfg)
		local again = SeatServer.makeSeats(p, cfg)
		expect.equal(#again, #seats)
		expect.equal(again[1], seats[1])
		p:Destroy()
	end)

	t.test("makeSeats on a part set up wrong makes nothing", function()
		local p = chair()
		p:SetAttribute("SitHeight", nil)
		expect.equal(#SeatServer.makeSeats(p, cfg), 0)
		expect.equal(p:FindFirstChildOfClass("Seat"), nil)
		p:Destroy()
	end)

	t.test("findSittable finds every part with Sittable under the root, models included", function()
		local root = Instance.new("Folder")
		local a = chair(root)
		local model = Instance.new("Model")
		model.Parent = root
		local b = chair(model)
		local plain = Instance.new("Part")
		plain.Parent = root
		local found = SeatServer.findSittable(root)
		expect.equal(#found, 2)
		local set = { [found[1]] = true, [found[2]] = true }
		expect.truthy(set[a] and set[b])
		expect.equal(#SeatServer.findSittable(nil), 0)
		root:Destroy()
	end)

	t.test("chairs, couches and bean bags rest you", function()
		local Exhaustion = require(game:GetService("ReplicatedStorage").Shared.Exhaustion)
		local p = chair()
		local seats = SeatServer.makeSeats(p, cfg)
		expect.equal(#seats, 1)
		expect.truthy(Exhaustion.restsOn(seats[1]))
		p:Destroy()
	end)
end
