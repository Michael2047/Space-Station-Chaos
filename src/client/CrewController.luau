--!strict
-- Lobby on the station's client:
--  * a black "WAITING FOR CREW 2/3" screen while CrewState.Waiting is set;
--  * EXIT TO LOBBY at the end of a shift is on the end screen (ShiftController).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CrewController = {}

function CrewController.start()
	local player = Players.LocalPlayer
	local state = ReplicatedStorage:WaitForChild("CrewState")

	local gui = Instance.new("ScreenGui")
	gui.Name = "CrewGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20 -- above the HUD (the end-of-day screen never shows while waiting for the crew)
	gui.Parent = player:WaitForChild("PlayerGui")

	local waiting = Instance.new("TextLabel")
	waiting.Name = "Waiting"
	waiting.Size = UDim2.fromScale(1, 1)
	waiting.BackgroundColor3 = Color3.new(0, 0, 0)
	waiting.BorderSizePixel = 0
	waiting.Font = Enum.Font.GothamBold
	waiting.TextSize = 36
	waiting.TextColor3 = Color3.fromRGB(255, 210, 60)
	waiting.Visible = false
	waiting.Parent = gui

	local function refreshWaiting()
		local text = state:GetAttribute("Waiting")
		waiting.Visible = type(text) == "string"
		waiting.Text = if type(text) == "string" then text else ""
	end
	state:GetAttributeChangedSignal("Waiting"):Connect(refreshWaiting)
	refreshWaiting()
end

return CrewController
