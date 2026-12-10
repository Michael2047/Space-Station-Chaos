-- Tests for ServerScriptService.Server.CoolantServer helpers: finding the coolant pump console,
-- its prompt, and judging a pour (the client picks two containers, the server pours).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local CoolantServer = require(game:GetService("ServerScriptService").Server.CoolantServer)
	local expect = t.expect
	local cfg = Config.Coolant

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Parent = parent
		return p
	end

	-- findPump

	t.test("findPump finds the CoolantPump part", function()
		local props = Instance.new("Folder")
		local pump = part("CoolantPump", props)
		part("Valve1", props)
		expect.equal(CoolantServer.findPump(props), pump)
		props:Destroy()
	end)

	t.test("findPump uses the PrimaryPart of a CoolantPump model", function()
		local props = Instance.new("Folder")
		local model = Instance.new("Model")
		model.Name = "CoolantPump"
		local body = part("Body", model)
		model.PrimaryPart = body
		model.Parent = props
		expect.equal(CoolantServer.findPump(props), body)
		props:Destroy()
	end)

	t.test("findPump is nil without the console", function()
		expect.equal(CoolantServer.findPump(nil), nil)
		local props = Instance.new("Folder")
		expect.equal(CoolantServer.findPump(props), nil)
		props:Destroy()
	end)

	-- prompt

	t.test("makePrompt adds one prompt to the pump, always on (clean pipes say so when pressed)", function()
		local pump = part("CoolantPump")
		local prompt = CoolantServer.makePrompt(pump, cfg)
		expect.equal(prompt.Parent, pump)
		expect.equal(prompt.ActionText, CoolantServer.actionText(false))
		expect.equal(prompt.ObjectText, "Coolant pump")
		expect.equal(prompt.MaxActivationDistance, cfg.UseRange)
		expect.truthy(prompt.Enabled)
		expect.equal(CoolantServer.makePrompt(pump, cfg), prompt)
		pump:Destroy()
	end)

	t.test("actionText: balance when the pipes need it, check them otherwise", function()
		expect.equal(CoolantServer.actionText(true), "Balance coolant")
		expect.equal(CoolantServer.actionText(false), "Check pipes")
	end)

	t.test("cleanNotice tells the flow and when the pump will be needed", function()
		expect.equal(CoolantServer.cleanNotice(0.834, cfg),
			string.format("Cooling pipes are clean (flow 83%%). Balance them when the flow drops below %d%%", math.floor(cfg.ShowBelowFlow * 100 + 0.5)))
		expect.equal(CoolantServer.cleanNotice(nil, cfg),
			string.format("Cooling pipes are clean. Balance them when the flow drops below %d%%", math.floor(cfg.ShowBelowFlow * 100 + 0.5)))
	end)

	-- handlePour: one pick of two containers from the client

	t.test("handlePour pours one division and says Poured", function()
		local levels = { 0, 5, 4 }
		expect.equal(CoolantServer.handlePour(levels, 2, 1, cfg), "Poured")
		expect.deepEqual(levels, { 1, 4, 4 })
	end)

	t.test("handlePour says Solved on the pour that makes every container the same", function()
		local levels = { 2, 4, 3 }
		expect.equal(CoolantServer.handlePour(levels, 2, 1, cfg), "Solved")
		expect.deepEqual(levels, { 3, 3, 3 })
	end)

	t.test("handlePour says Nothing for a pour that cannot happen or broken input", function()
		local levels = { 0, 5, 4 }
		expect.equal(CoolantServer.handlePour(levels, 1, 2, cfg), "Nothing") -- empty into full
		expect.equal(CoolantServer.handlePour(levels, 2, 2, cfg), "Nothing")
		expect.equal(CoolantServer.handlePour(levels, "x", 1, cfg), "Nothing")
		expect.deepEqual(levels, { 0, 5, 4 })
	end)

	-- the ship (2026-12-10): the coolant pump is on the engineering deck under the engine room
	t.test("cloggedText sends the crew to the engineering deck", function()
		expect.equal(CoolantServer.cloggedText(), "Cooling pipes are clogging! Balance the coolant on the Engineering Deck")
	end)
end
