--!strict
-- Keeps the first-person camera out of ceilings and walls (Config.CameraGuard). The client casts a
-- ray from a point inside the body to the eye; when it hits something, the eye is pulled back to
-- Margin in front of the hit. Jumping off tall furniture could push the head into the roof and show
-- the sky.
local CameraGuard = {}

-- The eye to use. from: a point inside the body; eye: where the camera wants to be; hitDistance:
-- how far along from -> eye the ray hit something (nil: nothing); margin: room kept in front of it.
function CameraGuard.clampEye(from: Vector3, eye: Vector3, hitDistance: number?, margin: number): Vector3
	if hitDistance == nil or hitDistance ~= hitDistance or hitDistance < 0 or hitDistance == math.huge then
		return eye
	end
	local offset = eye - from
	local length = offset.Magnitude
	if length < 1e-6 then
		return eye
	end
	local allowed = math.clamp(hitDistance - margin, 0, length)
	return from + offset.Unit * allowed
end

local function rootOf(model: Instance?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Where the ray starts: the body the camera follows (camera.CameraSubject), not always your own.
-- While dead you watch a teammate; your body still lies where you died, and a ray from it would
-- pull the camera back through the walls of that room. Returns the part and what the ray ignores
-- (both bodies); nil when there is no body at all.
function CameraGuard.focus(subject: Instance?, character: Model?): (BasePart?, { Instance })
	local ignore: { Instance } = {}
	if character then
		table.insert(ignore, character)
	end
	if subject and subject:IsA("BasePart") then
		table.insert(ignore, subject)
		return subject, ignore
	end
	if subject and subject:IsA("Humanoid") then
		local body = subject.Parent
		local root = rootOf(body)
		if body and root then
			if body ~= character then
				table.insert(ignore, body)
			end
			return root, ignore
		end
	end
	return rootOf(character), ignore
end

return CameraGuard
