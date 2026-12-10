-- Tests for ServerScriptService.Server.FlightServer: the "out of fuel" end of a mission, on the
-- server only (user, 2026-12-10). Out of fuel = nothing burns in the engine, no spare fuel cell
-- anywhere (map, lockers, a delivery box, an order on its way) and the money by morning (balance +
-- the cycle's earnings - tonight's fine) does not buy the cheapest fuel. Then a warning and
-- Config.Flight.OutOfFuelSeconds to fix it, else the mission is lost ("OutOfFuel").
return function(t)
	local FlightServer = require(game:GetService("ServerScriptService").Server.FlightServer)
	local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
	local expect = t.expect

	local CATALOG = {
		{ Id = "U235", Section = "Fuel", Price = 60 },
		{ Id = "Pu239", Section = "Fuel", Price = 180 },
		{ Id = "Banana", Section = "Food", Price = 10 },
	}

	local made: { Instance } = {}
	local function item(kind: string, attrs: { [string]: any }?): BasePart
		local p = Instance.new("Part")
		p:SetAttribute("ItemKind", kind)
		for k, v in attrs or {} do
			p:SetAttribute(k, v)
		end
		table.insert(made, p)
		return p
	end
	local function cleanup()
		for _, p in made do
			p:Destroy()
		end
		table.clear(made)
	end

	-- isSpareCell: a fresh fuel rod (not spent, fuel left)

	t.test("isSpareCell: a fresh rod counts, a spent one does not", function()
		expect.truthy(FlightServer.isSpareCell(item("FuelRod", { Spent = false, Fuel = 100 })))
		expect.truthy(FlightServer.isSpareCell(item("FuelRod", { Spent = false, Fuel = 12.5 }))) -- taken out early
		expect.falsy(FlightServer.isSpareCell(item("FuelRod", { Spent = true })))
		expect.falsy(FlightServer.isSpareCell(item("FuelRod", { Spent = false, Fuel = 0 })))
		cleanup()
	end)

	t.test("isSpareCell: other items and broken ones do not count", function()
		expect.falsy(FlightServer.isSpareCell(item("Banana")))
		expect.falsy(FlightServer.isSpareCell(item("FuelRod"))) -- no Fuel attribute
		expect.falsy(FlightServer.isSpareCell(item("FuelRod", { Fuel = "full" })))
		expect.falsy(FlightServer.isSpareCell(nil))
		cleanup()
	end)

	-- countSpareCells: rods in the world + fuel in delivery boxes + fuel in the order on its way

	t.test("countSpareCells: fresh rods, boxes with fuel and the order on its way", function()
		local roots = {
			item("FuelRod", { Spent = false, Fuel = 100 }),
			item("FuelRod", { Spent = true }),
			item("DeliveryBox", { Contents = "U235,Banana,Pu239" }),
			item("DeliveryBox", { Contents = "Banana" }),
			item("Banana"),
		}
		expect.equal(FlightServer.countSpareCells(roots, { "Pu239", "Banana" }, CATALOG), 4)
		cleanup()
	end)

	t.test("countSpareCells: nothing at all is 0, broken input too", function()
		expect.equal(FlightServer.countSpareCells({}, {}, CATALOG), 0)
		expect.equal(FlightServer.countSpareCells(nil, nil, CATALOG), 0)
		expect.equal(FlightServer.countSpareCells({ item("DeliveryBox", { Contents = "" }) }, nil, CATALOG), 0)
		expect.equal(FlightServer.countSpareCells({ item("DeliveryBox") }, { "Nope" }, CATALOG), 0)
		cleanup()
	end)

	-- check: one look at the ship; the countdown (Shared.Flight watch) starts, stops or runs out

	local SPENT = { { Fuel = 0 }, { Fuel = 0 } }
	local function input(overrides: { [string]: any }?)
		local i: { [string]: any } = { Running = true, Slots = SPENT, Spares = 0, Money = 0, Cheapest = 60 }
		for k, v in overrides or {} do
			i[k] = v
		end
		return i
	end

	t.test("check: out of fuel starts the countdown", function()
		local watch = Flight.newWatch()
		expect.equal(FlightServer.check(watch, input(), 100, 30), "Started")
		expect.equal(watch.EndsAt, 130)
		expect.equal(FlightServer.check(watch, input(), 110, 30), nil)
		expect.equal(FlightServer.check(watch, input(), 130, 30), "Expired")
	end)

	t.test("check: a burning cell, a spare or enough money keep the ship flying", function()
		for _, overrides in { { Slots = { { Fuel = 5 } } }, { Spares = 1 }, { Money = 60 } } do
			local watch = Flight.newWatch()
			expect.equal(FlightServer.check(watch, input(overrides), 100, 30), nil)
			expect.equal(watch.EndsAt, nil)
		end
	end)

	t.test("check: fuel found during the countdown cancels it", function()
		local watch = Flight.newWatch()
		FlightServer.check(watch, input(), 100, 30)
		expect.equal(FlightServer.check(watch, input({ Money = 75 }), 110, 30), "Cancelled")
		expect.equal(watch.EndsAt, nil)
	end)

	-- the evening / a day change / the end screen: no countdown then; the next morning looks again
	t.test("check: when the day is not running the countdown pauses (no notice), nothing starts", function()
		local watch = Flight.newWatch()
		expect.equal(FlightServer.check(watch, input({ Running = false }), 100, 30), nil)
		expect.equal(watch.EndsAt, nil)
		FlightServer.check(watch, input(), 100, 30)
		expect.equal(FlightServer.check(watch, input({ Running = false }), 110, 30), "Paused")
		expect.equal(watch.EndsAt, nil)
		expect.equal(FlightServer.check(watch, input(), 200, 30), "Started") -- a fresh 30 s
		expect.equal(watch.EndsAt, 230)
	end)

	t.test("check: a shop without fuel and no money never saves the ship", function()
		local watch = Flight.newWatch()
		local noFuelSold = input({ Money = 100000 })
		noFuelSold.Cheapest = nil -- (a nil in the overrides table would not override anything)
		expect.equal(FlightServer.check(watch, noFuelSold, 0, 30), "Started")
	end)
end
