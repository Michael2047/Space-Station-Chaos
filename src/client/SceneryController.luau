--!strict
-- Shows the scenery around the station (meadow, mountains, river; ReplicatedStorage.Scenery) only to
-- this player and only while they are outside or right by an exit (Shared.Scenery, Config.Scenery).
-- The template arrives with ReplicatedStorage when the player joins, so showing it is just parenting
-- a ready copy: no loading, no server work, nothing drawn for players who stay inside. While shown,
-- the river ripples (parts in the Ripples folder) slide along their segments.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Scenery = require(ReplicatedStorage.Shared.Scenery)

local SceneryController = {}

export type Ripple = { Part: BasePart, Start: Vector3, Dir: Vector3, Length: number, Phase: number }

-- Put the scenery into (visible) or out of the world. copy: the copy made earlier (nil = none yet).
-- Returns the copy to keep; the template itself is never parented.
function SceneryController.setVisible(copy: Instance?, template: Instance?, visible: boolean, world: Instance): Instance?
	if visible then
		if copy == nil then
			if template == nil then
				return nil
			end
			copy = template:Clone()
		end
		(copy :: Instance).Parent = world
		return copy
	end
	if copy ~= nil then
		copy.Parent = nil
	end
	return copy
end

-- The ripples in a folder: each part carries SegStart/SegEnd (Vector3) and Phase (number) attributes.
function SceneryController.collectRipples(folder: Instance?): { Ripple }
	local list: { Ripple } = {}
	if folder == nil then
		return list
	end
	for _, part in folder:GetChildren() do
		if part:IsA("BasePart") then
			local a = part:GetAttribute("SegStart")
			local b = part:GetAttribute("SegEnd")
			if typeof(a) == "Vector3" and typeof(b) == "Vector3" and (b - a).Magnitude > 0 then
				local phase = part:GetAttribute("Phase")
				table.insert(list, {
					Part = part,
					Start = a,
					Dir = (b - a).Unit,
					Length = (b - a).Magnitude,
					Phase = if type(phase) == "number" then phase else 0,
				})
			end
		end
	end
	return list
end

function SceneryController.start()
	local player = Players.LocalPlayer
	local template = ReplicatedStorage:WaitForChild("Scenery", 30)
	if template == nil then
		warn("SceneryController: ReplicatedStorage.Scenery is missing, no scenery outside")
		return
	end
	local cfg = Config.Scenery
	local copy: Instance? = nil
	local ripples: { Ripple } = {}
	local rippleConn: RBXScriptConnection? = nil
	local lastInsideAt: number? = nil
	local shown = false

	local function moveRipples()
		local now = os.clock()
		for _, r in ripples do
			local d = Scenery.rippleDistance(r.Phase, now, r.Length, cfg.RippleSpeed)
			r.Part.CFrame = r.Part.CFrame.Rotation + (r.Start + r.Dir * d)
		end
	end

	while true do
		task.wait(cfg.PollInterval)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local camera = workspace.CurrentCamera
		local points: { Vector3? } = {
			if root and root:IsA("BasePart") then root.Position else nil,
			if camera then camera.CFrame.Position else nil,
		}
		local now = os.clock()
		local inside = Scenery.anyInZone(points, cfg.Zones)
		if inside then
			lastInsideAt = now
		end
		local visible = Scenery.shouldShow(inside, now, lastInsideAt, cfg.HideDelay)
		if visible ~= shown then
			shown = visible
			local hadCopy = copy ~= nil
			copy = SceneryController.setVisible(copy, template, visible, workspace)
			if copy and not hadCopy then
				ripples = SceneryController.collectRipples(copy:FindFirstChild("Ripples"))
			end
			if visible and rippleConn == nil and #ripples > 0 then
				rippleConn = RunService.RenderStepped:Connect(moveRipples)
			elseif not visible and rippleConn then
				rippleConn:Disconnect()
				rippleConn = nil
			end
		end
	end
end

return SceneryController
