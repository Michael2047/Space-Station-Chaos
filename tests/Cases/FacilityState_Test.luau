-- Tests for ServerScriptService.Server.FacilityState: the replicated facility-wide state.
return function(t)
	local FacilityState = require(game:GetService("ServerScriptService").Server.FacilityState)
	local expect = t.expect

	t.test("init sets every reading and clears the failure flags", function()
		local folder = Instance.new("Folder")
		FacilityState.init(folder, { Temperature = { Start = 280 }, Radiation = { Start = 0.2 } })
		expect.equal(folder:GetAttribute("Temperature"), 280)
		expect.equal(folder:GetAttribute("Radiation"), 0.2)
		expect.equal(folder:GetAttribute("Blackout"), false)
		expect.equal(folder:GetAttribute("ServerMalfunction"), false)
		expect.equal(folder:GetAttribute("VentilationMalfunction"), false)
		expect.equal(folder:GetAttribute("ServerFault"), false)
		expect.equal(folder:GetAttribute("WiringFault"), false)
		folder:Destroy()
	end)

	-- Two separate faults in the server room cut the reactor data link (NO SIGNAL on the
	-- dashboard): a broken server and broken wiring. ServerMalfunction is on while either is.
	t.test("setFault: ServerMalfunction is on while the servers or the wiring are broken", function()
		local folder = Instance.new("Folder")
		FacilityState.init(folder, {})
		FacilityState.setFault(folder, "ServerFault", true)
		expect.equal(folder:GetAttribute("ServerMalfunction"), true)
		FacilityState.setFault(folder, "WiringFault", true)
		FacilityState.setFault(folder, "ServerFault", false)
		expect.equal(folder:GetAttribute("ServerMalfunction"), true) -- the wiring is still broken
		FacilityState.setFault(folder, "WiringFault", false)
		expect.equal(folder:GetAttribute("ServerMalfunction"), false)
		folder:Destroy()
	end)
end
