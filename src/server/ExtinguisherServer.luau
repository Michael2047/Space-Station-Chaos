--!strict
-- Fire extinguishers on the server. While a player has one selected in the inventory and keeps
-- the right mouse button down (Remotes.CarryEvent "Spray", true/false, look direction; "Aim",
-- look direction while it lasts), it sprays powder: the server drains its charge (no refill),
-- switches on the spray of the copy in the player's hand for everyone and works out where the
-- spray reaches (the `sprayed` signal: FireServer puts fires out with it). An extinguisher only carried with
-- the mouse does not spray. A free extinguisher brought close to a free wall mount (carried, or
-- dropped there from the inventory) hangs itself up.
-- Rules and numbers: Shared.Extinguisher and Config.Extinguisher.
--
-- Map parts it uses: every part named ExtinguisherMount under Ship.Rooms (invisible; the
-- Storage Warehouse and the corridor by the server room). Their SpawnItem attribute also hangs a
-- full extinguisher on each at the start of every round (ItemServer).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SoundServer = require(script.Parent.SoundServer)
local Extinguisher = require(ReplicatedStorage.Shared.Extinguisher)
local ItemServer = require(script.Parent.ItemServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local TICK = 0.1

export type Api = { sprayed: RBXScriptSignal } -- (player, from: Vector3, to: Vector3) every tick of spraying
export type InventoryApi = { selected: (Player) -> BasePart?, visualOf: (Player) -> Model? }

local ExtinguisherServer = {}

-- Every wall mount: parts named ExtinguisherMount anywhere under the folder.
function ExtinguisherServer.findMounts(folder: Instance?): { BasePart }
	local mounts: { BasePart } = {}
	if folder == nil then
		return mounts
	end
	for _, d in folder:GetDescendants() do
		if d.Name == "ExtinguisherMount" and d:IsA("BasePart") then
			table.insert(mounts, d)
		end
	end
	return mounts
end

export type Hanging = { Position: Vector3, OnMount: boolean }

-- A mount is taken while an extinguisher hangs on it (OnMount, within MountRange of it).
function ExtinguisherServer.isMountFree(mount: Vector3, extinguishers: { Hanging }, cfg: any): boolean
	for _, ext in extinguishers do
		if ext.OnMount and (ext.Position - mount).Magnitude <= cfg.MountRange then
			return false
		end
	end
	return true
end

-- One taken off a mount must first be carried away from every mount (or it would hang itself
-- straight back up in the hands of the player who took it).
function ExtinguisherServer.awayFromAll(position: Vector3, mounts: { Vector3 }, cfg: any): boolean
	for _, mount in mounts do
		if (position - mount).Magnitude <= cfg.MountRange + 1 then
			return false
		end
	end
	return true
end

function ExtinguisherServer.isExtinguisher(item: Instance?): boolean
	return item ~= nil and item:GetAttribute("ItemKind") == "FireExtinguisher"
end

-- Switches the spray of the copy in a player's hand (everyone sees it); Spraying tells the holder's
-- own client to spray from its first-person copy instead (InventoryController.syncSpray).
function ExtinguisherServer.setSpray(visual: Instance, on: boolean)
	local spray = visual:FindFirstChild("Spray", true)
	if spray and spray:IsA("ParticleEmitter") then
		spray.Enabled = on
	end
	visual:SetAttribute("Spraying", if on then true else nil)
end
local setSpray = ExtinguisherServer.setSpray

function ExtinguisherServer.start(items: ItemServer.Api, inventory: InventoryApi): Api
	local cfg = Config.Extinguisher
	local remote = ReplicatedStorage.Remotes.CarryEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local sprayedEvent = Instance.new("BindableEvent")

	local base = workspace:WaitForChild("Ship", 10)
	local mounts = ExtinguisherServer.findMounts(base and base:FindFirstChild("Rooms"))
	if #mounts == 0 then
		warn("[Extinguisher] no ExtinguisherMount in the map, extinguishers can't be hung up")
	end
	local mountPositions: { Vector3 } = {}
	for _, mount in mounts do
		table.insert(mountPositions, mount.Position)
	end

	local wantsSpray: { [Player]: boolean } = {}
	local aims: { [Player]: any } = {} -- the client's look (checked by Extinguisher.aimDirection)
	RemoteGuard.connect(remote, function(player: Player, action: any, on: any, aim: any)
		if action == "Spray" then
			wantsSpray[player] = on == true
			aims[player] = aim
		elseif action == "Aim" then
			aims[player] = on
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		wantsSpray[player] = nil
		aims[player] = nil
	end)

	local spraying: { [Model]: boolean } = {} -- hand copies spraying now

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(TICK)
			local now = os.clock()
			local dt = now - last
			last = now

			-- spraying: an extinguisher with powder left selected, the right button held
			local active: { [Model]: Player } = {}
			for player, wants in wantsSpray do
				local item = inventory.selected(player)
				local visual = inventory.visualOf(player)
				if wants and item and visual and visual.Parent and ExtinguisherServer.isExtinguisher(item) then
					local charge = item:GetAttribute("Charge")
					if Extinguisher.canSpray(charge) then
						local left = Extinguisher.drain(charge, dt, cfg)
						item:SetAttribute("Charge", left)
						active[visual] = player
						if not Extinguisher.canSpray(left) then
							notice:FireClient(player, "The fire extinguisher is empty")
						end
					end
				end
			end
			for visual in spraying do
				if not active[visual] then
					SoundServer.stopLoop(visual.PrimaryPart, "Extinguisher")
					if visual.Parent then
						setSpray(visual, false)
					end
				end
			end
			table.clear(spraying)
			for visual, player in active do
				setSpray(visual, true)
				spraying[visual] = true
				SoundServer.loop(visual.PrimaryPart, "Extinguisher") -- keeps the one already playing
				-- where the powder reaches: from the nozzle, where the player looks
				local nozzle = visual:FindFirstChild("Nozzle", true)
				local root = visual.PrimaryPart
				local from = if nozzle and nozzle:IsA("Attachment")
					then nozzle.WorldPosition
					elseif root then root.Position
					else visual:GetPivot().Position
				local character = player.Character
				local body = character and character:FindFirstChild("HumanoidRootPart")
				local facing = if body and body:IsA("BasePart") then body.CFrame.LookVector else Vector3.new(0, 0, -1)
				local look = Extinguisher.aimDirection(aims[player], facing)
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { character :: Instance }
				local hit = workspace:Raycast(from, look * cfg.SprayRange, params)
				sprayedEvent:Fire(player, from, Extinguisher.sprayEnd(from, look, hit and hit.Position, cfg))
			end

			-- the wall mounts: a free extinguisher brought close to a free one hangs itself up. One
			-- just taken off a mount must first be carried away (AwayFromMount, awayFromAll).
			if #mounts > 0 then
				local extinguishers: { BasePart } = {}
				local hanging: { Hanging } = {}
				for _, item in items.list() do
					if ExtinguisherServer.isExtinguisher(item) then
						table.insert(extinguishers, item)
						local onMount = item:GetAttribute("OnMount") == true
						table.insert(hanging, { Position = item.Position, OnMount = onMount })
						if not onMount and ExtinguisherServer.awayFromAll(item.Position, mountPositions, cfg) then
							item:SetAttribute("AwayFromMount", true)
						end
					end
				end
				for _, mount in mounts do
					if ExtinguisherServer.isMountFree(mount.Position, hanging, cfg) then
						for _, item in extinguishers do
							local holder = items.holderOf(item)
							local mayMount = holder == nil or item:GetAttribute("AwayFromMount") == true
							if item:GetAttribute("OnMount") ~= true and mayMount and item:GetAttribute("InContainer") ~= true
								and Extinguisher.shouldMount(item.Position, mount.Position, true, cfg) then
								if holder then
									items.release(holder)
								end
								item.Anchored = true
								item.CFrame = mount.CFrame
								item:SetAttribute("OnMount", true)
								item:SetAttribute("AwayFromMount", nil)
								table.insert(hanging, { Position = mount.Position, OnMount = true })
								break
							end
						end
					end
				end
			end
		end
	end)

	return { sprayed = sprayedEvent.Event }
end

return ExtinguisherServer
