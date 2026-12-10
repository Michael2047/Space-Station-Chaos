--!strict
-- The inventory on the client: Config.Inventory.Slots slots at the bottom centre of the screen,
-- drawn from the player attributes the server publishes (InventoryServer). The client only asks:
--   1-6 (or clicking a slot) selects a slot, the same one again puts the item away;
--   Q drops the selected item; F eats / uses selected food or medicine;
--   the right mouse button uses the selected tool: the extinguisher sprays while it is held
--   (Remotes.CarryEvent "Spray" / "Aim", ExtinguisherServer), the mop wipes the puddle you aim at
--   while it is held for Config.Puddles.MopSeconds (InventoryEvent "MopStart" / "MopFinish" /
--   "MopCancel", PuddleServer). A line over the slots names the selected item and its keys.
-- First person hides your own hand, so a copy of the selected item is drawn low on the right in
-- front of the camera (only on your screen; others see the one in your hand). The mop shows its
-- cloth in front, sweeping side to side while you mop.
-- E picks items up through their ProximityPrompt (InventoryServer), nothing to do here.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(ReplicatedStorage.Shared.Hud)
local Inventory = require(ReplicatedStorage.Shared.Inventory)

local GameWindow = require(script.Parent.GameWindow)

local SLOT_SIZE = 64
local SLOT_GAP = 6
local BOTTOM_GAP = 12
local THIN, THICK = 1, 3
local IDLE_COLOR = Color3.fromRGB(200, 200, 200)
local SELECTED_COLOR = Color3.fromRGB(255, 230, 120)
local AIM_SECONDS = 0.1 -- how often the spray's aim is sent while spraying
local RAY_LENGTH = 60

export type Slot = { Button: TextButton, Number: TextLabel, Label: TextLabel, Stroke: UIStroke }
export type Ui = { Gui: ScreenGui, Bar: Frame, Slots: { Slot }, Hint: TextLabel, MopBar: Frame, MopFill: Frame }

local InventoryController = {}

-- Whether the slots show: not while a game window is open (user, 2026-12-08: on a phone they
-- covered the window's buttons).
function InventoryController.barShown(windowOpen: boolean): boolean
	return not windowOpen
end

-- The slots bar (bottom centre), the hint line over it and the mop's progress bar.
-- slotSize: pixels per slot (default 64; phones: Config.Inventory.TouchSlotSize).
function InventoryController.makeGui(count: number, slotSize: number?): Ui
	local size = slotSize or SLOT_SIZE
	local gui = Instance.new("ScreenGui")
	gui.Name = "Inventory"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 15

	local bar = Instance.new("Frame")
	bar.Name = "Slots"
	bar:SetAttribute("TourArea", "Inventory") -- the training's HUD tour lights it up (TutorialController)
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -BOTTOM_GAP)
	bar.Size = UDim2.fromOffset(count * size + (count - 1) * SLOT_GAP, size)
	bar.BackgroundTransparency = 1
	bar.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, SLOT_GAP)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = bar

	local slots = {}
	for i = 1, count do
		local button = Instance.new("TextButton")
		button.Name = "Slot" .. i
		button.LayoutOrder = i
		button.Size = UDim2.fromOffset(size, size)
		button.BackgroundColor3 = Color3.new(0, 0, 0)
		button.BackgroundTransparency = 0.45
		button.AutoButtonColor = false
		button.Text = ""
		button.Parent = bar
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = button
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = IDLE_COLOR
		stroke.Thickness = THIN
		stroke.Transparency = 0.3
		stroke.Parent = button
		local number = Instance.new("TextLabel")
		number.Name = "Number"
		number.Position = UDim2.fromOffset(4, 2)
		number.Size = UDim2.fromOffset(14, 14)
		number.BackgroundTransparency = 1
		number.TextColor3 = IDLE_COLOR
		number.Font = Enum.Font.GothamBold
		number.TextSize = 12
		number.TextXAlignment = Enum.TextXAlignment.Left
		number.Text = tostring(i)
		number.Parent = button
		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.new(0.5, 0, 0.5, 5)
		label.Size = UDim2.new(1, -6, 1, -18)
		label.BackgroundTransparency = 1
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.GothamMedium
		label.TextScaled = true
		label.TextWrapped = true
		label.Text = ""
		label.Parent = button
		local sizeLimit = Instance.new("UITextSizeConstraint")
		sizeLimit.MaxTextSize = 13
		sizeLimit.Parent = label
		table.insert(slots, { Button = button, Number = number, Label = label, Stroke = stroke })
	end

	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.new(0.5, 0, 1, -(BOTTOM_GAP + size + 6))
	hint.Size = UDim2.fromOffset(520, 22)
	hint.BackgroundTransparency = 1
	hint.TextColor3 = Color3.new(1, 1, 1)
	hint.TextStrokeTransparency = 0.4
	hint.Font = Enum.Font.GothamBold
	hint.TextSize = 15
	hint.Text = ""
	hint.Parent = gui

	local mopBar = Instance.new("Frame")
	mopBar.Name = "MopProgress"
	mopBar.AnchorPoint = Vector2.new(0.5, 0.5)
	mopBar.Position = UDim2.new(0.5, 0, 0.5, 40)
	mopBar.Size = UDim2.fromOffset(160, 10)
	mopBar.BackgroundColor3 = Color3.new(0, 0, 0)
	mopBar.BackgroundTransparency = 0.4
	mopBar.Visible = false
	mopBar.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(90, 170, 255)
	fill.BorderSizePixel = 0
	fill.Parent = mopBar

	return { Gui = gui, Bar = bar, Slots = slots, Hint = hint, MopBar = mopBar, MopFill = fill }
