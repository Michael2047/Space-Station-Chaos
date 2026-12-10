--!strict
-- The TUTORIAL / PLAY window a new player sees once on joining the lobby (the lobby client builds
-- it; LobbyServer decides when). TUTORIAL: a solo training shift on the station; PLAY: the normal
-- game rooms (and the tutorial counts as skipped). In shared so the station's test runner sees it.
-- Looks like the station's mini game panels: the caller passes PanelKit (src/client/PanelKit.luau,
-- mapped into the lobby place by lobby.project.json) so this module needs no client path.

local Palette = require(script.Parent.Palette)

local LobbyMenu = {}

local WINDOW = Vector2.new(560, 330)

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Title: TextLabel,
	Tag: TextLabel,
	Tutorial: TextButton,
	Play: TextButton,
	Status: TextLabel,
}

local function label(parent: Instance, kit: any, role: string, text: string, y: number, height: number, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(24, y)
	l.Size = UDim2.new(1, -48, 0, height)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextWrapped = true
	l.TextSize = size
	l.Text = text
	kit.text(l, role)
	l.Parent = parent
	return l
end

local function button(parent: Instance, kit: any, name: string, text: string, color: Color3, textColor: Color3, x: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AnchorPoint = Vector2.new(x, 1)
	b.Position = UDim2.new(x, if x == 0 then 24 else -24, 1, -48)
	b.Size = UDim2.new(0.5, -36, 0, 72)
	b.Text = text
	b.TextSize = 28
	kit.button(b)
	b.BackgroundColor3 = color
	b.TextColor3 = textColor
	b.Modal = true -- frees the mouse while the window is shown
	b.Parent = parent
	return b
end

-- kit: PanelKit (makeWindow, text, button).
function LobbyMenu.makeGui(kit: any): Ui
	local w = kit.makeWindow({
		GuiName = "LobbyMenuGui",
		Size = WINDOW,
		Title = "Mission assignment",
		Tag = "KPP-01",
		DisplayOrder = 20,
	})
	-- nothing to close: the player has to pick one of the two
	w.Close.Visible = false
	w.Close.Modal = false

	-- the world behind is dimmed (and clicks don't go through), the top bar strip too
	w.Gui.IgnoreGuiInset = true
	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Palette.Outline
	shade.BackgroundTransparency = 0.4
	shade.BorderSizePixel = 0
	shade.Active = true
	shade.ZIndex = 0
	shade.Parent = w.Gui
	w.Window.ZIndex = 1

	local top = 70
	label(w.Window, kit, "body", "Welcome to the spaceport, crew member!", top, 26, 20)
	label(
		w.Window,
		kit,
		"hint",
		"New here? Take a safe training mission first. You can replay it any time at the blue TUTORIAL pad.",
		top + 32,
		60,
		16
	)

	local tutorial = button(w.Window, kit, "Tutorial", "TUTORIAL", Palette.ReactorBlue, Palette.PaperCream, 0)
	local play = button(w.Window, kit, "Play", "PLAY", Palette.HazardYellow, Palette.Outline, 1)

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.AnchorPoint = Vector2.new(0, 1)
	status.Position = UDim2.new(0, 0, 1, -14)
	status.Size = UDim2.new(1, 0, 0, 24)
	status.BackgroundTransparency = 1
	status.TextSize = 16
	status.Text = ""
	kit.text(status, "num")
	status.TextColor3 = Palette.HazardYellow
	status.Parent = w.Window

	return {
		Gui = w.Gui,
		Window = w.Window,
		Title = w.Title,
		Tag = w.Tag :: TextLabel,
		Tutorial = tutorial,
		Play = play,
		Status = status,
	}
end

-- busy text (e.g. "TELEPORTING..."): the buttons stop working; nil: they work again.
function LobbyMenu.setBusy(ui: Ui, busy: string?)
	local free = busy == nil
	for _, b in { ui.Tutorial, ui.Play } do
		b.Active = free
		b.AutoButtonColor = free
		b.TextTransparency = if free then 0 else 0.5
	end
	ui.Status.Text = busy or ""
end

return LobbyMenu
