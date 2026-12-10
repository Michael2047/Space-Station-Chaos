-- Tests for StarterPlayerScripts.Client.ReactorCheckController helpers: the checklist window, its
-- rows with OK / WARN buttons, and when SUBMIT may be sent.
return function(t)
	local StarterPlayer = game:GetService("StarterPlayer")
	local ReactorCheckController = require(StarterPlayer.StarterPlayerScripts.Client.ReactorCheckController)
	local expect = t.expect

	local ROWS = {
		{ Label = "TEMP", Text = "440 °C", Norm = "norm: below 600 °C" },
		{ Label = "PRESSURE", Text = "152 bar" },
		{ Label = "RADIATION", Text = "1.10 mSv/h" },
	}

	t.test("makeGui builds a hidden window with a modal close button and SUBMIT", function()
		local ui = ReactorCheckController.makeGui()
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Close.Modal)
		expect.equal(ui.Submit.Text, "SUBMIT")
		expect.equal(#ui.Rows, 0)
		ui.Gui:Destroy()
	end)

	t.test("showRows draws one line per reading, the norm only when given", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showRows(ui, ROWS)
		expect.equal(#ui.Rows, 3)
		expect.equal(ui.Rows[1].Label.Text, "TEMP")
		expect.equal(ui.Rows[1].Value.Text, "440 °C")
		expect.equal(ui.Rows[1].Norm.Text, "norm: below 600 °C")
		expect.equal(ui.Rows[2].Norm.Text, "")
		-- new readings replace the old lines
		ReactorCheckController.showRows(ui, { ROWS[1] })
		expect.equal(#ui.Rows, 1)
		expect.equal(#ui.List:GetChildren(), 2) -- the layout + one line
		ui.Gui:Destroy()
	end)

	t.test("showRows ignores junk from the network", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showRows(ui, { 5 :: any, { Label = 1, Text = nil } :: any })
		expect.equal(#ui.Rows, 2)
		expect.equal(ui.Rows[1].Label.Text, "?")
		ReactorCheckController.showRows(ui, nil :: any)
		expect.equal(#ui.Rows, 0)
		ui.Gui:Destroy()
	end)

	t.test("paintMark lights the chosen button of a row", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showRows(ui, ROWS)
		local row = ui.Rows[1]
		ReactorCheckController.paintMark(row, "WARN")
		expect.equal(row.Warn.BackgroundColor3, ReactorCheckController.COLORS.Warn)
		expect.equal(row.Ok.BackgroundColor3, ReactorCheckController.COLORS.Off)
		ReactorCheckController.paintMark(row, "OK")
		expect.equal(row.Ok.BackgroundColor3, ReactorCheckController.COLORS.Ok)
		expect.equal(row.Warn.BackgroundColor3, ReactorCheckController.COLORS.Off)
		ReactorCheckController.paintMark(row, nil)
		expect.equal(row.Ok.BackgroundColor3, ReactorCheckController.COLORS.Off)
		ui.Gui:Destroy()
	end)

	t.test("allMarked: SUBMIT only when every row has a mark", function()
		expect.falsy(ReactorCheckController.allMarked({ "OK", nil, "WARN" } :: any, 3))
		expect.falsy(ReactorCheckController.allMarked({ "OK", "WARN" }, 3))
		expect.truthy(ReactorCheckController.allMarked({ "OK", "WARN", "OK" }, 3))
		expect.falsy(ReactorCheckController.allMarked({}, 0))
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = ReactorCheckController.makeGui()
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "ReactorCheckGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		expect.truthy(window:FindFirstChild("Led") ~= nil) -- the status lamp
		ui.Gui:Destroy()
	end)
	-- the reactor computer: tabs STATUS (live readings) and CHECK (the checklist)
	t.test("makeGui has STATUS and CHECK tabs, CHECK shown first", function()
		local ui = ReactorCheckController.makeGui()
		expect.equal(ui.Tabs.Status.Text, "STATUS")
		expect.equal(ui.Tabs.Check.Text, "CHECK")
		expect.truthy(ui.List.Visible)
		expect.falsy(ui.StatusList.Visible)
		ui.Gui:Destroy()
	end)

	t.test("selectTab shows one page and lights its tab", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.selectTab(ui, "Status")
		expect.truthy(ui.StatusList.Visible)
		expect.falsy(ui.List.Visible)
		expect.falsy(ui.Submit.Visible)
		expect.falsy(ui.CheckInfo.Visible)
		expect.equal(ui.Tabs.Status.BackgroundColor3, ReactorCheckController.COLORS.Tab)
		expect.equal(ui.Tabs.Check.BackgroundColor3, ReactorCheckController.COLORS.Off)
		ReactorCheckController.selectTab(ui, "Check")
		expect.falsy(ui.StatusList.Visible)
		expect.truthy(ui.List.Visible)
		expect.truthy(ui.CheckInfo.Visible)
		expect.equal(ui.Tabs.Check.BackgroundColor3, ReactorCheckController.COLORS.Tab)
		ui.Gui:Destroy()
	end)

	t.test("showStatus draws one line per reading, the value colored by its level", function()
		local PanelKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.PanelKit)
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showStatus(ui, {
			{ Label = "TEMP", Text = "440 °C", Level = "Normal" },
			{ Label = "FUEL", Text = "12 %", Level = "Danger" },
		})
		expect.equal(#ui.StatusLines, 2)
		expect.equal(ui.StatusLines[1].Label.Text, "TEMP")
		expect.equal(ui.StatusLines[1].Value.Text, "440 °C")
		expect.equal(ui.StatusLines[2].Value.TextColor3, PanelKit.levelColor("Danger"))
		-- redrawing replaces the lines
		ReactorCheckController.showStatus(ui, { { Label = "TEMP", Text = "500 °C", Level = "Warning" } })
		expect.equal(#ui.StatusLines, 1)
		expect.equal(ui.StatusLines[1].Value.Text, "500 °C")
		ui.Gui:Destroy()
	end)

	t.test("showStatus ignores junk", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showStatus(ui, { 7 :: any })
		expect.equal(ui.StatusLines[1].Label.Text, "?")
		ReactorCheckController.showStatus(ui, nil :: any)
		expect.equal(#ui.StatusLines, 0)
		ui.Gui:Destroy()
	end)

	t.test("checkMessage explains why there is no checklist", function()
		expect.truthy(string.find(ReactorCheckController.checkMessage("Checked"), "checked today", 1, true))
		expect.truthy(string.find(ReactorCheckController.checkMessage("NoShift"), "mission", 1, true))
		expect.equal(ReactorCheckController.checkMessage("Check"), "")
		expect.equal(ReactorCheckController.checkMessage(nil), "")
	end)
	-- user, 2026-12-08: on a phone the norms could not be read. The norm's box takes the rest of the
	-- line, so on a phone its text can grow (GameWindow scales text up to what fits its box).
	t.test("the norm line has room to grow: at least 24 px tall, inside its line", function()
		local ui = ReactorCheckController.makeGui()
		ReactorCheckController.showRows(ui, ROWS)
		local norm = ui.Rows[1].Norm
		expect.truthy(norm.Size.Y.Offset >= 24)
		expect.truthy(norm.Position.Y.Offset + norm.Size.Y.Offset <= ui.Rows[1].Frame.Size.Y.Offset)
		ui.Gui:Destroy()
	end)
	-- user, 2026-12-08: on a phone the window must fit the screen whole AND have big text. A phone
	-- gets its own compact layout: readings on the left, the tabs / status / SUBMIT in a column on
	-- the right, small enough to show at full size on a Galaxy A06 (705 x 280 GUI area).
	local FIVE = {
		{ Label = "TEMP", Text = "440 °C", Norm = "norm: below 600 °C" },
		{ Label = "PRESSURE", Text = "152 bar", Norm = "norm: below 160 bar" },
		{ Label = "RADIATION", Text = "1.10 mSv/h", Norm = "norm: below 2.00 mSv/h" },
		{ Label = "FUEL", Text = "64 %", Norm = "norm: above 30 %" },
		{ Label = "POWER", Text = "80 %", Norm = "norm: below 100 %" },
	}

	local function inside(child: GuiObject, w: number, h: number): boolean
		local p, z = child.Position, child.Size
		local x = p.X.Scale * w + p.X.Offset
		local y = p.Y.Scale * h + p.Y.Offset
		local cw = z.X.Scale * w + z.X.Offset
		local ch = z.Y.Scale * h + z.Y.Offset
		return x >= 0 and y >= 0 and x + cw <= w + 1e-3 and y + ch <= h + 1e-3
	end

	local function shownSize(text: TextLabel | TextButton): number
		local c = text:FindFirstChildWhichIsA("UITextSizeConstraint")
		return if text.TextScaled and c then c.MaxTextSize else text.TextSize
	end

	t.test("phone layout: the window shows at full size on a Galaxy A06", function()
		local size = ReactorCheckController.layout(true).Window
		expect.truthy(size.X <= 705 - 16)
		expect.truthy(size.Y <= 280 - 16)
		local ui = ReactorCheckController.makeGui(true)
		expect.equal(ui.Window.Size, UDim2.fromOffset(size.X, size.Y))
		ui.Gui:Destroy()
	end)

	t.test("computer layout stays as it was", function()
		expect.equal(ReactorCheckController.layout(false).Window, Vector2.new(620, 490))
		local ui = ReactorCheckController.makeGui() -- the test server is no phone
		expect.equal(ui.Window.Size, UDim2.fromOffset(620, 490))
		ui.Gui:Destroy()
	end)

	t.test("phone layout: five readings fit their list, every part inside its line", function()
		local ui = ReactorCheckController.makeGui(true)
		ReactorCheckController.showRows(ui, FIVE)
		local w, h = ui.Window.Size.X.Offset, ui.Window.Size.Y.Offset
		expect.truthy(inside(ui.List, w, h))
		local listW, listH = ui.List.Size.X.Offset, ui.List.Size.Y.Offset
		expect.truthy(#FIVE * ui.Rows[1].Frame.Size.Y.Offset <= listH)
		for _, line in ui.Rows do
			local lineH = line.Frame.Size.Y.Offset
			for _, part in { line.Label, line.Value, line.Norm, line.Ok, line.Warn } do
				expect.truthy(inside(part, listW, lineH))
			end
		end
		ui.Gui:Destroy()
	end)

	t.test("phone layout: tabs, status and SUBMIT in a column right of the readings", function()
		local ui = ReactorCheckController.makeGui(true)
		local w, h = ui.Window.Size.X.Offset, ui.Window.Size.Y.Offset
		local listRight = ui.List.Position.X.Offset + ui.List.Size.X.Scale * w + ui.List.Size.X.Offset
		expect.truthy(listRight > w / 2) -- the readings take most of the width
		for _, part in { ui.Tabs.Status, ui.Tabs.Check, ui.Status, ui.Submit } do
			expect.truthy(inside(part, w, h))
			expect.truthy(part.Position.X.Scale * w + part.Position.X.Offset >= listRight)
		end
		ui.Gui:Destroy()
	end)

	t.test("phone layout: big text (readings and buttons 18+, norms 15+)", function()
		local ui = ReactorCheckController.makeGui(true)
		ReactorCheckController.showRows(ui, FIVE)
		for _, line in ui.Rows do
			expect.truthy(shownSize(line.Label) >= 18)
			expect.truthy(shownSize(line.Value) >= 20)
			expect.truthy(shownSize(line.Ok) >= 18)
			expect.truthy(shownSize(line.Warn) >= 18)
			expect.truthy(shownSize(line.Norm) >= 15)
		end
		expect.truthy(shownSize(ui.Submit) >= 20)
		expect.truthy(shownSize(ui.Tabs.Check) >= 18)
		ui.Gui:Destroy()
	end)

	t.test("phone layout: the STATUS tab fits too", function()
		local ui = ReactorCheckController.makeGui(true)
		ReactorCheckController.showStatus(ui, FIVE)
		local listH = ui.StatusList.Size.Y.Offset
		expect.truthy(#FIVE * ui.StatusLines[1].Frame.Size.Y.Offset <= listH)
		ui.Gui:Destroy()
	end)
end
