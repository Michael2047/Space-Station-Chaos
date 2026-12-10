--!strict
-- Garbage processing on the server: the conveyor belt, the packaging machine and the sale pad.
-- The lever (E) switches the conveyor on and off. A running belt is a real conveyor: its surfaces
-- get a speed toward the hatch (+X), so physics carries whatever lies on them, items and players,
-- through the packaging machine's tunnel and out of the hatch, where they drop to the ground.
-- The tunnel is box-shaped: too low for a standing player, a player lying down (after a slip)
-- fits and is hurt once (Config.Waste.MachineDamage) on entering the seal zone. Containers in the
-- seal zone are sealed: the items inside are packed away and the box becomes its sealed kind,
-- worth something only if it was sorted right (Shared.Waste.boxValue). Everything else passes
-- through unchanged. A sealed box lying on the sale pad is sold: the team gets its worth and the
-- optional daily task "Sell sealed waste" is done. Numbers: Config.Waste.
--
-- Map parts (Rooms.Recycling.Props, built in Studio):
--   ConveyorBelt_W_Top, ConveyorBelt_M_Top (in the tunnel), ConveyorBelt_E_Top, HatchChute
--                                             the moving surfaces (any that exist)
--   SealZone                                  invisible box inside the machine's tunnel
--   ConveyorLever, ConveyorLever_Base         E switches the belt
--   SalePad                                   sealed boxes lying on it are sold

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local ItemServer = require(script.Parent.ItemServer)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local Waste = require(ReplicatedStorage.Shared.Waste)

local SELL_CHECK_SECONDS = 0.25
local LEVER_ANGLE = math.rad(-40)
local BELT_DIRECTION = Vector3.new(1, 0, 0) -- toward the hatch in the east wall
local MOVING_SURFACES = { "ConveyorBelt_W_Top", "ConveyorBelt_M_Top", "ConveyorBelt_E_Top", "HatchChute" }

export type Parts = {
	Belts: { BasePart },
	SealZone: BasePart,
	Lever: BasePart,
	LeverBase: BasePart?,
	Pad: BasePart,
}
export type DayApi = { completeTask: (string, Player?) -> () }
export type EconomyApi = { earn: (number) -> boolean }

local WasteServer = {}

local function childPart(parent: Instance, name: string): BasePart?
	local child = parent:FindFirstChild(name)
	return if child and child:IsA("BasePart") then child else nil
end

-- The conveyor's parts; nil when no belt surface, the seal zone, the lever or the pad is missing.
function WasteServer.findParts(props: Instance?): Parts?
	if props == nil then
		return nil
	end
	local belts = {}
	for _, name in MOVING_SURFACES do
		local belt = childPart(props, name)
		if belt then
			table.insert(belts, belt)
		end
	end
	local zone = childPart(props, "SealZone")
	local lever = childPart(props, "ConveyorLever")
	local pad = childPart(props, "SalePad")
	if #belts == 0 or zone == nil or lever == nil or pad == nil then
		return nil
	end
	return {
		Belts = belts,
		SealZone = zone,
		Lever = lever,
		LeverBase = childPart(props, "ConveyorLever_Base"),
		Pad = pad,
	}
end

-- Switches the belt surfaces: on, they carry what lies on them toward the hatch; off, nothing moves.
function WasteServer.setBelts(belts: { BasePart }, running: boolean, speed: number)
	local velocity = Waste.beltVelocity(running, BELT_DIRECTION, speed)
	for _, belt in belts do
		belt.AssemblyLinearVelocity = velocity
	end
end

-- What the machine reads from the items inside a box: kind, radiation and contamination of each.
function WasteServer.contentsInfo(items: { BasePart }): { Waste.Content }
	local info = {}
	for _, item in items do
		local kind = item:GetAttribute("ItemKind")
		local radiation = item:GetAttribute("Radiation")
		table.insert(info, {
			Kind = if type(kind) == "string" then kind else nil,
			Radiation = if type(radiation) == "number" then radiation else nil,
			Contaminated = if item:GetAttribute("Contaminated") == true then true else nil,
		})
	end
	return info
end

