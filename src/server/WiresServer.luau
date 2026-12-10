--!strict
-- Server room wiring on the server. The wiring breaks when worn out (WearServer, system "Wiring"): the reactor
-- dashboard shows NO SIGNAL (FacilityState WiringFault -> ServerMalfunction) and the task "Fix server wiring"
-- appears in the day's list. A player presses E at the wire panel, gets a puzzle and drags the
-- wires on the client; the server checks every wire and repairs the wiring when all match.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Rooms.LifeSupport.Props.WirePanel        the panel (prompt)
--   Workspace.Ship.Rooms.LifeSupport.Props.WirePanel_Light  status light (optional)
-- Remote WiresEvent:
--   server -> client: ("Open", leftColors, rightColors), ("Close")
--   client -> server: ("Connect", leftIndex, rightIndex), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DayTasks = require(ReplicatedStorage.Shared.DayTasks)
local FacilityState = require(script.Parent.FacilityState)
local Reach = require(ReplicatedStorage.Shared.Reach)
local WearServer = require(script.Parent.WearServer)
local Wires = require(ReplicatedStorage.Shared.Wires)
local RemoteGuard = require(script.Parent.RemoteGuard)

local LIGHT_BROKEN = Color3.fromRGB(230, 30, 30)
local LIGHT_OK = Color3.fromRGB(40, 200, 60)

export type DayApi = {
	completeTask: (string, Player?) -> (),
	addTask: (DayTasks.Definition) -> boolean,
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
}

type Session = { Puzzle: Wires.Puzzle, Links: Wires.Links }

local WiresServer = {}

function WiresServer.findPanel(props: Instance?): (BasePart?, BasePart?)
	local panel = props and props:FindFirstChild("WirePanel")
	if panel == nil or not panel:IsA("BasePart") then
		return nil, nil
	end
	local light = (props :: Instance):FindFirstChild("WirePanel_Light")
	return panel, if light and light:IsA("BasePart") then light else nil
end

function WiresServer.lightColor(broken: boolean): Color3
	return if broken then LIGHT_BROKEN else LIGHT_OK
end

function WiresServer.start(day: DayApi, wear: WearServer.Api): { breakWiring: () -> () }?
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.WiresEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local cfg = Config.Wires
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	local panel, light = WiresServer.findPanel(room and room:FindFirstChild("Props"))
	if panel == nil then
		-- a breakdown nobody can fix would block the dashboard for good
		warn("[Wires] no WirePanel in the server room, server breakdowns are off")
		return nil
	end
	local wirePanel = panel :: BasePart

	local broken = false
	local token = 0 -- changes with every breakdown and repair, stops old blink loops
	local sessions: { [Player]: Session } = {}

	local prompt = wirePanel:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Server wiring"
	prompt.ActionText = "Fix wiring"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = wirePanel

	local function near(player: Player): boolean
		local distance = Reach.getDistance(player.Character, wirePanel.Position)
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
		wear.repaired("Wiring")
		FacilityState.setFault(facility, "WiringFault", false)
		prompt.Enabled = false
		drawLight()
		closeAll()
		if byPlayer then
			-- the screen shows only the newest notice: the task's own notice first, ours last
			day.completeTask(cfg.Task.Id, byPlayer)
			notice:FireAllClients("Server wiring fixed by " .. byPlayer.DisplayName)
		end
	end

	local function breakWiring()
		if broken then
			return
		end
		broken = true
		token += 1
		wear.markBroken("Wiring")
		FacilityState.setFault(facility, "WiringFault", true)
		prompt.Enabled = true
		drawLight()
		day.addTask(cfg.Task) -- its "New task" notice first, so the alarm below stays on screen
		notice:FireAllClients(WiresServer.failureText())
		-- the status light blinks so the panel is easy to find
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
		local puzzle = Wires.newPuzzle(cfg.Colors, function(min: number, max: number): number
			return rng:NextInteger(min, max)
		end)
		sessions[player] = { Puzzle = puzzle, Links = {} } -- pressing E again starts a fresh puzzle
		remote:FireClient(player, "Open", puzzle.Left, puzzle.Right)
	end)

	RemoteGuard.connect(remote, function(player: Player, kind: any, left: any, right: any)
		if kind == "Close" then
			sessions[player] = nil
			return
		end
		if kind ~= "Connect" then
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
		if Wires.connect(session.Puzzle, session.Links, left, right) and Wires.isSolved(session.Puzzle, session.Links) then
			repair(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)

	FacilityState.setFault(facility, "WiringFault", false)
	drawLight()

	-- a new day lists the task again if the wiring is still broken;
	-- a new round (day 1) starts with working wiring
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			repair(nil)
		elseif broken then
			day.addTask(cfg.Task)
		end
	end)

	-- the wiring's wear decides when it breaks
	wear.register("Wiring", breakWiring)

	return { breakWiring = breakWiring }
end

-- The alarm when the wiring fails: where to go (the wire panel is in Life Support).
function WiresServer.failureText(): string
	return "WIRING FAILURE! Fix the wire panel in Life Support"
end

return WiresServer
