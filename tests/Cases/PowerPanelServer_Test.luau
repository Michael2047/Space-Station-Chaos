-- Tests for ServerScriptService.Server.PowerPanelServer helpers: the power panel on the control desk.
return function(t)
	local PowerPanelServer = require(game:GetService("ServerScriptService").Server.PowerPanelServer)
	local expect = t.expect

	t.test("findDesk finds the control desk in the Control Room", function()
		local room = Instance.new("Folder")
		local desk = Instance.new("Part")
		desk.Name = "ControlDesk"
		desk.Parent = room
		expect.equal(PowerPanelServer.findDesk(room), desk)
		room:Destroy()
	end)

	t.test("findDesk is nil without the room or the desk", function()
		expect.equal(PowerPanelServer.findDesk(nil), nil)
		local room = Instance.new("Folder")
		expect.equal(PowerPanelServer.findDesk(room), nil)
		room:Destroy()
	end)

	-- The reactor monitor's "Check reactor" prompt sits in the middle of the desk and also uses E;
	-- the power prompt must be somewhere else or only one of them shows.
	t.test("the power prompt sits away from the middle of the desk", function()
		expect.truthy(math.abs(PowerPanelServer.PROMPT_OFFSET.Position.X) >= 4)
	end)
end