end

-- First person hides your own body, the item in your hand too, so the client shows its own copy
-- of the selected item low on the right, in front of the camera (other players see the one in
-- the hand). VIEW_MAX_SIZE: a long item (the mop) is shrunk to fit the screen.
InventoryController.VIEW_MAX_SIZE = 1.8

-- A local copy of the hand copy (character.HeldItem): anchored, untouchable, no shadow, no hand weld.
function InventoryController.makeViewModel(held: Model): Model
	local view = held:Clone()
	view.Name = "ViewItem"
	for _, d in view:GetDescendants() do
		if d:IsA("JointInstance") and d.Name == "HandWeld" then
			d.Parent = nil
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	local _, size = view:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > InventoryController.VIEW_MAX_SIZE then
		view:ScaleTo(view:GetScale() * InventoryController.VIEW_MAX_SIZE / longest)
	end
	-- a mop is placed by its cloth (viewOffset of a MopView kind)
	local root = view.PrimaryPart
	local cloth = view:FindFirstChild("MopHead")
	if root and cloth and cloth:IsA("BasePart") then
		root.PivotOffset = CFrame.new(root.CFrame:PointToObjectSpace(cloth.Position))
	end
	return view
end

-- The mop in first person (camera space): its cloth low in front, a little right of the middle, and
-- the stick rising from it toward the hand, out of the bottom-right corner.
local MOP_CLOTH = Vector3.new(0.4, -0.9, -2.3)
local MOP_HAND = Vector3.new(1.5, -1.3, -0.6)

-- Where the copy sits, from the camera: low on the right, in front. Long tools (HoldUpright)
-- stand upright like in the hand, tilted a little toward the middle. The mop (MopView) shows its
-- cloth; mopFor: seconds since mopping started (nil = not mopping), the cloth sweeps side to side
-- (puddles: Config.Puddles, MopSwingsPerSecond / MopSwingWidth).
function InventoryController.viewOffset(kind: any, kinds: { [string]: any }, mopFor: number?, puddles: any?): CFrame
	local kindCfg = type(kind) == "string" and kinds[kind]
	if kindCfg and kindCfg.MopView then
		local cfg = puddles or Config.Puddles
		local swing = if mopFor then cfg.MopSwingWidth * math.sin(2 * math.pi * cfg.MopSwingsPerSecond * mopFor) else 0
		local cloth = MOP_CLOTH + Vector3.new(swing, 0, 0)
		local along = (MOP_HAND - cloth).Unit -- the stick, from the cloth to the hand
		local up = (Vector3.yAxis - along * along.Y).Unit
		return CFrame.fromMatrix(cloth, along, up, along:Cross(up))
	end
	local base = CFrame.new(1.1, -0.9, -2.4)
	if kindCfg and kindCfg.HoldUpright then
		return base * CFrame.Angles(0, 0, math.pi / 2 + math.rad(15))
	end
	return base * CFrame.Angles(math.rad(-10), math.rad(-25), 0)
