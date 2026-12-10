--!strict
-- Client side of the reactor computer (ReactorCheckServer): a REACTOR COMPUTER window with two tabs.
-- STATUS: the live reactor readings (Telemetry from the FacilityState attributes).
-- CHECK: "Check the reactor", one line per reading with OK / WARN buttons. SUBMIT sends the marks
-- to the server, which judges them: "Wrong" shows new readings after a short pause (the reactor
-- got hotter), "Done" means checked. Without a checklist the tab says why (checkMessage).
-- The window closes when the player walks away from the computer.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Telemetry = require(ReplicatedStorage.Shared.Telemetry)

local GameWindow = require(script.Parent.GameWindow)
local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local DONE_SHOW = 1.2 -- seconds the window shows the result before it closes

local ReactorCheckController = {}

ReactorCheckController.COLORS = table.freeze({
	Off = Palette.PanelDark,
	Ok = Palette.StatusGreen,
	Warn = Palette.HazardYellow,
	Tab = Palette.ReactorBlue, -- the open tab
})

-- Where everything goes: one layout for computers, a compact one for phones (user, 2026-12-08: on a
-- phone the window must fit the screen whole AND have big text). A box is { X, Y, W, H } in pixels;
-- a `Fit` number makes that text scale to its box, at most that big (phones).
export type Box = { X: number, Y: number, W: number, H: number, Fit: number? }
export type Layout = {
	Phone: boolean,
	Window: Vector2,
	StatusTab: Box,
	CheckTab: Box,
	TabText: number,
	List: Box, -- the readings (CHECK), the live readings (STATUS) and the "why no checklist" text
	Line: number, -- pixels per reading line
	Name: Box,
	Value: Box,
	Norm: Box,
	Ok: Box,
	Warn: Box,
	Submit: Box,
	SubmitText: number,
	Status: Box,
	StatusName: number, -- STATUS tab text sizes
	StatusValue: number,
}

local COMPUTER: Layout = {
	Phone = false,
	Window = Vector2.new(620, 490),
	StatusTab = { X = 16, Y = PanelKit.TOP, W = 140, H = 34 },
	CheckTab = { X = 164, Y = PanelKit.TOP, W = 140, H = 34 },
	TabText = 18,
	List = { X = 16, Y = PanelKit.TOP + 52, W = 588, H = 5 * 52 },
	Line = 52,
	Name = { X = 0, Y = 0, W = 130, H = 26 },
	Value = { X = 130, Y = 0, W = 170, H = 26 },
	Norm = { X = 0, Y = 26, W = 300, H = 26 },
	Ok = { X = 378, Y = 4, W = 95, H = 36 },
	Warn = { X = 483, Y = 4, W = 95, H = 36 },
	Submit = { X = 220, Y = 400, W = 180, H = 40 },
	SubmitText = 22,
	Status = { X = 16, Y = 450, W = 588, H = 30 },
	StatusName = 22,
	StatusValue = 26,
}

-- A Galaxy A06 (705 x 280 for the GUI) shows it at full size: readings on the left, the tabs, the
-- status line and SUBMIT in a column on the right.
local PHONE: Layout = {
	Phone = true,
	Window = Vector2.new(680, 264),
	StatusTab = { X = 518, Y = PanelKit.TOP, W = 150, H = 36 },
	CheckTab = { X = 518, Y = PanelKit.TOP + 42, W = 150, H = 36 },
	TabText = 20,
	List = { X = 12, Y = PanelKit.TOP, W = 496, H = 196 },
	Line = 39,
	Name = { X = 0, Y = 1, W = 190, H = 21, Fit = 20 },
	Value = { X = 194, Y = 0, W = 130, H = 39, Fit = 24 },
	Norm = { X = 0, Y = 21, W = 190, H = 17, Fit = 16 },
	Ok = { X = 330, Y = 3, W = 78, H = 33 },
	Warn = { X = 412, Y = 3, W = 84, H = 33 },
	Submit = { X = 518, Y = 204, W = 150, H = 52 },
	SubmitText = 24,
	Status = { X = 518, Y = 144, W = 150, H = 54, Fit = 16 },
	StatusName = 20,
	StatusValue = 24,
}

-- The layout for a phone or a computer.
function ReactorCheckController.layout(phone: boolean): Layout
	return if phone then PHONE else COMPUTER
end

local function place(object: GuiObject, box: Box)
	object.Position = UDim2.fromOffset(box.X, box.Y)
	object.Size = UDim2.fromOffset(box.W, box.H)
	if box.Fit then
		-- as big as `Fit`, but never out of its box
		object.TextScaled = true
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MaxTextSize = box.Fit
		constraint.Parent = object
	end
