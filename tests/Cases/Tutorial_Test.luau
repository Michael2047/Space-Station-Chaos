-- Tests for ReplicatedStorage.Shared.Tutorial: the training shift (decided 2026-11-29). Chosen in the
-- lobby, played alone on the station in a safe mode. Steps come from Config.Tutorial.Steps; each
-- waits for an event, may set something up first (Setup: a breakdown, high pressure, ...) and has a
-- Target the glowing floor arrows lead to.
return function(t)
	local Tutorial = require(game:GetService("ReplicatedStorage").Shared.Tutorial)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	local STEPS = {
		{ Id = "Welcome", Text = "Welcome", Until = "Next" },
		{ Id = "Check", Text = "Check the reactor", Until = "Task:CheckReactor", Target = "ControlRoom.ReactorMonitor" },
		{ Id = "Valve", Text = "Open the valve", Until = "Valve", Target = "Rooms.EngineeringDeck.Props.Valve1" },
		{ Id = "Rod", Text = "Take a rod", Until = "HoldRod", Target = "Rooms.EngineRoom.Props.FuelRodRack" },
		{ Id = "Wash", Text = "Wash", Until = "Washed", Setup = "Irradiate", Target = "Rooms.Decontamination.Props.Showers" },
		{ Id = "Blackout", Text = "Breaker", Until = "BlackoutFixed", Setup = "Blackout", Target = "Incident:Blackout" },
	}

	local function seen(overrides: { [string]: any }?)
		local s: { [string]: any } = { DoneTasks = {}, HoldingRod = false, SuitOn = false, Body = 0, Blackout = false }
		for k, v in overrides or {} do
			s[k] = v
		end
		return s
	end

	-- moving on

	t.test("advance moves on when the step's event happens", function()
		expect.equal(Tutorial.advance(1, "Next", STEPS), 2)
		expect.equal(Tutorial.advance(2, "Task:CheckReactor", STEPS), 3)
		expect.equal(Tutorial.advance(3, "Valve", STEPS), 4)
	end)

	t.test("advance ignores other events; NEXT can't skip a real action", function()
		expect.equal(Tutorial.advance(2, "Next", STEPS), 2)
		expect.equal(Tutorial.advance(2, "Task:InspectCameras", STEPS), 2)
		expect.equal(Tutorial.advance(3, nil, STEPS), 3)
	end)

	t.test("advance past the end stays finished", function()
		expect.equal(Tutorial.advance(7, "Next", STEPS), 7)
		expect.truthy(Tutorial.isFinished(7, STEPS))
		expect.falsy(Tutorial.isFinished(6, STEPS))
	end)

	-- steps done by what the server sees right now

	t.test("isSatisfied: a done task, holding a rod", function()
		expect.truthy(Tutorial.isSatisfied(STEPS[2], seen({ DoneTasks = { CheckReactor = true } })))
		expect.falsy(Tutorial.isSatisfied(STEPS[2], seen()))
		expect.truthy(Tutorial.isSatisfied(STEPS[4], seen({ HoldingRod = true })))
	end)

	t.test("isSatisfied: washed = no radiation on the body, blackout fixed = the lights are on", function()
		expect.truthy(Tutorial.isSatisfied(STEPS[5], seen({ Body = 0 })))
		expect.falsy(Tutorial.isSatisfied(STEPS[5], seen({ Body = 40 })))
		local unknown = seen()
		unknown.Body = nil -- (a nil in the overrides table would not override anything)
		expect.falsy(Tutorial.isSatisfied(STEPS[5], unknown))
		expect.truthy(Tutorial.isSatisfied(STEPS[6], seen({ Blackout = false })))
		expect.falsy(Tutorial.isSatisfied(STEPS[6], seen({ Blackout = true })))
	end)

	t.test("isSatisfied: NEXT and one-off events are never done by themselves", function()
		expect.falsy(Tutorial.isSatisfied(STEPS[1], seen()))
		expect.falsy(Tutorial.isSatisfied(STEPS[3], seen()))
		expect.falsy(Tutorial.isSatisfied(nil, seen()))
	end)

	t.test("isSatisfied: SuitOn", function()
		local step = { Id = "Suit", Text = "Suit", Until = "SuitOn" }
		expect.truthy(Tutorial.isSatisfied(step, seen({ SuitOn = true })))
		expect.falsy(Tutorial.isSatisfied(step, seen()))
	end)

	-- a step with a Setup is checked only after its setup ran (Washed is true before Irradiate)
	t.test("needsSetup", function()
		expect.truthy(Tutorial.needsSetup(STEPS[5]))
		expect.falsy(Tutorial.needsSetup(STEPS[2]))
		expect.falsy(Tutorial.needsSetup(nil))
	end)

	t.test("doneTasks reads the HUD task list", function()
		local done = Tutorial.doneTasks({
			{ Id = "CheckReactor", Done = true },
			{ Id = "SellWaste", Done = false },
			{ Done = true },
		})
		expect.truthy(done.CheckReactor)
		expect.falsy(done.SellWaste)
	end)

	-- where the arrows lead

	local INCIDENTS = {
		{ Attribute = "Blackout", IndexAttribute = "TrippedBreaker", Targets = { "Breaker1", "Breaker2" } },
		{ Attribute = "ServerFault", IndexAttribute = "BrokenServer", Targets = { "Server1", "Server2", "Server3" } },
	}

	t.test("targetPath: a map path as it is", function()
		expect.equal(Tutorial.targetPath(STEPS[2], {}, INCIDENTS), "ControlRoom.ReactorMonitor")
	end)

	t.test("targetPath: an incident picks the broken one by its index", function()
		expect.equal(Tutorial.targetPath(STEPS[6], { TrippedBreaker = 2 }, INCIDENTS), "Breaker2")
		local server = { Id = "S", Text = "", Until = "Task:RepairServer", Target = "Incident:ServerFault" }
		expect.equal(Tutorial.targetPath(server, { BrokenServer = 3 }, INCIDENTS), "Server3")
	end)

	t.test("targetPath: an incident without a valid index takes the first one", function()
		expect.equal(Tutorial.targetPath(STEPS[6], { TrippedBreaker = 9 }, INCIDENTS), "Breaker1")
		expect.equal(Tutorial.targetPath(STEPS[6], {}, INCIDENTS), "Breaker1")
	end)

	t.test("targetPath: no target, unknown incident", function()
		expect.equal(Tutorial.targetPath(STEPS[1], {}, INCIDENTS), nil)
		local bad = { Id = "X", Text = "", Until = "Next", Target = "Incident:Fire" }
		expect.equal(Tutorial.targetPath(bad, {}, INCIDENTS), nil)
	end)

	-- the UI tour (user, 2026-12-07): steps with Areas highlight parts of the HUD; BACK goes to the
	-- previous tour step, never out of the tour

	local TOUR = {
		{ Id = "Welcome", Title = "WELCOME", Text = "Hi", Until = "Next", Areas = {} },
		{ Id = "Tasks", Title = "TASKS", Text = "Tasks", Until = "Next", Areas = { "Tasks" } },
		{ Id = "Money", Title = "MONEY", Text = "Money", Until = "Next", Areas = { "Money" } },
		{ Id = "Check", Text = "Check the reactor", Until = "Task:CheckReactor", Target = "ControlRoom.ReactorMonitor" },
	}

	t.test("isTour: a step with Areas", function()
		expect.truthy(Tutorial.isTour(TOUR[1]))
		expect.truthy(Tutorial.isTour(TOUR[2]))
		expect.falsy(Tutorial.isTour(TOUR[4]))
		expect.falsy(Tutorial.isTour(nil))
	end)

	t.test("back goes to the previous tour step", function()
		expect.equal(Tutorial.back(3, TOUR), 2)
		expect.equal(Tutorial.back(2, TOUR), 1)
	end)

	t.test("back stays on the first step and outside the tour", function()
		expect.equal(Tutorial.back(1, TOUR), 1)
		expect.equal(Tutorial.back(4, TOUR), 4) -- a mission: no way back into the tour
		expect.equal(Tutorial.back(9, TOUR), 9)
	end)

	t.test("tourPage: number of a tour step among the tour steps", function()
		local page, pages = Tutorial.tourPage(2, TOUR)
		expect.equal(page, 2)
		expect.equal(pages, 3)
		expect.equal((Tutorial.tourPage(4, TOUR)), nil)
	end)

	-- Reach: the player came close to the step's target (the server checks the distance)
	t.test("isSatisfied: Reach when near the target", function()
		local step = { Id = "Go", Text = "Go", Until = "Reach", Target = "ControlRoom.ReactorNormsPoster" }
		expect.truthy(Tutorial.isSatisfied(step, seen({ NearTarget = true })))
		expect.falsy(Tutorial.isSatisfied(step, seen({ NearTarget = false })))
		expect.falsy(Tutorial.isSatisfied(step, seen()))
	end)

	t.test("isNear: within the distance, on any floor height difference counted", function()
		expect.truthy(Tutorial.isNear(Vector3.new(0, 0, 0), Vector3.new(3, 4, 0), 5))
		expect.falsy(Tutorial.isNear(Vector3.new(0, 0, 0), Vector3.new(3, 4, 0.1), 5))
		expect.falsy(Tutorial.isNear(nil, Vector3.zero, 5))
		expect.falsy(Tutorial.isNear(Vector3.zero, nil, 5))
	end)

	-- outlines: a step's Look is one map path or a list of them; "Tag:<name>" is an object made
	-- during the game (the box of trash), found by its CollectionService tag

	t.test("lookPaths: none, one path, a list", function()
		expect.equal(#Tutorial.lookPaths(nil), 0)
		expect.equal(#Tutorial.lookPaths({ Id = "A", Text = "", Until = "Next" }), 0)
		expect.equal(table.concat(Tutorial.lookPaths({ Id = "A", Text = "", Until = "Next", Look = "A.B" }), ","), "A.B")
		local both = { Id = "A", Text = "", Until = "Next", Look = { "A.B", "Tag:Box" } }
		expect.equal(table.concat(Tutorial.lookPaths(both :: any), ","), "A.B,Tag:Box")
	end)

	t.test("lookTag: the tag of a Tag: look, nil for a map path", function()
		expect.equal(Tutorial.lookTag("Tag:TutorialWaste"), "TutorialWaste")
		expect.equal(Tutorial.lookTag("Rooms.A.B"), nil)
		expect.equal(Tutorial.lookTag("Tag:"), nil)
		expect.equal(Tutorial.lookTag(nil), nil)
	end)

	-- the order mission: done when one order has every wanted kind (any fuel rod counts)
	t.test("orderCovers: the order has every wanted item kind", function()
		local catalog = Config.Shop.Catalog
		local kinds = { "HazmatSuit", "FuelRod" }
		expect.truthy(Tutorial.orderCovers({ "HazmatSuit", "U235" }, catalog, kinds))
		expect.truthy(Tutorial.orderCovers({ "Pu239", "Banana", "HazmatSuit" }, catalog, kinds))
		expect.falsy(Tutorial.orderCovers({ "HazmatSuit" }, catalog, kinds))
		expect.falsy(Tutorial.orderCovers({ "U235", "U238" }, catalog, kinds))
		expect.falsy(Tutorial.orderCovers({}, catalog, kinds))
		expect.falsy(Tutorial.orderCovers({ "Nope" }, catalog, kinds))
		expect.falsy(Tutorial.orderCovers(nil :: any, catalog, kinds))
	end)

	-- what the shop window lights up on the order step: the step's Buy ids whose kind is not in the
	-- cart yet (any fuel rod in the cart is enough for the rod)
	t.test("shopHints: the Buy items whose kind is not in the cart yet", function()
		local catalog = Config.Shop.Catalog
		local step = { Id = "O", Text = "", Until = "Ordered", Buy = { "HazmatSuit", "U235" } }
		local function ids(set)
			local list = {}
			for id in set do
				table.insert(list, id)
			end
			table.sort(list)
			return table.concat(list, ",")
		end
		expect.equal(ids(Tutorial.shopHints(step :: any, {}, catalog)), "HazmatSuit,U235")
		expect.equal(ids(Tutorial.shopHints(step :: any, { HazmatSuit = 1 }, catalog)), "U235")
		expect.equal(ids(Tutorial.shopHints(step :: any, { Pu239 = 1 }, catalog)), "HazmatSuit")
		expect.equal(ids(Tutorial.shopHints(step :: any, { HazmatSuit = 1, U238 = 2 }, catalog)), "")
		expect.equal(ids(Tutorial.shopHints({ Id = "X", Text = "", Until = "Next" }, {}, catalog)), "")
		expect.equal(ids(Tutorial.shopHints(nil, {}, catalog)), "")
	end)

	-- a rod put on the rack is a tutorial event only: no MVP points, no day task
	t.test("Racked gives no MVP points and finishes no task", function()
		local Mvp = require(game:GetService("ReplicatedStorage").Shared.Mvp)
		local DayTasks = require(game:GetService("ReplicatedStorage").Shared.DayTasks)
		expect.equal(Mvp.pointsFor("Racked", Config.Mvp), 0)
		expect.equal(DayTasks.forAction(Config.Tasks.ActionTasks, "Racked"), nil)
	end)

	-- texts

	t.test("progressText and waitsForNext", function()
		expect.equal(Tutorial.progressText(2, 16), "TRAINING 2/16")
		expect.truthy(Tutorial.waitsForNext(STEPS[1]))
		expect.falsy(Tutorial.waitsForNext(STEPS[2]))
		expect.falsy(Tutorial.waitsForNext(nil))
	end)

	t.test("isKnownEvent / isKnownSetup", function()
		for _, e in { "Next", "Valve", "Pressure", "Rod", "Sealed", "Sold", "DayEnd", "HoldRod", "SuitOn", "Washed", "BlackoutFixed", "Reach", "Task:CheckReactor", "Ordered", "Racked" } do
			expect.truthy(Tutorial.isKnownEvent(e))
		end
		expect.falsy(Tutorial.isKnownEvent("Task:"))
		expect.falsy(Tutorial.isKnownEvent("Dance"))
		for _, s in { "HighPressure", "Irradiate", "SpawnWaste", "BreakWiring", "Blackout", "OpenBeds", "OrderMoney" } do
			expect.truthy(Tutorial.isKnownSetup(s))
		end
		expect.falsy(Tutorial.isKnownSetup("Earthquake"))
		-- steps the user removed (2026-11-29): one server-room step (wiring) is enough, no coolant
		expect.falsy(Tutorial.isKnownSetup("BreakServers"))
		expect.falsy(Tutorial.isKnownSetup("BreakVentilation"))
		expect.falsy(Tutorial.isKnownSetup("ClogPipes"))
	end)

	-- the real steps (user's topics: the reactor, radiation + garbage, breakdowns)

	t.test("Config.Tutorial.Steps: unique ids, known events and setups, a target on every action step", function()
		local ids = {}
		for _, step in Config.Tutorial.Steps do
			expect.falsy(ids[step.Id])
			ids[step.Id] = true
			expect.truthy(type(step.Text) == "string")
			-- a tour page may be its title alone (user, 2026-12-09); a mission always says what to do
			if not Tutorial.isTour(step) then
				expect.truthy(#step.Text > 0)
			end
			expect.truthy(Tutorial.isKnownEvent(step.Until))
			if step.Setup ~= nil then
				expect.truthy(Tutorial.isKnownSetup(step.Setup))
			end
			if step.Until ~= "Next" then
				expect.truthy(type(step.Target) == "string")
			end
		end
	end)

	t.test("Config.Tutorial.Steps covers the chosen topics", function()
		local untils = {}
		for _, step in Config.Tutorial.Steps do
			untils[step.Until] = true
		end
		for _, needed in {
			"Task:CheckReactor", "Valve", "Pressure", "Rod", -- the reactor
			"SuitOn", "Washed", "Sealed", "Sold", -- radiation and garbage (no optional tasks in training)
			"Task:FixServerWiring", "BlackoutFixed", -- breakdowns
			"Task:CheckDiagnostics", "Task:InspectCameras", "Task:ProduceEnergy", -- the other missions
			"DayEnd", -- the day ends by sleeping (user, 2026-12-07)
		} do
			expect.truthy(untils[needed])
		end
		-- no optional task is waited for: training has none (an optional task would never come)
		expect.falsy(untils["Task:SellWaste"])
		-- user's choice (2026-11-29): only the wiring in the server room, no coolant step
		expect.falsy(untils["Task:RepairServer"])
		expect.falsy(untils["Task:FixVentilation"])
		expect.falsy(untils["Task:BalanceCoolant"])
	end)

	-- user's design (2026-12-07): first a tour of the HUD, then the reactor check with the norms poster,
	-- the other missions, the old lessons, and the day ends by sleeping

	-- the money twice (user, 2026-12-07): the balance, then the Tonight forecast and bankruptcy
	local AREAS = { "Tasks", "Timer", "Minimap", "Health", "Radiation", "Sleep", "Inventory", "Money", "Money" }

	t.test("Config.Tutorial.Steps: the HUD tour explains bankruptcy", function()
		local found = nil
		for _, step in Config.Tutorial.Steps do
			if step.Id == "TourBankrupt" then
				found = step
			end
		end
		expect.truthy(found ~= nil)
		expect.equal(table.concat(found.Areas, ","), "Money")
		expect.equal(found.Title, "BANKRUPTCY")
		expect.truthy(found.Text:lower():find("bankrupt") ~= nil)
	end)

	-- the user's tour texts (2026-12-09): some pages are their title alone
	t.test("Config.Tutorial.Steps: the tour pages have the user's texts", function()
		local byId = {}
		for _, step in Config.Tutorial.Steps do
			byId[step.Id] = step
		end
		local WANTED = {
			Welcome = { "WELCOME ABOARD", "" },
			TourTasks = { "TODAY'S TASKS", "Click or press [T] to open task list" },
			TourTimer = { "CYCLE TIMER", "Shows the time before the cycle ends" },
			TourMinimap = { "MINIMAP", "" },
			TourHealth = { "HEALTH", "" },
			TourRadiation = { "RADIATION", "Increases while near radioactive items." },
			TourSleep = { "TIREDNESS", "Builds up during the mission - sleep or sit on the couch to reduce it." },
			TourInventory = { "INVENTORY", "" },
			TourMoney = { "TEAM MONEY", "Shared money for your team, spend it wisely." },
			TourBankrupt = { "BANKRUPTCY", "If you don't complete mandatory tasks and have no money left when the mission ends, you will go bankrupt and lose." },
		}
		for id, wanted in WANTED do
			expect.truthy(byId[id] ~= nil)
			expect.equal(byId[id].Title, wanted[1])
			expect.equal(byId[id].Text, wanted[2])
		end
		expect.equal(Config.Tutorial.Steps[#Config.Tutorial.Steps].Text, "Training done! Go to bed")
	end)

	-- the shower (user, 2026-12-09): only the shower head and its button lit, not the drain or curtain
	t.test("Config.Tutorial.Steps: the wash step outlines only the shower head and the button", function()
		local found = false
		for _, step in Config.Tutorial.Steps do
			if step.Until == "Washed" then
				found = true
				local looks = table.clone(Tutorial.lookPaths(step))
				table.sort(looks)
				expect.equal(
					table.concat(looks, ","),
					"Rooms.Decontamination.Props.Showers.ShowerSW.Button,Rooms.Decontamination.Props.Showers.ShowerSW.ShowerHead"
				)
			end
		end
		expect.truthy(found)
	end)

	-- after the shower (user, 2026-12-09): order a suit and a rod at the terminal, wear the suit
	-- (clean again after washing), put the rod on the rack in the reactor room
	t.test("Config.Tutorial.Steps: after washing, order a suit and a rod, wear the suit, rack the rod", function()
		local steps = Config.Tutorial.Steps
		local wash = nil
		for i, step in steps do
			if step.Until == "Washed" then
				wash = i
			end
		end
		expect.truthy(wash ~= nil)
		local order, suit, rack = steps[wash + 1], steps[wash + 2], steps[wash + 3]
		expect.equal(order.Until, "Ordered")
		expect.equal(order.Setup, "OrderMoney")
		expect.equal(order.Look, "Rooms.CargoBay.Props.OrderingTerminal")
		expect.equal(suit.Until, "SuitOn")
		-- the box takes a while to come (user, 2026-12-09)
		expect.equal(suit.Text, "Wait for the delivery box to drop, then click to open it. Put on the Hazmat suit (E).")
		expect.equal(rack.Until, "Racked")
		expect.equal(rack.Look, "Rooms.EngineRoom.Props.FuelRodRack")
		expect.truthy(order.Text:lower():find("hazmat suit") ~= nil)
		expect.truthy(order.Text:lower():find("fuel cell") ~= nil)
		expect.truthy(rack.Text:lower():find("engine room") ~= nil) -- the ship's room name
		-- the money the training gives covers the order (a suit and the cheapest rod)
		local suitPrice, rodPrice = math.huge, math.huge
		for _, item in Config.Shop.Catalog do
			if item.Item == "HazmatSuit" then
				suitPrice = item.Price
			elseif item.Item == "FuelRod" then
				rodPrice = math.min(rodPrice, item.Price)
			end
		end
		expect.truthy(Config.Tutorial.OrderMoney >= suitPrice + rodPrice)
		expect.equal(table.concat(Config.Tutorial.OrderKinds, ","), "HazmatSuit,FuelRod")
		-- the shop lights up what to buy (user, 2026-12-09): a suit and the basic rod, one of each kind asked
		expect.equal(table.concat(order.Buy, ","), "HazmatSuit,U235")
		expect.truthy(Tutorial.orderCovers(order.Buy, Config.Shop.Catalog, Config.Tutorial.OrderKinds))
	end)

	-- no wearing a suit from the locker any more (user, 2026-12-09): the wash step just says where
	-- the suits are; the first suit worn is the ordered one
	t.test("Config.Tutorial.Steps: no locker suit step, the wash step tells about the locker", function()
		local suitSteps = 0
		for _, step in Config.Tutorial.Steps do
			expect.falsy(step.Id == "Suit")
			for _, look in Tutorial.lookPaths(step) do
				expect.falsy(look == "Rooms.Decontamination.Props.HazmatLocker")
			end
			if step.Until == "SuitOn" then
				suitSteps += 1
			end
			if step.Until == "Washed" then
				expect.truthy(step.Text:lower():find("locker") ~= nil)
				expect.truthy(step.Text:lower():find("hazmat suit") ~= nil)
				expect.falsy(step.Text:find("%(G%)") ~= nil) -- no suit to take off
			end
		end
		expect.equal(suitSteps, 1) -- the ordered suit
	end)

	-- the box (user, 2026-12-09): the box to put on the belt is outlined (made when the step starts)
	t.test("Config.Tutorial.Steps: the packaging step outlines the box and the lever", function()
		local found = false
		for _, step in Config.Tutorial.Steps do
			if step.Until == "Sealed" then
				found = true
				local looks = Tutorial.lookPaths(step)
				expect.truthy(table.find(looks, "Tag:" .. Config.Tutorial.WasteTag) ~= nil)
				expect.truthy(table.find(looks, "Rooms.Recycling.Props.ConveyorLever") ~= nil)
				expect.equal(step.Text, "Put the box on the conveyor belt and pull the lever.")
			end
		end
		expect.truthy(found)
	end)

	t.test("Config.Tutorial.Steps start with the HUD tour over every area, in order", function()
		local steps = Config.Tutorial.Steps
		local seenAreas = {}
		local i = 1
		while Tutorial.isTour(steps[i]) do
			local step = steps[i]
			expect.equal(step.Until, "Next")
			expect.truthy(type(step.Title) == "string" and #step.Title > 0)
			for _, area in step.Areas do
				table.insert(seenAreas, area)
			end
			i += 1
		end
		expect.equal(table.concat(seenAreas, ","), table.concat(AREAS, ","))
		-- after the tour: to the norms poster, read it, then check the reactor
		expect.equal(steps[i].Until, "Reach")
		expect.equal(steps[i].Target, "Bridge.ReactorNormsPoster")
		expect.equal(steps[i + 1].Look, "Bridge.ReactorNormsPoster")
		expect.equal(steps[i + 2].Until, "Task:CheckReactor")
		-- no tour step after the tour
		for j = i, #steps do
			expect.falsy(Tutorial.isTour(steps[j]))
		end
	end)

	-- outlines (user, 2026-12-07): every object the player has to use is outlined like the norms
	-- poster, and only while its step is on: a learned object is not outlined any more
	t.test("Config.Tutorial.Steps: every step that uses an object outlines it, learned ones are not outlined again", function()
		local steps = Config.Tutorial.Steps
		local PASSIVE = { ["Task:ProduceEnergy"] = true } -- the energy fills by itself: nothing to use
		-- the rack again for a new use (user, 2026-12-09): a rod taken from it, later an ordered rod put on it
		local AGAIN = { ["Rooms.EngineRoom.Props.FuelRodRack"] = true }
		local lastSeen: { [string]: number } = {}
		for i, step in steps do
			if not Tutorial.isTour(step) and step.Until ~= "Next" and step.Until ~= "Reach" and not PASSIVE[step.Until] then
				expect.truthy(#Tutorial.lookPaths(step) > 0)
			end
			for _, look in Tutorial.lookPaths(step) do
				-- the same object only on steps right after each other (the poster: go there, read it)
				local before = lastSeen[look]
				expect.truthy(before == nil or before == i - 1 or AGAIN[look])
				lastSeen[look] = i
			end
		end
		-- the reactor check outlines the computer, no longer the poster read on the step before
		for _, step in steps do
			if step.Until == "Task:CheckReactor" then
				expect.equal(step.Look, "Bridge.ReactorMonitor")
			end
		end
	end)

	t.test("Config.Tutorial.Steps end with sleeping: the beds open, the day's end finishes it", function()
		local steps = Config.Tutorial.Steps
		local last = steps[#steps]
		expect.equal(last.Until, "DayEnd")
		expect.equal(last.Setup, "OpenBeds")
		expect.equal(last.Target, "Rooms.CrewQuarters.Props.Bed1")
	end)

	t.test("Config.Tutorial.Tasks: every mandatory task of the game, known ids, no optional ones", function()
		local mandatory, optional = {}, {}
		for _, def in Config.Tasks.Fixed do
			mandatory[def.Id] = true
		end
		for _, def in Config.Tasks.MandatoryPool do
			mandatory[def.Id] = true
		end
		for _, def in Config.Tasks.OptionalPool do
			optional[def.Id] = true
		end
		local listed = {}
		for _, id in Config.Tutorial.Tasks do
			expect.truthy(mandatory[id])
			listed[id] = true
		end
		for id in mandatory do
			expect.truthy(listed[id])
		end
		-- every mission has a step that waits for it (the energy quota fills by itself, its step too)
		local untils = {}
		for _, step in Config.Tutorial.Steps do
			untils[step.Until] = true
		end
		for _, id in Config.Tutorial.Tasks do
			expect.truthy(untils["Task:" .. id] or (id == "LoadFuelRod" and untils.Rod) or (id == "CalibratePressure" and untils.Pressure))
		end
	end)

	t.test("Config.Tutorial: a small energy quota and a reach distance", function()
		local cfg = Config.Tutorial
		expect.truthy(cfg.Quota > 0 and cfg.Quota < Config.Difficulty.Tiers[1].Quota)
		expect.truthy(cfg.ReachDistance > 0)
	end)
end
