--!strict
-- The reactor computer on the server. E on the Control Room reactor computer opens a window with
-- two tabs: STATUS (live reactor readings, the client reads FacilityState) and CHECK, the
-- "Check the reactor" checklist (ReactorCheck): real readings, some from lying sensors. The player marks every row OK or WARN
-- and sends it. The server knows the answers and judges: right = the day task is done; wrong =
-- the reactor gets Config.ReactorCheck.HeatPenalty hotter and the player gets new readings.
-- The checklist is there only during a shift and until someone checks the reactor that day
-- (checkState). The window does not open while the server wiring is broken (NO SIGNAL).
-- Map parts it uses (built in Studio):
--   Ship.Bridge.ReactorMonitor              the computer's box (the prompt goes here)
--   Ship.Bridge.ReactorNormsPoster          norms poster for a lone player
--   Ship.Rooms.EngineRoom.Props.ReactorNormsPoster  norms poster for a crew
-- Remote ReactorCheckEvent:
--   server -> client: ("Open", rows?, checkState), ("Wrong", rows, wrongCount, heat), ("Done"),
--                     ("Checked") someone else checked it, ("Close")
--   client -> server: ("Submit", marks), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DashboardServer = require(script.Parent.DashboardServer)
local NormsPoster = require(ReplicatedStorage.Shared.NormsPoster)
local Reach = require(ReplicatedStorage.Shared.Reach)
local ReactorCheck = require(ReplicatedStorage.Shared.ReactorCheck)
local RemoteGuard = require(script.Parent.RemoteGuard)

local TASK_ID = "CheckReactor"

export type DayApi = {
	completeTask: (string, Player?) -> (),
	getDay: () -> number,
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
}
export type ReactorApi = { addHeat: (number) -> () }
export type Poster = { Part: BasePart, Transparency: number }
export type Posters = { Monitor: Poster?, Hall: Poster? }
type Session = { Rows: { ReactorCheck.Row }?, LastWrong: number? } -- Rows nil: no checklist
export type CheckState = "Check" | "Checked" | "NoShift"

local ReactorCheckServer = {}

-- The "Open" prompt of the reactor computer (no hold). A prompt already on the monitor is reused.
function ReactorCheckServer.makePrompt(monitor: BasePart, cfg: any): ProximityPrompt
	local prompt = monitor:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Reactor Computer"
	prompt.ActionText = "Open"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = monitor
	return prompt
end

-- What the CHECK tab offers: the checklist during a shift until the reactor is checked that day.
function ReactorCheckServer.checkState(dayRunning: boolean, checked: boolean): CheckState
	if checked then
		return "Checked"
	end
	return if dayRunning then "Check" else "NoShift"
end

-- Draws the REACTOR NORMS poster (NormsPoster) of the checklist's stats on the poster's front face;
-- a poster drawn before is replaced. Returns its SurfaceGui.
function ReactorCheckServer.makePoster(poster: BasePart, cfg: any): SurfaceGui
	return NormsPoster.build(poster, ReactorCheck.posterRows(cfg))
end

-- Remembers each poster's built transparency (a hidden poster gets it back when shown).
function ReactorCheckServer.posters(parts: { Monitor: BasePart?, Hall: BasePart? }): Posters
	local function wrap(part: BasePart?): Poster?
		return if part then { Part = part, Transparency = part.Transparency } else nil
	end
	return { Monitor = wrap(parts.Monitor), Hall = wrap(parts.Hall) }
end

local function setShown(poster: Poster?, shown: boolean)
	if poster == nil then
		return
	end
	poster.Part.Transparency = if shown then poster.Transparency else 1
	local gui = poster.Part:FindFirstChildOfClass("SurfaceGui")
	if gui then
		gui.Enabled = shown
	end
end

-- Shows the poster of `spot`, hides the other. If that poster is missing the other one stays up.
function ReactorCheckServer.showPoster(posters: Posters, spot: "Monitor" | "Hall")
	local wanted = if spot == "Hall" then posters.Hall else posters.Monitor
	local other = if spot == "Hall" then posters.Monitor else posters.Hall
	if wanted == nil then
		setShown(other, true)
		return
	end
	setShown(wanted, true)
	setShown(other, false)
end

-- Players in the server; PlayerRemoving fires while the leaving player is still in the list.
function ReactorCheckServer.playerCount(listed: number, leaving: boolean?): number
	return math.max(0, listed - (if leaving then 1 else 0))
end

local function findPart(parent: Instance?, name: string): BasePart?
	local part = parent and parent:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end

