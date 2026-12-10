--!strict
-- MarketplaceService.ProcessReceipt can be set only once, so every developer product registers its
-- handler here (DeathServer: the Robux revive, RobuxShopServer: the shop). init.server.luau sets
-- ProcessReceipt to router.handle. Unknown products and handler errors answer NotProcessedYet:
-- Roblox asks again later, a purchase is never granted by mistake.

local ReceiptRouter = {}

export type Decision = "Granted" | "NotProcessedYet"
export type Handler = ({ [string]: any }) -> Decision
export type Router = {
	register: (productId: number, handler: Handler) -> (),
	handle: (info: { [string]: any }) -> Decision,
}

function ReceiptRouter.new(): Router
	local handlers: { [number]: Handler } = {}

	local function register(productId: number, handler: Handler)
		if type(productId) ~= "number" or productId <= 0 then
			return -- 0 = the product is not created on Roblox yet
		end
		if handlers[productId] then
			error("[Receipt] product " .. productId .. " has two handlers")
		end
		handlers[productId] = handler
	end

	local function handle(info: { [string]: any }): Decision
		if type(info) ~= "table" then
			return "NotProcessedYet"
		end
		local handler = handlers[info.ProductId]
		if handler == nil then
			return "NotProcessedYet"
		end
		local ok, decision = pcall(handler, info)
		if not ok then
			warn("[Receipt] product " .. tostring(info.ProductId) .. " failed: " .. tostring(decision))
			return "NotProcessedYet"
		end
		return if decision == "Granted" then "Granted" else "NotProcessedYet"
	end

	return { register = register, handle = handle }
end

function ReceiptRouter.toEnum(decision: Decision): Enum.ProductPurchaseDecision
	return if decision == "Granted"
		then Enum.ProductPurchaseDecision.PurchaseGranted
		else Enum.ProductPurchaseDecision.NotProcessedYet
end

return ReceiptRouter
