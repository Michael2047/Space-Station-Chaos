-- Tests for ServerScriptService.Server.KitchenServer helpers: finding the kitchenette machines,
-- where cups, snacks and heated food appear, and the gas cloud / puddle that spoiled food makes.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local KitchenServer = require(game:GetService("ServerScriptService").Server.KitchenServer)
	local expect = t.expect

	local function part(name: string, parent: Instance?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = Vector3.new(2, 2, 2)
		p.Parent = parent
		return p
	end

	-- findMachines

	t.test("findMachines finds the four machines by name", function()
		local props = Instance.new("Folder")
		for _, name in { "Fridge", "Microwave", "CoffeeMachine", "VendingMachine", "Couch" } do
			part(name, props)
		end
		local machines = KitchenServer.findMachines(props)
		expect.equal(machines.Fridge.Name, "Fridge")
		expect.equal(machines.Microwave.Name, "Microwave")
		expect.equal(machines.CoffeeMachine.Name, "CoffeeMachine")
		expect.equal(machines.VendingMachine.Name, "VendingMachine")
		props:Destroy()
	end)

	-- A model machine (the vending machine is built from several parts) counts by its PrimaryPart.
	t.test("findMachines uses the PrimaryPart of a model machine", function()
		local props = Instance.new("Folder")
		local model = Instance.new("Model")
		model.Name = "VendingMachine"
		local body = part("Body", model)
		model.PrimaryPart = body
		model.Parent = props
		expect.equal(KitchenServer.findMachines(props).VendingMachine, body)
		props:Destroy()
	end)

	t.test("findMachines leaves out what is missing", function()
		local props = Instance.new("Folder")
		part("Fridge", props)
		local machines = KitchenServer.findMachines(props)
		expect.truthy(machines.Fridge ~= nil)
		expect.equal(machines.Microwave, nil)
		expect.equal(next(KitchenServer.findMachines(nil)), nil)
		props:Destroy()
	end)

	-- where things appear

	t.test("besideCFrame is next to the machine on its side, near its bottom", function()
		local machine = part("CoffeeMachine")
		machine.Position = Vector3.new(10, 5, 0)
		local left = KitchenServer.besideCFrame(machine, -1).Position
		local right = KitchenServer.besideCFrame(machine, 1).Position
		expect.truthy(left.X < 9) -- outside the machine (half size 1)
		expect.truthy(right.X > 11)
		expect.truthy(left.Y < 5 and left.Y > 4) -- low, on the surface the machine stands on
		expect.near(left.Z, 0)
		machine:Destroy()
	end)

	-- The vending machine's front (where snacks drop out) is its -Z face, like the lockers.
	t.test("frontCFrame is in front of the machine's -Z face, low", function()
		local machine = part("VendingMachine")
		machine.Size = Vector3.new(4, 7, 3)
		machine.Position = Vector3.new(0, 3.5, 0)
		local at = KitchenServer.frontCFrame(machine).Position
		expect.truthy(at.Z < -1.5)
		expect.truthy(at.Y < 2)
		expect.near(at.X, 0)
		machine:Destroy()
	end)

	-- A prompt's range counts from the part's center; the server measures to its surface. A deep
	-- machine (fridge, vending machine) gets a longer prompt so both agree in front of it.
	t.test("promptRange adds half the machine's depth to the use range", function()
		local machine = part("Fridge")
		machine.Size = Vector3.new(5, 8, 3.5)
		expect.near(KitchenServer.promptRange(machine), Config.Kitchen.UseRange + 1.75)
		machine.Size = Vector3.new(2, 2, 2)
		expect.near(KitchenServer.promptRange(machine), Config.Kitchen.UseRange + 1)
		machine:Destroy()
	end)

	-- hazards

	t.test("makeGas is a cloud nobody bumps into", function()
		local gas = KitchenServer.makeGas(Vector3.new(1, 2, 3))
		expect.truthy(gas.Anchored)
		expect.falsy(gas.CanCollide)
		expect.falsy(gas.CanQuery)
		expect.truthy(gas:FindFirstChildWhichIsA("ParticleEmitter", true) ~= nil)
		expect.near((gas.Position - Vector3.new(1, 2, 3)).Magnitude, 0, 1e-4)
		gas:Destroy()
	end)

	t.test("makePuddle lies flat and is cleaned by holding E", function()
		local puddle = KitchenServer.makePuddle(Vector3.new(0, 1, 0))
		expect.truthy(puddle.Anchored)
		expect.falsy(puddle.CanCollide)
		expect.truthy(math.min(puddle.Size.X, puddle.Size.Y, puddle.Size.Z) < 0.5) -- thin
		expect.truthy(math.abs(puddle.CFrame.RightVector.Y) > 0.99) -- a flat disc: its axis points up
		local prompt = puddle:FindFirstChildOfClass("ProximityPrompt")
		expect.truthy(prompt ~= nil)
		expect.equal(prompt.HoldDuration, Config.Kitchen.Puddle.CleanSeconds)
		expect.equal(prompt.ActionText, "Clean up")
		puddle:Destroy()
	end)

	-- Its size matches the radius where it hurts.
	t.test("makePuddle is as wide as the damage radius", function()
		local puddle = KitchenServer.makePuddle(Vector3.zero)
		expect.near(math.max(puddle.Size.X, puddle.Size.Y, puddle.Size.Z), Config.Kitchen.Puddle.Radius * 2)
		puddle:Destroy()
	end)
end
