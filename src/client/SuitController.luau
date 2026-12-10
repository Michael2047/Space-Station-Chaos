--!strict
-- What the wearer of a hazmat suit sees and hears (the game is first person, so they never see
-- the suit itself):
--   * the helmet visor on screen: a light yellow-green tint, a dark rounded mask round the edges
--     with a yellow rim (Config.Hud.Visor*), fading in and out. Hidden while dead or looking
--     through the CCTV / a cut scene (Shared.Hud.visorVisible). Drawn under the HUD.
--   * breathing inside the helmet on repeat (Config.Sounds.Clips.SuitBreathing), only for them.
--   * a small hint at the bottom of the screen the whole time the visor shows: "[G] Take off suit"
--     (phones: the Suit off button), so nobody forgets how to get out of it (CarryController binds G).
-- The zippers and the "suit on" message come from the server (RadiationServer); the RAD icon
-- turns into a helmet in StatusController. Reads the player attribute RadiationSuit.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(ReplicatedStorage.Shared.Hud)
local Palette = require(ReplicatedStorage.Shared.Palette)

local RIM_TRANSPARENCY = 0.3 -- the yellow rim line at full strength
local EDGE_TRANSPARENCY = 0.55 -- the soft shadow inside the mask at full strength
local EDGE_SIZE = 0.1 -- part of the screen each soft shadow covers
local MASK_THICKNESS = 1000 -- pixels: the mask reaches past any screen edge
local HINT_BOTTOM = 140 -- px from the bottom: above the inventory hint line and the bunk hint (116)

local SuitController = {}

export type Visor = {
	Gui: ScreenGui,
	Tint: Frame,
	Mask: Frame, -- its thick UIStroke is the dark area outside the rounded visor window
	Rim: Frame, -- its thin UIStroke is the yellow rim of the window
	Edges: { Frame },
}

local function window(name: string, cfg: any, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.new(1, -2 * cfg.VisorInset, 1, -2 * cfg.VisorInset)
	frame.BackgroundTransparency = 1
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, cfg.VisorCornerRadius)
	corner.Parent = frame
	frame.Parent = parent
	return frame
end

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Transparency = 1
	s.Parent = parent
	return s
end

