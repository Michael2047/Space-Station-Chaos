--!strict
-- Keeps the first-person camera out of ceilings and walls (Shared.CameraGuard, Config.CameraGuard).
-- Right after Roblox's camera moves each frame, a ray goes from the root of the body the camera
-- follows (our own, or the teammate we watch while dead: CameraGuard.focus) to the camera;
-- if something solid is in between (the roof after jumping off a tall shelf), the camera is pulled
-- back in front of it, so the player never sees through the roof to the sky.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CameraGuard = require(ReplicatedStorage.Shared.CameraGuard)
local Config = require(ReplicatedStorage.Shared.Config)

local CameraGuardController = {}

function CameraGuardController.start()
	local player = Players.LocalPlayer
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true

	RunService:BindToRenderStep("CameraGuard", Enum.RenderPriority.Camera.Value + 1, function()
		local camera = workspace.CurrentCamera
		if camera == nil or camera.CameraType ~= Enum.CameraType.Custom then
			return -- a scripted view (darts, CCTV) places the camera itself
		end
		-- from the body the camera follows: a watched teammate while dead, not our own body
		local root, ignore = CameraGuard.focus(camera.CameraSubject, player.Character)
		if root == nil then
			return
		end
		local eye = camera.CFrame.Position
		local from = root.Position
		local offset = eye - from
		if offset.Magnitude < 1e-3 then
			return
		end
		params.FilterDescendantsInstances = ignore
		local margin = Config.CameraGuard.Margin
		local hit = workspace:Raycast(from, offset + offset.Unit * margin, params)
		if hit == nil then
			return
		end
		local safe = CameraGuard.clampEye(from, eye, (hit.Position - from).Magnitude, margin)
		camera.CFrame = camera.CFrame.Rotation + safe
	end)
end

return CameraGuardController
