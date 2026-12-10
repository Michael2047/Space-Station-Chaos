--!strict
-- Client side of the server room wiring: a window with colored wire ends on the left and the
-- mixed-up ends on the right (opened by the server: WiresEvent "Open"). Drag from a left end to the
-- right end of the same color. The client only draws and sends ("Connect", left, right); the
-- server checks every wire and repairs the servers. The window closes when the player walks away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local HIT_MARGIN = 8 -- pixels around a plug that still count as dropping on it
-- A computer layout and a compact one that shows at full size on a phone (user, 2026-12-08:
-- the whole window on screen; PhoneWindows_Test). AreaBottom / PlugBottom: pixels from the bottom.
local LAYOUTS = {
	Computer = { Window = Vector2.new(520, 400), AreaBottom = 40, PlugTop = 26, PlugBottom = 66 },
	Phone = { Window = Vector2.new(600, 264), AreaBottom = 12, PlugTop = 24, PlugBottom = 28 },
}
local PLUG = Vector2.new(48, 28)
local WIRE_WIDTH = 10

local WiresController = {}

-- screen colors of the wires (display only; the color names are in Config.Wires.Colors)
WiresController.COLORS = table.freeze({
	Red = Palette.AlarmRed,
	Blue = Palette.ReactorBlue,
	Yellow = Palette.HazardYellow,
	Green = Palette.StatusGreen,
})

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Wires: Frame, -- holds the drawn wires (under the plugs)
	Left: { Frame },
	Right: { Frame },
}

-- A wire is a thin frame from a to b: its center, length and rotation (degrees, screen Y down).
function WiresController.lineGeometry(a: Vector2, b: Vector2): (Vector2, number, number)
	local d = b - a
	local length = d.Magnitude
	local angle = if length > 0 then math.deg(math.atan2(d.Y, d.X)) else 0
	return (a + b) / 2, length, angle
end

-- Index of the box under the point (a few pixels of slack around each), or nil.
function WiresController.indexAt(point: Vector2, boxes: { { Position: Vector2, Size: Vector2 } }): number?
	for i, box in boxes do
		local min = box.Position - Vector2.new(HIT_MARGIN, HIT_MARGIN)
		local max = box.Position + box.Size + Vector2.new(HIT_MARGIN, HIT_MARGIN)
		if point.X >= min.X and point.X <= max.X and point.Y >= min.Y and point.Y <= max.Y then
			return i
		end
	end
	return nil
end

-- Builds the (hidden) window with `count` plugs per side. The close button is Modal: while the
-- window is open it frees the mouse, which is otherwise locked to the middle in first person.
function WiresController.makeGui(count: number): Ui
	local L = if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer
	local WINDOW = L.Window
	local panel = PanelKit.makeWindow({ GuiName = "WiresGui", Size = WINDOW, Title = "Server wiring", Tag = "PATCH P-12" })
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	local area = Instance.new("Frame")
	area.Name = "Screen"
	area.Position = UDim2.fromOffset(12, PanelKit.TOP)
	area.Size = UDim2.new(1, -24, 1, -(PanelKit.TOP + L.AreaBottom))
	PanelKit.screen(area)
	area.Parent = window

	local wires = Instance.new("Frame")
	wires.Name = "Wires"
	wires.Size = UDim2.fromScale(1, 1)
	wires.BackgroundTransparency = 1
	wires.ZIndex = 2
	wires.Parent = window

	local top, bottom = PanelKit.TOP + L.PlugTop, WINDOW.Y - L.PlugBottom
	local step = if count > 1 then (bottom - top) / (count - 1) else 0
	local function plugs(x: number): { Frame }
		local list = {}
		for i = 1, count do
			local plug = Instance.new("Frame")
			plug.Name = "Plug" .. i
			plug.AnchorPoint = Vector2.new(0.5, 0.5)
			plug.Position = UDim2.fromOffset(x, top + step * (i - 1))
			plug.Size = UDim2.fromOffset(PLUG.X, PLUG.Y)
			plug.BorderSizePixel = 0
			plug.Active = true
			plug.ZIndex = 3
			local round = Instance.new("UICorner")
			round.CornerRadius = UDim.new(0, 5)
			round.Parent = plug
			local edge = Instance.new("UIStroke")
			edge.Color = Palette.Outline
			edge.Thickness = 3
			edge.Parent = plug
			plug.Parent = window
			list[i] = plug
		end
		return list
	end

	return {
		Gui = gui,
		Window = window,
		Close = close,
		Wires = wires,
		Left = plugs(40),
		Right = plugs(WINDOW.X - 40),
	}
