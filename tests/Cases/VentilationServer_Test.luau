-- Tests for ServerScriptService.Server.VentilationServer: finding the ventilation unit on the map.
return function(t)
	local VentilationServer = require(game:GetService("ServerScriptService").Server.VentilationServer)
	local expect = t.expect

	local function make(className, parent, name)
		local i = Instance.new(className)
		i.Name = name
		i.Parent = parent
		return i
	end

	t.test("findUnit finds the housing, the fan and the status light", function()
		local props = Instance.new("Folder")
		local unit = make("Model", props, "VentilationUnit")
		local housing = make("Part", unit, "Housing")
		local fan = make("Model", unit, "Fan")
		local light = make("Part", props, "Ventilation_Light")
		local foundHousing, foundLight = VentilationServer.findUnit(props)
		expect.equal(foundHousing, housing)
		expect.equal(foundLight, light)
		expect.truthy(fan) -- the fan is only spun by the clients
		props:Destroy()
	end)

	t.test("findUnit works without a light", function()
		local props = Instance.new("Folder")
		local unit = make("Model", props, "VentilationUnit")
		local housing = make("Part", unit, "Housing")
		local foundHousing, foundLight = VentilationServer.findUnit(props)
		expect.equal(foundHousing, housing)
		expect.equal(foundLight, nil)
		props:Destroy()
	end)

	t.test("findUnit ignores a missing folder, unit or housing", function()
		expect.equal(VentilationServer.findUnit(nil), nil)
		local props = Instance.new("Folder")
		expect.equal(VentilationServer.findUnit(props), nil)
		local unit = make("Model", props, "VentilationUnit")
		expect.equal(VentilationServer.findUnit(props), nil)
		make("Model", unit, "Housing") -- not a part
		expect.equal(VentilationServer.findUnit(props), nil)
		props:Destroy()
	end)

	-- isInBuilding: any "Building" zone around the point
	t.test("isInBuilding is true inside any building zone", function()
		local zones = {
			{ Part = { CFrame = CFrame.new(0, 0, 0), Size = Vector3.new(10, 10, 10) }, Zone = "Building" },
			{ Part = { CFrame = CFrame.new(100, 0, 0), Size = Vector3.new(10, 10, 10) }, Zone = "Building" },
		}
		expect.truthy(VentilationServer.isInBuilding(zones, Vector3.new(1, 1, 1), "Building"))
		expect.truthy(VentilationServer.isInBuilding(zones, Vector3.new(102, 0, 0), "Building"))
		expect.falsy(VentilationServer.isInBuilding(zones, Vector3.new(50, 0, 0), "Building"))
	end)

	t.test("isInBuilding ignores other zones", function()
		local zones = {
			{ Part = { CFrame = CFrame.new(0, 0, 0), Size = Vector3.new(10, 10, 10) }, Zone = "ReactorRoom" },
		}
		expect.falsy(VentilationServer.isInBuilding(zones, Vector3.new(0, 0, 0), "Building"))
		expect.falsy(VentilationServer.isInBuilding({}, Vector3.new(0, 0, 0), "Building"))
	end)

	-- the ship (2026-12-10): the ventilation unit is in Life Support
	t.test("cloggedText sends the crew to Life Support", function()
		expect.equal(VentilationServer.cloggedText(), "AIR RECYCLER CLOGGED! Radiation is rising, unclog it in Life Support")
	end)
end
