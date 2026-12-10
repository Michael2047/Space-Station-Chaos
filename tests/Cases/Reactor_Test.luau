-- Tests for ReplicatedStorage.Shared.Reactor: the reactor simulation and the fuel rod slots.
return function(t)
	local Reactor = require(game:GetService("ReplicatedStorage").Shared.Reactor)
	local expect = t.expect

	-- Small round numbers so the expected values are easy to check by hand.
	local SIM = {
		BaseTemperature = 40,
		StartTemperature = 280,
		HeatPerRod = 4, -- °C per second per working rod at full power
		BaseCooling = 0.03, -- share of the extra heat removed per second (pipes, no valve)
		ValveCooling = 0.03, -- extra while the basement valve is open (after its mini game)
		BasePressure = 100,
		PressurePerDegree = 0.13,
		BaseRadiation = 0.2,
		RadiationPerRod = 0.3,
		OverheatRadiationFrom = 600,
		RadiationPerOverheatDegree = 0.05,
		PowerPerRod = 40, -- MW per working rod at full power
		DefaultPower = 0.5, -- power setting at the start of a round
	}
	local RODS = { SlotCount = 3, BurnSeconds = 100, StartFuel = { 100, 70, 40 }, RackSize = 6 }
	local ROUND = { MeltdownTemperature = 1000, MeltdownPressure = 250 }

	local function stateWith(temperature, fuels)
		local slots = {}
		for i = 1, 3 do
			slots[i] = { Fuel = fuels[i] } -- nil = empty slot
		end
		return { Temperature = temperature, Slots = slots }
	end

	-- newState

	t.test("newState starts at the start temperature with the start rods", function()
		local s = Reactor.newState(SIM, RODS)
		expect.equal(s.Temperature, 280)
		expect.equal(#s.Slots, 3)
		expect.equal(s.Slots[1].Fuel, 100)
		expect.equal(s.Slots[2].Fuel, 70)
		expect.equal(s.Slots[3].Fuel, 40)
	end)

	t.test("newState leaves slots without a start rod empty", function()
		local s = Reactor.newState(SIM, { SlotCount = 3, BurnSeconds = 100, StartFuel = { 100 }, RackSize = 6 })
		expect.equal(s.Slots[1].Fuel, 100)
		expect.equal(s.Slots[2].Fuel, nil)
		expect.equal(s.Slots[3].Fuel, nil)
	end)

	-- slotStatus / activeRods

	t.test("slotStatus tells empty, active and spent apart", function()
		expect.equal(Reactor.slotStatus({ Fuel = nil }), "Empty")
		expect.equal(Reactor.slotStatus({ Fuel = 0.5 }), "Active")
		expect.equal(Reactor.slotStatus({ Fuel = 0 }), "Spent")
	end)

	t.test("activeRods counts only rods with fuel left", function()
		expect.equal(Reactor.activeRods(stateWith(280, { 100, 0, nil })), 1)
		expect.equal(Reactor.activeRods(stateWith(280, { nil, nil, nil })), 0)
		expect.equal(Reactor.activeRods(stateWith(280, { 1, 2, 3 })), 3)
	end)

	-- step: fuel burns, temperature moves toward the balance point

	t.test("step burns fuel of working rods only", function()
		local s = stateWith(280, { 100, 0, nil })
		Reactor.step(s, 10, SIM, RODS)
		expect.near(s.Slots[1].Fuel, 90) -- 100 % in 100 s => 1 % per second
		expect.equal(s.Slots[2].Fuel, 0)
		expect.equal(s.Slots[3].Fuel, nil)
	end)

	t.test("step never burns fuel below zero", function()
		local s = stateWith(280, { 3, 100, 100 })
		Reactor.step(s, 10, SIM, RODS)
		expect.equal(s.Slots[1].Fuel, 0)
	end)

	-- 3 rods at full power, valve closed: balance = 40 + 3*4 / 0.03 = 440 °C
	t.test("step settles at the balance temperature", function()
		local s = stateWith(440, { 100, 100, 100 })
		Reactor.step(s, 1, SIM, RODS)
		expect.near(s.Temperature, 440, 1e-6)
	end)

	t.test("step heats a cold reactor toward the balance, never past it", function()
		local s = stateWith(280, { 100, 100, 100 })
		Reactor.step(s, 5, SIM, RODS)
		expect.truthy(s.Temperature > 280 and s.Temperature < 440)
		Reactor.step(s, 1000, SIM, RODS)
		expect.near(s.Temperature, 440, 0.01)
	end)

	t.test("step cools down to the base temperature without rods", function()
		local s = stateWith(500, { nil, nil, nil })
		Reactor.step(s, 1000, SIM, RODS)
		expect.near(s.Temperature, 40, 0.01)
	end)

	-- A long step must give the same result as many short ones (server ticks can stutter).
	t.test("step is stable for long time steps", function()
		local a = stateWith(280, { 100, 100, 100 })
		local b = stateWith(280, { 100, 100, 100 })
		Reactor.step(a, 2, SIM, RODS)
		for _ = 1, 20 do
			Reactor.step(b, 0.1, SIM, RODS)
		end
		expect.near(a.Temperature, b.Temperature, 1e-6)
	end)

	-- The power setting (control panel, 0..1) scales the heat: 3 rods at 50 %: 40 + 6 / 0.03 = 240 °C
	t.test("step heats less at a lower power setting", function()
		local s = stateWith(240, { 100, 100, 100 })
		s.Power = 0.5
		Reactor.step(s, 1, SIM, RODS)
		expect.near(s.Temperature, 240, 1e-6)
	end)

	t.test("step at power 0 cools down to the base temperature", function()
		local s = stateWith(500, { 100, 100, 100 })
		s.Power = 0
		Reactor.step(s, 1000, SIM, RODS)
		expect.near(s.Temperature, 40, 0.01)
	end)

	-- Fuel burns the same at any power setting (only the heat and the output change).
	t.test("fuel burns at the same speed at any power", function()
		local s = stateWith(280, { 100, nil, nil })
		s.Power = 0.2
		Reactor.step(s, 10, SIM, RODS)
		expect.near(s.Slots[1].Fuel, 90)
	end)

	-- The valve mini game opens the valve for some seconds: cooling 0.03 + 0.03 = 0.06,
	-- 3 rods at full power: balance = 40 + 12 / 0.06 = 240 °C
	t.test("an open valve cools much better", function()
		local s = stateWith(240, { 100, 100, 100 })
		s.ValveSeconds = 30
		Reactor.step(s, 1, SIM, RODS)
		expect.near(s.Temperature, 240, 1e-6)
	end)

	t.test("the valve counts down and closes at 0", function()
		local s = stateWith(280, { 100, 100, 100 })
		s.ValveSeconds = 30
		Reactor.step(s, 10, SIM, RODS)
		expect.near(s.ValveSeconds, 20)
		Reactor.step(s, 100, SIM, RODS)
		expect.equal(s.ValveSeconds, 0)
	end)

	-- A step longer than the valve's time left: cooled only for the time it was open.
	t.test("a valve closing in the middle of a step counts only its open time", function()
		local a = stateWith(700, { 100, 100, 100 })
		a.ValveSeconds = 3
		Reactor.step(a, 10, SIM, RODS)
		local b = stateWith(700, { 100, 100, 100 })
		b.ValveSeconds = 3
		Reactor.step(b, 3, SIM, RODS)
		Reactor.step(b, 7, SIM, RODS)
		expect.near(a.Temperature, b.Temperature, 1e-6)
		expect.near(a.Slots[1].Fuel, b.Slots[1].Fuel, 1e-6)
	end)

	t.test("step without any cooling heats without limit", function()
		local sim = table.clone(SIM)
		sim.BaseCooling = 0
		local s = stateWith(280, { 100, 100, 100 })
		Reactor.step(s, 10, sim, RODS)
		expect.near(s.Temperature, 280 + 3 * 4 * 10)
	end)

	-- setPower: the control panel's slider (the server cleans the value)

	t.test("newState starts at the default power with the valve closed", function()
		local s = Reactor.newState(SIM, RODS)
		expect.equal(s.Power, 0.5)
		expect.equal(s.ValveSeconds, 0)
	end)

	t.test("setPower clamps to 0..1 and rounds to the step", function()
		local s = Reactor.newState(SIM, RODS)
		expect.equal(Reactor.setPower(s, 0.7, 0.1), 0.7)
		expect.equal(s.Power, 0.7)
		expect.near(Reactor.setPower(s, 0.34, 0.1), 0.3)
		expect.equal(Reactor.setPower(s, 5, 0.1), 1)
		expect.equal(Reactor.setPower(s, -1, 0.1), 0)
	end)

	t.test("setPower ignores broken values", function()
		local s = Reactor.newState(SIM, RODS)
		for _, bad in { 0 / 0, math.huge, "0.5", nil, {} } do
			expect.equal(Reactor.setPower(s, bad, 0.1), nil)
			expect.equal(s.Power, 0.5)
		end
	end)

	-- openValve: a won valve mini game adds seconds, up to the maximum

	t.test("openValve adds seconds up to the maximum", function()
		local s = Reactor.newState(SIM, RODS)
		expect.equal(Reactor.openValve(s, 30, 60), 30)
		expect.equal(Reactor.openValve(s, 30, 60), 60)
		expect.equal(Reactor.openValve(s, 30, 60), 60)
	end)

	t.test("openValve ignores broken or negative seconds", function()
		local s = Reactor.newState(SIM, RODS)
		Reactor.openValve(s, 0 / 0, 60)
		Reactor.openValve(s, -10, 60)
		expect.equal(s.ValveSeconds, 0)
	end)

	t.test("step ignores zero, negative and broken time steps", function()
		for _, dt in { 0, -5, 0 / 0 } do
			local s = stateWith(280, { 100, 100, 100 })
			Reactor.step(s, dt, SIM, RODS)
			expect.equal(s.Temperature, 280)
			expect.equal(s.Slots[1].Fuel, 100)
		end
	end)

	-- readings: what the dashboard shows

	t.test("readings at the normal balance", function()
		local r = Reactor.readings(stateWith(440, { 100, 70, 40 }), SIM)
		expect.near(r.Temperature, 440)
		expect.near(r.Pressure, 100 + 0.13 * 400)
		expect.near(r.Radiation, 0.2 + 3 * 0.3)
		expect.near(r.Power, 120)
		expect.near(r.Fuel, (100 + 70 + 40) / 3)
	end)

	t.test("readings: empty and spent rods give no power and count as 0 fuel", function()
		local r = Reactor.readings(stateWith(100, { 60, 0, nil }), SIM)
		expect.near(r.Power, 40)
		expect.near(r.Fuel, 20)
		expect.near(r.Radiation, 0.2 + 0.3)
	end)

	t.test("readings: power and radiation follow the power setting", function()
		local s = stateWith(440, { 100, 100, 100 })
		s.Power = 0.5
		local r = Reactor.readings(s, SIM)
		expect.near(r.Power, 60)
		expect.near(r.Radiation, 0.2 + 3 * 0.3 * 0.5)
		s.Power = 0
		expect.near(Reactor.readings(s, SIM).Power, 0)
	end)

	-- power no longer depends on the temperature, only on the rods and the setting
	t.test("readings: power is the same at any temperature", function()
		expect.near(Reactor.readings(stateWith(900, { 100, 100, 100 }), SIM).Power, 120)
		expect.near(Reactor.readings(stateWith(100, { 100, 100, 100 }), SIM).Power, 120)
	end)

	t.test("readings: radiation jumps when the reactor overheats", function()
		local r = Reactor.readings(stateWith(800, { 100, 100, 100 }), SIM)
		expect.near(r.Radiation, 0.2 + 0.9 + 200 * 0.05)
	end)

	-- meltdownReason

	t.test("meltdownReason is nil for a healthy reactor", function()
		expect.equal(Reactor.meltdownReason({ Temperature = 999, Pressure = 249 }, ROUND), nil)
	end)

	t.test("meltdownReason at the temperature or pressure limit", function()
		expect.equal(Reactor.meltdownReason({ Temperature = 1000, Pressure = 100 }, ROUND), "Temperature")
		expect.equal(Reactor.meltdownReason({ Temperature = 100, Pressure = 250 }, ROUND), "Pressure")
	end)

	-- slotAction: what pressing a slot on the terminal does

	t.test("slotAction: insert into an empty slot only with a rod in hand", function()
		expect.equal(Reactor.slotAction({ Fuel = nil }, true), "Insert")
		expect.equal(Reactor.slotAction({ Fuel = nil }, false), "NeedRod")
	end)

	t.test("slotAction: spent rods are ejected, working rods stay", function()
		expect.equal(Reactor.slotAction({ Fuel = 0 }, false), "Eject")
		expect.equal(Reactor.slotAction({ Fuel = 0 }, true), "Eject")
		expect.equal(Reactor.slotAction({ Fuel = 50 }, true), "Busy")
	end)

	t.test("insertRod fills an empty slot with a fresh rod", function()
		local s = stateWith(280, { nil, 0, 50 })
		expect.truthy(Reactor.insertRod(s, 1))
		expect.equal(s.Slots[1].Fuel, 100)
	end)

	-- Longer-burning fuel (Uranium 238, Plutonium): the rod remembers how much longer it lasts.
	t.test("insertRod with a burn multiplier burns slower", function()
		local s = Reactor.newState(SIM, { SlotCount = 2, StartFuel = {} })
		expect.truthy(Reactor.insertRod(s, 1)) -- basic: lasts BurnSeconds
		expect.truthy(Reactor.insertRod(s, 2, 2)) -- lasts twice as long
		Reactor.step(s, 50, SIM, RODS) -- half of BurnSeconds (100)
		expect.near(s.Slots[1].Fuel :: number, 50, 1e-6)
		expect.near(s.Slots[2].Fuel :: number, 75, 1e-6)
	end)

	-- A rod taken out early goes back in with the fuel it still has, and remembers its type.
	t.test("insertRod with leftover fuel and a fuel type", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = {} })
		expect.truthy(Reactor.insertRod(s, 1, 2, 64, "U238"))
		expect.equal(s.Slots[1].Fuel, 64)
		expect.equal(s.Slots[1].Burn, 2)
		expect.equal(s.Slots[1].FuelType, "U238")
	end)

	t.test("insertRod treats broken leftover fuel as a fresh rod", function()
		local s = Reactor.newState(SIM, { SlotCount = 3, StartFuel = {} })
		Reactor.insertRod(s, 1, 1, 0 / 0)
		Reactor.insertRod(s, 2, 1, 250)
		Reactor.insertRod(s, 3, 1, -5)
		expect.equal(s.Slots[1].Fuel, 100)
		expect.equal(s.Slots[2].Fuel, 100)
		expect.equal(s.Slots[3].Fuel, 100)
	end)

	-- removeRod: E on any occupied slot takes the rod out (also one still burning)

	t.test("removeRod takes out a working rod with its leftover fuel", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = {} })
		Reactor.insertRod(s, 1, 3.5, 80, "Pu239")
		local rod = Reactor.removeRod(s, 1)
		expect.deepEqual(rod, { Fuel = 80, Burn = 3.5, FuelType = "Pu239" })
		expect.equal(Reactor.slotStatus(s.Slots[1]), "Empty")
		expect.equal(s.Slots[1].Burn, nil)
		expect.equal(s.Slots[1].FuelType, nil)
	end)

	t.test("removeRod takes out a spent rod (no fuel left)", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = {} })
		Reactor.insertRod(s, 1)
		s.Slots[1].Fuel = 0
		local rod = Reactor.removeRod(s, 1)
		expect.equal(rod.Fuel, 0)
		expect.equal(Reactor.slotStatus(s.Slots[1]), "Empty")
	end)

	t.test("removeRod of an empty slot or a wrong index is nil", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = {} })
		expect.equal(Reactor.removeRod(s, 1), nil)
		expect.equal(Reactor.removeRod(s, 5), nil)
	end)

	-- Start rods have no fuel type stored: they are basic Uranium 235.
	t.test("removeRod of a start rod says Uranium 235", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = { 70 } })
		local rod = Reactor.removeRod(s, 1)
		expect.equal(rod.FuelType, "U235")
		expect.equal(rod.Burn, 1)
	end)

	-- slotLabel: above each slot, fuel type and % left

	local FUEL_TYPES = {
		U235 = { Short = "U-235" },
		U238 = { Short = "U-238" },
	}

	t.test("slotLabel shows fuel type and percent", function()
		expect.equal(Reactor.slotLabel({ Fuel = 64.4, FuelType = "U238" }, FUEL_TYPES), "U-238  64%")
		expect.equal(Reactor.slotLabel({ Fuel = 100 }, FUEL_TYPES), "U-235  100%") -- start rods are basic
		expect.equal(Reactor.slotLabel({ Fuel = 0.3 }, FUEL_TYPES), "U-235  1%") -- never 0 % while burning
	end)

	t.test("slotLabel for spent and empty slots", function()
		expect.equal(Reactor.slotLabel({ Fuel = 0, FuelType = "U238" }, FUEL_TYPES), "SPENT")
		expect.equal(Reactor.slotLabel({ Fuel = nil }, FUEL_TYPES), "EMPTY")
	end)

	t.test("insertRod treats a broken multiplier as basic fuel", function()
		local s = Reactor.newState(SIM, { SlotCount = 2, StartFuel = {} })
		expect.truthy(Reactor.insertRod(s, 1, 0 / 0))
		expect.truthy(Reactor.insertRod(s, 2, -3))
		Reactor.step(s, 50, SIM, RODS)
		expect.near(s.Slots[1].Fuel :: number, 50, 1e-6)
		expect.near(s.Slots[2].Fuel :: number, 50, 1e-6)
	end)

	-- An ejected rod forgets its fuel type: the slot is free for any rod again.
	t.test("ejectRod clears the burn multiplier", function()
		local s = Reactor.newState(SIM, { SlotCount = 1, StartFuel = {} })
		Reactor.insertRod(s, 1, 3.5)
		expect.equal(s.Slots[1].Burn, 3.5) -- otherwise clearing it below proves nothing
		s.Slots[1].Fuel = 0
		expect.truthy(Reactor.ejectRod(s, 1))
		expect.equal(s.Slots[1].Burn, nil)
	end)

	t.test("insertRod refuses a taken slot or a wrong index", function()
		local s = stateWith(280, { nil, 0, 50 })
		expect.falsy(Reactor.insertRod(s, 2))
		expect.falsy(Reactor.insertRod(s, 3))
		expect.falsy(Reactor.insertRod(s, 4))
		expect.falsy(Reactor.insertRod(s, 0))
		expect.equal(s.Slots[2].Fuel, 0)
		expect.equal(s.Slots[3].Fuel, 50)
	end)

	t.test("ejectRod empties a spent slot only", function()
		local s = stateWith(280, { nil, 0, 50 })
		expect.truthy(Reactor.ejectRod(s, 2))
		expect.equal(s.Slots[2].Fuel, nil)
		expect.falsy(Reactor.ejectRod(s, 3))
		expect.equal(s.Slots[3].Fuel, 50)
		expect.falsy(Reactor.ejectRod(s, 1))
		expect.falsy(Reactor.ejectRod(s, 9))
	end)

	-- Fuel rods are physical items now (Shared.Carry / ItemServer); the rack no longer hands out tools.
	t.test("rackTake is gone with the tool rods", function()
		expect.equal(Reactor.rackTake, nil)
	end)

	-- Basement systems: clogging pipes, daily heat growth, cooling upgrades, pressure buildup. A separate config so the old tests above stay simple.
	local SIM2 = table.clone(SIM)
	SIM2.CloggingPerSecond = 0.01 -- efficiency lost per second
	SIM2.MinEfficiency = 0.6
	SIM2.Difficulty = { DaysPerTier = 3, Tiers = { { Heat = 1 }, { Heat = 1.2 } } } -- Shared.Difficulty
	SIM2.CoolingPerUpgradeLevel = 0.25
	SIM2.PressureBuildupPerSecond = 0.1

	t.test("newState starts with clean pipes and no extra pressure", function()
		local s = Reactor.newState(SIM2, RODS)
		expect.equal(s.Efficiency, 1)
		expect.equal(s.ExtraPressure, 0)
	end)

	t.test("step clogs the pipes over time, down to the minimum", function()
		local s = Reactor.newState(SIM2, RODS)
		Reactor.step(s, 10, SIM2, RODS)
		expect.near(s.Efficiency, 0.9)
		Reactor.step(s, 1000, SIM2, RODS)
		expect.near(s.Efficiency, 0.6)
	end)

	-- 3 rods, pipes at 50 %: balance = 40 + 12 / (0.03 * 0.5) = 840 °C
	t.test("clogged pipes cool worse", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local s = stateWith(840, { 100, 100, 100 })
		s.Efficiency = 0.5
		Reactor.step(s, 1, sim, RODS)
		expect.near(s.Temperature, 840, 1e-6)
	end)

	-- Day 4 (tier 2, Heat 1.2): rods heat 20 % more: balance = 40 + 14.4 / 0.03 = 520 °C
	t.test("rods heat more with the tier of difficulty", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local s = stateWith(520, { 100, 100, 100 })
		Reactor.step(s, 1, sim, RODS, { Day = 4 })
		expect.near(s.Temperature, 520, 1e-6)
	end)

	-- Cooling upgrade level 2: +50 % cooling: balance = 40 + 12 / 0.045
	t.test("cooling upgrades cool better", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local balance = 40 + 12 / 0.045
		local s = stateWith(balance, { 100, 100, 100 })
		Reactor.step(s, 1, sim, RODS, { CoolingLevel = 2 })
		expect.near(s.Temperature, balance, 1e-6)
	end)

	-- Blackout: the cooling pumps run at 50 %: balance = 40 + 12 / (0.03 * 0.5) = 840 °C
	t.test("pumps without power cool worse", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local s = stateWith(840, { 100, 100, 100 })
		Reactor.step(s, 1, sim, RODS, { Pumps = 0.5 })
		expect.near(s.Temperature, 840, 1e-6)
	end)

	t.test("step treats broken pumps as fully working and clamps them to 0..1", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local s = stateWith(440, { 100, 100, 100 })
		Reactor.step(s, 1, sim, RODS, { Pumps = 0 / 0 })
		expect.near(s.Temperature, 440, 1e-6)
		Reactor.step(s, 1, sim, RODS, { Pumps = 5 })
		expect.near(s.Temperature, 440, 1e-6)
	end)

	t.test("step treats a broken day or upgrade level as day 1 / level 0", function()
		local sim = table.clone(SIM2)
		sim.CloggingPerSecond = 0
		local s = stateWith(440, { 100, 100, 100 })
		Reactor.step(s, 1, sim, RODS, { Day = 0 / 0, CoolingLevel = -3 })
		expect.near(s.Temperature, 440, 1e-6)
	end)

	t.test("pressure builds up over time and shows in the readings", function()
		local s = Reactor.newState(SIM2, RODS)
		s.Temperature = 440
		Reactor.step(s, 60, SIM2, RODS)
		expect.near(s.ExtraPressure, 6)
		local r = Reactor.readings(s, SIM2)
		expect.near(r.Pressure, 100 + 0.13 * (s.Temperature - 40) + 6)
	end)

	-- Pressure upgrade: each level makes the buildup 25 % slower (level 2: 0.75^2 = 0.5625)
	t.test("pressure upgrades slow the buildup down", function()
		local sim = table.clone(SIM2)
		sim.PressureSlowdownPerUpgradeLevel = 0.25
		local s = Reactor.newState(sim, RODS)
		Reactor.step(s, 60, sim, RODS, { PressureLevel = 2 })
		expect.near(s.ExtraPressure, 6 * 0.5625)
	end)

	t.test("a broken pressure level counts as level 0", function()
		local sim = table.clone(SIM2)
		sim.PressureSlowdownPerUpgradeLevel = 0.25
		local s = Reactor.newState(sim, RODS)
		Reactor.step(s, 60, sim, RODS, { PressureLevel = 0 / 0 })
		expect.near(s.ExtraPressure, 6)
		Reactor.step(s, 60, sim, RODS, { PressureLevel = -4 })
		expect.near(s.ExtraPressure, 12)
	end)

	-- the training shift raises the pressure for its "release the pressure" step
	t.test("addPressure adds extra pressure; broken or negative amounts add nothing", function()
		local s = Reactor.newState(SIM2, RODS)
		Reactor.addPressure(s, 60)
		expect.near(s.ExtraPressure, 60)
		Reactor.addPressure(s, -10)
		Reactor.addPressure(s, 0 / 0)
		expect.near(s.ExtraPressure, 60)
	end)

	t.test("releasePressure lowers the extra pressure, never below zero", function()
		local s = Reactor.newState(SIM2, RODS)
		s.ExtraPressure = 30
		expect.near(Reactor.releasePressure(s, 20), 20)
		expect.near(s.ExtraPressure, 10)
		expect.near(Reactor.releasePressure(s, 20), 10)
		expect.equal(s.ExtraPressure, 0)
		expect.equal(Reactor.releasePressure(s, 20), 0)
	end)

	-- The pipes are no longer cleaned every morning: only a won coolant minigame cleans them.
	t.test("there is no automatic morning cleaning any more", function()
		expect.equal((Reactor :: any).newDay, nil)
	end)

	t.test("cleanPipes cleans the pipes and keeps everything else", function()
		local s = stateWith(500, { 50, nil, 0 })
		s.Efficiency = 0.6
		s.ExtraPressure = 12
		Reactor.cleanPipes(s)
		expect.equal(s.Efficiency, 1)
		expect.equal(s.ExtraPressure, 12)
		expect.equal(s.Temperature, 500)
		expect.equal(s.Slots[1].Fuel, 50)
	end)

	-- terminalRows: the reactor panel's window (E) shows fuel, radiation and every slot

	local LIMITS = {
		Fuel = { Warning = 30, Danger = 10, BadWhen = "Low" },
		Radiation = { Warning = 5, Danger = 20, BadWhen = "High" },
	}

	t.test("terminalRows: fuel, radiation, then one row per slot", function()
		local s = stateWith(440, { 99.6, 0, nil })
		local rows = Reactor.terminalRows(Reactor.readings(s, SIM), s, LIMITS)
		expect.equal(#rows, 5)
		expect.equal(rows[1].Label, "FUEL")
		expect.equal(rows[1].Text, "33%")
		expect.equal(rows[1].Bar, "###-------")
		expect.equal(rows[1].Level, "Normal")
		expect.equal(rows[2].Label, "RADIATION")
		expect.equal(rows[2].Text, "0.50 mSv/h")
		expect.equal(rows[2].Level, "Normal")
		expect.equal(rows[3].Label, "SLOT 1")
		expect.equal(rows[3].Text, "100%")
		expect.equal(rows[3].Bar, "##########")
		expect.equal(rows[4].Text, "SPENT")
		expect.equal(rows[4].Level, "Warning")
		expect.equal(rows[5].Text, "EMPTY")
		expect.equal(rows[5].Bar, "----------")
		expect.equal(rows[5].Level, "Unknown")
	end)

	t.test("terminalRows: the levels follow the limits (low fuel, high radiation)", function()
		local rows = Reactor.terminalRows({ Fuel = 8, Radiation = 6 } :: any, stateWith(280, { 25, nil, nil }), LIMITS)
		expect.equal(rows[1].Level, "Danger")
		expect.equal(rows[2].Level, "Warning")
		expect.equal(rows[2].Bar, "###-------") -- 6 of 20 (Danger) = 30 %
		expect.equal(rows[3].Level, "Warning")
	end)

	t.test("terminalRows: missing readings show --", function()
		local rows = Reactor.terminalRows({} :: any, stateWith(280, { nil, nil, nil }), LIMITS)
		expect.equal(rows[1].Text, "--")
		expect.equal(rows[2].Text, "--")
		expect.equal(rows[1].Level, "Unknown")
	end)

	-- addHeat: a wrong reactor check (ReactorCheckServer) heats the core

	t.test("addHeat raises the temperature and keeps everything else", function()
		local s = Reactor.newState(SIM, RODS)
		s.ExtraPressure = 7
		Reactor.addHeat(s, 40)
		expect.equal(s.Temperature, SIM.StartTemperature + 40)
		expect.equal(s.ExtraPressure, 7)
		expect.equal(s.Slots[1].Fuel, 100)
	end)

	t.test("addHeat ignores zero, negative and broken amounts", function()
		local s = Reactor.newState(SIM, RODS)
		for _, amount in { 0, -50, 0 / 0, math.huge, nil :: any, "40" :: any } do
			Reactor.addHeat(s, amount)
		end
		expect.equal(s.Temperature, SIM.StartTemperature)
	end)
end
