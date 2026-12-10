-- Tests for ServerScriptService.Server.WiresServer: the wire panel in the server room.
return function(t)
	local WiresServer = require(game:GetService("ServerScriptService").Server.WiresServer)
	local expect = t.expect

	local function part(parent, name)
		local p = Instance.new("Part")
		p.Name = name
		p.Parent = parent
		return p
	end

	t.test("findPanel finds the panel and its status light", function()
		local props = Instance.new("Folder")
		local panel = part(props, "WirePanel")
		local light = part(props, "WirePanel_Light")
		local foundPanel, foundLight = WiresServer.findPanel(props)
		expect.equal(foundPanel, panel)
		expect.equal(foundLight, light)
		props:Destroy()
	end)

	t.test("findPanel works without a light", function()
		local props = Instance.new("Folder")
		local panel = part(props, "WirePanel")
		local foundPanel, foundLight = WiresServer.findPanel(props)
		expect.equal(foundPanel, panel)
		expect.equal(foundLight, nil)
		props:Destroy()
	end)

	t.test("findPanel ignores a missing folder or a panel that is not a part", function()
		expect.equal(WiresServer.findPanel(nil), nil)
		local props = Instance.new("Folder")
		local model = Instance.new("Model")
		model.Name = "WirePanel"
		model.Parent = props
		expect.equal(WiresServer.findPanel(props), nil)
		props:Destroy()
	end)

	-- the status light: red while the servers are broken, green when they work
	t.test("lightColor is red when broken and green when working", function()
		local broken, working = WiresServer.lightColor(true), WiresServer.lightColor(false)
		expect.truthy(broken.R > broken.G)
		expect.truthy(working.G > working.R)
	end)

	-- the ship (2026-12-10): the wire panel is in Life Support
	t.test("failureText sends the crew to Life Support", function()
		expect.equal(WiresServer.failureText(), "WIRING FAILURE! Fix the wire panel in Life Support")
	end)
end
