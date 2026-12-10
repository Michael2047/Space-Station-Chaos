--!strict
-- The REACTOR NORMS poster (the reference picture of 2026-12-09): cream paper in a thick dark
-- outline, yellow / dark hazard bands at the top and bottom, the title in a plate over the top band,
-- a row per stat (pixel icon, "TEMP: below 600 °C", a green bar with a red zone and the limit over
-- the tick between them) and an "Outside the norm = WARN" plate with a warning sign over the bottom
-- band. Every red zone is the same width: at the right end for a maximum, at the left for a minimum
-- (fuel). The rows come from ReactorCheck.posterRows; ReactorCheckServer puts the poster up.
-- Drawn on a fixed 600 x 500 canvas (the poster part is 6 x 5 studs), so sizes below are pixels.

local Palette = require(script.Parent.Palette)
local PixelArt = require(script.Parent.PixelArt)

local NormsPoster = {}

export type Row = { Stat: string, Text: string, Limit: string?, Side: "Max" | "Min" }

local CANVAS = Vector2.new(600, 500)
local BORDER = 6 -- the dark outline round the paper
local BAND = 34 -- hazard band height
local STRIPE_CELL = 30 -- one diagonal stripe per cell
local ROWS_TOP = 78 -- where the first row starts (paper pixels)
local ROWS_BOTTOM = 418
local ROW_HEIGHT = 68 -- at most; more rows share ROWS_TOP..ROWS_BOTTOM
local ICON_X, ICON_PIXEL = 16, 4 -- a 16 x 16 icon = 64 px
local TEXT_X = 94
local BAR_Y, BAR_WIDTH, BAR_HEIGHT, BAR_EDGE = 38, 474, 22, 3
local LIGHT = 0.3 -- how much the room's light dims the poster (1 = fully): the paper stays cream
local RED_ZONE = 0.12 -- of the bar, the same on every row

local FONT_TITLE = Font.fromName("PressStart2P")
local FONT_TEXT = Font.fromName("Nunito", Enum.FontWeight.Heavy)
local FONT_SMALL = Font.fromName("Nunito", Enum.FontWeight.Bold)

NormsPoster.COLORS = table.freeze({
	k = Palette.Outline,
	w = Palette.PaperCream,
	r = Palette.AlarmRed,
	s = Palette.SteelGray,
	g = Palette.Graphite,
	y = Palette.HazardYellow,
})

-- 16 x 16 pixel icons, one per stat, and the footer's warning sign. Keys: NormsPoster.COLORS.
NormsPoster.ICONS = table.freeze({
	Temperature = table.freeze({ -- a thermometer with a scale
		"......kkkk......",
		".....kwwwwk.....",
		".....kwwwwk.rr..",
		".....kwrrwk.....",
		".....kwrrwk.rr..",
		".....kwrrwk.....",
		".....kwrrwk.rr..",
		".....kwrrwk.....",
		".....kwrrwk.rr..",
		".....kwrrwk.....",
		"....kkrrrrkk....",
		"...krrrrrrrrk...",
		"...krrwrrrrrk...",
		"...krrrrrrrrk...",
		"....krrrrrrk....",
		".....kkkkkk.....",
	}),
	Pressure = table.freeze({ -- a gauge with a red needle
		".....kkkkkk.....",
		"...kksssssskk...",
		"..kssswwwwsssk..",
		".ksswwkwwkwwssk.",
		".kswwwwwwwwrwsk.",
		"kswkwwwwwwrrwwsk",
		"kswwwwwwwrrwwwsk",
		"kswwwwwwrrwwwwsk",
		"kskwwwwkkwwwwksk",
		"kswwwwwkkwwwwwsk",
		"kswwwwwwwwwwwwsk",
		".kswwwwwwwwwwsk.",
		".kssswwwwwwsssk.",
		"..ksssggggsssk..",
		"...kksssssskk...",
		".....kkkkkk.....",
	}),
	Radiation = table.freeze({ -- a trefoil on a yellow disc (blades up-left, up-right and down)
		"......kkkk......",
		"....kkyyyykk....",
		"..kkyyyyyyyykk..",
		"..kykyyyyyykyk..",
		".kykkkyyyykkkyk.",
		".kykkkkyykkkkyk.",
		"kykkkkyyyykkkkyk",
		"kykkkkykkykkkkyk",
		"kyyyyyykkyyyyyyk",
		"kyyyyyyyyyyyyyyk",
		".kyyyyykkyyyyyk.",
		".kyyyykkkkyyyyk.",
		"..kyykkkkkkyyk..",
		"..kkyykkkkyykk..",
		"....kkyyyykk....",
		"......kkkk......",
	}),
	Fuel = table.freeze({ -- a fuel capsule lying across: steel caps, a yellow window
		"...........kk...",
		".........kksskk.",
		"........kkssssk.",
		".......kkssssssk",
		"......kkkssssssk",
		".....kkwwkssssk.",
		"....kkwwyyksskk.",
		"...kkwwyyyykkk..",
		"..kkkwyyyyykk...",
		".kksskyyyykk....",
		".ksssskyykk.....",
		"ksssssskkk......",
		"ksssssskk.......",
		".ksssskk........",
		".kksskk.........",
		"...kk...........",
	}),
	Power = table.freeze({ -- a lightning bolt
		".........kkkkk..",
		"........kyyyyk..",
		".......kyyyyk...",
		"......kyyyyk....",
		".....kyyyyk.....",
		"....kyyyyykkkk..",
		"...kyyyyyyyyyk..",
		"...kkkkkyyyyk...",
		".......kyyyk....",
		"......kyyyk.....",
		".....kyyyk......",
		"....kyyk........",
		"....kyk.........",
		"...kyk..........",
		"...kk...........",
		"................",
	}),
	Warning = table.freeze({ -- the footer's warning sign
		".......kk.......",
		"......kyyk......",
		"......kyyk......",
		".....kyyyyk.....",
		".....kykkyk.....",
		"....kyykkyyk....",
		"....kyykkyyk....",
		"...kyyykkyyyk...",
		"...kyyykkyyyk...",
		"..kyyyykkyyyyk..",
		"..kyyyyyyyyyyk..",
		".kyyyyykkyyyyyk.",
		".kyyyyykkyyyyyk.",
		"kyyyyyyyyyyyyyyk",
		"kkkkkkkkkkkkkkkk",
		"................",
	}),
})

