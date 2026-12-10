--!strict
-- Client-side effects the server asks for (Remotes.EffectEvent):
--   "Trip" (seconds, slideSpeed): slipped (a puddle, a banana peel). The fall is animated
--   (Shared.TripFall, Config.Trip): the body tips backwards around its feet onto its back while the
--   feet slide forward, then glides on along the floor on its back, slowing down; never into a wall,
--   up a step or off the floor's edge. It lies at least `seconds`, then stays down until the
--   player tries to move (W/A/S/D, the thumbstick) or jump (Space), and gets up the same way back.
--   The character's physics belong to its client, so the client moves the body (PlatformStand,
--   the root's CFrame set every frame; the server sees it through physics replication). Lying, the
--   body fits through low gaps (the packaging machine's tunnel). A slip while already down is ignored.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local TripFall = require(ReplicatedStorage.Shared.TripFall)

local EffectController = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Get up now? Only after lying at least `minSeconds`, and only when the player moves or jumps.
function EffectController.shouldGetUp(lyingFor: any, minSeconds: number, moving: boolean, jumping: boolean): boolean
	if not isFinite(lyingFor) or lyingFor < minSeconds then
		return false
	end
	return moving or jumping
end

type Fall = {
	Humanoid: Humanoid,
	Root: BasePart,
	Phase: "Falling" | "Gliding" | "Lying" | "GettingUp",
	Since: number, -- when the trip started (the minimum lying time counts from it)
	PhaseStart: number,
	MinSeconds: number,
	Feet: Vector3, -- the floor point under the standing body
	Forward: Vector3,
	Slide: number, -- how far the feet slide while falling
	Glide: number, -- how far the lying body glides on after that
	RootHeight: number,
	Lift: number,
}

local function exclude(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	return params
end

-- How far a ray from `origin` along `direction` gets before something solid, nil if nothing.
local function freeAlong(origin: Vector3, direction: Vector3, params: RaycastParams): number?
	local hit = workspace:Raycast(origin, direction, params)
	return if hit then (hit.Position - origin).Magnitude else nil
end

local function stopAnimations(humanoid: Humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0.1)
		end
	end
end

-- Plans the fall of this character: where the feet are, how far they slide, how the body lies.
local function planFall(character: Model, humanoid: Humanoid, root: BasePart, seconds: number, slideSpeed: number): Fall
	local cfg = Config.Trip
	local params = exclude(character)
	local scale = character:GetScale()
	local forward = TripFall.flatForward(root.CFrame.LookVector)
	local down = workspace:Raycast(root.Position, Vector3.new(0, -(6 * scale + 2), 0), params)
	local floorY = if down then down.Position.Y else root.Position.Y - 3 * scale
	local rootHeight = math.max(root.Position.Y - floorY, 0.5)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
	local lift = if torso and torso:IsA("BasePart") then torso.Size.Z / 2 else 0.5 * scale
	local head = character:FindFirstChild("Head")
	local headLength = if head and head:IsA("BasePart") then head.Size.Y else scale
	local feet = Vector3.new(root.Position.X, floorY, root.Position.Z)
	-- free room at the lying body's height, in front of the feet and behind them
	local low = feet + Vector3.new(0, lift, 0)
	local reach = rootHeight + headLength
	local want = TripFall.slideFor(slideSpeed, cfg)
	local forwardFree = freeAlong(low, forward * (want + cfg.GlideDistance + cfg.WallPadding + reach), params)
	local backFree = freeAlong(low, -forward * (reach + cfg.WallPadding), params)
	local slide = TripFall.planSlide(want, forwardFree, backFree, reach, cfg.WallPadding)
	local glide = if slideSpeed > 0 then TripFall.planGlide(cfg.GlideDistance, slide, forwardFree, cfg.WallPadding) else 0
	if glide > 0 then
		-- the floor along the glide must stay level: no gliding up a step or off an edge
		local heights: { number? } = {}
		for i = 0, math.ceil(glide / cfg.FloorStep) do
			local above = feet + forward * (slide + i * cfg.FloorStep) + Vector3.new(0, rootHeight, 0)
			local hit = workspace:Raycast(above, Vector3.new(0, -(rootHeight + 3), 0), params)
			if hit == nil then
				break
			end
			table.insert(heights, hit.Position.Y)
		end
		glide = math.min(glide, TripFall.levelRun(heights, floorY, cfg))
	end
	local now = os.clock()
	return {
		Humanoid = humanoid,
		Root = root,
		Phase = "Falling",
		Since = now,
		PhaseStart = now,
		MinSeconds = math.clamp(seconds, 0, 10),
		Feet = feet,
		Forward = forward,
		Slide = slide,
		Glide = glide,
		RootHeight = rootHeight,
		Lift = lift,
	}
end

local function place(fall: Fall, cframe: CFrame)
	fall.Root.AssemblyLinearVelocity = Vector3.zero
	fall.Root.AssemblyAngularVelocity = Vector3.zero
	fall.Root.CFrame = cframe
end

function EffectController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EffectEvent") :: RemoteEvent
	local cfg = Config.Trip
	local fall: Fall? = nil

	local function finish()
		local state = fall
		fall = nil
		if state and state.Humanoid.Parent ~= nil then
			state.Humanoid.PlatformStand = false
			state.Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end

	remote.OnClientEvent:Connect(function(kind: any, seconds: any, slideSpeed: any)
		if kind ~= "Trip" or not isFinite(seconds) or not isFinite(slideSpeed) then
			return
		end
		if fall ~= nil then
			return -- already down
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character == nil or humanoid == nil or root == nil or not root:IsA("BasePart") or humanoid.Health <= 0 then
			return
		end
		humanoid.PlatformStand = true
		stopAnimations(humanoid)
		fall = planFall(character, humanoid, root, seconds, slideSpeed)
	end)

	RunService.Heartbeat:Connect(function()
		local state = fall
		if state == nil then
			return
		end
		local humanoid = state.Humanoid
		if humanoid.Parent == nil or state.Root.Parent == nil or humanoid.Health <= 0 then
			fall = nil
			return
		end
		humanoid.PlatformStand = true -- keep lying even if something stands it up
		local now = os.clock()
		local feetEnd = state.Feet + state.Forward * (state.Slide + state.Glide)
		if state.Phase == "Falling" then
			local alpha = (now - state.PhaseStart) / cfg.FallSeconds
			place(state, TripFall.rootCFrame(state.Feet, state.Forward, state.Slide, state.RootHeight, state.Lift, alpha))
			if alpha >= 1 then
				state.Phase = if state.Glide > 0 then "Gliding" else "Lying"
				state.PhaseStart = now
			end
		elseif state.Phase == "Gliding" then
			local t = now - state.PhaseStart
			local glided = TripFall.glideOffset(t, state.Glide, cfg)
			local feetNow = state.Feet + state.Forward * (state.Slide + glided)
			place(state, TripFall.getUpCFrame(feetNow, state.Forward, state.RootHeight, state.Lift, 0))
			if t >= cfg.GlideSeconds then
				state.Phase = "Lying"
				state.PhaseStart = now
			end
		elseif state.Phase == "Lying" then
			place(state, TripFall.getUpCFrame(feetEnd, state.Forward, state.RootHeight, state.Lift, 0))
			if EffectController.shouldGetUp(now - state.Since, state.MinSeconds, humanoid.MoveDirection.Magnitude > 0.1, humanoid.Jump) then
				state.Phase = "GettingUp"
				state.PhaseStart = now
			end
		else
			local beta = (now - state.PhaseStart) / cfg.GetUpSeconds
			place(state, TripFall.getUpCFrame(feetEnd, state.Forward, state.RootHeight, state.Lift, beta))
			if beta >= 1 then
				finish()
			end
		end
	end)

	player.CharacterAdded:Connect(function()
		fall = nil
	end)
end

return EffectController