end

export type Line = { Frame: Frame, Label: TextLabel, Value: TextLabel, Norm: TextLabel, Ok: TextButton, Warn: TextButton }
export type StatusLine = { Frame: Frame, Label: TextLabel, Value: TextLabel }
export type Tab = "Status" | "Check"
export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Tabs: { Status: TextButton, Check: TextButton },
	List: Frame,
	Submit: TextButton,
	Status: TextLabel,
	CheckInfo: TextLabel,
	CheckParts: { GuiObject }, -- SUBMIT, status line + lamp: shown only with a checklist
	StatusList: Frame,
	Rows: { Line },
	StatusLines: { StatusLine },
	Tab: Tab,
	Layout: Layout,
}

-- role: a PanelKit text role ("num", "body", "hint", "title")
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

local function button(parent: Instance, text: string): TextButton
	local b = Instance.new("TextButton")
	b.TextSize = 18
	b.Text = text
	PanelKit.button(b, "dim")
	b.AutoButtonColor = false -- the color shows the mark, not the mouse
	b.Parent = parent
	return b
end

-- Builds the (hidden) window, laid out for a phone or a computer (default: this device). The close
-- button is Modal: while the window is open it frees the mouse, which is otherwise locked to the
-- middle in first person.
function ReactorCheckController.makeGui(phone: boolean?): Ui
	local onPhone = if phone == nil then GameWindow.onPhone() else phone
	local L = ReactorCheckController.layout(onPhone)
	local panel = PanelKit.makeWindow({
		GuiName = "ReactorCheckGui",
		Size = L.Window,
		Title = "Reactor computer",
		Tag = "RX-1 MON",
		Phone = onPhone,
	})
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	local statusTab = button(window, "STATUS")
	statusTab.Name = "StatusTab"
	statusTab.TextSize = L.TabText
	place(statusTab, L.StatusTab)
	local checkTab = button(window, "CHECK")
	checkTab.Name = "CheckTab"
	checkTab.TextSize = L.TabText
	place(checkTab, L.CheckTab)

	local statusList = Instance.new("Frame")
	statusList.Name = "StatusList"
	place(statusList, L.List)
	statusList.BackgroundTransparency = 1
	statusList.Parent = window
	local statusLayout = Instance.new("UIListLayout")
	statusLayout.SortOrder = Enum.SortOrder.LayoutOrder
	statusLayout.Parent = statusList

	local checkInfo = label(window, "", 20, "title")
	checkInfo.Name = "CheckInfo"
	place(checkInfo, L.List)
	checkInfo.TextXAlignment = Enum.TextXAlignment.Center
	checkInfo.TextWrapped = true

	local list = Instance.new("Frame")
	list.Name = "List"
	place(list, L.List)
	list.BackgroundTransparency = 1
	list.Parent = window
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local submit = button(window, "SUBMIT")
	submit.TextSize = L.SubmitText
	place(submit, L.Submit)

	local status = label(window, "", 15, "num")
	status.Name = "Status"
	place(status, L.Status)
	status.TextWrapped = true
	local led = PanelKit.addLed(status)

	local ui: Ui = {
		Gui = gui,
		Window = window,
		Close = close,
		Tabs = { Status = statusTab, Check = checkTab },
		List = list,
		Submit = submit,
		Status = status,
		CheckInfo = checkInfo,
		CheckParts = { submit, status, led },
		StatusList = statusList,
		Rows = {},
		StatusLines = {},
		Tab = "Check",
		Layout = L,
	}
	ReactorCheckController.selectTab(ui, "Check")
	return ui
end

-- Shows one tab's page and lights its button. CHECK without a checklist shows CheckInfo instead.
function ReactorCheckController.selectTab(ui: Ui, tab: Tab)
	ui.Tab = tab
	local check = tab == "Check"
	local hasList = #ui.Rows > 0
	for _, part in ui.CheckParts do
		part.Visible = check and hasList -- SUBMIT, status line: only with a checklist
	end
	ui.List.Visible = check
	ui.CheckInfo.Visible = check and not hasList
	ui.StatusList.Visible = not check
	local colors = ReactorCheckController.COLORS
	ui.Tabs.Check.BackgroundColor3 = if check then colors.Tab else colors.Off
	ui.Tabs.Status.BackgroundColor3 = if check then colors.Off else colors.Tab
end

