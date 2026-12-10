--!strict
-- Client side of the ventilation unit.
-- 1) The mini game (opened by the server: VentilationEvent "Open", clog): a stuck propeller with
--    pieces of trash in its blades. Drag every piece out past the propeller's edge. The client
--    only draws and sends ("Pull", index); the server counts the pieces and repairs the unit.
--    The window closes when the player walks away.
-- 2) The propeller on the map spins unless the ventilation is clogged (a blackout does not stop
--    it); it is looks only, so every client spins its own copy.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
-- A computer layout and a compact one that shows at full size on a phone (user, 2026-12-08: the
-- whole window on screen; PhoneWindows_Test). Fan: pixels across the propeller.
local LAYOUTS = {
	Computer = { Window = Vector2.new(460, 440), Fan = 300 },
	Phone = { Window = Vector2.new(560, 264), Fan = 192 }, -- room beside the fan to drag the trash out
}
local PIECE = Vector2.new(46, 34)
local BLADES = 4
local FAN_TOP = PanelKit.TOP + 8 -- pixels from the window's top to the propeller

local VentilationController = {}

-- looks of the trash pieces (display only), picked in turn
local TRASH_COLORS = {
	Palette.Concrete, -- paper
	Palette.RustOrange, -- plastic bag
	Palette.AlarmRed, -- soda can
	Palette.CrateWood, -- cardboard
	Palette.SteelGray, -- rag
}

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Fan: Frame,
	Pieces: { TextButton },
	Size: Vector2, -- the window's size
	FanSize: number,
}

-- Offset of a piece from the propeller's center, in pixels (screen Y grows down).
function VentilationController.piecePosition(angle: number, distance: number, radius: number): Vector2
	local r = math.rad(angle)
	return Vector2.new(math.cos(r), math.sin(r)) * distance * radius
end

-- The propeller on the map stops only while the ventilation is clogged (not in a blackout).
function VentilationController.isFanRunning(facility: Instance): boolean
	return facility:GetAttribute("VentilationMalfunction") ~= true
end

-- A piece dropped outside the propeller's circle is out.
function VentilationController.isPulledOut(point: Vector2, center: Vector2, radius: number): boolean
	return (point - center).Magnitude > radius
end

