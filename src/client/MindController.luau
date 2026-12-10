--!strict
-- What mental exhaustion does to the screen: from Config.Exhaustion.EffectsFrom the edges darken
-- and every now and then the screen goes black for a moment. (The sleep bar itself is in the HUD:
-- StatusController.) Reads the player attribute Exhaustion; decides nothing itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)

local EDGE_SIZE = 0.22 -- part of the screen each dark edge covers
local EDGE_MIN_DARK = 0.35 -- how dark the edges are right at EffectsFrom (0..1 of the darkest)

local MindController = {}

export type Ui = {
	EffectsGui: ScreenGui, -- the dark edges, under the rest of the HUD so it stays readable
	BlinkGui: ScreenGui, -- the black blink, over everything (top bar included)
	Edges: { Frame },
	Blink: Frame,
}

local function edge(name: string, size: UDim2, position: UDim2, rotation: number, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = 1
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation -- dark at the screen edge, clear towards the middle
	gradient.Transparency = NumberSequence.new(0, 1)
	gradient.Parent = frame
	frame.Parent = parent
	return frame
end

function MindController.makeGui(): Ui
	local effects = Instance.new("ScreenGui")
	effects.Name = "MindEffectsGui"
	effects.ResetOnSpawn = false
	effects.IgnoreGuiInset = true
	effects.DisplayOrder = -1
	local blinkGui = Instance.new("ScreenGui")
	blinkGui.Name = "MindBlinkGui"
	blinkGui.ResetOnSpawn = false
	blinkGui.IgnoreGuiInset = true
	blinkGui.DisplayOrder = 20
	effects.Destroying:Connect(function()
		blinkGui:Destroy()
	end)

	local edges = {
		edge("EdgeTop", UDim2.fromScale(1, EDGE_SIZE), UDim2.fromScale(0, 0), 90, effects),
		edge("EdgeBottom", UDim2.fromScale(1, EDGE_SIZE), UDim2.fromScale(0, 1 - EDGE_SIZE), -90, effects),
		edge("EdgeLeft", UDim2.fromScale(EDGE_SIZE, 1), UDim2.fromScale(0, 0), 0, effects),
		edge("EdgeRight", UDim2.fromScale(EDGE_SIZE, 1), UDim2.fromScale(1 - EDGE_SIZE, 0), 180, effects),
	}

	local blink = Instance.new("Frame")
	blink.Name = "Blink"
	blink.Size = UDim2.fromScale(1, 1)
	blink.BackgroundColor3 = Color3.new(0, 0, 0)
	blink.BackgroundTransparency = 1
	blink.BorderSizePixel = 0
	blink.Parent = blinkGui

	return { EffectsGui = effects, BlinkGui = blinkGui, Edges = edges, Blink = blink }
end

-- Show an exhaustion value: the dark edges.
function MindController.show(ui: Ui, value: number?, cfg: any)
	local v = if type(value) == "number" and value == value then value else 0
	local on = v >= cfg.EffectsFrom
	local strength = Exhaustion.effectStrength(v, cfg)
	local dark = EDGE_MIN_DARK + (1 - EDGE_MIN_DARK) * strength -- 0..1 of the darkest
	for _, frame in ui.Edges do
		frame.Visible = on
		frame.BackgroundTransparency = 1 - (1 - cfg.EdgeTransparency) * dark
	end
end

function MindController.start()
	local player = Players.LocalPlayer
	local cfg = Config.Exhaustion
	local ui = MindController.makeGui()
	local playerGui = player:WaitForChild("PlayerGui")
	ui.EffectsGui.Parent = playerGui
	ui.BlinkGui.Parent = playerGui

	local function refresh()
		MindController.show(ui, player:GetAttribute("Exhaustion"), cfg)
	end
	player:GetAttributeChangedSignal("Exhaustion"):Connect(refresh)
	refresh()

	-- the black blinks: the more exhausted, the more often
	local half = TweenInfo.new(cfg.BlinkSeconds / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	task.spawn(function()
		while true do
			local strength = Exhaustion.effectStrength(player:GetAttribute("Exhaustion"), cfg)
			local value = player:GetAttribute("Exhaustion")
			if type(value) == "number" and value >= cfg.EffectsFrom then
				task.wait(Exhaustion.blinkGap(strength, math.random(), cfg))
				-- still exhausted after the wait (sitting down may have helped)
				local now = player:GetAttribute("Exhaustion")
				if type(now) == "number" and now >= cfg.EffectsFrom then
					local close = TweenService:Create(ui.Blink, half, { BackgroundTransparency = 0 })
					close:Play()
					close.Completed:Wait()
					local open = TweenService:Create(ui.Blink, half, { BackgroundTransparency = 1 })
					open:Play()
					open.Completed:Wait()
				end
			else
				task.wait(1)
			end
		end
	end)
end

return MindController
