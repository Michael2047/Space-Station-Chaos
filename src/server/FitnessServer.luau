--!strict
-- The fitness day tasks on the server (user, 2026-12-05; rules: Shared.Fitness, numbers: Config.Fitness).
--   Plants: every Decor_PottedPlant* part in the rooms' Props gets a "Water" prompt (hold E). The server
--     checks the reach, marks the plant watered for the day (its prompt turns off) and finishes
--     "Water the plants" when all of them are watered.
--   Treadmill: E on Decor_Treadmill puts one player on the belt (the root is anchored there, facing the
--     console); the client plays the run animation and shows the time bar. RunSeconds later the task
--     is done and the runner steps off. Jumping (client "LeaveTreadmill"), dying or leaving ends the
--     run early: no progress kept.
--   Punching bag: the client sends "Punch" when the left mouse button hits the bag's Hitbox; the server
--     checks the player, the reach and the pace, counts the team's hits of the day and tells every
--     client to swing the bag ("Swing", push direction). "Punch the punching bag" is done at Hits.
-- Everything starts over every morning. A task only counts on a day it was picked (DayServer ignores
-- the others), but the actions work every day.
-- Remotes.FitnessEvent: client -> server "Punch" | "LeaveTreadmill";
--   server -> client "RunStart" (endsAt, startedAt, facing) | "RunEnd" (to the runner), "Swing" (push) to all.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Fitness = require(ReplicatedStorage.Shared.Fitness)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SoundServer = require(script.Parent.SoundServer)

export type DayApi = {
	completeTask: (string, Player?) -> (),
	setProgress: (string, string?) -> (),
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
}

local FitnessServer = {}

-- The potted plants of the station: Decor_PottedPlant* parts in Rooms.<room>.Props, sorted by name.
-- The prop library (Decor.PropModels) has a PottedPlant model too: not a plant to water.
function FitnessServer.findPlants(base: Instance?): { BasePart }
	local plants = {}
	local rooms = base and base:FindFirstChild("Rooms")
	if rooms == nil then
		return plants
	end
	for _, room in rooms:GetChildren() do
		local props = room:FindFirstChild("Props")
		if props then
			for _, child in props:GetChildren() do
				if child:IsA("BasePart") and child.Name:match("^Decor_PottedPlant") then
					table.insert(plants, child)
				end
			end
		end
	end
	table.sort(plants, function(a, b)
		return a.Name < b.Name
	end)
	return plants
end

-- Where a runner's root goes: the middle of the belt, rootHeight above its top, facing the console
-- (the part's -Z), upright.
function FitnessServer.runCFrame(treadmill: CFrame, size: Vector3, rootHeight: number, cfg: any): CFrame
	local beltTop = -size.Y / 2 + size.Y * cfg.Treadmill.BeltHeight
	local pos = treadmill.Position
	local look = treadmill.LookVector
	local flat = Vector3.new(look.X, 0, look.Z).Unit
	local y = treadmill.Position.Y + beltTop + rootHeight
	return CFrame.lookAt(Vector3.new(pos.X, y, pos.Z), Vector3.new(pos.X, y, pos.Z) + flat)
end

-- Where a runner steps off: StepOff studs beside the treadmill's -X side (its back stands against the
-- wall, its sides are free), standing on the floor (a little above it), facing the same way.
function FitnessServer.stepOffCFrame(treadmill: CFrame, size: Vector3, rootHeight: number, cfg: any): CFrame
	local side = treadmill:PointToWorldSpace(Vector3.new(-(size.X / 2 + cfg.Treadmill.StepOff), 0, 0))
	local look = treadmill.LookVector
	local flat = Vector3.new(look.X, 0, look.Z).Unit
	local y = treadmill.Position.Y - size.Y / 2 + rootHeight + 0.2
	local pos = Vector3.new(side.X, y, side.Z)
	return CFrame.lookAt(pos, pos + flat)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function finite(v: any): boolean
	return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

