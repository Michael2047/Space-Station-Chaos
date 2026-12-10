--!strict
-- Draws the day's tasks on the kitchenette corkboard (Rooms.Galley.Props.Corkboard, dressed
-- with the Corkboard Blender model: a wooden frame round the cork). On its SurfaceGui: a paper
-- strip with the day at the top and one paper note per task, pinned and a little crooked;
-- mandatory notes yellow, optional ones cream; a finished task gets a green DONE stamp and the
-- name of the player who did it. Which notes: Shared.TaskBoard. Colors: Shared.Palette.
-- DayServer calls draw whenever the tasks or their progress change; the notes are updated in
-- place, so the energy quota ticking up does not rebuild the board.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(ReplicatedStorage.Shared.Palette)
local TaskBoard = require(ReplicatedStorage.Shared.TaskBoard)

local TaskBoardServer = {}

TaskBoardServer.MANDATORY_COLOR = Palette.HazardYellow:Lerp(Palette.PaperCream, 0.35) -- yellow paper
TaskBoardServer.STAMP_COLOR = Palette.StatusGreen:Lerp(Palette.Outline, 0.3) -- green ink, readable on yellow
TaskBoardServer.PIN_COLOR = Palette.RustOrange
-- the cork inside the frame, as a share of the board face (the frame is ~0.35 studs wide)
TaskBoardServer.MARGIN = { X = 0.06, Y = 0.09 }

local PIXELS_PER_STUD = 100
local HEADER_HEIGHT = 0.15 -- share of the board's height
local GAP = 0.03 -- between the header and the notes
local MAX_NOTE_WIDTH = 0.26 -- a single note does not stretch over the whole board
local FILL = { X = 0.86, Y = 0.86 } -- share of its cell a note covers

local FONT_HAND = Font.fromEnum(Enum.Font.PermanentMarker)
local FONT_TITLE = Font.fromName("Sarpanch", Enum.FontWeight.Bold)
local FONT_NUM = Font.fromName("RobotoMono", Enum.FontWeight.Bold)

-- The child `name` of `parent`, made by `make` the first time.
local function ensure<T>(parent: Instance, name: string, make: () -> T): T
	local existing = parent:FindFirstChild(name)
	if existing then
		return (existing :: any) :: T
	end
	local made = make()
	local instance = (made :: any) :: Instance
	instance.Name = name
	instance.Parent = parent
	return made
end

local function outline(parent: GuiObject, thickness: number, color: Color3?)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Palette.Outline
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
end

