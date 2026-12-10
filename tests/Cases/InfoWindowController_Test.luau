-- Tests for StarterPlayerScripts.Client.InfoWindowController: the live info windows the server
-- opens at a map part (basement diagnostics computer: wear; reactor panel: fuel, radiation, slots).
return function(t)
	local StarterPlayer = game:GetService("StarterPlayer")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local InfoWindowController = require(StarterPlayer.StarterPlayerScripts.Client.InfoWindowController)
	local PanelKit = require(StarterPlayer.StarterPlayerScripts.Client.PanelKit)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local WINDOWS = InfoWindowController.WINDOWS
	local ROWS = {
		{ Label = "SERVERS", Bar = "#####-----", Text = "55%", Level = "Warning" },
		{ Label = "POWER GRID", Bar = "##########", Text = "BROKEN", Level = "Broken" },
	}

	t.test("there is a window for the diagnostics computer and one for the reactor panel", function()
		expect.equal(WINDOWS.Diagnostics.Remote, "DiagnosticsEvent")
		expect.equal(WINDOWS.Diagnostics.Title, "Maintenance diagnostics")
		expect.equal(WINDOWS.ReactorTerminal.Remote, "ReactorTerminalEvent")
		expect.equal(WINDOWS.ReactorTerminal.Title, "Reactor terminal")
		expect.truthy(WINDOWS.Diagnostics.GuiName ~= WINDOWS.ReactorTerminal.GuiName)
	end)

	t.test("makeGui builds a hidden station panel window with a modal close button", function()
		local ui = InfoWindowController.makeGui(WINDOWS.Diagnostics)
		expect.equal(ui.Gui.Name, "DiagnosticsGui")
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Close.Modal)
		expect.equal(#ui.Lines, 0)
		ui.Gui:Destroy()
	end)

	t.test("each window is tall enough for its lines", function()
		local diag = InfoWindowController.makeGui(WINDOWS.Diagnostics)
		expect.truthy(diag.Window.Size.Y.Offset >= PanelKit.TOP + #Config.Wear.Systems * 40)
		diag.Gui:Destroy()
		-- fuel, radiation and one line per slot
		local reactor = InfoWindowController.makeGui(WINDOWS.ReactorTerminal)
		expect.truthy(reactor.Window.Size.Y.Offset >= PanelKit.TOP + (2 + Config.FuelRods.SlotCount) * 40)
		reactor.Gui:Destroy()
	end)

	t.test("showRows draws one line per row, colored by its level", function()
		local ui = InfoWindowController.makeGui(WINDOWS.Diagnostics)
		InfoWindowController.showRows(ui, ROWS)
		expect.equal(#ui.Lines, 2)
		expect.equal(ui.Lines[1].Label.Text, "SERVERS")
		expect.equal(ui.Lines[1].Bar.Text, "[#####-----]")
		expect.equal(ui.Lines[1].Value.Text, "55%")
		expect.equal(ui.Lines[1].Value.TextColor3, PanelKit.levelColor("Warning"))
		expect.equal(ui.Lines[2].Bar.TextColor3, PanelKit.levelColor("Broken"))
		-- an update replaces the lines
		InfoWindowController.showRows(ui, { ROWS[1] })
		expect.equal(#ui.Lines, 1)
		ui.Gui:Destroy()
	end)

	t.test("showRows ignores junk from the network", function()
		local ui = InfoWindowController.makeGui(WINDOWS.ReactorTerminal)
		InfoWindowController.showRows(ui, { "x" :: any, { Label = 5 } :: any })
		expect.equal(#ui.Lines, 2)
		expect.equal(ui.Lines[1].Label.Text, "?")
		expect.equal(ui.Lines[2].Value.Text, "?")
		InfoWindowController.showRows(ui, nil :: any)
		expect.equal(#ui.Lines, 0)
		ui.Gui:Destroy()
	end)
end
