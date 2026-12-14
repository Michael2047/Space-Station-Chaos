-- Tests for ServerScriptService.Server.StormServer: the shield button on the Bridge, the shelter
-- zones and the storm's radiation at a place (rules: Shared.Storm).
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local StormServer = require(ServerScriptService.Server.StormServer)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local function zonePart(zone: string, position: Vector3): any
		local part = Instance.new("Part")
		part.Size = Vector3.new(10, 10, 10)
		part.Position = position
		return { Part = part, Zone = zone }
	end

	t.test("rateAt: the storm hits everywhere but the shelter", function()
		local zones = { zonePart(Config.Storm.ShelterZone, Vector3.zero), zonePart("Building", Vector3.new(50, 0, 0)) }
		expect.equal(StormServer.rateAt(Vector3.new(1, 1, 1), zones, "Storm", false, Config.Storm), 0)
		expect.equal(StormServer.rateAt(Vector3.new(50, 0, 0), zones, "Storm", false, Config.Storm), Config.Storm.Rate)
		expect.equal(StormServer.rateAt(Vector3.new(50, 0, 0), zones, "Storm", true, Config.Storm), 0)
		expect.equal(StormServer.rateAt(Vector3.new(50, 0, 0), zones, "Calm", false, Config.Storm), 0)
		expect.equal(StormServer.rateAt(Vector3.new(50, 0, 0), {}, "Storm", false, Config.Storm), Config.Storm.Rate)
	end)

	t.test("findButton: Bridge.ShieldButton, nil without it", function()
		local ship = Instance.new("Folder")
		expect.equal(StormServer.findButton(nil), nil)
		expect.equal(StormServer.findButton(ship), nil)
		local bridge = Instance.new("Folder")
		bridge.Name = "Bridge"
		bridge.Parent = ship
		expect.equal(StormServer.findButton(ship), nil)
		local button = Instance.new("Part")
		button.Name = "ShieldButton"
		button.Parent = bridge
		expect.equal(StormServer.findButton(ship), button)
		ship:Destroy()
	end)

	t.test("drawButton: the prompt says what E does, the button glows while the shields are up", function()
		local button = Instance.new("Part")
		local prompt = StormServer.makePrompt(button)
		expect.equal(prompt.Parent, button)
		expect.equal(prompt.ObjectText, "Shields")
		expect.equal(prompt.MaxActivationDistance, Config.Storm.UseRange)
		StormServer.drawButton(button, prompt, false)
		expect.equal(prompt.ActionText, "Raise (50% speed)")
		expect.equal(button.Material, Enum.Material.SmoothPlastic)
		StormServer.drawButton(button, prompt, true)
		expect.equal(prompt.ActionText, "Lower")
		expect.equal(button.Material, Enum.Material.Neon)
		expect.equal(StormServer.makePrompt(button), prompt) -- one prompt
		button:Destroy()
	end)

	t.test("mayPress: not more often than the cooldown", function()
		expect.truthy(StormServer.mayPress(nil, 10, Config.Storm))
		expect.falsy(StormServer.mayPress(10, 10 + Config.Storm.ButtonCooldown / 2, Config.Storm))
		expect.truthy(StormServer.mayPress(10, 10 + Config.Storm.ButtonCooldown, Config.Storm))
	end)

	t.test("the ship has the shield button and the shelter covers both bunk rooms, not the corridor", function()
		local ship = workspace:FindFirstChild("Ship")
		expect.truthy(StormServer.findButton(ship) ~= nil)
		local RadiationServer = require(ServerScriptService.Server.RadiationServer)
		local zones = RadiationServer.getZones(ship and ship:FindFirstChild("RadiationZones"))
		local props = (ship :: any).Rooms.CrewQuarters.Props
		for i = 1, 8 do
			local bed = props:FindFirstChild("Bed" .. i)
			expect.equal(StormServer.rateAt(bed.Position + Vector3.new(0, 3, 0), zones, "Storm", false, Config.Storm), 0)
		end
		expect.equal(StormServer.rateAt(Vector3.new(-96, 4, 0), zones, "Storm", false, Config.Storm), Config.Storm.Rate)
	end)
end
