-- Tests for ReplicatedStorage.Shared.Seating: reading a part's sit attributes and placing its seats.
return function(t)
	local Seating = require(game:GetService("ReplicatedStorage").Shared.Seating)
	local expect = t.expect

	-- readSpot: Sittable (number of places, or true for one), SitFacing (where you look), SitHeight

	t.test("readSpot reads a full set of attributes", function()
		local spot = Seating.readSpot({ Sittable = 3, SitFacing = Vector3.new(1, 0, 0), SitHeight = 1.8, SitName = "Couch" })
		expect.truthy(spot ~= nil)
		expect.equal(spot.Seats, 3)
		expect.equal(spot.Facing, Vector3.new(1, 0, 0))
		expect.equal(spot.Height, 1.8)
		expect.equal(spot.Name, "Couch")
	end)

	t.test("readSpot: true means one seat, the name defaults to Chair", function()
		local spot = Seating.readSpot({ Sittable = true, SitFacing = Vector3.new(0, 0, -1), SitHeight = 1.8 })
		expect.truthy(spot ~= nil)
		expect.equal(spot.Seats, 1)
		expect.equal(spot.Name, "Chair")
	end)

	t.test("readSpot flattens and normalises the facing", function()
		local spot = Seating.readSpot({ Sittable = 1, SitFacing = Vector3.new(0, 5, 2), SitHeight = 2 })
		expect.truthy(spot ~= nil)
		expect.near(spot.Facing.X, 0)
		expect.near(spot.Facing.Y, 0)
		expect.near(spot.Facing.Z, 1)
	end)

	t.test("readSpot floors a fractional seat count", function()
		local spot = Seating.readSpot({ Sittable = 2.7, SitFacing = Vector3.new(1, 0, 0), SitHeight = 2 })
		expect.equal(spot and spot.Seats, 2)
	end)

	t.test("readSpot rejects a part that is not sittable or is set up wrong", function()
		local facing = Vector3.new(1, 0, 0)
		expect.equal(Seating.readSpot({}), nil)
		expect.equal(Seating.readSpot({ Sittable = false, SitFacing = facing, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 0, SitFacing = facing, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = -1, SitFacing = facing, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 0 / 0, SitFacing = facing, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = math.huge, SitFacing = facing, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = "3", SitFacing = facing, SitHeight = 2 }), nil)
		-- facing missing, straight up/down or zero
		expect.equal(Seating.readSpot({ Sittable = 1, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = Vector3.new(0, 1, 0), SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = Vector3.zero, SitHeight = 2 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = Vector3.new(0 / 0, 0, 1), SitHeight = 2 }), nil)
		-- height missing, zero, negative or broken
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = facing }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = facing, SitHeight = 0 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = facing, SitHeight = -1 }), nil)
		expect.equal(Seating.readSpot({ Sittable = 1, SitFacing = facing, SitHeight = 0 / 0 }), nil)
	end)

	-- seatCFrames: where the seats go on a part

	local function spot(seats: number, facing: Vector3, height: number)
		return { Seats = seats, Facing = facing, Height = height, Name = "Chair" }
	end

	t.test("one seat sits in the middle of the part, top at SitHeight above its bottom", function()
		local cfs = Seating.seatCFrames(CFrame.new(10, 3, -5), Vector3.new(2, 4, 2), spot(1, Vector3.new(0, 0, 1), 1.75))
		expect.equal(#cfs, 1)
		local p = cfs[1].Position
		expect.near(p.X, 10)
		expect.near(p.Z, -5)
		-- part bottom = 1, seat top = 2.75, the seat is SEAT_THICKNESS thick
		expect.near(p.Y + Seating.SEAT_THICKNESS / 2, 2.75)
	end)

	t.test("a seat faces SitFacing (a Seat's sitter looks along its LookVector)", function()
		for _, facing in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
			local cfs = Seating.seatCFrames(CFrame.new(), Vector3.new(2, 2, 2), spot(1, facing, 1))
			expect.near(cfs[1].LookVector:Dot(facing), 1, 1e-4)
			expect.near(cfs[1].UpVector.Y, 1, 1e-4)
		end
	end)

	t.test("several seats spread evenly side by side across the facing", function()
		-- a couch 12 long along Z, you look toward +X: seats at z -4, 0, 4
		local cfs = Seating.seatCFrames(CFrame.new(0, 2, 0), Vector3.new(3, 2, 12), spot(3, Vector3.new(1, 0, 0), 2))
		expect.equal(#cfs, 3)
		local zs = { cfs[1].Position.Z, cfs[2].Position.Z, cfs[3].Position.Z }
		table.sort(zs)
		expect.near(zs[1], -4)
		expect.near(zs[2], 0)
		expect.near(zs[3], 4)
		for _, cf in cfs do
			expect.near(cf.Position.X, 0)
		end
	end)

	t.test("seats follow a part turned about Y", function()
		-- the same couch turned 90 degrees: its 12-long side now runs along X
		local cf = CFrame.new(0, 2, 0) * CFrame.Angles(0, math.rad(90), 0)
		local cfs = Seating.seatCFrames(cf, Vector3.new(3, 2, 12), spot(2, Vector3.new(0, 0, 1), 2))
		local xs = { cfs[1].Position.X, cfs[2].Position.X }
		table.sort(xs)
		expect.near(xs[1], -3)
		expect.near(xs[2], 3)
	end)

	t.test("seatWidth: at most 2 studs, narrower when places are tight", function()
		expect.near(Seating.seatWidth(12, 3), 2)
		expect.near(Seating.seatWidth(3, 2), 1.5)
		expect.near(Seating.seatWidth(2, 1), 2)
		expect.near(Seating.seatWidth(1, 1), 1)
	end)

	t.test("rowLength is the part's length across the facing, any turn", function()
		expect.near(Seating.rowLength(CFrame.new(), Vector3.new(3, 2, 12), Vector3.new(1, 0, 0)), 12)
		expect.near(Seating.rowLength(CFrame.new(), Vector3.new(3, 2, 12), Vector3.new(0, 0, 1)), 3)
		local turned = CFrame.Angles(0, math.rad(90), 0)
		expect.near(Seating.rowLength(turned, Vector3.new(3, 2, 12), Vector3.new(0, 0, 1)), 12, 1e-4)
	end)

	t.test("seatCFrames of a broken spot is empty", function()
		expect.equal(#Seating.seatCFrames(CFrame.new(), Vector3.one, spot(0, Vector3.new(1, 0, 0), 1)), 0)
	end)
end
