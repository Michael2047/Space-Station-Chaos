-- Tests for ServerScriptService.Server.ConsumableServer helpers: how much eating an item heals.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local ConsumableServer = require(game:GetService("ServerScriptService").Server.ConsumableServer)
	local ItemServer = require(game:GetService("ServerScriptService").Server.ItemServer)
	local expect = t.expect

	local function meal(attributes: { [string]: any }): BasePart
		local item = ItemServer.makeShopItem({ Item = "ReadyMeal" }, CFrame.new()) :: BasePart
		for key, value in attributes do
			item:SetAttribute(key, value)
		end
		return item
	end

	local HEAL = Config.Consumables.Items.ReadyMeal.Heal

	t.test("healFor of normal food is its Heal", function()
		local item = meal({})
		expect.equal(ConsumableServer.healFor(Config.Consumables.Items.ReadyMeal, item, 100), HEAL)
		item:Destroy()
	end)

	t.test("healFor of warm food is multiplied", function()
		local item = meal({ Warm = true })
		expect.equal(ConsumableServer.healFor(Config.Consumables.Items.ReadyMeal, item, 100), HEAL * Config.Kitchen.Microwave.WarmMultiplier)
		item:Destroy()
	end)

	t.test("healFor of spoiled food is 0, warm or not", function()
		local item = meal({ Spoiled = true, Warm = true })
		expect.equal(ConsumableServer.healFor(Config.Consumables.Items.ReadyMeal, item, 100), 0)
		item:Destroy()
	end)

	-- Medicine is never spoiled or warm: a bandage still heals a share of max health.
	t.test("healFor of a bandage is a share of max health", function()
		local bandage = ItemServer.makeShopItem({ Item = "Bandage" }, CFrame.new()) :: BasePart
		expect.near(ConsumableServer.healFor(Config.Consumables.Items.Bandage, bandage, 100), 30)
		bandage:Destroy()
	end)
end
