--!strict
-- The player's character is built bigger than the default R6 body (Config.Character.Scale), so the
-- first-person eye sits right for the map. The camera keeps its normal place in the head; the
-- body and its hitbox grow with it (Model:ScaleTo).
local CharacterScale = {}

local R6_EYE = 4.5 -- studs from the floor to the middle of a default R6 head

-- How high the eye of a character of this scale is above the floor.
function CharacterScale.eyeHeight(scale: number): number
	return R6_EYE * scale
end

-- Makes the character `scale` times the default size. ScaleTo sets an absolute scale, so applying
-- it again changes nothing. Returns false (and changes nothing) for a missing character, one
-- without a Humanoid, or a scale that is not a positive finite number.
function CharacterScale.apply(character: Model?, scale: number): boolean
	if character == nil or character:FindFirstChildOfClass("Humanoid") == nil then
		return false
	end
	if type(scale) ~= "number" or scale ~= scale or scale <= 0 or scale == math.huge then
		return false
	end
	character:ScaleTo(scale)
	return true
end

return CharacterScale
