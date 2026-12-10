--!strict
-- Wear and tear on the server + the Maintenance Diagnostic Panel in the basement.
-- Every Config.Wear.TickSeconds while the day runs, the registered systems wear out and may
-- break (rules: Shared.Wear). The system servers (WiresServer, VentilationServer, PowerServer)
-- register a break function and report repairs; this server decides WHEN they break.
-- Map parts it uses (built in Studio):
--   Rooms.EngineeringDeck.Props.DiagnosticsScreen   the diagnostics computer's box; a TextLabel in it (on its
--                                            small Screen) shows the worst system (screenText)
-- E on the computer opens the MAINTENANCE DIAGNOSTICS window (InfoWindowController) with a row
-- per system; the server sends the rows and updates them while the player stays near.
-- Remote DiagnosticsEvent:
--   server -> client: ("Open", rows), ("Update", rows), ("Close")
--   client -> server: ("Close")
-- FacilityState attributes (clients only read them): Wear_<Id> (% wear, 100 while broken)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Wear = require(ReplicatedStorage.Shared.Wear)

local LiveWindow = require(script.Parent.LiveWindow)

local COLORS = table.freeze({
	Normal = "#5CFF8A",
	Warning = "#FFD447",
	Danger = "#FF4B4B",
	Broken = "#FF4B4B",
	Unknown = "#9A9A9A",
})

export type DayApi = {
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
	completeTask: ((string, Player?) -> ())?, -- the "Check basement diagnostics" day task
}