-- The red part of a bar, as a scale of its width: the same width on every row.
function NormsPoster.zone(side: "Max" | "Min"): { From: number, Width: number }
	return { From = if side == "Min" then 0 else 1 - RED_ZONE, Width = RED_ZONE }
end

local function frame(parent: Instance, name: string, color: Color3, pos: UDim2, size: UDim2): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Position = pos
	f.Size = size
	f.Parent = parent
	return f
end

local function text(parent: Instance, name: string, value: string, font: Font, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = Palette.Outline
	l.Text = value
	l.Parent = parent
	return l
end

-- A plate of cream with a dark outline that grows with its content (the title, the footer).
local function plate(parent: Instance, name: string, y: number, height: number): Frame
	local p = frame(parent, name, Palette.PaperCream, UDim2.new(0.5, 0, 0, y), UDim2.fromOffset(0, height))
	p.AnchorPoint = Vector2.new(0.5, 0)
	p.AutomaticSize = Enum.AutomaticSize.X
	p.ZIndex = 3 -- over the hazard band
	local stroke = Instance.new("UIStroke")
	stroke.Color = Palette.Outline
	stroke.Thickness = 4
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = p
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = p
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 16)
	pad.PaddingRight = UDim.new(0, 16)
	pad.Parent = p
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = p
	return p
end

-- Yellow / dark diagonal stripes (like PanelKit's): cells whose colour steps half way along a
-- turned gradient. A dark line on the paper's side.
local function hazardBand(paper: Frame, name: string, y: number, width: number): Frame
	local band = frame(paper, name, Palette.Outline, UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, BAND))
	band.ClipsDescendants = true
	band.ZIndex = 2
	local stripes = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Palette.HazardYellow),
		ColorSequenceKeypoint.new(0.499, Palette.HazardYellow),
		ColorSequenceKeypoint.new(0.5, Palette.Outline),
		ColorSequenceKeypoint.new(1, Palette.Outline),
	})
	for i = 0, math.ceil(width / STRIPE_CELL) do
		local cell = frame(band, "Cell", Palette.PaperCream, UDim2.fromOffset(i * STRIPE_CELL, 0), UDim2.new(0, STRIPE_CELL, 1, 0))
		cell.ZIndex = 2
		local g = Instance.new("UIGradient")
		g.Color = stripes
		g.Rotation = 35
		g.Parent = cell
	end
	local lineY = if y == 0 then BAND - 4 else 0
	frame(band, "Edge", Palette.Outline, UDim2.fromOffset(0, lineY), UDim2.new(1, 0, 0, 4)).ZIndex = 2
	return band
end

