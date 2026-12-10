--!strict
-- The coolant minigame on the server. The cooling pipes clog during the day (PipeEfficiency, set by
-- ReactorServer) and are not cleaned by themselves. Once the flow drops below
-- Config.Coolant.ShowBelowFlow, the coolant pump console in the basement wakes up, the task
-- "Balance the coolant" appears and a new random puzzle is made: three containers holding whole
-- divisions of water (CoolantPuzzle). One player at a time presses E at the console, picks a
-- container and then another: one division pours from the first into the second. When all hold
-- the same, the pipes are clean again. The client only names the two containers: the server pours
-- and judges.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Rooms.EngineeringDeck.Props.CoolantPump   the console (a part, or a model by its PrimaryPart)
-- Remote CoolantEvent:
--   server -> client: ("Open", levels, target), ("Levels", levels), ("Solved"), ("Close")
--   client -> server: ("Pour", from, to), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local CoolantPuzzle = require(ReplicatedStorage.Shared.CoolantPuzzle)
local DayTasks = require(ReplicatedStorage.Shared.DayTasks)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

local REACH_EVERY = 0.5 -- seconds between checks that the player is still at the console

export type DayApi = {
	completeTask: (string, Player?) -> (),
	addTask: (DayTasks.Definition) -> boolean,
	dayStarted: RBXScriptSignal,
}
export type ReactorApi = { cleanPipes: () -> () }
export type PourResult = "Poured" | "Solved" | "Nothing"

local CoolantServer = {}

-- The console: CoolantPump in the basement props (a model counts by its PrimaryPart).
function CoolantServer.findPump(props: Instance?): BasePart?
	local pump = props and props:FindFirstChild("CoolantPump")
	if pump == nil then
		return nil
	elseif pump:IsA("BasePart") then
		return pump
	elseif pump:IsA("Model") then
		return pump.PrimaryPart
	end
	return nil
end

-- What the prompt offers: balancing while the pipes need it, a look at them otherwise.
function CoolantServer.actionText(needed: boolean): string
	return if needed then "Balance coolant" else "Check pipes"
end

-- The answer to E at the pump while the pipes are clean.
function CoolantServer.cleanNotice(flow: any, cfg: any): string
	local limit = math.floor(cfg.ShowBelowFlow * 100 + 0.5)
	if type(flow) == "number" and flow == flow then
		return string.format("Cooling pipes are clean (flow %d%%). Balance them when the flow drops below %d%%", math.floor(flow * 100 + 0.5), limit)
	end
	return string.format("Cooling pipes are clean. Balance them when the flow drops below %d%%", limit)
end

