-- Tests for ReplicatedStorage.Shared.Stores: in Studio every DataStore gets its own name
-- (Config.Saves.StudioPrefix), so testing never touches the live saves or the records boards
-- (user, 2026-12-09: Studio access to API services is on).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local Stores = require(ReplicatedStorage.Shared.Stores)
	local expect = t.expect

	t.test("name: the live name in a live game, the Studio name in Studio", function()
		expect.equal(Stores.name("PlayerData_v1", false), "PlayerData_v1")
		expect.equal(Stores.name("PlayerData_v1", true), Config.Saves.StudioPrefix .. "PlayerData_v1")
		expect.equal(Stores.name("BestDaysWeek_2914", true), Config.Saves.StudioPrefix .. "BestDaysWeek_2914")
	end)

	t.test("the Studio prefix is not empty (Studio and live names never meet)", function()
		expect.truthy(type(Config.Saves.StudioPrefix) == "string" and #Config.Saves.StudioPrefix > 0)
		expect.truthy(Stores.name(Config.Saves.StoreName, true) ~= Config.Saves.StoreName)
	end)

	t.test("live: this server's name (the tests run in Studio: the Studio name)", function()
		expect.equal(Stores.live("PlayerData_v1"), Stores.name("PlayerData_v1", game:GetService("RunService"):IsStudio()))
	end)
end
