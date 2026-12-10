--!strict
-- The Robux shop's rules (Config.RobuxShop): one-time purchases for Robux on the station. The
-- client lists what is for sale and asks Roblox to sell it; RobuxShopServer gives it when the
-- receipt arrives (decide: now, or queued until the buyer is up / the day runs again).

local Shop = require(script.Parent.Shop)

local RobuxShop = {}

export type Product = {
	Id: string,
	Section: string,
	Kind: string, -- "Item" | "Money" | "Fuel" | "Cleanup"
	Name: string,
	Description: string,
	Robux: number,
	ProductId: number,
	ShopId: string?,
	Amount: number?,
}
-- bailout: the station is bankrupt right now (DayState.BailoutEndsAt is set)
export type Context = { tutorial: boolean, running: boolean, alive: boolean, bailout: boolean? }
export type Decision = "Now" | "Queue" | "Refuse"

local KINDS = { Item = true, Money = true, Fuel = true, Cleanup = true }

-- nil when the config is fine, else what is wrong.
function RobuxShop.validate(cfg: any, shopCfg: any): string?
	local ids = {}
	local productIds = {}
	for _, p in cfg.Products do
		if ids[p.Id] then
			return "two products " .. tostring(p.Id)
		end
		ids[p.Id] = true
		if p.ProductId > 0 then
			if productIds[p.ProductId] then
				return "two products with ProductId " .. p.ProductId
			end
			productIds[p.ProductId] = true
		end
		if not KINDS[p.Kind] then
			return p.Id .. ": unknown Kind " .. tostring(p.Kind)
		end
		if table.find(cfg.Sections, p.Section) == nil then
			return p.Id .. ": unknown Section " .. tostring(p.Section)
		end
		if type(p.Robux) ~= "number" or p.Robux <= 0 then
			return p.Id .. ": no price"
		end
		if (p.Kind == "Item" or p.Kind == "Fuel") and Shop.findItem(p.ShopId, shopCfg) == nil then
			return p.Id .. ": ShopId " .. tostring(p.ShopId) .. " is not in the order catalog"
		end
		if p.Kind == "Money" and (type(p.Amount) ~= "number" or p.Amount <= 0) then
			return p.Id .. ": no Amount"
		end
	end
	return nil
end

-- The product a receipt is for (nil: not a shop product, or not created yet).
function RobuxShop.find(productId: any, cfg: any): Product?
	if type(productId) ~= "number" or productId <= 0 then
		return nil
	end
	for _, p in cfg.Products do
		if p.ProductId == productId then
			return p
		end
	end
	return nil
end

-- What the shop window shows in a section: products created on Roblox, in catalog order.
function RobuxShop.forSale(cfg: any, section: string): { Product }
	local list = {}
	for _, p in cfg.Products do
		if p.Section == section and p.ProductId > 0 then
			table.insert(list, p)
		end
	end
	return list
end

function RobuxShop.priceText(robux: number): string
	return "R$ " .. robux
end

-- When a paid product is given. Refuse: the training shift sells nothing (the receipt waits).
function RobuxShop.decide(product: Product, ctx: Context): Decision
	if ctx.tutorial then
		return "Refuse"
	end
	if product.Kind == "Item" then
		return if ctx.alive then "Now" else "Queue"
	end
	-- bankrupt (Shared.Bankruptcy): the day is not running, but team money must pay the debt off now
	if product.Kind == "Money" and ctx.bailout == true then
		return "Now"
	end
	return if ctx.running then "Now" else "Queue"
end

-- What everyone is told about a team purchase (nil for personal items).
function RobuxShop.notice(product: Product, buyer: string): string?
	if product.Kind == "Money" then
		return string.format("%s gave the team +%d Power Money!", buyer, product.Amount or 0)
	elseif product.Kind == "Fuel" then
		return buyer .. " ordered an express Plutonium rod: it is in the Cargo Bay!"
	elseif product.Kind == "Cleanup" then
		return buyer .. " paid for a cleanup: radiation and tiredness gone for the whole team!"
	end
	return nil
end

return RobuxShop
