--!strict
-- Personal lockers in the living quarters, on the server. Every player who joins gets the lowest
-- free locker (their name shows on its door); only they can use it. An item they carry or drop
-- within Config.Lockers.StoreRange of their locker goes in (Config.Lockers.Slots slots, no
-- containers). E on the locker opens a window (LockerEvent "Open", labels); clicking a full slot
-- asks ("Take", slot) and the item goes into their inventory (food, medicine, tools, while there is
-- room) or else straight into their hands. The server checks every step.
-- A player who leaves: their items fall out in front of the locker and it is free again.
-- A new round (day 1) starts with every locker empty. Rules: Shared.Lockers.
--
-- Map parts it uses (built in Studio): CrewQuarters.Props.Locker1..LockerN (front = -Z face)
-- Remote LockerEvent: client -> server ("Take", slot), ("Closed") the window was closed;
-- server -> client ("Open", labels), ("Close"). Opening and closing play the locker sound there.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local ItemServer = require(script.Parent.ItemServer)
local Lockers = require(ReplicatedStorage.Shared.Lockers)
local Palette = require(ReplicatedStorage.Shared.Palette)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local CHECK_SECONDS = 0.2
local SIGN_CENTER_Y = 0.3125 -- of the locker's height from its top: 1.5 studs above the middle of an 8-stud locker

export type DayApi = { dayStarted: RBXScriptSignal }

local LockerServer = {}

-- Locker1..LockerN parts in the folder, by number.
function LockerServer.findLockers(props: Instance?): { BasePart }
	local lockers = {}
	if props == nil then
		return lockers
	end
	for _, child in props:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^Locker%d+$") then
			table.insert(lockers, child)
		end
	end
	table.sort(lockers, function(a, b)
		return (tonumber(a.Name:sub(7)) or 0) < (tonumber(b.Name:sub(7)) or 0)
	end)
	return lockers
end

-- The name plate on the locker's door (its Front face, toward the room).
function LockerServer.makeSign(locker: BasePart): TextLabel
	local gui = locker:FindFirstChild("OwnerSign")
	if gui == nil or not gui:IsA("SurfaceGui") then
		local surface = Instance.new("SurfaceGui")
		surface.Name = "OwnerSign"
		surface.Face = Enum.NormalId.Front
		surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		surface.PixelsPerStud = 50
		surface.Parent = locker
		gui = surface
	end
	local label = (gui :: SurfaceGui):FindFirstChildOfClass("TextLabel")
	if label == nil then
		local l = Instance.new("TextLabel")
		l.Parent = gui
		label = l
	end
	-- Styled every time, so a sign made before (black plate over the vents) gets the new look.
	-- On the 8-stud Locker model the top vents end 2.4 studs above its center and the handle starts
	-- 0.6 above it: the name sits in that clear band, centered 1.5 studs above the middle.
	local l = label :: TextLabel
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.fromScale(0.5, SIGN_CENTER_Y)
	l.Size = UDim2.fromScale(0.75, 0.08) -- a margin on both sides, so a long name stays on the door
	l.BackgroundTransparency = 1 -- just the name on the blue door
	l.TextColor3 = Palette.PaperCream
	l.TextStrokeColor3 = Palette.Outline -- readable on the door without a plate
	l.TextStrokeTransparency = 0
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	return l
end

-- The owner's name on the locker's door; a free locker shows nothing.
function LockerServer.drawSign(label: TextLabel, ownerName: string?)
	label.Text = Lockers.signText(ownerName)
	label.Visible = label.Text ~= ""
end

-- Studs from a point to the outside of a part's box (0 inside or touching).
function LockerServer.distanceToBox(part: BasePart, point: Vector3): number
	local p = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	local outside = Vector3.new(
		math.max(0, math.abs(p.X) - half.X),
		math.max(0, math.abs(p.Y) - half.Y),
		math.max(0, math.abs(p.Z) - half.Z)
	)
	return outside.Magnitude
end

