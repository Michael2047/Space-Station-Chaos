--!strict
-- What players see of fires, besides the flames and the minimap (rules: Shared.Fire, numbers:
-- Config.Fire). Decides nothing itself, only reads what the server publishes:
--   * an orange plate (AlertPlate) right under the day timer, "▲ FIRE: SERVER ROOM", pulsing, while
--     any fire burns (FacilityState Fire_<Id> attributes); under the reactor's red plate while that
--     shows (Shared.AlertPlates); DayController moves its status lines below them;
--   * the screen's edges glow orange and pulse near a fire (Workspace.Fires boxes): stronger the
--     closer you are, full where it burns you.
-- The orange pulsing lamps are in ReactorAlarmController (one place decides the lamps' look).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local AlertPlates = require(ReplicatedStorage.Shared.AlertPlates)
local Fire = require(ReplicatedStorage.Shared.Fire)
local Palette = require(ReplicatedStorage.Shared.Palette)

local AlertPlate = require(script.Parent.AlertPlate)

local EDGE_SIZE = 0.22 -- share of the screen each glowing edge reaches in

export type Banner = AlertPlate.Plate
export type Edges = { Gui: ScreenGui, Sides: { Frame } }

local FireController = {}

local function pulse(time: number, seconds: number): number
	return 0.5 - 0.5 * math.cos(2 * math.pi * time / seconds)
end

function FireController.makeBanner(): Banner
	return AlertPlate.make("FireBannerGui", Palette.RustOrange)
end

-- Shows the plate with this text at this height ("" hides it); it pulses brighter with the orange
-- lamps.
function FireController.showBanner(banner: Banner, text: string, time: number, top: number)
	AlertPlate.show(banner, text, top, Palette.RustOrange, Palette.HazardYellow, pulse(time, Config.Fire.Lamp.PulseSeconds))
end

-- Four orange edges round the screen, each fading in from its side (UIGradient).
function FireController.makeEdges(): Edges
	local gui = Instance.new("ScreenGui")
	gui.Name = "FireEdgesGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5 -- under the HUD

	local sides: { Frame } = {}
	-- name, anchor, position, size, gradient rotation (the solid end towards the screen's edge)
	local layout = {
		{ "Top", Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(1, EDGE_SIZE), 90 },
		{ "Bottom", Vector2.new(0, 1), UDim2.fromScale(0, 1), UDim2.fromScale(1, EDGE_SIZE), -90 },
		{ "Left", Vector2.new(0, 0), UDim2.fromScale(0, 0), UDim2.fromScale(EDGE_SIZE, 1), 0 },
		{ "Right", Vector2.new(1, 0), UDim2.fromScale(1, 0), UDim2.fromScale(EDGE_SIZE, 1), 180 },
	}
	for _, side in layout do
		local frame = Instance.new("Frame")
		frame.Name = side[1] :: string
		frame.AnchorPoint = side[2] :: Vector2
		frame.Position = side[3] :: UDim2
		frame.Size = side[4] :: UDim2
		frame.BackgroundColor3 = Palette.RustOrange
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel = 0
		frame.Active = false
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = side[5] :: number
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = frame
		frame.Parent = gui
		table.insert(sides, frame)
	end
	return { Gui = gui, Sides = sides }
end

-- heat 0..1 (Shared.Fire.heat): how strongly the edges glow; they pulse a little on top.
function FireController.setHeat(edges: Edges, heat: number, time: number)
	local cfg = Config.Fire
	local k = math.clamp(heat, 0, 1)
	local opacity = 0
	if k > 0 then
		opacity = cfg.EdgeMaxOpacity * k * (0.7 + 0.3 * pulse(time, cfg.EdgePulseSeconds))
	end
	for _, side in edges.Sides do
		side.BackgroundTransparency = 1 - opacity
	end
end

-- Distance from a point to the nearest fire box in the folder (Workspace.Fires); nil without fires.
function FireController.nearestDistance(folder: Instance?, position: Vector3): number?
	if folder == nil then
		return nil
	end
	local nearest: number? = nil
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			local d = Fire.boxDistance(position, child.CFrame, child.Size)
			if nearest == nil or d < nearest then
				nearest = d
			end
		end
	end
	return nearest
end

function FireController.start()
	local player = Players.LocalPlayer
	local cfg = Config.Fire
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local playerGui = player:WaitForChild("PlayerGui")

	local banner = FireController.makeBanner()
	banner.Gui.Parent = playerGui
	local edges = FireController.makeEdges()
	edges.Gui.Parent = playerGui

	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local text = Fire.bannerText(Fire.burningRooms(facility:GetAttributes(), cfg.Systems))
		-- under the reactor's plate while there is one
		local layout = AlertPlates.layout(facility:GetAttribute("ReactorAlarm") == true, text ~= "", Config.AlertPlates)
		FireController.showBanner(banner, text, now, layout.Fire or Config.AlertPlates.Top)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local distance = if root and root:IsA("BasePart")
			then FireController.nearestDistance(workspace:FindFirstChild("Fires"), root.Position)
			else nil
		FireController.setHeat(edges, Fire.heat(distance, cfg), now)
	end)
end

return FireController
