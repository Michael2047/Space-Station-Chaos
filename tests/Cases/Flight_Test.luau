-- Tests for ReplicatedStorage.Shared.Flight: engine energy -> distance from Earth, the HUD texts
-- and the "out of fuel" ending.
return function(t)
	local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
	local expect = t.expect

	local CFG = { KmPerMJ = 10 }

	-- kmFromEnergy: how far the ship gets for the engine's energy

	t.test("kmFromEnergy converts MJ to km", function()
		expect.equal(Flight.kmFromEnergy(35000, CFG), 350000)
		expect.equal(Flight.kmFromEnergy(0, CFG), 0)
		expect.near(Flight.kmFromEnergy(0.5, CFG), 5)
	end)

	t.test("kmFromEnergy gives 0 for broken or negative energy", function()
		expect.equal(Flight.kmFromEnergy(-10, CFG), 0)
		expect.equal(Flight.kmFromEnergy(nil, CFG), 0)
		expect.equal(Flight.kmFromEnergy("12", CFG), 0)
		expect.equal(Flight.kmFromEnergy(0 / 0, CFG), 0)
		expect.equal(Flight.kmFromEnergy(math.huge, CFG), 0)
	end)

	t.test("kmFromEnergy gives 0 for a broken config", function()
		expect.equal(Flight.kmFromEnergy(100, {}), 0)
		expect.equal(Flight.kmFromEnergy(100, { KmPerMJ = -1 }), 0)
		expect.equal(Flight.kmFromEnergy(100, nil), 0)
	end)

	-- newState / addEnergy: the ship's distance over a mission

	t.test("newState starts at Earth", function()
		local state = Flight.newState()
		expect.equal(state.Distance, 0)
		expect.equal(state.CycleDistance, 0)
	end)

	t.test("addEnergy moves the ship and returns the km added", function()
		local state = Flight.newState()
		expect.equal(Flight.addEnergy(state, 100, CFG), 1000)
		expect.equal(Flight.addEnergy(state, 50, CFG), 500)
		expect.equal(state.Distance, 1500)
		expect.equal(state.CycleDistance, 1500)
	end)

	t.test("addEnergy never moves the ship back", function()
		local state = Flight.newState()
		Flight.addEnergy(state, 100, CFG)
		expect.equal(Flight.addEnergy(state, -500, CFG), 0)
		expect.equal(Flight.addEnergy(state, nil, CFG), 0)
		expect.equal(state.Distance, 1000)
	end)

	t.test("startCycle resets only the cycle's distance", function()
		local state = Flight.newState()
		Flight.addEnergy(state, 100, CFG)
		Flight.startCycle(state)
		expect.equal(state.CycleDistance, 0)
		expect.equal(state.Distance, 1000)
		Flight.addEnergy(state, 10, CFG)
		expect.equal(state.CycleDistance, 100)
		expect.equal(state.Distance, 1100)
	end)

	-- formatDistance: what the HUD and the end screen show

	t.test("formatDistance groups thousands", function()
		expect.equal(Flight.formatDistance(0), "0 km")
		expect.equal(Flight.formatDistance(999), "999 km")
		expect.equal(Flight.formatDistance(1000), "1,000 km")
		expect.equal(Flight.formatDistance(350000), "350,000 km")
		expect.equal(Flight.formatDistance(999999.4), "999,999 km")
	end)

	t.test("formatDistance rounds down to whole km", function()
		expect.equal(Flight.formatDistance(12.9), "12 km")
	end)

	t.test("formatDistance shortens millions", function()
		expect.equal(Flight.formatDistance(1000000), "1.00M km")
		expect.equal(Flight.formatDistance(12345678), "12.34M km")
		expect.equal(Flight.formatDistance(999999999), "999.99M km")
	end)

	t.test("formatDistance shortens billions", function()
		expect.equal(Flight.formatDistance(1000000000), "1.00B km")
		expect.equal(Flight.formatDistance(2500000000), "2.50B km")
	end)

	t.test("formatDistance tolerates broken values", function()
		expect.equal(Flight.formatDistance(nil), "0 km")
		expect.equal(Flight.formatDistance(-5), "0 km")
		expect.equal(Flight.formatDistance(0 / 0), "0 km")
		expect.equal(Flight.formatDistance(math.huge), "0 km")
	end)

	-- cheapestFuelPrice: the cheapest fuel in the shop's catalog

	local CATALOG = {
		{ Id = "Small", Section = "Fuel", Price = 60 },
		{ Id = "Food", Section = "Food", Price = 10 },
		{ Id = "Big", Section = "Fuel", Price = 110 },
	}

	t.test("cheapestFuelPrice picks the cheapest fuel only", function()
		expect.equal(Flight.cheapestFuelPrice(CATALOG), 60)
	end)

	t.test("cheapestFuelPrice is nil without fuel in the catalog", function()
		expect.equal(Flight.cheapestFuelPrice({ { Section = "Food", Price = 10 } }), nil)
		expect.equal(Flight.cheapestFuelPrice({}), nil)
		expect.equal(Flight.cheapestFuelPrice(nil), nil)
	end)

	t.test("cheapestFuelPrice skips broken prices", function()
		expect.equal(Flight.cheapestFuelPrice({
			{ Section = "Fuel", Price = -5 },
			{ Section = "Fuel", Price = "cheap" },
			{ Section = "Fuel", Price = 0 / 0 },
			{ Section = "Fuel", Price = 90 },
		}), 90)
	end)

	-- isOutOfFuel: the mission ends when the ship can never move again

	local WORKING = { { Fuel = 40 }, { Fuel = 0 }, {} }
	local SPENT = { { Fuel = 0 }, { Fuel = 0 }, {} }

	t.test("isOutOfFuel is false while a cell still burns", function()
		expect.falsy(Flight.isOutOfFuel(WORKING, 0, 0, 60))
	end)

	t.test("isOutOfFuel is false with a spare cell on board", function()
		expect.falsy(Flight.isOutOfFuel(SPENT, 1, 0, 60))
	end)

	t.test("isOutOfFuel is false when the team can buy a cell", function()
		expect.falsy(Flight.isOutOfFuel(SPENT, 0, 60, 60))
		expect.falsy(Flight.isOutOfFuel(SPENT, 0, 500, 60))
	end)

	t.test("isOutOfFuel is true with no fuel, no spares and too little money", function()
		expect.truthy(Flight.isOutOfFuel(SPENT, 0, 59, 60))
		expect.truthy(Flight.isOutOfFuel({}, 0, 0, 60))
	end)

	t.test("isOutOfFuel counts a shop without fuel as no way to buy", function()
		expect.truthy(Flight.isOutOfFuel(SPENT, 0, 10000, nil))
	end)

	t.test("isOutOfFuel tolerates broken input", function()
		expect.truthy(Flight.isOutOfFuel(nil, nil, nil, 60))
		expect.truthy(Flight.isOutOfFuel({ { Fuel = 0 / 0 } }, -1, 0 / 0, 60))
		expect.falsy(Flight.isOutOfFuel({ { Fuel = 0.01 } }, nil, nil, nil))
	end)

	-- progressText: the cycle's plan in the task list (user, 2026-12-10: "Fly the cycle's distance")

	t.test("progressText: flown / plan in km", function()
		expect.equal(Flight.progressText(120000, 350000), "120,000 / 350,000 km")
		expect.equal(Flight.progressText(0, 350000), "0 / 350,000 km")
	end)

	t.test("progressText: millions keep one unit at the end", function()
		expect.equal(Flight.progressText(1200000, 2000000), "1.20M / 2.00M km")
	end)

	t.test("progressText tolerates broken values", function()
		expect.equal(Flight.progressText(nil, 0 / 0), "0 / 0 km")
		expect.equal(Flight.progressText(-5, 1000), "0 / 1,000 km")
	end)

	-- hudText: the line under the team's money (user, 2026-12-10)

	t.test("hudText: EARTH and the distance", function()
		expect.equal(Flight.hudText(1234567), "EARTH 1.23M km")
		expect.equal(Flight.hudText(350000), "EARTH 350,000 km")
		expect.equal(Flight.hudText(nil), "EARTH 0 km")
	end)

	-- the out-of-fuel countdown (user, 2026-12-10: a warning and 30 s, then the mission is lost)

	t.test("outOfFuelText: OUT OF FUEL and the time left as M:SS, rounded up", function()
		expect.equal(Flight.outOfFuelText(23), "OUT OF FUEL 0:23")
		expect.equal(Flight.outOfFuelText(22.1), "OUT OF FUEL 0:23")
		expect.equal(Flight.outOfFuelText(75), "OUT OF FUEL 1:15")
		expect.equal(Flight.outOfFuelText(0), "OUT OF FUEL 0:00")
	end)

	t.test("outOfFuelText: past the end or broken shows 0:00", function()
		expect.equal(Flight.outOfFuelText(-4), "OUT OF FUEL 0:00")
		expect.equal(Flight.outOfFuelText(nil), "OUT OF FUEL 0:00")
		expect.equal(Flight.outOfFuelText(0 / 0), "OUT OF FUEL 0:00")
	end)

	t.test("noticeText and cancelText", function()
		expect.equal(Flight.noticeText(30), "Out of fuel! Buy or find a fuel cell within 30 s")
		expect.equal(Flight.noticeText(12.4), "Out of fuel! Buy or find a fuel cell within 13 s")
		expect.equal(Flight.cancelText(), "Fuel found: the ship flies on")
	end)

	t.test("hudView: the distance, and the warning only while the countdown runs", function()
		local view = Flight.hudView(350000, nil, 100)
		expect.equal(view.Distance, "EARTH 350,000 km")
		expect.equal(view.Warning, nil)
		local counting = Flight.hudView(350000, 130, 107)
		expect.equal(counting.Warning, "OUT OF FUEL 0:23")
		expect.equal(Flight.hudView(nil, "soon", 0).Warning, nil) -- a broken attribute: no warning
	end)

	-- watchStep: the countdown on the server, one check at a time

	t.test("watchStep: out of fuel starts the countdown once", function()
		local watch = Flight.newWatch()
		expect.equal(watch.EndsAt, nil)
		expect.equal(Flight.watchStep(watch, true, 100, 30), "Started")
		expect.equal(watch.EndsAt, 130)
		expect.equal(Flight.watchStep(watch, true, 110, 30), nil) -- still counting, the end does not move
		expect.equal(watch.EndsAt, 130)
	end)

	t.test("watchStep: fuel found cancels the countdown", function()
		local watch = Flight.newWatch()
		Flight.watchStep(watch, true, 100, 30)
		expect.equal(Flight.watchStep(watch, false, 120, 30), "Cancelled")
		expect.equal(watch.EndsAt, nil)
		expect.equal(Flight.watchStep(watch, false, 121, 30), nil) -- nothing to cancel
		expect.equal(Flight.watchStep(watch, true, 200, 30), "Started") -- a new countdown from the start
		expect.equal(watch.EndsAt, 230)
	end)

	t.test("watchStep: the countdown runs out at its end", function()
		local watch = Flight.newWatch()
		Flight.watchStep(watch, true, 100, 30)
		expect.equal(Flight.watchStep(watch, true, 129.9, 30), nil)
		expect.equal(Flight.watchStep(watch, true, 130, 30), "Expired")
		expect.equal(watch.EndsAt, nil)
	end)

	t.test("watchStep: broken seconds count as no time at all", function()
		local watch = Flight.newWatch()
		expect.equal(Flight.watchStep(watch, true, 100, nil), "Started")
		expect.equal(watch.EndsAt, 100)
		expect.equal(Flight.watchStep(watch, true, 100, nil), "Expired")
		local negative = Flight.newWatch()
		Flight.watchStep(negative, true, 50, -10)
		expect.equal(negative.EndsAt, 50)
	end)

	-- isFuelItem: a catalog id that is fuel (an order or a delivery box carrying it counts as a spare)

	t.test("isFuelItem: only ids of the Fuel section", function()
		expect.truthy(Flight.isFuelItem("Small", CATALOG))
		expect.truthy(Flight.isFuelItem("Big", CATALOG))
		expect.falsy(Flight.isFuelItem("Food", CATALOG))
		expect.falsy(Flight.isFuelItem("Nope", CATALOG))
		expect.falsy(Flight.isFuelItem(nil, CATALOG))
		expect.falsy(Flight.isFuelItem("Small", nil))
	end)
end
