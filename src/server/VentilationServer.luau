--!strict
-- Ventilation unit on the server. It clogs when worn out (WearServer decides): the propeller stops
-- (FacilityState.VentilationMalfunction, the clients stop spinning it), the task "Unclog the
-- ventilation" appears in the day's list and the building gets background radiation that grows
-- while it stays broken (RadiationServer asks brokenFor()). A player presses E at the unit, gets
-- the trash pieces and drags them out of the propeller on the client; the server counts every
-- piece and repairs the unit when all are out.
-- Map parts it uses (built in Studio):
--   Rooms.LifeSupport.Props.VentilationUnit.Housing   the unit (prompt)
--   Rooms.LifeSupport.Props.VentilationUnit.Fan       the propeller (spun by clients)
--   Rooms.LifeSupport.Props.Ventilation_Light         status light (optional)
--   Ship.RadiationZones parts with Zone = Config.Ventilation.ZoneName   the building
-- Remote VentilationEvent:
--   server -> client: ("Open", clog), ("Close")
--   client -> server: ("Pull", pieceIndex), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DayTasks = require(ReplicatedStorage.Shared.DayTasks)
local Radiation = require(ReplicatedStorage.Shared.Radiation)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Ventilation = require(ReplicatedStorage.Shared.Ventilation)
local WearServer = require(script.Parent.WearServer)
local WiresServer = require(script.Parent.WiresServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

export type DayApi = {
	completeTask: (string, Player?) -> (),
	addTask: (DayTasks.Definition) -> boolean,
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
}

export type Api = {
	breakVentilation: () -> (),
	brokenFor: () -> number?, -- seconds since it broke, nil while it works
}

type Session = { Clog: Ventilation.Clog, Removed: Ventilation.Removed }
type ZoneBox = { Part: { CFrame: CFrame, Size: Vector3 }, Zone: string }

local VentilationServer = {}

function VentilationServer.findUnit(props: Instance?): (BasePart?, BasePart?)
	local unit = props and props:FindFirstChild("VentilationUnit")
	local housing = unit and unit:FindFirstChild("Housing")
	if housing == nil or not housing:IsA("BasePart") then
		return nil, nil
	end
	local light = (props :: Instance):FindFirstChild("Ventilation_Light")
	return housing, if light and light:IsA("BasePart") then light else nil
end

-- Is the point inside any zone named zoneName (the building)?
function VentilationServer.isInBuilding(zones: { ZoneBox }, position: Vector3, zoneName: string): boolean
	for _, zone in zones do
		if zone.Zone == zoneName and Radiation.isInside(zone.Part.CFrame, zone.Part.Size, position) then
			return true
		end
	end
	return false
end

function VentilationServer.start(day: DayApi, wear: WearServer.Api): Api?
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.VentilationEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local cfg = Config.Ventilation
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	local housing, light = VentilationServer.findUnit(room and room:FindFirstChild("Props"))
	if housing == nil then
		-- a breakdown nobody can fix would irradiate the building for good
		warn("[Ventilation] no VentilationUnit.Housing in the server room, ventilation breakdowns are off")
		return nil
	end
	local unit = housing :: BasePart

	local broken = false
	local brokenAt = 0
	local token = 0 -- changes with every breakdown and repair, stops old blink loops
	local sessions: { [Player]: Session } = {}

	local prompt = unit:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Air recycler"
	prompt.ActionText = "Unclog"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = unit

	local function near(player: Player): boolean
		local distance = Reach.getDistance(player.Character, unit.Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	local function drawLight()
		if light then
			light.Color = WiresServer.lightColor(broken)
			light.Material = Enum.Material.Neon
		end
	end

	local function closeAll()
		for player in sessions do
			remote:FireClient(player, "Close")
		end
		table.clear(sessions)
	end

	local function repair(byPlayer: Player?)
		if not broken then
			return
		end
		broken = false
		token += 1
		wear.repaired("Ventilation")
		facility:SetAttribute("VentilationMalfunction", false)
		prompt.Enabled = false
		drawLight()
		closeAll()
		if byPlayer then
			-- the screen shows only the newest notice: the task's own notice first, ours last
			day.completeTask(cfg.Task.Id, byPlayer)
			notice:FireAllClients("Air recycler fixed by " .. byPlayer.DisplayName)
		end
	end

	local function breakVentilation()
		if broken then
			return
		end
		broken = true
		brokenAt = os.clock()
		token += 1
		wear.markBroken("Ventilation")
		facility:SetAttribute("VentilationMalfunction", true)
		prompt.Enabled = true
		drawLight()
		day.addTask(cfg.Task) -- its "New task" notice first, so the alarm below stays on screen
		notice:FireAllClients(VentilationServer.cloggedText())
		local myToken = token
		task.spawn(function()
			local on = true
			while token == myToken and light do
				task.wait(0.5)
				if token ~= myToken then
					break
				end
				on = not on
				light.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
		end)
	end

	prompt.Triggered:Connect(function(player: Player)
		if not broken or not near(player) then
			return
		end
		local clog = Ventilation.newClog(cfg.TrashCount, function(min: number, max: number): number
			return rng:NextNumber(min, max)
		end, cfg)
		sessions[player] = { Clog = clog, Removed = {} } -- pressing E again starts over
		remote:FireClient(player, "Open", clog)
	end)

	RemoteGuard.connect(remote, function(player: Player, kind: any, index: any)
		if kind == "Close" then
			sessions[player] = nil
			return
		end
		if kind ~= "Pull" then
			return
		end
		local session = sessions[player]
		if session == nil or not broken then
			return
		end
		if not near(player) then -- walked away: the client closes its window on its own
			sessions[player] = nil
			remote:FireClient(player, "Close")
			return
		end
		if Ventilation.pull(session.Clog, session.Removed, index) and Ventilation.isCleared(session.Clog, session.Removed) then
			repair(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)

	facility:SetAttribute("VentilationMalfunction", false)
	drawLight()

	-- a new day lists the task again if it is still broken;
	-- a new round (day 1) starts with working ventilation
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			repair(nil)
		elseif broken then
			day.addTask(cfg.Task)
		end
	end)

	-- the ventilation's wear decides when it clogs
	wear.register("Ventilation", breakVentilation)

	return {
		breakVentilation = breakVentilation,
		brokenFor = function(): number?
			return if broken then os.clock() - brokenAt else nil
		end,
	}
end

-- The alarm when the ventilation clogs: where to go (the unit is in Life Support).
function VentilationServer.cloggedText(): string
	return "AIR RECYCLER CLOGGED! Radiation is rising, unclog it in Life Support"
end

return VentilationServer