function ReactorCheckServer.start(day: DayApi, reactor: ReactorApi)
	local cfg = Config.ReactorCheck
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.ReactorCheckEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local room = base and base:FindFirstChild("Bridge")
	local monitor = findPart(room, "ReactorMonitor")
	if monitor == nil then
		warn("[ReactorCheck] no ControlRoom.ReactorMonitor, the reactor check is off")
		return
	end
	local rooms = base and base:FindFirstChild("Rooms")
	local hall = rooms and rooms:FindFirstChild("EngineRoom")
	local monitorPoster = findPart(room, "ReactorNormsPoster")
	local hallPoster = findPart(hall and hall:FindFirstChild("Props"), "ReactorNormsPoster")
	if monitorPoster == nil or hallPoster == nil then
		warn("[ReactorCheck] a ReactorNormsPoster is missing (by the monitor or in the reactor hall)")
	end
	local posters = ReactorCheckServer.posters({ Monitor = monitorPoster, Hall = hallPoster })
	for _, poster in { posters.Monitor, posters.Hall } do
		if poster then
			ReactorCheckServer.makePoster(poster.Part, cfg)
		end
	end
	local function placePoster(leaving: boolean?)
		local count = ReactorCheckServer.playerCount(#Players:GetPlayers(), leaving)
		ReactorCheckServer.showPoster(posters, ReactorCheck.posterSpot(count, cfg))
	end
	placePoster()
	Players.PlayerAdded:Connect(function()
		placePoster()
	end)

	local prompt = ReactorCheckServer.makePrompt(monitor, cfg)
	local sessions: { [Player]: Session } = {}
	local checked = false -- the task is done for today

	local function near(player: Player): boolean
		local distance = Reach.getDistance(player.Character, (monitor :: BasePart).Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	local function newRows(): { ReactorCheck.Row }
		local stats = ReactorCheck.statsForDay(day.getDay(), cfg)
		return ReactorCheck.newRows(facility:GetAttributes(), stats, cfg, rng)
	end

	local function view(rows: { ReactorCheck.Row }): { ReactorCheck.ClientRow }
		return ReactorCheck.rowsForClient(rows, ReactorCheck.showNorms(day.getDay(), cfg), cfg)
	end

	local function close(player: Player)
		if sessions[player] then
			sessions[player] = nil
			remote:FireClient(player, "Close")
		end
	end

	local function closeAll()
		for player in sessions do
			remote:FireClient(player, "Close")
		end
		table.clear(sessions)
	end

	prompt.Triggered:Connect(function(player: Player)
		if not near(player) then
			return
		end
		if not DashboardServer.canCheck(facility:GetAttributes()) then
			notice:FireClient(player, "No signal: fix the server wiring first")
			return
		end
		local state = ReactorCheckServer.checkState(day.isRunning(), checked)
		if state == "Check" then
			local rows = newRows()
			sessions[player] = { Rows = rows, LastWrong = nil } -- E again: new readings
			remote:FireClient(player, "Open", view(rows), state)
		else
			sessions[player] = { Rows = nil, LastWrong = nil } -- the STATUS tab only
			remote:FireClient(player, "Open", nil, state)
		end
	end)

	RemoteGuard.connect(remote, function(player: Player, kind: any, marks: any)
		if kind == "Close" then
			sessions[player] = nil
			return
		end
		local session = sessions[player]
		if kind ~= "Submit" or session == nil or session.Rows == nil then
			return
		end
		if not near(player) or checked or not DashboardServer.canCheck(facility:GetAttributes()) then
			close(player)
			return
		end
		local now = os.clock()
		if not ReactorCheck.canSubmit(session.LastWrong, now, cfg) then
			return -- still in the pause after a wrong checklist
		end
		local right, wrong = ReactorCheck.judge(session.Rows :: { ReactorCheck.Row }, marks)
		if right then
			checked = true
			sessions[player] = nil
			remote:FireClient(player, "Done")
			for other, otherSession in sessions do -- anyone else at the computer: no checklist any more
				otherSession.Rows = nil
				remote:FireClient(other, "Checked")
			end
			day.completeTask(TASK_ID, player)
			return
		end
		reactor.addHeat(cfg.HeatPenalty)
		session.LastWrong = now
		session.Rows = newRows()
		remote:FireClient(player, "Wrong", view(session.Rows), wrong, cfg.HeatPenalty)
		notice:FireAllClients(string.format("Reactor check failed: core +%d °C", cfg.HeatPenalty))
	end)

	-- NO SIGNAL: the readings are gone, open checklists close
	facility:GetAttributeChangedSignal("ServerMalfunction"):Connect(function()
		if not DashboardServer.canCheck(facility:GetAttributes()) then
			closeAll()
		end
	end)

	day.dayStarted:Connect(function()
		checked = false
		closeAll()
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
		placePoster(true)
	end)
end

return ReactorCheckServer
