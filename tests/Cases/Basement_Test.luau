-- Tests for ReplicatedStorage.Shared.Basement: pressure regulator rules.
return function(t)
	local Basement = require(game:GetService("ReplicatedStorage").Shared.Basement)
	local expect = t.expect

	-- The valve is a mini game now (Shared.ValveGame); the slider rules are gone.
	t.test("the valve slider rules are gone", function()
		expect.equal((Basement :: any).sanitizeValve, nil)
		expect.equal((Basement :: any).valveText, nil)
	end)

	-- Displays in the basement

	t.test("regulatorText shows the excess pressure", function()
		expect.equal(Basement.regulatorText(12.4), "EXCESS PRESSURE: 12 bar")
		expect.equal(Basement.regulatorText(nil), "EXCESS PRESSURE: --")
	end)
end
