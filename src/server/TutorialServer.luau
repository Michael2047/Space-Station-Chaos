--!strict
-- The training shift on the station (rules: Shared.Tutorial, steps and numbers: Config.Tutorial).
-- Only on a training server (Shared.GameMode): every player goes through the steps on their own.
-- Each step may set something up first (a breakdown, high pressure, radiation, a box of trash),
-- then waits: for NEXT (TutorialEvent), an event other servers report (notify: Valve, Pressure, Rod,
-- Racked, Sealed, Task:<id>; ordered: an order at the terminal) or a state checked here (holding a rod, wearing a suit, washed, lights back on).
-- Replicated as player attributes: TutorialStep (index into Config.Tutorial.Steps, nil = done) and
-- TutorialTarget (Vector3 the floor arrows lead to, nil = none). The path to the target is found here
-- (only the server's PathfindingService goes through the doors' PassThrough leaves, DoorServer) and
-- sent as ("Path", { Vector3 }) to the client, which draws the arrows ({} = none). The last step opens the beds; when
-- the player sleeps the day ends (DayServer.dayEnded), TutorialDone is saved and the end-of-day screen
-- stays up until they press BACK TO LOBBY. SKIP TRAINING saves it and sends them back at once.
-- Remote TutorialEvent (client -> server): ("Next"), ("Back") inside the HUD tour, ("Skip"),
-- ("Lobby") after the training; ("DevEvent", event) in Studio only.
-- Server -> client: ("LobbyResult", "Leaving" | "Studio" | "Failed") after "Lobby" (lobbyResult),
-- ("Path", { Vector3 }) the floor arrows' path.

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local DayCycle = require(ReplicatedStorage.Shared.DayCycle)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local ItemServer = require(script.Parent.ItemServer)
local MinimapServer = require(script.Parent.MinimapServer)
local Tutorial = require(ReplicatedStorage.Shared.Tutorial)
local TutorialPath = require(ReplicatedStorage.Shared.TutorialPath)
local RemoteGuard = require(script.Parent.RemoteGuard)

export type Deps = {
	day: { openBeds: () -> (), dayEnded: RBXScriptSignal },
	reactor: { addPressure: (number) -> () },
	wear: { breakNow: (string) -> boolean },
	radiation: { body: (Player) -> number?, setBody: (Player, number) -> () },
	items: ItemServer.Api,
	saves: { setTutorialDone: (Player) -> () },
	crew: { sendOne: (Player) -> boolean },
	economy: { money: () -> number, gift: (number) -> boolean },
}
export type Api = {
	notify: (Player?, string) -> (), -- an event for one player (nil = everyone)
	ordered: (Player, { string }) -> (), -- an order at the terminal (catalog ids): "Ordered" if it has all
}

local TICK = 0.25
local BREAKS = { BreakWiring = "Wiring", Blackout = "Power" }

local TutorialServer = {}

-- Where a step's target is on the map (a part or a model by its path from Ship).
function TutorialServer.targetPosition(base: Instance?, path: string?): Vector3?
	if base == nil or path == nil then
		return nil
	end
	return MinimapServer.positionOf(MinimapServer.resolve(base, path))
end

-- What BACK TO LOBBY did, for the end-of-day screen (TutorialEvent "LobbyResult"): the teleport
-- started (Leaving), there is none in Studio (Studio), or it could not start (Failed: try again).
function TutorialServer.lobbyResult(sent: boolean, studio: boolean): string
	if sent then
		return "Leaving"
	end
	return if studio then "Studio" else "Failed"
end

-- The money to give so the team has `wanted` (the order mission; never takes any away).
function TutorialServer.topUp(money: number, wanted: number): number
	return math.max(0, wanted - money)
end

-- What an order at the terminal does: "Ordered" (it has everything: the order step is done), "TopUp"
-- (a wrong order while on the order step: money again, or it may be too little for the right one),
-- nil (nothing). covers: Tutorial.orderCovers; onStep: the player is on the step with OrderMoney.
function TutorialServer.orderOutcome(covers: boolean, onStep: boolean): string?
	if covers then
		return "Ordered"
	end
	return if onStep then "TopUp" else nil
end

