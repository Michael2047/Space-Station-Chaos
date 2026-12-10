--!strict
-- Basement controls on the server: the cooling valve mini game and the pressure regulator.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Rooms.EngineeringDeck.Props.Valve1..3          valve wheels (any of them starts the valve mini game)
--   Workspace.Ship.Rooms.EngineeringDeck.Props.PressureRegulator  E opens the pressure mini game
--   Workspace.Ship.Rooms.EngineeringDeck.Props.ValveDisplay        status board hanging above the pipes
--   Workspace.Ship.Rooms.EngineeringDeck.Props.RegulatorDisplay    status board on the regulator
--     (each has a small child part "Screen" on the board model's screen: the text goes there)
-- Remote BasementEvent:
--   valve:  server -> client ("OpenValve", seed, startTime), ("Valve", "TooFast"), ("CloseValve")
--           client -> server ("ValveHit" = the bar is full), ("CloseValve")
--   gauge:  server -> client ("OpenGauge", startTime, zone), ("Gauge", result, hits, zone), ("CloseGauge")
--           client -> server ("GaugeClick", clickServerTime), ("CloseGauge")
-- Both mini games: the server keeps each player's session and judges every click / hit.
-- The valve mini game (ValveGame): a win opens the valve (reactor.openValve) for Config.Valve.CoolingSeconds;
-- FacilityState.ValveCooling shows the seconds left.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Basement = require(ReplicatedStorage.Shared.Basement)
local Config = require(ReplicatedStorage.Shared.Config)
local PressureGauge = require(ReplicatedStorage.Shared.PressureGauge)
local Reach = require(ReplicatedStorage.Shared.Reach)
local ValveGame = require(ReplicatedStorage.Shared.ValveGame)

local StatusScreen = require(script.Parent.StatusScreen)
local RemoteGuard = require(script.Parent.RemoteGuard)

local BasementServer = {}

function BasementServer.getValves(props: Instance?): { BasePart }
	local valves = {}
	if props == nil then
		return valves
	end
	for _, child in props:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^Valve%d+$") then
			table.insert(valves, child)
		end
	end
	table.sort(valves, function(a, b)
		return (tonumber(a.Name:sub(6)) or 0) < (tonumber(b.Name:sub(6)) or 0)
	end)
	return valves
end

function BasementServer.nearestDistance(position: Vector3?, parts: { BasePart }): number?
	if position == nil then
		return nil
	end
	local best: number? = nil
	for _, part in parts do
		local d = (part.Position - position).Magnitude
		if best == nil or d < best then
			best = d
		end
	end
	return best
end

-- One full turn of the wheel from closed (0) to fully open (1 = the longest possible cooling time).
function BasementServer.wheelAngle(valve: number): number
	return valve * 2 * math.pi
end

-- The text on a status board (ValveDisplay, RegulatorDisplay): on its small Screen part if it has one.
function BasementServer.screenLabel(part: Instance?, face: Enum.NormalId): TextLabel?
	return StatusScreen.label(part, face)
end

-- releasePressure(amount) -> bar actually released; openValve(seconds) -> seconds the valve is open
-- now (both owned by the reactor).
-- award: MVP points (MvpServer.award) for a won valve game / pressure really released
function BasementServer.start(
	releasePressure: (number) -> number,
	openValve: (number) -> number,
	award: ((Player, string) -> ())?
)
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.BasementEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local settings = Config.Basement
	local valveCfg = Config.Valve
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local basement = rooms and rooms:FindFirstChild("EngineeringDeck")
	local props = basement and basement:FindFirstChild("Props")
	local valves = BasementServer.getValves(props)
	if #valves == 0 then
		warn("[Basement] no valve wheels, the valve mini game is off")
	end

	local function rootPosition(player: Player): Vector3?
		local character = player.Character
		if not Reach.isAlive(character) then
			return nil
		end
		return (character :: Model):GetPivot().Position
	end
	local function nearValve(player: Player): boolean
		local d = BasementServer.nearestDistance(rootPosition(player), valves)
		return d ~= nil and d <= valveCfg.UseRange
	end

	-- valve wheels: E starts the valve mini game (ValveGame); pressing E again starts over
	local valveGames: { [Player]: ValveGame.Session } = {}
	local wheelBase: { [BasePart]: CFrame } = {}
	for _, wheel in valves do
		wheelBase[wheel] = wheel.CFrame
		local prompt = wheel:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
		prompt.ObjectText = "Cooling valve"
		prompt.ActionText = "Turn valve"
		prompt.MaxActivationDistance = valveCfg.UseRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = wheel
		prompt.Triggered:Connect(function(player: Player)
			if not nearValve(player) then
				return
			end
			-- the zone's path comes from the seed: the client draws the same moving zone
			local session = ValveGame.newSession(workspace:GetServerTimeNow(), rng:NextInteger(1, 1048575))
			valveGames[player] = session
			remote:FireClient(player, "OpenValve", session.Seed, session.Start)
		end)
	end

	local function onValve(player: Player, kind: string)
		local session = valveGames[player]
		if session == nil then
			return
		end
		if kind == "CloseValve" then
			valveGames[player] = nil
			return
		end
		if not nearValve(player) then -- walked away
			valveGames[player] = nil
			remote:FireClient(player, "CloseValve")
			return
		end
		local result = ValveGame.finish(session, workspace:GetServerTimeNow(), valveCfg)
		if result == "TooFast" then
			remote:FireClient(player, "Valve", result) -- the client may try again a moment later
		else
			valveGames[player] = nil
			remote:FireClient(player, "CloseValve")
			local left = openValve(valveCfg.CoolingSeconds)
			if award then
				award(player, "Valve")
			end
			notice:FireClient(player, string.format("Valve open: cooling for %d s", math.ceil(left)))
		end
	end

	local gauges: { [Player]: PressureGauge.Session } = {}
	local onGauge: (Player, any, any) -> () -- set below with the regulator
	RemoteGuard.connect(remote, function(player: Player, kind: any, value: any)
		if kind == "GaugeClick" or kind == "CloseGauge" then
			onGauge(player, kind, value)
		elseif kind == "ValveHit" or kind == "CloseValve" then
			onValve(player, kind)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		valveGames[player] = nil
		gauges[player] = nil
	end)

	-- pressure regulator: E opens the pressure mini game (PressureGauge)
	local regulator = props and props:FindFirstChild("PressureRegulator")
	onGauge = function() end
	if regulator and regulator:IsA("BasePart") then
		local function nearRegulator(player: Player): boolean
			local distance = Reach.getDistance(player.Character, regulator.Position)
			return distance ~= nil and distance <= settings.UseRange
		end
		local function hasExcess(): boolean
			local extra = facility:GetAttribute("ExtraPressure")
			return type(extra) == "number" and extra >= 0.5
		end

		local prompt = regulator:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
		prompt.ObjectText = "Pressure Regulator"
		prompt.ActionText = "Release pressure"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = settings.UseRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = regulator
		prompt.Triggered:Connect(function(player: Player)
			if not nearRegulator(player) then
				return
			end
			if not hasExcess() then
				notice:FireClient(player, "No excess pressure")
				return
			end
			local session = PressureGauge.newSession(
				workspace:GetServerTimeNow(),
				PressureGauge.zoneCenter(rng:NextNumber(), settings.GaugeZoneWidth)
			)
			gauges[player] = session -- pressing E again starts over
			remote:FireClient(player, "OpenGauge", session.Start, session.Zone)
		end)

		onGauge = function(player: Player, kind: any, value: any)
			local session = gauges[player]
			if session == nil then
				return
			end
			if kind == "CloseGauge" then
				gauges[player] = nil
				return
			end
			if not nearRegulator(player) then -- walked away
				gauges[player] = nil
				remote:FireClient(player, "CloseGauge")
				return
			end
			local now = workspace:GetServerTimeNow()
			local result = PressureGauge.click(session, PressureGauge.clickTime(value, now, settings), rng:NextNumber(), settings)
			-- always answer (also "Ignored"): the client shows its own guess and waits for this
			remote:FireClient(player, "Gauge", result, session.Hits, session.Zone)
			if result == "Done" then
				gauges[player] = nil
				remote:FireClient(player, "CloseGauge")
				local released = releasePressure(settings.PressureRelease)
				if released > 0 then
					if award then
						award(player, "Pressure")
					end
					notice:FireClient(player, string.format("Released %.0f bar", released))
				else
					notice:FireClient(player, "No excess pressure") -- someone else was faster
				end
			end
		end
	else
		warn("[Basement] no PressureRegulator, pressure can't be released")
	end

	-- screens and wheels follow the facility state
	local valveLabel = BasementServer.screenLabel(props and props:FindFirstChild("ValveDisplay"), Enum.NormalId.Front)
	local regulatorLabel = BasementServer.screenLabel(props and props:FindFirstChild("RegulatorDisplay"), Enum.NormalId.Right)
	if valveLabel then
		valveLabel.RichText = true -- the values are colored
	end
	local function redraw()
		local left = facility:GetAttribute("ValveCooling")
		if valveLabel then
			valveLabel.Text = ValveGame.statusText(left, facility:GetAttribute("PipeEfficiency"), valveCfg)
		end
		if regulatorLabel then
			regulatorLabel.Text = Basement.regulatorText(facility:GetAttribute("ExtraPressure"))
		end
		-- the wheels show how far the valve is open (more time left = turned further)
		local share = if type(left) == "number" then math.clamp(left / valveCfg.MaxCoolingSeconds, 0, 1) else 0
		for wheel, cf in wheelBase do
			wheel.CFrame = cf * CFrame.Angles(BasementServer.wheelAngle(share), 0, 0)
		end
	end
	facility.AttributeChanged:Connect(function(name: string)
		if name == "ValveCooling" or name == "PipeEfficiency" or name == "ExtraPressure" then
			redraw()
		end
	end)
	redraw()
end

return BasementServer
