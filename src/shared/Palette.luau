--!strict
-- The fixed colors of the art brief (style guide v0.2). Color rule: blue = power / water,
-- yellow = caution / something to press, lime = toxic, red = emergency; green only for OK.
-- Nothing is pure white: light text uses PaperCream.

return table.freeze({
	Outline = Color3.fromHex("1B1F27"), -- the thick dark outline
	ReactorBlue = Color3.fromHex("2F8CFF"),
	CoreGlow = Color3.fromHex("6FE6FF"),
	HazardYellow = Color3.fromHex("FFC531"),
	ToxicLime = Color3.fromHex("A6FF4D"),
	StatusGreen = Color3.fromHex("7EE04B"),
	AlarmRed = Color3.fromHex("E8413C"),
	RustOrange = Color3.fromHex("D2732B"),
	CrateWood = Color3.fromHex("B7792F"),
	SteelGray = Color3.fromHex("8A94A3"),
	Graphite = Color3.fromHex("4A515C"),
	Concrete = Color3.fromHex("C8C2B4"),
	PaperCream = Color3.fromHex("F2E9D0"),
	-- UI panels (darker steps of Graphite)
	PanelDark = Color3.fromHex("39404B"), -- title plate, idle buttons
	Screen = Color3.fromHex("232933"), -- inset screens, dials, tracks
	Muted = Color3.fromHex("A9B0BA"), -- hints
})
