-- Room doors: every Model in workspace.Ship.Doors with a Kind attribute (Hinge / Shutter / Blast,
-- Config.Doors.Kinds) and a Leaf part. The leaf is an invisible collider built closed; the door's model
-- parts are welded to it, so they move with it.
--   Hinged doors: anyone opens or closes them with E on the handle (an attachment HandleSpot on the leaf,
--   so the prompt swings with the door); the server checks the player's reach.
--   Automatic doors (Shutter, Blast): the server opens them while a living player is within AutoRange of
--   the doorway and closes them AutoCloseSeconds after the last one left. They have no prompt.
-- A press while a leaf still moves is ignored. Model attributes: Kind, Label ("<Label> door"); the leaf
-- gets attribute Open.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Doors = require(ReplicatedStorage.Shared.Doors)
local Reach = require(ReplicatedStorage.Shared.Reach)

local DoorServer = {}

export type Door = {
	Model: Model,
	Leaf: BasePart,
	Kind: string,
	Label: string,
	Closed: CFrame?,
	Open: boolean,
	BusyUntil: number,
	LastNear: number, -- automatic doors: when a player was last near
	Prompt: ProximityPrompt?,
}

function DoorServer.findDoors(folder: Instance?): { Door }
	local found: { Door } = {}
	if folder == nil then
		return found
	end
	for _, m in folder:GetChildren() do
		local kind = m:GetAttribute("Kind")
		local leaf = m:FindFirstChild("Leaf")
		if m:IsA("Model") and type(kind) == "string" and Config.Doors.Kinds[kind] and leaf and leaf:IsA("BasePart") then
			local label = m:GetAttribute("Label")
			table.insert(found, {
				Model = m,
				Leaf = leaf,
				Kind = kind,
				Label = if type(label) == "string" then label else m.Name,
				Closed = nil,
				Open = false,
				BusyUntil = 0,
				LastNear = -math.huge,
				Prompt = nil,
			})
		end
	end
	return found
end

function DoorServer.makePrompt(parent: Instance, label: string, cfg: any): ProximityPrompt
	local existing = parent:FindFirstChild("DoorPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DoorPrompt"
	prompt.ObjectText = label .. " door"
	prompt.ActionText = Doors.promptText(false)
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false -- reachable from both sides
	prompt.Parent = parent
	return prompt
end

-- Moves the (anchored) leaf; the welded model parts follow. seconds <= 0: at once.
function DoorServer.placeLeaf(leaf: BasePart, target: CFrame, seconds: number)
	if seconds <= 0 then
		leaf.CFrame = target
		return
	end
	TweenService:Create(leaf, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = target }):Play()
end

-- Paths go through the leaf even when it is closed (the player opens it): the training's floor arrows
-- (TutorialServer) lead through a door, not around the station. Only the server's PathfindingService
-- reads PathfindingModifier, so the paths are found there. One modifier, reused.
function DoorServer.passThrough(leaf: BasePart)
	local mod = leaf:FindFirstChild("DoorPassThrough")
	if not (mod and mod:IsA("PathfindingModifier")) then
		mod = Instance.new("PathfindingModifier")
		mod.Name = "DoorPassThrough"
		mod.Parent = leaf
	end
	(mod :: PathfindingModifier).PassThrough = true
end

-- Remembers the built (closed) spot; a hinged door gets its prompt on the handle, an automatic one none.
function DoorServer.prepare(door: Door, cfg: any)
	door.Closed = door.Closed or door.Leaf.CFrame
	door.Open = false
	door.Leaf:SetAttribute("Open", false)
	DoorServer.passThrough(door.Leaf)
	if Doors.isAuto(door.Kind, cfg) then
		for _, d in door.Leaf:GetDescendants() do
			if d:IsA("ProximityPrompt") then
				d.Parent = nil
			end
		end
		door.Prompt = nil
		return
	end
	local spot = door.Leaf:FindFirstChild("HandleSpot")
	if not (spot and spot:IsA("Attachment")) then
		spot = Instance.new("Attachment")
		spot.Name = "HandleSpot"
		spot.Parent = door.Leaf
	end
	local handle = spot :: Attachment
	handle.Position = Doors.handleOffset(door.Leaf.Size)
	door.Prompt = DoorServer.makePrompt(handle, door.Label, cfg)
end

function DoorServer.setOpen(door: Door, open: boolean, cfg: any, instant: boolean?)
	local closed = door.Closed :: CFrame
	local seconds = if instant then 0 else Doors.moveSeconds(door.Kind, cfg)
	door.Open = open
	door.BusyUntil = os.clock() + seconds
	door.Leaf:SetAttribute("Open", open)
	if door.Prompt then
		door.Prompt.ActionText = Doors.promptText(open)
	end
	DoorServer.placeLeaf(door.Leaf, Doors.leafCFrame(closed, door.Leaf.Size, door.Kind, open, cfg), seconds)
end

-- One look at an automatic door: positions = the living players' roots; opens or closes it if needed.
function DoorServer.autoStep(door: Door, positions: { Vector3 }, now: number, cfg: any, instant: boolean?)
	local centre = (door.Closed :: CFrame).Position
	local near = Doors.anyoneNear(positions, centre, cfg.AutoRange)
	if near then
		door.LastNear = now
	end
	local want = Doors.autoOpen(door.Open, near, door.LastNear, now, cfg)
	if want ~= door.Open then
		DoorServer.setOpen(door, want, cfg, instant)
	end
end

local function playerPositions(): { Vector3 }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and Reach.isAlive(character) then
			local root = character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				table.insert(list, root.Position)
			end
		end
	end
	return list
end

function DoorServer.start()
	local cfg = Config.Doors
	local base = workspace:FindFirstChild("Ship")
	local doors = DoorServer.findDoors(base and base:FindFirstChild("Doors"))
	if #doors == 0 then
		warn("[Doors] no doors in Ship.Doors")
	end
	local auto: { Door } = {}
	for _, door in doors do
		DoorServer.prepare(door, cfg)
		if Doors.isAuto(door.Kind, cfg) then
			table.insert(auto, door)
			continue
		end
		if cfg.StartOpen then
			DoorServer.setOpen(door, true, cfg, true)
		end
		local prompt = door.Prompt :: ProximityPrompt
		prompt.Triggered:Connect(function(player: Player)
			if not Doors.canToggle(door.BusyUntil, os.clock()) then
				return
			end
			-- reach is measured to the handle, where the prompt is (it moves with the leaf)
			local handle = (prompt.Parent :: Attachment).WorldPosition
			if not Doors.inReach(Reach.getDistance(player.Character, handle), cfg.UseRange + 2) then
				return
			end
			DoorServer.setOpen(door, not door.Open, cfg)
		end)
	end
	if #auto > 0 then
		task.spawn(function()
			while true do
				local positions = playerPositions()
				local now = os.clock()
				for _, door in auto do
					DoorServer.autoStep(door, positions, now, cfg)
				end
				task.wait(cfg.AutoCheckSeconds)
			end
		end)
	end
	return { doors = doors }
end

return DoorServer