-- The box of trash: next to the west end of the conveyor (offset from the belt's middle).
function TutorialServer.wasteCFrame(props: Instance?, offset: Vector3): CFrame?
	local belt = props and props:FindFirstChild("ConveyorBelt_W_Top")
	if belt == nil or not belt:IsA("BasePart") then
		return nil
	end
	return CFrame.new(belt.Position + offset)
end

-- The floor arrows' path from `feet` to `target`: the target itself, then spots `around` it
-- (TutorialPath.endCandidates: the target may sit inside a desk or a wall), each dropped onto the floor
-- (floorAt; none found: the spot itself), and the first one `compute` finds a path to. nil: none.
function TutorialServer.findPath(
	compute: (Vector3, Vector3) -> { Vector3 }?,
	floorAt: (Vector3) -> Vector3?,
	feet: Vector3,
	target: Vector3,
	around: { number }
): { Vector3 }?
	for _, spot in TutorialPath.endCandidates(target, around) do
		local points = compute(feet, floorAt(spot) or spot)
		if points then
			return points
		end
	end
	return nil
end

-- PathfindingService as findPath's compute: the waypoints of a usable path (TutorialPath.isUsable),
-- nil for none or an error. cfg: Config.Tutorial (AgentRadius, AgentHeight; no jumping: a path that
-- drops off the reactor balcony would draw arrows through its floor). Yields.
function TutorialServer.pathCompute(cfg: any): (Vector3, Vector3) -> { Vector3 }?
	local path = PathfindingService:CreatePath({
		AgentRadius = cfg.AgentRadius,
		AgentHeight = cfg.AgentHeight,
		AgentCanJump = false,
	})
	return function(from: Vector3, to: Vector3): { Vector3 }?
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		if not ok or not TutorialPath.isUsable(path.Status) then
			return nil
		end
		local points = {}
		for _, waypoint in path:GetWaypoints() do
			table.insert(points, waypoint.Position)
		end
		return if #points >= 2 then points else nil
	end
end

-- findPath's floorAt: the floor up to Config.Tutorial.FloorSearch studs below a spot, through
-- `exclude` (the players' characters).
function TutorialServer.floorFinder(exclude: { Instance }): (Vector3) -> Vector3?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	return function(spot: Vector3): Vector3?
		local hit = workspace:Raycast(spot, Vector3.new(0, -Config.Tutorial.FloorSearch, 0), params)
		return hit and hit.Position
	end
end

function TutorialServer.start(deps: Deps): Api
	if not GameMode.tutorial() then
		return { notify = function() end, ordered = function() end }
	end
	local cfg = Config.Tutorial
	local steps = cfg.Steps :: { Tutorial.Step }
	local remote = ReplicatedStorage.Remotes.TutorialEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local dayState = ReplicatedStorage.DayState
	local facility = ReplicatedStorage.FacilityState
	local base = workspace:WaitForChild("Ship", 10)

	-- SawBlackout: the blackout this step made really happened (it starts a moment after breakNow)
	type Progress = { Index: number, SetUp: boolean, Done: boolean, SawBlackout: boolean }
	local progress: { [Player]: Progress } = {}

	local function spawnWaste()
		local rooms = base and base:FindFirstChild("Rooms")
		local garbage = rooms and rooms:FindFirstChild("Recycling")
		local cf = TutorialServer.wasteCFrame(garbage and garbage:FindFirstChild("Props"), cfg.WasteOffset)
		if cf == nil then
			warn("[Tutorial] no ConveyorBelt_W_Top: no box of trash")
			return
		end
		local box = ItemServer.makeContainer("WoodenContainer", cf)
		CollectionService:AddTag(box, cfg.WasteTag) -- the client outlines it (the step's "Tag:" look)
		deps.items.spawn(box :: any)
		local peel = ItemServer.makePeel(cf + Vector3.new(0, 2, 0))
		deps.items.spawn(peel)
		deps.items.putIn(box.PrimaryPart :: BasePart, peel)
	end

	local function setup(player: Player, name: string?)
		if name == nil then
			return
		end
		local system = BREAKS[name]
		if system then
			deps.wear.breakNow(system)
		elseif name == "HighPressure" then
			deps.reactor.addPressure(cfg.PressureBoost)
		elseif name == "Irradiate" then
			deps.radiation.setBody(player, cfg.Radiation)
		elseif name == "SpawnWaste" then
			spawnWaste()
		elseif name == "OpenBeds" then
			deps.day.openBeds()
		elseif name == "OrderMoney" then
			local gift = TutorialServer.topUp(deps.economy.money(), cfg.OrderMoney)
			if gift > 0 then
				deps.economy.gift(gift)
			end
		end
	end

	-- the result goes to the end-of-day screen too: a notice is hidden under it
	local function toLobby(player: Player)
		local sent = deps.crew.sendOne(player)
		if not sent then
			notice:FireClient(player, "Training complete! (Back to the lobby works only in the live game)")
		end
		remote:FireClient(player, "LobbyResult", TutorialServer.lobbyResult(sent, RunService:IsStudio()))
	end
	-- a teleport that started but failed on the way (a live server): the button works again
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		local p = progress[player]
		if p and p.Done then
			remote:FireClient(player, "LobbyResult", "Failed")
		end
	end)

	-- The training is over: saved as done. leave: back to the lobby right away (SKIP TRAINING); the
	-- normal end (the day ended by sleeping) keeps the player on the end-of-day screen until they
	-- press BACK TO LOBBY ("Lobby").
	local function finish(player: Player, leave: boolean)
		local p = progress[player]
		if p == nil then
			return
		end
		if not p.Done then
			p.Done = true
			player:SetAttribute("TutorialStep", nil)
			player:SetAttribute("TutorialTarget", nil)
			deps.saves.setTutorialDone(player)
		end
		if leave then
			toLobby(player)
		end
	end

	local function rootPosition(player: Player): Vector3?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	end

	local function seen(player: Player, target: Vector3?): Tutorial.Seen
		local held = deps.items.heldBy(player)
		local blackout = facility:GetAttribute("Blackout")
		return {
			DoneTasks = Tutorial.doneTasks(DayCycle.decodeTasks(dayState:GetAttribute("Tasks"))),
			HoldingRod = held ~= nil and held:GetAttribute("ItemKind") == "FuelRod",
			SuitOn = player:GetAttribute("RadiationSuit") ~= nil,
			Body = deps.radiation.body(player),
			Blackout = if type(blackout) == "boolean" then blackout else nil,
			NearTarget = Tutorial.isNear(rootPosition(player), target, cfg.ReachDistance),
		}
	end

	local function targetOf(step: Tutorial.Step?): Vector3?
		local path = Tutorial.targetPath(step, facility:GetAttributes(), Config.Minimap.Incidents)
		return TutorialServer.targetPosition(base, path)
	end

	-- one player's step: run its setup, skip it when already done, publish where to go
	local function update(player: Player)
		local p = progress[player]
		if p == nil or p.Done then
			return
		end
		local step = steps[p.Index]
		if step and not p.SetUp then
			p.SetUp = true
			p.SawBlackout = false
			setup(player, step.Setup)
		end
		local now = seen(player, targetOf(step))
		if now.Blackout == true then
			p.SawBlackout = true
		end
		local done = step ~= nil and Tutorial.isSatisfied(step, now)
		if done and step.Until == "BlackoutFixed" and not p.SawBlackout then
			done = false -- the lights are still on only because the blackout has not started yet
		end
		-- one step at a time: a later step's setup must run before it can count as done
		if done then
			p.Index += 1
			p.SetUp = false
			step = steps[p.Index]
			if step then
				p.SetUp = true
				p.SawBlackout = false
				setup(player, step.Setup)
			end
		end
		if Tutorial.isFinished(p.Index, steps) then
			finish(player, false)
			return
		end
		player:SetAttribute("TutorialStep", p.Index)
		player:SetAttribute("TutorialTarget", targetOf(step))
	end

	local function notify(player: Player?, event: string)
		local targets = if player then { player } else Players:GetPlayers()
		for _, who in targets do
			local p = progress[who]
			if p and not p.Done then
				local index = Tutorial.advance(p.Index, event, steps)
				if index ~= p.Index then
					p.Index = index
					p.SetUp = false
					update(who)
				end
			end
		end
	end

	local function join(player: Player)
		progress[player] = { Index = 1, SetUp = false, Done = false, SawBlackout = false }
		update(player)
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		progress[player] = nil
	end)

	-- the day ended (the player slept): the last step is done, the end-of-day screen stays up
	deps.day.dayEnded:Connect(function()
		notify(nil, "DayEnd")
		-- the training day is over whatever step anyone was on: BACK TO LOBBY must work for all
		for player in progress do
			finish(player, false)
		end
	end)

	RemoteGuard.connect(remote, function(player: Player, action: any, event: any)
		if action == "Next" then
			notify(player, "Next")
		elseif action == "Back" then
			local p = progress[player]
			if p and not p.Done then
				local index = Tutorial.back(p.Index, steps) -- only inside the HUD tour
				if index ~= p.Index then
					p.Index = index
					p.SetUp = false
					update(player)
				end
			end
		elseif action == "Skip" then
			finish(player, true)
		elseif action == "Lobby" then
			local p = progress[player]
			if p and p.Done then -- only after the training (the end-of-day screen's BACK TO LOBBY)
				toLobby(player)
			end
		elseif action == "DevEvent" and RunService:IsStudio() and type(event) == "string" then
			notify(player, event) -- testing in Studio only: pretend an event happened (never in a live game)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			for player in progress do
				update(player)
			end
		end
	end)

	-- the floor arrows: a path to each player's TutorialTarget, found again when the target changes, the
	-- player walked RepathDistance off its start, or the last try found none (at most every RepathSeconds)
	type PathState = { Start: Vector3?, Target: Vector3?, Found: boolean?, At: number, Sent: boolean }
	local paths: { [Player]: PathState } = {}
	Players.PlayerRemoving:Connect(function(player: Player)
		paths[player] = nil
	end)
	local compute = TutorialServer.pathCompute(cfg)
	local function sendPath(player: Player, state: PathState, points: { Vector3 })
		state.Sent = #points > 0
		remote:FireClient(player, "Path", points)
	end
	task.spawn(function()
		while true do
			task.wait(TICK)
			local characters = {}
			for _, player in Players:GetPlayers() do
				if player.Character then
					table.insert(characters, player.Character)
				end
			end
			local floorAt = TutorialServer.floorFinder(characters)
			for player in progress do
				local state = paths[player] or { At = -math.huge, Sent = false }
				paths[player] = state
				local target = player:GetAttribute("TutorialTarget")
				local root = rootPosition(player)
				if typeof(target) ~= "Vector3" or root == nil then
					if state.Sent or state.Target then
						state.Start, state.Target, state.Found = nil, nil, nil
						sendPath(player, state, {})
					end
					continue
				end
				local feet = floorAt(root) or (root - Vector3.new(0, 2.8, 0))
				local now = os.clock()
				local newTarget = state.Target == nil or (state.Target - target).Magnitude > 0.5
				if
					(newTarget or now - state.At >= cfg.RepathSeconds)
					and TutorialPath.needsNewPath(state.Start, state.Target, feet, target, cfg.RepathDistance, state.Found)
				then
					state.At = now
					local points = TutorialServer.findPath(compute, floorAt, feet, target, cfg.EndAround)
					-- the step may have changed or the player left while the path was found (it yields)
					if paths[player] ~= state or player:GetAttribute("TutorialTarget") ~= target then
						continue
					end
					state.Start, state.Target, state.Found = feet, target, points ~= nil
					if points then
						sendPath(player, state, points)
					elseif newTarget and state.Sent then
						sendPath(player, state, {}) -- the old step's arrows must go
					end
				end
			end
		end
	end)

	-- the order mission: done only by an order with a suit and a rod; a wrong one: money again, order again
	local function ordered(player: Player, ids: { string })
		local p = progress[player]
		local step = p and not p.Done and steps[p.Index] or nil
		local outcome = TutorialServer.orderOutcome(
			Tutorial.orderCovers(ids, Config.Shop.Catalog, cfg.OrderKinds),
			step ~= nil and step.Setup == "OrderMoney"
		)
		if outcome == "Ordered" then
			notify(player, "Ordered")
		elseif outcome == "TopUp" then
			setup(player, "OrderMoney")
		end
	end

	return { notify = notify, ordered = ordered }
end

return TutorialServer
