-- Tests for ReplicatedStorage.Shared.Palette: the fixed colors of the art brief.
return function(t)
	local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
	local expect = t.expect

	local NAMES = {
		"Outline", "ReactorBlue", "CoreGlow", "HazardYellow", "ToxicLime", "StatusGreen", "AlarmRed",
		"RustOrange", "CrateWood", "SteelGray", "Graphite", "Concrete", "PaperCream", "PanelDark", "Screen",
	}

	t.test("every palette color is a Color3", function()
		for _, name in NAMES do
			expect.equal(typeof(Palette[name]), "Color3")
		end
	end)

	t.test("the brief's hex values are kept", function()
		expect.equal(Palette.Outline:ToHex():upper(), "1B1F27")
		expect.equal(Palette.ReactorBlue:ToHex():upper(), "2F8CFF")
		expect.equal(Palette.HazardYellow:ToHex():upper(), "FFC531")
		expect.equal(Palette.AlarmRed:ToHex():upper(), "E8413C")
		expect.equal(Palette.StatusGreen:ToHex():upper(), "7EE04B")
		expect.equal(Palette.PaperCream:ToHex():upper(), "F2E9D0")
	end)

	t.test("no color is pure white (the brief bans white)", function()
		for _, name in NAMES do
			local c = Palette[name]
			expect.falsy(c.R > 0.98 and c.G > 0.98 and c.B > 0.98)
		end
	end)

	t.test("the palette is read-only", function()
		expect.throws(function()
			Palette.Outline = Color3.new(1, 1, 1)
		end)
	end)
end
