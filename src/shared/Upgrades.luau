--!strict
-- Upgrade rules: levels, prices and what the server checks before a purchase.
-- Pure logic, no services; the list comes from Config.Upgrades.
-- Levels are { [upgradeId] = level }, level 0 = not bought.

export type Definition = { Id: string, Name: string, Description: string, Prices: { number }, Wear: string? }
export type Levels = { [string]: number }
export type BuyDecision = "Ok" | "Unknown" | "Maxed" | "NotEnoughMoney" | "Offline"

local Upgrades = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Upgrades.find(id: any, cfg: any): Definition?
	if type(id) ~= "string" then
		return nil
	end
	for _, def in cfg.List do
		if def.Id == id then
			return def
		end
	end
	return nil
end

function Upgrades.maxLevel(def: Definition): number
	return #def.Prices
end

function Upgrades.newLevels(cfg: any): Levels
	local levels = {}
	for _, def in cfg.List do
		levels[def.Id] = 0
	end
	return levels
end

-- A level read back from anywhere (an attribute, a table): a whole number >= 0, anything else = 0.
function Upgrades.readLevel(value: any): number
	if not isFinite(value) or value < 0 then
		return 0
	end
	return math.floor(value)
end

-- The price of the next level; nil when the upgrade is at its top level.
function Upgrades.nextPrice(def: Definition, level: any): number?
	return def.Prices[Upgrades.readLevel(level) + 1]
end

-- The server's check before taking the money.
function Upgrades.canBuy(id: any, levels: Levels, money: any, blackout: boolean, cfg: any): BuyDecision
	local def = Upgrades.find(id, cfg)
	if def == nil then
		return "Unknown"
	elseif blackout then
		return "Offline"
	end
	local price = Upgrades.nextPrice(def, levels[def.Id])
	if price == nil then
		return "Maxed"
	elseif not isFinite(money) or money < price then
		return "NotEnoughMoney"
	end
	return "Ok"
end

-- One level up (the caller already checked canBuy and took the money). Returns the new level,
-- nil for an unknown upgrade. Never goes above the top level.
function Upgrades.buy(levels: Levels, id: string, cfg: any): number?
	local def = Upgrades.find(id, cfg)
	if def == nil then
		return nil
	end
	local level = math.min(Upgrades.readLevel(levels[def.Id]) + 1, Upgrades.maxLevel(def))
	levels[def.Id] = level
	return level
end

-- "Level 1/3"; a one-level upgrade is either installed or not.
function Upgrades.levelText(level: number, maxLevel: number): string
	if maxLevel == 1 then
		return if level >= 1 then "Installed" else "Not installed"
	end
	return string.format("Level %d/%d", level, maxLevel)
end

-- The buy button of a card.
function Upgrades.buttonText(decision: string, price: number?): string
	if decision == "Maxed" or price == nil then
		return "MAX"
	elseif decision == "Offline" then
		return "OFFLINE"
	elseif decision == "Ok" then
		return "BUY ⚡ " .. price
	end
	return "⚡ " .. price
end

local RESULT_TEXT = {
	NotEnoughMoney = "Not enough Power Money",
	Maxed = "Already at the top level",
	Offline = "OFFLINE: no power",
	Unknown = "Unknown upgrade",
}

-- Why a purchase failed (the status line of the shop window).
function Upgrades.resultText(decision: string): string
	return RESULT_TEXT[decision] or decision
end

-- FacilityState attribute with the level of an upgrade (the reactor and the shop window read it).
function Upgrades.attributeName(id: string): string
	return "Upgrade_" .. id
end

return Upgrades