-- Builds the (hidden) window with `count` trash pieces. The close button is Modal: while the
-- window is open it frees the mouse, which is otherwise locked to the middle in first person.
function VentilationController.makeGui(count: number): Ui
	local L = if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer
	local WINDOW, FAN_SIZE = L.Window, L.Fan
	-- PanelKit's FitScale shrinks it to fit a small screen
	local panel = PanelKit.makeWindow({ GuiName = "VentilationGui", Size = WINDOW, Title = "Ventilation unit", Tag = "VENT AHU-2" })
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	-- the propeller: a dark disc with blades and a hub
	local fan = Instance.new("Frame")
	fan.Name = "Fan"
	fan.AnchorPoint = Vector2.new(0.5, 0.5)
	fan.Position = UDim2.new(0.5, 0, 0, FAN_TOP + FAN_SIZE / 2)
	fan.Size = UDim2.fromOffset(FAN_SIZE, FAN_SIZE)
	fan.BackgroundColor3 = Palette.Screen
	fan.BorderSizePixel = 0
	fan.Parent = window
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = fan
	local rim = Instance.new("UIStroke")
	rim.Color = Palette.Outline
	rim.Thickness = 4
	rim.Parent = fan
	for i = 1, BLADES do
		local blade = Instance.new("Frame")
		blade.Name = "Blade" .. i
		blade.AnchorPoint = Vector2.new(0, 0.5)
		blade.Position = UDim2.fromScale(0.5, 0.5)
		blade.Size = UDim2.fromOffset(FAN_SIZE / 2 - 10, 34)
		blade.BackgroundColor3 = Palette.SteelGray
		blade.BorderSizePixel = 0
		-- rotate the blade around the hub: put it in a holder that turns around its center
		local holder = Instance.new("Frame")
		holder.Name = "BladeHolder" .. i
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.5)
		holder.Size = UDim2.fromScale(1, 1)
		holder.BackgroundTransparency = 1
		holder.Rotation = (i - 1) * 360 / BLADES + 45
		holder.Parent = fan
		blade.Parent = holder
	end
	local hub = Instance.new("Frame")
	hub.Name = "Hub"
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	hub.Position = UDim2.fromScale(0.5, 0.5)
	hub.Size = UDim2.fromOffset(44, 44)
	hub.BackgroundColor3 = Palette.HazardYellow
	hub.ZIndex = 2
	hub.Parent = fan
	local hubRound = Instance.new("UICorner")
	hubRound.CornerRadius = UDim.new(0.5, 0)
	hubRound.Parent = hub
	local hubEdge = Instance.new("UIStroke")
	hubEdge.Color = Palette.Outline
	hubEdge.Thickness = 3
	hubEdge.Parent = hub

	local pieces = {}
	for i = 1, count do
		local piece = Instance.new("TextButton")
		piece.Name = "Trash" .. i
		piece.AnchorPoint = Vector2.new(0.5, 0.5)
		piece.Size = UDim2.fromOffset(PIECE.X, PIECE.Y)
		piece.BackgroundColor3 = TRASH_COLORS[(i - 1) % #TRASH_COLORS + 1]
		piece.BorderSizePixel = 0
		piece.AutoButtonColor = false
		piece.Text = ""
		piece.ZIndex = 5
		piece.Parent = window
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = piece
		local edge = Instance.new("UIStroke")
		edge.Color = Palette.Outline
		edge.Thickness = 3
		edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		edge.Parent = piece
		pieces[i] = piece
	end

	return { Gui = gui, Window = window, Close = close, Fan = fan, Pieces = pieces, Size = WINDOW, FanSize = FAN_SIZE }
end

local function propsFolder(): Instance?
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	return room and room:FindFirstChild("Props")
end

local function unitPart(): BasePart?
	local props = propsFolder()
	local unit = props and props:FindFirstChild("VentilationUnit")
	local housing = unit and unit:FindFirstChild("Housing")
	return if housing and housing:IsA("BasePart") then housing else nil
end

-- the propeller on the map turns unless the ventilation is clogged
local function startFanSpin(facility: Instance)
	local fan: Model? = nil
	local basePivot: CFrame? = nil
	local angle = 0
	local lookedAt = -math.huge
	RunService.RenderStepped:Connect(function(dt: number)
		if fan == nil or fan.Parent == nil then
			fan, basePivot = nil, nil
			local now = os.clock()
			if now - lookedAt < 1 then -- not on the map (yet): look again once a second
				return
			end
			lookedAt = now
			local props = propsFolder()
			local unit = props and props:FindFirstChild("VentilationUnit")
			local found = unit and unit:FindFirstChild("Fan")
			if found and found:IsA("Model") then
				fan, basePivot = found, found:GetPivot()
			else
				return
			end
		end
		if not VentilationController.isFanRunning(facility) then
			return
		end
		angle = (angle + dt * Config.Ventilation.FanSpinSpeed * 2 * math.pi) % (2 * math.pi)
		;(fan :: Model):PivotTo((basePivot :: CFrame) * CFrame.Angles(0, 0, angle))
	end)
end

function VentilationController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("VentilationEvent") :: RemoteEvent
	local facility = ReplicatedStorage:WaitForChild("FacilityState")

	startFanSpin(facility)

	local ui = VentilationController.makeGui(Config.Ventilation.TrashCount)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")
	local scale = ui.Window:FindFirstChild("FitScale") :: UIScale -- PanelKit keeps it fitted
	local WINDOW, FAN_SIZE = ui.Size, ui.FanSize

	local home: { UDim2 } = {} -- where each piece sits in the propeller
	local out: { [number]: boolean } = {}
	local dragging: number? = nil
	local unit: BasePart? = nil

	local function placeAt(index: number, screenPoint: Vector2)
		local local_ = (screenPoint - ui.Window.AbsolutePosition) / math.max(scale.Scale, 0.01)
		ui.Pieces[index].Position = UDim2.fromOffset(local_.X, local_.Y)
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		dragging = nil
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	local function open(clog: { any })
		dragging = nil
		table.clear(out)
		table.clear(home)
		local fanCenter = Vector2.new(WINDOW.X / 2, FAN_TOP + FAN_SIZE / 2)
		for i, piece in ui.Pieces do
			local data = clog[i]
			local angle = if type(data) == "table" and type(data.Angle) == "number" then data.Angle else 0
			local distance = if type(data) == "table" and type(data.Distance) == "number" then data.Distance else 0.5
			local offset = VentilationController.piecePosition(angle, distance, FAN_SIZE / 2)
			home[i] = UDim2.fromOffset(fanCenter.X + offset.X, fanCenter.Y + offset.Y)
			piece.Position = home[i]
			piece.Rotation = angle + 90 -- stuck along the blade
			piece.Visible = data ~= nil
		end
		unit = unitPart()
		ui.Gui.Enabled = true
		UserInputService.MouseIconEnabled = true
	end

	for i, piece in ui.Pieces do
		piece.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
				return
			end
			if out[i] or not piece.Visible then
				return
			end
			dragging = i
			placeAt(i, Vector2.new(input.Position.X, input.Position.Y))
		end)
	end

	UserInputService.InputChanged:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if dragging and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			placeAt(dragging, Vector2.new(input.Position.X, input.Position.Y))
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
			return
		end
		local index = dragging
		if index == nil then
			return
		end
		dragging = nil
		local point = Vector2.new(input.Position.X, input.Position.Y)
		local center = ui.Fan.AbsolutePosition + ui.Fan.AbsoluteSize / 2
		if VentilationController.isPulledOut(point, center, ui.Fan.AbsoluteSize.X / 2) then
			out[index] = true
			ui.Pieces[index].Visible = false
			remote:FireServer("Pull", index)
		else
			ui.Pieces[index].Position = home[index] -- not out yet: it snaps back into the blades
		end
	end)

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, clog: any)
		if kind == "Open" and type(clog) == "table" then
			open(clog)
		elseif kind == "Close" then
			closeWindow(false)
		end
	end)

	-- walking away closes the window
	RunService.Heartbeat:Connect(function()
		if not ui.Gui.Enabled then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local far = true
		if unit and root and root:IsA("BasePart") then
			far = (unit.Position - root.Position).Magnitude > Config.Ventilation.UseRange + CLOSE_DISTANCE_EXTRA
		end
		if far then
			closeWindow(true)
		end
	end)
end

return VentilationController