local function drawRow(paper: Frame, index: number, row: Row, y: number, height: number)
	local holder = frame(paper, "Row" .. index, Palette.PaperCream, UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, height))
	holder.BackgroundTransparency = 1

	local grid = NormsPoster.ICONS[row.Stat]
	if grid then
		local icon = PixelArt.draw(grid, NormsPoster.COLORS, ICON_PIXEL)
		icon.Position = UDim2.fromOffset(ICON_X, math.floor((height - 16 * ICON_PIXEL) / 2))
		icon.Parent = holder
	end

	local label = text(holder, "Text", row.Text, FONT_TEXT, 29)
	label.Position = UDim2.fromOffset(TEXT_X, 2)
	label.Size = UDim2.fromOffset(BAR_WIDTH, 32)
	label.TextXAlignment = Enum.TextXAlignment.Left

	if row.Limit then
		local limit = text(holder, "Limit", row.Limit, FONT_SMALL, 21)
		limit.Position = UDim2.fromOffset(TEXT_X, 10)
		limit.Size = UDim2.fromOffset(BAR_WIDTH, 26)
		limit.TextXAlignment = Enum.TextXAlignment.Right
	end

	-- the bar: a dark edge, green, the red zone, a tick where they meet, a shade along the bottom
	local bar = frame(holder, "Bar", Palette.Outline, UDim2.fromOffset(TEXT_X, BAR_Y), UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT))
	local inner = frame(
		bar,
		"Inner",
		Palette.StatusGreen,
		UDim2.fromOffset(BAR_EDGE, BAR_EDGE),
		UDim2.new(1, -2 * BAR_EDGE, 1, -2 * BAR_EDGE)
	)
	inner.BackgroundTransparency = 1
	local zone = NormsPoster.zone(row.Side)
	local greenFrom = if row.Side == "Min" then zone.Width else 0
	frame(inner, "Green", Palette.StatusGreen, UDim2.fromScale(greenFrom, 0), UDim2.fromScale(1 - zone.Width, 1))
	frame(inner, "Red", Palette.AlarmRed, UDim2.fromScale(zone.From, 0), UDim2.fromScale(zone.Width, 1))
	local shade = frame(inner, "Shade", Palette.Outline, UDim2.new(0, 0, 1, -4), UDim2.new(1, 0, 0, 4))
	shade.BackgroundTransparency = 0.75
	local tickX = if row.Side == "Min" then zone.Width else zone.From
	local tick = frame(inner, "Tick", Palette.Outline, UDim2.new(tickX, 0, 0, -10), UDim2.new(0, 3, 1, 10))
	tick.AnchorPoint = Vector2.new(0.5, 0)
end

-- Draws the poster on the part's front face; a poster drawn before is replaced. Returns the gui.
function NormsPoster.build(part: BasePart, rows: { Row }): SurfaceGui
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceGui") then
			child:Destroy()
		end
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "NormsGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = CANVAS
	gui.LightInfluence = LIGHT

	local back = frame(gui, "Poster", Palette.Outline, UDim2.new(), UDim2.fromScale(1, 1))
	local paperWidth, paperHeight = CANVAS.X - 2 * BORDER, CANVAS.Y - 2 * BORDER
	local paper = frame(back, "Paper", Palette.PaperCream, UDim2.fromOffset(BORDER, BORDER), UDim2.fromOffset(paperWidth, paperHeight))
	paper.ClipsDescendants = true

	hazardBand(paper, "TopBand", 0, paperWidth)
	hazardBand(paper, "BottomBand", paperHeight - BAND, paperWidth)

	local titlePlate = plate(paper, "TitlePlate", 8, 58)
	local title = text(titlePlate, "Title", "REACTOR NORMS", FONT_TITLE, 28)
	title.AutomaticSize = Enum.AutomaticSize.X
	title.Size = UDim2.fromScale(0, 1)
	title.ZIndex = 3

	local height = math.min(ROW_HEIGHT, math.floor((ROWS_BOTTOM - ROWS_TOP) / math.max(#rows, 1)))
	for i, row in rows do
		drawRow(paper, i, row, ROWS_TOP + (i - 1) * height, height)
	end

	local footer = plate(paper, "Footer", paperHeight - BAND - 24, 48)
	local footerText = text(footer, "Text", "Outside the norm = WARN", FONT_TEXT, 26)
	footerText.AutomaticSize = Enum.AutomaticSize.X
	footerText.Size = UDim2.fromScale(0, 1)
	footerText.ZIndex = 3
	footerText.LayoutOrder = 1
	local sign = PixelArt.draw(NormsPoster.ICONS.Warning, NormsPoster.COLORS, 2)
	sign.Name = "Warning"
	sign.LayoutOrder = 2
	sign.ZIndex = 3
	for _, px in sign:GetChildren() do
		(px :: Frame).ZIndex = 3
	end
	sign.Parent = footer

	gui.Parent = part
	return gui
end

return NormsPoster
