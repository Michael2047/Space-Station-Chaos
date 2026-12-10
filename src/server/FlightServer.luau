--!strict
-- The "out of fuel" end of a mission, on the server only (user, 2026-12-10; never trust the client).
-- Out of fuel (Shared.Flight.isOutOfFuel): nothing burns in the engine (ReactorServer's slots), no
-- spare fuel cell anywhere (fresh rods in the world, in containers, in lockers, in unopened delivery
-- boxes and in the order on its way) and the money by morning (balance + the cycle's earnings -
-- tonight's fine: Economy.moneyByMorning) does not buy the cheapest fuel of Config.Shop.Catalog.
-- Then everyone gets a warning and Config.Flight.OutOfFuelSeconds to find or buy a cell (the Robux
-- shop's express fuel too); fuel found: the countdown stops; time up: the mission is lost
-- ("OutOfFuel"). Only while the day runs (not in the evening, not during the end screen) and never
-- in the training shift.
-- Replicated: DayState.OutOfFuelEndsAt (server time the mission is lost, nil = no countdown); the
-- HUD shows it under the distance (MoneyController).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Flight = require(ReplicatedStorage.Shared.Flight)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local ShopServer = require(script.Parent.ShopServer)

local FlightServer = {}

-- A fresh fuel rod: not spent, fuel left.
function FlightServer.isSpareCell(root: Instance?): boolean
	if root == nil or root:GetAttribute("ItemKind") ~= "FuelRod" or root:GetAttribute("Spent") == true then
		return false
	end
	local fuel = root:GetAttribute("Fuel")
	return type(fuel) == "number" and fuel == fuel and fuel > 0
end

-- Spare cells: fresh rods among `roots` (item roots), fuel inside unopened delivery boxes among them
-- and fuel in `pendingIds` (the catalog ids of the order on its way).
function FlightServer.countSpareCells(roots: { Instance }?, pendingIds: { string }?, catalog: any): number
	local n = 0
	for _, root in roots or {} do
		if FlightServer.isSpareCell(root) then
			n += 1
		elseif root:GetAttribute("ItemKind") == "DeliveryBox" then
			for _, id in ShopServer.boxContents(root) do
				if Flight.isFuelItem(id, catalog) then
					n += 1
				end
			end
		end
	end
	for _, id in pendingIds or {} do
		if Flight.isFuelItem(id, catalog) then
			n += 1
		end
	end
	return n
end

-- What one check looks at. Cheapest: Flight.cheapestFuelPrice of the shop (nil = no fuel sold).
export type Input = { Running: boolean, Slots: any, Spares: number, Money: number, Cheapest: number? }
export type Event = Flight.WatchEvent | "Paused"

-- One check of the ship. While the day is not running a countdown is dropped quietly ("Paused"): the
-- next morning looks again, with the night's pay in.
function FlightServer.check(watch: Flight.Watch, input: Input, now: number, seconds: number): Event?
	if not input.Running then
		if watch.EndsAt ~= nil then
			watch.EndsAt = nil
			return "Paused"
		end
		return nil
	end
	local out = Flight.isOutOfFuel(input.Slots, input.Spares, input.Money, input.Cheapest)
	return Flight.watchStep(watch, out, now, seconds)
end

export type DayApi = {
	isRunning: () -> boolean,
	isRoundOver: () -> boolean,
	endRound: (any) -> (), -- yields until the new round has started
}
export type Deps = {
	day: DayApi,
	slots: () -> { any }, -- the engine's fuel slots (ReactorServer fuelSlots)
	items: () -> { Instance }, -- every item root, the stashed ones too
	pending: () -> { string }, -- catalog ids of the order on its way (none without a shop)
	money: () -> number, -- Economy.moneyByMorning
}

function FlightServer.start(deps: Deps)
	if GameMode.tutorial() then
		return -- the training shift never runs out of fuel
	end
	local cfg = Config.Flight
	local dayState = ReplicatedStorage.DayState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local cheapest = Flight.cheapestFuelPrice(Config.Shop.Catalog)
	local watch = Flight.newWatch()

	task.spawn(function()
		while true do
			task.wait(cfg.CheckSeconds)
			local running = deps.day.isRunning() and not deps.day.isRoundOver()
			local input: Input = { Running = running, Slots = {}, Spares = 0, Money = 0, Cheapest = cheapest }
			if running then
				local ok, err = pcall(function()
					input.Slots = deps.slots()
					input.Spares = FlightServer.countSpareCells(deps.items(), deps.pending(), Config.Shop.Catalog)
					input.Money = deps.money()
				end)
				if not ok then
					warn("[Flight] fuel check failed: " .. tostring(err))
					input.Running = false -- a broken check never ends a mission
				end
			end
			local event = FlightServer.check(watch, input, workspace:GetServerTimeNow(), cfg.OutOfFuelSeconds)
			if event == "Started" then
				dayState:SetAttribute("OutOfFuelEndsAt", watch.EndsAt)
				notice:FireAllClients(Flight.noticeText(cfg.OutOfFuelSeconds))
			elseif event == "Cancelled" then
				dayState:SetAttribute("OutOfFuelEndsAt", nil)
				notice:FireAllClients(Flight.cancelText())
			elseif event == "Paused" then
				dayState:SetAttribute("OutOfFuelEndsAt", nil)
			elseif event == "Expired" then
				dayState:SetAttribute("OutOfFuelEndsAt", nil)
				deps.day.endRound("OutOfFuel") -- yields until the new round has started
				watch = Flight.newWatch()
			end
		end
	end)
end

return FlightServer
