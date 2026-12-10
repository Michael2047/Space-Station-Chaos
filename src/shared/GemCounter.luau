--!strict
-- The lobby's gem counter (user, 2026-12-09), top right corner, only in the lobby place (its client
-- builds it; the station has none). It looks like the station's team money plate (HudKit): a steel
-- plate with a darker screen, a round badge over its left end holding the gem picture
-- (Config.Gems.Image, art/gems/Gem.png), the GEMS tag and the number.
-- It decides nothing: LobbyServer reads the save and sets the player's "Gems" attribute; bind shows it.
-- In shared so the station's test runner can test it.

local Config = require(script.Parent.Config)
local Hud = require(script.Parent.Hud)
local Palette = require(script.Parent.Palette)

local GemCounter = {}

local WIDTH = 200 -- the plate's least width (a long number widens it)
local HEIGHT = 64
local BADGE = 80 -- sticks out above and below the plate
local NUMBER_FONT = Enum.Font.FredokaOne

export type Ui = {
	Gui: ScreenGui,
	Plate: Frame,
	Icon: ImageLabel,
	Tag: TextLabel,
	Amount: TextLabel,
	Scale: UIScale,
}

-- "1,234": whole, never below 0; junk shows 0.
function GemCounter.text(gems: any): string
	if type(gems) ~= "number" or gems ~= gems or gems == math.huge or gems < 0 then
		return "0"
	end
	local digits = tostring(math.floor(gems))
	local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local object = Instance.new(className)
	for key, value in props do
		(object :: any)[key] = value
	end
	if parent then
		object.Parent = parent
	end
	return object
end

local function outline(parent: Instance, thickness: number)
	new("UIStroke", { Color = Palette.Outline, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

local function shade(parent: Instance, dark: number)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(dark, dark, dark)) }, parent)
end

local function label(name: string, text: string, size: number, font: Enum.Font, color: Color3, parent: Instance, stroke: number): TextLabel
	local l = new("TextLabel", {
		Name = name,
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size,
		Font = font,
		TextColor3 = color,
		ZIndex = 2,
	}, parent)
	new("UIStroke", { Color = Palette.Outline, Thickness = stroke, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, l)
	return l
end

function GemCounter.makeGui(): Ui
	local gui = new("ScreenGui", {
		Name = "GemGui",
		ResetOnSpawn = false,
		Enabled = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	-- a steel plate with a darker screen set into it, the round badge over its left end
	local plate = new("Frame", {
		Name = "Plate",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 20),
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Palette.PanelDark,
	}, gui)
	new("UICorner", { CornerRadius = UDim.new(0, 16) }, plate)
	outline(plate, 3)
	shade(plate, 0.75)
	new("UIPadding", { PaddingRight = UDim.new(0, 22) }, plate)
	local scale = new("UIScale", { Name = "Scale" }, plate)
	local screen = new("Frame", {
		Name = "Screen",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, BADGE / 2, 0.5, 0),
		Size = UDim2.new(1, -BADGE / 2 - 6, 1, -12),
		BackgroundColor3 = Palette.Screen,
		BackgroundTransparency = 0.25,
	}, plate)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, screen)

	local badge = new("Frame", {
		Name = "Badge",
		Position = UDim2.fromOffset(-8, (HEIGHT - BADGE) / 2),
		Size = UDim2.fromOffset(BADGE, BADGE),
		BackgroundColor3 = Palette.Graphite,
		ZIndex = 2,
	}, plate)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, badge)
	outline(badge, 3)
	shade(badge, 0.7)
	local well = new("Frame", {
		Name = "Well",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(BADGE - 14, BADGE - 14),
		BackgroundColor3 = Palette.Screen,
		ZIndex = 3,
	}, badge)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, well)
	outline(well, 2)
	local icon = new("ImageLabel", {
		Name = "Gem",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.05, 1.05), -- the picture has room round the gem for its glow
		BackgroundTransparency = 1,
		Image = Config.Gems.Image,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 4,
	}, well)

	local tag = label("Tag", "GEMS", 12, Enum.Font.GothamBlack, Palette.PaperCream, plate, 1.5)
	tag.AnchorPoint = Vector2.new(1, 0)
	tag.Position = UDim2.new(1, 8, 0, 10)
	tag.Size = UDim2.fromOffset(40, 14)
	tag.TextXAlignment = Enum.TextXAlignment.Right

	local amount = label("Amount", "0", 40, NUMBER_FONT, Palette.ToxicLime, plate, 3)
	amount.AnchorPoint = Vector2.new(0, 0.5)
	amount.Position = UDim2.new(0, -8 + BADGE + 14, 0.5, 4)
	amount.Size = UDim2.fromOffset(0, 44)
	amount.AutomaticSize = Enum.AutomaticSize.X
	amount.TextXAlignment = Enum.TextXAlignment.Left

	return { Gui = gui, Plate = plate, Icon = icon, Tag = tag, Amount = amount, Scale = scale }
end

-- Shows `holder`'s (the player's) "Gems" attribute and every change of it; hidden until it is set.
function GemCounter.bind(ui: Ui, holder: Instance): RBXScriptConnection
	local function refresh()
		local gems = holder:GetAttribute("Gems")
		ui.Gui.Enabled = gems ~= nil
		ui.Amount.Text = GemCounter.text(gems)
	end
	refresh()
	return holder:GetAttributeChangedSignal("Gems"):Connect(refresh)
end

-- Keeps the counter's size in step with the station HUD on small screens (Config.Hud).
function GemCounter.autoScale(ui: Ui, camera: Camera)
	local function update()
		ui.Scale.Scale = Hud.scale(camera.ViewportSize.Y, Config.Hud)
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	update()
end

return GemCounter
