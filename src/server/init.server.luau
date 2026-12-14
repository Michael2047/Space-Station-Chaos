-- A crew from the lobby: the station starts only when the whole crew loaded (CrewServer).
local crew = require(script.CrewServer).start()
crew.waitForCrew()
local sprint = require(script.SprintServer).start()
local day = require(script.DayServer).start(sprint, crew)
local items = require(script.ItemServer).start()
local inventory = require(script.InventoryServer).start(items, day)
local saves = require(script.PlayerDataServer).start(day)
local mvp = require(script.MvpServer).start(day, saves)
require(script.LeaderboardServer).start(day, saves) -- after the saves: the record counts this shift
-- the training shift (TutorialServer, started last) hears the same events as the MVP points
local tutorial = { notify = function(_: Player?, _: string) end, ordered = function(_: Player, _: { string }) end }
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local DayTasks = require(game:GetService("ReplicatedStorage").Shared.DayTasks)
local function award(player: Player, action: string)
	mvp.award(player, action)
	tutorial.notify(player, action)
	-- some actions finish a day task too (a rod loaded, the pressure calibrated): Config.Tasks.ActionTasks
	local taskId = DayTasks.forAction(Config.Tasks.ActionTasks, action)
	if taskId then
		day.completeTask(taskId, player)
	end
end
-- every developer product (Robux revive, Robux shop) answers through one ProcessReceipt
local router = require(script.ReceiptRouter).new()
game:GetService("MarketplaceService").ProcessReceipt = function(info)
	return require(script.ReceiptRouter).toEnum(router.handle(info))
end
require(script.DeathServer).start(day, items, saves, award, inventory, router)
require(script.LockerServer).start(day, items, inventory)
local wear = require(script.WearServer).start(day)
require(script.ControlRoomServer).start(day.completeTask)
local reactor = require(script.ReactorServer).start(day, items, award)
require(script.BasementServer).start(reactor.releasePressure, reactor.openValve, award)
require(script.PowerPanelServer).start(reactor.setPower)
require(script.CoolantServer).start(day, reactor)
require(script.ReactorCheckServer).start(day, reactor)
require(script.LightingServer).start() -- before PowerServer: it saves the lamps for blackouts
require(script.PowerServer).start(day, wear)
require(script.ReactorAlarmServer).start(day) -- after PowerServer: it listens for the power-cut siren
require(script.WiresServer).start(day, wear)
require(script.ServerRepairServer).start(day, wear)
local ventilation = require(script.VentilationServer).start(day, wear)
local economy = require(script.EconomyServer).start(day)
require(script.WasteServer).start(items, economy, day, function()
	tutorial.notify(nil, "Sealed")
end, function()
	tutorial.notify(nil, "Sold")
end)
local decon = require(script.DeconServer).start(day)
-- solar storms: radiation from outside, the shield button on the Bridge
local ship = workspace:WaitForChild("Ship", 10)
local storm = require(script.StormServer).start({
	isRunning = function()
		return day.isRunning() and not day.isRoundOver()
	end,
	distance = economy.distance,
	zones = require(script.RadiationServer).getZones(ship and ship:FindFirstChild("RadiationZones")),
})
local radiation = require(script.RadiationServer).start(day, items, ventilation, decon, storm)
local shop = require(script.ShopServer).start(day, items, economy, function(player: Player, ids: { string })
	tutorial.ordered(player, ids)
end)
require(script.UpgradeServer).start(day, economy, wear)
local kitchen = require(script.KitchenServer).start(day, items, economy, inventory)
require(script.ConsumableServer).start(items, sprint, radiation, kitchen, inventory)
require(script.RobuxShopServer).start({
	router = router,
	day = day,
	items = items,
	inventory = inventory,
	economy = economy,
	shop = shop,
	radiation = radiation,
	sprint = sprint,
	saves = saves,
})
-- out of fuel ends the mission (no fuel burning, no spare cell, no money for one): server only
require(script.FlightServer).start({
	day = day,
	slots = reactor.fuelSlots,
	items = function()
		local all = items.list()
		for _, root in items.stashed() do -- lockers and inventories
			table.insert(all, root)
		end
		return all
	end,
	pending = function()
		return if shop then shop.pending() else {}
	end,
	money = economy.moneyByMorning,
})
local extinguisher = require(script.ExtinguisherServer).start(items, inventory)
require(script.FireServer).start(day, extinguisher)
require(script.PuddleServer).start(day, items, inventory)
require(script.ToiletServer).start(day, items)
require(script.DoorServer).start()
require(script.ExhaustionServer).start(day)
require(script.DartsServer).start()
require(script.FitnessServer).start(day)
require(script.SeatServer).start()
require(script.BunkServer).start()
require(script.MinimapServer).start()
tutorial = require(script.TutorialServer).start({
	day = day,
	reactor = reactor,
	wear = wear,
	radiation = radiation,
	items = items,
	saves = saves,
	crew = crew,
	economy = economy,
})
