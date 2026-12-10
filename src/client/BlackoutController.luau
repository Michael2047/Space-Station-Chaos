--!strict
-- Client side of blackouts: a red line at the bottom of the screen with the time without power.
-- Reads FacilityState (Blackout, BlackoutSince); the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Power = require(ReplicatedStorage.Shared.Power)

local BlackoutController = {}

-- Where the line sits (its bottom edge). In the training shift: above the tutorial panel
-- (TutorialController: bottom at 97 % of the screen, 130 px tall), with a 10 px gap.
function BlackoutController.linePosition(tutorial: boolean): UDim2
	return if tutorial then UDim2.new(0.5, 0, 0.97, -140) else UDim2.new(0.5, 0, 1, -90)
end

function BlackoutController.start()
	local player = Players.LocalPlayer
	local facility = ReplicatedStorage:WaitForChild("FacilityState")

	local gui = Instance.new("ScreenGui")
	gui.Name = "BlackoutGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5

	local line = Instance.new("TextLabel")
	line.AnchorPoint = Vector2.new(0.5, 1)
	line.Position = BlackoutController.linePosition(GameMode.tutorial())
	line.Size = UDim2.fromOffset(560, 40)
	line.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
	line.BackgroundTransparency = 0.2
	line.TextColor3 = Color3.new(1, 1, 1)
	line.Font = Enum.Font.GothamBold
	line.TextSize = 20
	line.Visible = false
	line.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	task.spawn(function()
		while true do
			if facility:GetAttribute("Blackout") == true then
				local since = facility:GetAttribute("BlackoutSince")
				local off = if type(since) == "number" then workspace:GetServerTimeNow() - since else nil
				line.Text = Power.statusText(off)
				line.Visible = true
			else
				line.Visible = false
			end
			task.wait(0.5)
		end
	end)
end

return BlackoutController
