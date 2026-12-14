--!strict
-- All balance numbers live here so they are easy to tweak in one place.

local Config = {}

-- Difficulty in steps (user, 2026-12-07; rules: Shared.Difficulty). Every DaysPerTier days a harder
-- tier, the last one stays for good; nothing changes between steps. Wear: systems wear out this many
-- times faster than on day 1; Heat: rods heat this many times more; Fire: the chance a breakdown
-- starts a fire; Quota: MJ, random +-QuotaSpread every day; MandatoryPicks: random mandatory tasks
-- besides the fixed ones (Config.Tasks, at most the pool's 4). Wear, Fire, ReactorSim and Economy
-- read it through their Difficulty field. The first day of a new tier is told in the morning.
local DIFFICULTY = table.freeze({
	DaysPerTier = 3,
	QuotaSpread = 0.1,
	NoticeDelaySeconds = 3, -- the new tier's morning notice comes after the money's (2.5 s on screen)...
	NoticeSeconds = 7, -- ...and stays this long
	Tiers = table.freeze({
		table.freeze({ Name = "NORMAL", Wear = 1, Heat = 1, Fire = 0.2, Quota = 35000, MandatoryPicks = 1 }), -- days 1-3
		table.freeze({ Name = "HARD", Wear = 1.5, Heat = 1.2, Fire = 0.35, Quota = 44000, MandatoryPicks = 2 }), -- 4-6
		table.freeze({ Name = "VERY HARD", Wear = 2, Heat = 1.4, Fire = 0.5, Quota = 53000, MandatoryPicks = 2 }), -- 7-9
		table.freeze({ Name = "EXTREME", Wear = 2.5, Heat = 1.6, Fire = 0.6, Quota = 61000, MandatoryPicks = 3 }), -- 10-12
		table.freeze({ Name = "NIGHTMARE", Wear = 3, Heat = 1.8, Fire = 0.7, Quota = 70000, MandatoryPicks = 4 }), -- 13+
	}),
})
Config.Difficulty = DIFFICULTY

Config.Movement = table.freeze({
	WalkSpeed = 16, -- studs per second, normal walking
	SprintSpeed = 24, -- studs per second while holding Shift
})

-- Spam protection for every RemoteEvent (server RemoteGuard, rules: Shared.RateLimit): each player
-- may fire each event Rate times a second, with a reserve of Burst at once; more is dropped. KickDrops
-- dropped messages within KickWindowSeconds (no person clicks that fast) kick the player (in Studio
-- only a warning). The busiest honest sender is the extinguisher's aim, 10 a second.
Config.RemoteGuard = table.freeze({
	Rate = 15,
	Burst = 30,
	KickDrops = 200,
	KickWindowSeconds = 10,
	KickMessage = "Disconnected: too many requests",
})

-- Slipping (puddles, banana peels; Shared.TripFall, played by the client's EffectController): the
-- body tips backwards around its feet onto its back while the feet slide forward (the slide speed
-- comes with the trip), then glides on along the floor on its back, slowing down (user's choice,
-- 2026-12-05: a slip should carry you, ~12 studs in all), stays down until the player presses a
-- movement key, then gets up. The glide stops before a wall, a step or the edge of the floor.
Config.Trip = table.freeze({
	FallSeconds = 0.45, -- standing to lying
	GetUpSeconds = 0.5, -- lying to standing
	WallPadding = 1, -- studs the sliding feet and the falling head stay away from walls
	GlideDistance = 7, -- studs the lying body glides on after the fall (the fall itself slides ~5)
	GlideSeconds = 0.8, -- how long the glide takes, slowing to a stop
	FloorStep = 1, -- studs between the floor checks along the glide
	FloorTolerance = 0.5, -- studs up or down the floor may change and still count as the same floor
})

-- The first-person camera never goes into or through a ceiling or wall (Shared.CameraGuard): a ray from
-- the body to the eye; a hit pulls the eye back in front of it.
Config.CameraGuard = table.freeze({
	Margin = 0.3, -- studs the eye stays in front of what it hit
})

-- The player's character. The map is built bigger than the default R6 body (doorways are 10 tall),
-- so the whole character is scaled up (Shared.CharacterScale); the first-person camera stays in its
-- head, so the eye is ~4.5 * Scale above the floor. Walk and sprint speeds above are not scaled.
Config.Character = table.freeze({
	Scale = 1.3, -- times the default size: 6.5 studs tall, 2.6 wide, eye ~5.85 above the floor
})

-- Bunk beds in the living quarters (BunkServer, Shared.Bunk). The room is too low to stand on a top
-- bunk, so climbing the ladder sits you on the top bunk's edge; walking into the lower bunk sits you on
-- it. Jump to get up: you land on the floor in front of the bed. Distances are in the bed part's frame
-- (front = its +Z side, foot end = its +X side, where the model's ladder is).
Config.Bunk = table.freeze({
	LadderFromFoot = 1.2, -- studs from the bed's foot end to the middle of the ladder
	LadderFront = 0.35, -- the climbable side of the ladder is this far in front of the bed (flush with the
	-- model's ladder and posts: further out, people walking along the beds catch on it and climb)
	TopSeatWidth = 2.4,
	TopSeatDepth = 4, -- the top seat reaches out over the ladder so a climber touches it
	TopSeatReach = 1.6, -- how far past the bed's front it reaches
	LowSeatDepth = 3, -- the lower bunk's seat runs along the front edge, this deep
	LowSeatGap = 1, -- room left at the head end and before the ladder (someone on the ladder is 2.6 wide)
	LowSeatSink = 0.6, -- the lower seat sits this far down in the mattress, so the head clears the top bunk
	LowZoneGap = 1, -- the lower bunk's sit zone stops this far below the top bed part (its frame hangs there)
	SeatThickness = 0.4,
	ReseatDelay = 1, -- seconds a seat stays off after you get up, so you don't fall straight back onto it
	StandOut = 3, -- studs in front of the bed where you stand after getting up
	StandHeight = 4.5, -- root part above the floor there (the body is 6.5 tall, the root at ~3.9)
})

-- Reactor telemetry shown on the Control Room dashboard.
-- Start   = value at the start of a round (until the reactor simulation drives it)
-- BadWhen = "High" (alarm when the value climbs) or "Low" (alarm when it drops); nil = no alarm
-- Warning / Danger = thresholds; the threshold value itself already counts
Config.Reactor = table.freeze({
	Temperature = table.freeze({ Start = 280, Warning = 600, Danger = 800, BadWhen = "High" }), -- °C
	Radiation = table.freeze({ Start = 0.2, Warning = 5, Danger = 20, BadWhen = "High" }), -- mSv/h
	Fuel = table.freeze({ Start = 100, Warning = 30, Danger = 10, BadWhen = "Low" }), -- %
	Power = table.freeze({ Start = 0 }), -- MW, no alarm
	Pressure = table.freeze({ Start = 150, Warning = 180, Danger = 200, BadWhen = "High" }), -- bar
})

-- Reactor warnings (rules: Shared.ReactorAlarm; ReactorAlarmServer, client ReactorAlarmController).
-- While a watched reading is at its Danger level (Config.Reactor): a red plate under the day timer
-- names it (Config.AlertPlates, the fire plate's look), the lamps pulse red and the siren sounds
-- in bursts (user's choices, 2026-12-05: the plate instead of the centre pop-up, a quieter siren).
Config.ReactorAlarm = table.freeze({
	Stats = table.freeze({ "Temperature", "Pressure" }), -- low fuel is no alarm (user's choice, 2026-12-05)
	SirenHoldSeconds = 3, -- the alarm keeps going this long after the last Danger reading (no stutter at the line)
	SirenOnSeconds = 6, -- the siren sounds this long (from the start of its sound)...
	SirenOffSeconds = 15, -- ...then stays quiet this long, and again, while the alarm lasts
	SirenVolume = 0.6, -- the power-cut siren's sound (Config.Power.SirenSoundId)
	InTraining = false, -- the training shift can't explode: no alarms there
	-- the lamps while critical: red, pulsing
	PulseSeconds = 1.2, -- one pulse
	LightColor = Color3.fromRGB(255, 40, 30),
	LightLow = 0.15, -- light brightness at the dark end of a pulse
	LightHigh = 1.2, -- and at the bright end
	LampLow = Color3.fromRGB(70, 8, 8), -- the lamp's own colour, dark end
	LampHigh = Color3.fromRGB(255, 50, 40),
	-- the plate: "REACTOR CRITICAL: TEMPERATURE, PRESSURE"
	Names = table.freeze({ Temperature = "TEMPERATURE", Pressure = "PRESSURE" }),
})

-- Reactor simulation (server). The power setting (control panel in the Control Room, 0..1) drives
-- the heat, the output and the radiation. Temperature moves toward a balance point:
--   balance = BaseTemperature + HeatPerRod * workingRods * power / cooling
--   cooling = (BaseCooling + ValveCooling while the valve is open) * pipe flow * pumps * upgrades
-- The cooling without the valve is weak: at the default power the reactor keeps heating up and the
-- players cool it with the valve mini game (Config.Valve) or by lowering the power.
-- 3 rods at 50 %: 40 + 6.3 / 0.006 = 1090 °C without the valve, 40 + 6.3 / 0.024 = 302 °C with it.
Config.ReactorSim = table.freeze({
	TickSeconds = 0.5, -- how often the server recalculates the reactor
	BaseTemperature = 40, -- °C with no working rods
	StartTemperature = 280, -- °C at the start of a round
	DefaultPower = 0.5, -- power setting at the start of a round (user's choice: 50 %)
	HeatPerRod = 4.2, -- °C per second added by each working rod at 100 % power
	BaseCooling = 0.006, -- share of the extra heat removed per second with the valve closed
	ValveCooling = 0.018, -- extra cooling while the valve is open (after a won valve mini game)
	BasePressure = 100, -- bar at BaseTemperature
	PressurePerDegree = 0.13, -- bar per °C above BaseTemperature
	BaseRadiation = 0.2, -- mSv/h with no working rods
	RadiationPerRod = 0.6, -- mSv/h per working rod at 100 % power (0.3 at the default 50 %)
	OverheatRadiationFrom = 600, -- °C; above this radiation climbs fast
	RadiationPerOverheatDegree = 0.05, -- mSv/h per °C above OverheatRadiationFrom
	PowerPerRod = 80, -- MW per working rod at 100 % power (3 rods at 50 % = 120 MW)
	-- Basement: things that push the reactor out of balance
	CloggingPerSecond = 0.4 / 420, -- pipes lose 40 % of their flow over a ~7 min day
	MinEfficiency = 0.6, -- pipes never get worse than 60 %; only the coolant minigame cleans them (Config.Coolant)
	Difficulty = DIFFICULTY, -- rods heat more with the tier (Heat)
	CoolingPerUpgradeLevel = 0.25, -- each Cooling system upgrade level adds 25 % cooling (Config.Upgrades)
	PressureBuildupPerSecond = 5 / 60, -- extra pressure: +5 bar per minute
	PressureSlowdownPerUpgradeLevel = 0.25, -- each Pressure system upgrade level: the buildup is 25 % slower
	TerminalUseRange = 8, -- studs from the reactor panel on the ledge (E opens its window)
})

-- Power & blackouts: a breaker at the outdoor substation trips; lights and cooling pumps lose power
-- (CCTV and intercom already switch off on FacilityState.Blackout) until a player resets it.
-- When a blackout happens is decided by the power grid's wear (Config.Wear).
Config.Power = table.freeze({
	OverloadPower = 200, -- MW; above this the output counts as too high on the reactor checklist (Config.ReactorCheck)
	PumpsDuringBlackout = 0.3, -- cooling pumps work at 30 % without power
	UseRange = 8, -- studs from the breaker
	EmergencyBrightness = 0.25, -- red emergency lights during a blackout
	SirenSoundId = "rbxassetid://9119661709", -- Pro Sound Effects alarm, 11 s
})

-- Station lighting (rules: Shared.StationLighting, applied by LightingServer, animated by the client
-- LightingController). Warm "lamp" light on the whole station: incandescent bulbs, dim, cosy.
-- Each lamp's zone is its LightZone attribute; Keep = desk/bedside lamps left as built.
-- During a blackout PowerServer turns every lamp red (Config.Power.EmergencyBrightness).
Config.Lighting = table.freeze({
	DefaultZone = "Industrial",
	Zones = table.freeze({
		-- corridors, storage, garbage, servers, control room, decon, toilet
		Industrial = table.freeze({
			Color = Color3.fromRGB(255, 196, 140),
			LampColor = Color3.fromRGB(255, 214, 160),
			Brightness = 0.7,
			Shadows = true,
		}),
		-- reactor hall: dimmer, the blue core glow and the amber beacons stand out. Range: the ship's
		-- engine room is 39 studs from the ceiling lamps down to the pit floor
		Reactor = table.freeze({
			Color = Color3.fromRGB(255, 186, 120),
			LampColor = Color3.fromRGB(255, 205, 150),
			Brightness = 0.4,
			Range = 44,
			Shadows = true,
		}),
		-- living quarters and kitchenette: the warmest
		Living = table.freeze({
			Color = Color3.fromRGB(255, 178, 105),
			LampColor = Color3.fromRGB(255, 200, 135),
			Brightness = 0.8,
			Shadows = false,
		}),
		-- basement (the ship's engineering deck, 24 studs high): dim orange work lamps
		Basement = table.freeze({
			Color = Color3.fromRGB(255, 145, 70),
			LampColor = Color3.fromRGB(255, 165, 90),
			Brightness = 0.5,
			Range = 28,
			Shadows = false,
		}),
	}),
	-- old lamps with Flicker = true blink now and then
	FlickerEvery = 9, -- seconds between blinks of one lamp
	FlickerSeconds = 0.6, -- how long a blink series lasts
	FlickerBlinks = 3, -- blinks in one series
	FlickerLow = 0.35, -- brightness multiplier while dimmed
	-- reactor core glow ring
	CoreColor = Color3.fromRGB(111, 230, 255), -- Core Glow
	CorePulseMin = 0.5,
	CorePulseMax = 1.3,
	CorePulsePeriod = 3, -- seconds per pulse
	CoreRange = 28,
	-- amber beacons in the reactor hall (Workspace.Ship.Beacons)
	BeaconColor = Color3.fromRGB(255, 170, 40),
	BeaconBrightness = 2,
	BeaconRange = 30,
	BeaconSpinSeconds = 2.5, -- one turn
	UpdateHz = 30, -- client animation updates per second
})

-- The breaker mini game (rules: Shared.BreakerGame): E on the tripped breaker opens three phases
-- L1..L3, each with a slider and a needle. A slider moves its own needle and Link times as much the
-- other two. All needles in the green zone, then the MAIN lever: power back. The lever too early:
-- an electric shock (ShockDamage, none in the training shift) and the needles fly apart.
-- Needles and the zone are on a 0..1 dial.
Config.Breaker = table.freeze({
	Phases = 3,
	Link = 0.35, -- how much a slider moves the other needles (its own: 1)
	Target = 0.5, -- the middle of the green zone
	ZoneWidth = 0.12, -- the whole green zone (Target +- 0.06)
	SolutionMin = 0.15, -- the answer's sliders lie in 0.15..0.85 (never pinned to an end)
	SolutionMax = 0.85,
	StartTries = 20, -- random start positions tried before the fallback
	MinSeconds = 1.5, -- a lever sooner than this after the puzzle appeared is ignored (no human is that fast)
	ShockDamage = 15, -- HP (user's choice, 2026-11-28)
	UseRange = 8, -- studs from the breaker
})

-- "Check the reactor" (ReactorCheckServer): E on the Control Room reactor monitor opens a checklist
-- of reactor readings. Some sensors lie (show a value outside the norm); the player marks each row
-- OK or WARN. Outside the norm = WARN. A wrong checklist heats the reactor and gives new readings.
-- The norms are written in the window on the first days, later only on the REACTOR NORMS poster:
-- by the monitor for a lone player, in the reactor hall for a crew.
Config.ReactorCheck = table.freeze({
	UseRange = 8, -- studs from the monitor
	HeatPenalty = 40, -- °C added to the reactor for a wrong checklist
	WrongCooldown = 2, -- seconds after a wrong checklist before the next one can be sent
	NormsUntilDay = 2, -- the norms are written next to the rows on days 1..2
	MaxFaults = 2, -- 0..2 lying sensors per checklist (random)
	FaultMargin = table.freeze({ Min = 0.1, Max = 0.3 }), -- a lying sensor shows 10..30 % beyond the norm
	-- HallPosterFromPlayers = n would move the norms poster to the reactor hall for n+ players; unset:
	-- it always hangs by the monitor in the control room (user, 2026-12-01)
	-- checklist rows and from which day they appear
	Stats = table.freeze({
		table.freeze({ Stat = "Temperature", FromDay = 1 }),
		table.freeze({ Stat = "Pressure", FromDay = 1 }),
		table.freeze({ Stat = "Radiation", FromDay = 1 }),
		table.freeze({ Stat = "Fuel", FromDay = 3 }),
		table.freeze({ Stat = "Power", FromDay = 5 }),
	}),
	-- the norm of each row: Max = WARN at and above, Min = WARN at and below
	Norms = table.freeze({
		Temperature = table.freeze({ Max = Config.Reactor.Temperature.Warning }),
		Pressure = table.freeze({ Max = Config.Reactor.Pressure.Warning }),
		Radiation = table.freeze({ Max = Config.Reactor.Radiation.Warning }),
		Fuel = table.freeze({ Min = Config.Reactor.Fuel.Warning }),
		Power = table.freeze({ Max = Config.Power.OverloadPower }),
	}),
})

-- Server room wiring: the servers break when worn out (Config.Wear); the reactor dashboard shows NO SIGNAL (and
-- "Check the reactor" is blocked) until a player reconnects the wires at the WirePanel.
Config.Wires = table.freeze({
	UseRange = 8, -- studs from the wire panel
	Colors = table.freeze({ "Red", "Blue", "Yellow", "Green" }), -- one wire per color
	-- added to the day's list when the wiring breaks (not a daily task); the first repair counts
	Task = table.freeze({ Id = "FixServerWiring", Title = "Fix the wiring", Mandatory = false }),
})

-- Server repair (ServerRepairServer): when the servers wear out (Config.Wear "Servers") one random
-- server rack breaks; its light strip blinks red. E on it opens a memory minigame: the left 3x3
-- screen lights buttons in a sequence, the player presses the same ones in order on the right.
-- A wrong press shows the same sequence again. A separate fault from the wiring (Config.Wires).
Config.ServerRepair = table.freeze({
	UseRange = 8, -- studs from the broken server
	Buttons = 9, -- a 3x3 screen
	StartLength = 3, -- buttons to remember on days 1..DaysPerExtra
	DaysPerExtra = 5, -- one more button every 5 days
	StartDelay = 1, -- seconds after the window opens before the first button lights
	LitSeconds = 0.6, -- each button of the sequence lights this long...
	GapSeconds = 0.25, -- ...with this pause before the next
	PressFlash = 0.2, -- seconds a pressed button on the right flashes
	WrongSeconds = 0.8, -- seconds the right screen flashes red after a mistake, then the sequence replays
	Task = table.freeze({ Id = "RepairServer", Title = "Repair the broken computer", Mandatory = false }),
})

-- Ventilation unit in the server room. It clogs when worn out (Config.Wear): the propeller stops and, until a player
-- pulls the trash out of it (mini game), the whole building (zones named ZoneName in
-- Ship.RadiationZones, the basement included, not outside) gets background radiation that
-- grows the longer it stays broken. It adds on top of the other zones.
Config.Ventilation = table.freeze({
	UseRange = 10, -- studs from the ventilation unit
	TrashCount = 5, -- pieces of trash stuck in the propeller
	TrashMinDistance = 0.35, -- where the pieces sit: share of the propeller's radius from its center
	TrashMaxDistance = 0.75,
	TrashAngleJitter = 15, -- degrees a piece may be off its even place around the circle
	BackgroundStart = 0.05, -- % per second in the building right after the breakdown
	BackgroundPerMinute = 0.05, -- + this much for every minute it stays broken...
	BackgroundMax = 0.25, -- ...up to this (the reactor hall gives 0.2 on a calm day)
	ZoneName = "Building", -- Zone attribute of the building zones
	FanSpinSpeed = 1.5, -- turns per second of the propeller on the map (looks only)
	-- added to the day's list when the ventilation breaks (not a daily task); the first repair counts
	Task = table.freeze({ Id = "FixVentilation", Title = "Unclog the air recycler", Mandatory = false }),
})

-- Wear and tear: every system below wears out while the day runs (not at night) and breaks when
-- worn: never below SafeBelow %, then more and more likely, for sure at 100 %. A repair sets it back
-- to 0 %, so does a new round; sleeping does not. Shown on the Maintenance Diagnostic Panel in the
-- basement (Rooms.EngineeringDeck.Props.DiagnosticsScreen).
Config.Wear = table.freeze({
	TickSeconds = 0.5, -- how often the server adds wear and rolls for breakdowns
	SafeBelow = 50, -- % : nothing breaks below this
	BreakChanceAtFull = 0.02, -- chance per second just below 100 % (grows with the square from SafeBelow)
	Difficulty = DIFFICULTY, -- wear is faster with the tier of difficulty (Wear)
	UpgradeSlowdown = 0.25, -- each upgrade level of a system (Config.Upgrades) makes its wear 25 % slower
	-- the reactor's power setting speeds up wear and breakdowns of every system (user's choice):
	-- x0.5 at 0 % power, x1 at 50 %, x2 at 100 % (smooth in between)
	PowerMultiplierAtZero = 0.5,
	PowerMultiplierAtFull = 2,
	WarningFrom = 50, -- % : yellow on the panel
	DangerFrom = 80, -- % : red on the panel
	PanelUseRange = 8, -- studs from the basement diagnostics computer (E opens its window)
	-- on the panel in this order. SecondsToFull: 0 -> 100 % on day 1 without upgrades.
	Systems = table.freeze({
		table.freeze({ Id = "Servers", Label = "Computers", SecondsToFull = 420 }), -- about a day
		table.freeze({ Id = "Wiring", Label = "Wiring", SecondsToFull = 840 }), -- about 2 days
		table.freeze({ Id = "Ventilation", Label = "Air recycler", SecondsToFull = 420 }), -- about a day
		table.freeze({ Id = "Power", Label = "Power grid", SecondsToFull = 1260 }), -- about 3 days
	}),
})

-- Basement controls: the pressure regulator (the valve wheels run the mini game in Config.Valve).
Config.Basement = table.freeze({
	UseRange = 10, -- studs from the regulator
	PressureRelease = 20, -- bar released by one won pressure mini game
	-- pressure mini game: click while the swinging needle is in the green zone
	GaugePeriod = 2, -- seconds for the needle to go across the gauge and back
	GaugeZoneWidth = 0.15, -- share of the gauge that is green (0.15 s in the zone per pass)
	GaugeHits = 3, -- hits in a row to release the pressure; a miss starts over
	GaugeClickCooldown = 0.3, -- seconds between clicks the server accepts (no spam clicking)
	GaugeMaxLag = 0.4, -- seconds of network delay the server allows for a click
	GaugeHitTolerance = 0.03, -- the zone counts this much wider on each side (~30 ms of screen lag)
})

-- Death and revive (DeathServer, DeathController). At 0 HP a player dies and watches the team until
-- revived: by buying a Robux revive (themselves, developer product ReviveProductId) or by a teammate
-- holding E with a Defibrillator (shop) on the body. Revived with a defibrillator: up where the body
-- lies (user, 2026-12-09); a Robux revive (and the training's) wakes up next to a bed in the Living
-- Quarters. A new day does not revive. Everyone dead: AllDeadSeconds to revive, then the round ends.
Config.Death = table.freeze({
	ReviveProductId = 3742663447, -- developer product "Revive" (this game's, created 2026-12-10) (0 = none: no Robux button)
	ReviveRobux = 25, -- its price, shown on the button (the product's real price is set on Roblox)
	AllDeadSeconds = 15, -- everyone dead: this long to buy a revive before the round ends
	DefibHoldSeconds = 3, -- hold E on the body with a defibrillator
	DefibRange = 8, -- studs from the body
	-- studs from the floor to a standing character's root, used only when the revived character can't
	-- be measured (DeathServer.standHeight measures from its root down to its feet)
	ReviveStandHeight = 3,
	-- spectating while dead: third person around the watched teammate (hold the right mouse button to
	-- turn the camera, mouse wheel to zoom), never first person
	SpectateMinZoom = 4, -- studs: closest the wheel zooms in
	SpectateMaxZoom = 30, -- studs: farthest it zooms out
	SpectateStartZoom = 12, -- studs: where the camera starts after dying
})

-- Player saves (PlayerDataServer, rules: Shared.PlayerData). Saved between visits: Robux revives kept
-- for later (ReviveCredits) and stats (best days survived, rounds played, meltdowns). Power Money and
-- upgrades belong to one shift and are not saved. One server writes a player's data at a time (lock).
Config.Saves = table.freeze({
	StoreName = "PlayerData_v1", -- the DataStore; a new name = everyone starts over
	-- in Studio every DataStore (saves and records boards) is this + its name: tests never touch
	-- the live data (Shared.Stores)
	StudioPrefix = "Studio_",
	AutosaveSeconds = 60, -- every loaded player is saved this often (and on leave / shutdown)
	LockSeconds = 150, -- a lock older than this belongs to a crashed server and can be taken
	LoadAttempts = 6, -- tries to load (DataStore errors or another server still holding the player)
	SaveAttempts = 3,
	RetrySeconds = 5, -- wait between tries
	MaxPurchaseIds = 50, -- newest granted Robux purchase ids kept (never grant one twice)
})

-- Gems: the lobby currency (user, 2026-12-09). When a game ends every player in it gets PerDay gems
-- for each day survived (Shift.daysSurvived, the same count as the records); the training shift
-- gives none. Saved with the player (PlayerData.Gems) at once, shown only in the lobby (GemCounter).
-- The lobby reads the save on join; while the station still holds the player (its lock is fresh:
-- its last save may not have landed) it reads again every RereadSeconds, up to Rereads times.
Config.Gems = table.freeze({
	PerDay = 1,
	Image = "rbxassetid://107880624440647", -- art/gems/Gem.png (uploaded by user 4433150586)
	RereadSeconds = 5,
	Rereads = 6,
})

-- Valve mini game (BasementServer, ValveController) at the valve wheels in the basement. A / D turn the
-- valve's needle on a dial (-MaxAngle..MaxAngle degrees). The green zone drives along the dial and
-- turns at random; keep the needle in it: the bar fills (drains slower outside). A full bar wins: the
-- valve opens and the reactor gets Config.ReactorSim.ValveCooling for CoolingSeconds. Wins while it
-- is open add time, up to MaxCoolingSeconds ahead. The server refuses a bar filled faster than
-- FillSeconds.
Config.Valve = table.freeze({
	UseRange = 10, -- studs from a valve wheel
	TurnSpeed = 120, -- degrees per second while A / D is held
	-- easier and shorter after the playtest (user's choice, 2026-12-05; was 60 deg/s, 5 s, 0.5)
	ZoneWidth = 30, -- degrees of the green zone (50 was too easy)
	MaxAngle = 135, -- the dial runs from -135 to 135 degrees
	MinJump = 60, -- degrees: the zone starts at least this far from the needle
	ZoneSpeed = 35, -- degrees per second the zone drives (well under the needle's speed)
	TurnMinSeconds = 1, -- every 1..2.5 s the zone may turn around...
	TurnMaxSeconds = 2.5,
	TurnChance = 0.6, -- ...with this chance (and always at the ends of the dial)
	FillSeconds = 3, -- seconds in the zone to fill the bar
	DrainRate = 0.25, -- outside the zone the bar drains a quarter as fast as it fills
	LagTolerance = 0.3, -- seconds of network delay the server allows for a win
	CoolingSeconds = 30, -- a win opens the valve for this long (user's choice)
	MaxCoolingSeconds = 60, -- wins add up to this much time ahead
	-- the status board above the pipes: "PIPES CLEAN" turns yellow below this share of flow, red below the next
	PipeWarning = 0.85,
	PipeDanger = 0.7,
})

-- Power panel (PowerPanelServer, PowerPanelController): E on the control desk in the Control Room
-- opens a slider for the reactor's power (0..100 %). Works during a blackout too.
Config.PowerPanel = table.freeze({
	UseRange = 8, -- studs from the control desk
	Step = 0.1, -- the slider moves in 10 % steps (user's choice)
	Cooldown = 0.2, -- seconds between changes the server accepts from one player
})

-- Coolant minigame (CoolantServer) at the coolant pump console in the basement. The pipes clog during
-- the day (Config.ReactorSim.CloggingPerSecond) and are not cleaned by themselves: below ShowBelowFlow
-- the task appears. Three containers hold whole divisions of water (empty, full or partly filled);
-- pick one, then another: one division pours from the first into the second. All hold the same
-- amount: won, the pipes are clean.
Config.Coolant = table.freeze({
	UseRange = 8, -- studs from the console
	Containers = 3,
	Divisions = 5, -- a full container holds this many divisions; one pour moves one
	ShowBelowFlow = 0.8, -- pipe flow below this (80 %): the minigame and its task appear
	Task = table.freeze({ Id = "BalanceCoolant", Title = "Balance the coolant", Mandatory = false }),
	-- the pour on screen (CoolantController): the picked container flies over the other one and
	-- tilts, a stream runs while the water moves one division, then it flies back. Clicks wait.
	Pour = table.freeze({
		FlySeconds = 0.2,
		PourSeconds = 0.45,
		ReturnSeconds = 0.2,
	}),
})

Config.FuelRods = table.freeze({
	SlotCount = 3, -- slots on the fuel panel (terminal) in the reactor hall
	BurnSeconds = 480, -- a fresh rod burns out in 8 minutes
	StartFuel = table.freeze({ 100, 70 }), -- % of the rods at round start; the last slot starts empty (first refuel)
	RackSize = 6, -- fresh rods on the rack at the start of a round (no daily refill: the shop comes later)
	UseRange = 10, -- studs from a slot or the rack to use it
})

Config.Round = table.freeze({
	MeltdownTemperature = 1000, -- °C: the reactor explodes, the round ends
	MeltdownPressure = 250, -- bar: the reactor explodes, the round ends
})

-- Flight (Shared.Flight): the engine's energy moves the ship away from Earth.
-- 10 km per MJ: a first cycle's quota (35 GJ = 35000 MJ) is 350,000 km, about the way to the Moon.
Config.Flight = table.freeze({
	KmPerMJ = 10,
	-- out of fuel (user, 2026-12-10): nothing burns, no spare cell, the money by morning buys no
	-- fuel -> a warning, then this long to find or buy a cell, else the mission is lost (FlightServer)
	OutOfFuelSeconds = 30,
	CheckSeconds = 0.5, -- how often the server looks
	-- Planets on the route (user, 2026-12-10): honest km from Earth (closest approach, rounded),
	-- flyby only. Reaching one passes it: a notice, and from then on the engine gives its KmPerMJ
	-- (gravity assist). Speeds are picked so the next milestone takes ~2-3 cycles at the quota of
	-- that time (Difficulty tiers): KmPerMJ ~ gap to the next / (2.5 x the cycle's MJ). Order = route
	-- order; a speed is never lower than the one before (Config_Test).
	-- Stormy: solar storms come more often near it (Config.Storm).
	Planets = table.freeze({
		table.freeze({ Name = "Moon", Distance = 384400, KmPerMJ = 600 }), -- passed early in cycle 2
		table.freeze({ Name = "Mars", Distance = 54600000, KmPerMJ = 1100 }),
		table.freeze({ Name = "Asteroid Belt", Distance = 180000000, KmPerMJ = 3100 }),
		table.freeze({ Name = "Jupiter", Distance = 588000000, KmPerMJ = 4200, Stormy = true }),
		table.freeze({ Name = "Saturn", Distance = 1200000000, KmPerMJ = 8600, Stormy = true }),
		table.freeze({ Name = "Uranus", Distance = 2600000000, KmPerMJ = 9700 }),
		table.freeze({ Name = "Neptune", Distance = 4300000000, KmPerMJ = 18300 }),
		table.freeze({ Name = "Kuiper Belt", Distance = 7500000000, KmPerMJ = 60000 }),
		table.freeze({ Name = "Heliopause", Distance = 18000000000, KmPerMJ = 230000000 }), -- the edge of the Solar System
		table.freeze({ Name = "Proxima Centauri", Distance = 40000000000000, KmPerMJ = 230000000 }), -- 4.2 light years
	}),
})

-- The training shift (TutorialServer / TutorialController, rules: Shared.Tutorial). Chosen in the
-- lobby, played alone on the station in a safe mode (Shared.GameMode). Each step: Text, Until (what it
-- waits for), Target (where the glowing floor arrows lead), Setup (what the server does first),
-- Look (a map part outlined in the world). User's design (2026-12-07): a tour of the HUD first (tour
-- steps: Title + Areas, the HUD parts lit up by their TourArea attribute; the player stands still),
-- then every mandatory task of the game as missions, then the older lessons, and the day ends by
-- sleeping: the end-of-day screen stays up with BACK TO LOBBY.
-- look: one map path or a list of them ("Tag:<name>": an object made during the game, Shared.Tutorial)
local function step(id: string, text: string, untilEvent: string, target: string?, setup: string?, look: (string | { string })?)
	if type(look) == "table" then
		look = table.freeze(look)
	end
	return table.freeze({ Id = id, Text = text, Until = untilEvent, Target = target, Setup = setup, Look = look })
end
-- a step with Buy: the catalog ids the shop window lights up on it (Shared.Tutorial.shopHints)
local function withBuy(base: { [string]: any }, buy: { string })
	local copy = table.clone(base)
	copy.Buy = table.freeze(buy)
	return table.freeze(copy)
end
local function tour(id: string, title: string, text: string, areas: { string })
	return table.freeze({ Id = id, Title = title, Text = text, Until = "Next", Areas = table.freeze(areas) })
end
local NORMS_POSTER = "Bridge.ReactorNormsPoster"
Config.Tutorial = table.freeze({
	Steps = table.freeze({
		-- the HUD tour
		-- the tour texts: the user's own (2026-12-09); "" = the page is its title alone
		tour("Welcome", "WELCOME ABOARD", "", {}),
		tour("TourTasks", "TODAY'S TASKS", "Click or press [T] to open task list", { "Tasks" }),
		tour("TourTimer", "CYCLE TIMER", "Shows the time before the cycle ends", { "Timer" }),
		tour("TourMinimap", "MINIMAP", "", { "Minimap" }),
		tour("TourHealth", "HEALTH", "", { "Health" }),
		tour("TourRadiation", "RADIATION", "Increases while near radioactive items.", { "Radiation" }),
		tour("TourSleep", "TIREDNESS", "Builds up during the mission - sleep or sit on the couch to reduce it.", { "Sleep" }),
		tour("TourInventory", "INVENTORY", "", { "Inventory" }),
		tour("TourMoney", "TEAM MONEY", "Shared money for your team, spend it wisely.", { "Money" }),
		-- bankruptcy (user, 2026-12-07): the forecast line under the money; a demo window after sleeping
		tour("TourBankrupt", "BANKRUPTCY", "If you don't complete mandatory tasks and have no money left when the mission ends, you will go bankrupt and lose.", { "Money" }),
		-- the missions: every mandatory task of the game (Tasks below), in the order of the route.
		-- Look (user, 2026-12-07): the object to use is outlined while its step is on, never after
		step("GoPoster", "Your first mission: check the engine. Follow the glowing arrows to the bridge.", "Reach", NORMS_POSTER, nil, NORMS_POSTER),
		step("Poster", "This poster shows the NORMS: the safe range of every engine reading. Remember them: on the engine computer you compare the real readings with these ranges.", "Next", NORMS_POSTER, nil, NORMS_POSTER),
		step("CheckReactor", "Press E at the engine computer, open CHECK and mark every reading OK (inside the norms) or WARN (outside). A wrong answer heats the engine up.", "Task:CheckReactor", "Bridge.ReactorMonitor", nil, "Bridge.ReactorMonitor"),
		step("Power", "This is the control desk. Lower the engine's power when it gets too hot, raise it to make more energy.", "Next", nil, nil, "Bridge.ControlDesk"),
		step("Cameras", "Mission: inspect all cameras. Press E at the camera monitor and look through every camera.", "Task:InspectCameras", "Bridge.CctvMonitor", nil, "Bridge.CctvMonitor"),
		step("TakeRod", "Mission: load a fresh fuel cell. Fuel cells burn out: take a fresh one from the rack in the engine room (left mouse button).", "HoldRod", "Rooms.EngineRoom.Props.FuelRodRack", nil, "Rooms.EngineRoom.Props.FuelRodRack"),
		step("InsertRod", "Carry the cell to the fuel panel by the engine: it goes into a free slot by itself.", "Rod", "EngineCore.FuelRodPanel", nil, "EngineCore.FuelRodPanel"),
		step("Pressure", "Mission: calibrate the pressure. The pressure is too high! Go down the ladder to the Engineering Deck and release it at the pressure regulator.", "Pressure", "Rooms.EngineeringDeck.Props.PressureRegulator", "HighPressure", "Rooms.EngineeringDeck.Props.PressureRegulator"),
		step("Diagnostics", "Mission: check engineering diagnostics. Press E at the diagnostics computer on the Engineering Deck.", "Task:CheckDiagnostics", "Rooms.EngineeringDeck.Props.DiagnosticsScreen", nil, "Rooms.EngineeringDeck.Props.DiagnosticsScreen"),
		step("Energy", "Mission: fly the cycle's distance. The engine's energy moves the ship all the time; the task list shows how far it has flown. More power flies faster.", "Task:ProduceEnergy", "EngineCore.FuelRodPanel"),
		-- the lessons: what the station throws at you
		step("Valve", "Every mission is done! A few more things to know. Open the valve on the Engineering Deck: keep the needle in the moving green zone until the bar is full. It cools the engine.", "Valve", "Rooms.EngineeringDeck.Props.Valve1", nil, "Rooms.EngineeringDeck.Props.Valve1"),
		-- no locker suit step (user, 2026-12-09): the wash step only says where the suits are
		-- the shower: only its head and button outlined (user, 2026-12-09: not the drain or the curtain)
		step("Wash", "Your body got radiation (the RAD bar). Wash it off in a shower: press its button. You can get Hazmat suits in the locker here.", "Washed", "Rooms.Decontamination.Props.Showers.ShowerSW", "Irradiate", {
			"Rooms.Decontamination.Props.Showers.ShowerSW.ShowerHead",
			"Rooms.Decontamination.Props.Showers.ShowerSW.Button",
		}),
		-- ordering (user, 2026-12-09): a suit and a rod from the terminal; wearing the new suit after
		-- the shower, the rod onto the rack. The team gets OrderMoney first (it starts with none)
		-- Buy: the shop window lights up these items and their tabs (user, 2026-12-09)
		withBuy(
			step("Order", "Order a Hazmat suit and a fuel cell at the ordering terminal.", "Ordered", "Rooms.CargoBay.Props.OrderingTerminal", "OrderMoney", "Rooms.CargoBay.Props.OrderingTerminal"),
			{ "HazmatSuit", "U235" }
		),
		step("SuitUp", "Wait for the delivery box to drop, then click to open it. Put on the Hazmat suit (E).", "SuitOn", "Rooms.CargoBay.Props.DeliveryPlatform", nil, "Rooms.CargoBay.Props.DeliveryPlatform"),
		step("RackRod", "Bring the fuel cell to the fuel cell stand in the engine room.", "Racked", "Rooms.EngineRoom.Props.FuelRodRack", nil, "Rooms.EngineRoom.Props.FuelRodRack"),
		-- the box itself outlined too (user, 2026-12-09): TutorialServer tags it with WasteTag
		step("Package", "Put the box on the conveyor belt and pull the lever.", "Sealed", "Rooms.Recycling.Props.ConveyorLever", "SpawnWaste", {
			"Tag:TutorialWaste",
			"Rooms.Recycling.Props.ConveyorLever",
		}),
		step("Sell", "Put the sealed box on the airlock pad to jettison it.", "Sold", "Rooms.Recycling.Props.SalePad", nil, "Rooms.Recycling.Props.SalePad"),
		-- breakdowns (the training breaks them on purpose; one server-room step is enough)
		step("Wiring", "The wiring broke! Connect the wires at the wire panel in Life Support.", "Task:FixServerWiring", "Rooms.LifeSupport.Props.WirePanel", "BreakWiring", "Rooms.LifeSupport.Props.WirePanel"),
		step("Blackout", "Blackout! In the power room press E on the blinking breaker, move the sliders until all three needles are green, then pull MAIN.", "BlackoutFixed", "Incident:Blackout", "Blackout", "Incident:Blackout"),
		-- the end of the day
		step("Sleep", "Training done! Go to bed", "DayEnd", "Rooms.CrewQuarters.Props.Bed1", "OpenBeds", "Rooms.CrewQuarters.Props.Bed1"),
	}),
	-- the training day's tasks, in this order (every mandatory task; no optional ones)
	Tasks = table.freeze({ "CheckReactor", "InspectCameras", "LoadFuelRod", "CalibratePressure", "CheckDiagnostics", "ProduceEnergy" }),
	BankruptDemo = table.freeze({ Money = 80, Earned = 210, Fine = 620 }), -- the demo STATION BANKRUPT window after sleeping (made-up)
	Quota = 9000, -- MJ: the training's energy quota (user, 2026-12-07: 3x the first 3 GJ; a real day 1 is 35 GJ)
	ReachDistance = 12, -- studs from a "Reach" step's target that count as arrived
	-- the HUD tour's look (TutorialController): a dark see-through layer around the lit HUD part
	TourDim = 0.45, -- transparency of the dark layer
	TourPadding = 8, -- pixels of air between the lit part and its yellow frame
	TourGap = 16, -- pixels between the frame and the text window
	TourWidth = 380, -- pixels, the text window
	-- the bottom panel on a phone (user, 2026-12-09: it covered the joystick and the jump button):
	-- narrow, smaller text, between them above the item slots (12 px gap + 44 px slot + their name
	-- line), as tall as its text; tapping its header folds it to that line
	PhonePanel = table.freeze({
		Width = 360,
		Bottom = 80, -- pixels from the screen's bottom edge to the panel's
		TextSize = 14,
		HeaderSize = 13, -- "TRAINING 3/30"
		HeaderHeight = 18,
		Padding = 8,
		ButtonHeight = 28,
	}),
	PressureBoost = 60, -- bar added for the "release the pressure" step
	Radiation = 60, -- % put on the body for the "wash it off" step
	WasteOffset = Vector3.new(-4, -1.5, 6), -- the box of trash, from the middle of ConveyorBelt_W_Top (on the recycling floor)
	WasteTag = "TutorialWaste", -- CollectionService tag on that box (the packaging step outlines it)
	-- the order mission: the team gets money up to OrderMoney (a suit 75 + a Uranium 235 rod 60, some
	-- spare); one order with an item of every OrderKinds kind (Config.Shop.Catalog Item) finishes it
	OrderMoney = 200,
	OrderKinds = table.freeze({ "HazmatSuit", "FuelRod" }),
	ReviveSeconds = 3, -- a player who dies in training gets up next to a bed after this long
	ArrowSpacing = 2.5, -- studs between the floor arrows
	ArrowLift = 0.3, -- studs above the path
	MaxArrows = 120,
	RepathSeconds = 1, -- the path is computed again at most this often...
	RepathDistance = 4, -- ...when the player walked this far from its start (or the last try found none)
	-- the arrows' path (TutorialServer, PathfindingService on the server: only there paths go through
	-- doors). Radius 1.5 found no way through the reactor hall's blast doors (Studio, 2026-12-07)
	AgentRadius = 1.25,
	AgentHeight = 5,
	EndAround = table.freeze({ 3, 6 }), -- studs: spots around a target (inside a desk or a wall) to walk to
	FloorSearch = 12, -- studs down from a spot to find the floor
})

-- The best player of the day (MvpServer, rules: Shared.Mvp): shown in the evening summary, wears a
-- crown the whole next day. Playing alone (fewer than MinPlayers): no MVP. A tie: who reached it first.
Config.Mvp = table.freeze({
	MinPlayers = 2,
	Points = table.freeze({
		MandatoryTask = 3,
		OptionalTask = 2,
		Revive = 3, -- a teammate brought back with a defibrillator
		Valve = 2, -- the valve mini game won (cooling opened)
		Pressure = 2, -- pressure really released at the regulator
		Rod = 1, -- a fuel rod carried into a free reactor slot
	}),
})

-- The end of a shift (rules: Shared.Shift). No goal day (user, 2026-12-07): the shift goes on until
-- it is lost (meltdown / everyone dead / bankrupt: Config.Economy.BailoutSeconds); the score is the
-- days survived. The end screen shows the days survived, TOTAL and the record one by one
-- (RevealStepSeconds apart), then PLAY AGAIN / EXIT TO LOBBY. A new shift starts when everyone still here pressed PLAY AGAIN; EXIT TO LOBBY
-- sends only who pressed it. After DecisionSeconds without that, everyone goes to the lobby
-- (in Studio or without a lobby: a new shift).
Config.Shift = table.freeze({
	RevealStepSeconds = 0.8, -- one line of the end screen appears this often
	DecisionSeconds = 60, -- after the last line: time to press PLAY AGAIN or EXIT TO LOBBY
})

-- The game-over scene behind the end-of-mission screen (GameOverController, timeline: Shared.GameOverScene).
-- The old ship in space with Earth far behind it (user's picks, 2026-12-10). Each client copies
-- ReplicatedStorage.GameOverSet (Blender: art/game-over/game_over_ship.py) to StageOrigin, far from the
-- map, and flies the camera round it. Stage studs: the Origin is the ship's break point (between the
-- cargo section and the engine section) on its long axis; the nose to -X, the engine to +X, the side the
-- camera starts on to -Z. Shrunk by StageScale in the world.
-- Meltdown: the close-up with blinking red lights and the siren, the engine blows up (flash, shake,
-- shockwave rings, a fireball that fades fast), the ship breaks in two and the halves and the debris
-- drift apart and spin (no gravity) while the camera pulls back; after WarningSeconds + BlastSeconds +
-- PullbackSeconds (~7 s) the stats appear and the loop starts: sparks and small fires on the wreck, the
-- camera circles. Won / everyone dead: the same flight round the whole ship.
Config.GameOver = table.freeze({
	SetModel = "GameOverSet", -- in ReplicatedStorage
	StageOrigin = Vector3.new(20000, 400, 20000), -- far from the map, out of anyone's sight
	-- The numbers below are full-size studs; the stage and the scene are shrunk by StageScale, so the
	-- camera stays ~250 studs away: further, small parts are not drawn at lower graphics quality.
	StageScale = 0.45,
	EarthPosition = Vector3.new(900, 250, 2400), -- Earth's centre (the model puts it there; the tug tows toward it)
	WarningSeconds = 2, -- the close-up with the warning lights and the siren
	BlastSeconds = 1.5, -- from the blast until the camera starts pulling back
	PullbackSeconds = 3.5, -- the camera flies out to the wide shot
	CloseDistance = 210,
	CloseHeight = 40,
	CloseYawDegrees = 15,
	CloseLookHeight = 0,
	WideDistance = 440,
	WideHeight = 150,
	WideYawDegrees = 35,
	WideLookHeight = 0,
	OrbitDegreesPerSecond = 2, -- the loop: the camera circles this slowly
	CameraFov = 60,
	AtmosphereDensity = 0, -- no haze in space
	-- the place stays at midnight (the starry sky); the stage is lit by a brighter outdoor ambient
	OutdoorAmbient = Color3.fromRGB(170, 170, 180),
	ExposureCompensation = 0,
	EarthImageId = "rbxassetid://76143354855376", -- Earth's picture (art/game-over/earth.png), shown on a BillboardGui
	ShakeStuds = 4,
	ShakeSeconds = 1.2,
	FlashSeconds = 0.7, -- the white of the blast fades this fast
	BlastPoint = Vector3.new(105, 0, 0), -- the engine, where the fireball, the rings and the debris start
	RingCount = 3, -- shockwave rings round the ship's long axis
	RingDelaySeconds = 0.25,
	RingSeconds = 1.6,
	RingRadius = 260,
	FireballGrowSeconds = 0.5,
	FireballSeconds = 2.2, -- then it is gone: no air to feed it
	FireballSize = 110, -- across (a cluster of puffs round a hot core)
	DebrisCount = 30,
	DebrisSpeed = 45, -- studs/s at most, at the blast
	DriftSeconds = 6, -- the halves and the debris slow down like this (they never come back)
	BreakSeparation = 70, -- how far each half drifts from the break point, at most
	BreakTiltDegrees = 18, -- the halves tip opposite ways...
	BreakSpinDegreesPerSecond = 1.2, -- ...and keep turning slowly in the loop
	-- small fires on the broken ends (Side -1: the nose half, +1: the engine half; Spot: stage studs at rest)
	FireSpots = table.freeze({
		table.freeze({ Side = -1, Spot = Vector3.new(-4, 14, -20) }),
		table.freeze({ Side = -1, Spot = Vector3.new(-3, -12, -22) }),
		table.freeze({ Side = 1, Spot = Vector3.new(4, 16, -18) }),
		table.freeze({ Side = 1, Spot = Vector3.new(5, -9, -24) }),
		table.freeze({ Side = 1, Spot = Vector3.new(92, 4, -22) }),
	}),
	SparkEverySeconds = 0.12, -- the loop: a spark flies off a fire this often
	SparkLifeSeconds = 1.6,
	SparkSpeed = 14, -- studs/s
	SparkSize = 2.5,
	SirenSoundId = "rbxassetid://9119661709", -- the engine's alarm (Config.Reactor)
	ExplosionSoundId = "rbxassetid://9125484743", -- "Deep Hits Big Reverberant Booms" (Pro Sound Effects)
	FireSoundId = "rbxassetid://9112823552", -- "Lava Rumble", a loop (Pro Sound Effects): the burning wreck
	-- Out of fuel (user, 2026-12-10): the engine sputters and dies in the close-up, the windows turn red
	-- (emergency light), the dead ship drifts slowly away and rolls; the camera does the usual flight.
	Dark = table.freeze({
		SputterSeconds = 2.5,
		RedSeconds = 3,
		DriftAtSeconds = 3,
		DriftDirection = Vector3.new(-0.2, -0.15, 1), -- away from the camera, a little down
		DriftDistance = 160, -- at most
		DriftSeconds = 18, -- how slowly it gets there
		RollDegreesPerSecond = 2,
	}),
	-- Bankrupt (user, 2026-12-10): the mission is recalled. The window groups (GlowWindows1..4) go dark
	-- one after another, the engine glow dies, the red lights go out, a yellow mission-control tug flies
	-- in from Earth, hooks the ship with a cable and tows it home; the camera pulls back to FollowCamera
	-- and watches them go. Times are seconds from the start of the towing (the scene's own clock).
	Closing = table.freeze({
		WindowsStartSeconds = 0.3, -- the first group goes dark
		WindowStepSeconds = 0.6, -- the next one this much later
		EngineOffSeconds = 0.4, -- the engine glow starts dying...
		EngineFadeSeconds = 1.6, -- ...and is out this much later
		LightsOutSeconds = 2.4, -- the red warning lights go out
		TugArriveAtSeconds = 2, -- the tug starts flying in...
		TugArriveSeconds = 3, -- ...and is at the stern this much later
		TugFrom = Vector3.new(245, 70, 655), -- where it flies in from (stage studs from its place: Earth's side)
		CableSeconds = 5.2, -- the cable goes on
		TowAtSeconds = 5.6, -- the towing starts (gently)
		TowDistance = 450, -- at most, toward Earth (the ship stays < ~460 studs from the camera: far parts are not drawn)
		TowSeconds = 7, -- how slowly
		PullbackAtSeconds = 6.6,
		PullbackSeconds = 3.4, -- the follow shot (and the stats) at ~10 s
		CameraOffset = Vector3.new(120, 35, -230), -- the close shot (stage studs from the Origin)
		LookOffset = Vector3.new(60, 0, 0), -- looks at the stern, where the tug comes
		FollowCamera = Vector3.new(-200, 160, -520), -- then from here it watches the ship being towed away
		-- the bankrupt evening's start (user, 2026-12-07): the ship from high above, then the camera
		-- flies down to the close shot; the bail-out window opens when it is there
		ApproachSeconds = 3.5,
		TopHeight = 320, -- stage studs above the ship
		TopBack = 60, -- a little to the side (straight down has no "up" to look with)
	}),
})

Config.ControlRoom = table.freeze({
	CheckInterval = 0.5, -- seconds between server checks (walked away, blackout) while using CCTV or intercom
	Cctv = table.freeze({
		UseRange = 10, -- studs from the CCTV computer
		SwitchCooldown = 0.25, -- seconds between camera switches
		ViewAhead = 0.25, -- studs past the camera's front face where the view starts (out of the camera model)
	}),
	Intercom = table.freeze({
		UseRange = 8, -- studs from the microphone
		-- the voice from the speakers sounds like an old intercom (IntercomServer.connectVoice)
		Voice = table.freeze({
			LowCut = 400, -- Hz, everything below is cut: a small speaker has no bass
			HighCut = 3200, -- Hz, everything above is cut: muffled like a phone line
			Distortion = 0.35, -- 0..1, the crackle of an overdriven amplifier
			WobbleDepth = 0.2, -- 0..1, how much the loudness shakes
			WobbleRate = 7, -- shakes per second
			Volume = 1.5, -- the voice's loudness from the speakers (user, 2026-12-09; was 0.8)
		}),
	}),
})

-- Day cycle: a timer counts the day down; at 0:00 bedtime starts and the beds open.
-- The day ends when every living player sleeps or bedtime runs out; whoever is awake gets Tired.
Config.Day = table.freeze({
	LengthSeconds = 420, -- 7 minutes of work
	BedtimeSeconds = 30, -- time to get to a bed after 0:00
	AnnouncementSeconds = 5, -- seconds on the intercom that count as an announcement
})

-- The end-of-day screen (DaySummaryController, rules: Shared.DaySummary). The screen goes black, a
-- low-poly 3D clock appears: a disc behind a cover with a 60-degree window shows the night, turns half
-- a circle and shows the sun. Then a station panel slides up over the lower half of the clock and
-- shows the day's rows one by one (mandatory tasks, optional tasks, energy quota, MVP, earnings) and
-- stays for HoldSeconds. The next morning waits for all of it (about 10 s with every row).
-- The "clock": since 2026-12-10 a ship's porthole (user's pick, in place of the old sun-and-moon day clock):
-- ReplicatedStorage.CyclePorthole (Blender: art/cycle-screen/cycle_porthole.py) with ClockBody (the hull
-- plate with a round window) / ClockDisc (space: a near Earth, a far Earth after the turn) and their
-- outlines; the face looks to -Z. Asset 72235618730251 (imported x100: scaled back to 4.3 studs wide).
Config.DaySummary = table.freeze({
	ClockInSeconds = 0.4, -- the black fades in and the clock pops up
	NightSeconds = 0.5, -- the near Earth in the window before the turn
	SpinSeconds = 1.2, -- the disc turns: Earth drifts away
	SunSeconds = 0.4, -- the far Earth in the window before the rows
	RowStepSeconds = 0.4, -- one row appears this often
	HoldSeconds = 5, -- after the last row: time to read
	ClockModel = "CyclePorthole", -- in ReplicatedStorage
	CameraDistance = 4.4, -- in clock radii, from the face
	CameraFov = 30, -- degrees
	TiltDegrees = 10, -- the camera looks at the clock a little from above (it stays still)
	-- size on screen (Shared.DaySummary.displayScale): 1 on a DesignHeight px high screen, between
	-- MinScale and MaxScale on others; on a short (phone) screen smaller still if needed, until the
	-- title, the clock and the report fit with ScreenMargin px free above and below (user, 2026-12-08)
	DesignHeight = 900,
	MinScale = 0.5,
	MaxScale = 1.25,
	ScreenMargin = 8,
	ScreenShare = 0.85, -- and the stack never takes more than this part of the screen height
	CheckImage = "rbxassetid://97959327445064", -- green tick
	CrossImage = "rbxassetid://87341711905684", -- red cross
	-- The background: our ship among the stars, Earth behind it, the windows dark (Night: the crew
	-- asleep), lighting up while the disc turns (Morning: a new cycle) (art/cycle-screen/cycle_backdrop.py;
	-- the darker edges are baked into the pictures). 2 x 2 tiles each:
	-- 1 top left, 2 top right, 3 bottom left, 4 bottom right (Roblox may shrink one big image).
	NightImages = table.freeze({
		"rbxassetid://118694921602663",
		"rbxassetid://80916923158220",
		"rbxassetid://85851867617323",
		"rbxassetid://75572534718224",
	}),
	MorningImages = table.freeze({
		"rbxassetid://74316942055187",
		"rbxassetid://100078137129681",
		"rbxassetid://95764116753912",
		"rbxassetid://127969176253561",
	}),
	BackdropDim = 0.4, -- the background is this much darker, so the clock and the panel stand out
	-- TESTING ONLY: in Studio the screen shows (with sample numbers) this long after you spawn,
	-- e.g. 5. nil = off. Never fires in the live game. Keep it nil in commits.
	PreviewSeconds = nil,
})

-- Player radiation (%, 0..Max) on the body and on the hazmat suit. Rates are % per second.
-- Zones are invisible parts in Workspace.Ship.RadiationZones with a Zone attribute.
-- Inside the ship it is weak (user, 2026-12-14: halved): solar storms (Config.Storm) are the main source.
Config.Radiation = table.freeze({
	TickSeconds = 0.25, -- how often the server updates every player
	Max = 100, -- a full suit / a fully contaminated body
	Zones = table.freeze({
		ReactorRoom = table.freeze({ Rate = 0.2, FollowsReactor = true }), -- fills a suit in ~8 min on a calm day
		GarbageRoom = table.freeze({ Rate = 0.075 }), -- ~22 min
	}),
	ReactorReference = 1.1, -- mSv/h: a normal full reactor (BaseRadiation + 3 rods); the hall gives Rate there
	ZoneMaxRate = 3.75, -- an overheating reactor makes the hall up to this strong
	FreshRodRate = 0.8, -- carrying a fresh fuel rod: ~2 min to fill
	SpentRodRate = 1.6, -- spent fuel is twice as dangerous (~1 min)
	SuitEmitAbove = 80, -- a suit with more than this % radiates around it...
	SuitEmitRate = 0.05, -- ...this much to every player within...
	SuitEmitRange = 8, -- ...this many studs (also the range of fuel rods radiating around)
	LyingFreshRodRate = 0.05, -- a fresh rod lying around (or held by someone else) radiates this much
	LyingSpentRodRate = 0.1, -- a spent one twice as much (rods on the rack and in slots do not)
	BodyDamagePerSecond = 2, -- HP lost per second while the body is at Max
	ShowerCleanPerSecond = 10, -- the decontamination shower cleans the body this fast
	ShowerRadius = 3, -- studs sideways from a shower head
	UseRange = 8, -- studs from the hazmat locker
	-- a sick body: from CoughFrom % the player coughs (Sounds.Clips.Cough, heard nearby) at once, then every
	-- CoughEverySeconds; from BarAlarmFrom % the RAD bar's outline pulses to BarAlarmColor and back
	CoughFrom = 60,
	CoughEverySeconds = 30,
	BarAlarmFrom = 80,
	BarAlarmPulseSeconds = 0.8, -- dark to red (and as long back)
	BarAlarmColor = Color3.fromHex("E8413C"), -- Palette.AlarmRed
})

-- Solar storms (StormServer, rules: Shared.Storm; user, 2026-12-14): radiation from outside, random,
-- with a warning. Safe in Crew Quarters or behind the shields (the button on the Bridge).
Config.Storm = table.freeze({
	CheckSeconds = 0.25,
	MinGapSeconds = 150, -- calm between storms (and from the morning): random, 2.5-5 min of a 7 min cycle
	MaxGapSeconds = 300,
	StormyGapShare = 0.5, -- near Jupiter and Saturn (Config.Flight.Planets Stormy) the calm is this much of it
	NearShare = 0.25, -- near = within this share of the planet's distance from Earth
	WarningSeconds = 25, -- to reach Crew Quarters or the Bridge
	StormSeconds = 30,
	Rate = 2.5, -- % per second outside the shelter: a whole storm is 75 % of a suit or a body
	ShelterZone = "Shelter", -- Zone attribute of the shelter's parts in Ship.RadiationZones
	ShieldSpeedShare = 0.5, -- of the engine's energy left for flying while the shields are up
	UseRange = 8, -- studs from the shield button
	ButtonCooldown = 1, -- seconds between two presses (everybody gets a notice)
	SirenVolume = 0.5, -- the power cut's siren sound, lower
	SirenSpeed = 0.7,
	SirenSeconds = 5, -- at the start of the warning
})

-- Garbage processing (WasteServer): the lever switches the conveyor on and off. A running belt
-- carries whatever lies on it (items and players) through the packaging machine and out of the
-- hatch. The machine's box-shaped tunnel is too low for a standing player (one lying down after
-- a slip fits, and gets hurt). The machine seals containers (the items inside are packed away);
-- other items pass through unchanged. A sealed box carried onto the sale pad sells: per item
-- inside, but only if the box was sorted right (toxic waste in the contamination container,
-- ordinary trash in the wooden one); a wrong or empty box is worth 0.
-- Toxic: fuel rods, dirty hazmat suits and contaminated items such as a mop cloth (Waste.isToxic).
Config.Waste = table.freeze({
	OrdinaryItemPrice = 5, -- Power Money per ordinary item in a correctly sealed wooden box
	ToxicItemPrice = 20, -- per toxic item in a correctly sealed contamination container
	BeltSpeed = 6, -- studs per second along the conveyor
	MachineDamage = 15, -- HP lost each time a player rides into the packaging machine
	PadHeight = 6, -- studs above the sale pad a sealed box may be and still sell
	UseRange = 8, -- studs from the lever to pull it
	TaskId = "SellWaste", -- the optional daily task ticked by a sale worth something
	Boxes = table.freeze({
		WoodenContainer = table.freeze({ Sealed = "SealedWoodenContainer", Holds = "Ordinary" }),
		ContaminationContainer = table.freeze({ Sealed = "SealedContaminationContainer", Holds = "Toxic" }),
	}),
})

-- Personal lockers in the living quarters (LockerServer): every player gets one that only they
-- can open. Carry (or drop) an item right next to your locker to store it; E opens the window
-- to take items out. Containers do not fit. A leaving player's items fall out; a new round
-- starts with empty lockers.
Config.Lockers = table.freeze({
	Count = 8, -- lockers on the map (one per player)
	Slots = 8, -- items one locker holds
	StoreRange = 1.5, -- studs from the locker: your item carried or dropped this close goes in
	UseRange = 6, -- studs from the locker to open it
})

-- The decontamination room: shower buttons, curtains and the bench (DeconServer).
-- A shower washes radiation off (Config.Radiation.ShowerCleanPerSecond) only while its water runs.
Config.Decontamination = table.freeze({
	ShowerSeconds = 6, -- one press of a shower button pours water this long (pressing again restarts it);
	-- with Radiation.ShowerCleanPerSecond = 10 one shower washes 60% of the body's radiation
	ShowersPerDay = 1, -- times a day each player may start a shower's water (no limit on a training server)
	ButtonRange = 6, -- studs from a shower button
	CurtainRange = 6, -- studs from a curtain to open or close it
	CurtainOpenWidth = 1.2, -- studs: an open curtain bunched at the side of the stall
	CurtainFoldThickness = 0.3, -- studs: how thick the bunched folds look
	BenchSeats = 3, -- places to sit on the bench
	SitRange = 6, -- studs from a seat to sit down
})

-- The toilet room (ToiletServer): toilets you sit on and flush, a urinal to flush, stall doors
-- anyone opens and closes with E, and a sink (only for looks: the tap runs). A toilet flushes with
-- the button on its tank (click it). Sitting on a toilet you can poop (a Poop item in the bowl, as
-- many as you like, gone when that toilet is flushed); at the urinal you can pee (a yellow
-- stream). Plumbing works in a blackout.
Config.Toilet = table.freeze({
	UseRange = 6, -- studs from a flush button, urinal, door or the sink
	SitRange = 6, -- studs from a toilet to sit on it
	FlushCooldownSeconds = 4, -- one toilet or urinal flushes at most this often
	FlushSoundId = "rbxassetid://9073677847",
	DoorOpenAngle = 100, -- degrees a stall door swings open (out of the stall)
	Sink = table.freeze({
		HoldSeconds = 1, -- hold E this long to wash your hands
		WaterSeconds = 3, -- the tap runs this long
		SoundId = "rbxassetid://9113368481",
	}),
	-- the hollow bowl (ToiletServer.makeBowlColliders): an opening HoleSize (X across, Y along the
	-- bowl) in the middle of the bowl part's top, water WaterBelowTop studs under the top (the
	-- Toilet model's blue water sits there too), a floor half a poop under the water: what falls in
	-- lies half in the water. A new poop starts DropGap above where it comes to rest.
	Bowl = table.freeze({
		HoleSize = Vector2.new(1.0, 1.3),
		WaterBelowTop = 0.35,
		DropGap = 0.1,
	}),
	Poop = table.freeze({
		CooldownSeconds = 10, -- per player
		Size = Vector3.new(0.9, 0.35, 0.5), -- studs; falls into the bowl and piles up there
		SoundId = "rbxassetid://138132180123464", -- "Fart" (Creator Store, free)
	}),
	Pee = table.freeze({
		Seconds = 3, -- the stream runs this long (walking away does not end it)
		CooldownSeconds = 5, -- per player: after the stream ends, wait this long to pee again
		-- the curved yellow stream (ToiletServer.startStream): switched off for now, only the sound
		-- plays. true draws it again, nothing else to change.
		ShowStream = false,
		Width = 0.12, -- studs
		-- the stream, relative to the character's root part (-Z is forward)
		Start = Vector3.new(0, -0.8, -0.6),
		End = Vector3.new(0, -1.7, -2.1),
		Curve = 1.0, -- how far the stream bulges out forward and up before it falls
		SoundId = "rbxassetid://9126175714", -- "Water Dribble Trickle" (ProSoundEffects, free)
	}),
})

-- Mental exhaustion (0..Max, the MIND bar). Grows while the day runs: PerSecond normally, with
-- RadiationExtra / IncidentExtra more (x base) on a body at RadiationAbove % or more and during a
-- blackout / malfunction. From EffectsFrom the screen edges darken and the screen sometimes goes
-- black for a moment; at Max you cannot sprint until you rest below RecoverBelow. Sitting on furniture
-- (chairs, couches, bean bags, the decontamination bench, the bunk beds; not the toilets) takes
-- RestPerSecond off; sleeping clears it. CouchSeats: places on the kitchenette couch.
Config.Exhaustion = table.freeze({
	Max = 100,
	PerSecond = 50 / 420, -- a calm 7-minute day fills half the bar
	RadiationAbove = 50, -- body radiation %
	RadiationExtra = 1, -- +100 % growth
	IncidentExtra = 1, -- +100 % growth
	EffectsFrom = 70,
	RecoverBelow = 70,
	CouchSeats = 3,
	RestPerSecond = 2,
	SitRange = 6,
	BlinkMinSeconds = 6, -- time between black blinks (at full / at EffectsFrom exhaustion)
	BlinkMaxSeconds = 20,
	BlinkSeconds = 0.5, -- how long one blink lasts
	EdgeTransparency = 0.25, -- darkest the screen edges get (at Max)
	TickSeconds = 0.25,
})

-- The HUD (client HudKit, DayController, StatusController, MoneyController; rules: Shared.Hud).
-- A new day slides the task panel in and flashes its hazard frame FlashCount times; a task done
-- flashes its row green. The health bar turns yellow below HealthLowBelow and red below
-- HealthCriticalBelow (share of max health). On screens shorter than DesignHeight pixels the HUD
-- shrinks (not below MinScale).
Config.Hud = table.freeze({
	SlideSeconds = 0.45,
	FlashCount = 3,
	FlashSeconds = 0.3, -- one flash: bright and back
	DoneFlashSeconds = 0.8,
	HealthLowBelow = 0.5,
	HealthCriticalBelow = 0.25,
	DesignHeight = 720,
	MinScale = 0.6,
	-- the task panel's plate, screen, stripes, screws and brackets are this see-through (0 = solid,
	-- 1 = invisible); the text stays solid. A new day shows it solid while it slides in and
	-- flashes, then it fades back over TaskPanelFadeSeconds
	TaskPanelTransparency = 0.5,
	TaskPanelFadeSeconds = 0.6,
	-- the hazmat helmet's visor while wearing a suit (SuitController): a light tint over the view,
	-- a dark rounded mask VisorInset pixels in from the screen edge with corners VisorCornerRadius
	-- round, a yellow rim; it fades in / out over VisorFadeSeconds
	VisorTintTransparency = 0.9,
	VisorMaskTransparency = 0.12,
	VisorInset = 18,
	VisorCornerRadius = 150,
	VisorFadeSeconds = 0.3,
	-- the key that folds the task panel to one line and opens it again (a tap on the panel works too)
	TaskPanelKey = Enum.KeyCode.T,
})

-- Look and feel of the mini game windows (client PanelKit): an error shakes the window ShakePixels
-- left / right for ShakeSeconds and lights its outline red for FlashSeconds; a win shows a stamp.
-- Sounds are Roblox built-in sounds; any free asset id works too.
Config.PanelUi = table.freeze({
	ShakePixels = 6,
	ShakeSeconds = 0.3,
	FlashSeconds = 0.35,
	ClickSoundId = "rbxasset://sounds/clickfast.wav",
	DoneSoundId = "rbxasset://sounds/electronicpingshort.wav",
	ErrorSoundId = "rbxasset://sounds/electronicpingshort.wav",
	ErrorSoundSpeed = 0.45, -- the same ping played slow and low reads as a buzz
	Volume = 0.5,
	-- every game window (mini games, shops, lockers) shrinks to fit a small (phone) screen, this
	-- many pixels from its edges (GameWindow.fitToScreen; user, 2026-12-08)
	FitMargin = 8,
	-- ... and never takes more than this part of the screen's width or height, so some of the game
	-- shows round it (user, 2026-12-08: on a phone the windows covered everything)
	MaxScreenShare = 0.85,
	-- on a phone a window may use the whole screen (FitMargin only), and its text grows up to this
	-- many pixels on screen as far as it fits its box (GameWindow.fitToScreen; user, 2026-12-08: the
	-- shrunk windows had ~8 px text)
	PhoneMinText = 18,
})

-- Sitting on map furniture (SeatServer): chairs, couches, bean bags with the Sittable attribute.
Config.Seating = table.freeze({
	SitRange = 6, -- studs from a seat to sit down (the server checks)
})

-- Darts on the kitchenette dartboard (Rooms.Galley.Props.Dartboard). E at the board starts a
-- round of DartsPerRound darts: the camera looks at the board, the aim sways, a click throws. The
-- server lands each dart up to Spread studs from the aim (+ ExhaustedSpread at full exhaustion) and
-- scores it by the real sectors (rings: shares of ScoreRadius, the edge of the double ring). A
-- finished round takes ReliefBase + ReliefPerPoint per point (at most ReliefMax) off exhaustion,
-- once per ReliefCooldown seconds per player.
Config.Darts = table.freeze({
	DartsPerRound = 3,
	PromptRange = 10, -- studs from the board for the "Play darts" prompt
	ThrowRange = 14, -- studs from the board to throw (the server checks)
	ThrowCooldown = 0.6, -- seconds between throws
	ScoreRadius = 0.75, -- studs: the outer edge of the double ring
	Rings = table.freeze({ Bull = 0.15, OuterBull = 0.3, TrebleIn = 0.515, TrebleOut = 0.65, DoubleIn = 0.85 }),
	AimLimit = 1.3, -- studs from the centre the aim may be
	Spread = 0.07, -- studs a fresh player's dart may land from the aim
	ExhaustedSpread = 0.15, -- more at full exhaustion
	ReliefBase = 8,
	ReliefPerPoint = 0.1,
	ReliefMax = 20,
	ReliefCooldown = 90,
	ClearSeconds = 3, -- the darts stay in the board this long after the round
	ViewDistance = 6, -- studs in front of the board for the aiming camera
	SwayAmount = 0.06, -- studs the aim sways (client)
	SwaySpeed = 1.7, -- sway cycles per second (client)
	FlySeconds = 0.25, -- the dart's flight to the board
})

-- The washroom mirror (Rooms.Toilet.Props.Mirror). The client shows the room and the players in it
-- reflected (MirrorController): parts within Range studs in front of the mirror, HalfWidth sideways
-- and HalfHeight up or down, at most MaxParts (biggest first); players within Range are redrawn
-- every frame while you are within ViewRange of the mirror.
Config.Mirror = table.freeze({
	Range = 22,
	HalfWidth = 18,
	HalfHeight = 9,
	MaxParts = 600,
	MaxPartSize = 120, -- studs: bigger parts (the ground, the outer shell) are left out
	WallDepth = 2, -- studs: thinner parts across the mirror's plane (its frame, wall stripes) are left out
	ViewRange = 30, -- studs from the mirror the reflection is drawn
	MaxFov = 100, -- degrees, when standing right at the mirror
	PixelsPerStud = 60, -- the mirror's canvas
	Ambient = Color3.fromRGB(190, 190, 190),
})

-- Where each breakable system (Config.Wear.Systems) breaks on the map: the minimap marks the
-- broken one and a fire (Config.Fire) burns on it. A FacilityState Fault attribute -> the map
-- objects (paths under Workspace.Ship); IndexAttribute = which of them is broken.
local BREAKDOWN_SPOTS = table.freeze({
	Power = table.freeze({
		Fault = "Blackout",
		IndexAttribute = "TrippedBreaker",
		Targets = table.freeze({ "Rooms.PowerRoom.Props.BreakerT1", "Rooms.PowerRoom.Props.BreakerT2" }),
	}),
	Servers = table.freeze({
		Fault = "ServerFault",
		IndexAttribute = "BrokenServer",
		Targets = table.freeze({
			"Rooms.LifeSupport.Props.Server1",
			"Rooms.LifeSupport.Props.Server2",
			"Rooms.LifeSupport.Props.Server3",
			"Rooms.LifeSupport.Props.Server4",
			"Rooms.LifeSupport.Props.Server5",
			"Rooms.LifeSupport.Props.Server6",
		}),
	}),
	Wiring = table.freeze({ Fault = "WiringFault", Targets = table.freeze({ "Rooms.LifeSupport.Props.WirePanel" }) }),
	Ventilation = table.freeze({ Fault = "VentilationMalfunction", Targets = table.freeze({ "Rooms.LifeSupport.Props.VentilationUnit" }) }),
})

-- Fires (FireServer, rules: Shared.Fire). Only a breakdown starts one: when a system breaks, a fire
-- starts on the broken object with a chance that grows every day. It burns until put out with a
-- fire extinguisher (repairing the system does not put it out) and hurts everyone close to it,
-- hazmat suit or not. Everyone gets an alarm and the minimap marks it orange. Never in training.
local FIRE_ROOMS = table.freeze({ Power = "Power Room", Servers = "Life Support", Wiring = "Life Support", Ventilation = "Life Support" })
local fireSystems = {}
for _, id in { "Power", "Servers", "Wiring", "Ventilation" } do
	local spot = BREAKDOWN_SPOTS[id]
	table.insert(fireSystems, table.freeze({
		Id = id, -- the Config.Wear system
		Fault = spot.Fault,
		IndexAttribute = spot.IndexAttribute,
		Targets = spot.Targets,
		Room = FIRE_ROOMS[id], -- for the alarm: "FIRE in the <Room>!"
	}))
end
-- The alarm plates right under the day timer (top 12, 40 tall): the reactor's (red) and a fire's
-- (orange), stacked in that order while they last. The status lines under the timer (Tired,
-- Adrenaline, Coffee) move down to make room. Under the HUD and every window (mini games, shop...),
-- over the fire's orange screen edges.
Config.AlertPlates = table.freeze({
	Top = 58,
	Height = 36,
	Gap = 6,
	DisplayOrder = 8,
})

Config.Fire = table.freeze({
	Difficulty = DIFFICULTY, -- the chance a breakdown starts a fire: the tier's Fire
	PutOutSeconds = 3, -- seconds of powder to put out a full fire
	RegrowPerSecond = 0.5, -- a fire left alone grows back this many seconds of powder a second
	DamagePerSecond = 10, -- HP a second to everyone close to the fire (a hazmat suit does not help)
	BurnRange = 4, -- studs from the burning object where it hurts
	SprayMargin = 2, -- studs: the powder passing this close to the burning object counts as a hit
	SprayGraceSeconds = 0.25, -- a fire counts as sprayed this long after the last hit (the spray ticks every 0.1 s)
	TickSeconds = 0.1,
	Systems = table.freeze(fireSystems),
	-- hard to miss: while a fire burns every station lamp pulses orange (the reactor alarm and a
	-- power cut come first), a banner names the room, and the screen's edges glow orange near it
	NearRange = 14, -- studs from the fire where the screen edges start to glow (full at BurnRange)
	EdgeMaxOpacity = 0.55, -- the edges at their strongest (1 = solid orange)
	EdgePulseSeconds = 0.8,
	-- the plate naming the burning room: Config.AlertPlates
	Lamp = table.freeze({ -- same fields as Config.ReactorAlarm's lamp look
		PulseSeconds = 1.6,
		LightColor = Color3.fromRGB(255, 120, 30),
		LightLow = 0.2,
		LightHigh = 1.6,
		LampLow = Color3.fromRGB(90, 35, 8),
		LampHigh = Color3.fromRGB(255, 140, 40),
	}),
})

local minimapIncidents = {}
for _, id in { "Power", "Servers", "Wiring", "Ventilation" } do
	local spot = BREAKDOWN_SPOTS[id]
	table.insert(minimapIncidents, table.freeze({ Attribute = spot.Fault, IndexAttribute = spot.IndexAttribute, Targets = spot.Targets }))
end
for _, system in Config.Fire.Systems do
	table.insert(minimapIncidents, table.freeze({
		Attribute = "Fire_" .. system.Id,
		IndexAttribute = "FireAt_" .. system.Id,
		Targets = system.Targets,
		Fire = true,
	}))
end

-- The round minimap (bottom-left; on phones bottom-left too, above the joystick: user, 2026-12-08).
-- A 2D plan of the floors and walls of the player's level, turned so the way the camera looks is
-- up; the arrow in the middle stays still. Shows room names, a marker for every task not done yet
-- and a blinking one at every emergency (off the map: on the edge). Paths are from
-- Workspace.Ship. On a phone it shrinks (not below TouchMinScale) to fit between the
-- joystick and the folded task panel (Shared.Minimap.touchScale).
Config.Minimap = table.freeze({
	Size = 160, -- pixels across the map (computer; with its rim clear of the bars above it)
	TouchSize = 100, -- pixels across (phone, before shrinking to fit; user, 2026-12-09: was 130)
	Margin = 16, -- pixels from the screen corner
	TouchBottom = 110, -- pixels from the bottom on a phone (the joystick is under it)
	TouchTopClear = 130, -- pixels from the top kept free on a phone (the folded task panel)
	TouchMinScale = 0.5,
	PixelsPerStud = 1.2,
	FloorMaxThickness = 2, -- studs: thinner flat parts are floors, the rest are walls
	WedgeStrips = 8, -- a flat-lying wedge (floor corner triangle) is drawn as this many strips
	MarkerBlinkSeconds = 0.5,
	-- the look: a steel rim RimWidth pixels wide round the map (it glows red during a breakdown,
	-- one glow every RimPulseSeconds) and a yellow status plate StatusHeight pixels tall above it;
	-- a breakdown marker sends out a ring every PulseRingSeconds
	RimWidth = 10,
	StatusHeight = 26,
	RimPulseSeconds = 1,
	PulseRingSeconds = 1,
	-- Levels, top first. A wall is drawn on a level when it crosses ProbeY; a floor when its top
	-- is between FloorMinY and FloorMaxY. The player is on the first level with PlayerMinY <= y.
	Levels = table.freeze({
		-- the ship 1.5x (2026-12-10): main floor y 1, the engine pit -17, the engineering deck -42 (ceiling -18)
		table.freeze({ Name = "Main", ProbeY = 3, FloorMinY = -17.5, FloorMaxY = 12, PlayerMinY = -18 }), -- -18: the engineering deck's ceiling
		table.freeze({ Name = "Engineering", ProbeY = -38, FloorMinY = -44, FloorMaxY = -34, PlayerMinY = -math.huge }),
	}),
	-- where the plan's parts are (Recursive = false: only direct children, not props)
	Sources = table.freeze({
		table.freeze({ Path = "Floors", Recursive = true }),
		table.freeze({ Path = "Walls", Recursive = true }),
		table.freeze({ Path = "Rooms.EngineRoom.LowerFloor", Recursive = false }),
		table.freeze({ Path = "Rooms.EngineRoom.Balcony", Recursive = true }),
		table.freeze({ Path = "Rooms.PowerRoom", Recursive = false }),
		table.freeze({ Path = "Rooms.EngineeringDeck", Recursive = false }),
	}),
	-- room names, written in the middle of the room's parts
	Rooms = table.freeze({
		table.freeze({ Path = "Bridge", Label = "Bridge", Level = 1 }),
		table.freeze({ Path = "Rooms.Galley", Label = "Galley", Level = 1 }),
		table.freeze({ Path = "Rooms.Toilet", Label = "Toilet", Level = 1 }),
		table.freeze({ Path = "Rooms.CrewQuarters", Label = "Crew Quarters", Level = 1 }),
		table.freeze({ Path = "Rooms.PowerRoom", Label = "Power Room", Level = 1 }),
		table.freeze({ Path = "Rooms.LifeSupport", Label = "Life Support", Level = 1 }),
		table.freeze({ Path = "Rooms.CargoBay", Label = "Cargo Bay", Level = 1 }),
		table.freeze({ Path = "Rooms.Recycling", Label = "Recycling", Level = 1 }),
		table.freeze({ Path = "Rooms.Decontamination", Label = "Decon", Level = 1 }),
		table.freeze({ Path = "Rooms.EngineRoom", Label = "Engine Room", Level = 1 }),
		table.freeze({ Path = "Rooms.EngineeringDeck", Label = "Engineering Deck", Level = 2 }),
	}),
	-- task Id -> where it is done
	TaskTargets = table.freeze({
		ProduceEnergy = "EngineCore.FuelRodPanel",
		CheckReactor = "Bridge.ReactorMonitor",
		InspectCameras = "Bridge.CctvMonitor",
		Announcement = "Bridge.Microphone",
		SellWaste = "Rooms.Recycling.Props.SalePad",
		LoadFuelRod = "EngineCore.FuelRodPanel",
		CalibratePressure = "Rooms.EngineeringDeck.Props.PressureRegulator",
		CheckDiagnostics = "Rooms.EngineeringDeck.Props.DiagnosticsScreen",
		WaterPlants = "Rooms.CrewQuarters.Props.Decor_PottedPlant1", -- one of the 5 (2 more in the kitchenette)
		RunTreadmill = "Rooms.CrewQuarters.Props.Decor_Treadmill",
		PunchBag = "Rooms.CrewQuarters.Props.PunchingBag.Hitbox",
		FixServerWiring = "Rooms.LifeSupport.Props.WirePanel",
		FixVentilation = "Rooms.LifeSupport.Props.VentilationUnit",
		BalanceCoolant = "Rooms.EngineeringDeck.Props.CoolantPump",
	}),
	-- emergencies: a FacilityState attribute -> where to fix it (IndexAttribute picks one of Targets);
	-- Fire = true: a fire (drawn orange, hides the breakdown marker at the same spot)
	Incidents = table.freeze(minimapIncidents),
})

-- Physical items: fuel rods, hazmat suits, containers. Held with the left mouse button (one at a
-- time), they float in front of the player and fall when released.
Config.Items = table.freeze({
	GrabRange = 10, -- studs from the character to an item it can grab
	CrosshairSize = 6, -- pixels: the dot in the middle of the screen (first person)
	CrosshairHoverSize = 12, -- pixels: the dot over an item you can grab
	HoldDistance = 5, -- studs in front of the player where a held item floats
	HoldMaxDistance = 14, -- the server drops an item that gets farther than this from its holder
	WallPadding = 1, -- studs a held item keeps in front of a wall between the player and it
	GhostDistance = 4, -- a held item stuck this far from where it should be passes through obstacles
	InsertRange = 3, -- a fresh rod this close to an empty fuel slot goes in by itself
	ContainerDropMargin = 2, -- studs above a container's top where a released item still drops in
	HeavyWalkSpeed = 12, -- walk speed while carrying something heavy (no sprint)
	CleanSuitBelow = 1, -- % : a suit below this counts as clean (shown as 0 %)
	LockerCapacity = 10, -- suits the hazmat locker holds
	LockerStartSuits = 6, -- suits in it at the start of a round (no daily refill: more are bought in the shop)
	LockerRange = 1.5, -- studs from the locker: a clean suit carried or dropped this close goes back in
	-- Label: the name shown when looking at an item. Heavy: slower, no sprint. Capacity: a container.
	-- Inventory: E picks it up into the inventory (Config.Inventory); it can still be carried with the mouse.
	Kinds = table.freeze({
		-- named by its fuel type; carried standing up, like it hangs on the wall rack
		FuelRod = table.freeze({ Label = "Fuel cell", Heavy = false, HoldUpright = true }),
		HazmatSuit = table.freeze({ Label = "Hazmat suit", Heavy = false }),
		-- a dead player's body (DeathServer marks it): dragged by the torso, limbs dangling.
		-- Dangles: no turning with the holder. NoLabel: no floating name. NoStore: never into a
		-- container, locker or inventory.
		Body = table.freeze({ Label = "Body", Heavy = false, Dangles = true, NoLabel = true, NoStore = true }),
		Tablets = table.freeze({ Label = "Tablets", Heavy = false, Inventory = true }),
		Bandage = table.freeze({ Label = "Bandage", Heavy = false, Inventory = true }),
		-- selected in the inventory, hold E on a body (DeathServer)
		Defibrillator = table.freeze({ Label = "Defibrillator", Heavy = false, Inventory = true }),
		Adrenaline = table.freeze({ Label = "Adrenaline shot", Heavy = false, Inventory = true }),
		Banana = table.freeze({ Label = "Banana", Heavy = false, Inventory = true }),
		Juice = table.freeze({ Label = "Juice", Heavy = false, Inventory = true }),
		ReadyMeal = table.freeze({ Label = "Ready meal", Heavy = false, Inventory = true }),
		-- kitchenette: coffee from the coffee machine, snacks from the vending machine
		Coffee = table.freeze({ Label = "Coffee", Heavy = false, Inventory = true }),
		Chips = table.freeze({ Label = "Chips", Heavy = false, Inventory = true }),
		ChocolateBar = table.freeze({ Label = "Chocolate bar", Heavy = false, Inventory = true }),
		-- containers: open boxes that carry what is inside. Shielded: what is inside neither radiates nor glows.
		-- (SpawnItem markers place some every round: a contamination container in Decontamination, and a
		-- wooden one (general waste) plus a contamination one (toxic waste) in the Garbage room.)
		ContaminationContainer = table.freeze({ Label = "Contamination container", Heavy = true, Capacity = 6, Shielded = true }),
		WoodenContainer = table.freeze({ Label = "Cargo crate", Heavy = true, Capacity = 6 }),
		-- HoldUpright: held standing up (not turned sideways like other items)
		FireExtinguisher = table.freeze({ Label = "Fire extinguisher", Heavy = false, HoldUpright = true, Inventory = true }),
		-- sealed boxes from the packaging machine (Config.Waste): closed, sold on the sale pad
		SealedWoodenContainer = table.freeze({ Label = "Sealed waste crate", Heavy = true }),
		SealedContaminationContainer = table.freeze({ Label = "Sealed toxic container", Heavy = true }),
		-- Opens: a short click (shorter than TapSeconds) opens it, holding carries it
		DeliveryBox = table.freeze({ Label = "Delivery box", Heavy = false, Opens = true }),
		BananaPeel = table.freeze({ Label = "Banana peel", Heavy = false }), -- left by an eaten banana
		-- made on a toilet, flushed away. Worthless: a waste box with it inside sells for nothing
		Poop = table.freeze({ Label = "Poop", Heavy = false, Worthless = true }),
		-- the mop cleans puddles (Config.Puddles); when worn out it breaks into a stick and a cloth
		-- MopView: in first person seen by its cloth in front, the stick rising to the hand (InventoryController)
		Mop = table.freeze({ Label = "Mop", Heavy = false, HoldUpright = true, Inventory = true, MopView = true }), -- named with its wipes left
		MopStick = table.freeze({ Label = "Mop stick", Heavy = false }), -- always general waste
		MopCloth = table.freeze({ Label = "Mop cloth", Heavy = false }), -- toxic waste when Contaminated
	}),
	TapSeconds = 0.25, -- a press shorter than this on an item that opens is a click (opens it)
})

-- The inventory: Slots slots at the bottom centre of the screen for items marked Inventory in
-- Config.Items.Kinds (food, medicine, tools). E on such an item picks it up, keys 1-6 select a
-- slot (the item shows in the right hand), Q drops it, F eats/uses food and medicine, the right
-- mouse button uses a tool (extinguisher: spray, mop: hold on a puddle). Dying drops everything.
Config.Inventory = table.freeze({
	Slots = 6,
	PickupRange = 8, -- studs from the character to an item E picks up
	DropDistance = 2.5, -- studs in front of the player where a dropped item lands
	WallPadding = 1, -- studs a dropped item keeps in front of a wall
	RefreshSeconds = 0.5, -- how often the slot names (charge, wipes, freshness) are updated
	-- phones (user, 2026-12-08): smaller slots (pixels; 64 on a computer); the bar hides while a
	-- game window is open on every device
	TouchSlotSize = 44,
})

-- Roblox's on-screen action buttons on a phone (Shared.TouchButtons, user 2026-12-08): an arc
-- round the home spot, the place Roblox gives its jump button. A slot is { column, row } counted
-- in buttons from that spot: column -1 is left of it, row 1 above it. User, 2026-12-09: Sprint
-- matters more than Jump, so Sprint is big on the home spot and Jump a normal button above it.
-- Roblox draws at most 7 action buttons (the 8th is never made: the CCTV view's Exit was missing,
-- user 2026-12-08), so keep the slots within 7 (Jump does not count); the CCTV view has its own
-- PREV / EXIT / NEXT buttons (ControlRoomController).
Config.TouchButtons = table.freeze({
	Gap = 8, -- pixels between two buttons, and between a button and the home spot
	Margin = 4, -- pixels a button keeps from the screen edge
	Big = "Sprint", -- the button that takes the home spot at the jump button's full size
	SprintOnColor = Color3.fromHex("FFC531"), -- Sprint's tint while it is held (Hazard Yellow)
	Slots = table.freeze({
		Sprint = table.freeze({ 0, 0 }),
		Jump = table.freeze({ 0, 1 }), -- Roblox's jump button, shrunk to a normal one
		InventoryTool = table.freeze({ -1, 0 }), -- Use
		TakeOffSuit = table.freeze({ -1, 1 }),
		InventoryEat = table.freeze({ 0, 2 }),
		InventoryDrop = table.freeze({ -1, 2 }),
	}),
	-- where the arc's top row goes when it would cover the HUD (the health / RAD / sleep bars under
	-- the money on a short phone screen, user 2026-12-08): further left, lower down
	LowSlots = table.freeze({
		InventoryEat = table.freeze({ -2, 0 }),
		InventoryDrop = table.freeze({ -2, 1 }),
	}),
})

-- Medicine and food: E on the item (in hand or on the floor) uses it up, even if it does nothing.
Config.Consumables = table.freeze({
	Items = table.freeze({
		Tablets = table.freeze({ Action = "Use", RadiationFactor = 0.5 }), -- halves the body's radiation (not the suit's)
		Bandage = table.freeze({ Action = "Use", HealFraction = 0.3 }), -- 30 % of max health
		-- removes Tired (not radiation, not slipping) and gives +10 % speed for 60 s
		Adrenaline = table.freeze({ Action = "Use", RemovesTired = true, SpeedBoost = 0.1, BoostSeconds = 60 }),
		Banana = table.freeze({ Action = "Eat", Heal = 5, LeavesPeel = true }), -- HP
		Juice = table.freeze({ Action = "Drink", Heal = 5 }), -- HP
		ReadyMeal = table.freeze({ Action = "Eat", Heal = 15 }), -- HP (x Config.Kitchen.Microwave.WarmMultiplier when warm)
		-- +15 % speed for 60 s; does not add up with adrenaline (the bigger boost counts)
		Coffee = table.freeze({ Action = "Drink", SpeedBoost = 0.15, BoostSeconds = 60 }),
		Chips = table.freeze({ Action = "Eat", Heal = 10 }), -- HP
		ChocolateBar = table.freeze({ Action = "Eat", Heal = 10 }), -- HP
	}),
	-- a banana peel lying on the floor trips whoever steps on it (it stays there)
	Peel = table.freeze({
		TripRadius = 2, -- studs sideways from the peel
		TripHeight = 6, -- studs above the peel where the character's root still counts as standing on it (a 1.3x body stands at 3.9)
		TripSeconds = 2, -- time on the floor
		Cooldown = 1, -- seconds after getting up before slipping again
		SlideSpeed = 22, -- studs/s forward when slipping
	}),
})

-- Fire extinguisher: hold the right mouse button while carrying it to spray powder. No refill:
-- an empty one stays empty (buy a new one). Hangs itself on the wall mount when brought close.
Config.Extinguisher = table.freeze({
	Capacity = 15, -- seconds of spray in a full extinguisher
	SprayRange = 12, -- studs the powder reaches (Config.Fire)
	MountRange = 2, -- studs: an extinguisher this close to the free wall mount hangs itself up
})

-- Puddles and the mop (PuddleServer). Puddles appear at fixed spots (Shared.PuddleSpots), one at a
-- time: a round starts with none; every random RespawnMin..MaxSeconds one puddle appears at a random
-- spot without one, then the timer starts again (only while the day runs, never in the training shift). Walking
-- through any puddle trips you; a toxic one also radiates around it (and glows). Hold E on a puddle
-- with a mop in your hands to mop it up. A mop cleans MopDurability puddles, then breaks into a
-- stick (always general waste) and a cloth (general waste, or toxic waste if the mop ever wiped a
-- toxic puddle: such a mop and its cloth glow, Contaminated attribute, Shared.Waste.isToxic).
Config.Puddles = table.freeze({
	RespawnMinSeconds = 120, -- a new puddle somewhere on the station after a random time between these two
	RespawnMaxSeconds = 180,
	MopDurability = 5, -- puddles one mop cleans before it breaks
	MopSeconds = 1.5, -- hold the right mouse button on a puddle this long (mop selected in the inventory)
	MopSwingsPerSecond = 2, -- while mopping the cloth in first person sweeps left and right this often...
	MopSwingWidth = 0.35, -- ...this far each way (studs, in front of the camera)
	MopLatency = 0.3, -- seconds early the server still accepts a finished wipe (network delay)
	MopRange = 8, -- studs from the puddle
	Size = 5, -- studs: the puddle's diameter
	TripRadius = 2.5, -- studs sideways from the puddle's center: stepping in it trips you
	TripHeight = 6, -- studs above the puddle where the character's root still counts as in it (a 1.3x body stands at 3.9; jumping clears it)
	TripSeconds = 2, -- time on the floor
	Cooldown = 1, -- seconds after getting up before slipping again
	SlideSpeed = 22, -- studs/s forward when slipping
	ToxicEmitRate = 0.1, -- % per second a toxic puddle adds to everyone within Config.Radiation.SuitEmitRange
	ToxicDamagePerSecond = 5, -- HP per second while standing in a toxic puddle (none in a hazmat suit)
	Kinds = table.freeze({
		Water = table.freeze({ Label = "Water puddle", Toxic = false }),
		Toxic = table.freeze({ Label = "Toxic puddle", Toxic = true }),
	}),
})

-- Fuel rod types. Burn: how many times longer than a basic rod (Config.FuelRods.BurnSeconds) it lasts;
-- power and heat are the same for every type.
Config.FuelTypes = table.freeze({
	-- Name: the item label ("Deuterium Cell 64%"). Short: shown above the engine slot ("D2  64%")
	U235 = table.freeze({ Name = "Hydrogen", Short = "H2", Burn = 1 }),
	U238 = table.freeze({ Name = "Deuterium", Short = "D2", Burn = 2 }),
	Pu239 = table.freeze({ Name = "Antimatter", Short = "AM", Burn = 3.5 }),
})

-- Ordering terminal in the Storage Warehouse: goods cost Power Money and drop onto the delivery
-- platform from above (one delivery at a time). Offline during a blackout.
Config.Shop = table.freeze({
	UseRange = 8, -- studs from the terminal
	DeliverySeconds = 10, -- from ordering until the box drops
	MaxItemsPerOrder = 8, -- items in one box
	DropHeight = 45, -- studs above the platform where the box appears
	Sections = table.freeze({ "Fuel", "Medicine", "Food", "Tools" }), -- upgrades have their own terminal (Config.Upgrades)
	-- Item: the item kind (Config.Items.Kinds) that is delivered
	Catalog = table.freeze({
		table.freeze({ Id = "U235", Section = "Fuel", Name = "Hydrogen Cell", Price = 60, Item = "FuelRod", FuelType = "U235", Description = "Basic fuel cell. Burns 8 min." }),
		table.freeze({ Id = "U238", Section = "Fuel", Name = "Deuterium Cell", Price = 110, Item = "FuelRod", FuelType = "U238", Description = "Burns twice as long (200 %)." }),
		table.freeze({ Id = "Pu239", Section = "Fuel", Name = "Antimatter Cell", Price = 180, Item = "FuelRod", FuelType = "Pu239", Description = "Burns 3.5 times as long (350 %)." }),
		table.freeze({ Id = "Tablets", Section = "Medicine", Name = "Tablets", Price = 40, Item = "Tablets", Description = "Halves the radiation on your body." }),
		table.freeze({ Id = "Bandage", Section = "Medicine", Name = "Bandage", Price = 30, Item = "Bandage", Description = "Restores 30 % of health." }),
		table.freeze({ Id = "Adrenaline", Section = "Medicine", Name = "Adrenaline shot", Price = 60, Item = "Adrenaline", Description = "Removes all negative effects (not radiation)." }),
		table.freeze({ Id = "Defibrillator", Section = "Medicine", Name = "Defibrillator", Price = 1000, Item = "Defibrillator", Description = "Brings a dead teammate back. One use." }),
		table.freeze({ Id = "Banana", Section = "Food", Name = "Banana", Price = 10, Item = "Banana", Description = "Restores 5 HP. Leaves a slippery peel." }),
		table.freeze({ Id = "Juice", Section = "Food", Name = "Juice", Price = 10, Item = "Juice", Description = "Restores 5 HP." }),
		table.freeze({ Id = "ReadyMeal", Section = "Food", Name = "Ready meal", Price = 25, Item = "ReadyMeal", Description = "Restores 15 HP, 30 HP heated in the microwave." }),
		table.freeze({ Id = "ContaminationContainer", Section = "Tools", Name = "Contamination container", Price = 80, Item = "ContaminationContainer", Description = "Keeps radioactive items safe inside." }),
		table.freeze({ Id = "WoodenContainer", Section = "Tools", Name = "Cargo crate", Price = 40, Item = "WoodenContainer", Description = "A crate for general waste." }),
		table.freeze({ Id = "FireExtinguisher", Section = "Tools", Name = "Fire extinguisher", Price = 50, Item = "FireExtinguisher", Description = "Puts out fires. Runs out after a while." }),
		table.freeze({ Id = "Mop", Section = "Tools", Name = "Mop", Price = 30, Item = "Mop", Description = "Hold E on a puddle to mop it up. Cleans 5 puddles, then breaks." }),
		table.freeze({ Id = "HazmatSuit", Section = "Tools", Name = "Hazmat suit", Price = 75, Item = "HazmatSuit", Description = "A new, clean suit. Protects from radiation and toxic puddles." }),
	}),
})

-- Robux shop (user's choice 2026-12-06): one-time purchases for Robux, from the SHOP button on the
-- station (RobuxShopServer, Shared.RobuxShop). No own currency. Not sold in the training shift.
-- Each product is a developer product on Roblox: ProductId 0 = not created yet (not shown).
-- Kind: Item = an item from the order catalog (ShopId) into the buyer's hands (a free slot, else at
-- their feet); Money = +Amount Power Money for the team; Fuel = an express box with the ShopId rod
-- dropped at the Storage Warehouse at once (no delivery wait, free for the team); Cleanup = the
-- whole team's body radiation to 0 and tiredness gone. Robux: the price shown on the button (the
-- real price is the product's price on Roblox).
local function robuxProduct(p: { [string]: any })
	return table.freeze(p)
end
Config.RobuxShop = table.freeze({
	Sections = table.freeze({ "Items", "Team" }),
	Products = table.freeze({
		robuxProduct({ Id = "HazmatSuit", Section = "Items", Kind = "Item", ShopId = "HazmatSuit", Name = "Hazmat suit", Description = "A clean suit, right into your hands.", Robux = 15, ProductId = 3742663265 }),
		robuxProduct({ Id = "FireExtinguisher", Section = "Items", Kind = "Item", ShopId = "FireExtinguisher", Name = "Fire extinguisher", Description = "A full extinguisher, right into your hands.", Robux = 10, ProductId = 3742663415 }),
		robuxProduct({ Id = "Adrenaline", Section = "Items", Kind = "Item", ShopId = "Adrenaline", Name = "Adrenaline shot", Description = "Removes tiredness, +10 % speed for 60 s.", Robux = 10, ProductId = 3742663420 }),
		robuxProduct({ Id = "Tablets", Section = "Items", Kind = "Item", ShopId = "Tablets", Name = "Tablets", Description = "Halves the radiation on your body.", Robux = 5, ProductId = 3742663426 }),
		robuxProduct({ Id = "Bandage", Section = "Items", Kind = "Item", ShopId = "Bandage", Name = "Bandage", Description = "Restores 30 % of health.", Robux = 5, ProductId = 3742663431 }),
		robuxProduct({ Id = "TeamMoney500", Section = "Team", Kind = "Money", Amount = 500, Name = "+500 Credits", Description = "For the whole team, right now.", Robux = 25, ProductId = 3742663434 }),
		robuxProduct({ Id = "TeamMoney1500", Section = "Team", Kind = "Money", Amount = 1500, Name = "+1500 Credits", Description = "For the whole team, right now.", Robux = 59, ProductId = 3742663436 }),
		robuxProduct({ Id = "ExpressFuel", Section = "Team", Kind = "Fuel", ShopId = "Pu239", Name = "Express Antimatter", Description = "An Antimatter Cell drops into the Cargo Bay now. Free for the team.", Robux = 25, ProductId = 3742663442 }),
		robuxProduct({ Id = "Cleanup", Section = "Team", Kind = "Cleanup", Name = "Radiation cleanup", Description = "Radiation and tiredness gone for the whole team.", Robux = 29, ProductId = 3742663444 }),
	}),
	QueueSeconds = 1, -- how often a waiting purchase (dead buyer, day changing) is tried again
	OpenKey = Enum.KeyCode.B, -- opens / closes the shop window (the SHOP button too: phones)
})

-- Upgrades: bought at the upgrade terminal in the Control Room (UpgradeServer) with the team's Power
-- Money and installed at once (no delivery). Offline during a blackout. Prices: one per level (level 1, 2, 3). A meltdown resets them all.
-- Effects: Cooling -> Config.ReactorSim.CoolingPerUpgradeLevel, Pressure -> Config.ReactorSim.
-- PressureSlowdownPerUpgradeLevel, Wear = <system> -> Config.Wear.UpgradeSlowdown for that system,
-- BackupGenerator -> the cooling pumps keep full power in a blackout (Config.Power.PumpsDuringBlackout).
Config.Upgrades = table.freeze({
	UseRange = 8, -- studs from the terminal
	List = table.freeze({
		table.freeze({ Id = "Cooling", Name = "Cooling system", Description = "+25 % radiator cooling per level.", Prices = table.freeze({ 200, 400, 700 }) }),
		table.freeze({ Id = "Pressure", Name = "Pressure system", Description = "Pressure builds up 25 % slower per level.", Prices = table.freeze({ 200, 400, 700 }) }),
		table.freeze({ Id = "Servers", Name = "Ship computers", Description = "Computers wear out 25 % slower per level.", Prices = table.freeze({ 200, 400, 700 }), Wear = "Servers" }),
		table.freeze({ Id = "Wiring", Name = "Wiring", Description = "Wiring wears out 25 % slower per level.", Prices = table.freeze({ 200, 400, 700 }), Wear = "Wiring" }),
		table.freeze({ Id = "Ventilation", Name = "Air recycler", Description = "The air recycler clogs 25 % slower per level.", Prices = table.freeze({ 200, 400, 700 }), Wear = "Ventilation" }),
		table.freeze({ Id = "Power", Name = "Power grid", Description = "The power grid wears out 25 % slower per level.", Prices = table.freeze({ 200, 400, 700 }), Wear = "Power" }),
		table.freeze({ Id = "BackupGenerator", Name = "Backup generator", Description = "Keeps the cooling pumps at full power in a blackout.", Prices = table.freeze({ 500 }) }),
	}),
})

-- Galley (KitchenServer): coffee machine, vending machine, microwave, fridge, food spoilage.
-- Coffee and snacks cost the team's Power Money; the machines and the microwave need power.
Config.Kitchen = table.freeze({
	UseRange = 6, -- studs from a machine to use it
	Coffee = table.freeze({
		Price = 10, -- Power Money per cup (paid when brewing starts)
		BrewSeconds = 5, -- the cup appears next to the machine after this
	}),
	Vending = table.freeze({
		-- Item: the item kind that drops out (Config.Items.Kinds); snacks never spoil
		Snacks = table.freeze({
			table.freeze({ Id = "Chips", Item = "Chips", Name = "Chips", Price = 15 }),
			table.freeze({ Id = "ChocolateBar", Item = "ChocolateBar", Name = "Chocolate bar", Price = 15 }),
		}),
	}),
	Microwave = table.freeze({
		HeatSeconds = 5,
		Heats = table.freeze({ ReadyMeal = true }), -- what can be heated
		WarmMultiplier = 2, -- warm food heals this many times more (stays warm)
	}),
	Fridge = table.freeze({
		Slots = 8, -- items it holds (shared by the team)
		StoreRange = 1.5, -- studs from the fridge: food carried or dropped this close goes in
		SpoilSlowdown = 4, -- food spoils this many times slower inside
		-- what fits in
		Accepts = table.freeze({ Banana = true, Juice = true, ReadyMeal = true, Coffee = true, Chips = true, ChocolateBar = true }),
	}),
	Spoil = table.freeze({
		FreshSeconds = 420, -- seconds outside the fridge until food spoils (one day)
		Perishable = table.freeze({ Banana = true, Juice = true, ReadyMeal = true }),
	}),
	-- eating spoiled food heals nothing and makes either a gas cloud or a puddle
	Gas = table.freeze({
		Chance = 0.5, -- chance of gas (otherwise a puddle)
		Radius = 6, -- studs
		DamagePerSecond = 3, -- to everyone in the cloud
		Seconds = 8, -- how long the cloud stays
	}),
	Puddle = table.freeze({
		Radius = 2.5, -- studs
		Height = 4, -- studs above the puddle where a character's root still counts as standing in it
		DamagePerSecond = 5, -- to whoever stands in it
		CleanSeconds = 3, -- hold E this long to clean it up (it stays until then)
	}),
})

-- Missed bedtime: slower walking and no sprint at the start of the next day.
Config.Tired = table.freeze({
	Seconds = 60, -- how long it lasts from the start of the new day
	WalkSpeed = 12, -- studs per second (normal walking is Config.Movement.WalkSpeed)
})

-- Power Money: energy sold to the grid becomes the team's shared money, paid each morning.
Config.Economy = table.freeze({
	TickSeconds = 0.5, -- how often the server counts the produced energy
	MoneyPerMegajoule = 0.01, -- 1 Power Money per 100 MJ: ~500 a day at the normal 120 MW
	StartMoney = 0, -- balance at the start of a round (a meltdown resets it)
	Difficulty = DIFFICULTY, -- the day's quota: the tier's Quota +-QuotaSpread (day 1: ~35 GJ, ~5 min at 120 MW)
	QuotaRounding = 100, -- MJ, keeps the quota a round number
	ShortfallFineMultiplier = 2, -- missed quota: fine = 2x the money value of the missing energy
	-- bankrupt (the evening's fines bigger than the money + the day's earnings): this long to pay the
	-- debt off with Robux team money (Config.RobuxShop), else the shift is lost (user, 2026-12-07)
	BailoutSeconds = 20,
	-- the forecast under the money turns red and blinks when tonight's fines will not be covered, but
	-- only this many seconds before the day's end (earlier a short quota is normal)
	ForecastAlarmSeconds = 120,
})

-- The day's tasks (user, 2026-12-05). Every morning: the Fixed tasks + MandatoryPicks random tasks
-- from MandatoryPool + OptionalPicks from OptionalPool (Shared.DayTasks.roll; yesterday's picks
-- only when the pool has no others). Breakdown tasks (wires, server, ventilation, coolant) come on
-- top during the day and pay nothing.
-- Money: an optional task pays OptionalReward at once; every mandatory task still not done in the
-- evening costs MissedMandatoryFine next morning. The energy quota has its own fine instead
-- (Config.Economy).
local TASK_REWARD = 40 -- Power Money for an optional task (a normal day brings ~500)
local TASK_FINE = 100 -- Power Money per missed mandatory task
local function mandatoryTask(id: string, title: string)
	return table.freeze({ Id = id, Title = title, Mandatory = true, Fine = TASK_FINE })
end
local function optionalTask(id: string, title: string)
	return table.freeze({ Id = id, Title = title, Mandatory = false, Reward = TASK_REWARD })
end
Config.Tasks = table.freeze({
	OptionalReward = TASK_REWARD,
	MissedMandatoryFine = TASK_FINE,
	OptionalPicks = 3, -- the mandatory picks: Config.Difficulty (the tier's MandatoryPicks)
	Fixed = table.freeze({
		-- the cycle's plan in km for players (user, 2026-12-10); the quota stays MJ inside
		table.freeze({ Id = "ProduceEnergy", Title = "Fly the cycle's distance", Mandatory = true }),
		mandatoryTask("CheckReactor", "Check the engine"),
	}),
	MandatoryPool = table.freeze({
		mandatoryTask("LoadFuelRod", "Load a fresh fuel cell"), -- a rod carried into a reactor slot
		mandatoryTask("CalibratePressure", "Calibrate the pressure"), -- the pressure regulator mini game won
		mandatoryTask("CheckDiagnostics", "Check engineering diagnostics"), -- the diagnostics computer opened
		mandatoryTask("InspectCameras", "Inspect all cameras"), -- every camera seen at the CCTV monitor
	}),
	OptionalPool = table.freeze({
		optionalTask("Announcement", "Make an announcement"),
		optionalTask("SellWaste", "Jettison sealed waste"),
		optionalTask("MopPuddle", "Mop up a puddle"),
		optionalTask("WaterPlants", "Water the plants"), -- Config.Fitness: FitnessServer
		optionalTask("RunTreadmill", "Run on the treadmill"),
		optionalTask("PunchBag", "Punch the punching bag"),
	}),
	-- actions of other systems that finish a day task: Rod / Pressure are MVP `award` actions
	-- (init.server), Diagnostics comes from WearServer, Mop from PuddleServer
	ActionTasks = table.freeze({
		Rod = "LoadFuelRod",
		Pressure = "CalibratePressure",
		Diagnostics = "CheckDiagnostics",
		Mop = "MopPuddle",
	}),
})

-- The fitness day tasks (user, 2026-12-05; rules: Shared.Fitness, server: FitnessServer).
-- Plants: Decor_PottedPlant* parts in the rooms' Props (5: kitchenette 2, living quarters 3).
-- Treadmill: Rooms.CrewQuarters.Props.Decor_Treadmill (its front, -Z, is the console, facing the room:
-- the back stands against the wall, so the runner looks into the room; players step off on its -X side). Punching bag: the Model
-- Rooms.CrewQuarters.Props.PunchingBag (Blender model asset 105837287200182) with an invisible
-- Hitbox part; it swings about its HangPoint attribute (the ceiling).
Config.Fitness = table.freeze({
	Plants = table.freeze({
		TaskId = "WaterPlants",
		HoldSeconds = 2, -- hold E this long at a plant
		UseRange = 6, -- studs from the character to the plant
	}),
	Treadmill = table.freeze({
		TaskId = "RunTreadmill",
		RunSeconds = 15, -- user, 2026-12-06 (was 30); running this long finishes the task; stepping off starts over
		UseRange = 7,
		BeltHeight = 0.13, -- the belt's top above the part's bottom, as a share of the part's height
		StepOff = 2, -- studs beside the treadmill where a runner steps off
		RunAnimSpeed = 1.4, -- the run animation plays this fast (a brisk jog)
	}),
	Bag = table.freeze({
		TaskId = "PunchBag",
		Hits = 20, -- the team's hits of the day that finish the task
		MinInterval = 0.5, -- seconds between counted hits of one player (2 a second)
		UseRange = 6, -- studs from the character to the bag's hitbox
		SwingDegrees = 6, -- how far a hit swings the bag
		SwingSeconds = 0.9, -- until it hangs still again
		-- "Huss huss huss" (user, 2026-12-09, a TikTok meme; Sounds.Clips.BagHuss) on top of the thud:
		-- ComboHits counted punches by one player within ComboSeconds play it, then no combo plays it
		-- for ComboCooldown seconds; the punch that finishes the task always plays it, unless it still
		-- plays (HussSeconds: the clip's length, 1.93 s)
		ComboHits = 3, -- the clip has three "huss"
		ComboSeconds = 1.6, -- three counted punches take 1 s at the fastest (MinInterval)
		ComboCooldown = 10,
		HussSeconds = 2,
	}),
})

-- Background music (MusicController, user 2026-12-07): the songs in SoundService.StationSounds.<Folder>
-- play one after another in random order (never the same twice in a row), quietly, only for this
-- player. Off during the end-of-day screen and the game-over scene (a new song next morning); at
-- volume 0 while the player sleeps (the lullaby plays then).
Config.Music = table.freeze({
	Folder = "Music",
	Volume = 0.105, -- every station song plays at this volume (the Volume set in Studio is not used)
	LobbyVolume = 0.15, -- the lobby's songs (user: the station 30 % quieter, the lobby as it was)
	FadeSeconds = 1.5, -- fade in / out / to silence
	-- the lobby place (src/lobby/client): these songs, the same way (random, quiet), never paused
	LobbySongs = table.freeze({
		"rbxassetid://139252977045342", -- "Main Menu Theme"
		"rbxassetid://15689444712", -- "Generic - Lobby Theme"
		"rbxassetid://125586394550795", -- "Deep Hotel Lobby"
	}),
})

-- Sound effects the server plays on a part, heard by everyone near it (SoundServer).
-- From..To (seconds): play only that part of the file; RollOffMin/Max (studs): the clip's own
-- hearing range instead of RollOffMaxDistance. The original Sound objects to listen to in
-- Studio are kept in SoundService.StationSounds (the code only uses the ids below).
Config.Sounds = table.freeze({
	RollOffMaxDistance = 60, -- studs: the sounds fade out by this distance
	FallDelay = 0.2, -- seconds after the slip sound (BananaSlip is 0.2 s long) the fall sound plays
	-- the music box melody (the Sound named <Sound> in SoundService.StationSounds: its Volume there is the
	-- loudest it gets) on repeat while the player sleeps and through the end-of-day screen, only for
	-- them (LullabyController); it fades in / out over these seconds
	Lullaby = table.freeze({ Sound = "MusicBoxNewDay", FadeInSeconds = 1.5, FadeOutSeconds = 1.5 }),
	Clips = table.freeze({
		BananaSlip = table.freeze({ Id = "rbxassetid://70557734865364", Volume = 0.8 }), -- slipping on a peel or a puddle
		FallImpact = table.freeze({ Id = "rbxassetid://7472418093", Volume = 0.8 }), -- hitting the floor after the slip
		BagHit = table.freeze({ Id = "rbxassetid://7472418093", Volume = 0.5, RollOffMin = 8, RollOffMax = 40 }), -- a punch on the bag (the fall's thud, quieter)
		BagHuss = table.freeze({ Id = "rbxassetid://91554347444647", Volume = 0.5, RollOffMin = 8, RollOffMax = 40 }), -- "Huss huss huss" (SoundService.StationSounds.HussHussHussSound): a punch combo, the bag task done (Fitness.Bag)
		MopBreak = table.freeze({ Id = "rbxassetid://90091919296355", Volume = 0.8 }), -- the mop breaks
		Mopping = table.freeze({ Id = "rbxassetid://9120645496", Volume = 0.9, RollOffMin = 6, RollOffMax = 40, From = 0.25, To = 1.45 }), -- "Wet Mop Back Forth Movement On Floor 1" (Pro Sound Effects), two strokes looped: on the puddle while mopping
		Cough = table.freeze({ Id = "rbxassetid://97460089200629", Volume = 0.7, RollOffMin = 6, RollOffMax = 40, From = 0.5, To = 1.5 }), -- only the double cough (0.5-1.5 s): a body at Radiation.CoughFrom %
		Locker = table.freeze({ Id = "rbxassetid://9119634456", Volume = 0.6 }), -- personal lockers open / close, a suit from the hazmat locker
		-- the hazmat suit: a zipper as it goes on / off (from the wearer, heard nearby) and the breath
		-- inside the helmet on repeat (only the wearer hears it: SuitController)
		SuitOn = table.freeze({ Id = "rbxassetid://9113260699", Volume = 0.42 }),
		SuitOff = table.freeze({ Id = "rbxassetid://9121003784", Volume = 0.42 }),
		SuitBreathing = table.freeze({ Id = "rbxassetid://17853395765", Volume = 0.15 }),
		-- one file with two clicks: the first (0.4-1.2 s) turns the intercom on, the second off
		MicOn = table.freeze({ Id = "rbxassetid://110539827937537", Volume = 0.56, From = 0.4, To = 1.2 }),
		MicOff = table.freeze({ Id = "rbxassetid://110539827937537", Volume = 0.56, From = 1.44, To = 2.22 }),
		-- the reactor's hum on repeat, from the middle of the vessel: full volume within RollOffMin studs
		-- (the vessel is 22 wide), fading out by RollOffMax (the reactor hall)
		ReactorHum = table.freeze({ Id = "rbxassetid://9125446564", Volume = 0.2, RollOffMin = 14, RollOffMax = 50 }),
		-- kitchenette
		CoffeeBrew = table.freeze({ Id = "rbxassetid://9113846158", Volume = 1 }), -- loops while the coffee brews (a quiet drip)
		Drink = table.freeze({ Id = "rbxassetid://122655478751221", Volume = 0.7 }), -- drinking juice or coffee
		-- one file: the door opens (0-0.95 s) and shuts (0.95-2.2 s); open = the fridge window opens
		FridgeOpen = table.freeze({ Id = "rbxassetid://9118127083", Volume = 1, From = 0, To = 0.95 }),
		FridgeClose = table.freeze({ Id = "rbxassetid://9118127083", Volume = 1, From = 0.95, To = 2.2 }),
		VendingBuy = table.freeze({ Id = "rbxassetid://87123900728301", Volume = 0.8 }), -- a snack bought
		MicrowaveRun = table.freeze({ Id = "rbxassetid://4399963971", Volume = 0.5, From = 0.5, To = 10.5 }), -- loops while heating
		MicrowaveDone = table.freeze({ Id = "rbxassetid://106123953900389", Volume = 0.7 }), -- the meal is warm
		-- garbage processing: the belt's noise loops while it runs (its steadiest 9 s); the lever's click
		ConveyorRun = table.freeze({ Id = "rbxassetid://9113910299", Volume = 0.4, From = 0.5, To = 9.5, RollOffMin = 10, RollOffMax = 60 }),
		ConveyorSwitch = table.freeze({ Id = "rbxassetid://9120103996", Volume = 0.8 }),
		WarehouseOrder = table.freeze({ Id = "rbxassetid://101396758527961", Volume = 0.6, From = 0.2, To = 2.6 }), -- an order placed
		Shower = table.freeze({ Id = "rbxassetid://636968709", Volume = 0.6 }), -- loops while a shower's water runs
		-- CCTV: one file, the screen turns on (entering the cameras) and off (leaving); a click per switch
		CctvEnter = table.freeze({ Id = "rbxassetid://9119973936", Volume = 1, From = 0.15, To = 1.4 }),
		CctvExit = table.freeze({ Id = "rbxassetid://9119973936", Volume = 1, From = 2.4, To = 3.4 }),
		CctvSwitch = table.freeze({ Id = "rbxassetid://9120095628", Volume = 0.8 }),
		-- one short metal clunk: a fuel rod in or out of a slot, an item put away (lockers, the fridge)
		FuelRodInsert = table.freeze({ Id = "rbxassetid://93106551428019", Volume = 0.8 }),
		FuelRodExtract = table.freeze({ Id = "rbxassetid://93106551428019", Volume = 0.8 }),
		StoreItem = table.freeze({ Id = "rbxassetid://93106551428019", Volume = 0.6 }),
		-- loops while the extinguisher sprays: only the clip's first steady burst
		Extinguisher = table.freeze({ Id = "rbxassetid://120643713400000", Volume = 0.5, From = 0.05, To = 2.4 }),
		-- loops on a burning object while the fire lasts ("fire_loop_1", Creator Store)
		Fire = table.freeze({ Id = "rbxassetid://90775708931474", Volume = 0.6, RollOffMin = 6, RollOffMax = 45 }),
	}),
})

-- Room doors (DoorServer): every doorway has a frame and a leaf (workspace.Ship.Doors, built by
-- art/station-props/place_doors.luau). Hinged doors swing into the room, opened and closed with E on
-- the handle. The storage roller shutter and the reactor blast doors slide up by themselves when a
-- player comes near (Auto) and close again a moment after the last one left.
Config.Doors = table.freeze({
	UseRange = 8, -- studs from a hinged door's handle
	StartOpen = true, -- hinged doors are open when the server starts (automatic ones start closed)
	AutoRange = 10, -- studs from the middle of the doorway that open an automatic door
	AutoCloseSeconds = 2, -- an automatic door closes this long after the last player left
	AutoCheckSeconds = 0.2, -- how often the server looks for players at the automatic doors
	Kinds = table.freeze({
		Hinge = table.freeze({ Seconds = 0.45, OpenAngle = 88 }), -- degrees; under 90 so the wide leaf never swings into the wall beside the doorway
		-- Keep: studs of the leaf left below the wall when open. The shutter's bottom has to clear the
		-- eye of the scaled-up character (Config.Character); its top rises through the roof, where nobody sees it.
		Shutter = table.freeze({ Seconds = 0.7, Keep = 1, Auto = true }),
		Blast = table.freeze({ Seconds = 0.9, Keep = 0.3, Auto = true }),
	}),
})

-- Lobby: a separate place with rooms for 1/2/3/4 players. A full room counts down and sends its
-- crew to a private (reserved) server of the station. Before release the two places swap roles
-- (the lobby becomes the start place): only the two place ids below change.
-- World records of days survived (user, 2026-12-07): one table for everyone, ALL TIME and THIS WEEK
-- (a new OrderedDataStore every Monday 00:00 UTC), top 10 on two boards in the lobby, the world rank
-- on the end screen (Shared.Leaderboard).
Config.Leaderboard = table.freeze({
	-- the records are km from Earth (user, 2026-12-10); the old BestDays stores held days of the old game
	AllTimeStore = "BestDistance_v1",
	WeekStorePrefix = "BestDistanceWeek_", -- + the week's number
	TopCount = 10, -- rows on each lobby board
	RankPageSize = 100, -- the end screen finds the player in the top 100, else "100+"
	RefreshSeconds = 120, -- the lobby boards reread the stores this often
})

Config.Lobby = table.freeze({
	-- swapped for release (user, 2026-12-07): the lobby is the start place, players land there first
	GamePlaceId = 121539753809056, -- the station place
	LobbyPlaceId = 84284668740287, -- the lobby place (the start place); 0 = no lobby (no bounce, no "Exit to lobby")
	RoomSizes = table.freeze({ 1, 2, 3, 4 }), -- players per room, one pad each
	CountdownSeconds = 5, -- a full room waits this long before the crew is sent
	PadHeight = 10, -- studs above the pad that still count as standing on it
	ErrorSeconds = 4, -- how long a failed teleport stays on the room's sign
	DoorRiseSeconds = 0.8, -- the gate's blast door slides up (and later down) this fast on a launch
	DoorOpenSeconds = 4, -- seconds from the start of the rise until it starts to come down
	-- the barrier around each pad: players standing on it can't walk / jump off by accident,
	-- players outside walk in freely (collision groups); leave with the LEAVE button or LeaveKey
	BarrierGap = 1, -- studs between the pad edge and the barrier (a body never starts inside the wall)
	BarrierHeight = 14, -- the invisible wall: higher than any jump
	BarrierGlowHeight = 4, -- the see-through colored wall players see while someone is on the pad
	BarrierThickness = 0.4,
	BarrierGlowTransparency = 0.6,
	LeaveStep = 3, -- studs in front of the barrier where LEAVE puts the player
	LeaveKey = Enum.KeyCode.Q,
	BarrierGroup = "PadBarrier", -- collision group of the barrier walls
	OnPadGroup = "OnPad", -- collision group of the characters standing on a pad (the only ones the walls stop)
	CrewWaitSeconds = 30, -- the station waits at most this long for the whole crew to load
	-- While the station is still the start place: players landing on a normal station server are
	-- sent to the lobby. Harmless after the swap (the station is then reached only by teleport).
	BounceToLobby = true,
})

-- Scenery around the station (meadow, mountains, river): client-only decoration from
-- ReplicatedStorage.Scenery, put into the world only while the player's body or camera is in one of
-- the Zones (outside, or inside right next to an exit so it is there before they step out).
Config.Scenery = table.freeze({
	PollInterval = 0.25, -- seconds between "am I outside?" checks
	HideDelay = 3, -- seconds after going back in before the scenery is taken out of the world
	RippleSpeed = 6, -- studs per second the river ripples flow
	-- the ship (user, 2026-12-10): no meadow in space, the stars are the sky box. A zone is
	-- { Min = Vector3, Max = Vector3 } if scenery outside the ship ever comes back
	Zones = table.freeze({}),
})

return table.freeze(Config)
