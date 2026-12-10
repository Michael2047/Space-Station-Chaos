--!strict
-- The alarm plate right under the day timer: a solid coloured plate with a thick dark outline,
-- "▲ <text>", pulsing. The reactor alarm (red, ReactorAlarmController) and a fire (orange,
-- FireController) each have one while they last; Shared.AlertPlates stacks them. Numbers:
-- Config.AlertPlates (under the HUD and every window, so it never covers a mini game).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Palette = require(ReplicatedStorage.Shared.Palette)

export type Plate = { Gui: ScreenGui, Plate: Frame, Mark: TextLabel, Message: TextLabel }

local AlertPlate = {}

function AlertPlate.make(name: string, color: Color3): Plate
	local cfg = Config.AlertPlates
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- measured like the day timer (DayGui)
	gui.DisplayOrder = cfg.DisplayOrder
	gui.Enabled = false

	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.AnchorPoint = Vector2.new(0.5, 0)
	plate.Position = UDim2.new(0.5, 0, 0, cfg.Top)
	plate.Size = UDim2.fromOffset(0, cfg.Height)
	plate.AutomaticSize = Enum.AutomaticSize.X
	plate.BackgroundColor3 = color
	plate.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = plate
	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.Outline
	stroke.Thickness = 3
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = plate
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 16)
	padding.PaddingRight = UDim.new(0, 16)
	padding.Parent = plate
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 10)
	layout.Parent = plate

	local function text(labelName: string, order: number, value: string): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = labelName
		l.LayoutOrder = order
		l.AutomaticSize = Enum.AutomaticSize.X
		l.Size = UDim2.new(0, 0, 1, 0)
		l.BackgroundTransparency = 1
		l.Font = Enum.Font.FredokaOne
		l.TextSize = 24
		l.Text = value
		l.TextColor3 = Palette.PaperCream
		local outline = Instance.new("UIStroke")
		outline.Color = Palette.Outline
		outline.Thickness = 2
		outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		outline.Parent = l
		l.Parent = plate
		return l
	end
	local mark = text("Mark", 1, "▲")
	local message = text("Message", 2, "")
	return { Gui = gui, Plate = plate, Mark = mark, Message = message }
end

-- Shows the plate with this text at this height ("" hides it). p: the pulse 0..1, from `color`
-- towards `bright`; the triangle blinks with it.
function AlertPlate.show(plate: Plate, text: string, top: number, color: Color3, bright: Color3, p: number)
	local on = text ~= ""
	plate.Gui.Enabled = on
	if not on then
		return
	end
	plate.Message.Text = text
	plate.Plate.Position = UDim2.new(0.5, 0, 0, top)
	local k = math.clamp(p, 0, 1)
	plate.Plate.BackgroundColor3 = color:Lerp(bright, 0.45 * k)
	plate.Mark.TextTransparency = 0.5 * (1 - k)
end

return AlertPlate