-- How high a standing character's root is above the floor. R15: HipHeight + half the root. R6 has
-- HipHeight 0 and stands on its legs: half the root + a leg (bug 2026-12-06: the runner sank into the
-- belt and the camera fell into the floor). 3 studs when something is missing.
function FitnessServer.standHeight(rigType: string?, hipHeight: number?, rootSizeY: number?, legSizeY: number?): number
	if not finite(rootSizeY) then
		return 3
	end
	local half = (rootSizeY :: number) / 2
	if rigType == "R6" then
		return if finite(legSizeY) then half + (legSizeY :: number) else 3
	elseif rigType == "R15" and finite(hipHeight) and (hipHeight :: number) > 0 then
		return (hipHeight :: number) + half
	end
	return 3
end

-- The pivot that puts the root on `target`: a character's pivot is not its root (R6: near the head),
-- so the pivot keeps its offset from the root (bug 2026-12-06: PivotTo(root target) sank the runner).
function FitnessServer.pivotFor(target: CFrame, root: CFrame, pivot: CFrame): CFrame
	return target * root:ToObjectSpace(pivot)
end

-- Put a character's root on `target`.
local function placeRoot(character: Model, root: BasePart, target: CFrame)
	character:PivotTo(FitnessServer.pivotFor(target, root.CFrame, character:GetPivot()))
end

local function rootHeightOf(player: Player): number
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = rootOf(player)
	if humanoid == nil or root == nil or character == nil then
		return 3
	end
	local leg = character:FindFirstChild("Left Leg")
	return FitnessServer.standHeight(
		humanoid.RigType.Name,
		humanoid.HipHeight,
		root.Size.Y,
		if leg and leg:IsA("BasePart") then leg.Size.Y else nil
	)
end

