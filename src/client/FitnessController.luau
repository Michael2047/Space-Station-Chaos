--!strict
-- The fitness tasks on the client (server: FitnessServer, rules: Shared.Fitness).
--   Treadmill: on "RunStart" the character plays its run animation (it stands anchored on the belt),
--     the camera turns to look where the runner faces (into the room) and a time bar shows the seconds left; jumping sends "LeaveTreadmill"; "RunEnd" stops it all.
--   Punching bag: the left mouse button (or a tap) on the bag's Hitbox sends "Punch" (the server checks
--     the reach and the pace); every client swings the bag on "Swing" (only on this screen: the server
--     never moves it).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Fitness = require(ReplicatedStorage.Shared.Fitness)
local Palette = require(ReplicatedStorage.Shared.Palette)

local FitnessController = {}

local BAR_WIDTH, BAR_HEIGHT = 320, 30

-- The treadmill's time bar: bottom middle of the screen, above the inventory. Hidden at first.
function FitnessController.makeRunBar(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "TreadmillBar"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.Enabled = false

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -110)
	bar.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
	bar.BackgroundColor3 = Palette.Screen
	bar.Active = false
	bar.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = bar
	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.Outline
	stroke.Thickness = 3
	stroke.Parent = bar

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Palette.StatusGreen
	fill.Active = false
	fill.Parent = bar
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 8)
	fillCorner.Parent = fill

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextColor3 = Palette.PaperCream
	label.TextStrokeTransparency = 0.4
	label.Active = false
	label.ZIndex = 2
	label.Parent = bar
	return gui
end

-- share 0..1 and the text; share nil hides the bar.
function FitnessController.setRunBar(gui: ScreenGui, share: number?, text: string?)
	if share == nil then
		gui.Enabled = false
		return
	end
	local fill = gui:FindFirstChild("Fill", true) :: Frame
	local label = gui:FindFirstChild("Label", true) :: TextLabel
	fill.Size = UDim2.fromScale(math.clamp(share, 0, 1), 1)
	label.Text = "RUNNING · " .. (text or "") .. " · Space to stop"
	gui.Enabled = true
end

-- Did a click land on the bag?
function FitnessController.isBagHit(hit: Instance?, bag: Instance?): boolean
	return hit ~= nil and bag ~= nil and hit:IsDescendantOf(bag)
end

-- The camera at the run's start: the same spot, looking level along the runner's facing. A missing or
-- vertical facing keeps the camera as it is.
function FitnessController.runCamera(camera: CFrame, facing: Vector3?): CFrame
	if typeof(facing) ~= "Vector3" then
		return camera
	end
	local flat = Vector3.new(facing.X, 0, facing.Z)
	if flat.Magnitude < 1e-3 then
		return camera
	end
	return CFrame.lookAt(camera.Position, camera.Position + flat.Unit)
end

local function bagModel(): Model?
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local living = rooms and rooms:FindFirstChild("CrewQuarters")
	local props = living and living:FindFirstChild("Props")
	local bag = props and props:FindFirstChild("PunchingBag")
	return if bag and bag:IsA("Model") then bag else nil
end

function FitnessController.start()
	local cfg = Config.Fitness
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FitnessEvent") :: RemoteEvent
	local runBar = FitnessController.makeRunBar()
	runBar.Parent = player:WaitForChild("PlayerGui")

	-- treadmill ----------------------------------------------------------------------------------
	local runTrack: AnimationTrack? = nil
	local runStartedAt: number? = nil
	local runConn: RBXScriptConnection? = nil

	local function stopRun()
		runStartedAt = nil
		if runConn then
			runConn:Disconnect()
			runConn = nil
		end
		if runTrack then
			runTrack:Stop(0.2)
			runTrack = nil
		end
		FitnessController.setRunBar(runBar, nil, nil)
	end

	local function playRunAnimation()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		local animate = character and character:FindFirstChild("Animate")
		local run = animate and animate:FindFirstChild("run")
		local anim = run and run:FindFirstChildOfClass("Animation")
		if animator and anim then
			local track = animator:LoadAnimation(anim)
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Action
			track:Play(0.2)
			track:AdjustSpeed(cfg.Treadmill.RunAnimSpeed)
			runTrack = track
		end
	end

	-- punching bag: swing state ------------------------------------------------------------------
	local swingPush: Vector3? = nil
	local swingStart = 0
	local rest: { [BasePart]: CFrame } = {} -- the bag's parts hanging still
	local restModel: Model? = nil -- whose parts `rest` holds (streaming can bring in a fresh copy)

	local function setSwing(model: Model, tilt: Vector3)
		local hang = model:GetAttribute("HangPoint")
		if typeof(hang) ~= "Vector3" then
			return
		end
		for part, cf in rest do
			if part.Name ~= "Hitbox" then -- the hitbox stays put (the server's collider)
				part.CFrame = Fitness.swingCFrame(cf, hang, tilt)
			end
		end
	end

	RunService.RenderStepped:Connect(function()
		if swingPush then
			local model = bagModel()
			local t = os.clock() - swingStart
			if model then
				setSwing(model, Fitness.swingTilt(swingPush, t, cfg))
			end
			if t >= cfg.Bag.SwingSeconds then
				swingPush = nil
			end
		end
	end)

	remote.OnClientEvent:Connect(function(kind: string, a: any, b: any, c: any)
		if kind == "RunStart" and type(a) == "number" and type(b) == "number" then
			stopRun()
			runStartedAt = b
			playRunAnimation()
			local camera = workspace.CurrentCamera
			if camera and typeof(c) == "Vector3" then
				camera.CFrame = FitnessController.runCamera(camera.CFrame, c)
			end
			runConn = RunService.Heartbeat:Connect(function()
				local started = runStartedAt
				if started then
					local now = workspace:GetServerTimeNow()
					FitnessController.setRunBar(runBar, Fitness.runShare(started, now, cfg), Fitness.runLeftText(started, now, cfg))
				end
			end)
		elseif kind == "RunEnd" then
			stopRun()
		elseif kind == "Swing" and typeof(a) == "Vector3" then
			local model = bagModel()
			if model then
				if model ~= restModel then
					table.clear(rest)
					restModel = model
					for _, part in model:GetDescendants() do
						if part:IsA("BasePart") then
							rest[part] = part.CFrame
						end
					end
				end
				swingPush = a
				swingStart = os.clock()
			end
		end
	end)

	UserInputService.JumpRequest:Connect(function()
		if runStartedAt then
			remote:FireServer("LeaveTreadmill")
		end
	end)
	player.CharacterAdded:Connect(stopRun)

	-- punching bag: clicks -----------------------------------------------------------------------
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		local isClick = input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		if not isClick then
			return
		end
		local bag = bagModel()
		local camera = workspace.CurrentCamera
		if bag == nil or camera == nil then
			return
		end
		local ray = camera:ViewportPointToRay(input.Position.X, input.Position.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
		local result = workspace:Raycast(ray.Origin, ray.Direction * 20, params)
		if result and FitnessController.isBagHit(result.Instance, bag) then
			remote:FireServer("Punch") -- the server checks the reach and the pace
		end
	end)
end

return FitnessController
