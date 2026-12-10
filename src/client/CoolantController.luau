--!strict
-- Client side of the coolant minigame (CoolantServer): a window with three water containers standing
-- on a rusty console in front of the basement pipes. Each container is a glass tube with a metal cap
-- and foot; the water comes in whole divisions (marks on the glass) and a bold line shows the level
-- every container needs: yellow, green once that container holds it. Click a container: it is
-- outlined and lifted. Click another one: the first flies over it, tilts and pours one division (a
-- stream and a splash, both levels move), then flies back. Clicking the lifted one again puts it
-- back. The client only names the two containers (CoolantEvent "Pour"): the server pours and judges;
-- its levels always win over what the window shows. Timings: Config.Coolant.Pour.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local CoolantPuzzle = require(ReplicatedStorage.Shared.CoolantPuzzle)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

-- The sizes below come from a layout: a computer one and a compact one that shows at full size on
-- a phone (user, 2026-12-08: the whole window on screen; PhoneWindows_Test). makeGui picks it;
-- the pour animation uses the same numbers.
local LAYOUTS = {
	Computer = {
		Window = Vector2.new(560, 500),
		Tube = Vector2.new(96, 230), -- a whole container: cap + glass + foot
		Cap = 28, -- the metal cap with its neck, above the glass
		Base = 16, -- the metal foot under the glass
		Gap = 64, -- pixels between containers
		AreaTop = PanelKit.TOP + 8, -- the play area (window pixels)
		AreaH = 360,
		TubeTop = 70, -- from the area's top: room for the pipes and for the tilted container
		LabelGap = 10, -- the level label under a container
	},
	Phone = {
		Window = Vector2.new(520, 264),
		Tube = Vector2.new(84, 120),
		Cap = 22,
		Base = 12,
		Gap = 56,
		AreaTop = PanelKit.TOP + 4,
		AreaH = 192,
		TubeTop = 36,
		LabelGap = 6,
	},
}

local WINDOW: Vector2, TUBE: Vector2, CAP_H: number, BASE_H: number, GLASS: Vector2
local TUBE_GAP: number, AREA_TOP: number, AREA_H: number, TUBE_TOP: number, LABEL_GAP: number
local function useLayout(L: typeof(LAYOUTS.Computer))
	WINDOW, TUBE, CAP_H, BASE_H, TUBE_GAP = L.Window, L.Tube, L.Cap, L.Base, L.Gap
	GLASS = Vector2.new(TUBE.X - 16, TUBE.Y - CAP_H - BASE_H)
	AREA_TOP, AREA_H = L.AreaTop, L.AreaH
	TUBE_TOP = AREA_TOP + L.TubeTop
	LABEL_GAP = L.LabelGap
end
useLayout(LAYOUTS.Computer)
local LIFT = 14 -- pixels a selected container goes up
local SOLVED_SHOW = 1.2 -- seconds the window shows the win before it closes
local STREAM_WIDTH = 8
local TILT = 62 -- degrees a container leans while it pours
local MOUTH_SIDE = 12 -- the pouring mouth sits this far off the other container's middle ...
local MOUTH_ABOVE = 22 -- ... and this far above its top
local SPLASH_DROPS = 5
local TUBE_Z = 2
local LABEL_Z = 3
local POURING_Z = 5 -- the flying container goes over the others and the labels
local STREAM_Z = 9
local SPLASH_Z = 10

local STEEL_LIGHT = Color3.fromHex("C3CAD3")

local CoolantController = {}

export type Tube = {
	Frame: Frame,
	Glass: Frame,
	Water: Frame,
	Target: Frame,
	Marks: { Frame },
	Outline: UIStroke,
	Label: TextLabel,
	RestX: number,
	RestY: number,
}
export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Title: TextLabel,
	Close: TextButton,
	Stream: Frame, -- the water running from one container into another during a pour
	Splash: Frame, -- holds the drops of a pour's splash
	Tubes: { Tube },
	PourId: number, -- changes when a pour starts or is stopped: an old pour stops moving things
}
export type PickAction = "Select" | "Pour" | "Cancel"
export type PourTiming = { FlySeconds: number, PourSeconds: number, ReturnSeconds: number }

