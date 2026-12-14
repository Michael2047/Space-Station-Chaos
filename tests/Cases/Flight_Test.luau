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
	-- planets on the route (user, 2026-12-10): honest km, each milestone passed speeds the ship up
	-- (gravity assist: KmPerMJ of the last planet passed), a notice when passing, "NEXT:" on the HUD

	local ROUTE = {
		KmPerMJ = 10,
		Planets = {
			{ Name = "Moon", Distance = 1000, KmPerMJ = 100 },
			{ Name = "Mars", Distance = 50000, KmPerMJ = 250 },
			{ Name = "Jupiter", Distance = 1000000, KmPerMJ = 250 }, -- no speed-up here
		},
	}

	t.test("formatDistance shortens trillions", function()
		expect.equal(Flight.formatDistance(4e13), "40.00T km")
		expect.equal(Flight.formatDistance(1.239e12), "1.23T km")
	end)

	t.test("speed: the start speed before the first planet, then the last planet passed", function()
		expect.equal(Flight.speed(0, ROUTE), 10)
		expect.equal(Flight.speed(999, ROUTE), 10)
		expect.equal(Flight.speed(1000, ROUTE), 100) -- reached counts as passed
		expect.equal(Flight.speed(49999, ROUTE), 100)
		expect.equal(Flight.speed(2e6, ROUTE), 250)
	end)

	t.test("speed: no planets or broken input give the start speed; broken entries are skipped", function()
		expect.equal(Flight.speed(5000, { KmPerMJ = 10 }), 10)
		expect.equal(Flight.speed(nil, ROUTE), 10)
		expect.equal(Flight.speed(0 / 0, ROUTE), 10)
		local broken = { KmPerMJ = 10, Planets = { { Name = "Moon", Distance = 1000, KmPerMJ = -5 }, "junk", { Distance = 2000, KmPerMJ = 50 } } }
		expect.equal(Flight.speed(5000, broken), 10) -- a bad speed keeps the one before; no name = no planet
		expect.equal(Flight.speed(5000, nil), 0)
	end)

	t.test("kmFromEnergy at a distance uses the speed there", function()
		expect.equal(Flight.kmFromEnergy(10, ROUTE, 0), 100)
		expect.equal(Flight.kmFromEnergy(10, ROUTE, 1500), 1000)
		expect.equal(Flight.kmFromEnergy(10, ROUTE), 100) -- no distance: the start speed
	end)

	t.test("addEnergy flies at the speed of the last planet passed", function()
		local state = Flight.newState()
		expect.equal(Flight.addEnergy(state, 100, ROUTE), 1000) -- 0 -> 1000 at the start speed
		expect.equal(Flight.addEnergy(state, 1, ROUTE), 100) -- the Moon is passed: x10
		expect.equal(state.Distance, 1100)
	end)

	-- planKm: the cycle's plan in honest km: what is really flown + the energy still missing at the
	-- speed here (passing a planet never rewrites the km already flown)
	t.test("planKm: flown this cycle + the missing energy at the speed here", function()
		local state = Flight.newState()
		expect.equal(Flight.planKm(state, 0, 350, ROUTE), 3500)
		Flight.addEnergy(state, 100, ROUTE) -- 1000 km: at the Moon, x10 from here
		expect.equal(Flight.planKm(state, 100, 350, ROUTE), 26000) -- 1000 + 250 x 100
	end)

	t.test("planKm: a met quota keeps the plan it was met with", function()
		expect.equal(Flight.planKm({ Distance = 5000, CycleDistance = 5000, PlanKm = 3500 }, 400, 350, ROUTE), 3500)
		expect.equal(Flight.planKm({ Distance = 5000, CycleDistance = 5000 }, 400, 350, ROUTE), 5000) -- never above the flown
	end)

	t.test("planKm: no float noise in the shown plan, broken values are 0", function()
		local state = Flight.newState()
		for _ = 1, 1000 do
			Flight.addEnergy(state, 0.1, { KmPerMJ = 10 })
		end
		expect.equal(Flight.formatDistance(Flight.planKm(state, 100, 35000, { KmPerMJ = 10 })), "350,000 km")
		expect.equal(Flight.planKm(Flight.newState(), 0 / 0, 350, ROUTE), 3500)
		expect.equal(Flight.planKm(Flight.newState(), 0, nil, ROUTE), 0)
	end)

	t.test("startCycle forgets the plan of the cycle before", function()
		local state = { Distance = 5000, CycleDistance = 5000, PlanKm = 3500 }
		Flight.startCycle(state)
		expect.equal(state.PlanKm, nil)
	end)

	t.test("passedBetween: the planets in (before, after], in route order", function()
		local names = function(list)
			local out = {}
			for _, p in list do
				table.insert(out, p.Name)
			end
			return out
		end
		expect.deepEqual(names(Flight.passedBetween(0, 1000, ROUTE)), { "Moon" })
		expect.deepEqual(names(Flight.passedBetween(1000, 1001, ROUTE)), {})
		expect.deepEqual(names(Flight.passedBetween(500, 2e6, ROUTE)), { "Moon", "Mars", "Jupiter" })
		expect.deepEqual(names(Flight.passedBetween(2000, 1000, ROUTE)), {})
		expect.deepEqual(names(Flight.passedBetween(nil, 1000, ROUTE)), {})
		expect.deepEqual(names(Flight.passedBetween(0, 1000, nil)), {})
	end)

	t.test("nextPlanet: the first planet not reached yet, nil past the last", function()
		expect.equal((Flight.nextPlanet(0, ROUTE) :: any).Name, "Moon")
		expect.equal((Flight.nextPlanet(1000, ROUTE) :: any).Name, "Mars")
		expect.equal(Flight.nextPlanet(1e6, ROUTE), nil)
		expect.equal((Flight.nextPlanet(nil, ROUTE) :: any).Name, "Moon")
		expect.equal(Flight.nextPlanet(0, { KmPerMJ = 10 }), nil)
	end)

	t.test("nextText: NEXT, the planet and how far it is; nil past the last", function()
		expect.equal(Flight.nextText(1500, ROUTE), "NEXT: MARS 48,500 km")
		expect.equal(Flight.nextText(0, ROUTE), "NEXT: MOON 1,000 km")
		expect.equal(Flight.nextText(1e6, ROUTE), nil)
	end)

	t.test("flybyTexts: one notice per planet passed, with the speed-up", function()
		expect.deepEqual(Flight.flybyTexts(900, 1100, ROUTE), { "Moon passed! Speed x10" })
		expect.deepEqual(Flight.flybyTexts(900, 2e6, ROUTE), { "Moon passed! Speed x10", "Mars passed! Speed x2.5", "Jupiter passed!" })
		expect.deepEqual(Flight.flybyTexts(1100, 1200, ROUTE), {})
		expect.deepEqual(Flight.flybyTexts(nil, nil, ROUTE), {})
	end)

	t.test("multiplierText: one decimal below 10, whole numbers above", function()
		expect.equal(Flight.multiplierText(10, 600), "x60")
		expect.equal(Flight.multiplierText(600, 1100), "x1.8")
		expect.equal(Flight.multiplierText(100, 250), "x2.5")
		expect.equal(Flight.multiplierText(100, 100), nil)
		expect.equal(Flight.multiplierText(100, 50), nil)
		expect.equal(Flight.multiplierText(0, 50), nil)
	end)

	t.test("routeText: the planets passed this cycle and the next one", function()
		expect.equal(Flight.routeText(1500, 1000, ROUTE), "Passed: Moon · Next: Mars in 48,500 km")
		expect.equal(Flight.routeText(60000, 59500, ROUTE), "Passed: Moon, Mars · Next: Jupiter in 940,000 km")
		expect.equal(Flight.routeText(500, 500, ROUTE), "Next: Moon in 500 km")
		expect.equal(Flight.routeText(2e6, 1.5e6, ROUTE), "Passed: Jupiter · Every milestone passed")
		expect.equal(Flight.routeText(3e6, 1, ROUTE), "Every milestone passed")
	end)

	t.test("routeText: nil without a route or with a broken distance", function()
		expect.equal(Flight.routeText(1500, 1000, { KmPerMJ = 10 }), nil)
		expect.equal(Flight.routeText(nil, 1000, ROUTE), nil)
		expect.equal(Flight.routeText(1500, nil, ROUTE), "Next: Mars in 48,500 km") -- no cycle distance: nothing passed shown
	end)

	t.test("hudView: the next planet line with a route, none without", function()
		expect.equal(Flight.hudView(1500, nil, 0, ROUTE).Next, "NEXT: MARS 48,500 km")
		expect.equal(Flight.hudView(1500, nil, 0).Next, nil)
		expect.equal(Flight.hudView(2e6, nil, 0, ROUTE).Next, nil)
	end)
end
