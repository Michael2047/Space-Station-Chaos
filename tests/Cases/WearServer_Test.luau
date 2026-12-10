-- Tests for ServerScriptService.Server.WearServer: the systems' wear on the server and the panel.
return function(t)
	local WearServer = require(game:GetService("ServerScriptService").Server.WearServer)
	local expect = t.expect

	local function make(className, parent, name)
		local i = Instance.new(className)
		i.Name = name
		i.Parent = parent
		return i
	end

	t.test("findScreenLabel finds the text on the diagnostics screen", function()
		local props = Instance.new("Folder")
		local screen = make("Part", props, "DiagnosticsScreen")
		local gui = make("SurfaceGui", screen, "SurfaceGui")
		local label = make("TextLabel", gui, "TextLabel")
		expect.equal(WearServer.findScreenLabel(props), label)
		props:Destroy()
	end)

	t.test("findScreenLabel is nil without the screen or its text", function()
		expect.equal(WearServer.findScreenLabel(nil), nil)
		local props = Instance.new("Folder")
		expect.equal(WearServer.findScreenLabel(props), nil)
		make("Part", props, "DiagnosticsScreen")
		expect.equal(WearServer.findScreenLabel(props), nil)
		props:Destroy()
	end)

	local SYSTEMS = {
		{ Id = "Servers", Label = "Servers" },
		{ Id = "Power", Label = "Power grid" },
	}

	-- screenText: the small screen of the basement computer shows only the worst system
	t.test("screenText is ALL OK in green while every system is fine", function()
		local text = WearServer.screenText(SYSTEMS, { Servers = 10, Power = 20 }, {})
		expect.truthy(text:find("ALL OK", 1, true))
		expect.truthy(text:find(WearServer.COLORS.Normal, 1, true))
	end)

	t.test("screenText shows WORN, DANGER and BROKEN for the worst system", function()
		expect.truthy(WearServer.screenText(SYSTEMS, { Servers = 60, Power = 20 }, {}):find("WORN", 1, true))
		expect.truthy(WearServer.screenText(SYSTEMS, { Servers = 60, Power = 90 }, {}):find("DANGER", 1, true))
		local broken = WearServer.screenText(SYSTEMS, { Servers = 90, Power = 20 }, { Power = true })
		expect.truthy(broken:find("BROKEN", 1, true))
		expect.truthy(broken:find(WearServer.COLORS.Broken, 1, true))
	end)

	t.test("screenText: systems not on the map do not count", function()
		expect.truthy(WearServer.screenText(SYSTEMS, {}, {}):find("ALL OK", 1, true))
	end)

	-- panelRows: the rows of the diagnostics window (sent to the client)
	t.test("panelRows has one row per system with its label, bar, text and level", function()
		local rows = WearServer.panelRows(SYSTEMS, { Servers = 55 }, { Power = true })
		expect.equal(#rows, 2)
		expect.equal(rows[1].Label, "SERVERS")
		expect.equal(rows[1].Text, "55%")
		expect.equal(rows[1].Bar, "#####-----")
		expect.equal(rows[1].Level, "Warning")
		expect.equal(rows[2].Label, "POWER GRID")
		expect.equal(rows[2].Text, "BROKEN")
		expect.equal(rows[2].Level, "Broken")
	end)

	t.test("panelRows shows -- for a system that is not on the map", function()
		local rows = WearServer.panelRows(SYSTEMS, {}, {})
		expect.equal(rows[1].Text, "--")
		expect.equal(rows[1].Level, "Unknown")
	end)

	t.test("makePrompt adds one Open prompt for the diagnostics computer", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local screen = Instance.new("Part")
		local prompt = WearServer.makePrompt(screen)
		expect.equal(prompt.Parent, screen)
		expect.equal(prompt.ActionText, "Open")
		expect.equal(prompt.ObjectText, "Diagnostics Computer")
		expect.equal(prompt.HoldDuration, 0)
		expect.equal(prompt.MaxActivationDistance, Config.Wear.PanelUseRange)
		expect.equal(WearServer.makePrompt(screen), prompt)
		screen:Destroy()
	end)
end
