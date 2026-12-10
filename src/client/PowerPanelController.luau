--!strict
-- Client side of the reactor power panel (control desk in the Control Room): a slider window opened
-- by the server (PowerEvent "Open"). It only sends the wanted setting; the server checks the distance
-- and the reactor cleans the value. Shows the reactor's output and how fast things wear at this power.
-- The window frees the mouse while open and closes when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local PowerPanel = require(ReplicatedStorage.Shared.PowerPanel)
local Wear = require(ReplicatedStorage.Shared.Wear)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local TOP = PanelKit.TOP

export type Ui = {
	Gui: ScreenGui,
	Value: TextLabel,
	Info: TextLabel,
	Close: TextButton,
	Bar: Frame,
	Fill: Frame,
	Knob: Frame,
}

local PowerPanelController = {}

-- role: a PanelKit text role ("num", "body", "hint")
local function label(parent: Instance, size: number, role: string): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.TextXAlignment = Enum.TextXAlignment.Left
	PanelKit.text(l, role)
	l.TextSize = size
	l.Parent = parent
	return l
end

-- Builds the (hidden) window. The close button is Modal: it frees the mouse in first person.
function PowerPanelController.makeGui(): Ui
	local panel = PanelKit.makeWindow({
		GuiName = "PowerPanelGui",
		Size = Vector2.new(460, 180), -- no hint under the info line any more (user, 2026-12-08)
		Title = "Reactor power",
		Tag = "RX-1 CTRL",
		Position = UDim2.fromScale(0.5, 0.6),
	})
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	local value = label(window, 22, "num")
	value.Name = "Value"
	value.Position = UDim2.fromOffset(24, TOP)
	value.Size = UDim2.new(1, -48, 0, 30)
	value.TextColor3 = Palette.CoreGlow

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(24, TOP + 40)
	bar.Size = UDim2.new(1, -48, 0, 24)
	PanelKit.screen(bar)
	bar.Active = true
	bar.Parent = window

	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Palette.PaperCream -- painted by the gradient (blue = power)
	fill.BorderSizePixel = 0
	local fillShade = Instance.new("UIGradient")
	fillShade.Color = ColorSequence.new(Palette.ReactorBlue, Palette.CoreGlow)
	fillShade.Parent = fill
	fill.Parent = bar

	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Size = UDim2.fromOffset(18, 38)
	knob.BackgroundColor3 = Palette.HazardYellow
	knob.ZIndex = 2
	local knobEdge = Instance.new("UIStroke")
	knobEdge.Color = Palette.Outline
	knobEdge.Thickness = 3
	knobEdge.Parent = knob
	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(0, 4)
	knobCorner.Parent = knob
	knob.Parent = bar

	local info = label(window, 15, "num")
	info.Name = "Info"
	info.Position = UDim2.fromOffset(24, TOP + 76)
	info.Size = UDim2.new(1, -48, 0, 24)

	return { Gui = gui, Value = value, Info = info, Close = close, Bar = bar, Fill = fill, Knob = knob }
end

function PowerPanelController.draw(ui: Ui, setting: number, powerMW: any, wearMultiplier: any)
	ui.Fill.Size = UDim2.fromScale(setting, 1)
	ui.Knob.Position = UDim2.fromScale(setting, 0.5)
	ui.Value.Text = "REACTOR POWER: " .. PowerPanel.percentText(setting)
	ui.Info.Text = PowerPanel.infoText(powerMW, wearMultiplier)
end

-- Did another game window open since the last look (`seen`: the ones open then)? User, 2026-12-07:
-- the power window hung on next to the next task's window. One already open when the power window
-- opened does not count. Returns the answer and the windows open now (the next `seen`).
function PowerPanelController.otherOpened(seen: { [Instance]: boolean }, root: Instance?, gui: ScreenGui): (boolean, { [Instance]: boolean })
	local now = GameWindow.openOnes(root, gui)
	return GameWindow.newlyOpened(seen, now), GameWindow.asSet(now)
end

function PowerPanelController.start()
	local player = Players.LocalPlayer
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PowerEvent") :: RemoteEvent
	local cfg = Config.PowerPanel

	local ui = PowerPanelController.makeGui()
	local playerGui = player:WaitForChild("PlayerGui")
	ui.Gui.Parent = playerGui
	local othersSeen: { [Instance]: boolean } = {} -- other game windows open at the last look

	local value = Config.ReactorSim.DefaultPower
	local dragging = false
	local pending: number? = nil
	local lastSent: number? = nil
	local point: Attachment? = nil -- where the prompt sits on the desk (PowerPanelServer)

	local function draw()
		PowerPanelController.draw(ui, value, facility:GetAttribute("Power"), Wear.powerMultiplier(value, Config.Wear))
	end

	local function setFromX(x: number)
		local v = PowerPanel.sliderValue(x, ui.Bar.AbsolutePosition.X, ui.Bar.AbsoluteSize.X, cfg.Step)
		if v ~= value then
			value = v
			pending = v
		end
		draw()
	end

	-- forAnother: another window took its place and needs the mouse arrow, so it stays on
	local function closeWindow(forAnother: boolean?)
		ui.Gui.Enabled = false
		if not forAnother then
			UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		end
		dragging = false
		if pending ~= nil then
			remote:FireServer("SetPower", pending)
			pending = nil
		end
	end

	ui.Bar.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	ui.Close.Activated:Connect(function()
		closeWindow()
	end)

	-- someone else changed the power, or the output changed: show the real state while not dragging
	facility.AttributeChanged:Connect(function(name: string)
		if not ui.Gui.Enabled then
			return
		end
		if name == "PowerSetting" and not dragging and pending == nil then
			local v = facility:GetAttribute("PowerSetting")
			if type(v) == "number" then
				value = v
			end
			draw()
		elseif name == "Power" then
			draw()
		end
	end)

	remote.OnClientEvent:Connect(function(kind: any)
		if kind == "Open" then
			local v = facility:GetAttribute("PowerSetting")
			value = if type(v) == "number" then math.clamp(v, 0, 1) else Config.ReactorSim.DefaultPower
			pending = nil
			draw()
			othersSeen = GameWindow.asSet(GameWindow.openOnes(playerGui, ui.Gui))
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
		end
	end)

	-- send at most one value per cooldown; close the window when walking away
	RunService.Heartbeat:Connect(function()
		if not ui.Gui.Enabled then
			return
		end
		-- another window opened (the cameras, the reactor computer...): this one makes way
		local opened
		opened, othersSeen = PowerPanelController.otherOpened(othersSeen, playerGui, ui.Gui)
		if opened then
			closeWindow(true)
			return
		end
		local now = os.clock()
		if pending ~= nil and PowerPanel.isCooldownOver(lastSent, now, cfg.Cooldown + 0.02) then
			remote:FireServer("SetPower", pending)
			lastSent = now
			pending = nil
		end
		if point == nil then
			local base = workspace:FindFirstChild("Ship")
			local room = base and base:FindFirstChild("Bridge")
			local found = room and room:FindFirstChild("PowerPanelPoint", true)
			point = if found and found:IsA("Attachment") then found else nil
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local spot = point and point.WorldPosition
		if spot and root and root:IsA("BasePart") and (root.Position - spot).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
			closeWindow()
		end
	end)
end

return PowerPanelController
