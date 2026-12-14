-- Tests for ReplicatedStorage.Shared.Config: balance numbers must be present and sane.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	-- Walk speed is a positive number.
	t.test("walk speed is positive", function()
		expect.equal(type(Config.Movement.WalkSpeed), "number")
		expect.truthy(Config.Movement.WalkSpeed > 0)
	end)

	-- Sprinting is actually faster than walking.
	t.test("sprint speed is faster than walk speed", function()
		expect.equal(type(Config.Movement.SprintSpeed), "number")
		expect.truthy(Config.Movement.SprintSpeed > Config.Movement.WalkSpeed)
	end)

	-- Config cannot be changed at runtime by accident.
	t.test("movement config is read-only", function()
		expect.throws(function()
			Config.Movement.SprintSpeed = 1000
		end)
	end)

	-- Reactor: the five readings (the dashboard shows four of them, the reactor terminal shows radiation).

	local STATS = { "Temperature", "Radiation", "Fuel", "Power", "Pressure" }

	t.test("reactor has start value for every dashboard stat", function()
		for _, stat in STATS do
			local limits = Config.Reactor[stat]
			expect.truthy(limits ~= nil)
			expect.equal(type(limits.Start), "number")
		end
	end)

	-- Thresholds must be in the right order, otherwise Warning never shows before Danger.
	t.test("reactor thresholds are ordered by direction", function()
		for _, stat in STATS do
			local limits = Config.Reactor[stat]
			if limits.BadWhen == "High" then
				expect.truthy(limits.Warning < limits.Danger)
			elseif limits.BadWhen == "Low" then
				expect.truthy(limits.Warning > limits.Danger)
			else
				expect.equal(limits.BadWhen, nil)
				expect.equal(limits.Warning, nil)
				expect.equal(limits.Danger, nil)
			end
		end
	end)

	-- The round must not start with an alarm already on.
	t.test("reactor start values are not in warning", function()
		local Telemetry = require(game:GetService("ReplicatedStorage").Shared.Telemetry)
		for _, stat in STATS do
			expect.equal(Telemetry.getLevel(Config.Reactor[stat].Start, Config.Reactor[stat]), "Normal")
		end
	end)

	t.test("control room ranges and timings are positive", function()
		local cr = Config.ControlRoom
		expect.truthy(cr.CheckInterval > 0)
		expect.truthy(cr.Cctv.UseRange > 0)
		expect.truthy(cr.Cctv.SwitchCooldown >= 0)
		expect.truthy(cr.Intercom.UseRange > 0)
	end)

	t.test("the intercom voice is a little broken but still easy to understand", function()
		local voice = Config.ControlRoom.Intercom.Voice
		expect.truthy(voice.LowCut >= 200 and voice.LowCut <= 600)
		expect.truthy(voice.HighCut >= 2500 and voice.HighCut <= 4500) -- speech needs up to about 2.5 kHz
		expect.truthy(voice.Distortion > 0 and voice.Distortion <= 0.6)
		expect.truthy(voice.WobbleDepth > 0 and voice.WobbleDepth <= 0.4)
		expect.truthy(voice.WobbleRate > 0 and voice.WobbleRate <= 20)
		expect.truthy(voice.Volume > 0 and voice.Volume <= 3)
	end)

	t.test("the intercom voice volume is 1.5 (user 2026-12-09)", function()
		expect.near(Config.ControlRoom.Intercom.Voice.Volume, 1.5, 1e-6)
	end)

	-- Day cycle

	t.test("day timings are positive", function()
		expect.truthy(Config.Day.LengthSeconds > 0)
		expect.truthy(Config.Day.BedtimeSeconds > 0)
		expect.truthy(Config.Day.AnnouncementSeconds > 0)
		expect.equal(Config.Day.SummarySeconds, nil) -- replaced by Config.DaySummary (the timeline)
	end)

	-- The end-of-day screen: the clock turns night -> day, then the stat rows (user: about 10 s).
	t.test("end-of-day screen timings are positive and add up to about 10 s", function()
		local cfg = Config.DaySummary
		for _, key in { "ClockInSeconds", "NightSeconds", "SpinSeconds", "SunSeconds", "RowStepSeconds", "HoldSeconds" } do
			expect.truthy(type(cfg[key]) == "number" and cfg[key] > 0)
		end
		local DaySummary = require(game:GetService("ReplicatedStorage").Shared.DaySummary)
		local total = DaySummary.longestSeconds(cfg)
		expect.truthy(total >= 8 and total <= 12)
	end)

	t.test("end-of-day screen pictures are uploaded images", function()
		local cfg = Config.DaySummary
		for _, key in { "CheckImage", "CrossImage" } do
			expect.truthy(type(cfg[key]) == "string" and string.match(cfg[key], "^rbxassetid://%d+$") ~= nil)
		end
		-- the flat clock pictures became the 3D model (user, 2026-12-02)
		expect.equal(cfg.DiscImage, nil)
		expect.equal(cfg.CoverImage, nil)
	end)

	-- The background: our station at night and in the morning, each cut into 2 x 2 tiles.
	t.test("end-of-day background: 4 night and 4 morning tiles, a light dim", function()
		local cfg = Config.DaySummary
		for _, key in { "NightImages", "MorningImages" } do
			expect.equal(#cfg[key], 4)
			for _, id in cfg[key] do
				expect.truthy(type(id) == "string" and string.match(id, "^rbxassetid://%d+$") ~= nil)
			end
		end
		expect.truthy(cfg.BackdropDim > 0 and cfg.BackdropDim < 1) -- seen, but darker
		expect.equal(cfg.VignetteStrength, nil) -- baked into the pictures (a UI vignette hid the clock)
	end)

	-- Our ship among the stars instead of the old game's power station at night and in the morning
	-- (user, 2026-12-10): none of the station pictures is left.
	t.test("end-of-cycle background: the old station pictures are gone", function()
		local OLD = {
			"rbxassetid://79597775177515", "rbxassetid://99151082198960", "rbxassetid://80302435518073",
			"rbxassetid://83930429755024", "rbxassetid://100440547759317", "rbxassetid://128893492103472",
			"rbxassetid://86675479059149", "rbxassetid://134619750514017",
		}
		local cfg = Config.DaySummary
		for _, key in { "NightImages", "MorningImages" } do
			for _, id in cfg[key] do
				expect.falsy(table.find(OLD, id))
			end
		end
		expect.falsy(table.find(cfg.MorningImages, cfg.NightImages[1])) -- two different pictures
	end)

	-- The 3D clock: a model in ReplicatedStorage, a still camera in front of it (no sway: user,
	-- 2026-12-02).
	t.test("end-of-day clock: model name and camera numbers", function()
		local cfg = Config.DaySummary
		expect.equal(cfg.ClockModel, "CyclePorthole") -- the porthole replaced the sun-and-moon clock (user, 2026-12-10)
		for _, key in { "CameraDistance", "CameraFov" } do
			expect.truthy(type(cfg[key]) == "number" and cfg[key] > 0)
		end
		expect.truthy(cfg.TiltDegrees >= 0 and cfg.TiltDegrees < 30) -- a little from above
		expect.equal(cfg.SwayDegrees, nil)
		expect.equal(cfg.SwaySeconds, nil)
	end)

	t.test("end-of-day screen preview is off (nil) or a positive delay", function()
		local seconds = Config.DaySummary.PreviewSeconds
		expect.truthy(seconds == nil or (type(seconds) == "number" and seconds > 0))
	end)

	-- The day's tasks: fixed ones every day + random picks from two pools (DayTasks.roll).
	local function allTaskDefs()
		local all = {}
		for _, list in { Config.Tasks.Fixed, Config.Tasks.MandatoryPool, Config.Tasks.OptionalPool } do
			for _, task in list do
				table.insert(all, task)
			end
		end
		return all
	end
	local function findTask(id: string)
		for _, task in allTaskDefs() do
			if task.Id == id then
				return task
			end
		end
		return nil
	end

	t.test("day tasks have unique ids, a title and the right kind per pool", function()
		local ids = {}
		for _, task in allTaskDefs() do
			expect.equal(type(task.Id), "string")
			expect.equal(type(task.Title), "string")
			expect.equal(type(task.Mandatory), "boolean")
			expect.equal(ids[task.Id], nil)
			ids[task.Id] = true
		end
		for _, task in Config.Tasks.MandatoryPool do
			expect.truthy(task.Mandatory)
		end
		for _, task in Config.Tasks.OptionalPool do
			expect.falsy(task.Mandatory)
		end
	end)

	-- Without a mandatory task the beds would open at once.
	t.test("every day has mandatory tasks and enough tasks to pick from", function()
		local fixedMandatory = 0
		for _, task in Config.Tasks.Fixed do
			fixedMandatory += if task.Mandatory then 1 else 0
		end
		expect.truthy(fixedMandatory >= 1)
		-- the mandatory picks come from the tier of difficulty (Config.Difficulty); 3 optional
		expect.equal(Config.Tasks.MandatoryPicks, nil)
		expect.equal(Config.Tasks.OptionalPicks, 3)
		expect.truthy(#Config.Tasks.MandatoryPool > Config.Difficulty.Tiers[1].MandatoryPicks) -- a day can differ from the last
		expect.truthy(#Config.Tasks.OptionalPool >= Config.Tasks.OptionalPicks)
	end)

	-- The energy quota and the reactor check are mandatory every day (user, 2026-12-05).
	t.test("the quota and the reactor check are fixed mandatory tasks", function()
		local fixed = {}
		for _, task in Config.Tasks.Fixed do
			fixed[task.Id] = task
		end
		expect.truthy(fixed.ProduceEnergy and fixed.ProduceEnergy.Mandatory)
		expect.truthy(fixed.CheckReactor and fixed.CheckReactor.Mandatory)
	end)

	-- Missed mandatory tasks cost a fine, except the quota (it has its own: Config.Economy);
	-- optional tasks pay a reward; no task has both.
	t.test("task rewards and fines", function()
		local r = Config.Tasks
		expect.equal(r.OptionalReward, 40) -- user's choice (2026-12-05)
		expect.equal(r.MissedMandatoryFine, 100)
		for _, task in allTaskDefs() do
			if task.Id == "ProduceEnergy" then
				expect.equal(task.Fine, nil)
				expect.equal(task.Reward, nil)
			elseif task.Mandatory then
				expect.equal(task.Fine, r.MissedMandatoryFine)
				expect.equal(task.Reward, nil)
			else
				expect.equal(task.Reward, r.OptionalReward)
				expect.equal(task.Fine, nil)
			end
		end
	end)

	-- Breakdown tasks pay nothing (user, 2026-12-05): fixing them saves the station already.
	t.test("breakdown tasks have no reward or fine", function()
		for _, task in { Config.Wires.Task, Config.ServerRepair.Task, Config.Ventilation.Task, Config.Coolant.Task } do
			expect.equal(task.Reward, nil)
			expect.equal(task.Fine, nil)
		end
	end)

	-- Actions other systems report (MVP actions) that finish a day task: the task must exist.
	t.test("action tasks point at real pool tasks", function()
		for action, id in Config.Tasks.ActionTasks do
			expect.equal(type(action), "string")
			expect.truthy(findTask(id) ~= nil)
		end
		expect.equal(Config.Tasks.ActionTasks.Rod, "LoadFuelRod")
		expect.equal(Config.Tasks.ActionTasks.Pressure, "CalibratePressure")
		expect.equal(Config.Tasks.ActionTasks.Diagnostics, "CheckDiagnostics")
		expect.equal(Config.Tasks.ActionTasks.Mop, "MopPuddle")
	end)

	-- The minimap marks where a task is done: every task with a fixed place has a target
	-- (MopPuddle has none: the puddles appear at random spots).
	t.test("day tasks with a fixed place have a minimap target", function()
		local targets = Config.Minimap.TaskTargets
		for _, task in allTaskDefs() do
			if task.Id ~= "MopPuddle" then
				expect.equal(type(targets[task.Id]), "string")
			end
		end
		expect.equal(targets.CalibratePressure, "Rooms.EngineeringDeck.Props.PressureRegulator")
		expect.equal(targets.CheckDiagnostics, "Rooms.EngineeringDeck.Props.DiagnosticsScreen")
	end)

	t.test("the new pool tasks are where the user put them", function()
		for _, id in { "LoadFuelRod", "CalibratePressure", "CheckDiagnostics", "InspectCameras" } do
			local task = findTask(id)
			expect.truthy(task ~= nil and task.Mandatory)
		end
		for _, id in { "Announcement", "SellWaste", "MopPuddle", "WaterPlants", "RunTreadmill", "PunchBag" } do
			local task = findTask(id)
			expect.truthy(task ~= nil and not task.Mandatory)
		end
	end)

	-- The fitness tasks (user, 2026-12-05): hold E 2 s at each plant, run 30 s on the treadmill,
	-- punch the bag 20 times (at most 2 hits a second)
	t.test("fitness numbers are the user's", function()
		local f = Config.Fitness
		expect.equal(f.Plants.HoldSeconds, 2)
		expect.equal(f.Treadmill.RunSeconds, 15) -- user, 2026-12-06: 30 -> 15
		expect.equal(f.Bag.Hits, 20)
		expect.equal(f.Bag.MinInterval, 0.5)
		for _, key in { "UseRange" } do
			expect.truthy(f.Plants[key] > 0 and f.Treadmill[key] > 0 and f.Bag[key] > 0)
		end
		expect.truthy(f.Bag.SwingDegrees > 0 and f.Bag.SwingDegrees < 30)
		expect.truthy(f.Bag.SwingSeconds > 0)
		expect.equal(f.Plants.TaskId, "WaterPlants")
		expect.equal(f.Treadmill.TaskId, "RunTreadmill")
		expect.equal(f.Bag.TaskId, "PunchBag")
		expect.equal(type(Config.Sounds.Clips.BagHit), "table")
	end)

	t.test("the fitness tasks have minimap targets in the living quarters", function()
		local targets = Config.Minimap.TaskTargets
		expect.equal(targets.RunTreadmill, "Rooms.CrewQuarters.Props.Decor_Treadmill")
		expect.equal(targets.PunchBag, "Rooms.CrewQuarters.Props.PunchingBag.Hitbox")
		expect.equal(type(targets.WaterPlants), "string")
	end)

	-- Economy

	t.test("economy numbers are sane", function()
		local e = Config.Economy
		expect.truthy(e.MoneyPerMegajoule > 0)
		expect.truthy(e.StartMoney >= 0)
		expect.equal(e.QuotaStart, nil) -- the quota comes from Config.Difficulty
		expect.equal(e.QuotaGrowthMin, nil)
		expect.truthy(e.QuotaRounding > 0)
		expect.truthy(e.ShortfallFineMultiplier >= 1)
		expect.truthy(e.TickSeconds > 0)
	end)

	-- Balance: a full reactor at the default power setting meets the day-1 quota with time to
	-- spare, but not in the first half of the day.
	t.test("day-1 quota needs most of the day at normal power", function()
		local normalPower = Config.ReactorSim.PowerPerRod * Config.FuelRods.SlotCount * Config.ReactorSim.DefaultPower
		local secondsNeeded = Config.Difficulty.Tiers[1].Quota / normalPower
		expect.truthy(secondsNeeded < Config.Day.LengthSeconds * 0.85)
		expect.truthy(secondsNeeded > Config.Day.LengthSeconds * 0.5)
	end)

	-- Radiation

	t.test("radiation numbers are sane", function()
		local r = Config.Radiation
		expect.truthy(r.TickSeconds > 0)
		expect.equal(r.Max, 100)
		for _, key in { "ReactorReference", "ZoneMaxRate", "FreshRodRate", "SpentRodRate", "SuitEmitRate", "SuitEmitRange", "BodyDamagePerSecond", "ShowerCleanPerSecond", "ShowerRadius", "UseRange" } do
			expect.equal(type(r[key]), "number")
			expect.truthy(r[key] > 0)
		end
		expect.truthy(r.SuitEmitAbove > 0 and r.SuitEmitAbove < r.Max)
		expect.truthy(r.SpentRodRate > r.FreshRodRate) -- spent fuel is more dangerous
	end)

	-- Garbage processing: conveyor, packaging machine, selling sealed boxes

	t.test("waste numbers are sane", function()
		local w = Config.Waste
		for _, key in { "OrdinaryItemPrice", "ToxicItemPrice", "BeltSpeed", "PadHeight", "UseRange", "MachineDamage" } do
			expect.equal(type(w[key]), "number")
			expect.truthy(w[key] > 0)
		end
		expect.equal(w.OrdinaryItemPrice, 5)
		expect.equal(w.ToxicItemPrice, 20)
		expect.equal(w.MachineDamage, 15) -- riding through the packaging machine hurts
	end)

	t.test("every box seals into a heavy item kind that exists", function()
		for kind, box in Config.Waste.Boxes do
			expect.truthy(Config.Items.Kinds[kind] ~= nil)
			expect.truthy(Config.Items.Kinds[kind].Capacity ~= nil) -- only containers get sealed
			local sealed = Config.Items.Kinds[box.Sealed]
			expect.truthy(sealed ~= nil)
			expect.truthy(sealed.Heavy)
			expect.equal(sealed.Capacity, nil) -- closed: nothing goes in
			expect.truthy(box.Holds == "Ordinary" or box.Holds == "Toxic")
		end
	end)

	t.test("selling sealed waste is an optional daily task", function()
		local found = findTask(Config.Waste.TaskId)
		expect.truthy(found ~= nil)
		expect.falsy(found.Mandatory)
	end)

	-- Personal lockers in the living quarters

	t.test("locker numbers are sane", function()
		local l = Config.Lockers
		expect.equal(l.Count, 8) -- one per player
		expect.equal(l.Slots, 8)
		for _, key in { "StoreRange", "UseRange" } do
			expect.equal(type(l[key]), "number")
			expect.truthy(l[key] > 0)
		end
		expect.truthy(l.UseRange > l.StoreRange)
	end)

	-- Decontamination room: shower buttons, curtains, the bench

	t.test("decontamination numbers are sane", function()
		local d = Config.Decontamination
		expect.equal(d.ShowerSeconds, 6) -- the button pours water for 6 seconds
		for _, key in { "ButtonRange", "CurtainRange", "CurtainOpenWidth", "CurtainFoldThickness", "SitRange" } do
			expect.equal(type(d[key]), "number")
			expect.truthy(d[key] > 0)
		end
		expect.equal(type(d.BenchSeats), "number")
		expect.truthy(d.BenchSeats >= 1 and d.BenchSeats % 1 == 0)
	end)

	t.test("one shower a day per player, and one shower washes 60% of the body's radiation", function()
		local d = Config.Decontamination
		expect.equal(d.ShowersPerDay, 1)
		local cleaned = d.ShowerSeconds * Config.Radiation.ShowerCleanPerSecond
		expect.near(cleaned / Config.Radiation.Max, 0.6, 1e-6)
	end)

	t.test("decontamination config is read-only", function()
		expect.throws(function()
			Config.Decontamination.ShowerSeconds = 100
		end)
	end)

	-- The garbage room is less radioactive than the reactor hall.
	t.test("radiation zones: reactor room is stronger than the garbage room", function()
		local zones = Config.Radiation.Zones
		expect.truthy(zones.ReactorRoom.FollowsReactor)
		expect.truthy(zones.GarbageRoom.Rate > 0)
		expect.truthy(zones.GarbageRoom.Rate < zones.ReactorRoom.Rate)
	end)

	-- ReactorReference must be the reading of a normally running reactor (all rods working at the
	-- default power), otherwise the reactor hall is stronger or weaker than its Rate on a calm day.
	t.test("radiation reference matches a normal full reactor", function()
		local sim = Config.ReactorSim
		local normal = sim.BaseRadiation + sim.RadiationPerRod * Config.FuelRods.SlotCount * sim.DefaultPower
		expect.near(Config.Radiation.ReactorReference, normal, 1e-6)
	end)

	-- Just before a meltdown the hall should be much worse, but within the cap.
	t.test("an overheating reactor makes the hall much more radioactive", function()
		local Radiation = require(game:GetService("ReplicatedStorage").Shared.Radiation)
		local r = Config.Radiation
		local danger = Radiation.zoneRate("ReactorRoom", Config.Reactor.Radiation.Danger, r)
		expect.truthy(danger >= r.Zones.ReactorRoom.Rate * 10)
		expect.truthy(danger <= r.ZoneMaxRate)
	end)

	-- Rods lying around radiate weakly; spent ones more. Much weaker than holding one.
	t.test("lying rods radiate weakly", function()
		local r = Config.Radiation
		expect.truthy(r.LyingFreshRodRate > 0 and r.LyingFreshRodRate < r.FreshRodRate)
		expect.truthy(r.LyingSpentRodRate > r.LyingFreshRodRate and r.LyingSpentRodRate < r.SpentRodRate)
	end)

	-- Items

	t.test("item numbers are sane", function()
		local i = Config.Items
		for _, key in { "GrabRange", "HoldDistance", "HoldMaxDistance", "InsertRange", "ContainerDropMargin", "HeavyWalkSpeed", "CleanSuitBelow", "LockerRange", "WallPadding", "GhostDistance" } do
			expect.equal(type(i[key]), "number")
			expect.truthy(i[key] > 0)
		end
		expect.truthy(i.HoldDistance < i.GrabRange)
		expect.truthy(i.CrosshairSize > 0 and i.CrosshairHoverSize > i.CrosshairSize)
		expect.truthy(i.HoldMaxDistance > i.HoldDistance)
		expect.truthy(i.HeavyWalkSpeed < Config.Movement.WalkSpeed)
	end)

	-- The locker starts with some suits and holds more (the rest comes from the shop later).
	t.test("hazmat locker starts with fewer suits than it holds", function()
		local i = Config.Items
		expect.truthy(i.LockerStartSuits >= 1)
		expect.truthy(i.LockerStartSuits <= i.LockerCapacity)
	end)

	t.test("item kinds: rods and suits are light, containers are heavy", function()
		local kinds = Config.Items.Kinds
		expect.falsy(kinds.FuelRod.Heavy)
		expect.falsy(kinds.HazmatSuit.Heavy)
		for _, kind in { "ContaminationContainer", "WoodenContainer" } do
			expect.truthy(kinds[kind].Heavy)
			expect.truthy(kinds[kind].Capacity >= 1)
		end
		expect.equal(kinds.FuelRod.Capacity, nil)
	end)

	-- A dead player's body is carried like an item: light, dangling, nameless, never stored.
	t.test("a dead body is a light item kind that dangles, shows no name and is never stored", function()
		local body = Config.Items.Kinds.Body
		expect.truthy(body ~= nil)
		expect.falsy(body.Heavy)
		expect.truthy(body.Dangles)
		expect.truthy(body.NoLabel)
		expect.truthy(body.NoStore)
		expect.falsy(body.Inventory)
		expect.equal(body.Capacity, nil)
	end)

	-- The inventory (6 slots): food, medicine and tools go in it; big things are carried.
	t.test("inventory numbers are sane", function()
		local inv = Config.Inventory
		expect.equal(inv.Slots, 6)
		for _, key in { "PickupRange", "DropDistance", "WallPadding", "RefreshSeconds" } do
			expect.equal(type(inv[key]), "number")
			expect.truthy(inv[key] > 0)
		end
		expect.truthy(inv.DropDistance < inv.PickupRange) -- you can pick up what you just dropped
		expect.truthy(inv.TouchSlotSize >= 36 and inv.TouchSlotSize < 64) -- phones: smaller, still tappable
		expect.truthy(Config.Puddles.MopLatency >= 0 and Config.Puddles.MopLatency < Config.Puddles.MopSeconds)
	end)

	t.test("food, medicine and tools go in the inventory; rods, suits, containers do not", function()
		local kinds = Config.Items.Kinds
		for kind in Config.Consumables.Items do
			expect.truthy(kinds[kind].Inventory)
		end
		for _, kind in { "FireExtinguisher", "Mop", "Defibrillator" } do
			expect.truthy(kinds[kind].Inventory)
		end
		for _, kind in { "FuelRod", "HazmatSuit", "ContaminationContainer", "WoodenContainer", "DeliveryBox", "MopStick", "MopCloth", "BananaPeel", "Poop" } do
			expect.falsy(kinds[kind].Inventory)
		end
	end)

	-- The contamination container shields what is inside; the wooden one does not.
	t.test("only the contamination container shields radiation", function()
		local kinds = Config.Items.Kinds
		expect.truthy(kinds.ContaminationContainer.Shielded)
		expect.falsy(kinds.WoodenContainer.Shielded)
	end)

	-- The old suit bin is gone: decontamination starts with an orderable contamination container.
	t.test("the suit bin is replaced by the contamination container", function()
		expect.equal(Config.Items.Kinds.SuitBin, nil)
	end)

	-- Shop (ordering terminal)

	t.test("shop catalog: known sections, positive prices, unique ids, real item kinds", function()
		local shop = Config.Shop
		local sections = {}
		for _, name in shop.Sections do
			sections[name] = true
		end
		local ids = {}
		for _, entry in shop.Catalog do
			expect.equal(type(entry.Id), "string")
			expect.equal(ids[entry.Id], nil)
			ids[entry.Id] = true
			expect.truthy(sections[entry.Section])
			expect.truthy(entry.Price > 0 and entry.Price == math.floor(entry.Price))
			expect.truthy(Config.Items.Kinds[entry.Item] ~= nil)
			expect.equal(type(entry.Name), "string")
			expect.equal(type(entry.Description), "string")
		end
		expect.truthy(shop.MaxItemsPerOrder >= 1)
		expect.truthy(shop.DeliverySeconds > 0)
		expect.truthy(shop.UseRange > 0)
	end)

	t.test("shop sells the planned goods", function()
		local ids = {}
		for _, entry in Config.Shop.Catalog do
			ids[entry.Id] = entry
		end
		for _, id in { "U235", "U238", "Pu239", "Tablets", "Bandage", "Adrenaline", "Banana", "Juice", "ContaminationContainer", "WoodenContainer", "FireExtinguisher" } do
			expect.truthy(ids[id] ~= nil)
		end
		-- longer-burning fuel: 200 % and 350 % of the basic rod
		expect.equal(Config.FuelTypes[ids.U235.FuelType].Burn, 1)
		expect.equal(Config.FuelTypes[ids.U238.FuelType].Burn, 2)
		expect.equal(Config.FuelTypes[ids.Pu239.FuelType].Burn, 3.5)
	end)

	t.test("shop sells a hazmat suit in Tools", function()
		local suit = nil
		for _, entry in Config.Shop.Catalog do
			if entry.Id == "HazmatSuit" then
				suit = entry
			end
		end
		expect.truthy(suit ~= nil)
		expect.equal(suit.Item, "HazmatSuit")
		expect.equal(suit.Section, "Tools")
		expect.equal(suit.Price, 75)
	end)

	-- Short fuel names for the label above each reactor slot.
	t.test("every fuel type has a short name", function()
		for _, fuel in Config.FuelTypes do
			expect.equal(type(fuel.Short), "string")
		end
		expect.equal(Config.FuelTypes.U238.Short, "D2")
	end)

	-- Stage 2 (user, 2026-12-10): space fuel by tier, the ids stay (U235 basic, U238 x2, Pu239 x3.5)
	t.test("fuel types are space fuel cells: Hydrogen, Deuterium, Antimatter", function()
		local f = Config.FuelTypes
		expect.equal(f.U235.Name, "Hydrogen")
		expect.equal(f.U235.Short, "H2")
		expect.equal(f.U238.Name, "Deuterium")
		expect.equal(f.U238.Short, "D2")
		expect.equal(f.Pu239.Name, "Antimatter")
		expect.equal(f.Pu239.Short, "AM")
		expect.equal(Config.Items.Kinds.FuelRod.Label, "Fuel cell")
		local names = {}
		for _, entry in Config.Shop.Catalog do
			names[entry.Id] = entry.Name
		end
		expect.equal(names.U235, "Hydrogen Cell")
		expect.equal(names.U238, "Deuterium Cell")
		expect.equal(names.Pu239, "Antimatter Cell")
		local products = {}
		for _, p in Config.RobuxShop.Products do
			products[p.Id] = p
		end
		expect.equal(products.ExpressFuel.Name, "Express Antimatter")
		expect.equal(products.TeamMoney500.Name, "+500 Credits")
		expect.equal(products.TeamMoney1500.Name, "+1500 Credits")
	end)

	-- space names for the systems and things (user, 2026-12-10); the ids stay
	t.test("systems, items and upgrades have ship names", function()
		local wear = {}
		for _, s in Config.Wear.Systems do
			wear[s.Id] = s.Label
		end
		expect.equal(wear.Servers, "Computers")
		expect.equal(wear.Wiring, "Wiring")
		expect.equal(wear.Ventilation, "Air recycler")
		expect.equal(wear.Power, "Power grid")
		expect.equal(Config.Items.Kinds.WoodenContainer.Label, "Cargo crate")
		expect.equal(Config.Items.Kinds.SealedWoodenContainer.Label, "Sealed waste crate")
		local shop = {}
		for _, entry in Config.Shop.Catalog do
			shop[entry.Id] = entry
		end
		expect.equal(shop.WoodenContainer.Name, "Cargo crate")
		local upgrades = {}
		for _, u in Config.Upgrades.List do
			upgrades[u.Id] = u
		end
		expect.equal(upgrades.Servers.Name, "Ship computers")
		expect.equal(upgrades.Wiring.Name, "Wiring")
		expect.equal(upgrades.Ventilation.Name, "Air recycler")
		expect.equal(upgrades.Cooling.Description, "+25 % radiator cooling per level.")
		expect.equal(Config.ServerRepair.Task.Title, "Repair the broken computer")
		expect.equal(Config.Wires.Task.Title, "Fix the wiring")
		expect.equal(Config.Ventilation.Task.Title, "Unclog the air recycler")
		local optional = {}
		for _, def in Config.Tasks.OptionalPool do
			optional[def.Id] = def.Title
		end
		expect.equal(optional.SellWaste, "Jettison sealed waste")
	end)

	t.test("task titles name the engine and fuel cells", function()
		local titles = {}
		for _, list in { Config.Tasks.Fixed, Config.Tasks.MandatoryPool } do
			for _, def in list do
				titles[def.Id] = def.Title
			end
		end
		expect.equal(titles.CheckReactor, "Check the engine")
		expect.equal(titles.LoadFuelRod, "Load a fresh fuel cell")
	end)

	-- Upgrades are only shown as a preview, nothing can be bought there yet.
	-- The delivery box is an item that opens on a short click and is carried when held.
	t.test("the delivery box opens on a tap and can be carried", function()
		local box = Config.Items.Kinds.DeliveryBox
		expect.truthy(box ~= nil)
		expect.truthy(box.Opens)
		expect.equal(box.Capacity, nil)
		expect.truthy(Config.Items.TapSeconds > 0 and Config.Items.TapSeconds < 1)
	end)

	-- Medicine and food (the user's numbers)

	t.test("consumables do what the design says", function()
		local c = Config.Consumables.Items
		expect.equal(c.Tablets.RadiationFactor, 0.5) -- halves radiation
		expect.equal(c.Bandage.HealFraction, 0.3) -- 30 % of health
		expect.truthy(c.Adrenaline.RemovesTired)
		expect.equal(c.Adrenaline.SpeedBoost, 0.1) -- +10 % speed
		expect.equal(c.Adrenaline.BoostSeconds, 60)
		expect.equal(c.Banana.Heal, 5)
		expect.truthy(c.Banana.LeavesPeel)
		expect.equal(c.Juice.Heal, 5)
		for kind in c do
			expect.truthy(Config.Items.Kinds[kind] ~= nil)
		end
	end)

	t.test("banana peel: 2 s on the floor, 1 s of safety after", function()
		local peel = Config.Consumables.Peel
		expect.equal(peel.TripSeconds, 2)
		expect.equal(peel.Cooldown, 1)
		expect.truthy(peel.TripRadius > 0 and peel.TripHeight > 0 and peel.SlideSpeed > 0)
		expect.truthy(Config.Items.Kinds.BananaPeel ~= nil)
	end)

	-- Fire extinguisher: 15 s of powder, no refill

	t.test("fire extinguisher numbers", function()
		local e = Config.Extinguisher
		expect.equal(e.Capacity, 15)
		expect.truthy(e.SprayRange > 0 and e.MountRange > 0)
		expect.truthy(Config.Items.Kinds.FireExtinguisher.HoldUpright)
	end)

	-- Fuel rods are carried standing up (vertical), like they hang on the rack.
	t.test("fuel rods are carried upright", function()
		expect.truthy(Config.Items.Kinds.FuelRod.HoldUpright)
	end)

	-- Toxic puddles hurt 5 HP a second while you stand in one (a hazmat suit protects).
	t.test("toxic puddle damage", function()
		expect.equal(Config.Puddles.ToxicDamagePerSecond, 5)
	end)

	-- Upgrades: bought at their own terminal in the Control Room, not in the ordering terminal
	t.test("upgrades: unique ids, whole rising prices, real wear systems", function()
		for _, entry in Config.Shop.Catalog do
			expect.truthy(entry.Section ~= "Upgrades")
		end
		expect.falsy(table.find(Config.Shop.Sections, "Upgrades"))
		expect.equal(Config.Shop.UpgradePreview, nil)
		expect.truthy(Config.Upgrades.UseRange > 0)
		local wearIds = {}
		for _, system in Config.Wear.Systems do
			wearIds[system.Id] = true
		end
		local ids = {}
		for _, def in Config.Upgrades.List do
			expect.equal(type(def.Id), "string")
			expect.equal(ids[def.Id], nil)
			ids[def.Id] = true
			expect.equal(type(def.Name), "string")
			expect.equal(type(def.Description), "string")
			expect.truthy(#def.Prices >= 1)
			local last = 0
			for _, price in def.Prices do
				expect.truthy(price > last and price == math.floor(price))
				last = price
			end
			if def.Wear then
				expect.truthy(wearIds[def.Wear])
			end
		end
	end)

	-- the user's choice (2026-11-27): cooling, pressure, wear of every system, backup generator;
	-- 3 levels for 200 / 400 / 700, the generator one level for 500
	t.test("the planned upgrades and prices", function()
		local byId = {}
		for _, def in Config.Upgrades.List do
			byId[def.Id] = def
		end
		for _, id in { "Cooling", "Pressure", "Servers", "Wiring", "Ventilation", "Power" } do
			expect.deepEqual(byId[id].Prices, { 200, 400, 700 })
		end
		for _, system in Config.Wear.Systems do
			expect.equal(byId[system.Id].Wear, system.Id) -- every wearing system has an upgrade
		end
		expect.deepEqual(byId.BackupGenerator.Prices, { 500 })
		expect.equal(Config.ReactorSim.PressureSlowdownPerUpgradeLevel, 0.25)
	end)

	t.test("radiation config is read-only", function()
		expect.equal(type(Config.Radiation), "table") -- otherwise the throws below prove nothing
		expect.equal(type(Config.Radiation.Zones.GarbageRoom), "table")
		expect.throws(function()
			Config.Radiation.FreshRodRate = 0
		end)
		expect.throws(function()
			Config.Radiation.Zones.GarbageRoom.Rate = 0
		end)
	end)

	t.test("tired players are slower than walking", function()
		expect.truthy(Config.Tired.Seconds > 0)
		expect.truthy(Config.Tired.WalkSpeed > 0)
		expect.truthy(Config.Tired.WalkSpeed < Config.Movement.WalkSpeed)
	end)

	t.test("day config is read-only", function()
		expect.throws(function()
			Config.Day.LengthSeconds = 1
		end)
		expect.throws(function()
			Config.Economy.StartMoney = 1
		end)
		expect.throws(function()
			Config.Tasks.Fixed[1].Mandatory = false
		end)
	end)

	-- Reactor simulation

	t.test("reactor simulation numbers are positive", function()
		local sim = Config.ReactorSim
		for _, key in { "HeatPerRod", "BaseCooling", "ValveCooling", "PressurePerDegree", "RadiationPerRod", "RadiationPerOverheatDegree", "PowerPerRod", "TickSeconds" } do
			expect.equal(type(sim[key]), "number")
			expect.truthy(sim[key] > 0)
		end
		expect.equal(sim.DefaultPower, 0.5) -- user's choice: the round starts at 50 % power
		expect.equal(sim.MaxCooling, nil) -- the valve is a mini game now, not a slider
		expect.equal(sim.DefaultCooling, nil)
		expect.equal(sim.PowerReferenceTemperature, nil) -- power follows the setting, not the heat
	end)

	t.test("basement numbers are sane", function()
		local sim = Config.ReactorSim
		expect.equal(sim.HeatGrowthPerDay, nil) -- the heat grows with Config.Difficulty
		for _, key in { "CloggingPerSecond", "CoolingPerUpgradeLevel", "PressureBuildupPerSecond" } do
			expect.equal(type(sim[key]), "number")
			expect.truthy(sim[key] > 0)
		end
		expect.truthy(sim.MinEfficiency > 0 and sim.MinEfficiency < 1)
		local b = Config.Basement
		expect.truthy(b.UseRange > 0)
		expect.equal(b.ValveCooldown, nil) -- no valve slider any more
		expect.truthy(b.PressureRelease > 0)
		-- pressure release mini game
		expect.truthy(b.GaugePeriod > 0)
		expect.truthy(b.GaugeZoneWidth > 0 and b.GaugeZoneWidth < 1)
		expect.truthy(b.GaugeHits >= 1 and b.GaugeHits % 1 == 0)
		expect.truthy(b.GaugeClickCooldown >= 0)
		expect.truthy(b.GaugeMaxLag >= 0)
		-- a small grace at the zone edges, never so big that the whole gauge counts
		expect.truthy(b.GaugeHitTolerance >= 0 and b.GaugeHitTolerance < b.GaugeZoneWidth / 2)
	end)

	-- Balance: the needle must stay in the green zone long enough to be hit on purpose, and the
	-- click cooldown must not block a hit on the next pass.
	t.test("pressure gauge is hard but fair", function()
		local b = Config.Basement
		local secondsInZone = b.GaugeZoneWidth * b.GaugePeriod / 2 -- per pass across the gauge
		expect.truthy(secondsInZone >= 0.12)
		expect.truthy(b.GaugeClickCooldown < b.GaugePeriod / 2)
	end)

	-- Balance (user's choice, 2026-11-27): the reactor always heats up; the player cools it with
	-- the valve mini game and the power setting.
	local function simulate(fuels, power, seconds, valveOpen)
		local ReplicatedStorage = game:GetService("ReplicatedStorage")
		local Reactor = require(ReplicatedStorage.Shared.Reactor)
		local sim = table.clone(Config.ReactorSim)
		sim.CloggingPerSecond = 0 -- clean pipes
		sim.PressureBuildupPerSecond = 0
		local state = Reactor.newState(sim, { SlotCount = #fuels, StartFuel = fuels })
		state.Power = power
		state.ValveSeconds = if valveOpen then math.huge else 0
		Reactor.step(state, seconds, sim, { BurnSeconds = 1e9 }, { Day = 1 })
		return state.Temperature
	end

	t.test("a full reactor at the default power leaves Normal without the valve", function()
		local Telemetry = require(game:GetService("ReplicatedStorage").Shared.Telemetry)
		local temperature = simulate({ 100, 100, 100 }, Config.ReactorSim.DefaultPower, 10000, false)
		expect.truthy(Telemetry.getLevel(temperature, Config.Reactor.Temperature) ~= "Normal")
	end)

	t.test("the round start (2 rods, default power) reaches Warning in 2..4 minutes", function()
		local warning = Config.Reactor.Temperature.Warning
		expect.truthy(simulate({ 100, 100 }, Config.ReactorSim.DefaultPower, 120, false) < warning)
		expect.truthy(simulate({ 100, 100 }, Config.ReactorSim.DefaultPower, 240, false) >= warning)
	end)

	t.test("a full reactor at the default power with the valve open runs Normal", function()
		local Telemetry = require(game:GetService("ReplicatedStorage").Shared.Telemetry)
		local temperature = simulate({ 100, 100, 100 }, Config.ReactorSim.DefaultPower, 10000, true)
		expect.equal(Telemetry.getLevel(temperature, Config.Reactor.Temperature), "Normal")
	end)

	t.test("a full reactor at low power (20 %) runs Normal without the valve", function()
		local Telemetry = require(game:GetService("ReplicatedStorage").Shared.Telemetry)
		local temperature = simulate({ 100, 100, 100 }, 0.2, 10000, false)
		expect.equal(Telemetry.getLevel(temperature, Config.Reactor.Temperature), "Normal")
	end)

	t.test("a full reactor at full power melts down within 2 minutes without the valve", function()
		expect.truthy(simulate({ 100, 100, 100 }, 1, 120, false) >= Config.Round.MeltdownTemperature)
	end)

	t.test("full power and default output: 3 rods at 50 % give 120 MW", function()
		local sim = Config.ReactorSim
		expect.near(sim.PowerPerRod * 3 * sim.DefaultPower, 120)
	end)

	t.test("power and blackout config", function()
		local p = Config.Power
		for _, key in { "OverloadPower", "UseRange" } do
			expect.equal(type(p[key]), "number")
			expect.truthy(p[key] > 0)
		end
		expect.truthy(p.PumpsDuringBlackout >= 0 and p.PumpsDuringBlackout < 1)
		expect.truthy(p.EmergencyBrightness >= 0)
		expect.equal(type(p.SirenSoundId), "string")
		-- overload means the hot, greedy mode: above the default 3-rod output, below full power
		local full = Config.ReactorSim.PowerPerRod * Config.FuelRods.SlotCount
		expect.truthy(p.OverloadPower > full * Config.ReactorSim.DefaultPower)
		expect.truthy(p.OverloadPower < full)
	end)

	-- Wear and tear (Maintenance Diagnostic Panel): when the systems break.
	t.test("wear config", function()
		local w = Config.Wear
		for _, key in { "TickSeconds", "SafeBelow", "BreakChanceAtFull", "WarningFrom", "DangerFrom" } do
			expect.equal(type(w[key]), "number")
			expect.truthy(w[key] > 0)
		end
		expect.truthy(w.SafeBelow < 100)
		expect.truthy(w.WarningFrom < w.DangerFrom and w.DangerFrom <= 100)
		expect.truthy(w.UpgradeSlowdown > 0 and w.UpgradeSlowdown < 1)
		expect.equal(w.PerDayGrowth, nil) -- the wear grows with Config.Difficulty
		expect.equal(w.SafeBelow, 50) -- user's choice: nothing breaks below 50 %
		local ids = {}
		for _, system in w.Systems do
			expect.equal(type(system.Id), "string")
			expect.equal(type(system.Label), "string")
			expect.truthy(system.SecondsToFull > 0)
			ids[system.Id] = system
		end
		-- user's choice: Servers, Ventilation and Power on the panel
		expect.truthy(ids.Servers and ids.Ventilation and ids.Power)
		expect.equal(ids.Power.OverloadMultiplier, nil) -- replaced by the power setting multiplier
		-- user's choice: x0.5 at 0 % power, x1 at 50 %, x2 at 100 %
		expect.equal(w.PowerMultiplierAtZero, 0.5)
		expect.equal(w.PowerMultiplierAtFull, 2)
	end)

	-- The Robux products must be this game's own (2026-12-10: the ids were still the old Nuclear Station
	-- Chaos game's, so nothing could be bought here). Roblox's list for this game has each of them with the
	-- name and the price the shop shows.
	t.test("Robux products are this game's developer products, with the shop's names and prices", function()
		local MarketplaceService = game:GetService("MarketplaceService")
		local onRoblox: { [number]: any } = {}
		local ok, err = pcall(function()
			local pages = MarketplaceService:GetDeveloperProductsAsync()
			while true do
				for _, p in pages:GetCurrentPage() do
					onRoblox[p.ProductId] = p
				end
				if pages.IsFinished then
					break
				end
				pages:AdvanceToNextPageAsync()
			end
		end)
		if not ok then
			error("could not read the game's products: " .. tostring(err))
		end
		local wanted = {}
		for _, p in Config.RobuxShop.Products do
			table.insert(wanted, { Id = p.ProductId, Name = p.Name, Robux = p.Robux })
		end
		table.insert(wanted, { Id = Config.Death.ReviveProductId, Name = "Revive", Robux = Config.Death.ReviveRobux })
		for _, w in wanted do
			local p = onRoblox[w.Id]
			if p == nil then
				error(w.Name .. " (" .. tostring(w.Id) .. ") is not this game's product")
			end
			expect.equal(p.Name, w.Name)
			expect.equal(p.PriceInRobux, w.Robux)
		end
	end)

	-- Death and revive (user's choice, 2026-11-27): the dead watch until revived by Robux (25 R$,
	-- themselves) or by a teammate with a defibrillator (1000 Power Money); everyone dead ends the round.
	t.test("death and revive numbers", function()
		local d = Config.Death
		expect.equal(d.ReviveRobux, 25)
		expect.truthy(d.ReviveProductId > 0) -- this game's product: checked in "Robux products are this game's developer products"
		expect.equal(d.AllDeadSeconds, 15)
		expect.truthy(d.DefibHoldSeconds > 0)
		expect.truthy(d.DefibRange > 0)
	end)

	-- Player saves (user's choice, 2026-11-28): saved revives + stats, one server writes at a time
	t.test("player save numbers", function()
		local s = Config.Saves
		expect.equal(type(s.StoreName), "string")
		expect.truthy(#s.StoreName > 0)
		expect.truthy(s.AutosaveSeconds >= 30) -- DataStore budget: not too often
		expect.truthy(s.LockSeconds > s.AutosaveSeconds) -- a live server keeps its lock fresh
		expect.truthy(s.LoadAttempts >= 1 and s.SaveAttempts >= 1)
		expect.truthy(s.RetrySeconds > 0)
		expect.truthy(s.MaxPurchaseIds >= 10)
	end)

	t.test("the shop sells the defibrillator for 1000", function()
		local found = nil
		for _, entry in Config.Shop.Catalog do
			if entry.Id == "Defibrillator" then
				found = entry
			end
		end
		expect.truthy(found ~= nil)
		expect.equal(found.Price, 1000)
		expect.equal(found.Item, "Defibrillator")
		expect.truthy(Config.Items.Kinds.Defibrillator ~= nil)
	end)

	-- Valve mini game (basement) and power panel (Control Room)
	t.test("valve mini game numbers", function()
		local v = Config.Valve
		expect.equal(v.CoolingSeconds, 30) -- user's choice: a win cools for 30 s
		expect.equal(v.MaxCoolingSeconds, 60) -- wins add up to 60 s ahead
		-- playtest: too hard. Easier and shorter (user's choice, 2026-12-05): a slower zone, 3 s in it
		-- fill the bar, and stepping out loses only a quarter as fast; the zone keeps its old width
		-- (50 deg was too easy)
		expect.equal(v.FillSeconds, 3)
		expect.equal(v.ZoneWidth, 30)
		expect.equal(v.ZoneSpeed, 35)
		expect.equal(v.DrainRate, 0.25)
		expect.truthy(v.TurnSpeed > 0)
		expect.truthy(v.ZoneSpeed > 0 and v.ZoneSpeed < v.TurnSpeed) -- the needle can catch the zone
		expect.truthy(v.ZoneWidth > 0 and v.ZoneWidth < v.MaxAngle)
		expect.truthy(v.MinJump > v.ZoneWidth and v.MinJump < v.MaxAngle)
		expect.truthy(v.TurnMinSeconds > 0 and v.TurnMaxSeconds >= v.TurnMinSeconds)
		expect.truthy(v.TurnChance >= 0 and v.TurnChance <= 1)
		expect.truthy(v.DrainRate >= 0)
		expect.truthy(v.LagTolerance >= 0 and v.LagTolerance < v.FillSeconds)
		expect.truthy(v.UseRange > 0)
	end)

	t.test("power panel numbers", function()
		local p = Config.PowerPanel
		expect.equal(p.Step, 0.1) -- user's choice: 10 % steps
		expect.truthy(p.UseRange > 0)
		expect.truthy(p.Cooldown >= 0 and p.Cooldown < 1)
	end)

	-- Balance on day 1: Servers and Ventilation reach 100 % in about a day, Power in about 3 days.
	t.test("wear speeds on day 1", function()
		local ids = {}
		for _, system in Config.Wear.Systems do
			ids[system.Id] = system
		end
		local day = Config.Day.LengthSeconds
		expect.near(ids.Servers.SecondsToFull / day, 1, 0.15)
		expect.near(ids.Ventilation.SecondsToFull / day, 1, 0.15)
		expect.near(ids.Power.SecondsToFull / day, 3, 0.3)
	end)

	t.test("server wiring config", function()
		local w = Config.Wires
		expect.equal(type(w.UseRange), "number")
		expect.truthy(w.UseRange > 0)
		expect.truthy(#w.Colors >= 2)
		local seen = {}
		for _, color in w.Colors do
			expect.equal(type(color), "string")
			expect.falsy(seen[color]) -- every wire has its own color
			seen[color] = true
		end
		-- the task that appears when the servers break: optional, not in the daily list
		expect.equal(w.Task.Mandatory, false)
		expect.equal(type(w.Task.Id), "string")
		expect.equal(type(w.Task.Title), "string")
		for _, task in allTaskDefs() do
			expect.falsy(task.Id == w.Task.Id)
		end
	end)

	t.test("ventilation config", function()
		local v = Config.Ventilation
		for _, key in { "UseRange", "BackgroundStart", "BackgroundMax", "FanSpinSpeed" } do
			expect.equal(type(v[key]), "number")
			expect.truthy(v[key] > 0)
		end
		expect.truthy(v.BackgroundPerMinute >= 0)
		expect.truthy(v.BackgroundMax >= v.BackgroundStart)
		-- user's choice: 5 pieces of trash in the propeller
		expect.equal(v.TrashCount, 5)
		expect.truthy(v.TrashMinDistance > 0 and v.TrashMinDistance <= v.TrashMaxDistance and v.TrashMaxDistance < 1)
		expect.truthy(v.TrashAngleJitter >= 0 and v.TrashAngleJitter < 180 / v.TrashCount) -- pieces never swap places
		expect.equal(type(v.ZoneName), "string")
		expect.equal(Config.Radiation.Zones[v.ZoneName], nil) -- the building zone is not a normal radiation zone
		-- the task that appears when the ventilation breaks: optional, not in the daily list
		expect.equal(v.Task.Mandatory, false)
		expect.equal(type(v.Task.Id), "string")
		expect.equal(type(v.Task.Title), "string")
		expect.falsy(v.Task.Id == Config.Wires.Task.Id)
		for _, task in allTaskDefs() do
			expect.falsy(task.Id == v.Task.Id)
		end
	end)


	t.test("fuel rods config", function()
		local rods = Config.FuelRods
		expect.truthy(rods.SlotCount >= 1)
		expect.truthy(rods.BurnSeconds > 0)
		expect.truthy(rods.RackSize >= 1) -- fresh rods on the rack at the start of a round (no daily refill)
		expect.truthy(#rods.StartFuel <= rods.SlotCount)
		for _, fuel in rods.StartFuel do
			expect.truthy(fuel > 0 and fuel <= 100)
		end
	end)

	-- Players learn refueling right away: the round starts with an empty slot to fill.
	t.test("round starts with at least one empty fuel slot", function()
		expect.truthy(#Config.FuelRods.StartFuel < Config.FuelRods.SlotCount)
	end)

	-- The reactor must explode only after the dashboard has shown Danger.
	t.test("meltdown limits are above the danger thresholds", function()
		expect.truthy(Config.Round.MeltdownTemperature > Config.Reactor.Temperature.Danger)
		expect.truthy(Config.Round.MeltdownPressure > Config.Reactor.Pressure.Danger)
		expect.equal(Config.Round.RestartSeconds, nil) -- replaced by Config.Shift.SummarySeconds
	end)

	-- MVP of the day (user's choice, 2026-11-29)
	t.test("MVP points", function()
		local m = Config.Mvp
		expect.equal(m.MinPlayers, 2) -- playing alone: no MVP
		expect.equal(m.Points.MandatoryTask, 3)
		expect.equal(m.Points.OptionalTask, 2)
		expect.equal(m.Points.Revive, 3)
		expect.equal(m.Points.Valve, 2)
		expect.equal(m.Points.Pressure, 2)
		expect.equal(m.Points.Rod, 1)
	end)

	-- The shift (user's choice, 2026-12-07): no goal day, survive as long as possible; the end screen
	-- shows TOTAL and the record, then PLAY AGAIN / EXIT TO LOBBY; nobody chose in 60 s: to the lobby.
	t.test("shift numbers", function()
		expect.equal(Config.Shift.GoalDays, nil)
		expect.equal(Config.Shift.DecisionSeconds, 60)
		expect.truthy(Config.Shift.RevealStepSeconds > 0 and Config.Shift.RevealStepSeconds <= 2)
		expect.equal(Config.Shift.SummarySeconds, nil) -- replaced by the buttons and DecisionSeconds
	end)

	-- Bankruptcy (user, 2026-12-07): 20 s to pay the debt off with Robux team money
	t.test("bail-out time", function()
		expect.equal(Config.Economy.BailoutSeconds, 20)
		expect.equal(Config.Economy.ForecastAlarmSeconds, 120) -- the money forecast turns red in the last 2 min
	end)

	-- The game-over scene (user, 2026-12-02; the ship in space 2026-12-10): about 7 s until the stats,
	-- the stage far from the map.
	t.test("game-over scene: about 7 s of intro, timings positive", function()
		local cfg = Config.GameOver
		for _, key in { "WarningSeconds", "BlastSeconds", "PullbackSeconds", "ShakeSeconds", "FlashSeconds", "RingSeconds",
			"DriftSeconds", "BreakSeparation", "FireballGrowSeconds", "FireballSize", "SparkLifeSeconds", "SparkEverySeconds",
			"OrbitDegreesPerSecond" } do
			expect.truthy(type(cfg[key]) == "number" and cfg[key] > 0)
		end
		expect.truthy(cfg.FireballSeconds > cfg.FireballGrowSeconds)
		expect.truthy(typeof(cfg.BlastPoint) == "Vector3" and typeof(cfg.EarthPosition) == "Vector3")
		expect.truthy(cfg.EarthPosition.Magnitude > 1000) -- far behind the ship
		for _, f in cfg.FireSpots do
			expect.truthy((f.Side == -1 or f.Side == 1) and typeof(f.Spot) == "Vector3")
		end
		local GameOverScene = require(game:GetService("ReplicatedStorage").Shared.GameOverScene)
		local intro = GameOverScene.introSeconds(cfg)
		expect.truthy(intro >= 6 and intro <= 8)
	end)

	-- the training's demo SHIP BANKRUPT window (user, 2026-12-07): made-up numbers with a debt
	t.test("Tutorial.BankruptDemo: numbers that end in a debt", function()
		local d = Config.Tutorial.BankruptDemo
		expect.truthy(d.Money >= 0 and d.Earned >= 0)
		expect.truthy(d.Fine > d.Money + d.Earned)
	end)

	-- Bankrupt (user, 2026-12-10): the lights go out, a tug flies in and tows the ship home; ~10 s to the stats
	t.test("game-over scene: the towing's timings are in order", function()
		local c = Config.GameOver.Closing
		expect.truthy(c.WindowsStartSeconds > 0 and c.WindowStepSeconds > 0)
		expect.truthy(c.EngineOffSeconds >= 0 and c.EngineFadeSeconds > 0)
		expect.truthy(c.TugArriveAtSeconds + c.TugArriveSeconds <= c.CableSeconds) -- hooked once it is there
		expect.truthy(c.CableSeconds <= c.TowAtSeconds and c.TowAtSeconds <= c.PullbackAtSeconds)
		expect.truthy(c.TowDistance > 0 and c.TowSeconds > 0 and c.PullbackSeconds > 0)
		for _, key in { "CameraOffset", "LookOffset", "FollowCamera", "TugFrom" } do
			expect.truthy(typeof(c[key]) == "Vector3")
		end
		-- the flight from above to the close shot before the bail-out window (a short part of the evening)
		expect.truthy(c.ApproachSeconds > 0 and c.ApproachSeconds <= 6)
		expect.truthy(c.TopHeight > 100 and c.TopBack >= 0)
		local GameOverScene = require(game:GetService("ReplicatedStorage").Shared.GameOverScene)
		local intro = GameOverScene.introSeconds(Config.GameOver, "Bankrupt")
		expect.truthy(intro >= 8 and intro <= 12)
	end)

	-- OutOfFuel (user, 2026-12-10): the engine sputters out, red windows, the ship drifts away
	t.test("game-over scene: out of fuel sputters, turns red and drifts", function()
		local d = Config.GameOver.Dark
		expect.truthy(d.SputterSeconds > 0 and d.RedSeconds >= d.SputterSeconds * 0.5)
		expect.truthy(d.DriftDistance > 0 and d.DriftSeconds > 0 and d.RollDegreesPerSecond >= 0)
		expect.truthy(typeof(d.DriftDirection) == "Vector3" and d.DriftDirection.Magnitude > 0)
	end)

	t.test("game-over scene: the stage is far from the map, the camera ends further out than it starts", function()
		local cfg = Config.GameOver
		expect.truthy(typeof(cfg.StageOrigin) == "Vector3" and cfg.StageOrigin.Magnitude > 5000)
		expect.truthy(cfg.WideDistance > cfg.CloseDistance)
		expect.truthy(type(cfg.SetModel) == "string" and cfg.SetModel ~= "")
		expect.truthy(cfg.AtmosphereDensity >= 0 and cfg.AtmosphereDensity < 0.3) -- thinner than the place's haze
		-- the stage lit at the place's midnight
		expect.truthy(typeof(cfg.OutdoorAmbient) == "Color3" and type(cfg.ExposureCompensation) == "number")
		-- small parts beyond ~500 studs are not drawn at lower graphics quality: keep the camera close
		expect.truthy(cfg.StageScale > 0 and cfg.StageScale <= 1)
		expect.truthy(cfg.WideDistance * cfg.StageScale < 350)
	end)

	t.test("game-over scene: sounds and the Earth picture are asset ids", function()
		local cfg = Config.GameOver
		for _, key in { "ExplosionSoundId", "FireSoundId", "SirenSoundId", "EarthImageId" } do
			expect.truthy(type(cfg[key]) == "string" and string.match(cfg[key], "^rbxassetid://%d+$") ~= nil)
		end
	end)

	-- Galley: every kitchen item is a real item kind and food you can eat or drink.

	t.test("kitchen snacks and coffee are item kinds with an Eat or Drink prompt", function()
		local kinds = { "Coffee" }
		for _, snack in Config.Kitchen.Vending.Snacks do
			table.insert(kinds, snack.Item)
			expect.truthy(snack.Price > 0)
		end
		for _, kind in kinds do
			expect.truthy(Config.Items.Kinds[kind] ~= nil)
			local def = Config.Consumables.Items[kind]
			expect.truthy(def ~= nil)
			expect.truthy(def.Action == "Eat" or def.Action == "Drink")
		end
	end)

	t.test("coffee boosts speed more than nothing for a while", function()
		local coffee = Config.Consumables.Items.Coffee
		expect.truthy(coffee.SpeedBoost > 0)
		expect.truthy(coffee.BoostSeconds > 0)
		expect.truthy(Config.Kitchen.Coffee.Price > 0)
	end)

	t.test("perishable, heatable and fridge food are item kinds", function()
		for _, list in { Config.Kitchen.Spoil.Perishable, Config.Kitchen.Microwave.Heats, Config.Kitchen.Fridge.Accepts } do
			for kind in list do
				expect.truthy(Config.Items.Kinds[kind] ~= nil)
				expect.truthy(Config.Consumables.Items[kind] ~= nil)
			end
		end
	end)

	-- Food that spoils must fit in the fridge, or the fridge is useless for it.
	t.test("every perishable food fits in the fridge", function()
		for kind in Config.Kitchen.Spoil.Perishable do
			expect.truthy(Config.Kitchen.Fridge.Accepts[kind])
		end
	end)

	t.test("the Ready meal is sold in the shop", function()
		local found = false
		for _, entry in Config.Shop.Catalog do
			if entry.Item == "ReadyMeal" then
				found = true
			end
		end
		expect.truthy(found)
	end)

	-- Toilet: the sink is only for looks, it does not wash radiation off.
	t.test("the sink has no gameplay numbers, only how it looks", function()
		local sink = Config.Toilet.Sink :: any
		expect.equal(sink.CleanAmount, nil)
		expect.equal(sink.CooldownSeconds, nil)
		expect.equal(sink.HoldSeconds, 1) -- hold E for 1 s to wash your hands
		expect.truthy(sink.WaterSeconds > 0)
	end)

	t.test("poop: a cooldown, no cap per bowl and a real item", function()
		local poop = Config.Toilet.Poop
		expect.truthy(poop.CooldownSeconds > 0)
		expect.equal((poop :: any).MaxInBowl, nil) -- no limit per bowl
		expect.truthy(poop.Size.X > 0 and poop.Size.Y > 0 and poop.Size.Z > 0)
		expect.equal((poop :: any).InBowlMargin, nil) -- the whole space over the bowl counts
		expect.truthy(Config.Items.Kinds.Poop ~= nil)
		expect.equal(Config.Items.Kinds.Poop.Heavy, false)
		expect.equal(Config.Items.Kinds.Poop.Worthless, true) -- free to make, so it sells for nothing
	end)

	t.test("pee: streams 3 s, then 5 s of waiting", function()
		local pee = Config.Toilet.Pee
		expect.equal(pee.Seconds, 3)
		expect.equal(pee.CooldownSeconds, 5) -- after the stream ends, before the next one can start
		expect.equal(pee.ShowStream, false) -- the yellow stream is switched off for now (sound only)
		expect.truthy(pee.Width > 0)
		expect.truthy(pee.Start.Z < 0 and pee.End.Z < pee.Start.Z) -- in front, then further in front
		expect.truthy(pee.End.Y < pee.Start.Y) -- falls down
	end)

	t.test("toilet sounds are asset ids and doors open a real angle", function()
		local ids = { Config.Toilet.FlushSoundId, Config.Toilet.Sink.SoundId, Config.Toilet.Poop.SoundId, Config.Toilet.Pee.SoundId }
		for _, id in ids do
			expect.truthy(string.match(id, "^rbxassetid://%d+$") ~= nil)
		end
		expect.truthy(Config.Toilet.DoorOpenAngle > 0 and Config.Toilet.DoorOpenAngle <= 180)
		expect.throws(function()
			(Config.Toilet :: any).UseRange = 1
		end)
	end)

	-- Mental exhaustion: the couch has to beat the growth, or resting would be pointless.
	t.test("exhaustion numbers make sense", function()
		local e = Config.Exhaustion
		expect.truthy(e.PerSecond > 0)
		expect.truthy(e.EffectsFrom > 0 and e.EffectsFrom < e.Max)
		expect.truthy(e.RecoverBelow > 0 and e.RecoverBelow < e.Max)
		expect.truthy(e.CouchSeats >= 1)
		local worst = e.PerSecond * (1 + e.RadiationExtra + e.IncidentExtra)
		expect.truthy(e.RestPerSecond > worst)
		expect.truthy(e.BlinkMinSeconds > e.BlinkSeconds and e.BlinkMaxSeconds >= e.BlinkMinSeconds)
		expect.throws(function()
			(e :: any).Max = 1
		end)
	end)

	t.test("reactor and control room config are read-only", function()
		expect.throws(function()
			Config.Reactor.Temperature.Danger = 1
		end)
		expect.throws(function()
			Config.ControlRoom.Cctv.UseRange = 1000
		end)
	end)

	-- Coolant minigame (basement): balance the water in 3 containers to unclog the pipes

	t.test("coolant minigame numbers", function()
		local c = Config.Coolant
		expect.equal(c.Containers, 3)
		expect.equal(c.ShowBelowFlow, 0.8) -- appears when pipe flow drops below 80 %
		expect.equal(c.Divisions, 5) -- each container holds 0 to 5 divisions; a pour moves one
		local cc = c :: any
		expect.equal(cc.PourPerSecond, nil) -- no holding to pour any more
		expect.equal(cc.Tolerance, nil) -- whole divisions: equal means equal
		expect.truthy(c.UseRange > 0)
		-- it must be able to appear: the pipes clog further than the threshold
		expect.truthy(Config.ReactorSim.MinEfficiency < c.ShowBelowFlow)
		expect.equal(c.Task.Mandatory, false)
		expect.equal(Config.Minimap.TaskTargets[c.Task.Id], "Rooms.EngineeringDeck.Props.CoolantPump")
		expect.throws(function()
			(Config.Coolant :: any).Divisions = 1
		end)
	end)

	-- release (user, 2026-12-07): the lobby is published into the start place, the station into the
	-- other one, so players land in the lobby first
	t.test("the lobby is the start place, the station the second place", function()
		expect.equal(Config.Lobby.LobbyPlaceId, 84284668740287) -- the universe's start place
		expect.equal(Config.Lobby.GamePlaceId, 121539753809056)
	end)

	-- background music: quiet, under the station sounds
	t.test("background music numbers", function()
		local m = Config.Music
		expect.equal(m.Folder, "Music") -- SoundService.StationSounds.Music
		expect.near(m.Volume, 0.105) -- the station: 30 % quieter than 0.15 (user, 2026-12-07)
		expect.equal(m.LobbyVolume, 0.15) -- the lobby stays as it was
		expect.truthy(m.FadeSeconds > 0 and m.FadeSeconds <= 3)
		-- the lobby place's songs (user, 2026-12-07)
		expect.equal(#m.LobbySongs, 3)
		for _, id in m.LobbySongs do
			expect.truthy(string.match(id, "^rbxassetid://%d+$") ~= nil)
		end
		expect.throws(function()
			(Config.Music :: any).Volume = 1
		end)
	end)

	-- the pour animation: the container flies over, pours, comes back; short enough not to drag
	t.test("coolant pour animation timings", function()
		local p = Config.Coolant.Pour
		for _, key in { "FlySeconds", "PourSeconds", "ReturnSeconds" } do
			expect.truthy(type(p[key]) == "number" and p[key] > 0)
		end
		expect.truthy(p.FlySeconds + p.PourSeconds + p.ReturnSeconds <= 1.2)
		expect.throws(function()
			(Config.Coolant.Pour :: any).PourSeconds = 5
		end)
	end)

	-- Server room: a random server breaks (memory minigame), the wiring breaks on its own (wires)

	t.test("server repair minigame numbers", function()
		local c = Config.ServerRepair
		expect.equal(c.Buttons, 9) -- a 3x3 screen
		expect.equal(c.StartLength, 3)
		expect.equal(c.DaysPerExtra, 5) -- one more button every 5 days
		expect.equal(c.LitSeconds, 0.6)
		expect.equal(c.GapSeconds, 0.25)
		expect.equal(c.StartDelay, 1)
		expect.truthy(c.UseRange > 0)
		expect.equal(c.Task.Mandatory, false)
		expect.truthy(c.Task.Id ~= Config.Wires.Task.Id) -- two separate tasks
	end)

	t.test("the servers and the wiring wear out separately", function()
		local ids = {}
		for _, system in Config.Wear.Systems do
			ids[system.Id] = system
		end
		expect.truthy(ids.Servers ~= nil)
		expect.truthy(ids.Wiring ~= nil)
		expect.equal(ids.Wiring.Label, "Wiring")
	end)

	t.test("the minimap points to the broken server and to the wire panel", function()
		local byAttribute = {}
		for _, incident in Config.Minimap.Incidents do
			byAttribute[incident.Attribute] = incident
		end
		local server = byAttribute.ServerFault
		expect.truthy(server ~= nil)
		expect.equal(server.IndexAttribute, "BrokenServer")
		expect.equal(#server.Targets, 6)
		expect.equal(server.Targets[1], "Rooms.LifeSupport.Props.Server1")
		expect.equal(byAttribute.WiringFault.Targets[1], "Rooms.LifeSupport.Props.WirePanel")
		expect.equal(byAttribute.ServerMalfunction, nil) -- the two faults have their own markers
	end)

	t.test("puddles: a new puddle every 120-180 s, a mop for 5 puddles, a water and a toxic kind", function()
		local cfg = Config.Puddles
		expect.equal(cfg.RespawnMinSeconds, 120)
		expect.equal(cfg.RespawnMaxSeconds, 180)
		expect.equal(cfg.MopDurability, 5)
		expect.truthy(cfg.MopSeconds > 0 and cfg.MopRange > 0 and cfg.Size > 0)
		expect.truthy(cfg.TripRadius > 0 and cfg.TripSeconds > 0 and cfg.SlideSpeed > 0)
		expect.truthy(cfg.ToxicEmitRate > 0)
		expect.falsy(cfg.Kinds.Water.Toxic)
		expect.truthy(cfg.Kinds.Toxic.Toxic)
		expect.throws(function()
			cfg.MopDurability = 1
		end)
	end)

	t.test("the mop, its stick and cloth are item kinds; the mop is sold under Tools", function()
		for _, kind in { "Mop", "MopStick", "MopCloth" } do
			expect.truthy(Config.Items.Kinds[kind] ~= nil)
		end
		local found = nil
		for _, entry in Config.Shop.Catalog do
			if entry.Item == "Mop" then
				found = entry
			end
		end
		expect.truthy(found ~= nil)
		expect.equal(found.Section, "Tools")
		expect.truthy(found.Price > 0)
	end)

	t.test("seating: sit range is a positive number", function()
		expect.equal(type(Config.Seating.SitRange), "number")
		expect.truthy(Config.Seating.SitRange > 0)
	end)

	t.test("hud: animation timings, health levels and small-screen scaling are sane", function()
		local hud = Config.Hud
		expect.truthy(hud.SlideSeconds > 0 and hud.SlideSeconds <= 1)
		expect.truthy(hud.FlashCount >= 1 and hud.FlashCount == math.floor(hud.FlashCount))
		expect.truthy(hud.FlashSeconds > 0)
		expect.truthy(hud.DoneFlashSeconds > 0)
		expect.truthy(hud.HealthCriticalBelow > 0 and hud.HealthCriticalBelow < hud.HealthLowBelow and hud.HealthLowBelow < 1)
		expect.truthy(hud.DesignHeight > 0)
		expect.truthy(hud.MinScale > 0 and hud.MinScale <= 1)
		-- the task panel: see-through but still there, a short fade after the day-start flashes
		expect.truthy(hud.TaskPanelTransparency > 0 and hud.TaskPanelTransparency < 1)
		expect.truthy(hud.TaskPanelFadeSeconds > 0 and hud.TaskPanelFadeSeconds <= 2)
		expect.truthy(table.isfrozen(hud))
		-- the hazmat helmet visor: light tint, a see-through mask, a quick fade
		expect.truthy(hud.VisorTintTransparency >= 0.8 and hud.VisorTintTransparency < 1)
		expect.truthy(hud.VisorMaskTransparency >= 0 and hud.VisorMaskTransparency < 0.5)
		expect.truthy(hud.VisorInset > 0 and hud.VisorCornerRadius > hud.VisorInset)
		expect.truthy(hud.VisorFadeSeconds > 0 and hud.VisorFadeSeconds <= 1)
		-- the key that folds / opens the task panel
		expect.equal(typeof(hud.TaskPanelKey), "EnumItem")
		expect.equal(hud.TaskPanelKey.EnumType, Enum.KeyCode)
	end)

	t.test("panel ui: shake, flash and sound settings are sane", function()
		local c = Config.PanelUi
		expect.truthy(c.ShakePixels > 0 and c.ShakeSeconds > 0 and c.FlashSeconds > 0)
		for _, key in { "ClickSoundId", "DoneSoundId", "ErrorSoundId" } do
			expect.equal(type(c[key]), "string")
			expect.truthy(#c[key] > 0)
		end
		expect.truthy(c.ErrorSoundSpeed > 0)
		expect.truthy(c.Volume >= 0 and c.Volume <= 1)
		expect.truthy(c.FitMargin >= 0 and c.FitMargin < 50) -- windows shrink to fit the screen
	end)

	-- Fires: only from breakdowns, more likely every day; 3 s of powder put one out

	t.test("fire numbers", function()
		local f = Config.Fire
		expect.equal(f.ChanceStart, nil) -- the chance comes from Config.Difficulty
		expect.equal(f.PutOutSeconds, 3)
		expect.near(f.RegrowPerSecond, 0.5)
		expect.equal(f.DamagePerSecond, 10)
		expect.equal(f.BurnRange, 4)
		expect.truthy(f.SprayMargin > 0 and f.SprayGraceSeconds > 0)
		expect.truthy(Config.Sounds.Clips.Fire ~= nil)
	end)

	t.test("every breakable system can catch fire at the object the minimap marks", function()
		local incidents = {}
		for _, incident in Config.Minimap.Incidents do
			incidents[incident.Attribute] = incident
		end
		local ids = {}
		for _, system in Config.Fire.Systems do
			ids[system.Id] = true
			expect.truthy(type(system.Room) == "string")
			local breakdown = incidents[system.Fault]
			expect.truthy(breakdown ~= nil)
			expect.equal(system.IndexAttribute, breakdown.IndexAttribute)
			expect.equal(system.Targets, breakdown.Targets)
			local fire = incidents["Fire_" .. system.Id]
			expect.truthy(fire ~= nil and fire.Fire == true)
			expect.equal(fire.IndexAttribute, "FireAt_" .. system.Id)
			expect.equal(fire.Targets, system.Targets)
		end
		for _, system in Config.Wear.Systems do
			expect.truthy(ids[system.Id])
		end
	end)

	t.test("a fire is hard to miss: orange lamps, a banner, orange screen edges near it", function()
		local f = Config.Fire
		expect.truthy(f.NearRange > f.BurnRange)
		local lamp = f.Lamp
		expect.truthy(lamp.PulseSeconds > 0)
		expect.truthy(typeof(lamp.LightColor) == "Color3" and typeof(lamp.LampLow) == "Color3" and typeof(lamp.LampHigh) == "Color3")
		expect.truthy(lamp.LightHigh > lamp.LightLow)
		expect.truthy(f.EdgeMaxOpacity > 0 and f.EdgeMaxOpacity <= 1)
		expect.truthy(f.EdgePulseSeconds > 0)
		-- the plate sits right under the day timer (top 12, 40 tall)
		expect.equal(f.BannerTop, nil) -- the plates' place is Config.AlertPlates now
	end)
	-- the alarm plates under the day timer (reactor, fire): one stack, under the HUD and the windows
	t.test("AlertPlates: right under the day timer, under the HUD and every window, over the fire's screen edges", function()
		local a = Config.AlertPlates
		expect.equal(a.Top, 58)
		expect.truthy(a.Height > 0 and a.Gap >= 0)
		expect.truthy(a.DisplayOrder < 10) -- the HUD
		expect.truthy(a.DisplayOrder > 5) -- the orange screen edges near a fire
	end)
	-- playtest: carrying a fuel rod filled the radiation far too fast (a fresh rod 25 s, a spent
	-- one 12 s). Solar storms are the main source now (user, 2026-12-14): everything inside the ship is
	-- half as strong as it was: about 2 minutes for a fresh rod, half that for a spent one.
	t.test("radiation inside the ship is weak: a fuel rod fills it in about 2 minutes (spent: half that)", function()
		local r = Config.Radiation
		local fresh = r.Max / r.FreshRodRate
		local spent = r.Max / r.SpentRodRate
		expect.truthy(fresh >= 110 and fresh <= 140)
		expect.near(spent, fresh / 2, 1e-6)
		expect.near(r.Zones.ReactorRoom.Rate, 0.2)
		expect.near(r.Zones.GarbageRoom.Rate, 0.075)
		expect.near(Config.Ventilation.BackgroundMax, 0.25)
		expect.near(Config.Puddles.ToxicEmitRate, 0.1)
	end)
	-- difficulty in steps (user, 2026-12-07): every 3 days a harder tier, NIGHTMARE from day 13 for good
	t.test("Difficulty: 5 tiers of 3 days, each one harder, the user's numbers", function()
		local d = Config.Difficulty
		expect.equal(d.DaysPerTier, 3)
		expect.truthy(d.NoticeDelaySeconds >= 2.5) -- after the money's notice (2.5 s on screen)
		expect.truthy(d.NoticeSeconds > 2.5 and d.NoticeSeconds <= 15)
		expect.near(d.QuotaSpread, 0.1)
		expect.equal(#d.Tiers, 5)
		local names = {}
		for i, tier in d.Tiers do
			table.insert(names, tier.Name)
			if i > 1 then
				local prev = d.Tiers[i - 1]
				expect.truthy(tier.Wear > prev.Wear and tier.Heat > prev.Heat and tier.Fire > prev.Fire)
				expect.truthy(tier.Quota > prev.Quota and tier.MandatoryPicks >= prev.MandatoryPicks)
			end
			expect.truthy(tier.Fire <= 1)
			expect.truthy(tier.MandatoryPicks <= #Config.Tasks.MandatoryPool)
		end
		expect.equal(table.concat(names, ","), "NORMAL,HARD,VERY HARD,EXTREME,NIGHTMARE")
		-- day 1 plays as before
		local first = d.Tiers[1]
		expect.equal(first.Wear, 1)
		expect.equal(first.Heat, 1)
		expect.near(first.Fire, 0.2)
		expect.equal(first.Quota, 35000)
		expect.equal(first.MandatoryPicks, 1)
		-- the systems read the same table
		expect.equal(Config.Wear.Difficulty, d)
		expect.equal(Config.Fire.Difficulty, d)
		expect.equal(Config.ReactorSim.Difficulty, d)
		expect.equal(Config.Economy.Difficulty, d)
	end)
	-- the world records (user, 2026-12-07): ALL TIME + THIS WEEK, top 10
	t.test("Leaderboard: store names, top 10, a rank page and a refresh time", function()
		local l = Config.Leaderboard
		expect.equal(type(l.AllTimeStore), "string")
		expect.equal(type(l.WeekStorePrefix), "string")
		expect.equal(l.TopCount, 10)
		expect.truthy(l.RankPageSize >= l.TopCount and l.RankPageSize <= 100) -- one page of GetSortedAsync
		expect.truthy(l.RefreshSeconds >= 60) -- DataStore budget
	end)

	t.test("a sick body coughs from 60 % every 30 s, the RAD bar alarms from 80 %", function()
		local r = Config.Radiation
		expect.equal(r.CoughFrom, 60)
		expect.equal(r.CoughEverySeconds, 30)
		expect.equal(r.BarAlarmFrom, 80)
		expect.truthy(r.BarAlarmPulseSeconds > 0)
		expect.truthy(typeof(r.BarAlarmColor) == "Color3")
		local clip = Config.Sounds.Clips.Cough
		expect.truthy(clip ~= nil and string.match(clip.Id, "^rbxassetid://%d+$") ~= nil)
	end)

	t.test("the mop is seen by its cloth, sweeps while mopping and sounds wet", function()
		expect.truthy(Config.Items.Kinds.Mop.MopView == true)
		expect.truthy(Config.Puddles.MopSwingsPerSecond > 0)
		expect.truthy(Config.Puddles.MopSwingWidth > 0)
		local clip = Config.Sounds.Clips.Mopping
		expect.truthy(clip ~= nil and string.match(clip.Id, "^rbxassetid://%d+$") ~= nil)
		-- only the strokes, looped: a stroke at once and a second one before the mop is done
		expect.truthy(type(clip.From) == "number" and type(clip.To) == "number" and clip.From < clip.To)
		expect.truthy(clip.To - clip.From <= Config.Puddles.MopSeconds)
	end)

	-- Flight: energy turns into km; a first cycle's quota should read as a real trip.
	t.test("flight converts energy to a positive distance", function()
		expect.equal(type(Config.Flight.KmPerMJ), "number")
		expect.truthy(Config.Flight.KmPerMJ > 0)
		local firstQuotaKm = Config.Difficulty.Tiers[1].Quota * Config.Flight.KmPerMJ
		expect.truthy(firstQuotaKm >= 100000)
	end)

	-- planets on the route (user, 2026-12-10): honest km in route order, each one at least as fast
	t.test("flight: the planets are in route order, named, and never slow the ship down", function()
		local planets = Config.Flight.Planets
		expect.truthy(type(planets) == "table" and #planets >= 5)
		expect.equal(planets[1].Name, "Moon")
		local lastDistance, lastSpeed = 0, Config.Flight.KmPerMJ
		for _, p in planets do
			expect.truthy(type(p.Name) == "string" and #p.Name > 0)
			expect.truthy(p.Distance > lastDistance)
			expect.truthy(p.KmPerMJ >= lastSpeed)
			lastDistance, lastSpeed = p.Distance, p.KmPerMJ
		end
	end)

	-- the first cycle's plan reaches about the Moon; the Moon is passed early in cycle 2
	t.test("flight: the Moon is just beyond the first cycle's plan", function()
		local firstQuotaKm = Config.Difficulty.Tiers[1].Quota * Config.Flight.KmPerMJ
		local moon = Config.Flight.Planets[1].Distance
		expect.truthy(moon > firstQuotaKm and moon < 2 * firstQuotaKm)
	end)

	-- out of fuel (user, 2026-12-10): a warning, then 30 s to find or buy fuel; checked every second or so
	t.test("flight: the out-of-fuel countdown is 30 s, checked often enough", function()
		expect.equal(Config.Flight.OutOfFuelSeconds, 30)
		expect.equal(type(Config.Flight.CheckSeconds), "number")
		expect.truthy(Config.Flight.CheckSeconds > 0 and Config.Flight.CheckSeconds <= 1)
	end)

	t.test("flight: the shop sells fuel, so a team with money can always fly on", function()
		local Flight = require(game:GetService("ReplicatedStorage").Shared.Flight)
		expect.truthy(Flight.cheapestFuelPrice(Config.Shop.Catalog) ~= nil)
	end)

	-- the cycle's plan is a distance for players (user, 2026-12-10); the Id stays (task links use it)
	t.test("tasks: the quota task is the cycle's distance", function()
		local quota = nil
		for _, def in Config.Tasks.Fixed do
			if def.Id == "ProduceEnergy" then
				quota = def
			end
		end
		expect.truthy(quota ~= nil)
		expect.equal(quota.Title, "Fly the cycle's distance")
		expect.truthy(quota.Mandatory)
	end)

	-- the training's quota step names the task as the task list does (user, 2026-12-10)
	t.test("tutorial: the energy step says the cycle's distance, not the energy quota", function()
		local energy = nil
		for _, s in Config.Tutorial.Steps do
			if s.Id == "Energy" then
				energy = s
			end
		end
		expect.truthy(energy ~= nil)
		expect.truthy(string.find(energy.Text, "fly the cycle's distance", 1, true) ~= nil)
		expect.equal(string.find(energy.Text, "energy quota", 1, true), nil)
		expect.equal(energy.Until, "Task:ProduceEnergy")
	end)

	-- the ship's rooms (user, 2026-12-10): the minimap and every text players see name the new
	-- rooms, none of the old station's
	t.test("minimap: the ship's rooms and the engineering deck level", function()
		local labels = {}
		for _, room in Config.Minimap.Rooms do
			labels[room.Label] = room.Path
		end
		expect.deepEqual(labels, {
			["Bridge"] = "Bridge",
			["Galley"] = "Rooms.Galley",
			["Toilet"] = "Rooms.Toilet",
			["Crew Quarters"] = "Rooms.CrewQuarters",
			["Power Room"] = "Rooms.PowerRoom",
			["Life Support"] = "Rooms.LifeSupport",
			["Cargo Bay"] = "Rooms.CargoBay",
			["Recycling"] = "Rooms.Recycling",
			["Decon"] = "Rooms.Decontamination",
			["Engine Room"] = "Rooms.EngineRoom",
			["Engineering Deck"] = "Rooms.EngineeringDeck",
		})
		expect.equal(Config.Minimap.Levels[2].Name, "Engineering")
	end)

	-- the ship 1.5x (user, 2026-12-10): the engine room is 39 studs from its ceiling lamps to the pit
	-- floor, the engineering deck 24; their lamps must reach the floor. Main deck lamps keep their own range.
	t.test("lamp ranges reach the floors of the ship's tall rooms", function()
		local zones = Config.Lighting.Zones
		expect.truthy(zones.Reactor.Range >= 40 and zones.Reactor.Range <= 60) -- PointLight range is at most 60
		expect.truthy(zones.Basement.Range >= 26 and zones.Basement.Range <= 60)
		expect.equal(zones.Industrial.Range, nil)
		expect.equal(zones.Living.Range, nil)
	end)

	t.test("map paths name the ship's bridge, not the old control room", function()
		local targets = Config.Minimap.TaskTargets
		expect.equal(targets.CheckReactor, "Bridge.ReactorMonitor")
		expect.equal(targets.InspectCameras, "Bridge.CctvMonitor")
		expect.equal(targets.Announcement, "Bridge.Microphone")
		expect.equal(targets.ProduceEnergy, "EngineCore.FuelRodPanel")
		for _, s in Config.Tutorial.Steps do
			for _, path in { s.Target, s.Look } do
				if type(path) == "string" then
					expect.equal(string.find(path, "ControlRoom", 1, true), nil)
				end
			end
		end
	end)

	t.test("no text players see names a room of the old station", function()
		local OLD = { "basement", "server room", "substation", "storage warehouse", "warehouse", "control room", "kitchenette", "living quarters", "reactor hall", "reactor core room" }
		local texts = {}
		for _, s in Config.Tutorial.Steps do
			table.insert(texts, s.Text)
		end
		for _, list in { Config.Tasks.Fixed, Config.Tasks.MandatoryPool, Config.Tasks.OptionalPool } do
			for _, def in list do
				table.insert(texts, def.Title)
			end
		end
		for _, p in Config.RobuxShop.Products do
			table.insert(texts, p.Description)
		end
		for _, system in Config.Fire.Systems do
			table.insert(texts, system.Room)
		end
		for _, room in Config.Minimap.Rooms do
			table.insert(texts, room.Label)
		end
		for _, text in texts do
			local lower = string.lower(text)
			for _, old in OLD do
				expect.equal(string.find(lower, old, 1, true), nil)
			end
		end
	end)

	t.test("fires name the ship's rooms", function()
		local rooms = {}
		for _, system in Config.Fire.Systems do
			rooms[system.Id] = system.Room
		end
		expect.equal(rooms.Power, "Power Room")
		expect.equal(rooms.Servers, "Life Support")
		expect.equal(rooms.Wiring, "Life Support")
		expect.equal(rooms.Ventilation, "Life Support")
	end)

	-- the records are km now: new stores (the old ones held days of the old game)
	t.test("leaderboard: the stores hold the distance", function()
		expect.equal(Config.Leaderboard.AllTimeStore, "BestDistance_v1")
		expect.equal(Config.Leaderboard.WeekStorePrefix, "BestDistanceWeek_")
	end)
end
