-- Tests for ServerScriptService.Server.MvpServer helpers: the 3D crown the MVP of the day wears the
-- next day (user's choice, 2026-11-29), and who gets the point for a fuel rod put into the reactor.
return function(t)
	local MvpServer = require(game:GetService("ServerScriptService").Server.MvpServer)
	local expect = t.expect

	local function fakeCharacter(): Model
		local character = Instance.new("Model")
		character.Name = "Alex"
		local head = Instance.new("Part")
		head.Name = "Head"
		head.Size = Vector3.new(2, 1, 1)
		head.Position = Vector3.new(0, 10, 0)
		head.Parent = character
		return character
	end

	t.test("makeCrown: a model of gold parts that weighs nothing and touches nothing", function()
		local crown = MvpServer.makeCrown()
		expect.equal(crown.Name, MvpServer.CROWN_NAME)
		expect.truthy(crown.PrimaryPart ~= nil)
		local parts = 0
		for _, part in crown:GetDescendants() do
			if part:IsA("BasePart") then
				parts += 1
				expect.truthy(part.Massless)
				expect.falsy(part.CanCollide)
				expect.falsy(part.CanQuery)
				expect.falsy(part.CanTouch)
				expect.falsy(part.Anchored)
			end
		end
		expect.truthy(parts >= 6) -- a band and spikes at least
		crown:Destroy()
	end)

	t.test("makeCrown: every part is welded to the band", function()
		local crown = MvpServer.makeCrown()
		local band = crown.PrimaryPart
		for _, part in crown:GetDescendants() do
			if part:IsA("BasePart") and part ~= band then
				local welded = false
				for _, weld in crown:GetDescendants() do
					if weld:IsA("WeldConstraint") and weld.Part0 == band and weld.Part1 == part then
						welded = true
					end
				end
				expect.truthy(welded)
			end
		end
		crown:Destroy()
	end)

	t.test("putCrown sits the crown on the head, welded to it", function()
		local character = fakeCharacter()
		expect.truthy(MvpServer.putCrown(character))
		local crown = character:FindFirstChild(MvpServer.CROWN_NAME) :: Model
		expect.truthy(crown ~= nil)
		local head = character:FindFirstChild("Head") :: BasePart
		local band = crown.PrimaryPart :: BasePart
		expect.truthy(band.Position.Y > head.Position.Y) -- on top of the head
		expect.truthy(math.abs(band.Position.X - head.Position.X) < 0.01)
		local weld = band:FindFirstChild("HeadWeld") :: WeldConstraint
		expect.truthy(weld ~= nil and weld.Part1 == head)
		character:Destroy()
	end)

	t.test("putCrown twice keeps one crown", function()
		local character = fakeCharacter()
		MvpServer.putCrown(character)
		MvpServer.putCrown(character)
		local count = 0
		for _, child in character:GetChildren() do
			if child.Name == MvpServer.CROWN_NAME then
				count += 1
			end
		end
		expect.equal(count, 1)
		character:Destroy()
	end)

	t.test("putCrown without a head does nothing", function()
		local character = Instance.new("Model")
		expect.falsy(MvpServer.putCrown(character))
		expect.equal(character:FindFirstChild(MvpServer.CROWN_NAME), nil)
		expect.falsy(MvpServer.putCrown(nil))
		character:Destroy()
	end)

	t.test("removeCrown takes it off", function()
		local character = fakeCharacter()
		MvpServer.putCrown(character)
		MvpServer.removeCrown(character)
		expect.equal(character:FindFirstChild(MvpServer.CROWN_NAME), nil)
		MvpServer.removeCrown(nil) -- no error
		character:Destroy()
	end)

	-- a rod goes in by itself when it is near a free slot: the point is for who carried it there
	t.test("rodCarrier: the holder, else who dropped it last", function()
		local rod = Instance.new("Part")
		expect.equal(MvpServer.rodCarrier(rod), nil)
		rod:SetAttribute("LastHolder", 22)
		expect.equal(MvpServer.rodCarrier(rod), 22)
		rod:SetAttribute("Holder", 11)
		expect.equal(MvpServer.rodCarrier(rod), 11)
		rod:SetAttribute("Holder", "junk")
		expect.equal(MvpServer.rodCarrier(rod), 22)
		rod:Destroy()
	end)

	-- no farming: a rod taken out of the reactor and put back gives no point
	t.test("rodCarrier: nobody for a rod that was in the reactor before", function()
		local rod = Instance.new("Part")
		rod:SetAttribute("Holder", 11)
		rod:SetAttribute("WasInReactor", true)
		expect.equal(MvpServer.rodCarrier(rod), nil)
		rod:Destroy()
	end)

	-- The day summary carries the MVP's UserId too: the end-of-day screen shows their avatar face.
	t.test("summaryFields: display name, UserId and points of the MVP", function()
		local fields = MvpServer.summaryFields({ DisplayName = "Alex", UserId = 123 } :: any, 11)
		expect.deepEqual(fields, { Mvp = "Alex", MvpUserId = 123, MvpPoints = 11 })
	end)
end