-- Why the CHECK tab has no checklist ("Checked" / "NoShift"); "" when it has one.
function ReactorCheckController.checkMessage(state: any): string
	if state == "Checked" then
		return "The reactor is checked today."
	elseif state == "NoShift" then
		return "No shift running. The check opens when the shift starts."
	end
	return ""
end

-- Redraws the STATUS tab: one line per reading ({ Label, Text, Level }), the value colored by level.
function ReactorCheckController.showStatus(ui: Ui, rows: any)
	for _, line in ui.StatusLines do
		line.Frame:Destroy()
	end
	table.clear(ui.StatusLines)
	if type(rows) ~= "table" then
		return
	end
	for i, row in rows do
		local r = if type(row) == "table" then row else {}
		local frame = Instance.new("Frame")
		frame.Name = "Stat" .. i
		frame.LayoutOrder = i
		frame.Size = UDim2.new(1, 0, 0, ui.Layout.Line)
		frame.BackgroundTransparency = 1
		frame.Parent = ui.StatusList
		local name = label(frame, if type(r.Label) == "string" then r.Label else "?", ui.Layout.StatusName, "title")
		name.Size = UDim2.new(0.45, 0, 1, 0)
		local value = label(frame, if type(r.Text) == "string" then r.Text else "?", ui.Layout.StatusValue, "num")
		value.Position = UDim2.fromScale(0.45, 0)
		value.Size = UDim2.new(0.55, 0, 1, 0)
		value.TextColor3 = PanelKit.levelColor(r.Level)
		ui.StatusLines[i] = { Frame = frame, Label = name, Value = value }
	end
end

local function text(value: any): string
	return if type(value) == "string" then value else "?"
end

-- Replaces the lines with `rows` ({ Label, Text, Norm? } from the server). Junk shows as "?".
function ReactorCheckController.showRows(ui: Ui, rows: any)
	for _, line in ui.Rows do
		line.Frame:Destroy()
	end
	table.clear(ui.Rows)
	if type(rows) ~= "table" then
		return
	end
	for i, row in rows do
		local r = if type(row) == "table" then row else {}
		local frame = Instance.new("Frame")
		frame.Name = "Line" .. i
		frame.LayoutOrder = i
		local L = ui.Layout
		frame.Size = UDim2.new(1, 0, 0, L.Line)
		frame.BackgroundTransparency = 1
		frame.Parent = ui.List
		local name = label(frame, text(r.Label), 18, "title")
		place(name, L.Name)
		local value = label(frame, text(r.Text), 20, "num")
		place(value, L.Value)
		value.TextColor3 = Palette.CoreGlow
		local norm = label(frame, if type(r.Norm) == "string" then r.Norm else "", 13, "hint")
		place(norm, L.Norm)
		local ok = button(frame, "OK")
		place(ok, L.Ok)
		local warnButton = button(frame, "WARN")
		place(warnButton, L.Warn)
		ui.Rows[i] = { Frame = frame, Label = name, Value = value, Norm = norm, Ok = ok, Warn = warnButton }
	end
end

-- Lights the chosen button of a line ("OK" green, "WARN" yellow, nil = none).
function ReactorCheckController.paintMark(line: Line, mark: string?)
	local colors = ReactorCheckController.COLORS
	line.Ok.BackgroundColor3 = if mark == "OK" then colors.Ok else colors.Off
	line.Warn.BackgroundColor3 = if mark == "WARN" then colors.Warn else colors.Off
	-- a lit button gets dark text, an idle one cream
	line.Ok.TextColor3 = if mark == "OK" then Palette.Outline else Palette.PaperCream
	line.Warn.TextColor3 = if mark == "WARN" then Palette.Outline else Palette.PaperCream
end

function ReactorCheckController.allMarked(marks: { string? }, count: number): boolean
	if count <= 0 then
		return false
	end
	for i = 1, count do
		if marks[i] == nil then
			return false
		end
	end
	return true
end

local function findMonitor(): BasePart?
	local base = workspace:FindFirstChild("Ship")
	local room = base and base:FindFirstChild("Bridge")
	local monitor = room and room:FindFirstChild("ReactorMonitor")
	return if monitor and monitor:IsA("BasePart") then monitor else nil
end

