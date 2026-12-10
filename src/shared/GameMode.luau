--!strict
-- Is this station server a training shift (the tutorial chosen in the lobby)?
-- CrewServer sets ReplicatedStorage.CrewState.Tutorial before the other systems start.
-- Training: the reactor can't explode, the day timer stands still, nothing breaks by itself
-- (TutorialServer breaks things on its steps) and a player who dies gets up again.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameMode = {}

-- state: CrewState (tests pass their own); by default ReplicatedStorage.CrewState.
function GameMode.isTutorial(state: Instance?): boolean
	if state == nil then
		return false
	end
	return state:GetAttribute("Tutorial") == true
end

-- The live server's answer.
function GameMode.tutorial(): boolean
	return GameMode.isTutorial(ReplicatedStorage:FindFirstChild("CrewState"))
end

return GameMode