-- onSealed: called after the machine sealed a box; onSold: after a sealed box was sold on the pad
-- (with its seller, if known). The training shift waits for both.
function WasteServer.start(
	items: ItemServer.Api,
	economy: EconomyApi,
	day: DayApi,
	onSealed: (() -> ())?,
	onSold: ((Player?) -> ())?
)
	local cfg = Config.Waste
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	local base = workspace:WaitForChild("Ship", 10)
	local room = base and base:FindFirstChild("Rooms") and base.Rooms:FindFirstChild("Recycling")
	local parts = WasteServer.findParts(room and room:FindFirstChild("Props"))
	if parts == nil then
		warn("[Waste] conveyor parts missing in Recycling.Props, garbage processing is off")
		return
	end
	local zone = parts.SealZone
	zone.Transparency = 1
	zone.CanCollide = false
	zone.CanQuery = false
	zone.CanTouch = false

	-- the lever: an on/off switch, down while the belt runs
	local lever = parts.Lever
	local leverUp = lever.CFrame
	local pivotY = if parts.LeverBase then parts.LeverBase.Position.Y + parts.LeverBase.Size.Y / 2 else lever.Position.Y - lever.Size.Y / 2
	local pivot = CFrame.new(lever.Position.X, pivotY, lever.Position.Z)
	local leverDown = pivot * CFrame.Angles(0, 0, LEVER_ANGLE) * pivot:Inverse() * leverUp

	local running = false
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Conveyor"
	prompt.ActionText = Waste.leverText(running)
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = lever

	-- the belt's noise comes from its middle section
	local beltNoise = parts.Belts[math.ceil(#parts.Belts / 2)]
	local function switch(on: boolean)
		running = on
		WasteServer.setBelts(parts.Belts, on, cfg.BeltSpeed)
		if on then
			SoundServer.loop(beltNoise, "ConveyorRun")
		else
			SoundServer.stopLoop(beltNoise, "ConveyorRun")
		end
		lever.CFrame = if on then leverDown else leverUp
		prompt.ActionText = Waste.leverText(on)
	end
	switch(false)

	prompt.Triggered:Connect(function(player: Player)
		local distance = Reach.getDistance(player.Character, lever.Position)
		if distance ~= nil and distance <= cfg.UseRange then
			switch(not running)
			SoundServer.play(lever, "ConveyorSwitch")
		end
	end)

	-- a container entering the machine: packed and replaced by its sealed kind (same place, same speed)
	local function seal(root: BasePart, sealedKind: string)
		local worth = Waste.boxValue(root:GetAttribute("ItemKind"), WasteServer.contentsInfo(items.contentsOf(root)), cfg, Config.Items)
		local cframe = root.CFrame
		local velocity = root.AssemblyLinearVelocity
		items.destroyItem(root) -- with everything inside it
		local sealed = ItemServer.makeSealedBox(sealedKind, cframe, worth)
		items.spawn(sealed)
		local newRoot = sealed.PrimaryPart :: BasePart
		newRoot.AssemblyLinearVelocity = velocity
		if onSealed then
			onSealed()
		end
	end

	-- the machine: seal containers, hurt players riding in (once per entry)
	local inside: { [Player]: boolean } = {}
	RunService.Heartbeat:Connect(function()
		for _, root in items.list() do
			if
				root.Parent ~= nil
				and items.holderOf(root) == nil
				and root:GetAttribute("InContainer") ~= true
				and Waste.isInside(zone.CFrame, zone.Size, root.Position)
			then
				local sealedKind = Waste.sealedKind(root:GetAttribute("ItemKind"), cfg)
				if sealedKind then
					seal(root, sealedKind)
				end
			end
		end
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local rootPart = character and character:FindFirstChild("HumanoidRootPart")
			local now = rootPart ~= nil and rootPart:IsA("BasePart") and Waste.isInside(zone.CFrame, zone.Size, rootPart.Position)
			if humanoid and humanoid.Health > 0 and Waste.shouldHurt(inside[player] == true, now) then
				humanoid:TakeDamage(cfg.MachineDamage)
				notice:FireClient(player, "The packaging machine squeezed you!")
			end
			inside[player] = if now then true else nil
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		inside[player] = nil
	end)

	-- sealed boxes lying on the sale pad are sold
	task.spawn(function()
		while true do
			task.wait(SELL_CHECK_SECONDS)
			for _, root in items.list() do
				local kind = root:GetAttribute("ItemKind")
				if
					root.Parent ~= nil
					and Waste.isSealed(kind, cfg)
					and items.holderOf(root) == nil
					and Waste.isAbove(parts.Pad.CFrame, parts.Pad.Size, root.Position, cfg.PadHeight)
				then
					local worth = root:GetAttribute("Worth")
					worth = if type(worth) == "number" and worth > 0 then math.floor(worth) else 0
					local label = Config.Items.Kinds[kind].Label
					local lastHolder = root:GetAttribute("LastHolder")
					local seller = if type(lastHolder) == "number" then Players:GetPlayerByUserId(lastHolder) else nil
					items.destroyItem(root)
					if worth > 0 and economy.earn(worth) then
						day.completeTask(cfg.TaskId, seller)
					end
					notice:FireAllClients(Waste.sellText(label, worth))
				if onSold then
					onSold(seller)
				end
				end
			end
		end
	end)
end

return WasteServer
