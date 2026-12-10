--!strict
-- Client side of sprinting: hold Shift (or L3 on gamepad, or the on-screen button on mobile).
-- Speed is applied locally right away so it feels responsive, and the server applies it for real.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local Consumables = require(ReplicatedStorage.Shared.Consumables)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local Sprint = require(ReplicatedStorage.Shared.Sprint)

local ACTION = "Sprint"

local SprintController = {}

local sprinting = false -- Sprint (Shift / L3 / the on-screen button) is held

-- Whether Sprint is held now; the phone's Sprint button lights up then (TouchButtonsController).
function SprintController.isSprinting(): boolean
	return sprinting
end

function SprintController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SprintRequest") :: RemoteEvent

	local function setSprinting(on: boolean)
		if on == sprinting then
			return
		end
		sprinting = on
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		-- Tired, carrying something heavy or exhausted: the server keeps the slow speed anyway, predict it here too
		local tired = Sprint.isTired(player:GetAttribute("TiredUntil"), workspace:GetServerTimeNow())
		local heavy = player:GetAttribute("CarryingHeavy") == true
		local limit = Carry.speedLimit(
			if tired then Config.Tired.WalkSpeed else nil,
			if heavy then Config.Items.HeavyWalkSpeed else nil
		)
		limit = Carry.speedLimit(limit, Exhaustion.speedLimit(player:GetAttribute("Exhausted") == true, Config.Movement))
		local boosts = {}
		for _, kind in Consumables.boostKinds(Config.Consumables.Items) do
			boosts[kind] = player:GetAttribute(Consumables.boostAttribute(kind))
		end
		local multiplier = Consumables.boostMultiplier(boosts, workspace:GetServerTimeNow(), Config.Consumables.Items)
		Sprint.handleRequest(humanoid, on, Config.Movement, limit, multiplier)
		remote:FireServer(on)
	end

	local function onAction(_: string, state: Enum.UserInputState, _: InputObject): Enum.ContextActionResult
		if state == Enum.UserInputState.Begin then
			setSprinting(true)
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			setSprinting(false)
		end
		return Enum.ContextActionResult.Pass
	end

	-- true = also create a touch button on mobile
	ContextActionService:BindAction(ACTION, onAction, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonL3)
	ContextActionService:SetTitle(ACTION, "Sprint")

	-- Shift released while the window is not focused never sends End: stop sprinting then
	UserInputService.WindowFocusReleased:Connect(function()
		setSprinting(false)
	end)

	-- a new character always starts walking (the server spawns it at walk speed)
	player.CharacterAdded:Connect(function()
		sprinting = false
	end)
end

return SprintController
