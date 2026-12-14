--!strict
-- The team's Power Money in the top right corner (top of the HUD's right column): a steel plate with a coin stack, the TEAM tag
-- and the balance, and under it the earnings of the day so far (paid next morning). With fines due
-- tonight (DayState.FineTonight) that line is the forecast instead: "Tonight: +31 - fines 620 = -509",
-- green when the money covers them, red and blinking when the station will go bankrupt and the day
-- is in its last Config.Economy.ForecastAlarmSeconds (Economy.forecastText, user 2026-12-07). Built by HudKit. Reads ReplicatedStorage.DayState;
-- decides nothing itself.
-- Under it (user, 2026-12-10): the distance from Earth (DayState.Distance, km) and, while the server
-- counts down an out-of-fuel end (DayState.OutOfFuelEndsAt, server time), "OUT OF FUEL 0:23" in red.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Flight = require(ReplicatedStorage.Shared.Flight)
local Storm = require(ReplicatedStorage.Shared.Storm)

local HudKit = require(script.Parent.HudKit)

local MoneyController = {}

function MoneyController.start()
	local player = Players.LocalPlayer
	local state = ReplicatedStorage:WaitForChild("DayState")
	local facility = ReplicatedStorage:WaitForChild("FacilityState")

	-- top of the HUD's right column (on a phone the bars stack under it: StatusController)
	local column = HudKit.rightColumn(player:WaitForChild("PlayerGui"))
	HudKit.autoScale(column:FindFirstChildOfClass("UIScale") :: UIScale, Config.Hud)
	local money = HudKit.makeMoneyPanel()
	money.Frame:SetAttribute("TourArea", "Money") -- the training's HUD tour lights it up (TutorialController)
	money.Frame.LayoutOrder = 1
	money.Frame.Parent = column

	local mood: Economy.ForecastMood = "Normal"
	local function redraw()
		local balance = state:GetAttribute("Money")
		money.Amount.Text = Economy.formatMoney(balance)
		local earned = state:GetAttribute("EarnedToday")
		local text
		local endsAt = state:GetAttribute("DayEndsAt")
		local secondsLeft = if type(endsAt) == "number" then endsAt - workspace:GetServerTimeNow() else nil
		text, mood = Economy.forecastText(balance, earned, state:GetAttribute("FineTonight"), secondsLeft, Config.Economy.ForecastAlarmSeconds)
		money.Today.Text = text
		money.Today.Visible = type(earned) == "number"
		HudKit.setForecastMood(money.Today, mood, os.clock())
		local view = Flight.hudView(state:GetAttribute("Distance"), state:GetAttribute("OutOfFuelEndsAt"), workspace:GetServerTimeNow(), Config.Flight)
		view.Distance ..= Storm.hudSuffix(facility:GetAttribute("ShieldsUp"), Config.Storm) -- the shields slow the ship
		HudKit.setFlight(money, view)
	end
	state.AttributeChanged:Connect(redraw)
	redraw()
	local nextCheck = 0
	RunService.Heartbeat:Connect(function()
		if mood == "Bankrupt" then
			HudKit.setForecastMood(money.Today, mood, os.clock())
		end
		if os.clock() >= nextCheck then -- the alarm starts (and the fuel countdown ticks) by time alone
			nextCheck = os.clock() + 0.25
			redraw()
		end
	end)
end

return MoneyController
