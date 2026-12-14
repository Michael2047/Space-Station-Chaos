--!strict
-- Client side of the day cycle: the task panel at the top of the HUD's left column (HudKit), the
-- day timer in the top center (with the Tired / adrenaline / coffee lines under it). The end-of-day
-- screen: DaySummaryController; the end of a shift: ShiftController.
-- A new day slides the task panel in and flashes it; a task done flashes its row (Config.Hud).
-- Config.Hud.TaskPanelKey (T) or a tap on the panel folds it to one line (Shared.Hud.taskSummary);
-- a new day opens it again. On a phone it starts folded (and stays so on joining), only as wide
-- as its line, so the minimap fits under it (user, 2026-12-08).
-- Reads what the server publishes (ReplicatedStorage.DayState, player attribute TiredUntil);
-- decides nothing itself.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local AlertPlates = require(ReplicatedStorage.Shared.AlertPlates)
local Config = require(ReplicatedStorage.Shared.Config)
local Consumables = require(ReplicatedStorage.Shared.Consumables)
local DayCycle = require(ReplicatedStorage.Shared.DayCycle)
local Fire = require(ReplicatedStorage.Shared.Fire)
local Hud = require(ReplicatedStorage.Shared.Hud)
local Palette = require(ReplicatedStorage.Shared.Palette)

local HudKit = require(script.Parent.HudKit)

local DayController = {}

local TOGGLE_ACTION = "ToggleTaskPanel"