function CoolantController.isPress(kind: Enum.UserInputType): boolean
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

-- What a click on container `clicked` does, with `selected` lifted already (nil = none).
-- Returns the action and the container that is selected afterwards.
function CoolantController.pick(selected: number?, clicked: number): (PickAction, number?)
	if selected == nil then
		return "Select", clicked
	elseif selected == clicked then
		return "Cancel", nil
	end
	return "Pour", nil
end

-- The target line's color: green once the container holds the target, yellow before that.
function CoolantController.lineColor(level: number, target: number): Color3
	if type(level) == "number" and level == target then
		return Palette.StatusGreen
	end
	return Palette.HazardYellow
end

-- Where a pouring container goes (window pixels): its centre and its rotation (degrees, clockwise).
-- It comes from fromX (its centre), leans toward toX (the other one's centre) and puts its mouth (the
-- middle of its top edge) just above the other one's top (toTopY), so the stream falls inside.
function CoolantController.pourPose(fromX: number, toX: number, toTopY: number, height: number): (Vector2, number)
	local side = if toX >= fromX then 1 else -1
	local rotation = side * TILT
	local r = math.rad(rotation)
	local mouth = Vector2.new(toX - side * MOUTH_SIDE, toTopY - MOUTH_ABOVE)
	local center = Vector2.new(mouth.X - height / 2 * math.sin(r), mouth.Y + height / 2 * math.cos(r))
	return center, rotation
end

----------------------------------------------------------------- building the window

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or Palette.Outline
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

-- A plain frame (scenery or a container part): never takes clicks.
local function box(parent: Instance, name: string, pos: UDim2, size: UDim2, color: Color3, z: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Active = false
	f.ZIndex = z or 1
	f.Parent = parent
	return f
end

-- Rounded steel shading across a part: light in the middle, dark at the edges. rotation 0 shades
-- left to right (an upright pipe), 90 top to bottom (a lying one).
local function steel(f: Frame, rotation: number)
	f.BackgroundColor3 = Palette.PaperCream -- painted by the gradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Palette.Graphite),
		ColorSequenceKeypoint.new(0.35, STEEL_LIGHT),
		ColorSequenceKeypoint.new(1, Palette.SteelGray),
	})
	g.Rotation = rotation
	g.Parent = f
end

-- A pipe from (x, y), w x h pixels, shaded across its thickness, with an outline.
local function pipe(parent: Instance, name: string, x: number, y: number, w: number, h: number): Frame
	local p = box(parent, name, UDim2.fromOffset(x, y), UDim2.fromOffset(w, h), Palette.SteelGray)
	steel(p, if h >= w then 0 else 90)
	stroke(p, 2)
	return p
end

-- A bolted ring around a pipe (a little wider than the pipe), centred on (cx, cy).
local function flange(parent: Instance, cx: number, cy: number, w: number, h: number)
	local f = box(parent, "Flange", UDim2.fromOffset(cx - w / 2, cy - h / 2), UDim2.fromOffset(w, h), Palette.Graphite, 2)
	corner(f, UDim.new(0, 2))
	stroke(f, 2)
end

-- A rounded elbow joint centred on (cx, cy).
local function elbow(parent: Instance, cx: number, cy: number, size: number)
	local e = box(parent, "Elbow", UDim2.fromOffset(cx - size / 2, cy - size / 2), UDim2.fromOffset(size, size), Palette.SteelGray, 2)
	steel(e, 45)
	corner(e, UDim.new(0, 8))
	stroke(e, 2)
end

