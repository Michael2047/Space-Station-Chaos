-- Tests for StarterPlayerScripts.Client.PanelKit: the shared "station panel" look of the mini game
-- windows (frame, title plate, hazard stripe, stop button, LED, stamp, error shake).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Palette = require(ReplicatedStorage.Shared.Palette)
	local Config = require(ReplicatedStorage.Shared.Config)
	local PanelKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.PanelKit)
	local expect = t.expect

	local function window(opts: any?)
		return PanelKit.makeWindow(opts or { GuiName = "TestGui", Size = Vector2.new(400, 300), Title = "Test panel", Tag = "T-01" })
	end

	t.test("makeWindow builds a hidden gui with a graphite window, title plate and a Modal stop button", function()
		local ui = window()
		expect.equal(ui.Gui.Name, "TestGui")
		expect.falsy(ui.Gui.Enabled)
		expect.falsy(ui.Gui.ResetOnSpawn)
		expect.equal(ui.Window.Parent, ui.Gui)
		expect.equal(ui.Window.Name, "Window")
		expect.equal(ui.Window.Size, UDim2.fromOffset(400, 300))
		expect.equal(ui.Window.BackgroundColor3, Palette.Graphite)
		expect.truthy(ui.Window.Active)
		local stroke = ui.Window:FindFirstChildOfClass("UIStroke")
		expect.truthy(stroke ~= nil)
		expect.equal(stroke.Color, Palette.Outline)
		expect.truthy(stroke.Thickness >= 3)
		-- title in capitals on the plate, the tag on a steel plate
		expect.equal(ui.Title.Text, "TEST PANEL")
		expect.truthy(ui.Title:IsDescendantOf(ui.Window))
		expect.equal(ui.Tag.Text, "T-01")
		-- close = red stop button, frees the mouse in first person
		expect.truthy(ui.Close:IsA("TextButton"))
		expect.truthy(ui.Close.Modal)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		ui.Gui:Destroy()
	end)

	t.test("makeWindow: no tag, a custom position and display order", function()
		local ui = window({ GuiName = "G", Size = Vector2.new(300, 200), Title = "x", Position = UDim2.fromScale(0.5, 0.6), DisplayOrder = 10 })
		expect.equal(ui.Tag, nil)
		expect.equal(ui.Window.Position, UDim2.fromScale(0.5, 0.6))
		expect.equal(ui.Gui.DisplayOrder, 10)
		ui.Gui:Destroy()
	end)

	t.test("the title plate has a hazard stripe and the content starts below it", function()
		local ui = window()
		local stripe = ui.Window:FindFirstChild("HazardStripe", true)
		expect.truthy(stripe ~= nil)
		expect.truthy(#stripe:GetChildren() >= 10)
		local bottom = stripe.Position.Y.Offset + stripe.Size.Y.Offset
		expect.truthy(PanelKit.TOP >= bottom)
		ui.Gui:Destroy()
	end)

	t.test("nothing in a new window is pure white", function()
		local ui = window()
		PanelKit.button(Instance.new("TextButton"))
		for _, d in ui.Gui:GetDescendants() do
			if d:IsA("GuiObject") and d.BackgroundTransparency < 1 then
				local c = d.BackgroundColor3
				expect.falsy(c.R > 0.98 and c.G > 0.98 and c.B > 0.98)
			end
			if d:IsA("TextLabel") or d:IsA("TextButton") then
				local c = d.TextColor3
				expect.falsy(c.R > 0.98 and c.G > 0.98 and c.B > 0.98)
			end
		end
		ui.Gui:Destroy()
	end)

	t.test("button: yellow with a dark outline and dark text; dim buttons are panel gray", function()
		local b = Instance.new("TextButton")
		b.Text = "go"
		PanelKit.button(b)
		expect.equal(b.BackgroundColor3, Palette.HazardYellow)
		expect.equal(b.TextColor3, Palette.Outline)
		expect.equal(b.Text, "GO")
		expect.equal(b:FindFirstChildOfClass("UIStroke").Color, Palette.Outline)
		local d = Instance.new("TextButton")
		PanelKit.button(d, "dim")
		expect.equal(d.BackgroundColor3, Palette.PanelDark)
		expect.equal(d.TextColor3, Palette.PaperCream)
		-- styling twice does not stack strokes
		PanelKit.button(b)
		local strokes = 0
		for _, c in b:GetChildren() do
			if c:IsA("UIStroke") then
				strokes += 1
			end
		end
		expect.equal(strokes, 1)
		b:Destroy()
		d:Destroy()
	end)

	t.test("screen: an inset dark frame with an outline", function()
		local f = Instance.new("Frame")
		PanelKit.screen(f)
		expect.equal(f.BackgroundColor3, Palette.Screen)
		expect.equal(f.BackgroundTransparency, 0)
		expect.equal(f:FindFirstChildOfClass("UIStroke").Color, Palette.Outline)
		f:Destroy()
	end)

	t.test("text roles set font and color", function()
		local l = Instance.new("TextLabel")
		PanelKit.text(l, "hint")
		expect.equal(l.TextColor3, Palette.Muted)
		expect.equal(l.FontFace.Family, PanelKit.FONT_BODY.Family)
		PanelKit.text(l, "num")
		expect.equal(l.FontFace.Family, PanelKit.FONT_NUM.Family)
		expect.equal(l.TextColor3, Palette.PaperCream)
		PanelKit.text(l, "title")
		expect.equal(l.FontFace.Family, PanelKit.FONT_TITLE.Family)
		l:Destroy()
	end)

	-- the status LED: yellow while playing, green when done, red on a mistake
	t.test("ledColor per state, unknown states play", function()
		expect.equal(PanelKit.ledColor("play"), Palette.HazardYellow)
		expect.equal(PanelKit.ledColor("done"), Palette.StatusGreen)
		expect.equal(PanelKit.ledColor("error"), Palette.AlarmRed)
		expect.equal(PanelKit.ledColor("nonsense" :: any), Palette.HazardYellow)
	end)

	t.test("addLed puts a lamp left of the status line; setState colors it and the text", function()
		local ui = window()
		local status = Instance.new("TextLabel")
		status.Position = UDim2.new(0, 16, 1, -40)
		status.Size = UDim2.new(1, -32, 0, 30)
		status.Parent = ui.Window
		local led = PanelKit.addLed(status)
		expect.equal(led.Parent, ui.Window)
		expect.truthy(status.Position.X.Offset > 16) -- moved right to make room for the lamp
		expect.truthy(led.Position.X.Offset < status.Position.X.Offset)
		PanelKit.setState(ui.Window, "error")
		expect.equal(led.BackgroundColor3, Palette.AlarmRed)
		PanelKit.setState(ui.Window, "done")
		expect.equal(led.BackgroundColor3, Palette.StatusGreen)
		expect.equal(status.TextColor3, Palette.StatusGreen)
		PanelKit.setState(ui.Window, "play")
		expect.equal(status.TextColor3, Palette.PaperCream)
		-- addLed twice keeps one lamp
		PanelKit.addLed(status)
		local count = 0
		for _, c in ui.Window:GetChildren() do
			if c.Name == "Led" then
				count += 1
			end
		end
		expect.equal(count, 1)
		ui.Gui:Destroy()
	end)

	t.test("showStamp shows a green stamp with the text, hideStamp hides it", function()
		local ui = window()
		PanelKit.showStamp(ui.Window, "Power restored", true)
		local stamp = ui.Window:FindFirstChild("Stamp")
		expect.truthy(stamp ~= nil and stamp.Visible)
		expect.equal(stamp.Text, "POWER RESTORED")
		expect.equal(stamp.TextColor3, Palette.StatusGreen)
		PanelKit.hideStamp(ui.Window)
		expect.falsy(stamp.Visible)
		PanelKit.hideStamp(Instance.new("Frame")) -- no stamp yet: nothing happens
		ui.Gui:Destroy()
	end)

	-- the bankrupt end screen (2026-12-07): a red stamp
	t.test("showStamp in another colour: red text and outline", function()
		local ui = window()
		PanelKit.showStamp(ui.Window, "Bankrupt", true, Palette.AlarmRed)
		local stamp = ui.Window:FindFirstChild("Stamp") :: TextLabel
		expect.equal(stamp.Text, "BANKRUPT")
		expect.equal(stamp.TextColor3, Palette.AlarmRed)
		expect.equal((stamp:FindFirstChild("Outline") :: UIStroke).Color, Palette.AlarmRed)
		PanelKit.showStamp(ui.Window, "Done", true) -- the same stamp goes green again
		expect.equal(stamp.TextColor3, Palette.StatusGreen)
		ui.Gui:Destroy()
	end)

	t.test("shakeOffset swings both ways and ends at 0", function()
		local cfg = Config.PanelUi
		expect.near(PanelKit.shakeOffset(0, cfg), 0)
		expect.near(PanelKit.shakeOffset(cfg.ShakeSeconds, cfg), 0)
		expect.near(PanelKit.shakeOffset(cfg.ShakeSeconds * 2, cfg), 0)
		expect.near(PanelKit.shakeOffset(-1, cfg), 0)
		local seen = { [1] = false, [-1] = false }
		for i = 1, 29 do
			local o = PanelKit.shakeOffset(cfg.ShakeSeconds * i / 30, cfg)
			expect.truthy(math.abs(o) <= cfg.ShakePixels + 1e-6)
			if o > 1 then
				seen[1] = true
			elseif o < -1 then
				seen[-1] = true
			end
		end
		expect.truthy(seen[1] and seen[-1])
	end)

	t.test("flashError lights the outline red and puts it (and the position) back", function()
		local ui = window()
		local stroke = ui.Window:FindFirstChildOfClass("UIStroke")
		local home = ui.Window.Position
		PanelKit.flashError(ui.Window, true)
		expect.equal(stroke.Color, Palette.AlarmRed)
		task.wait(math.max(Config.PanelUi.FlashSeconds, Config.PanelUi.ShakeSeconds) + 0.2)
		expect.equal(stroke.Color, Palette.Outline)
		expect.equal(ui.Window.Position, home)
		ui.Gui:Destroy()
	end)

	t.test("levelColor: green normal, yellow warning, red danger and broken, grey unknown", function()
		expect.equal(PanelKit.levelColor("Normal"), Palette.StatusGreen)
		expect.equal(PanelKit.levelColor("Warning"), Palette.HazardYellow)
		expect.equal(PanelKit.levelColor("Danger"), Palette.AlarmRed)
		expect.equal(PanelKit.levelColor("Broken"), Palette.AlarmRed)
		expect.equal(PanelKit.levelColor("Unknown"), Palette.Muted)
		expect.equal(PanelKit.levelColor(nil), Palette.Muted)
	end)
	-- the alarm plates under the day timer (reactor, fire) and the HUD never cover a mini game
	t.test("makeWindow: over the HUD and the alarm plates unless told otherwise", function()
		local w = window()
		expect.truthy(w.Gui.DisplayOrder > 10)
		expect.truthy(w.Gui.DisplayOrder > Config.AlertPlates.DisplayOrder)
		w.Gui:Destroy()
		local high = window({ GuiName = "TestGui", Size = Vector2.new(400, 300), Title = "Test", DisplayOrder = 30 })
		expect.equal(high.Gui.DisplayOrder, 30)
		high.Gui:Destroy()
	end)
end
