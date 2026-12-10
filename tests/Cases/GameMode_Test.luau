-- Tests for ReplicatedStorage.Shared.GameMode: is this station server a training shift?
-- CrewServer sets CrewState.Tutorial before the other systems start; they ask GameMode.
return function(t)
	local GameMode = require(game:GetService("ReplicatedStorage").Shared.GameMode)
	local expect = t.expect

	t.test("isTutorial reads the Tutorial attribute", function()
		local state = Instance.new("Folder")
		expect.falsy(GameMode.isTutorial(state))
		state:SetAttribute("Tutorial", true)
		expect.truthy(GameMode.isTutorial(state))
		state:SetAttribute("Tutorial", "yes") -- only true counts
		expect.falsy(GameMode.isTutorial(state))
		state:Destroy()
	end)

	t.test("isTutorial without a state is false", function()
		expect.falsy(GameMode.isTutorial(nil))
	end)
end