-- A red hand wheel centred on (cx, cy).
local function valve(parent: Instance, cx: number, cy: number)
	local size = 40
	local wheel = box(parent, "Valve", UDim2.fromOffset(cx - size / 2, cy - size / 2), UDim2.fromOffset(size, size), Palette.AlarmRed, 3)
	wheel.BackgroundTransparency = 1
	corner(wheel, UDim.new(0.5, 0))
	stroke(wheel, 5, Palette.AlarmRed)
	for i, rot in { 0, 90 } do
		local spoke = box(wheel, "Spoke" .. i, UDim2.fromScale(0.5, 0.5), UDim2.new(1, -4, 0, 4), Palette.AlarmRed, 3)
		spoke.AnchorPoint = Vector2.new(0.5, 0.5)
		spoke.Rotation = rot + 45
	end
	local hub = box(wheel, "Hub", UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(12, 12), Palette.Outline, 4)
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	corner(hub, UDim.new(0.5, 0))
end

-- The basement behind the containers (area pixels): a header pipe along the top with drops between
-- the containers, a valve, and the rusty console with a socket under every container and a dark
-- plate for the level labels. slots: each container's centre x; consoleTop: the console's top y.
local function makeBackdrop(area: Frame, slots: { number }, consoleTop: number)
	local w = area.Size.X.Offset
	local backdrop = box(area, "Backdrop", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Screen)
	backdrop.BackgroundTransparency = 1

	-- wall panels: faint seams
	for i = 1, 3 do
		local seam = box(backdrop, "Seam", UDim2.fromOffset(i * w / 4, 0), UDim2.new(0, 2, 1, 0), Palette.Graphite)
		seam.BackgroundTransparency = 0.6
	end

	local pipes = box(backdrop, "Pipes", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Screen)
	pipes.BackgroundTransparency = 1
	local header = 26 -- the header pipe's middle
	pipe(pipes, "Header", -4, header - 9, w + 8, 18)
	-- drops between the containers down behind the console, and one at each side
	local drops = { 22, (slots[1] + slots[2]) / 2, (slots[2] + slots[3]) / 2, w - 22 }
	for i, x in drops do
		local bottom = if i == 1 or i == #drops then consoleTop + 4 else consoleTop - 60
		pipe(pipes, "Drop" .. i, x - 8, header, 16, bottom - header)
		elbow(pipes, x, header, 26)
		flange(pipes, x, header + 46, 24, 8)
		if i ~= 1 and i ~= #drops then
			flange(pipes, x, bottom, 26, 10) -- an open nozzle end over the console
		end
	end
	valve(pipes, drops[3], header + 90)

	-- the console the containers stand on
	local console = box(backdrop, "Console", UDim2.fromOffset(8, consoleTop), UDim2.fromOffset(w - 16, AREA_H - consoleTop + 6), Palette.Concrete, 4)
	corner(console, UDim.new(0, 6))
	stroke(console, 3)
	local grime = Instance.new("UIGradient")
	grime.Color = ColorSequence.new(Color3.fromHex("FFFFFF"), Color3.fromHex("8C8577"))
	grime.Rotation = 90
	grime.Parent = console
	local lip = box(console, "Lip", UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 8), Palette.SteelGray, 4)
	corner(lip, UDim.new(0, 4))
	-- rust spots
	for i, spot in { { 0.08, 0.55, 40, 14 }, { 0.3, 0.8, 26, 10 }, { 0.62, 0.6, 34, 12 }, { 0.86, 0.85, 22, 9 }, { 0.47, 0.25, 18, 8 } } do
		local rust = box(console, "Rust" .. i, UDim2.new(spot[1], 0, spot[2], 0), UDim2.fromOffset(spot[3], spot[4]), Palette.RustOrange, 5)
		rust.BackgroundTransparency = 0.55
		corner(rust, UDim.new(0.5, 0))
	end
	-- a dark socket under every container (seen while one is away pouring)
	local sockets = box(console, "Sockets", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Screen, 5)
	sockets.BackgroundTransparency = 1
	for i, x in slots do
		local socket = box(sockets, "Socket" .. i, UDim2.fromOffset(x - 8 - TUBE.X / 2 + 4, 6), UDim2.fromOffset(TUBE.X - 8, 16), Palette.Outline, 5)
		corner(socket, UDim.new(0, 6))
	end
	-- the plate the level labels sit on
	local plate = box(console, "Plate", UDim2.fromOffset(16, 34), UDim2.new(1, -32, 0, 34), Palette.Screen, 5)
	corner(plate, UDim.new(0, 4))
	stroke(plate, 2)
	-- screws in the corners and two knobs at the bottom
	for i, spot in { { 0, 14 }, { 1, 14 }, { 0, 74 }, { 1, 74 } } do
		local screw = box(console, "Screw" .. i, UDim2.new(spot[1], if spot[1] == 0 then 6 else -14, 0, spot[2]), UDim2.fromOffset(8, 8), Palette.SteelGray, 6)
		corner(screw, UDim.new(0.5, 0))
		stroke(screw, 1)
	end
	for i, x in { 0.3, 0.7 } do
		local knob = box(console, "Knob" .. i, UDim2.new(x, -10, 0, 74), UDim2.fromOffset(20, 12), Palette.Graphite, 6)
		corner(knob, UDim.new(0.5, 0))
		stroke(knob, 2)
	end
