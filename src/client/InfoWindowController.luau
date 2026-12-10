--!strict
-- Client side of the live info windows the server opens at a map part (server: LiveWindow):
--   Diagnostics      basement diagnostics computer (WearServer): wear of every system
--   ReactorTerminal  reactor panel on the ledge (ReactorServer): fuel, radiation, every slot
-- Each window shows one line per row (name, bar, value), colored by level. The server sends the rows
-- ("Open") and keeps them live ("Update") while the player stays near; it closes the window when the
-- player walks away ("Close"). The close button tells the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)

local LINE = 40 -- pixels per line
local LIST_TOP = PanelKit.TOP + 30 -- the list starts below the hint
-- Phones (user, 2026-12-08: the whole window on screen with big text; PhoneWindows_Test): no hint,
-- a wider window and lines as tall as fit a Galaxy A06 (264 px for the window).
local PHONE_WIDTH = 640
local PHONE_HEIGHT = 264
local PHONE_LIST_TOP = PanelKit.TOP + 4

export type Spec = {
	Remote: string,
	GuiName: string,
	Title: string,
	Tag: string,
	Hint: string,
	Lines: number, -- how many lines the window must fit
}
export type Line = { Frame: Frame, Label: TextLabel, Bar: TextLabel, Value: TextLabel }
export type Ui = { Gui: ScreenGui, Window: Frame, Close: TextButton, List: Frame, Lines: { Line }, Line: number }

local InfoWindowController = {}

InfoWindowController.WINDOWS = table.freeze({
	Diagnostics = table.freeze({
		Remote = "DiagnosticsEvent",
		GuiName = "DiagnosticsGui",
		Title = "Maintenance diagnostics",
		Tag = "MNT-2",
		Hint = "Wear of every system. Fix a system before it breaks.",
		Lines = #Config.Wear.Systems,
	}),
	ReactorTerminal = table.freeze({
		Remote = "ReactorTerminalEvent",
		GuiName = "ReactorTerminalGui",
		Title = "Reactor terminal",
		Tag = "RX-1",
		Hint = "Fuel and radiation of the reactor, and every fuel slot.",
		Lines = 2 + Config.FuelRods.SlotCount, -- fuel, radiation, one per slot
	}),
})

local function label(parent: Instance, text: string, size: number, role: string): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	PanelKit.text(l, role)
	l.TextSize = size
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Parent = parent
	return l
end

local function text(value: any): string
	return if type(value) == "string" then value else "?"
end

function InfoWindowController.makeGui(spec: Spec): Ui
	local phone = GameWindow.onPhone()
	local listTop: number, line: number, size: Vector2
	if phone then
		listTop = PHONE_LIST_TOP
		line = math.min(LINE, math.floor((PHONE_HEIGHT - listTop - 8) / math.max(spec.Lines, 1)))
		size = Vector2.new(PHONE_WIDTH, listTop + spec.Lines * line + 8)
	else
		listTop, line = LIST_TOP, LINE
		size = Vector2.new(560, LIST_TOP + spec.Lines * LINE + 24)
	end
	local panel = PanelKit.makeWindow({ GuiName = spec.GuiName, Size = size, Title = spec.Title, Tag = spec.Tag })
	if not phone then
		local hint = label(panel.Window, spec.Hint, 14, "hint")
		hint.Position = UDim2.fromOffset(16, PanelKit.TOP)
		hint.Size = UDim2.new(1, -32, 0, 20)
	end

	local list = Instance.new("Frame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(16, listTop)
	list.Size = UDim2.new(1, -32, 1, -(listTop + (if phone then 8 else 16)))
	list.BackgroundTransparency = 1
	list.Parent = panel.Window
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	return { Gui = panel.Gui, Window = panel.Window, Close = panel.Close, List = list, Lines = {}, Line = line }
end

-- Replaces the lines with `rows` ({ Label, Bar, Text, Level } from the server). Junk shows as "?".
function InfoWindowController.showRows(ui: Ui, rows: any)
	for _, line in ui.Lines do
		line.Frame:Destroy()
	end
	table.clear(ui.Lines)
	if type(rows) ~= "table" then
		return
	end
	for i, row in rows do
		local r = if type(row) == "table" then row else {}
		local color = PanelKit.levelColor(r.Level)
		local frame = Instance.new("Frame")
		frame.Name = "Line" .. i
		frame.LayoutOrder = i
		frame.Size = UDim2.new(1, 0, 0, ui.Line or LINE)
		frame.BackgroundTransparency = 1
		frame.Parent = ui.List
		local name = label(frame, text(r.Label), 18, "title")
		name.Size = UDim2.new(0.34, 0, 1, 0)
		local bar = label(frame, "[" .. (if type(r.Bar) == "string" then r.Bar else "----------") .. "]", 20, "num")
		bar.Position = UDim2.fromScale(0.34, 0)
		bar.Size = UDim2.new(0.38, 0, 1, 0)
		bar.TextColor3 = color
		local value = label(frame, text(r.Text), 20, "num")
		value.Position = UDim2.fromScale(0.72, 0)
		value.Size = UDim2.new(0.28, 0, 1, 0)
		value.TextXAlignment = Enum.TextXAlignment.Right
		value.TextColor3 = color
		ui.Lines[i] = { Frame = frame, Label = name, Bar = bar, Value = value }
	end
end

-- One window on its remote.
local function bind(spec: Spec, player: Player)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild(spec.Remote) :: RemoteEvent
	local ui = InfoWindowController.makeGui(spec)
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, rows: any)
		if kind == "Open" then
			InfoWindowController.showRows(ui, rows)
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
		elseif kind == "Update" and ui.Gui.Enabled then
			InfoWindowController.showRows(ui, rows)
		elseif kind == "Close" then
			closeWindow(false)
		end
	end)

	player.CharacterAdded:Connect(function()
		closeWindow(true)
	end)
end

function InfoWindowController.start()
	local player = Players.LocalPlayer
	for _, spec in InfoWindowController.WINDOWS do
		task.spawn(bind, spec :: Spec, player)
	end
end

return InfoWindowController
