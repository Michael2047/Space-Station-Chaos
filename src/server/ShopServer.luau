--!strict
-- Ordering terminal on the server. E on the terminal opens the shop window (ShopController);
-- the client sends its cart ("Order" over Remotes.ShopEvent) and the server checks everything
-- (distance, power, no delivery on its way, the item limit, the money) before taking the money.
-- After Config.Shop.DeliverySeconds a box drops through the hole in the roof onto the delivery
-- platform. The box is an item: a short click opens it (the goods jump out around it), holding the
-- mouse button carries it. Rules: Shared.Shop.
--
-- Map parts it uses (built in Studio):
--   Rooms.CargoBay.Props.OrderingTerminal        the terminal (E)
--   Rooms.CargoBay.Props.OrderingTerminalScreen  its screen
--   Rooms.CargoBay.Props.DeliveryPlatform        where boxes land (a hole in the roof above it)
-- Replicated as FacilityState attribute DeliveryAt (server time of the next drop, nil = none).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local ItemServer = require(script.Parent.ItemServer)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Shop = require(ReplicatedStorage.Shared.Shop)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local BOX_COLOR = Color3.fromRGB(160, 120, 70)
local OPEN_RANGE = 12 -- studs from a box to open it
local POP_SPEED = 10 -- studs/s: the goods jump out of the opened box

export type DayApi = { dayStarted: RBXScriptSignal }
export type EconomyApi = { money: () -> number, spend: (number) -> boolean }

local ShopServer = {}

