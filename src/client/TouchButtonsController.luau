--!strict
-- Phones: puts Roblox's on-screen action buttons (ContextActionService) on their spots round the
-- jump button's home spot (Config.TouchButtons, Shared.TouchButtons) and hides the ones that can't
-- be used now. User, 2026-12-09: Sprint is big on that spot and lights up while held, Roblox's jump
-- button is shrunk and moved right above it. Also hidden:
-- Eat without food in hand, Use without a tool, Drop with an empty hand, Suit off without a suit,
-- and all walking buttons while a game window is open. User, 2026-12-08: Roblox remakes the buttons
-- (and forgets a SetPosition) when the touch controls come up, so Sprint sat over the jump button
-- and Eat / Use ran off a small screen. A short loop puts them back whenever that happens.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Inventory = require(Shared:WaitForChild("Inventory"))
local TouchButtons = require(Shared:WaitForChild("TouchButtons"))
local GameWindow = require(script.Parent:WaitForChild("GameWindow"))
local SprintController = require(script.Parent:WaitForChild("SprintController"))

local TouchButtonsController = {}

local CHECK_SECONDS = 0.1 -- how often the buttons are looked at (Roblox may move or remake them)
local OFF_COLOR = Color3.new(1, 1, 1) -- the action buttons' own tint (Roblox's default)

export type Geometry = {
	Frame: Vector2, -- AbsolutePosition of the frame the action buttons are in
	JumpFrame: Vector2?, -- AbsolutePosition of the jump button's frame
	Home: Vector2?, -- where Roblox put the jump button (TouchButtons.rememberHome); nil: none on screen
	HomeSize: Vector2,
	Button: number, -- pixels across one action button
	Screen: Vector2, -- the touch controls' area
	Blocked: { TouchButtons.Box }?, -- HUD parts the buttons must not cover
}

-- The HUD parts on the right the buttons must not cover (the money with the bars under it), as
-- boxes in screen pixels; hidden or missing ones are left out.
function TouchButtonsController.blockers(frames: { GuiObject? }): { TouchButtons.Box }
	local boxes = {}
	for i = 1, #frames + 1 do -- the list may have holes (nil: not made yet)
		local frame = frames[i]
		if frame and frame.Visible then
			table.insert(boxes, { Pos = frame.AbsolutePosition, Size = frame.AbsoluteSize })
		end
	end
	return boxes
end

-- What the hand, the suit, the open windows and Sprint allow, from the player's attributes.
function TouchButtonsController.state(holder: Instance, windowOpen: boolean, sprinting: boolean?): TouchButtons.State
	local selected = holder:GetAttribute(Inventory.SELECTED_ATTRIBUTE)
	local kind = if type(selected) == "number" then holder:GetAttribute(Inventory.kindAttribute(selected)) else nil
	if type(kind) ~= "string" then
		kind = nil
	end
	return {
		Use = Inventory.useOf(kind, Config.Consumables),
		Holding = kind ~= nil,
		Suit = holder:GetAttribute("RadiationSuit") ~= nil,
		WindowOpen = windowOpen,
		Sprinting = sprinting == true,
	}
end

-- Moves every slotted button in `buttons` (action name -> its button; "Jump" is Roblox's jump
-- button) to its spot, gives Sprint and Jump their sizes, shows or hides the action buttons (the
-- jump button's visibility stays Roblox's) and lights Sprint up while it is held. Positions are
-- offsets inside each button's frame. Properties are only written when they change.
function TouchButtonsController.apply(buttons: { [string]: GuiObject }, geometry: Geometry, state: TouchButtons.State, cfg: any)
	local spots = TouchButtons.layout(geometry.Home, geometry.HomeSize, geometry.Button, geometry.Screen, cfg, geometry.Blocked)
	for action, button in buttons do
		if cfg.Slots[action] == nil then
			continue
		end
		local isJump = action == TouchButtons.JUMP
		local spot = spots[action]
		if spot then
			local frame = if isJump then geometry.JumpFrame or Vector2.zero else geometry.Frame
			local size = TouchButtons.sizeOf(action, geometry.Button, geometry.HomeSize, cfg)
			if size then
				local udim = UDim2.fromOffset(math.round(size.X), math.round(size.Y))
				if button.Size ~= udim then
					button.Size = udim
				end
			end
			-- a button with an AnchorPoint is placed by that point, not its top-left corner
			local anchor = button.AnchorPoint * (size or button.AbsoluteSize)
			local position = UDim2.fromOffset(math.round(spot.X - frame.X + anchor.X), math.round(spot.Y - frame.Y + anchor.Y))
			if button.Position ~= position then
				button.Position = position
			end
		end
		if isJump then
			continue -- Roblox shows and hides its own jump button
		end
		local shown = TouchButtons.shown(action, state)
		if button.Visible ~= shown then
			button.Visible = shown
		end
		if action == "Sprint" and button:IsA("ImageButton") then
			local tint = if state.Sprinting then cfg.SprintOnColor or OFF_COLOR else OFF_COLOR
			if button.ImageColor3 ~= tint then
				button.ImageColor3 = tint
			end
		end
	end
