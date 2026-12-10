--!strict
-- The Robux shop on the station (Config.RobuxShop, rules: Shared.RobuxShop). The client's SHOP
-- window asks Roblox to sell a product (MarketplaceService:PromptProductPurchase); the receipt comes
-- here through the ReceiptRouter and is given:
--   Item    an item from the order catalog into the buyer's free slot (else at their feet)
--   Money   +Amount Power Money for the team (Economy.gift)
--   Fuel    an express box with the rod dropped at the Storage Warehouse at once
--   Cleanup the whole team's body radiation to 0 and tiredness gone
-- Given once: the purchase id is remembered (this server) and saved (other servers). A purchase that
-- can't happen right now (dead buyer, day changing) waits in a queue; the receipt is granted at once.
-- Team money comes at once while the station is bankrupt (Shared.Bankruptcy): it pays off the debt.
-- Never in the training shift (the receipt waits; the SHOP button is hidden there).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local RobuxShop = require(ReplicatedStorage.Shared.RobuxShop)
local Shop = require(ReplicatedStorage.Shared.Shop)
local ItemServer = require(script.Parent.ItemServer)
local ReceiptRouter = require(script.Parent.ReceiptRouter)

local RobuxShopServer = {}

export type ReceiptDeps = {
	online: boolean, -- the buyer is in this server
	tutorial: boolean,
	running: boolean, -- the day runs (not changing, no restart)
	bailout: boolean?, -- the station is bankrupt right now: team money comes at once
	alive: boolean, -- the buyer has a living character
	alreadyGranted: (string) -> boolean, -- this purchase id was given before (here or saved)
	apply: (RobuxShop.Product) -> (),
	queue: (RobuxShop.Product) -> (),
	record: (string) -> (), -- remember + save the purchase id
}

function RobuxShopServer.processReceipt(info: { [string]: any }, cfg: any, deps: ReceiptDeps): ReceiptRouter.Decision
	local product = RobuxShop.find(info.ProductId, cfg)
	local purchaseId = info.PurchaseId
	if product == nil or not deps.online or type(purchaseId) ~= "string" then
		return "NotProcessedYet"
	end
	if deps.alreadyGranted(purchaseId) then
		return "Granted"
	end
	local decision = RobuxShop.decide(product, {
		tutorial = deps.tutorial,
		running = deps.running,
		alive = deps.alive,
		bailout = deps.bailout,
	})
	if decision == "Refuse" then
		return "NotProcessedYet"
	end
	deps.record(purchaseId)
	if decision == "Now" then
		deps.apply(product)
	else
		deps.queue(product)
	end
	return "Granted"
end

export type QueueEntry = { UserId: number, Product: RobuxShop.Product }

-- Gives every queued purchase that can be given now (in order); returns the ones still waiting.
function RobuxShopServer.drain(queue: { QueueEntry }, canGive: (QueueEntry) -> boolean, give: (QueueEntry) -> ()): { QueueEntry }
	local left = {}
	for _, entry in queue do
		if canGive(entry) then
			give(entry)
		else
			table.insert(left, entry)
		end
	end
	return left
end

export type Deps = {
	router: ReceiptRouter.Router,
	day: { isRunning: () -> boolean },
	items: ItemServer.Api,
	inventory: { add: (Player, BasePart) -> boolean },
	economy: { gift: (number) -> boolean, isBailout: () -> boolean },
	shop: { dropNow: ({ string }) -> () }?,
	radiation: { setBody: (Player, number) -> () },
	sprint: { endTired: (Player) -> () },
	saves: { hasPurchase: (Player, string) -> boolean, recordPurchase: (Player, string) -> boolean },
}

