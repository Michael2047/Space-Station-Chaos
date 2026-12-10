--!strict
-- Ordering terminal rules: the catalog, the cart and what the server checks before an order.
-- Pure logic, no services; the catalog and limits come from Config.Shop.
-- A cart is { [itemId] = quantity }.

export type Entry = { Id: string, Section: string, Name: string, Price: number, Item: string, FuelType: string?, Description: string? }
export type Cart = { [string]: number }
export type OrderDecision = "Ok" | "Empty" | "TooMany" | "NotEnoughMoney" | "Offline" | "Busy"

local Shop = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function Shop.findItem(id: any, cfg: any): Entry?
	if type(id) ~= "string" then
		return nil
	end
	for _, entry in cfg.Catalog do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

function Shop.itemsIn(section: string, cfg: any): { Entry }
	local list = {}
	for _, entry in cfg.Catalog do
		if entry.Section == section then
			table.insert(list, entry)
		end
	end
	return list
end

function Shop.cartCount(cart: Cart): number
	local count = 0
	for _, quantity in cart do
		count += quantity
	end
	return count
end

function Shop.cartTotal(cart: Cart, cfg: any): number
	local total = 0
	for id, quantity in cart do
		local entry = Shop.findItem(id, cfg)
		if entry then
			total += entry.Price * quantity
		end
	end
	return total
end

-- + / - in the terminal: never below 0, never more than MaxItemsPerOrder items in the cart.
function Shop.addToCart(cart: Cart, id: string, delta: number, cfg: any)
	if Shop.findItem(id, cfg) == nil then
		return
	end
	local current = cart[id] or 0
	local wanted = math.max(0, current + delta)
	local room = cfg.MaxItemsPerOrder - (Shop.cartCount(cart) - current)
	local quantity = math.min(wanted, math.max(0, room))
	cart[id] = if quantity > 0 then quantity else nil
end

-- Whatever a client sends becomes a clean cart: known ids, whole positive quantities. nil for junk.
function Shop.sanitizeCart(raw: any, cfg: any): Cart?
	if type(raw) ~= "table" then
		return nil
	end
	local cart = {}
	for id, quantity in raw do
		if type(id) == "string" and Shop.findItem(id, cfg) and isFinite(quantity) and quantity >= 1 and quantity == math.floor(quantity) then
			cart[id] = quantity
		end
	end
	return cart
end

-- The server's check before taking the money.
function Shop.canOrder(cart: Cart, money: any, blackout: boolean, deliveryPending: boolean, cfg: any): OrderDecision
	if blackout then
		return "Offline"
	elseif deliveryPending then
		return "Busy"
	end
	local count = Shop.cartCount(cart)
	if count <= 0 then
		return "Empty"
	elseif count > cfg.MaxItemsPerOrder then
		return "TooMany"
	elseif not isFinite(money) or money < Shop.cartTotal(cart, cfg) then
		return "NotEnoughMoney"
	end
	return "Ok"
end

local ORDER_TEXT = {
	Ok = "ORDER",
	Empty = "Cart is empty",
	TooMany = "Too many items",
	NotEnoughMoney = "Not enough Power Money",
	Offline = "OFFLINE: no power",
	Busy = "Delivery on its way",
}

-- The Order button's text for a decision.
function Shop.orderText(decision: string): string
	return ORDER_TEXT[decision] or decision
end

-- One entry per item to deliver, in catalog order.
function Shop.expandCart(cart: Cart, cfg: any): { Entry }
	local list = {}
	for _, entry in cfg.Catalog do
		for _ = 1, cart[entry.Id] or 0 do
			table.insert(list, entry)
		end
	end
	return list
end

-- Where `count` items land when the box opens: a grid around the platform's center.
function Shop.dropOffsets(count: number, platformSize: Vector3): { Vector3 }
	local offsets = {}
	local columns = math.max(1, math.ceil(math.sqrt(count)))
	local rows = math.max(1, math.ceil(count / columns))
	local spanX = math.min(platformSize.X - 3, columns * 2.5)
	local spanZ = math.min(platformSize.Z - 3, rows * 2.5)
	for i = 1, count do
		local column = (i - 1) % columns
		local row = (i - 1) // columns
		local x = if columns > 1 then -spanX / 2 + spanX * column / (columns - 1) else 0
		local z = if rows > 1 then -spanZ / 2 + spanZ * row / (rows - 1) else 0
		table.insert(offsets, Vector3.new(x, 0, z))
	end
	return offsets
end

function Shop.deliveryText(now: number, deliverAt: any): string
	if not isFinite(deliverAt) then
		return ""
	end
	local left = math.ceil(deliverAt - now - 1e-9)
	if left <= 0 then
		return "Delivery arriving..."
	end
	return "Delivery in " .. left .. " s"
end

return Shop
