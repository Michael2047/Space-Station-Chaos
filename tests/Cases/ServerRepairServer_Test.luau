-- Tests for ServerScriptService.Server.ServerRepairServer helpers: finding the server racks with
-- their light strips, the repair prompt, and the blinking light of a broken server.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ServerRepairServer = require(game:GetService("ServerScriptService").Server.ServerRepairServer)
	local expect = t.expect
	local cfg = Config.ServerRepair

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Parent = parent
		return p
	end

	t.test("findServers lists Server1.. in number order, each with its light strip", function()
		local props = Instance.new("Folder")
		local s2, s1, s10 = part("Server2", props), part("Server1", props), part("Server10", props)
		local l1 = part("ServerLights1", props)
		local l2 = part("ServerLights2", props)
		part("WirePanel", props)
		part("ServerLights", props) -- no number: not a server's light
		local servers = ServerRepairServer.findServers(props)
		expect.equal(#servers, 3)
		expect.equal(servers[1].Part, s1)
		expect.equal(servers[2].Part, s2)
		expect.equal(servers[3].Part, s10)
		expect.equal(servers[1].Light, l1)
		expect.equal(servers[2].Light, l2)
		expect.equal(servers[3].Light, nil)
		props:Destroy()
	end)

	t.test("findServers of nothing is empty", function()
		expect.equal(#ServerRepairServer.findServers(nil), 0)
	end)

	t.test("makePrompt adds one Repair server prompt, off until that server breaks", function()
		local server = part("Server1")
		local prompt = ServerRepairServer.makePrompt(server, cfg)
		expect.equal(prompt.Parent, server)
		expect.equal(prompt.ActionText, "Repair computer")
		expect.equal(prompt.MaxActivationDistance, cfg.UseRange)
		expect.falsy(prompt.Enabled)
		expect.equal(ServerRepairServer.makePrompt(server, cfg), prompt)
		server:Destroy()
	end)

	-- a broken server's light strip blinks red; repaired, it gets its own look back
	t.test("setLight paints a strip red when broken and back to how it was built", function()
		local light = part("ServerLights1")
		light.Color = Color3.fromRGB(40, 200, 60)
		light.Material = Enum.Material.Neon
		local built = { Color = light.Color, Material = light.Material }
		ServerRepairServer.setLight(light, built, "Broken", true)
		expect.truthy(light.Color.R > 0.8 and light.Color.G < 0.3)
		expect.equal(light.Material, Enum.Material.Neon)
		ServerRepairServer.setLight(light, built, "Broken", false) -- the off half of a blink
		expect.equal(light.Material, Enum.Material.SmoothPlastic)
		ServerRepairServer.setLight(light, built, "Ok", true)
		expect.equal(light.Color, built.Color)
		expect.equal(light.Material, built.Material)
		light:Destroy()
	end)

	-- the ship (2026-12-10): the server racks are in Life Support
	t.test("downText names the server and Life Support", function()
		expect.equal(ServerRepairServer.downText(3), "COMPUTER 3 DOWN! Repair it in Life Support")
		expect.equal(ServerRepairServer.downText(nil), "COMPUTER DOWN! Repair it in Life Support")
	end)
end
