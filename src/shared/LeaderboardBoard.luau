--!strict
-- A records board on a lobby wall part (user, 2026-12-07: two boards side by side, ALL TIME and
-- THIS WEEK, top 10, the station panel look: dark steel, a yellow-black hazard stripe, a yellow
-- title). Built on the server (LobbyServer), so every player sees the same board.
-- Rows: #rank, avatar head shot, name, km from Earth (Shared.Leaderboard).

local Leaderboard = require(script.Parent.Leaderboard)
local Palette = require(script.Parent.Palette)

local LeaderboardBoard = {}

local PIXELS_PER_STUD = 40
local HEAVY = Font.fromEnum(Enum.Font.GothamBlack)
local BOLD = Font.fromEnum(Enum.Font.GothamBold)

export type RowUi = { Frame: Frame, Rank: TextLabel, Avatar: ImageLabel, Name: TextLabel, Distance: TextLabel }
export type Ui = { Gui: SurfaceGui, Title: TextLabel, Rows: { RowUi }, Empty: TextLabel }

local function text(parent: Instance, name: string, pos: UDim2, size: UDim2, color: Color3, font: Font): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.FontFace = font
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = ""
	l.Parent = parent
	return l
end

local function frame(parent: Instance, name: string, pos: UDim2, size: UDim2, color: Color3): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

-- yellow with dark slanted bars
local function hazardStripe(parent: Instance, pos: UDim2, size: UDim2)
	local bar = frame(parent, "Hazard", pos, size, Palette.HazardYellow)
	bar.ClipsDescendants = true
	for i = 0, 15 do
		local s = frame(bar, "Bar", UDim2.fromScale(i / 14 - 0.03, -0.5), UDim2.fromScale(0.03, 2), Palette.Outline)
		s.Rotation = 35
	end
end

function LeaderboardBoard.build(part: BasePart, title: string, count: number): Ui
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceGui") then
			child:Destroy()
		end
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "LeaderboardBoard"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS_PER_STUD
	gui.LightInfluence = 0

	local body = frame(gui, "Body", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Outline)
	local plate = frame(body, "Plate", UDim2.fromScale(0.02, 0.015), UDim2.fromScale(0.96, 0.97), Palette.PanelDark)
	hazardStripe(plate, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.035))
	text(plate, "Header", UDim2.fromScale(0.05, 0.05), UDim2.fromScale(0.9, 0.05), Palette.Muted, BOLD).Text = "BEST MISSIONS"
	local titleLabel = text(plate, "Title", UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.09), Palette.HazardYellow, HEAVY)
	titleLabel.Text = title

	local screen = frame(plate, "Screen", UDim2.fromScale(0.04, 0.21), UDim2.fromScale(0.92, 0.74), Palette.Screen)
	local rows: { RowUi } = {}
	local rowHeight = 1 / count
	for i = 1, count do
		local row = frame(screen, "Row" .. i, UDim2.fromScale(0, (i - 1) * rowHeight), UDim2.fromScale(1, rowHeight), if i % 2 == 0 then Palette.Screen else Palette.PanelDark)
		row.BackgroundTransparency = if i % 2 == 0 then 1 else 0.5
		local rank = text(row, "Rank", UDim2.fromScale(0.02, 0.18), UDim2.fromScale(0.13, 0.64), if i <= 3 then Palette.HazardYellow else Palette.SteelGray, HEAVY)
		rank.TextXAlignment = Enum.TextXAlignment.Left
		local avatar = Instance.new("ImageLabel")
		avatar.Name = "Avatar"
		avatar.BackgroundColor3 = Palette.Graphite
		avatar.BorderSizePixel = 0
		avatar.Position = UDim2.fromScale(0.16, 0.1)
		avatar.Size = UDim2.fromScale(0.1, 0.8)
		avatar.Parent = row
		local aspect = Instance.new("UIAspectRatioConstraint")
		aspect.Parent = avatar
		local name = text(row, "Name", UDim2.fromScale(0.28, 0.2), UDim2.fromScale(0.44, 0.6), Palette.PaperCream, BOLD)
		name.TextXAlignment = Enum.TextXAlignment.Left
		local distanceLabel = text(row, "Distance", UDim2.fromScale(0.73, 0.2), UDim2.fromScale(0.25, 0.6), Palette.StatusGreen, HEAVY)
		distanceLabel.TextXAlignment = Enum.TextXAlignment.Right
		row.Visible = false
		rows[i] = { Frame = row, Rank = rank, Avatar = avatar, Name = name, Distance = distanceLabel }
	end
	local empty = text(screen, "Empty", UDim2.fromScale(0.1, 0.42), UDim2.fromScale(0.8, 0.1), Palette.Muted, BOLD)
	empty.Text = "NO RECORDS YET"

	gui.Parent = part
	return { Gui = gui, Title = titleLabel, Rows = rows, Empty = empty }
end

-- The two board parts on the lobby map (Workspace.Lobby.Leaderboards.AllTime / .Week).
function LeaderboardBoard.find(folder: Instance?): { AllTime: BasePart?, Week: BasePart? }
	local found = {}
	for _, key in { "AllTime", "Week" } do
		local p = folder and folder:FindFirstChild(key)
		if p and p:IsA("BasePart") then
			found[key] = p
		end
	end
	return found :: any
end

function LeaderboardBoard.draw(ui: Ui, rows: { Leaderboard.Row }, names: { [number]: string })
	for i, r in ui.Rows do
		local row = rows[i]
		r.Frame.Visible = row ~= nil
		if row then
			r.Rank.Text = "#" .. row.Rank
			r.Avatar.Image = Leaderboard.avatar(row.UserId)
			r.Name.Text = names[row.UserId] or ("Player " .. row.UserId)
			r.Distance.Text = Leaderboard.distanceText(row.Km)
		end
	end
	ui.Empty.Visible = #rows == 0
end

return LeaderboardBoard
