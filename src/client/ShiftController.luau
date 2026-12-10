--!strict
-- The end-of-shift screen (rules and texts: Shared.Shift, numbers: Config.Shift).
-- DayEvent "RoundOver" (the shift is lost: meltdown, everyone dead, bankrupt: its own title and a red
-- BANKRUPT stamp): the game-over scene plays behind it (GameOverController); when
-- its intro is over (GameOverScene.introSeconds) a station panel (PanelKit look) appears over it with
-- the title, the days survived, TOTAL and the personal record appearing one by one; then
-- PLAY AGAIN and EXIT TO LOBBY (only when CrewState.CanExitToLobby). Under them: how many pressed
-- PLAY AGAIN and the countdown.
-- The server decides everything (ShiftEvent "PlayAgain", CrewEvent "ExitToLobby"); this only asks.
-- Reads DayState: PlayAgainVotes, PlayAgainNeeded, RoundOverEndsAt.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
local Shift = require(ReplicatedStorage.Shared.Shift)
local PanelKit = require(script.Parent.PanelKit)

local Palette = PanelKit.Palette

local ShiftController = {}

local WIDTH = 700
local LINES_HEIGHT = 110 -- days survived, a gap, TOTAL and the record (Shift.summaryLines)
local BUTTONS_HEIGHT = 130
local RANK_HEIGHT = 30 -- the world rank line under the stats (DayEvent "Rank", Shared.Leaderboard)

export type Ui = {
	Gui: ScreenGui,
	Dim: Frame, -- darkens the scene a little behind the panel
	Window: Frame,
	WindowScale: UIScale,
	Title: TextLabel,
	Subtitle: TextLabel,
	Lines: TextLabel,
	Rank: TextLabel,
	Buttons: Frame,
	PlayAgain: TextButton,
	Exit: TextButton,
	Status: TextLabel,
	Countdown: TextLabel,
}
export type View = {
	Voted: boolean?, -- this player pressed PLAY AGAIN
	Leaving: boolean?, -- this player pressed EXIT TO LOBBY
	Message: string?, -- e.g. the exit failed
	Votes: number?,
	Needed: number?,
	SecondsLeft: number?,
	ToLobby: boolean,
}

local function label(parent: Instance, name: string, y: number, height: number, size: number, role: string): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.AnchorPoint = Vector2.new(0.5, 0)
	l.Position = UDim2.new(0.5, 0, 0, y)
	l.Size = UDim2.new(1, -40, 0, height)
	l.BackgroundTransparency = 1
	l.TextSize = size
	l.Text = ""
	PanelKit.text(l, role)
	l.Parent = parent
	return l
end