function FitnessServer.start(day: DayApi)
	local cfg = Config.Fitness
	local remote = ReplicatedStorage.Remotes.FitnessEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local base = workspace:WaitForChild("Ship", 10)
	local living = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("CrewQuarters")
	local livingProps = living and living:FindFirstChild("Props")

	-- plants --------------------------------------------------------------------------------------
	local plantParts = FitnessServer.findPlants(base)
	if #plantParts == 0 then
		warn("[Fitness] no Decor_PottedPlant parts, the plants can't be watered")
	end
	local plants = Fitness.newPlants()
	local plantPrompts: { [BasePart]: ProximityPrompt } = {}

	local function showPlants()
		day.setProgress(cfg.Plants.TaskId, Fitness.progressText(Fitness.wateredCount(plants), #plantParts))
		for part, prompt in plantPrompts do
			prompt.Enabled = not Fitness.isWatered(plants, part:GetFullName())
		end
	end

	for _, part in plantParts do
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "WaterPrompt"
		prompt.ObjectText = "Plant"
		prompt.ActionText = "Water"
		prompt.HoldDuration = cfg.Plants.HoldSeconds
		prompt.MaxActivationDistance = cfg.Plants.UseRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = part
		plantPrompts[part] = prompt
		prompt.Triggered:Connect(function(player: Player)
			if not day.isRunning() or not Reach.isAlive(player.Character) then
				return
			end
			local result = Fitness.water(plants, part:GetFullName(), Reach.getDistance(player.Character, part.Position), cfg)
			if result ~= "Ok" then
				return
			end
			local done = Fitness.wateredCount(plants)
			notice:FireClient(player, string.format("Plant watered (%s)", Fitness.progressText(done, #plantParts)))
			showPlants()
			if Fitness.allWatered(plants, #plantParts) then
				day.completeTask(cfg.Plants.TaskId, player)
			end
		end)
	end

	-- treadmill -----------------------------------------------------------------------------------
	local treadmill = livingProps and livingProps:FindFirstChild("Decor_Treadmill")
	local runner: Player? = nil
	local runStarted: number? = nil

	-- stepOff = false: the day changed and DayServer already put everyone by the beds
	local function endRun(finished: boolean, stepOff: boolean?)
		local player = runner
		if player == nil then
			return
		end
		runner, runStarted = nil, nil
		local root = rootOf(player)
		if root and treadmill and treadmill:IsA("BasePart") then
			root.Anchored = false
			if stepOff ~= false and Reach.isAlive(player.Character) and player.Character then
				placeRoot(player.Character, root, FitnessServer.stepOffCFrame(treadmill.CFrame, treadmill.Size, rootHeightOf(player), cfg))
			end
		end
		if player.Parent == Players then
			remote:FireClient(player, "RunEnd", finished)
		end
	end

	if treadmill and treadmill:IsA("BasePart") then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RunPrompt"
		prompt.ObjectText = "Treadmill"
		prompt.ActionText = "Run"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = cfg.Treadmill.UseRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = treadmill
		prompt.Triggered:Connect(function(player: Player)
			if not day.isRunning() then
				return
			end
			local decision = Fitness.canRun(runner, player, Reach.getDistance(player.Character, treadmill.Position), Reach.isAlive(player.Character), cfg)
			if decision == "Busy" then
				notice:FireClient(player, "Someone is on the treadmill")
				return
			elseif decision ~= "Ok" then
				return
			end
			local root = rootOf(player)
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if root == nil or character == nil or humanoid == nil then
				return
			end
			if humanoid.SeatPart then
				return -- sitting somewhere: stand up first
			end
			runner = player
			runStarted = workspace:GetServerTimeNow()
			placeRoot(character, root, FitnessServer.runCFrame(treadmill.CFrame, treadmill.Size, rootHeightOf(player), cfg))
			root.Anchored = true
			remote:FireClient(player, "RunStart", runStarted + cfg.Treadmill.RunSeconds, runStarted, treadmill.CFrame.LookVector)
		end)
	else
		warn("[Fitness] no Decor_Treadmill in CrewQuarters.Props, the treadmill is off")
	end

	-- punching bag --------------------------------------------------------------------------------
	local bagModel = livingProps and livingProps:FindFirstChild("PunchingBag")
	local hitbox = bagModel and bagModel:FindFirstChild("Hitbox")
	local bag = Fitness.newBag()
	local huss = Fitness.newHuss() -- "Huss huss huss" on a combo or the task done
	local lastHit: { [Player]: number } = {}
	if not (hitbox and hitbox:IsA("BasePart")) then
		warn("[Fitness] no PunchingBag model with a Hitbox in CrewQuarters.Props, the bag is off")
	end

	local function showBag()
		day.setProgress(cfg.Bag.TaskId, Fitness.progressText(bag.Hits, cfg.Bag.Hits))
	end

	local function onPunch(player: Player)
		if not (hitbox and hitbox:IsA("BasePart")) or not day.isRunning() or player == runner then
			return
		end
		local now = os.clock()
		local decision = Fitness.canPunch(lastHit[player], now, Reach.getDistance(player.Character, hitbox.Position), Reach.isAlive(player.Character), cfg)
		if decision ~= "Ok" then
			return
		end
		lastHit[player] = now
		local reached = Fitness.punch(bag, cfg)
		showBag()
		SoundServer.play(hitbox, "BagHit")
		if Fitness.huss(huss, player, now, reached, cfg) then
			SoundServer.play(hitbox, "BagHuss")
		end
		local root = rootOf(player)
		local push = if root then hitbox.Position - root.Position else Vector3.new(0, 0, 1)
		remote:FireAllClients("Swing", Vector3.new(push.X, 0, push.Z))
		if reached then
			day.completeTask(cfg.Bag.TaskId, player)
		end
	end

	RemoteGuard.connect(remote, function(player: Player, action: any)
		if action == "Punch" then
			onPunch(player)
		elseif action == "LeaveTreadmill" and player == runner then
			endRun(false)
		end
	end)

	-- the run's clock, and runners who died or left
	task.spawn(function()
		while true do
			task.wait(0.2)
			local player = runner
			if player then
				if player.Parent ~= Players or not Reach.isAlive(player.Character) or not day.isRunning() then
					endRun(false)
				elseif Fitness.runDone(runStarted, workspace:GetServerTimeNow(), cfg) then
					endRun(true)
					day.completeTask(cfg.Treadmill.TaskId, player)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastHit[player] = nil
		Fitness.forgetHuss(huss, player)
		if player == runner then
			runner, runStarted = nil, nil
		end
	end)

	-- a new day (also a new round): every plant thirsty again, the bag's count from 0, no runner
	day.dayStarted:Connect(function()
		if runner then
			endRun(false, false)
		end
		plants = Fitness.newPlants()
		bag = Fitness.newBag()
		table.clear(lastHit)
		showPlants()
		showBag()
	end)
	showPlants()
	showBag()
end

return FitnessServer