-- Where item number `index` falls out: in front of the door (-Z), near the floor, spread sideways.
function LockerServer.dropCFrame(locker: BasePart, index: number): CFrame
	local column = (index - 1) % 4
	local row = (index - 1) // 4
	local x = (column - 1.5) * 0.7
	local z = -(locker.Size.Z / 2 + 1.5 + row * 0.8)
	local y = -locker.Size.Y / 2 + 1
	return locker.CFrame * CFrame.new(x, y, z)
end

-- Where an item taken out appears: inside the player, at chest height (held items do not collide
-- with players). Not in front of them: they face the locker, and that spot is inside it.
function LockerServer.handsCFrame(rootCFrame: CFrame): CFrame
	return CFrame.new(rootCFrame.Position + Vector3.new(0, 1.5, 0))
end

-- What the window shows: one label per slot, "" for an empty one (remotes drop nil holes).
function LockerServer.slotLabels(slots: { [number]: any }, count: number, labelOf: (any) -> string): { string }
	local labels = {}
	for slot = 1, count do
		local item = slots[slot]
		labels[slot] = if item ~= nil then labelOf(item) else ""
	end
	return labels
end

local function playerByUserId(userId: number?): Player?
	return if userId then Players:GetPlayerByUserId(userId) else nil
end

export type InventoryApi = { add: (Player, BasePart) -> boolean }