end

-- The extinguisher spray of the local copy follows the hand copy's Spraying attribute (set by
-- ExtinguisherServer). On our own screen the hand's spray is switched off (locally only), so the
-- powder comes from the copy in front of the camera alone. Call it every frame.
function InventoryController.syncSpray(held: Model, view: Model)
	local on = held:GetAttribute("Spraying") == true
	local target = view:FindFirstChild("Spray", true)
	if target and target:IsA("ParticleEmitter") then
		target.Enabled = on
	end
	local source = held:FindFirstChild("Spray", true)
	if source and source:IsA("ParticleEmitter") then
		source.Enabled = false
	end
end

-- Draws the slots: each label (nil = empty) and a thick yellow frame round the selected one.
function InventoryController.drawSlots(ui: Ui, labels: { [number]: string? }, selected: number?)
	for i, slot in ui.Slots do
		slot.Label.Text = labels[i] or ""
		local isSelected = selected == i
		slot.Stroke.Thickness = if isSelected then THICK else THIN
		slot.Stroke.Color = if isSelected then SELECTED_COLOR else IDLE_COLOR
		slot.Number.TextColor3 = if isSelected then SELECTED_COLOR else IDLE_COLOR
		slot.Button.BackgroundTransparency = if isSelected then 0.25 else 0.45
	end
end

-- The slots as the server published them on `source` (the player): labels, kinds, selected slot.
function InventoryController.readSlots(source: Instance, count: number): ({ [number]: string? }, { [number]: string? }, number?)
	local labels, kinds = {}, {}
	for i = 1, count do
		local label = source:GetAttribute(Inventory.slotAttribute(i))
		local kind = source:GetAttribute(Inventory.kindAttribute(i))
		labels[i] = if type(label) == "string" then label else nil
		kinds[i] = if type(kind) == "string" then kind else nil
	end
	local selected = source:GetAttribute(Inventory.SELECTED_ATTRIBUTE)
	return labels, kinds, if type(selected) == "number" then selected else nil
end

