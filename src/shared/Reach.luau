--!strict
-- Server-side reach checks for devices (monitors, microphone). The server measures, never the client.

local Reach = {}

function Reach.isAlive(character: Model?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- Studs from the character's root to `target`; nil when there is no living character.
function Reach.getDistance(character: Model?, target: Vector3): number?
	if character == nil or not Reach.isAlive(character) then
		return nil
	end
	local root = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	return (root.Position - target).Magnitude
end

return Reach