end

-- One container at (x, y) in the window: cap with neck on top, the glass with water, marks and the
-- target line, a metal foot. The frame itself is see-through and takes the clicks.
local function makeTube(window: Frame, i: number, x: number, y: number, divisions: number): Tube
	local frame = Instance.new("Frame")
	frame.Name = "Container" .. i
	frame.Position = UDim2.fromOffset(x, y)
	frame.Size = UDim2.fromOffset(TUBE.X, TUBE.Y)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.ZIndex = TUBE_Z
	frame.Parent = window

	local glass = box(frame, "Glass", UDim2.fromOffset((TUBE.X - GLASS.X) / 2, CAP_H), UDim2.fromOffset(GLASS.X, GLASS.Y), Palette.Outline, 2)
	glass.BackgroundTransparency = 0.35
	corner(glass, UDim.new(0, 6))
	-- the selection outline (one UIStroke per object: the glass edge is on Rim)
	local outline = stroke(glass, 4, Palette.HazardYellow)
	outline.Enabled = false

	local water = box(glass, "Water", UDim2.fromScale(0, 1), UDim2.fromScale(1, 0), Palette.PaperCream, 3)
	water.AnchorPoint = Vector2.new(0, 1)
	local waterShade = Instance.new("UIGradient")
	waterShade.Color = ColorSequence.new(Palette.CoreGlow, Palette.ReactorBlue)
	waterShade.Rotation = 90
	waterShade.Parent = water
	corner(water, UDim.new(0, 6))

	-- a thin mark between each two divisions, from the bottom up
	local marks: { Frame } = {}
	for d = 1, divisions - 1 do
		local mark = box(glass, "Mark" .. d, UDim2.fromScale(0, 1 - d / divisions), UDim2.new(1, 0, 0, 2), Palette.PaperCream, 4)
		mark.AnchorPoint = Vector2.new(0, 0.5)
		mark.BackgroundTransparency = 0.6
		marks[d] = mark
	end

	-- the shine on the glass
	local shine = box(glass, "Shine", UDim2.fromOffset(8, 8), UDim2.new(0, 8, 1, -16), Palette.PaperCream, 5)
	shine.BackgroundTransparency = 0.75
	corner(shine, UDim.new(0.5, 0))

	-- the level this container needs: a bold line with a dark edge, wider than the glass
	local target = box(glass, "TargetLine", UDim2.new(0.5, 0, 0.5, 0), UDim2.new(1, 28, 0, 6), Palette.HazardYellow, 6)
	target.AnchorPoint = Vector2.new(0.5, 0.5)
	stroke(target, 2)

	local rim = box(glass, "Rim", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Outline, 7)
	rim.BackgroundTransparency = 1
	corner(rim, UDim.new(0, 6))
	stroke(rim, 3)

	-- the cap: a wide collar on the glass and a neck with a dark mouth on top
	local cap = box(frame, "Cap", UDim2.fromOffset(0, 0), UDim2.fromOffset(TUBE.X, CAP_H), Palette.SteelGray, 8)
	cap.BackgroundTransparency = 1
	local collar = box(cap, "Collar", UDim2.fromOffset(2, 10), UDim2.fromOffset(TUBE.X - 4, CAP_H - 8), Palette.SteelGray, 8)
	steel(collar, 0)
	corner(collar, UDim.new(0, 4))
	stroke(collar, 3)
	local neck = box(cap, "Neck", UDim2.fromOffset(TUBE.X / 2 - 20, 0), UDim2.fromOffset(40, 14), Palette.SteelGray, 9)
	steel(neck, 0)
	corner(neck, UDim.new(0, 3))
	stroke(neck, 3)
	local mouth = box(neck, "Mouth", UDim2.new(0.5, 0, 0, 3), UDim2.new(1, -14, 0, 5), Palette.Outline, 10)
	mouth.AnchorPoint = Vector2.new(0.5, 0)
	corner(mouth, UDim.new(0.5, 0))

	-- the foot
	local base = box(frame, "Base", UDim2.fromOffset(0, TUBE.Y - BASE_H), UDim2.fromOffset(TUBE.X, BASE_H), Palette.SteelGray, 8)
	steel(base, 0)
	corner(base, UDim.new(0, 4))
	stroke(base, 3)

	-- the level label stays on the console's plate (a window child: it does not fly with the glass)
	local label = Instance.new("TextLabel")
	label.Name = "Level" .. i
	label.Position = UDim2.fromOffset(x, y + TUBE.Y + LABEL_GAP)
	label.Size = UDim2.fromOffset(TUBE.X, 26)
	label.BackgroundTransparency = 1
	label.TextSize = 18
	label.ZIndex = LABEL_Z
	PanelKit.text(label, "num")
	label.Text = CoolantPuzzle.levelText(0, divisions)
	label.Parent = window

	return {
		Frame = frame,
		Glass = glass,
		Water = water,
		Target = target,
		Marks = marks,
		Outline = outline,
		Label = label,
		RestX = x,
		RestY = y,
	}