end

function TouchButtonsController.start()
	if not UserInputService.TouchEnabled then
		return -- no on-screen buttons on a computer
	end
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local cfg = Config.TouchButtons

	-- HudKit's right column: the team money with the health / RAD / sleep bars under it
	local function rightColumn(): GuiObject?
		local hud = playerGui:FindFirstChild("HudGui")
		local column = hud and hud:FindFirstChild("RightColumn")
		return if column and column:IsA("GuiObject") then column else nil
	end

	-- Roblox's jump button: where Roblox put it (its home) and where we last put it
	local jumpSeen: GuiObject? = nil
	local home: TouchButtons.Place? = nil
	local written: TouchButtons.Place? = nil

	local waited = 0
	RunService.Heartbeat:Connect(function(dt: number)
		waited += dt
		if waited < CHECK_SECONDS then
			return
		end
		waited = 0
		local buttons: { [string]: GuiObject } = {}
		local frame: GuiObject? = nil
		local size = math.huge
		for action in cfg.Slots do
			local button = if action == TouchButtons.JUMP then nil else ContextActionService:GetButton(action)
			if button then
				buttons[action] = button
				frame = frame or (button.Parent :: GuiObject?)
				-- a normal button's size: not the big one, which we made bigger
				if action ~= cfg.Big and button.AbsoluteSize.X > 0 then
					size = math.min(size, button.AbsoluteSize.X)
				end
			end
		end
		if frame == nil or not frame:IsA("GuiObject") or size == math.huge then
			return -- no button made yet
		end
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
		local jumpFrame = jump and jump.Parent
		local homePos, homeSize, jumpFramePos = nil, Vector2.zero, nil
		if jump and jump:IsA("GuiObject") and jumpFrame and jumpFrame:IsA("GuiObject") then
			if jump ~= jumpSeen then -- a new jump button: Roblox's spot is its home
				jumpSeen, home, written = jump, nil, nil
			end
			home = TouchButtons.rememberHome(home, { Pos = jump.Position, Size = jump.Size }, written)
			local h = home :: TouchButtons.Place
			homePos = TouchButtons.toPixels(h.Pos, jumpFrame.AbsolutePosition, jumpFrame.AbsoluteSize)
			homeSize = TouchButtons.toPixels(h.Size, Vector2.zero, jumpFrame.AbsoluteSize)
			homePos -= jump.AnchorPoint * homeSize
			jumpFramePos = jumpFrame.AbsolutePosition
			buttons[TouchButtons.JUMP] = jump
		end
		local area = if touchGui and touchGui:IsA("ScreenGui") then touchGui.AbsoluteSize else (workspace.CurrentCamera :: Camera).ViewportSize
		local geometry: Geometry = {
			Frame = frame.AbsolutePosition,
			JumpFrame = jumpFramePos,
			Home = if homeSize.X > 0 then homePos else nil,
			HomeSize = homeSize,
			Button = size,
			Screen = area,
			Blocked = TouchButtonsController.blockers({ rightColumn() }),
		}
		local state = TouchButtonsController.state(player, GameWindow.anyOpen(playerGui), SprintController.isSprinting())
		TouchButtonsController.apply(buttons, geometry, state, cfg)
		if jump and buttons[TouchButtons.JUMP] == jump then
			written = { Pos = (jump :: GuiObject).Position, Size = (jump :: GuiObject).Size }
		end
	end)
end

return TouchButtonsController
