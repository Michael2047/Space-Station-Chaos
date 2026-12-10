--!strict
-- The Poop prompt on a toilet seat (ToiletServer) is off for everyone. While this player sits on a
-- toilet it is turned on here, so only they see it; standing up turns it off again. Roblox hides
-- prompts that are off screen and the first-person camera looks wherever it looked before sitting
-- down, so on this screen only the prompt's spot follows the view. The server still checks that
-- whoever presses it really sits on that toilet.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SPOT_OFFSET = Vector3.new(0, -0.9, -3) -- studs from the camera: ahead, a little below the middle

local ToiletController = {}

-- Where the prompt's spot goes for this camera.
function ToiletController.spotPosition(camera: CFrame): Vector3
	return camera * SPOT_OFFSET
end

-- The Poop prompt of a toilet seat; nil for any other seat or for nothing.
function ToiletController.poopPromptFor(seat: Instance?): ProximityPrompt?
	if seat == nil or seat.Name ~= "ToiletSeat" then
		return nil
	end
	local prompt = seat:FindFirstChild("PoopPrompt", true) -- on the spot in front of the seat
	if prompt and prompt:IsA("ProximityPrompt") then
		return prompt
	end
	return nil
end

function ToiletController.start()
	local current: ProximityPrompt? = nil
	local follow: RBXScriptConnection? = nil
	local function show(prompt: ProximityPrompt?)
		if current and current ~= prompt then
			current.Enabled = false
		end
		if follow then
			follow:Disconnect()
			follow = nil
		end
		current = prompt
		if prompt then
			prompt.Enabled = true
			local spot = prompt.Parent
			if spot and spot:IsA("Attachment") then
				follow = RunService.RenderStepped:Connect(function()
					local camera = workspace.CurrentCamera
					if camera and spot.Parent then
						spot.WorldPosition = ToiletController.spotPosition(camera.CFrame)
					end
				end)
			end
		end
	end

	local function onCharacter(character: Model)
		show(nil)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid == nil or not humanoid:IsA("Humanoid") then
			return
		end
		humanoid.Seated:Connect(function(active: boolean, seatPart: BasePart?)
			show(if active then ToiletController.poopPromptFor(seatPart) else nil)
		end)
	end

	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end
end

return ToiletController
