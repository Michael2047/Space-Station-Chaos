-- Tests for ServerScriptService.Server.SprintServer helpers: reading a player's speed boosts.
return function(t)
	local SprintServer = require(game:GetService("ServerScriptService").Server.SprintServer)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	-- A Folder stands in for the Player: both carry the boost end times as attributes.
	t.test("boostsOf reads adrenaline and coffee end times", function()
		local player = Instance.new("Folder")
		player:SetAttribute("AdrenalineUntil", 50)
		player:SetAttribute("CoffeeUntil", 70)
		local boosts = SprintServer.boostsOf(player)
		expect.equal(boosts.Adrenaline, 50)
		expect.equal(boosts.Coffee, 70)
		player:Destroy()
	end)

	-- speed limits: Tired, carrying something heavy, mentally exhausted; the slowest wins
	t.test("speedLimitOf is nil for a fresh player", function()
		local player = Instance.new("Folder")
		expect.equal(SprintServer.speedLimitOf(player), nil)
		player:Destroy()
	end)

	t.test("speedLimitOf: an exhausted player walks at normal speed (no sprint)", function()
		local player = Instance.new("Folder")
		player:SetAttribute("Exhausted", true)
		expect.equal(SprintServer.speedLimitOf(player), Config.Movement.WalkSpeed)
		player:Destroy()
	end)

	t.test("speedLimitOf takes the slowest limit", function()
		local player = Instance.new("Folder")
		player:SetAttribute("Exhausted", true)
		player:SetAttribute("CarryingHeavy", true)
		expect.equal(SprintServer.speedLimitOf(player), math.min(Config.Movement.WalkSpeed, Config.Items.HeavyWalkSpeed))
		player:SetAttribute("TiredUntil", workspace:GetServerTimeNow() + 60)
		expect.equal(
			SprintServer.speedLimitOf(player),
			math.min(Config.Movement.WalkSpeed, Config.Items.HeavyWalkSpeed, Config.Tired.WalkSpeed)
		)
		player:Destroy()
	end)

	t.test("boostsOf has nothing for a player without boosts", function()
		local player = Instance.new("Folder")
		expect.equal(next(SprintServer.boostsOf(player)), nil)
		player:Destroy()
	end)
end
