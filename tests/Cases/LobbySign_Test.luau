-- Tests for ReplicatedStorage.Shared.LobbySign: the big wall sign over each lobby pad (a huge number
-- or TUTORIAL, a word under it, a status bar in the state color) and the number painted on the pad.
-- Simple design the user asked for on 2026-12-06: big readable text, nothing else.
return function(t)
	local Shared = game:GetService("ReplicatedStorage").Shared
	local LobbySign = require(Shared.LobbySign)
	local Lobby = require(Shared.Lobby)
	local Palette = require(Shared.Palette)
	local expect = t.expect

	local function makeSign(): Part
		local sign = Instance.new("Part")
		sign.Size = Vector3.new(14, 7, 0.4)
		return sign
	end

	t.test("build: a SurfaceGui LobbySign on the sign's front with the big texts and the status bar", function()
		local sign = makeSign()
		local ui = LobbySign.build(sign)
		expect.equal(ui.Gui.Name, "LobbySign")
		expect.equal(ui.Gui.Parent, sign)
		expect.equal(ui.Gui.Face, Enum.NormalId.Front)
		expect.equal(ui.Gui.LightInfluence, 0) -- readable in any light
		for _, part in { ui.Top, ui.Bottom, ui.Status, ui.StatusText } do
			expect.truthy(part:IsDescendantOf(ui.Gui))
		end
		expect.truthy(ui.Top.TextScaled)
		sign:Destroy()
	end)

	-- TextScaled stops at 100 px: with too many pixels per stud the "huge" number comes out small
	local function fits(label: TextLabel, gui: SurfaceGui, part: BasePart, faceHeight: number): boolean
		local _ = part
		local px = faceHeight * gui.PixelsPerStud * label.Size.Y.Scale
		local parent = label.Parent
		while parent and parent:IsA("GuiObject") do
			px *= parent.Size.Y.Scale
			parent = parent.Parent
		end
		return px <= 100
	end

	t.test("build: the big number can fill its whole box (not capped by the 100 px TextScaled limit)", function()
		local sign = makeSign()
		local ui = LobbySign.build(sign)
		expect.truthy(fits(ui.Top, ui.Gui, sign, sign.Size.Y))
		expect.truthy(ui.Top.Size.Y.Scale * sign.Size.Y >= 3.5) -- at least 3.5 studs tall
		sign:Destroy()
	end)

	t.test("paintPad: the number fills most of a 10-stud pad", function()
		local pad = Instance.new("Part")
		pad.Size = Vector3.new(10, 0.2, 10)
		local label = LobbySign.paintPad(pad, "2")
		local gui = label:FindFirstAncestorOfClass("SurfaceGui") :: SurfaceGui
		expect.truthy(fits(label, gui, pad, pad.Size.Z))
		pad:Destroy()
	end)

	t.test("build twice / over an older sign gui: only one gui stays", function()
		local sign = makeSign()
		local old = Instance.new("SurfaceGui")
		old.Name = "GateSign"
		old.Parent = sign
		LobbySign.build(sign)
		LobbySign.build(sign)
		local count = 0
		for _, child in sign:GetChildren() do
			if child:IsA("SurfaceGui") then
				count += 1
			end
		end
		expect.equal(count, 1)
		sign:Destroy()
	end)

	t.test("show: the headline and the status; the bar takes the state color", function()
		local sign = makeSign()
		local ui = LobbySign.build(sign)
		LobbySign.show(ui, { Top = "2", Bottom = "PLAYERS" }, { State = "Waiting", Text = "WAITING 1 / 2" }, nil)
		expect.equal(ui.Top.Text, "2")
		expect.equal(ui.Bottom.Text, "PLAYERS")
		expect.equal(ui.StatusText.Text, "WAITING 1 / 2")
		expect.equal(ui.Status.BackgroundColor3, Lobby.stateColor("Waiting", nil))
		expect.equal(ui.Top.TextColor3, Palette.HazardYellow)
		LobbySign.show(ui, { Top = "2", Bottom = "PLAYERS" }, { State = "Countdown", Text = "STARTING IN 3" }, nil)
		expect.equal(ui.Status.BackgroundColor3, Palette.StatusGreen)
		LobbySign.show(ui, { Top = "2", Bottom = "PLAYERS" }, { State = "Error", Text = "TELEPORT FAILED" }, nil)
		expect.equal(ui.Status.BackgroundColor3, Palette.AlarmRed)
		sign:Destroy()
	end)

	t.test("show: the tutorial sign is blue", function()
		local sign = makeSign()
		local ui = LobbySign.build(sign)
		LobbySign.show(ui, { Top = "TUTORIAL", Bottom = "LEARN TO PLAY" }, { State = "Waiting", Text = "STAND ON THE PAD" }, "Tutorial")
		expect.equal(ui.Top.TextColor3, Palette.ReactorBlue)
		expect.equal(ui.Status.BackgroundColor3, Palette.ReactorBlue)
		sign:Destroy()
	end)

	t.test("paintPad: the number lies on the pad's top, dark on the pad color", function()
		local pad = Instance.new("Part")
		pad.Size = Vector3.new(10, 0.2, 10)
		local label = LobbySign.paintPad(pad, "3")
		local gui = label:FindFirstAncestorOfClass("SurfaceGui")
		expect.truthy(gui ~= nil)
		expect.equal((gui :: SurfaceGui).Face, Enum.NormalId.Top)
		expect.equal(label.Text, "3")
		expect.equal(label.TextColor3, Palette.Outline)
		LobbySign.paintPad(pad, "3") -- again: replaced, not doubled
		local count = 0
		for _, child in pad:GetChildren() do
			if child:IsA("SurfaceGui") then
				count += 1
			end
		end
		expect.equal(count, 1)
		pad:Destroy()
	end)
end
