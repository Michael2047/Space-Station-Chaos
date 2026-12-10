--!strict
-- A small hint at the bottom of the screen while you sit on a bunk bed (BunkServer's BunkSeat):
-- "[Space] Get down" (phones: the jump button). Jumping gets you off; the server puts you on the floor.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local BunkController = {}

local SEAT_NAME = "BunkSeat"
local BOTTOM = 116 -- px from the bottom: above the inventory bar and its hint line

-- The hint for the seat you sit on (its name), or nil when it is not a bunk seat.
function BunkController.hintText(seatName: string?, touch: boolean): string?
	if seatName ~= SEAT_NAME then
		return nil
	end
	return if touch then "Tap Jump to get down" else "[Space] Get down"
end

-- The (hidden) hint: a ScreenGui with one small label at the bottom middle.
function BunkController.makeHint(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "BunkHint"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Name = "Hint"
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.new(0.5, 0, 1, -BOTTOM)
	label.Size = UDim2.fromOffset(300, 20)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTransparency = 0.15
	label.TextStrokeTransparency = 0.5
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.Text = ""
	label.Parent = gui
	return gui
end

function BunkController.start()
	local player = Players.LocalPlayer
	local gui = BunkController.makeHint()
	local label = gui:FindFirstChild("Hint") :: TextLabel
	gui.Parent = player:WaitForChild("PlayerGui")

	local seatConn: RBXScriptConnection? = nil
	local function watch(character: Model)
		if seatConn then
			seatConn:Disconnect()
		end
		gui.Enabled = false
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not (humanoid and humanoid:IsA("Humanoid")) then
			return
		end
		local function refresh()
			local seat = humanoid.SeatPart
			local text = BunkController.hintText(seat and seat.Name, UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
			label.Text = text or ""
			gui.Enabled = text ~= nil
		end
		seatConn = humanoid:GetPropertyChangedSignal("SeatPart"):Connect(refresh)
		refresh()
	end
	if player.Character then
		task.spawn(watch, player.Character)
	end
	player.CharacterAdded:Connect(watch)
end

return BunkController