local function button(parent: Instance, name: string, text: string, kind: string?, x: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AnchorPoint = Vector2.new(0.5, 0)
	b.Position = UDim2.new(0.5, x, 0, 0)
	b.Size = UDim2.fromOffset(220, 54)
	b.TextSize = 22
	b.Text = text
	PanelKit.button(b, kind)
	b.Modal = true -- frees the first-person mouse
	b.Parent = parent
	return b
end

-- How big the panel draws on this display: 1 on a 900 px high screen, smaller on phones.
local function displayScale(): number
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else 900
	return math.clamp(height / 900, 0.5, 1.25)
end

function ShiftController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "ShiftGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50 -- above the dead player's screen (DeathController, 40)
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- children over their parent (the place's default is Global)
	gui.Enabled = false

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Palette.Outline
	dim.BackgroundTransparency = 0.55 -- the scene stays seen behind the panel
	dim.BorderSizePixel = 0
	dim.Visible = false
	dim.Parent = gui

	local top = PanelKit.TOP
	local height = top + 96 + LINES_HEIGHT + RANK_HEIGHT + 12 + BUTTONS_HEIGHT + 8
	local made = PanelKit.makeWindow({ GuiName = "ShiftPanel", Size = Vector2.new(WIDTH, height), Title = "Mission report", Fit = false })
	local window = made.Window
	made.Close:Destroy() -- nothing to close: the buttons or the countdown end it
	window.Visible = false
	window.Position = UDim2.fromScale(0.5, 0.6) -- a little low: the mushroom cloud shows above it
	window.ZIndex = 2
	window.Parent = gui
	made.Gui:Destroy()
	local windowScale = Instance.new("UIScale")
	windowScale.Parent = window

	local title = label(window, "Title", top + 4, 58, 52, "title")
	local subtitle = label(window, "Subtitle", top + 62, 26, 20, "hint")

	local screen = Instance.new("Frame")
	screen.Name = "LinesScreen"
	screen.AnchorPoint = Vector2.new(0.5, 0)
	screen.Position = UDim2.new(0.5, 0, 0, top + 96)
	screen.Size = UDim2.new(1, -32, 0, LINES_HEIGHT)
	PanelKit.screen(screen)
	screen.Parent = window
	local lines = label(screen, "Lines", 10, LINES_HEIGHT - 20, 17, "num")
	lines.TextXAlignment = Enum.TextXAlignment.Left -- the columns line up
	lines.TextYAlignment = Enum.TextYAlignment.Top

	local buttons = Instance.new("Frame")
	buttons.Name = "Buttons"
	buttons.AnchorPoint = Vector2.new(0.5, 0)
	local rank = label(window, "Rank", top + 96 + LINES_HEIGHT + 4, RANK_HEIGHT, 24, "title")
	rank.TextColor3 = Palette.HazardYellow -- the world rank stands out under the stats
	rank.Visible = false

	buttons.Position = UDim2.new(0.5, 0, 0, top + 96 + LINES_HEIGHT + RANK_HEIGHT + 12)
	buttons.Size = UDim2.new(1, 0, 0, BUTTONS_HEIGHT)
	buttons.BackgroundTransparency = 1
	buttons.Visible = false
	buttons.Parent = window

	local playAgain = button(buttons, "PlayAgain", "PLAY AGAIN", nil, -125)
	local exit = button(buttons, "ExitToLobby", "EXIT TO LOBBY", "dim", 125)
	local status = label(buttons, "Status", 62, 30, 20, "body")
	local countdown = label(buttons, "Countdown", 94, 30, 18, "hint")

	return {
		Gui = gui,
		Dim = dim,
		Window = window,
		WindowScale = windowScale,
		Title = title,
		Subtitle = subtitle,
		Lines = lines,
		Rank = rank,
		Buttons = buttons,
		PlayAgain = playAgain,
		Exit = exit,
		Status = status,
		Countdown = countdown,
	}
end

-- The screen starts with the scene alone: the panel waits for showPanel.
function ShiftController.begin(ui: Ui, summary: Shift.Summary)
	ui.Window:SetAttribute("Stamp", summary.Stamp) -- shown with the panel (showPanel)
	ui.Title.Text = summary.Title
	ui.Title.TextColor3 = Palette.AlarmRed
	ui.Subtitle.Text = summary.Subtitle
	ui.Lines.Text = ""
	ShiftController.showRank(ui, nil)
	ui.Buttons.Visible = false
	ui.Status.Text = ""
	ui.Countdown.Text = ""
	ui.Window.Visible = false
	ui.Dim.Visible = false
	ui.Gui.Enabled = true
end

-- The world rank (server: DayEvent "Rank" a moment after the shift's end); nil hides the line.
function ShiftController.showRank(ui: Ui, text: string?)
	ui.Rank.Text = text or ""
	ui.Rank.Visible = text ~= nil
end

function ShiftController.showPanel(ui: Ui)
	ui.WindowScale.Scale = displayScale()
	ui.Window.Visible = true
	ui.Dim.Visible = true
	local stamp = ui.Window:GetAttribute("Stamp")
	if type(stamp) == "string" then
		PanelKit.showStamp(ui.Window, stamp, true, Palette.AlarmRed) -- bankruptcy: a red BANKRUPT
		local s = ui.Window:FindFirstChild("Stamp")
		if s and s:IsA("GuiObject") then
			s.Position = UDim2.fromScale(0.8, 0.43) -- right of the short lines, not over TOTAL
		end
	else
		PanelKit.hideStamp(ui.Window)
	end
end

function ShiftController.reveal(ui: Ui, summary: Shift.Summary, shown: number)
	ui.Lines.Text = Shift.visibleText(summary.Lines, shown)
end

function ShiftController.showChoice(ui: Ui, canExit: boolean)
	ui.Buttons.Visible = true
	ui.PlayAgain.Visible = true
	ui.Exit.Visible = canExit
	ui.PlayAgain.Position = UDim2.new(0.5, if canExit then -125 else 0, 0, 0)
end

function ShiftController.draw(ui: Ui, view: View)
	if view.Leaving then
		ui.PlayAgain.Visible = false
		ui.Exit.Visible = false
		ui.Status.Text = "Returning to the lobby..."
	else
		if view.Voted then
			ui.PlayAgain.Visible = false
		end
		local votes = view.Votes or 0
		if view.Message then
			ui.Status.Text = view.Message
		elseif votes > 0 and view.Needed then
			ui.Status.Text = Shift.voteText(votes, view.Needed)
		else
			ui.Status.Text = ""
		end
	end
	ui.Countdown.Text = Shift.timeoutText(view.SecondsLeft, view.ToLobby)
end

function ShiftController.hide(ui: Ui)
	ui.Gui.Enabled = false
	ui.Buttons.Visible = false
end

-- The mouse arrow. The game hides it (first person: the crosshair dot is the cursor) and the
-- buttons (Modal) only free the mouse, so while the buttons are up the screen shows the arrow
-- itself, again every update: the dead player's screen hides it when it closes at the round's end.
-- input: UserInputService (or a stand-in with MouseIconEnabled in tests).
function ShiftController.syncCursor(input: { MouseIconEnabled: boolean }, ui: Ui)
	if ui.Gui.Enabled and ui.Buttons.Visible then
		input.MouseIconEnabled = true
	end
end

-- Back to first person when the screen goes.
function ShiftController.hideCursor(input: { MouseIconEnabled: boolean })
	input.MouseIconEnabled = false
end

function ShiftController.start()
	local player = Players.LocalPlayer
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local dayEvent = remotes:WaitForChild("DayEvent") :: RemoteEvent
	local shiftEvent = remotes:WaitForChild("ShiftEvent") :: RemoteEvent
	local crewEvent = remotes:WaitForChild("CrewEvent") :: RemoteEvent
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local crewState = ReplicatedStorage:WaitForChild("CrewState")

	local ui = ShiftController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local token = 0
	local voted, leaving = false, false
	local message: string? = nil

	ui.PlayAgain.Activated:Connect(function()
		voted = true
		shiftEvent:FireServer("PlayAgain")
	end)
	ui.Exit.Activated:Connect(function()
		leaving = true
		message = nil
		crewEvent:FireServer("ExitToLobby")
	end)
	crewEvent.OnClientEvent:Connect(function(kind: any)
		if kind == "ExitFailed" and leaving then
			leaving = false
			message = "Could not reach the lobby, try again"
			ShiftController.showChoice(ui, crewState:GetAttribute("CanExitToLobby") == true)
		end
	end)

	local function showResult(result: any)
		token += 1
		local my = token
		voted, leaving, message = false, false, nil
		local summary = Shift.summaryLines(result)
		ShiftController.begin(ui, summary)
		task.spawn(function()
			task.wait(GameOverScene.introSeconds(Config.GameOver, if type(result) == "table" then result.Reason else nil)) -- the scene first
			if my ~= token then
				return
			end
			ShiftController.showPanel(ui)
			for shown = 1, #summary.Lines do
				task.wait(Config.Shift.RevealStepSeconds)
				if my ~= token then
					return
				end
				ShiftController.reveal(ui, summary, shown)
			end
			local canExit = crewState:GetAttribute("CanExitToLobby") == true
			ShiftController.showChoice(ui, canExit)
			while my == token do
				ShiftController.syncCursor(UserInputService, ui)
				local endsAt = dayState:GetAttribute("RoundOverEndsAt")
				local votes = dayState:GetAttribute("PlayAgainVotes")
				local needed = dayState:GetAttribute("PlayAgainNeeded")
				ShiftController.draw(ui, {
					Voted = voted,
					Leaving = leaving,
					Message = message,
					Votes = if type(votes) == "number" then votes else 0,
					Needed = if type(needed) == "number" then needed else nil,
					SecondsLeft = if type(endsAt) == "number" then endsAt - workspace:GetServerTimeNow() else nil,
					ToLobby = canExit,
				})
				task.wait(0.25)
			end
		end)
	end

	dayEvent.OnClientEvent:Connect(function(kind: any, _day: any, result: any)
		if kind == "RoundOver" then
			showResult(result)
		elseif kind == "Rank" then
			if type(result) == "string" and ui.Gui.Enabled then
				ShiftController.showRank(ui, string.sub(result, 1, 80))
			end
		elseif kind == "DayStart" then
			token += 1
			if ui.Gui.Enabled then
				ShiftController.hide(ui)
				ShiftController.hideCursor(UserInputService)
			end
		end
	end)
end

return ShiftController