end

-- Builds the (hidden) window with `count` containers of `divisions` each. The close button is
-- Modal: while the window is open it frees the mouse, which is otherwise locked in first person.
function CoolantController.makeGui(count: number, divisions: number): Ui
	useLayout(if GameWindow.onPhone() then LAYOUTS.Phone else LAYOUTS.Computer)
	local panel = PanelKit.makeWindow({ GuiName = "CoolantGui", Size = WINDOW, Title = "Coolant balance", Tag = "CL-LOOP B2" })
	local gui, window, title, close = panel.Gui, panel.Window, panel.Title, panel.Close
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- a container's parts move and layer together

	local width = count * TUBE.X + (count - 1) * TUBE_GAP
	local left = (WINDOW.X - width) / 2

	-- the play area behind the containers
	local area = Instance.new("Frame")
	area.Name = "Screen"
	area.Position = UDim2.fromOffset(16, AREA_TOP)
	area.Size = UDim2.fromOffset(WINDOW.X - 32, AREA_H)
	area.ZIndex = 1
	area.ClipsDescendants = true
	PanelKit.screen(area)
	area.Parent = window

	local slots = {}
	for i = 1, count do
		slots[i] = left + (i - 1) * (TUBE.X + TUBE_GAP) + TUBE.X / 2 - area.Position.X.Offset
	end
	local consoleTop = TUBE_TOP + TUBE.Y - BASE_H - 14 - AREA_TOP
	makeBackdrop(area, slots, consoleTop)

	local stream = box(window, "Stream", UDim2.fromOffset(0, 0), UDim2.fromOffset(STREAM_WIDTH, 0), Palette.CoreGlow, STREAM_Z)
	stream.AnchorPoint = Vector2.new(0.5, 0)
	stream.Visible = false
	corner(stream, UDim.new(0.5, 0))
	local streamShade = Instance.new("UIGradient")
	streamShade.Color = ColorSequence.new(Palette.CoreGlow, Palette.ReactorBlue)
	streamShade.Rotation = 0
	streamShade.Parent = stream
	stream.BackgroundColor3 = Palette.PaperCream

	local splash = box(window, "Splash", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Palette.Screen, SPLASH_Z)
	splash.BackgroundTransparency = 1

	local tubes: { Tube } = {}
	for i = 1, count do
		tubes[i] = makeTube(window, i, left + (i - 1) * (TUBE.X + TUBE_GAP), TUBE_TOP, divisions)
	end

	return { Gui = gui, Window = window, Title = title, Close = close, Stream = stream, Splash = splash, Tubes = tubes, PourId = 0 }