export type Api = {
	-- the system's server is on the map: it starts wearing; breakNow is called when it breaks
	register: (id: string, breakNow: () -> ()) -> (),
	-- it broke for another reason (e.g. a blackout caused by something else)
	markBroken: (id: string) -> (),
	repaired: (id: string) -> (),
	-- breaks a registered system right now (the training shift's breakdown steps)
	breakNow: (id: string) -> boolean,
	wearOf: (id: string) -> number?,
	-- for the shop later: upgrade level of a system (0 = none)
	setUpgradeLevel: (id: string, level: number) -> (),
}

export type PanelRow = { Label: string, Bar: string, Text: string, Level: string }

local WearServer = {}

WearServer.COLORS = COLORS

-- worst first: what the small screen shows for the worst system
local SCREEN = {
	{ Level = "Broken", Text = "BROKEN" },
	{ Level = "Danger", Text = "DANGER" },
	{ Level = "Warning", Text = "WORN" },
}

function WearServer.findScreenLabel(props: Instance?): TextLabel?
	local screen = props and props:FindFirstChild("DiagnosticsScreen")
	local label = screen and screen:FindFirstChildWhichIsA("TextLabel", true)
	return label
end

-- The window's rows: one per system. Systems not on the map (no wear given) show "--".
function WearServer.panelRows(systems: { Wear.System }, wear: { [string]: number }, broken: { [string]: boolean }): { PanelRow }
	local cfg = Config.Wear
	local rows = {}
	for _, system in systems do
		local isBroken = broken[system.Id] == true
		local value = wear[system.Id]
		local text = if isBroken then "BROKEN" elseif type(value) == "number" then string.format("%d%%", math.floor(value)) else "--"
		table.insert(rows, {
			Label = string.upper(system.Label),
			Bar = Wear.bar(if isBroken then 100 else value),
			Text = text,
			Level = Wear.level(value, isBroken, cfg),
		})
	end
	return rows
end

-- The small screen: the worst system's state in big letters (ALL OK / WORN / DANGER / BROKEN).
function WearServer.screenText(systems: { Wear.System }, wear: { [string]: number }, broken: { [string]: boolean }): string
	local levels = {}
	for _, row in WearServer.panelRows(systems, wear, broken) do
		levels[row.Level] = true
	end
	for _, entry in SCREEN do
		if levels[entry.Level] then
			return string.format('SYSTEMS\n<font color="%s">%s</font>', COLORS[entry.Level], entry.Text)
		end
	end
	return string.format('SYSTEMS\n<font color="%s">ALL OK</font>', COLORS.Normal)
end

-- The "Open" prompt of the diagnostics computer (no hold). A prompt already there is reused.
function WearServer.makePrompt(computer: BasePart): ProximityPrompt
	local prompt = computer:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Diagnostics Computer"
	prompt.ActionText = "Open"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Wear.PanelUseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = computer
	return prompt
end

function WearServer.start(day: DayApi): Api
	local cfg = Config.Wear
	local systems = cfg.Systems :: { Wear.System }
	local facility = ReplicatedStorage.FacilityState
	local state = Wear.newState(systems)
	local breakers: { [string]: () -> () } = {}
	local currentDay = 1
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local basement = rooms and rooms:FindFirstChild("EngineeringDeck")
	local props = basement and basement:FindFirstChild("Props")
	local label = WearServer.findScreenLabel(props)
	if label == nil then
		warn("[Wear] no DiagnosticsScreen with a TextLabel in the basement, the panel shows nothing")
	else
		label.RichText = true
	end

	-- the diagnostics window: the server keeps it live for the players near the computer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DiagnosticsEvent") :: RemoteEvent
	local computer = props and props:FindFirstChild("DiagnosticsScreen")
	local window = LiveWindow.onRemote(remote, LiveWindow.nearPart(computer, cfg.PanelUseRange))

	-- wear of the systems on the map (the others show "--")
	local function shownWear(): { [string]: number }
		local shown: { [string]: number } = {}
		for _, system in systems do
			if state.Active[system.Id] then
				shown[system.Id] = state.Wear[system.Id]
			end
		end
		return shown
	end

	local function rows(): { PanelRow }
		return WearServer.panelRows(systems, shownWear(), state.Broken)
	end

	local function publish()
		for _, system in systems do
			facility:SetAttribute("Wear_" .. system.Id, math.floor(state.Wear[system.Id] * 10 + 0.5) / 10)
		end
		if label then
			label.Text = WearServer.screenText(systems, shownWear(), state.Broken)
		end
		window.publish(rows)
	end

	if computer and computer:IsA("BasePart") then
		WearServer.makePrompt(computer).Triggered:Connect(function(player: Player)
			window.open(player, rows())
			-- the window opens only for a player near the computer (LiveWindow.nearPart): same check
			local distance = Reach.getDistance(player.Character, computer.Position)
			if day.completeTask and distance and distance <= cfg.PanelUseRange then
				day.completeTask(Config.Tasks.ActionTasks.Diagnostics, player)
			end
		end)
	else
		warn("[Wear] no DiagnosticsScreen computer in the basement, its window is off")
	end

	day.dayStarted:Connect(function(newDay: number)
		currentDay = newDay
		if newDay == 1 then
			Wear.reset(state)
		end
		publish()
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(cfg.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			if day.isRunning() and not GameMode.tutorial() then -- training: nothing breaks by itself
				-- the reactor's power setting (control panel) speeds up wear and breakdowns
				local powerMultiplier = Wear.powerMultiplier(facility:GetAttribute("PowerSetting"), Config.Wear)
				local broke = Wear.step(state, systems, dt, currentDay, powerMultiplier, function(): number
					return rng:NextNumber()
				end, cfg)
				for _, id in broke do
					local breakNow = breakers[id]
					if breakNow then
						task.spawn(breakNow)
					end
				end
			end
			publish()
		end
	end)

	publish()

	return {
		register = function(id: string, breakNow: () -> ())
			if state.Wear[id] == nil then
				warn("[Wear] unknown system " .. id)
				return
			end
			breakers[id] = breakNow
			state.Active[id] = true
			publish()
		end,
		markBroken = function(id: string)
			Wear.markBroken(state, id)
			publish()
		end,
		breakNow = function(id: string): boolean
			local breaker = breakers[id]
			if breaker == nil or state.Broken[id] then
				return false
			end
			Wear.markBroken(state, id)
			publish()
			task.spawn(breaker)
			return true
		end,
		repaired = function(id: string)
			Wear.repaired(state, id)
			publish()
		end,
		wearOf = function(id: string): number?
			return state.Wear[id]
		end,
		setUpgradeLevel = function(id: string, level: number)
			if state.Upgrades[id] ~= nil then
				state.Upgrades[id] = math.max(0, math.floor(level))
			end
		end,
	}
end

return WearServer
