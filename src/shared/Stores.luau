--!strict
-- DataStore names. In Studio every store gets Config.Saves.StudioPrefix in front of its name, so a
-- Studio test (with Studio access to API services on) has its own saves and records boards and
-- never touches the live ones (user, 2026-12-09). Every GetDataStore / GetOrderedDataStore call
-- goes through Stores.live.

local RunService = game:GetService("RunService")

local Config = require(script.Parent.Config)

local Stores = {}

function Stores.name(base: string, studio: boolean): string
	return if studio then Config.Saves.StudioPrefix .. base else base
end

-- The name for this server: the Studio name when running in Studio.
function Stores.live(base: string): string
	return Stores.name(base, RunService:IsStudio())
end

return Stores