end

local function share(level: number, divisions: number): number
	if type(level) ~= "number" or level ~= level or divisions <= 0 then
		return 0
	end
	return math.clamp(level / divisions, 0, 1)
end

-- Fills each container to its divisions, puts every target line at `target` and paints it green
-- where the container holds the target.
function CoolantController.showLevels(ui: Ui, levels: { number }, target: number, divisions: number)
	for i, tube in ui.Tubes do
		local level = levels[i] or 0
		tube.Water.Size = UDim2.fromScale(1, share(level, divisions))
		tube.Target.Position = UDim2.new(0.5, 0, 1 - share(target, divisions), 0)
		tube.Target.BackgroundColor3 = CoolantController.lineColor(level, target)
		local shown = if level == level then math.clamp(level, 0, divisions) else 0
		tube.Label.Text = CoolantPuzzle.levelText(shown, divisions)
	end
end

-- Outlines and lifts a container (selected), or puts it back.
function CoolantController.setLifted(ui: Ui, index: number, lifted: boolean)
	local tube = ui.Tubes[index]
	if tube == nil then
		return
	end
	tube.Outline.Enabled = lifted
	tube.Frame.Position = UDim2.fromOffset(tube.RestX, if lifted then tube.RestY - LIFT else tube.RestY)
end

----------------------------------------------------------------- the pour

local function easeOut(a: number): number
	return 1 - (1 - a) * (1 - a)
end

local function easeInOut(a: number): number
	return if a < 0.5 then 2 * a * a else 1 - (-2 * a + 2) ^ 2 / 2
end

-- Runs step(0..1) over `seconds`, one step a frame; false when the pour was stopped meanwhile.
local function phase(ui: Ui, id: number, seconds: number, step: (number) -> ()): boolean
	local t = 0
	while t < seconds do
		t += task.wait()
		if ui.PourId ~= id then
			return false
		end
		step(math.min(t / seconds, 1))
	end
	if ui.PourId ~= id then
		return false
	end
	step(1)
	return true
end

local function clearSplash(ui: Ui)
	for _, drop in ui.Splash:GetChildren() do
		drop:Destroy()
	end
end

-- Stops a pour on screen at once: every container back in its place, no stream, no splash.
function CoolantController.stopPour(ui: Ui)
	ui.PourId += 1
	for _, tube in ui.Tubes do
		tube.Frame.Rotation = 0
		tube.Frame.ZIndex = TUBE_Z
		tube.Frame.Position = UDim2.fromOffset(tube.RestX, tube.RestY)
		tube.Outline.Enabled = false
	end
	ui.Stream.Visible = false
	clearSplash(ui)
end