local function isAlive(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return humanoid ~= nil and humanoid.Health > 0 and root ~= nil and player:GetAttribute("Dead") ~= true
end

function RobuxShopServer.start(deps: Deps)
	local cfg = Config.RobuxShop
	local problem = RobuxShop.validate(cfg, Config.Shop)
	if problem then
		warn("[RobuxShop] config: " .. problem .. " (the shop is off)")
		return
	end
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local granted: { [string]: boolean } = {} -- purchase ids given on this server
	local queue: { QueueEntry } = {}

	-- an item from the order catalog into the buyer's hands (a free slot, else at their feet)
	local function giveItem(player: Player, product: RobuxShop.Product)
		local entry = Shop.findItem(product.ShopId, Config.Shop)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if entry == nil or root == nil then
			return
		end
		local spot = root.CFrame * CFrame.new(0, 0, -2)
		local item = deps.items.spawn(ItemServer.makeShopItem(entry, spot))
		local itemRoot = ItemServer.findItemRoot(item)
		if itemRoot == nil or deps.inventory.add(player, itemRoot) then
			return
		end
		-- not a slot item (the hazmat suit is carried) or the slots are full: into the hands if free
		if deps.items.stash(itemRoot) then
			if deps.items.give(player, itemRoot, spot) then
				return
			end
			deps.items.place(itemRoot, spot)
		end
		notice:FireClient(player, product.Name .. " is on the floor in front of you")
	end

	local function apply(player: Player?, product: RobuxShop.Product, buyerName: string)
		if product.Kind == "Item" then
			if player then
				giveItem(player, product)
			end
		elseif product.Kind == "Money" then
			deps.economy.gift(product.Amount or 0)
		elseif product.Kind == "Fuel" then
			if deps.shop then
				deps.shop.dropNow({ product.ShopId :: string })
			end
		elseif product.Kind == "Cleanup" then
			for _, p in Players:GetPlayers() do
				deps.radiation.setBody(p, 0)
				deps.sprint.endTired(p)
			end
		end
		local text = RobuxShop.notice(product, buyerName)
		if text then
			notice:FireAllClients(text)
		end
	end

	local function handle(info: { [string]: any }): ReceiptRouter.Decision
		local player = Players:GetPlayerByUserId(info.PlayerId)
		return RobuxShopServer.processReceipt(info, cfg, {
			online = player ~= nil,
			tutorial = GameMode.tutorial(),
			running = deps.day.isRunning(),
			bailout = deps.economy.isBailout(),
			alive = player ~= nil and isAlive(player),
			alreadyGranted = function(purchaseId: string): boolean
				return granted[purchaseId] == true or (player ~= nil and deps.saves.hasPurchase(player, purchaseId))
			end,
			apply = function(product)
				apply(player, product, if player then player.DisplayName else "Someone")
			end,
			queue = function(product)
				table.insert(queue, { UserId = info.PlayerId, Product = product })
				if player then
					notice:FireClient(player, product.Name .. ": you get it as soon as possible")
				end
			end,
			record = function(purchaseId: string)
				granted[purchaseId] = true
				if player and not deps.saves.recordPurchase(player, purchaseId) then
					warn("[RobuxShop] purchase " .. purchaseId .. " given but its id could not be saved")
				end
			end,
		})
	end
	for _, product in cfg.Products do
		deps.router.register(product.ProductId, handle)
	end

	-- Studio only: a fake receipt through the same path, to try a product without the purchase window
	-- (execute_luau: ServerStorage.RobuxShopStudioGive:Invoke(player, "TeamMoney500"))
	if RunService:IsStudio() then
		local fake = 0
		local give = Instance.new("BindableFunction")
		give.Name = "RobuxShopStudioGive"
		give.OnInvoke = function(player: Player, id: string): string
			for _, product in cfg.Products do
				if product.Id == id then
					fake += 1
					return handle({ ProductId = product.ProductId, PlayerId = player.UserId, PurchaseId = "studio-" .. fake })
				end
			end
			return "unknown product " .. tostring(id)
		end
		give.Parent = game:GetService("ServerStorage")
	end

	-- the queue: an item when its buyer is up again, team purchases when the day runs again (team
	-- money also while the station is bankrupt: bought on the end-of-day screen, it still pays the debt).
	-- A buyer who left before getting their item loses it (team purchases still happen).
	task.spawn(function()
		while true do
			task.wait(cfg.QueueSeconds)
			if #queue > 0 then
				queue = RobuxShopServer.drain(queue, function(entry): boolean
					local player = Players:GetPlayerByUserId(entry.UserId)
					if entry.Product.Kind == "Item" then
						return player == nil or isAlive(player) -- gone: dropped from the queue (nothing to give to)
					end
					-- team purchases: as decide says now (team money also while bankrupt: it pays the debt)
					local ctx = { tutorial = false, running = deps.day.isRunning(), alive = true, bailout = deps.economy.isBailout() }
					return RobuxShop.decide(entry.Product, ctx) == "Now"
				end, function(entry)
					local player = Players:GetPlayerByUserId(entry.UserId)
					if entry.Product.Kind == "Item" and player == nil then
						warn("[RobuxShop] " .. entry.Product.Id .. " for " .. entry.UserId .. " lost: the buyer left")
						return
					end
					apply(player, entry.Product, if player then player.DisplayName else "Someone")
				end)
			end
		end
	end)
end

return RobuxShopServer
