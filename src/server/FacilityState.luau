--!strict
-- Facility-wide state, owned by the server and replicated to everyone as attributes of
-- ReplicatedStorage.FacilityState:
--   Temperature, Radiation, Fuel, Power, Pressure  (reactor readings)
--   Blackout, ServerMalfunction, VentilationMalfunction  (failure flags)
--   ServerFault (a server rack is broken, BrokenServer = its number), WiringFault (the wire panel):
--     the two server-room faults; ServerMalfunction (no reactor data, NO SIGNAL) is on while
--     either is, kept in step by setFault
-- Other systems (reactor simulation, malfunctions) write here; Control Room devices only read.

local FacilityState = {}

function FacilityState.init(folder: Instance, reactor: { [string]: { Start: number } })
	for stat, limits in reactor do
		folder:SetAttribute(stat, limits.Start)
	end
	folder:SetAttribute("Blackout", false)
	folder:SetAttribute("ServerMalfunction", false)
	folder:SetAttribute("ServerFault", false)
	folder:SetAttribute("WiringFault", false)
	folder:SetAttribute("VentilationMalfunction", false)
end

-- Sets a server-room fault ("ServerFault" or "WiringFault") and with it ServerMalfunction.
function FacilityState.setFault(folder: Instance, fault: string, broken: boolean)
	folder:SetAttribute(fault, broken)
	local down = folder:GetAttribute("ServerFault") == true or folder:GetAttribute("WiringFault") == true
	folder:SetAttribute("ServerMalfunction", down)
end

return FacilityState