function ReactorCheckController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ReactorCheckEvent") :: RemoteEvent
	local cfg = Config.ReactorCheck

	local ui = ReactorCheckController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local marks: { string? } = {}
	local locked = false -- waiting for the server, or the pause after a mistake
	local token = 0 -- changes on every open / close, so old timers do nothing

	local function refreshSubmit()
		local ready = not locked and ReactorCheckController.allMarked(marks, #ui.Rows)
		ui.Submit.BackgroundColor3 = if ready then Palette.HazardYellow else ReactorCheckController.COLORS.Off
		ui.Submit.TextColor3 = if ready then Palette.Outline else Palette.Muted
	end

	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local function refreshStatus()
		ReactorCheckController.showStatus(ui, Telemetry.buildDashboard(facility:GetAttributes(), Config.Reactor))
	end

	ui.Tabs.Status.Activated:Connect(function()
		PanelKit.play(ui.Window, "Click")
		refreshStatus()
		ReactorCheckController.selectTab(ui, "Status")
	end)
	ui.Tabs.Check.Activated:Connect(function()
		PanelKit.play(ui.Window, "Click")
		ReactorCheckController.selectTab(ui, "Check")
	end)

	-- no checklist: the CHECK tab tells why (state from the server)
	local function noChecklist(state: any)
		ReactorCheckController.showRows(ui, nil)
		marks = {}
		ui.Status.Text = ""
		ui.CheckInfo.Text = ReactorCheckController.checkMessage(state)
		ReactorCheckController.selectTab(ui, ui.Tab)
	end

	local function load(rows: any)
		ReactorCheckController.showRows(ui, rows)
		ReactorCheckController.selectTab(ui, ui.Tab)
		marks = {}
		for i, line in ui.Rows do
			line.Ok.Activated:Connect(function()
				if not locked then
					marks[i] = "OK"
					ReactorCheckController.paintMark(line, "OK")
					refreshSubmit()
				end
			end)
			line.Warn.Activated:Connect(function()
				if not locked then
					marks[i] = "WARN"
					ReactorCheckController.paintMark(line, "WARN")
					refreshSubmit()
				end
			end)
		end
		refreshSubmit()
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		token += 1
		ui.Gui.Enabled = false
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("Close")
		end
	end

	ui.Submit.Activated:Connect(function()
		if locked or not ReactorCheckController.allMarked(marks, #ui.Rows) then
			return
		end
		locked = true
		PanelKit.play(ui.Window, "Click")
		refreshSubmit()
		ui.Status.Text = "Checking..."
		remote:FireServer("Submit", table.clone(marks))
	end)

	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, rows: any, wrong: any, heat: any)
		if kind == "Open" then
			token += 1
			locked = false
			ui.Status.Text = ""
			PanelKit.hideStamp(ui.Window)
			PanelKit.setState(ui.Window, "play")
			refreshStatus()
			if type(rows) == "table" and #rows > 0 then
				ui.Tab = "Check" -- the checklist is what the player came for
				load(rows)
			else
				ui.Tab = "Status"
				noChecklist(wrong) -- the third value of "Open" is the check state
			end
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
		elseif kind == "Wrong" and ui.Gui.Enabled then
			token += 1
			local myToken = token
			PanelKit.setState(ui.Window, "error")
			PanelKit.flashError(ui.Window)
			ui.Status.Text = string.format(
				"WRONG: %s mistake(s)! Reactor +%s °C. New readings...",
				tostring(if type(wrong) == "number" then wrong else "?"),
				tostring(if type(heat) == "number" then heat else "?")
			)
			task.delay(cfg.WrongCooldown, function()
				if token == myToken then
					locked = false
					ui.Status.Text = ""
					PanelKit.setState(ui.Window, "play")
					load(rows)
				end
			end)
		elseif kind == "Done" and ui.Gui.Enabled then
			token += 1
			local myToken = token
			ui.Status.Text = "REACTOR CHECKED"
			PanelKit.showStamp(ui.Window, "Reactor checked")
			task.delay(DONE_SHOW, function()
				if token == myToken then
					closeWindow(false)
				end
			end)
		elseif kind == "Checked" and ui.Gui.Enabled then
			token += 1
			locked = false
			noChecklist("Checked")
		elseif kind == "Close" then
			closeWindow(false)
		end
	end)

	-- walking away closes the window
	task.spawn(function()
		while true do
			task.wait(0.5)
			local monitor = findMonitor()
			if ui.Gui.Enabled and ui.Tab == "Status" then
				refreshStatus() -- live readings
			end
			if ui.Gui.Enabled and monitor then
				local distance = Reach.getDistance(player.Character, monitor.Position)
				if distance == nil or distance > cfg.UseRange + CLOSE_DISTANCE_EXTRA then
					closeWindow(true)
				end
			end
		end
	end)

	player.CharacterAdded:Connect(function()
		closeWindow(true)
	end)
end

return ReactorCheckController