local function edge(name: string, size: UDim2, position: UDim2, rotation: number, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = Palette.Outline
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation -- dark at the screen edge, clear towards the middle
	gradient.Transparency = NumberSequence.new(0, 1)
	gradient.Parent = frame
	frame.Parent = parent
	return frame
end

function SuitController.makeVisor(cfg: any): Visor
	local gui = Instance.new("ScreenGui")
	gui.Name = "SuitVisorGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 0 -- over the world, under the HUD (10)
	gui.Enabled = false

	local tint = Instance.new("Frame")
	tint.Name = "Tint"
	tint.Size = UDim2.fromScale(1, 1)
	tint.BackgroundColor3 = Palette.ToxicLime:Lerp(Palette.HazardYellow, 0.5)
	tint.BackgroundTransparency = 1
	tint.BorderSizePixel = 0
	tint.Parent = gui

	local edges = {
		edge("EdgeTop", UDim2.fromScale(1, EDGE_SIZE), UDim2.fromScale(0, 0), 90, gui),
		edge("EdgeBottom", UDim2.fromScale(1, EDGE_SIZE), UDim2.fromScale(0, 1 - EDGE_SIZE), -90, gui),
		edge("EdgeLeft", UDim2.fromScale(EDGE_SIZE, 1), UDim2.fromScale(0, 0), 0, gui),
		edge("EdgeRight", UDim2.fromScale(EDGE_SIZE, 1), UDim2.fromScale(1 - EDGE_SIZE, 0), 180, gui),
	}

	local mask = window("Mask", cfg, gui)
	stroke(mask, Palette.Outline, MASK_THICKNESS)
	local rim = window("Rim", cfg, gui)
	stroke(rim, Palette.HazardYellow, 4)

	return { Gui = gui, Tint = tint, Mask = mask, Rim = rim, Edges = edges }
end

-- How much of the visor shows: 0 (off) .. 1 (full strength).
function SuitController.setAmount(visor: Visor, amount: number, cfg: any)
	local a = if amount == amount then math.clamp(amount, 0, 1) else 0
	local function at(full: number): number
		return 1 - (1 - full) * a
	end
	visor.Gui.Enabled = a > 0
	visor.Tint.BackgroundTransparency = at(cfg.VisorTintTransparency)
	for _, frame in visor.Edges do
		frame.BackgroundTransparency = at(EDGE_TRANSPARENCY)
	end
	local maskStroke = visor.Mask:FindFirstChildOfClass("UIStroke")
	if maskStroke then
		maskStroke.Transparency = at(cfg.VisorMaskTransparency)
	end
	local rimStroke = visor.Rim:FindFirstChildOfClass("UIStroke")
	if rimStroke then
		rimStroke.Transparency = at(RIM_TRANSPARENCY)
	end
end

-- The "take the suit off" hint: G on computers, the on-screen Suit off button on phones.
function SuitController.hintText(touch: boolean): string
	return if touch then "Tap Suit off to take off the suit" else "[G] Take off suit"
end

-- The (hidden) hint: a ScreenGui with one small label at the bottom middle.
function SuitController.makeHint(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "SuitHint"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Name = "Hint"
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.new(0.5, 0, 1, -HINT_BOTTOM)
	label.Size = UDim2.fromOffset(300, 20)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTransparency = 0.15
	label.TextStrokeTransparency = 0.5
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.Text = SuitController.hintText(false)
	label.Parent = gui
	return gui
end

-- The breathing inside the helmet, on repeat (not playing yet).
function SuitController.makeBreathing(soundsCfg: any): Sound
	local clip = soundsCfg.Clips.SuitBreathing
	local sound = Instance.new("Sound")
	sound.Name = "SuitBreathing"
	sound.SoundId = clip.Id
	sound.Volume = clip.Volume
	sound.Looped = true
	return sound
end

function SuitController.start()
	local player = Players.LocalPlayer
	local cfg = Config.Hud
	local camera = workspace.CurrentCamera

	local visor = SuitController.makeVisor(cfg)
	visor.Gui.Parent = player:WaitForChild("PlayerGui")
	local breathing = SuitController.makeBreathing(Config.Sounds)
	breathing.Parent = SoundService -- not in the world: only this player hears it
	local hint = SuitController.makeHint()
	local hintLabel = hint:FindFirstChild("Hint") :: TextLabel
	hint.Parent = player:WaitForChild("PlayerGui")
	local function refreshHintText()
		hintLabel.Text = SuitController.hintText(UserInputService.PreferredInput == Enum.PreferredInput.Touch)
	end
	refreshHintText()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshHintText)

	local function alive(): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0
	end

	local amount = 0
	RunService.RenderStepped:Connect(function(dt: number)
		local suit = player:GetAttribute("RadiationSuit")
		local isAlive = alive()
		local visible = Hud.visorVisible(suit, isAlive, camera.CameraType)
		local target = if visible then 1 else 0
		-- the hint stays as long as the visor does (not over the CCTV / cut scenes, not when dead)
		if hint.Enabled ~= visible then
			hint.Enabled = visible
		end
		if amount ~= target then
			local step = dt / cfg.VisorFadeSeconds
			amount = if target > amount then math.min(target, amount + step) else math.max(target, amount - step)
			SuitController.setAmount(visor, amount, cfg)
		end
		-- breathing while the suit is on (also through the CCTV: the helmet is still on)
		local breathe = Hud.wearingSuit(suit) and isAlive
		if breathe and not breathing.IsPlaying then
			breathing:Play()
		elseif not breathe and breathing.IsPlaying then
			breathing:Stop()
		end
	end)
end

return SuitController