function InventoryController.start()
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild("InventoryEvent") :: RemoteEvent
	local carryRemote = remotes:WaitForChild("CarryEvent") :: RemoteEvent
	local cfg = Config.Inventory

	-- our own slots replace Roblox's tool bar (it would also take the number keys)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)

	local phone = Hud.isPhone(UserInputService.TouchEnabled, UserInputService.KeyboardEnabled)
	local ui = InventoryController.makeGui(cfg.Slots, if phone then cfg.TouchSlotSize else nil)
	local playerGui = player:WaitForChild("PlayerGui")
	ui.Gui.Parent = playerGui
	RunService.Heartbeat:Connect(function()
		ui.Gui.Enabled = InventoryController.barShown(GameWindow.anyOpen(playerGui))
	end)

	local kinds: { [number]: string? } = {}
	local selected: number? = nil

	local function selectedKind(): string?
		return if selected then kinds[selected] else nil
	end

	local function redraw()
		local labels
		labels, kinds, selected = InventoryController.readSlots(player, cfg.Slots)
		InventoryController.drawSlots(ui, labels, selected)
		local kind = selectedKind()
		ui.Hint.Text = Inventory.hintText(kind, if selected then labels[selected] else nil, Config.Consumables)
	end
	player.AttributeChanged:Connect(function(name: string)
		if string.sub(name, 1, 3) == "Inv" then
			redraw()
		end
	end)
	redraw()

	for i, slot in ui.Slots do
		slot.Button.Activated:Connect(function()
			remote:FireServer("Select", i)
		end)
	end

	local function alive(): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end

	-- 1-6: select a slot
	local slotKeys = {}
	for key in Inventory.SLOT_KEYS do
		table.insert(slotKeys, key)
	end
	ContextActionService:BindAction("InventorySelect", function(_, state: Enum.UserInputState, input: InputObject)
		if state == Enum.UserInputState.Begin then
			local slot = Inventory.slotForKey(input.KeyCode)
			if slot then
				remote:FireServer("Select", slot)
			end
		end
		return Enum.ContextActionResult.Pass
	end, false, table.unpack(slotKeys))

	-- Q: drop the selected item
	ContextActionService:BindAction("InventoryDrop", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and selectedKind() ~= nil then
			remote:FireServer("Drop")
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.KeyCode.Q)
	ContextActionService:SetTitle("InventoryDrop", "Drop")

	-- F: eat / use the selected food or medicine
	ContextActionService:BindAction("InventoryEat", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and Inventory.useOf(selectedKind(), Config.Consumables) == "Consume" then
			remote:FireServer("Use")
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.KeyCode.F)
	ContextActionService:SetTitle("InventoryEat", "Eat")

	-- right mouse button: the selected tool ---------------------------------------------------
	local spraying = false
	local lastAim = 0
	local function setSpraying(on: boolean)
		if on ~= spraying then
			spraying = on
			carryRemote:FireServer("Spray", on, camera.CFrame.LookVector)
		end
	end

	local mopTarget: BasePart? = nil
	local mopStarted = 0

	local function puddleAimedAt(): BasePart?
		local character = player.Character
		local mouse = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = if character then { character } else {}
		local hit = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
		local part = hit and hit.Instance
		if part == nil or type(part:GetAttribute("PuddleId")) ~= "string" then
			return nil
		end
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and (root.Position - part.Position).Magnitude > Config.Puddles.MopRange + 1 then
			return nil -- too far (the server checks the exact reach)
		end
		return part
	end

	local function stopMopping(finished: boolean)
		local target = mopTarget
		if target == nil then
			return
		end
		mopTarget = nil
		ui.MopBar.Visible = false
		remote:FireServer(if finished then "MopFinish" else "MopCancel", target)
	end

	ContextActionService:BindAction("InventoryTool", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			local use = Inventory.useOf(selectedKind(), Config.Consumables)
			if use == "Spray" then
				setSpraying(true)
			elseif use == "Mop" then
				local puddle = puddleAimedAt()
				if puddle then
					mopTarget = puddle
					mopStarted = os.clock()
					ui.MopFill.Size = UDim2.fromScale(0, 1)
					ui.MopBar.Visible = true
					remote:FireServer("MopStart", puddle)
				end
			end
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			setSpraying(false)
			stopMopping(false)
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.UserInputType.MouseButton2)
	ContextActionService:SetTitle("InventoryTool", "Use")

	-- the selected item in first person: our own copy of character.HeldItem in front of the camera
	local viewSource: Model? = nil
	local viewItem: Model? = nil
	local function clearView()
		if viewItem then
			viewItem:Destroy()
		end
		viewItem, viewSource = nil, nil
	end
	RunService:BindToRenderStep("InventoryView", Enum.RenderPriority.Camera.Value + 1, function()
		local character = player.Character
		local held = character and character:FindFirstChild("HeldItem")
		-- none while dead or looking through the CCTV cameras
		if held == nil or not held:IsA("Model") or not alive() or camera.CameraType == Enum.CameraType.Scriptable then
			clearView()
			return
		end
		if held ~= viewSource then
			clearView()
			viewSource = held
			viewItem = InventoryController.makeViewModel(held)
			viewItem.Parent = camera
		end
		local view = viewItem :: Model
		local mopFor = if mopTarget then os.clock() - mopStarted else nil -- the cloth sweeps while mopping
		view:PivotTo(camera.CFrame * InventoryController.viewOffset(selectedKind(), Config.Items.Kinds, mopFor))
		InventoryController.syncSpray(held, view)
	end)

	RunService.Heartbeat:Connect(function()
		local living = alive()
		ui.Gui.Enabled = living
		local use = Inventory.useOf(selectedKind(), Config.Consumables)
		-- the extinguisher put away, dropped or empty-handed: stop; else keep the aim fresh
		if spraying then
			if use ~= "Spray" or not living then
				setSpraying(false)
			elseif os.clock() - lastAim >= AIM_SECONDS then
				lastAim = os.clock()
				carryRemote:FireServer("Aim", camera.CFrame.LookVector)
			end
		end
		-- mopping: keep aiming at the same puddle until the bar is full
		local target = mopTarget
		if target then
			if use ~= "Mop" or not living or target.Parent == nil or puddleAimedAt() ~= target then
				stopMopping(false)
			else
				local progress = (os.clock() - mopStarted) / Config.Puddles.MopSeconds
				ui.MopFill.Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1)
				if progress >= 1 then
					stopMopping(true)
				end
			end
		end
	end)
end

return InventoryController