local function label(font: Font, color: Color3, maxSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextColor3 = color
	l.TextScaled = true
	l.TextWrapped = true
	l.RichText = false -- player names are shown as they are
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize
	limit.Parent = l
	return l
end

-- size: the pin's diameter as a share of the parent's height
local function pin(parent: GuiObject, x: number, y: number, size: number)
	local p = Instance.new("Frame")
	p.Name = "Pin"
	p.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Position = UDim2.fromScale(x, y)
	p.Size = UDim2.fromScale(size, size)
	p.SizeConstraint = Enum.SizeConstraint.RelativeYY
	p.BackgroundColor3 = TaskBoardServer.PIN_COLOR
	p.ZIndex = 5
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = p
	outline(p, 2)
	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.Position = UDim2.fromScale(0.22, 0.18)
	shine.Size = UDim2.fromScale(0.3, 0.3)
	shine.BackgroundColor3 = Palette.PaperCream
	shine.BorderSizePixel = 0
	shine.ZIndex = 6
	local shineRound = Instance.new("UICorner")
	shineRound.CornerRadius = UDim.new(0.5, 0)
	shineRound.Parent = shine
	shine.Parent = p
	p.Parent = parent
end

-- The board's SurfaceGui (the one built in Studio, or a new one on the front), ready for notes:
-- the old plain text label is gone and the canvas has the part's own proportions.
function TaskBoardServer.setup(part: BasePart): SurfaceGui
	local gui = part:FindFirstChildOfClass("SurfaceGui")
	if gui == nil then
		local made = Instance.new("SurfaceGui")
		made.Name = "SurfaceGui"
		made.Face = Enum.NormalId.Front
		made.Parent = part
		gui = made
	end
	local surface = gui :: SurfaceGui
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = PIXELS_PER_STUD
	surface.LightInfluence = 0.4 -- readable in the dim kitchenette, still lit by the room
	for _, child in surface:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	return surface
end

local function makeHeader(): Frame
	local header = Instance.new("Frame")
	header.AnchorPoint = Vector2.new(0.5, 0.5)
	header.BackgroundColor3 = Palette.PaperCream
	header.Rotation = -1
	outline(header, 2)
	local text = label(FONT_TITLE, Palette.Outline, 60)
	text.Name = "HeaderText"
	text.Position = UDim2.fromScale(0.05, 0.12)
	text.Size = UDim2.fromScale(0.9, 0.82)
	text.Parent = header
	pin(header, 0.04, 0.2, 0.32)
	pin(header, 0.96, 0.2, 0.32)
	return header
end

-- the colour key in the top right corner: which notes are mandatory
local function makeLegend(): Frame
	local legend = Instance.new("Frame")
	legend.BackgroundTransparency = 1
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.Padding = UDim.new(0.08, 0)
	layout.Parent = legend
	for i, entry in { { "Mandatory", TaskBoardServer.MANDATORY_COLOR }, { "Optional", Palette.PaperCream } } do
		local row = Instance.new("Frame")
		row.Name = entry[1]
		row.LayoutOrder = i
		row.Size = UDim2.fromScale(1, 0.46)
		row.BackgroundTransparency = 1
		local swatch = Instance.new("Frame")
		swatch.Size = UDim2.fromScale(1, 1)
		swatch.SizeConstraint = Enum.SizeConstraint.RelativeYY
		swatch.BackgroundColor3 = entry[2] :: Color3
		outline(swatch, 1.5)
		swatch.Parent = row
		local text = label(FONT_TITLE, Palette.PaperCream, 30)
		text.AnchorPoint = Vector2.new(1, 0)
		text.Position = UDim2.fromScale(1, 0)
		text.Size = UDim2.fromScale(0.72, 1)
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.Text = (entry[1] :: string):upper()
		local stroke = Instance.new("UIStroke") -- dark rim: readable on the cork
		stroke.Color = Palette.Outline
		stroke.Thickness = 1.5
		stroke.Parent = text
		text.Parent = row
		row.Parent = legend
	end
	return legend
end

local function makeNote(): Frame
	local note = Instance.new("Frame")
	note.AnchorPoint = Vector2.new(0.5, 0.5)
	outline(note, 2)

	-- top to bottom: pin, title (0.14 - 0.58), progress or the DONE stamp, the name under it
	local title = label(FONT_HAND, Palette.Outline, 34)
	title.Name = "Title"
	title.Position = UDim2.fromScale(0.08, 0.14)
	title.Size = UDim2.fromScale(0.84, 0.44)
	title.Parent = note

	local progress = label(FONT_NUM, Palette.Graphite, 22)
	progress.Name = "Progress"
	progress.Position = UDim2.fromScale(0.08, 0.64)
	progress.Size = UDim2.fromScale(0.84, 0.16)
	progress.Parent = note

	local stamp = Instance.new("Frame")
	stamp.Name = "Stamp"
	stamp.AnchorPoint = Vector2.new(0.5, 0.5)
	stamp.Position = UDim2.fromScale(0.5, 0.72)
	stamp.Size = UDim2.fromScale(0.62, 0.2)
	stamp.Rotation = -8
	stamp.BackgroundTransparency = 1
	stamp.ZIndex = 3
	outline(stamp, 4, TaskBoardServer.STAMP_COLOR)
	local stampText = label(FONT_TITLE, TaskBoardServer.STAMP_COLOR, 44)
	stampText.Name = "StampText"
	stampText.Size = UDim2.fromScale(1, 1)
	stampText.Text = "DONE"
	stampText.ZIndex = 3
	stampText.Parent = stamp
	stamp.Parent = note

	local doneBy = label(FONT_HAND, TaskBoardServer.STAMP_COLOR, 22)
	doneBy.Name = "DoneBy"
	doneBy.Position = UDim2.fromScale(0.08, 0.84)
	doneBy.Size = UDim2.fromScale(0.84, 0.13)
	doneBy.ZIndex = 3
	doneBy.Parent = note

	pin(note, 0.5, 0.06, 0.12)
	return note
end

-- Draws the board for `day` (header, one note per task). Safe to call again and again: the
-- notes are reused, extra ones removed.
function TaskBoardServer.draw(gui: SurfaceGui, day: number, tasks: { TaskBoard.Task }, progress: { [string]: string }?)
	local m = TaskBoardServer.MARGIN

	local header = ensure(gui, "Header", makeHeader)
	header.Position = UDim2.fromScale(0.5, m.Y + HEADER_HEIGHT / 2)
	header.Size = UDim2.fromScale(0.5, HEADER_HEIGHT)
	local headerText = header:FindFirstChild("HeaderText") :: TextLabel
	headerText.Text = TaskBoard.headerText(day)

	local legend = ensure(gui, "Legend", makeLegend)
	legend.AnchorPoint = Vector2.new(1, 0)
	legend.Position = UDim2.fromScale(1 - m.X - 0.015, m.Y)
	legend.Size = UDim2.fromScale(0.19, HEADER_HEIGHT)

	local notes = TaskBoard.notes(tasks, progress)
	local folder = ensure(gui, "Notes", function()
		return Instance.new("Folder")
	end)

	local empty = ensure(gui, "Empty", function()
		local l = label(FONT_HAND, Palette.PaperCream, 48)
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromScale(0.5, 0.6)
		l.Size = UDim2.fromScale(0.6, 0.2)
		l.Text = "No tasks today"
		return l
	end)
	empty.Visible = #notes == 0

	-- the cork area below the header, split into a grid
	local top = m.Y + HEADER_HEIGHT + GAP
	local areaW, areaH = 1 - 2 * m.X, 1 - m.Y - top
	local cols, rows = TaskBoard.grid(#notes)
	local cellW, cellH = areaW / cols, areaH / rows
	local noteW = math.min(cellW * FILL.X, MAX_NOTE_WIDTH)
	local noteH = cellH * FILL.Y

	for i, data in notes do
		local note = ensure(folder, "Note" .. i, makeNote)
		local row = (i - 1) // cols
		local col = (i - 1) % cols
		local inRow = math.min(cols, #notes - row * cols)
		local rowWidth = inRow * cellW
		local x = 0.5 - rowWidth / 2 + (col + 0.5) * cellW -- each row centred
		local y = top + (row + 0.5) * cellH
		note.Position = UDim2.fromScale(x, y)
		note.Size = UDim2.fromScale(noteW, noteH)
		note.Rotation = TaskBoard.tilt(i)
		note.BackgroundColor3 = if data.Mandatory then TaskBoardServer.MANDATORY_COLOR else Palette.PaperCream

		local title = note:FindFirstChild("Title") :: TextLabel
		title.Text = data.Title
		title.TextTransparency = if data.Done then 0.35 else 0

		local progressLabel = note:FindFirstChild("Progress") :: TextLabel
		progressLabel.Text = data.Progress or ""
		progressLabel.Visible = data.Progress ~= nil and not data.Done

		local stamp = note:FindFirstChild("Stamp") :: Frame
		stamp.Visible = data.Done

		local doneBy = note:FindFirstChild("DoneBy") :: TextLabel
		doneBy.Text = TaskBoard.doneByText(data.DoneBy)
		doneBy.Visible = data.Done
	end
	for _, child in folder:GetChildren() do
		local index = tonumber(child.Name:match("^Note(%d+)$"))
		if index == nil or index > #notes then
			child:Destroy()
		end
	end
end

return TaskBoardServer