-- The console's prompt: always on, so players find the pump; while the pipes are clean, E only says
-- so. Calling it again returns the same prompt.
function CoolantServer.makePrompt(pump: BasePart, cfg: any): ProximityPrompt
	local existing = pump:FindFirstChild("CoolantPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CoolantPrompt"
	prompt.ObjectText = "Coolant pump"
	prompt.ActionText = CoolantServer.actionText(false)
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = pump
	return prompt
end

-- One pick of two containers from the client: pours one division from `from` into `to`.
-- "Solved" when that made every container the same, "Nothing" when it could not pour.
function CoolantServer.handlePour(levels: { number }, from: any, to: any, cfg: any): PourResult
	if not CoolantPuzzle.pour(levels, from, to, cfg.Divisions) then
		return "Nothing"
	end
	return if CoolantPuzzle.isSolved(levels) then "Solved" else "Poured"
end

function CoolantServer.start(day: DayApi, reactor: ReactorApi)
	local cfg = Config.Coolant
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.CoolantEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("EngineeringDeck")
	local found = CoolantServer.findPump(room and room:FindFirstChild("Props"))
	if found == nil then
		warn("[Coolant] no CoolantPump in the basement: nobody can clean the cooling pipes")
		return
	end
	local pump = found :: BasePart
	local prompt = CoolantServer.makePrompt(pump, cfg)

	local levels: { number }? = nil -- the current puzzle while the pipes need balancing
	local user: Player? = nil -- the one player at the console

	local function near(player: Player): boolean
		local distance = Reach.getDistance(player.Character, pump.Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	-- the player at the console goes away (closed the window, walked off, left, a win)
	local function release(tellClient: boolean)
		local player = user
		user = nil
		if player and tellClient and player.Parent then
			remote:FireClient(player, "Close")
		end
	end

	-- the pipes clogged below the threshold: a new random puzzle and the task
	local function becomeNeeded()
		if levels then
			return
		end
		levels = CoolantPuzzle.newLevels(rng, cfg)
		prompt.ActionText = CoolantServer.actionText(true)
		day.addTask(cfg.Task) -- its "New task" notice first, so the one below stays on screen
		notice:FireAllClients(CoolantServer.cloggedText())
	end

	local function solved(byPlayer: Player?)
		if byPlayer and byPlayer == user then
			release(false)
			remote:FireClient(byPlayer, "Solved") -- the window shows the win a moment, then closes
		else
			release(true)
		end
		levels = nil
		prompt.ActionText = CoolantServer.actionText(false)
		reactor.cleanPipes()
		if byPlayer then
			day.completeTask(cfg.Task.Id, byPlayer)
			notice:FireAllClients("Cooling pipes cleaned by " .. byPlayer.DisplayName)
		end
	end

	local function onFlow()
		if GameMode.tutorial() then
			return -- training: the pipes never need balancing
		end
		if CoolantPuzzle.needsBalancing(facility:GetAttribute("PipeEfficiency"), cfg) then
			becomeNeeded()
		end
	end
	facility:GetAttributeChangedSignal("PipeEfficiency"):Connect(onFlow)
	onFlow()

	prompt.Triggered:Connect(function(player: Player)
		if not near(player) then
			return
		end
		local current = levels
		if current == nil then
			notice:FireClient(player, CoolantServer.cleanNotice(facility:GetAttribute("PipeEfficiency"), cfg))
			return
		end
		if user and user ~= player then
			if near(user) then
				notice:FireClient(player, "The coolant pump is in use by " .. user.DisplayName)
				return
			end
			release(true) -- the old user walked away
		end
		user = player
		remote:FireClient(player, "Open", current, CoolantPuzzle.target(current))
	end)

	RemoteGuard.connect(remote, function(player: Player, kind: any, from: any, to: any)
		local current = levels
		if player ~= user or current == nil then
			return
		end
		if kind == "Close" then
			release(false)
		elseif kind == "Pour" then
			if not near(player) then
				release(true)
				return
			end
			local result = CoolantServer.handlePour(current, from, to, cfg)
			-- always the server's levels (also after "Nothing"); a win shows its last pour first
			remote:FireClient(player, "Levels", current)
			if result == "Solved" then
				solved(player)
			end
		end
	end)

	-- the window closes when the player walks away or dies
	local sinceReach = 0
	RunService.Heartbeat:Connect(function(dt: number)
		local player = user
		if player == nil then
			return
		end
		sinceReach += dt
		if sinceReach >= REACH_EVERY then
			sinceReach = 0
			if not near(player) then
				release(true)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		if player == user then
			release(false)
		end
	end)

	-- a new day lists the task again while the pipes still need it; a new round (day 1) starts
	-- with clean pipes (ReactorServer), so no puzzle
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			release(true)
			levels = nil
			prompt.ActionText = CoolantServer.actionText(false)
			onFlow()
		elseif levels then
			day.addTask(cfg.Task)
		end
	end)
end

-- The alarm when the pipes start clogging: where to go (the pump is on the engineering deck).
function CoolantServer.cloggedText(): string
	return "Cooling pipes are clogging! Balance the coolant on the Engineering Deck"
end

return CoolantServer