-- The crate the drone drops: an item (it falls onto the platform). A short click opens it,
-- holding the mouse button carries it (CarryController).
function ShopServer.makeBox(cframe: CFrame, ids: { string }): BasePart
	local box = Instance.new("Part")
	box.Name = "DeliveryBox"
	box.Size = Vector3.new(3.5, 3.5, 3.5)
	box.CFrame = cframe
	box.Color = BOX_COLOR
	box.Material = Enum.Material.Cardboard
	box:SetAttribute("ItemKind", "DeliveryBox")
	box:SetAttribute("Contents", table.concat(ids, ","))
	for _, face in { Enum.NormalId.Top, Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		local tape = Instance.new("TextLabel")
		tape.Size = UDim2.fromScale(1, 0.22)
		tape.Position = UDim2.fromScale(0, 0.39)
		tape.BackgroundColor3 = Color3.fromRGB(230, 200, 60)
		tape.TextColor3 = Color3.fromRGB(40, 30, 10)
		tape.Font = Enum.Font.GothamBlack
		tape.TextScaled = true
		tape.Text = "CLICK: OPEN  -  HOLD: CARRY"
		tape.Parent = gui
		gui.Parent = box
	end
	return box
end

function ShopServer.boxContents(box: Instance): { string }
	local contents = box:GetAttribute("Contents")
	if type(contents) ~= "string" or contents == "" then
		return {}
	end
	return string.split(contents, ",")
end

-- What the terminal's own screen shows.
function ShopServer.screenText(blackout: boolean, deliverAt: number?, now: number): string
	if blackout then
		return "OFFLINE\nNo power"
	end
	local delivery = Shop.deliveryText(now, deliverAt)
	return "ORDER TERMINAL\n" .. (if delivery ~= "" then delivery else "Press E")
end

-- dropNow: a box with these catalog ids drops on the platform at once (the Robux shop's express fuel)
-- pending: the catalog ids of the order on its way (empty when none): the out-of-fuel check counts them
export type Api = { dropNow: ({ string }) -> (), pending: () -> { string } }

-- onOrder: told of every order placed (who, the catalog ids): the training's order mission
function ShopServer.start(day: DayApi, items: ItemServer.Api, economy: EconomyApi, onOrder: ((Player, { string }) -> ())?): Api?
	local cfg = Config.Shop
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local remote = ReplicatedStorage.Remotes.ShopEvent :: RemoteEvent

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local warehouse = rooms and rooms:FindFirstChild("CargoBay")
	local props = warehouse and warehouse:FindFirstChild("Props")
	local terminal = props and props:FindFirstChild("OrderingTerminal")
	local screen = props and props:FindFirstChild("OrderingTerminalScreen")
	local platform = props and props:FindFirstChild("DeliveryPlatform")
	if not (terminal and terminal:IsA("BasePart") and platform and platform:IsA("BasePart")) then
		warn("[Shop] no OrderingTerminal / DeliveryPlatform in CargoBay.Props, the shop is off")
		return nil
	end

	local carryRemote = ReplicatedStorage.Remotes.CarryEvent :: RemoteEvent
	local deliverAt: number? = nil
	local pendingIds: { string } = {} -- the catalog ids of the order on its way
	local token = 0 -- changes on a new round: a delivery on its way is cancelled

	local function isBlackout(): boolean
		return facility:GetAttribute("Blackout") == true
	end

	-- the terminal's screen
	local screenLabel: TextLabel? = nil
	if screen and screen:IsA("BasePart") then
		local gui = Instance.new("SurfaceGui")
		gui.Name = "ShopScreen"
		gui.Face = Enum.NormalId.Right -- toward the room (the screen sits on the terminal's +X side)
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 60
		gui.Parent = screen
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = Color3.fromRGB(10, 20, 30)
		label.TextColor3 = Color3.fromRGB(110, 220, 255)
		label.Font = Enum.Font.Code
		label.TextScaled = true
		label.Parent = gui
		screenLabel = label
	end
	local function drawScreen()
		if screenLabel then
			screenLabel.Text = ShopServer.screenText(isBlackout(), deliverAt, workspace:GetServerTimeNow())
		end
	end

	local function inRange(player: Player): boolean
		local distance = Reach.getDistance(player.Character, terminal.Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	-- E on the terminal: open the shop window (not during a blackout)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Ordering terminal"
	prompt.ActionText = "Use terminal"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = terminal
	prompt.Triggered:Connect(function(player: Player)
		if not inRange(player) then
			return
		end
		if isBlackout() then
			notice:FireClient(player, "The terminal is offline: no power")
			return
		end
		remote:FireClient(player, "Open")
	end)

	-- the drop: a box appears high above the platform and falls through the hole in the roof
	local function dropBox(ids: { string })
		local top = platform.Position + Vector3.new(0, cfg.DropHeight, 0)
		local box = ShopServer.makeBox(CFrame.new(top) * CFrame.Angles(0, math.rad(math.random(0, 359)), 0), ids)
		items.spawn(box) -- an item: carried like any other, a new round clears it
		notice:FireAllClients(ShopServer.arrivedText())
	end

	RemoteGuard.connect(remote, function(player: Player, action: any, rawCart: any)
		if action ~= "Order" then
			return
		end
		local cart = Shop.sanitizeCart(rawCart, cfg)
		if cart == nil or not inRange(player) then
			return
		end
		local decision = Shop.canOrder(cart, economy.money(), isBlackout(), deliverAt ~= nil, cfg)
		if decision ~= "Ok" or not economy.spend(Shop.cartTotal(cart, cfg)) then
			remote:FireClient(player, "Result", false, Shop.orderText(decision))
			return
		end
		local ids = {}
		for _, entry in Shop.expandCart(cart, cfg) do
			table.insert(ids, entry.Id)
		end
		pendingIds = table.clone(ids)
		deliverAt = workspace:GetServerTimeNow() + cfg.DeliverySeconds
		facility:SetAttribute("DeliveryAt", deliverAt)
		remote:FireClient(player, "Result", true, "Order placed")
		SoundServer.play(terminal, "WarehouseOrder")
		notice:FireAllClients(string.format("%s ordered %d item(s): delivery in %d s", player.DisplayName, #ids, cfg.DeliverySeconds))
		if onOrder then
			onOrder(player, ids)
		end
		local myToken = token
		task.delay(cfg.DeliverySeconds, function()
			if token ~= myToken then
				return -- a new round started meanwhile
			end
			deliverAt = nil
			pendingIds = {}
			facility:SetAttribute("DeliveryAt", nil)
			dropBox(ids)
		end)
	end)

	-- a short click on a box (CarryEvent "Open") opens it where it is: it disappears and the goods
	-- jump out around it. Someone carrying it can open it too; nobody can open a box someone else holds.
	RemoteGuard.connect(carryRemote, function(player: Player, action: any, target: any)
		if action ~= "Open" or typeof(target) ~= "Instance" then
			return
		end
		local box = ItemServer.findItemRoot(target)
		if box == nil or box:GetAttribute("ItemKind") ~= "DeliveryBox" or not box:IsDescendantOf(items.folder) then
			return
		end
		local holder = items.holderOf(box)
		if holder and holder ~= player then
			return
		end
		local distance = Reach.getDistance(player.Character, box.Position)
		if distance == nil or distance > OPEN_RANGE then
			return
		end
		local where = box.Position
		local ids = ShopServer.boxContents(box)
		items.destroyItem(box) -- also drops it from its holder's hands
		local offsets = Shop.dropOffsets(#ids, Vector3.new(8, 0, 8))
		for i, id in ids do
			local entry = Shop.findItem(id, cfg)
			if entry then
				local item = items.spawn(ItemServer.makeShopItem(entry, CFrame.new(where + offsets[i])))
				local root = ItemServer.findItemRoot(item)
				if root then
					root.AssemblyLinearVelocity = Vector3.new(offsets[i].X, POP_SPEED, offsets[i].Z)
				end
			end
		end
	end)

	-- a new round: a delivery on its way is cancelled (unopened boxes are items: the reset clears them)
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			token += 1
			deliverAt = nil
			pendingIds = {}
			facility:SetAttribute("DeliveryAt", nil)
		end
	end)

	-- the screen: offline / countdown (an open shop window closes itself on a blackout, client side;
	-- the server checks power, distance and money again on every order anyway)
	task.spawn(function()
		while true do
			drawScreen()
			task.wait(0.5)
		end
	end)

	return {
		dropNow = dropBox,
		pending = function(): { string }
			return table.clone(pendingIds)
		end,
	}
end

-- Everyone's notice when a box lands (it drops through the cargo hatch into the Cargo Bay).
function ShopServer.arrivedText(): string
	return "Delivery arrived in the Cargo Bay"
end

return ShopServer
