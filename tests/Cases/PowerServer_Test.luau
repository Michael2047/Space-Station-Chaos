-- Tests for ServerScriptService.Server.PowerServer helpers: substation breakers and lamps.
return function(t)
	local PowerServer = require(game:GetService("ServerScriptService").Server.PowerServer)
	local expect = t.expect

	local function part(name, parent)
		local p = Instance.new("Part")
		p.Name = name
		p.Parent = parent
		return p
	end

	-- getBreakers: BreakerT<n> cabinets with their BreakerT<n>_Switch handles, ordered by number

	t.test("getBreakers pairs cabinets with switches, sorted", function()
		local props = Instance.new("Folder")
		local c2, s2 = part("BreakerT2", props), part("BreakerT2_Switch", props)
		local c1, s1 = part("BreakerT1", props), part("BreakerT1_Switch", props)
		part("T1", props)
		local breakers = PowerServer.getBreakers(props)
		expect.equal(#breakers, 2)
		expect.equal(breakers[1].Cabinet, c1)
		expect.equal(breakers[1].Switch, s1)
		expect.equal(breakers[2].Cabinet, c2)
		expect.equal(breakers[2].Switch, s2)
	end)

	t.test("getBreakers skips a cabinet without a switch", function()
		local props = Instance.new("Folder")
		part("BreakerT1", props)
		part("BreakerT2", props)
		part("BreakerT2_Switch", props)
		local breakers = PowerServer.getBreakers(props)
		expect.equal(#breakers, 1)
		expect.equal(breakers[1].Cabinet.Name, "BreakerT2")
	end)

	t.test("getBreakers of a missing folder is empty", function()
		expect.equal(#PowerServer.getBreakers(nil), 0)
	end)

	-- switchCFrame: a tripped handle hangs lower

	t.test("switchCFrame moves the handle down when tripped and back when reset", function()
		local up = CFrame.new(10, 5, 3)
		expect.equal(PowerServer.switchCFrame(up, false), up)
		local down = PowerServer.switchCFrame(up, true)
		expect.near(down.Position.Y, 5 - PowerServer.TRIP_DROP)
		expect.near(down.Position.X, 10)
		expect.near(down.Position.Z, 3)
	end)

	-- the breaker mini game (Shared.BreakerGame): E opens it at once, no holding

	t.test("makePrompt: E opens the mini game at once, only on the tripped breaker", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local cabinet = Instance.new("Part")
		local prompt = PowerServer.makePrompt(cabinet, 2, Config.Breaker)
		expect.equal(prompt.Parent, cabinet)
		expect.equal(prompt.HoldDuration, 0)
		expect.equal(prompt.ObjectText, "Breaker T2")
		expect.equal(prompt.ActionText, "Reset breaker")
		expect.equal(prompt.MaxActivationDistance, Config.Breaker.UseRange)
		-- a prompt already built in Studio (held 3 s before) is reused and made instant
		local again = PowerServer.makePrompt(cabinet, 2, Config.Breaker)
		expect.equal(again, prompt)
		expect.equal(#cabinet:GetChildren(), 1)
		prompt.HoldDuration = 3
		expect.equal(PowerServer.makePrompt(cabinet, 2, Config.Breaker).HoldDuration, 0)
	end)

	t.test("shockDamage: ShockDamage, none in the training shift (safe mode)", function()
		local cfg = { ShockDamage = 15 }
		expect.equal(PowerServer.shockDamage(false, cfg), 15)
		expect.equal(PowerServer.shockDamage(true, cfg), 0)
	end)

	-- getLights: every PointLight in the lamp folders (the emergency look is applied to them)

	t.test("getLights finds point lights inside lamps", function()
		local folder = Instance.new("Folder")
		local lamp = part("Lamp", folder)
		local light = Instance.new("PointLight")
		light.Parent = lamp
		part("Lamp", folder) -- a lamp without a light is skipped
		local lights = PowerServer.getLights({ folder })
		expect.equal(#lights, 1)
		expect.equal(lights[1], light)
	end)
end
