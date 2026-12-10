--!strict
-- The big wall sign over each lobby pad and the number painted on the pad (simple design asked for on
-- 2026-12-06: big readable text). The sign: a huge number (or TUTORIAL) in the pad's color, a word
-- under it (PLAYERS / LEARN TO PLAY) and a status bar in the state color (Lobby.signView).
-- LobbyServer builds both on the server, so every player sees the same thing.

local Lobby = require(script.Parent.Lobby)
local Palette = require(script.Parent.Palette)

local LobbySign = {}

local FONT = Font.fromEnum(Enum.Font.GothamBlack) -- tall heavy capitals: readable across the hall
-- TextScaled stops at 100 px, so few pixels per stud = big letters in studs
local SIGN_PIXELS_PER_STUD = 24 -- a 7-stud sign: the number box is ~94 px = ~3.9 studs
local PAD_PIXELS_PER_STUD = 12 -- a 10-stud pad: the number box is 96 px = 8 studs

export type Ui = {
	Gui: SurfaceGui,
	Top: TextLabel,
	Bottom: TextLabel,
	Status: Frame,
	StatusText: TextLabel,
}

local function text(parent: Instance, name: string, pos: UDim2, size: UDim2, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.FontFace = FONT
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = ""
	l.Parent = parent
	return l
end

local function surface(part: BasePart, name: string, face: Enum.NormalId, pixelsPerStud: number): SurfaceGui
	for _, child in part:GetChildren() do -- an older sign gui (any name) goes
		if child:IsA("SurfaceGui") then
			child:Destroy()
		end
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	return gui
end

function LobbySign.build(sign: BasePart): Ui
	local gui = surface(sign, "LobbySign", Enum.NormalId.Front, SIGN_PIXELS_PER_STUD)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.fromScale(1, 1)
	body.BackgroundColor3 = Palette.Outline
	body.BorderSizePixel = 0
	body.Parent = gui

	local top = text(body, "Top", UDim2.fromScale(0.04, 0.02), UDim2.fromScale(0.92, 0.56), Palette.HazardYellow)
	local bottom = text(body, "Bottom", UDim2.fromScale(0.08, 0.57), UDim2.fromScale(0.84, 0.17), Palette.PaperCream)

	local status = Instance.new("Frame")
	status.Name = "Status"
	status.AnchorPoint = Vector2.new(0, 1)
	status.Position = UDim2.fromScale(0, 1)
	status.Size = UDim2.fromScale(1, 0.22)
	status.BackgroundColor3 = Palette.HazardYellow
	status.BorderSizePixel = 0
	status.Parent = body
	local statusText = text(status, "StatusText", UDim2.fromScale(0.05, 0.12), UDim2.fromScale(0.9, 0.76), Palette.Outline)

	gui.Parent = sign
	return { Gui = gui, Top = top, Bottom = bottom, Status = status, StatusText = statusText }
end

-- mode: the room's Mode ("Tutorial" is blue).
function LobbySign.show(ui: Ui, headline: Lobby.Headline, view: Lobby.SignView, mode: string?)
	ui.Top.Text = headline.Top
	ui.Bottom.Text = headline.Bottom
	ui.Top.TextColor3 = Lobby.stateColor("Waiting", mode)
	ui.StatusText.Text = view.Text
	ui.Status.BackgroundColor3 = Lobby.stateColor(view.State, mode)
end

-- The big number (or word) painted on the pad's top, dark on the pad color. Returns the label.
function LobbySign.paintPad(pad: BasePart, label: string): TextLabel
	local gui = surface(pad, "PadLabel", Enum.NormalId.Top, PAD_PIXELS_PER_STUD)
	local l = text(gui, "Label", UDim2.fromScale(0.1, 0.1), UDim2.fromScale(0.8, 0.8), Palette.Outline)
	l.Text = label
	gui.Parent = pad
	return l
end

return LobbySign