-- Shows one pour: container `from` (holding fromLevel) flies over container `to` (holding toLevel),
-- tilts and pours one division with a stream and a splash, then flies back to its place. Calls done
-- at the end (at once when the containers do not exist); not when the pour is stopped (stopPour).
function CoolantController.animatePour(ui: Ui, from: number, to: number, fromLevel: number, toLevel: number, divisions: number, timing: PourTiming, done: () -> ())
	local source, sink = ui.Tubes[from], ui.Tubes[to]
	if source == nil or sink == nil or from == to then
		done()
		return
	end
	ui.PourId += 1
	local id = ui.PourId
	local frame = source.Frame
	local half = TUBE / 2

	task.spawn(function()
		source.Outline.Enabled = true
		sink.Outline.Enabled = true
		frame.ZIndex = POURING_Z
		local startCenter = Vector2.new(frame.Position.X.Offset, frame.Position.Y.Offset) + half
		local sinkTop = sink.Frame.Position.Y.Offset
		local sinkX = sink.Frame.Position.X.Offset + half.X
		local center, rotation = CoolantController.pourPose(startCenter.X, sinkX, sinkTop, TUBE.Y)
		local function place(c: Vector2, rot: number)
			frame.Position = UDim2.fromOffset(c.X - half.X, c.Y - half.Y)
			frame.Rotation = rot
		end

		-- fly over and tilt
		if not phase(ui, id, timing.FlySeconds, function(a)
			local e = easeOut(a)
			place(startCenter:Lerp(center, e), rotation * e)
		end) then
			return
		end

		-- pour: the stream drops from the mouth into the other glass, both levels move one division
		local r = math.rad(rotation)
		local mouth = center + Vector2.new(half.Y * math.sin(r), -half.Y * math.cos(r))
		local glassTop = sinkTop + CAP_H
		local fromAfter, toAfter = math.max(fromLevel - 1, 0), math.min(toLevel + 1, divisions)
		local surfaceAfter = glassTop + GLASS.Y * (1 - share(toAfter, divisions))
		ui.Stream.Position = UDim2.fromOffset(mouth.X, mouth.Y)
		ui.Stream.Size = UDim2.fromOffset(STREAM_WIDTH, 0)
		ui.Stream.Visible = true
		local drops: { Frame } = {}
		for k = 1, SPLASH_DROPS do
			local drop = box(ui.Splash, "Drop", UDim2.fromOffset(mouth.X, surfaceAfter), UDim2.fromOffset(7, 7), Palette.CoreGlow, SPLASH_Z)
			drop.AnchorPoint = Vector2.new(0.5, 0.5)
			drop.Visible = false
			corner(drop, UDim.new(0.5, 0))
			drops[k] = drop
		end
		local ok = phase(ui, id, timing.PourSeconds, function(a)
			local e = easeInOut(a)
			source.Water.Size = UDim2.fromScale(1, share(fromLevel + (fromAfter - fromLevel) * e, divisions))
			sink.Water.Size = UDim2.fromScale(1, share(toLevel + (toAfter - toLevel) * e, divisions))
			local surface = glassTop + GLASS.Y * (1 - share(toLevel + (toAfter - toLevel) * e, divisions))
			-- the stream reaches down fast, runs, and its tail falls in at the end
			local headY = mouth.Y + (surface - mouth.Y) * math.min(a / 0.2, 1)
			local tailY = mouth.Y + (surface - mouth.Y) * math.clamp((a - 0.8) / 0.2, 0, 1)
			ui.Stream.Position = UDim2.fromOffset(mouth.X, tailY)
			ui.Stream.Size = UDim2.fromOffset(STREAM_WIDTH, math.max(headY - tailY, 0))
			-- drops jump out of the surface where the stream lands, while it runs
			local s = math.clamp((a - 0.15) / 0.7, 0, 1)
			for k, drop in drops do
				local spread = (k - (SPLASH_DROPS + 1) / 2) * 9
				local jump = (14 + (k % 2) * 8) * math.sin(math.pi * ((s * 2 + k * 0.17) % 1))
				drop.Visible = s > 0 and s < 1
				drop.Position = UDim2.fromOffset(mouth.X + spread * s, surface - jump)
				drop.BackgroundTransparency = s * 0.6
			end
		end)
		for _, drop in drops do
			drop:Destroy()
		end
		if not ok then
			return
		end
		ui.Stream.Visible = false

		-- fly back and stand up
		local rest = Vector2.new(source.RestX, source.RestY) + half
		if not phase(ui, id, timing.ReturnSeconds, function(a)
			local e = easeInOut(a)
			place(center:Lerp(rest, e), rotation * (1 - e))
		end) then
			return
		end
		frame.Rotation = 0
		frame.Position = UDim2.fromOffset(source.RestX, source.RestY)
		frame.ZIndex = TUBE_Z
		source.Outline.Enabled = false
		sink.Outline.Enabled = false
		done()
	end)