end

local function panelPart(): BasePart?
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	local props = room and room:FindFirstChild("Props")
	local panel = props and props:FindFirstChild("WirePanel")
	return if panel and panel:IsA("BasePart") then panel else nil
end

function WiresController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WiresEvent") :: RemoteEvent

	local ui = WiresController.makeGui(#Config.Wires.Colors)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local left: { string } = {}
	local right: { string } = {}
	local linked: { [number]: number } = {} -- left -> right, drawn as fixed wires
	local dragging: number? = nil -- left index of the wire being dragged
	local dragLine: Frame? = nil
	local panel: BasePart? = nil

	-- point inside the window (window offsets) from a screen point
	local function toWindow(p: Vector2): Vector2
		return p - ui.Window.AbsolutePosition
	end
	local function plugEnd(plug: Frame, side: number): Vector2
		-- the wire leaves from the inner edge of a plug
		local center = plug.AbsolutePosition + plug.AbsoluteSize / 2
		return toWindow(center + Vector2.new(side * plug.AbsoluteSize.X / 2, 0))
	end

	local function newLine(color: Color3): Frame
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.BorderSizePixel = 0
		line.BackgroundColor3 = color
		line.ZIndex = 2
		local edge = Instance.new("UIStroke") -- the brief's dark outline around the wire
		edge.Color = Palette.Outline
		edge.Thickness = 2
		edge.Parent = line
		line.Parent = ui.Wires
		return line
	end
	local function placeLine(line: Frame, a: Vector2, b: Vector2)
		local center, length, angle = WiresController.lineGeometry(a, b)
		line.Position = UDim2.fromOffset(center.X, center.Y)
		line.Size = UDim2.fromOffset(length, WIRE_WIDTH)
		line.Rotation = angle
	end

	local function stopDrag()
		if dragLine then
			dragLine:Destroy()
		end
		dragLine = nil
		dragging = nil
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		stopDrag()
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	local function open(leftColors: { string }, rightColors: { string })
		stopDrag()
		left, right, linked = leftColors, rightColors, {}
		ui.Wires:ClearAllChildren()
		for i, plug in ui.Left do
			plug.BackgroundColor3 = WiresController.COLORS[left[i]] or Palette.Concrete
		end
		for i, plug in ui.Right do
			plug.BackgroundColor3 = WiresController.COLORS[right[i]] or Palette.Concrete
		end
		panel = panelPart()
		ui.Gui.Enabled = true
		UserInputService.MouseIconEnabled = true
	end

	for i, plug in ui.Left do
		plug.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
				return
			end
			if linked[i] ~= nil or left[i] == nil then
				return
			end
			stopDrag()
			dragging = i
			local line = newLine(plug.BackgroundColor3)
			dragLine = line
			placeLine(line, plugEnd(plug, 1), toWindow(Vector2.new(input.Position.X, input.Position.Y)))
		end)
	end

	UserInputService.InputChanged:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if dragging and dragLine and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			placeLine(dragLine, plugEnd(ui.Left[dragging], 1), toWindow(Vector2.new(input.Position.X, input.Position.Y)))
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
			return
		end
		local from = dragging
		if from == nil or dragLine == nil then
			return
		end
		local boxes = {}
		for i, plug in ui.Right do
			boxes[i] = { Position = plug.AbsolutePosition, Size = plug.AbsoluteSize }
		end
		local to = WiresController.indexAt(Vector2.new(input.Position.X, input.Position.Y), boxes)
		local used = false
		for _, r in linked do
			if r == to then
				used = true
			end
		end
		if to ~= nil and not used and left[from] == right[to] then
			-- matching color: the wire stays; the server checks it again
			placeLine(dragLine, plugEnd(ui.Left[from], 1), plugEnd(ui.Right[to], -1))
			linked[from] = to
			dragLine = nil
			dragging = nil
			remote:FireServer("Connect", from, to)
			PanelKit.play(ui.Window, "Click")
		else
			if to ~= nil then
				PanelKit.flashError(ui.Window) -- dropped on the wrong plug: a spark
			end
			stopDrag() -- wrong color or dropped on nothing: the wire springs back
		end
	end)

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, leftColors: any, rightColors: any)
		if kind == "Open" and type(leftColors) == "table" and type(rightColors) == "table" then
			open(leftColors, rightColors)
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
		if panel and root and root:IsA("BasePart") then
			far = (panel.Position - root.Position).Magnitude > Config.Wires.UseRange + CLOSE_DISTANCE_EXTRA
		end
		if far then
			closeWindow(true)
		end
	end)
end

return WiresController
