--!strict
-- Client side of physical items. Hold the left mouse button (or a finger on a phone) on an item to
-- ask the server to grab it; while you hold it, it floats in front of you where the camera looks;
-- let go to drop it. G (or the on-screen button) takes off the hazmat suit.
-- The game is first person: the mouse is locked to the middle of the screen, a dot shows it.
-- The server decides who may hold what and drops items that get too far; this script only asks,
-- highlights the item under the mouse and moves the item the server gave it.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)

local RAY_LENGTH = 60
local HOVER_COLOR = Color3.fromRGB(255, 230, 120)

local CarryController = {}

function CarryController.start()
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CarryEvent") :: RemoteEvent
	local cfg = Config.Items
	local kinds = cfg.Kinds

	local highlight = Instance.new("Highlight")
	highlight.Name = "ItemHover"
	highlight.FillTransparency = 1
	highlight.OutlineColor = HOVER_COLOR
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Enabled = false
	highlight.Parent = player:WaitForChild("PlayerGui")

	-- crosshair: first person locks the mouse to the middle of the screen, the dot shows where
	local crosshairGui = Instance.new("ScreenGui")
	crosshairGui.Name = "Crosshair"
	crosshairGui.ResetOnSpawn = false
	crosshairGui.IgnoreGuiInset = true -- the true middle of the screen, where the locked mouse is
	crosshairGui.DisplayOrder = 20
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(cfg.CrosshairSize, cfg.CrosshairSize)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BackgroundTransparency = 0.15
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot
	local dotStroke = Instance.new("UIStroke")
	dotStroke.Color = Color3.new(0, 0, 0)
	dotStroke.Transparency = 0.5
	dotStroke.Parent = dot
	dot.Parent = crosshairGui
	crosshairGui.Parent = player:WaitForChild("PlayerGui")

	-- the name of the item you look at, floating above it
	local nameTag = Instance.new("BillboardGui")
	nameTag.Name = "ItemName"
	nameTag.Size = UDim2.fromOffset(320, 26)
	nameTag.StudsOffset = Vector3.new(0, 1.6, 0)
	nameTag.AlwaysOnTop = true
	nameTag.Enabled = false
	local nameText = Instance.new("TextLabel")
	nameText.Size = UDim2.fromScale(1, 1)
	nameText.BackgroundTransparency = 1
	nameText.TextColor3 = Color3.new(1, 1, 1)
	nameText.TextStrokeTransparency = 0.3
	nameText.Font = Enum.Font.GothamBold
	nameText.TextSize = 16
	nameText.Parent = nameTag
	nameTag.Parent = player:WaitForChild("PlayerGui")

	local wanted: BasePart? = nil -- the item we asked for (or hold)
	local pressing = false

	local function itemAt(screenPosition: Vector2): BasePart?
		local character = player.Character
		local ray = camera:ViewportPointToRay(screenPosition.X, screenPosition.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = if character then { character } else {}
		local hit = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
		local root = hit and Carry.findItemRoot(hit.Instance, kinds)
		if root == nil or root:GetAttribute("Holder") ~= nil then
			return nil
		end
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if rootPart and rootPart:IsA("BasePart") and (root.Position - rootPart.Position).Magnitude > cfg.GrabRange + 4 then
			return nil -- too far: no highlight (the server checks the exact reach)
		end
		return root
	end

	local function isMine(root: BasePart?): boolean
		return root ~= nil and root.Parent ~= nil and root:GetAttribute("Holder") == player.UserId
	end

	-- An item that opens (the delivery box) waits: a short click opens it, holding past
	-- Config.Items.TapSeconds grabs it (see the RenderStepped loop). Others are grabbed at once.
	local waitingTap: BasePart? = nil
	local pressedAt = 0

	local function press(screenPosition: Vector2)
		local root = itemAt(screenPosition)
		if root then
			pressing = true
			wanted = root
			if Carry.opensOnTap(root:GetAttribute("ItemKind"), kinds) then
				waitingTap = root
				pressedAt = os.clock()
			else
				remote:FireServer("Grab", root)
			end
		end
	end

	local function letGo()
		if not pressing then
			return
		end
		pressing = false
		local tapped = waitingTap
		waitingTap = nil
		wanted = nil
		if tapped and Carry.tapOrHold(os.clock() - pressedAt, cfg) == "Tap" then
			remote:FireServer("Open", tapped) -- a short click: open it
		else
			remote:FireServer("Release")
		end
	end

	-- held long enough on an item that opens: now it is a grab
	RunService.Heartbeat:Connect(function()
		local root = waitingTap
		if root and pressing and Carry.tapOrHold(os.clock() - pressedAt, cfg) == "Hold" then
			waitingTap = nil
			remote:FireServer("Grab", root)
		end
	end)

	-- An item the server put in our hands (taken out of a personal locker): the mouse button is
	-- not held, so it stays in the hands until the next click, which drops it.
	local givenHold = false
	local givenAt = 0
	remote.OnClientEvent:Connect(function(action: any, item: any)
		if action == "Given" and typeof(item) == "Instance" and item:IsA("BasePart") then
			wanted = item
			pressing = false
			waitingTap = nil
			givenHold = true
			givenAt = os.clock()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		local isClick = input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
		if isClick and givenHold then
			givenHold = false
			wanted = nil
			remote:FireServer("Release")
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			press(UserInputService:GetMouseLocation())
		elseif input.UserInputType == Enum.UserInputType.Touch then
			press(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			letGo()
		end
	end)
	UserInputService.WindowFocusReleased:Connect(letGo)
	player.CharacterAdded:Connect(function()
		pressing = false
		wanted = nil
		waitingTap = nil
		givenHold = false
	end)

	-- A stuck held item passes through obstacles. We own its physics while holding it, so this
	-- only changes our own simulation; it is undone as soon as we let go.
	-- Each part gets its own CanCollide back (a body's root part was never solid).
	local ghosted: BasePart? = nil
	local ghostSaved: { [BasePart]: boolean } = {}
	local function setGhost(root: BasePart, on: boolean)
		local model = root.Parent
		local parts: { Instance } = if model and model:IsA("Model") and model.PrimaryPart == root
			then model:GetDescendants()
			else { root }
		Carry.setGhost(parts, on, ghostSaved)
	end

	RunService.RenderStepped:Connect(function()
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local held = if isMine(wanted) then wanted else nil
		-- the server dropped the given item (too far, stored again...): hands are free again
		-- (a short grace while the Holder attribute replicates)
		if givenHold and held == nil and os.clock() - givenAt > 1 then
			givenHold = false
			wanted = nil
		end
		if ghosted and ghosted ~= held then
			if ghosted.Parent then
				setGhost(ghosted, false)
			end
			ghosted = nil
		end

		-- hover outline only when the hands are free
		local hover = if held == nil and not pressing then itemAt(UserInputService:GetMouseLocation()) else nil
		if hover then
			highlight.Adornee = Carry.highlightTarget(hover)
			highlight.Enabled = true
			nameTag.Adornee = hover
			nameText.Text = Carry.itemLabel(hover, Config)
				.. (if Carry.opensOnTap(hover:GetAttribute("ItemKind"), kinds) then "  (click: open, hold: carry)" else "")
			nameTag.Enabled = Carry.showsLabel(hover:GetAttribute("ItemKind"), kinds) -- a body: outline only
		else
			highlight.Enabled = false
			nameTag.Enabled = false
		end
		local size = Carry.crosshairSize(hover ~= nil, held ~= nil or pressing, cfg)
		dot.Size = UDim2.fromOffset(size, size)
		dot.BackgroundColor3 = if hover then HOVER_COLOR else Color3.new(1, 1, 1)
		-- no dot while looking through the CCTV cameras
		crosshairGui.Enabled = camera.CameraType ~= Enum.CameraType.Scriptable

		-- the server gave us the item's physics: float it in front of the camera's look,
		-- never behind a wall; if it got stuck on a corner, let it slip through until it catches up
		if held and head and head:IsA("BasePart") then
			local align = held:FindFirstChild("CarryAlign")
			local orient = held:FindFirstChild("CarryOrient")
			if align and align:IsA("AlignPosition") then
				local desired = Carry.holdTarget(head.Position, camera.CFrame.LookVector, cfg)
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				local model = held.Parent
				local itemInstance: Instance = if model and model:IsA("Model") and model.PrimaryPart == held then model else held
				params.FilterDescendantsInstances = if character then { character, itemInstance } else { itemInstance }
				local hit = workspace:Raycast(head.Position, desired - head.Position, params)
				local target = Carry.clampToHit(head.Position, desired, hit and hit.Position, cfg)
				-- a spraying extinguisher shakes a little in the hands
				local shake = if held:GetAttribute("Spraying") == true
					then Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 0.15
					else Vector3.zero
				align.Position = target + shake
				setGhost(held, Carry.shouldGhost((held.Position - target).Magnitude, cfg))
				ghosted = held
			end
			if orient and orient:IsA("AlignOrientation") then
				local look = camera.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 1e-3 then
					orient.CFrame = CFrame.lookAt(Vector3.zero, flat) -- turns with the player, stays level
					local kindCfg = kinds[held:GetAttribute("ItemKind")]
					if kindCfg and kindCfg.HoldUpright then
						-- standing up (its length points up), still facing forward: the extinguisher
						orient.CFrame = orient.CFrame * CFrame.Angles(0, 0, math.rad(90))
					end
				end
			end
		elseif pressing and wanted and wanted:GetAttribute("Holder") ~= nil and not isMine(wanted) then
			pressing = false -- someone else got it first
			wanted = nil
			waitingTap = nil
		end
	end)

	-- G / on-screen button: take the hazmat suit off (the server checks you wear one)
	ContextActionService:BindAction("TakeOffSuit", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and player:GetAttribute("RadiationSuit") ~= nil then
			remote:FireServer("TakeOffSuit")
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.KeyCode.G)
	ContextActionService:SetTitle("TakeOffSuit", "Suit off")
end

return CarryController