end

----------------------------------------------------------------- running it

function CoolantController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CoolantEvent") :: RemoteEvent
	local cfg = Config.Coolant
	local divisions = cfg.Divisions

	local ui = CoolantController.makeGui(cfg.Containers, divisions)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local levels: { number } = {}
	local target = 0
	local selected: number? = nil
	local pouring = false -- a pour is on screen: clicks wait, the server's levels are shown after it
	local solvedLater = false -- the server said "Solved" during a pour: show it once the pour ends
	local finished = false -- the win is on screen: no more clicks

	local function putDown()
		CoolantController.stopPour(ui)
		pouring = false
		solvedLater = false
		selected = nil
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		putDown()
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	local function showSolved()
		finished = true
		PanelKit.showStamp(ui.Window, "Balanced! Pipes clean")
		task.delay(SOLVED_SHOW, function()
			if finished then
				closeWindow(false)
			end
		end)
	end

	for i, tube in ui.Tubes do
		tube.Frame.InputBegan:Connect(function(input: InputObject)
			if not CoolantController.isPress(input.UserInputType) or finished or pouring then
				return
			end
			local first = selected
			local action, nextSelected = CoolantController.pick(first, i)
			if action == "Select" then
				putDown()
				selected = nextSelected
				CoolantController.setLifted(ui, i, true)
			elseif action == "Cancel" then
				putDown()
			elseif first then
				selected = nil
				remote:FireServer("Pour", first, i) -- the server's answer comes while the pour plays
				local fromLevel, toLevel = levels[first], levels[i]
				if not CoolantPuzzle.pour(levels, first, i, divisions) then
					putDown() -- nothing to pour (empty or full): no animation, the server agrees
					return
				end
				pouring = true
				CoolantController.animatePour(ui, first, i, fromLevel, toLevel, divisions, cfg.Pour, function()
					pouring = false
					CoolantController.showLevels(ui, levels, target, divisions)
					if solvedLater then
						solvedLater = false
						showSolved()
					end
				end)
			end
		end)
	end

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, newLevels: any, newTarget: any)
		if kind == "Open" and type(newLevels) == "table" and type(newTarget) == "number" then
			putDown()
			finished = false
			PanelKit.hideStamp(ui.Window)
			levels = table.clone(newLevels)
			target = newTarget
			CoolantController.showLevels(ui, levels, target, divisions)
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
		elseif kind == "Levels" and type(newLevels) == "table" then
			levels = table.clone(newLevels)
			if not pouring then
				CoolantController.showLevels(ui, levels, target, divisions)
			end
		elseif kind == "Solved" then
			if pouring then
				solvedLater = true
			else
				showSolved()
			end
		elseif kind == "Close" then
			closeWindow(false)
		end
	end)

	player.CharacterAdded:Connect(function()
		closeWindow(true)
	end)
end

return CoolantController