function LockerServer.start(day: DayApi, items: ItemServer.Api, inventory: InventoryApi)
	local cfg = Config.Lockers
	local remote = ReplicatedStorage.Remotes.LockerEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	local base = workspace:WaitForChild("Ship", 10)
	local quarters = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("CrewQuarters")
	local parts = LockerServer.findLockers(quarters and quarters:FindFirstChild("Props"))
	if #parts == 0 then
		warn("[Lockers] no Locker1..N in CrewQuarters.Props, players have no lockers")
		return
	end
	local count = math.min(#parts, cfg.Count)
	local state = Lockers.newState(count, cfg.Slots) :: Lockers.State<BasePart>
	local signs: { TextLabel } = {}

	local function drawSign(index: number)
		local owner = playerByUserId(Lockers.ownerOf(state, index))
		LockerServer.drawSign(signs[index], owner and owner.DisplayName)
	end

	local function labelOf(item: BasePart): string
		return Carry.itemLabel(item, Config)
	end

	local function sendOpen(player: Player, index: number)
		remote:FireClient(player, "Open", LockerServer.slotLabels(Lockers.slotsOf(state, index), cfg.Slots, labelOf))
	end

	-- the player's own locker, if they stand close enough to it
	local function ownLockerInReach(player: Player): number?
		local index = Lockers.lockerOf(state, player.UserId)
		if index == nil then
			return nil
		end
		local distance = Reach.getDistance(player.Character, parts[index].Position)
		if distance == nil or distance > cfg.UseRange then
			return nil
		end
		return index
	end

	local openLocker: { [Player]: number } = {} -- the locker each player has open (for the close sound)

	for index = 1, count do
		local locker = parts[index]
		signs[index] = LockerServer.makeSign(locker)
		drawSign(index)
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "Locker"
		prompt.ActionText = "Open"
		prompt.MaxActivationDistance = cfg.UseRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = locker
		prompt.Triggered:Connect(function(player: Player)
			local owner = Lockers.ownerOf(state, index)
			if owner ~= player.UserId then
				local ownerPlayer = playerByUserId(owner)
				notice:FireClient(
					player,
					if ownerPlayer then "This is " .. ownerPlayer.DisplayName .. "'s locker" else "This locker is free"
				)
				return
			end
			if ownLockerInReach(player) == index then
				sendOpen(player, index)
				if openLocker[player] == nil then
					SoundServer.play(locker, "Locker")
				end
				openLocker[player] = index
			end
		end)
	end

	local function join(player: Player)
		local index = Lockers.assign(state, player.UserId)
		if index then
			drawSign(index)
		else
			notice:FireClient(player, "All lockers are taken")
		end
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end

	-- leaving: the items fall out in front of the locker, the locker is free for the next player
	Players.PlayerRemoving:Connect(function(player: Player)
		openLocker[player] = nil
		local index, stored = Lockers.unassign(state, player.UserId)
		if index == nil then
			return
		end
		for i, item in stored do
			local model = item.Parent
			local instance: Instance = if model and model:IsA("Model") and model.PrimaryPart == item then model else item
			local cframe = LockerServer.dropCFrame(parts[index], i)
			if instance:IsA("Model") then
				instance:PivotTo(cframe)
			else
				(instance :: BasePart).CFrame = cframe
			end
			instance.Parent = items.folder
		end
		drawSign(index)
		-- give the free locker to someone who had none
		for _, other in Players:GetPlayers() do
			if other ~= player and Lockers.lockerOf(state, other.UserId) == nil then
				join(other)
				break
			end
		end
	end)

	-- a new round starts with empty lockers
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			for _, item in Lockers.clearAll(state) do
				local model = item.Parent
				if model and model:IsA("Model") and model.PrimaryPart == item then
					model:Destroy()
				else
					item:Destroy()
				end
			end
		end
	end)

	-- take an item out: own locker, in reach, a full slot, empty hands -> into the hands
	RemoteGuard.connect(remote, function(player: Player, action: any, slot: any)
		if action == "Closed" then
			-- the window closed (the player, walking away, or an item taken into the hands): the close sound once
			local index = openLocker[player]
			openLocker[player] = nil
			if index then
				SoundServer.play(parts[index], "Locker")
			end
			return
		elseif action ~= "Take" then
			return
		end
		local index = ownLockerInReach(player)
		if index == nil then
			remote:FireClient(player, "Close")
			return
		end
		local item = Lockers.take(state, index, slot)
		if item == nil then
			return
		end
		-- food, medicine, tools: into the inventory when there is room; the rest into the hands
		if inventory.add(player, item) then
			sendOpen(player, index)
			return
		end
		if items.heldBy(player) ~= nil then
			Lockers.store(state, index, item) -- nowhere to put it: it stays in the locker
			notice:FireClient(player, "Your hands are full")
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local at = if root and root:IsA("BasePart")
			then LockerServer.handsCFrame(root.CFrame)
			else LockerServer.dropCFrame(parts[index], 1)
		item:SetAttribute("TakenOut", true) -- not stored again until carried away from the lockers
		if items.give(player, item, at) then
			remote:FireClient(player, "Close")
		else
			Lockers.store(state, index, item) -- could not hold it: it stays in the locker
			sendOpen(player, index)
		end
	end)

	-- items brought to their owner's locker go in
	local warned: { [BasePart]: boolean } = {}
	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			for _, item in items.list() do
				if item.Parent == nil or item:GetAttribute("InContainer") == true then
					continue
				end
				local near: number? = nil
				for index = 1, count do
					if LockerServer.distanceToBox(parts[index], item.Position) <= cfg.StoreRange then
						near = index
						break
					end
				end
				if near == nil then
					warned[item] = nil
					item:SetAttribute("TakenOut", nil) -- carried away once: it may go back in later
					continue
				end
				local holder = items.holderOf(item)
				local owner = Lockers.ownerOf(state, near)
				local lastHolder = item:GetAttribute("LastHolder")
				if
					not Lockers.shouldStore(
						owner,
						holder and holder.UserId,
						if type(lastHolder) == "number" then lastHolder else nil,
						item:GetAttribute("ItemKind"),
						Config.Items.Kinds,
						item:GetAttribute("TakenOut") == true
					)
				then
					continue
				end
				local ownerPlayer = playerByUserId(owner)
				if Lockers.isFull(state, near) then
					if not warned[item] and ownerPlayer then
						warned[item] = true
						notice:FireClient(ownerPlayer, "Your locker is full")
					end
					continue
				end
				if items.stash(item) then
					Lockers.store(state, near, item)
					warned[item] = nil
					SoundServer.play(parts[near], "StoreItem")
					if ownerPlayer then
						notice:FireClient(ownerPlayer, labelOf(item) .. " stored in your locker")
					end
				end
			end
		end
	end)
end

return LockerServer