function DayController.start()
	local player = Players.LocalPlayer
	local state = ReplicatedStorage:WaitForChild("DayState")
	local cfg = Config.Hud
	local playerGui = player:WaitForChild("PlayerGui")

	-- the task panel, top of the left column (the bars stack under it)
	local column = HudKit.leftColumn(playerGui)
	HudKit.autoScale(column:FindFirstChildOfClass("UIScale") :: UIScale, cfg)
	local panel = HudKit.makeTaskPanel()
	HudKit.setPanelTransparency(panel, cfg.TaskPanelTransparency) -- solid only on a day start
	panel.Holder.LayoutOrder = 1
	panel.Holder:SetAttribute("TourArea", "Tasks") -- the training's HUD tour lights it up (TutorialController)
	panel.Holder.Parent = column

	local gui = Instance.new("ScreenGui")
	gui.Name = "DayGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10

	-- day timer, top center
	local timer = Instance.new("TextLabel")
	timer.Name = "DayTimer"
	timer.AnchorPoint = Vector2.new(0.5, 0)
	timer.Position = UDim2.new(0.5, 0, 0, 12)
	timer.Size = UDim2.fromOffset(120, 40)
	timer.AutomaticSize = Enum.AutomaticSize.X
	timer.BackgroundColor3 = Palette.Screen
	timer.BackgroundTransparency = 0.1
	timer.TextColor3 = Palette.PaperCream
	timer.Font = Enum.Font.FredokaOne
	timer.TextSize = 28
	timer.Visible = false
	timer:SetAttribute("TourArea", "Timer") -- the training's HUD tour lights it up (TutorialController)
	local timerCorner = Instance.new("UICorner")
	timerCorner.CornerRadius = UDim.new(0, 10)
	timerCorner.Parent = timer
	local timerStroke = Instance.new("UIStroke")
	timerStroke.Color = Palette.Outline
	timerStroke.Thickness = 2
	timerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	timerStroke.Parent = timer
	local timerPadding = Instance.new("UIPadding")
	timerPadding.PaddingLeft = UDim.new(0, 16)
	timerPadding.PaddingRight = UDim.new(0, 16)
	timerPadding.Parent = timer
	timer.Parent = gui

	-- Tired line under the timer (only for this player)
	local tiredLabel = Instance.new("TextLabel")
	tiredLabel.Name = "TiredStatus"
	tiredLabel.AnchorPoint = Vector2.new(0.5, 0)
	tiredLabel.Position = UDim2.new(0.5, 0, 0, 58)
	tiredLabel.Size = UDim2.fromOffset(240, 26)
	tiredLabel.BackgroundTransparency = 1
	tiredLabel.TextColor3 = Color3.fromRGB(255, 200, 90)
	tiredLabel.TextStrokeTransparency = 0.4
	tiredLabel.Font = Enum.Font.GothamBold
	tiredLabel.TextSize = 18
	tiredLabel.Visible = false
	tiredLabel.Parent = gui

	-- adrenaline line under the Tired line (only for this player)
	local boostLabel = tiredLabel:Clone()
	boostLabel.Name = "AdrenalineStatus"
	boostLabel.Position = UDim2.new(0.5, 0, 0, 82)
	boostLabel.TextColor3 = Color3.fromRGB(255, 110, 110)
	boostLabel.Parent = gui

	-- coffee line under the adrenaline line (only for this player)
	local coffeeLabel = tiredLabel:Clone()
	coffeeLabel.Name = "CoffeeStatus"
	coffeeLabel.Position = UDim2.new(0.5, 0, 0, 106)
	coffeeLabel.TextColor3 = Color3.fromRGB(210, 160, 110)
	coffeeLabel.Parent = gui

	gui.Parent = playerGui

	-- while the reactor alarm or a fire shows its plate (Shared.AlertPlates) right under the timer,
	-- the status lines move down to make room for them
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local statusLines = { { tiredLabel, 58 }, { boostLabel, 82 }, { coffeeLabel, 106 } }
	local function placeStatusLines()
		local burning = Fire.anyBurning(facility:GetAttributes(), Config.Fire.Systems)
		local phase = facility:GetAttribute("StormPhase")
		local stormShows = phase == "Warning" or phase == "Storm"
		local shift = AlertPlates.layout(facility:GetAttribute("ReactorAlarm") == true, burning, Config.AlertPlates, stormShows).Shift
		for _, line in statusLines do
			(line[1] :: TextLabel).Position = UDim2.new(0.5, 0, 0, (line[2] :: number) + shift)
		end
	end
	facility.AttributeChanged:Connect(placeStatusLines)
	placeStatusLines()

	local NORMAL_TIMER = Palette.PaperCream
	local BEDTIME_TIMER = Palette.AlarmRed

	local shownTasksJson: any = nil
	local shownDay: any = nil
	local shownTasks: { DayCycle.ShownTask } = {}
	-- a phone starts folded so the minimap fits under the panel (user, 2026-12-08)
	local phone = Hud.isPhone(UserInputService.TouchEnabled, UserInputService.KeyboardEnabled)
	local collapsed = Hud.startsCollapsed(phone)

	local function applyCollapsed()
		HudKit.setTasksCollapsed(
			panel,
			collapsed,
			Hud.taskSummary(shownDay, shownTasks),
			Hud.toggleHint(collapsed, cfg.TaskPanelKey, phone)
		)
	end
	applyCollapsed()

	local function toggle()
		collapsed = Hud.tasksCollapsed(collapsed, "Toggle")
		applyCollapsed()
	end
	ContextActionService:BindAction(TOGGLE_ACTION, function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			toggle()
		end
		return Enum.ContextActionResult.Pass
	end, false, cfg.TaskPanelKey)
	panel.Toggle.Activated:Connect(toggle)

	-- the task panel: redrawn when the list or the day changes
	local function redrawTasks()
		local tasksJson = state:GetAttribute("Tasks")
		local day = state:GetAttribute("Day")
		if tasksJson == shownTasksJson and day == shownDay then
			return
		end
		local tasks = DayCycle.decodeTasks(tasksJson)
		local newDay = day ~= shownDay
		local joining = shownDay == nil -- the first day seen: the panel stays as it starts
		local flashes = if newDay then {} else Hud.newlyDone(shownTasks, tasks)
		shownTasksJson, shownDay, shownTasks = tasksJson, day, tasks
		if newDay then
			-- a new day: the new list is seen
			collapsed = Hud.tasksCollapsed(collapsed, if joining then "Join" else "NewDay")
		end
		local rows = HudKit.showTasks(panel, Hud.taskRows(day, tasks))
		applyCollapsed()
		for key in flashes do
			local row = rows[key]
			if row then
				HudKit.flashRow(row, cfg)
			end
		end
		if newDay and type(day) == "number" then
			HudKit.playDayStart(panel, cfg) -- a new day (or joining): make the list hard to miss
		end
	end

	local function redraw()
		local now = workspace:GetServerTimeNow()
		redrawTasks()

		local dayEndsAt = state:GetAttribute("DayEndsAt")
		-- DayFrozenSeconds: a training day, the timer stands still
		local text = DayCycle.timerText(now, dayEndsAt, state:GetAttribute("BedtimeEndsAt"), state:GetAttribute("DayFrozenSeconds"))
		timer.Text = text
		timer.Visible = text ~= ""
		timer.TextColor3 = if type(dayEndsAt) == "number" and now >= dayEndsAt then BEDTIME_TIMER else NORMAL_TIMER

		local tiredText = DayCycle.tiredText(now, player:GetAttribute("TiredUntil"))
		tiredLabel.Text = tiredText
		tiredLabel.Visible = tiredText ~= ""

		local boostText = Consumables.boostText(now, player:GetAttribute("AdrenalineUntil"))
		boostLabel.Text = boostText
		boostLabel.Visible = boostText ~= ""

		local coffeeText = Consumables.boostText(now, player:GetAttribute("CoffeeUntil"), "COFFEE")
		coffeeLabel.Text = coffeeText
		coffeeLabel.Visible = coffeeText ~= ""
	end
	state.AttributeChanged:Connect(redraw)
	player.AttributeChanged:Connect(redraw)
	task.spawn(function()
		while true do
			redraw() -- the timers tick every second
			task.wait(0.25)
		end
	end)
end

return DayController
