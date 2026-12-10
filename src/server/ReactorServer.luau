--!strict
-- Reactor on the server: runs the simulation, writes the readings to ReplicatedStorage.FacilityState
-- (the Control Room dashboard reads them), handles the fuel slots and ends the round on a meltdown.
-- Fuel rods are physical items (ItemServer): a fresh rod brought close to an empty slot goes in by
-- itself; a spent rod is ejected onto the floor with E. The rack on the north wall gets its fresh
-- rods at the start of a round (more come from the shop); any rod (fresh or spent) carried or
-- dropped close to an empty rack section snaps into it, and is taken out again with the mouse.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.EngineCore.FuelSlot1..3      slots in the fuel panel's oval top (attribute SlotIndex;
--     invisible, Front looks down into the panel, Up points to the players: the rods stand upright)
--   Workspace.Ship.EngineCore.ReactorTerminal   reactor panel on the ledge: its small child part "Screen" shows
--     fuel + radiation; E opens the "Reactor terminal" window (InfoWindowController) with every slot
-- Remote ReactorTerminalEvent (LiveWindow): server -> client ("Open", rows), ("Update", rows), ("Close");
--   client -> server ("Close")
--   Workspace.Ship.Rooms.EngineRoom.Props.FuelRodRack   the rack hanging on the north wall (a stand-in until the Blender model)
--   Workspace.Ship.Rooms.EngineRoom.Props.FuelRod1..6   its sections: where rods stand on the rack (they wear the
--     capsule look in Studio; hidden in a running game, where the real rod items stand)
-- FacilityState attributes it writes besides the readings: PowerSetting (0..1, the control panel's
-- slider, PowerPanelServer calls setPower) and ValveCooling (seconds the basement valve stays open,
-- BasementServer calls openValve after a won valve mini game).
-- Upgrade_Cooling / Upgrade_Pressure / Upgrade_BackupGenerator (UpgradeServer) are the bought upgrades.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Carry = require(ReplicatedStorage.Shared.Carry)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Config = require(ReplicatedStorage.Shared.Config)
local ItemServer = require(script.Parent.ItemServer)
local MvpServer = require(script.Parent.MvpServer)
local Power = require(ReplicatedStorage.Shared.Power)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Reactor = require(ReplicatedStorage.Shared.Reactor)
local Telemetry = require(ReplicatedStorage.Shared.Telemetry)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)

local DashboardServer = require(script.Parent.DashboardServer)
local LiveWindow = require(script.Parent.LiveWindow)
local SoundServer = require(script.Parent.SoundServer)
local StatusScreen = require(script.Parent.StatusScreen)

local EJECT_SPEED = 8 -- studs/s: a spent rod rolls out of the panel
local UPRIGHT_SLOT = 0.7 -- a slot whose outward side points this much up holds its rod standing
local DEFAULT_ROD_LENGTH = 3.6 -- studs, when the caller does not know the capsule's length

export type DayApi = {
	endRound: (("Meltdown" | "AllDead" | "OutOfFuel")?) -> (), -- yields until the new round has started
	dayStarted: RBXScriptSignal, -- fires (day) every morning, also after a new round
	getDay: () -> number, -- rods heat more every day
	isRoundOver: () -> boolean, -- the shift summary is on: the reactor waits
}

local ReactorServer = {}

-- A copy of the slots' fuel (Reactor.Slot: Fuel nil = empty, 0 = spent, >0 = burning) for the
-- out-of-fuel check (FlightServer): nobody outside changes the reactor through it.
function ReactorServer.fuelSlots(slots: { Reactor.Slot }?): { Reactor.Slot }
	local copy = {}
	for i, slot in slots or {} do
		copy[i] = { Fuel = slot.Fuel, Burn = slot.Burn, FuelType = slot.FuelType }
	end
	return copy
end

function ReactorServer.getSlots(core: Instance?): { BasePart }
	local slots = {}
	if core == nil then
		return slots
	end
	for _, child in core:GetChildren() do
		if child:IsA("BasePart") and type(child:GetAttribute("SlotIndex")) == "number" then
			table.insert(slots, child)
		end
	end
	table.sort(slots, function(a, b)
		return (a:GetAttribute("SlotIndex") :: number) < (b:GetAttribute("SlotIndex") :: number)
	end)
	return slots
end

function ReactorServer.getRackRods(props: Instance?): { BasePart }
	local rods = {}
	if props == nil then
		return rods
	end
	for _, child in props:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^FuelRod%d+$") then
			table.insert(rods, child)
		end
	end
	table.sort(rods, function(a, b)
		return (tonumber(a.Name:sub(8)) or 0) < (tonumber(b.Name:sub(8)) or 0)
	end)
	return rods
end

-- Where an ejected spent rod appears: just out of the slot on its Back side (the slot's Front
-- points into the panel, players stand on the other side), lying sideways.
-- An upright slot (in the panel's oval top: its Front looks down, its Up points to the front where
-- the players stand) puts the removed rod above the standing rod's top, a little to the front.
function ReactorServer.ejectCFrame(slot: BasePart, rodLength: number?): CFrame
	local out = -slot.CFrame.LookVector
	if out.Y > UPRIGHT_SLOT then
		local front = slot.CFrame.UpVector
		local length = rodLength or DEFAULT_ROD_LENGTH
		local position = slot.Position + out * (slot.Size.Z / 2 + length * 0.75 + 0.8) + front * 0.6
		return CFrame.lookAt(position, position + front) * CFrame.Angles(0, math.rad(90), 0)
	end
	local position = slot.Position + out * (slot.Size.Z / 2 + 1.5)
	return CFrame.lookAt(position, position + out) * CFrame.Angles(0, math.rad(90), 0)
end

-- How high above the slot's centre its status label floats: over the standing rod's top for an
-- upright slot, a little above a sideways slot.
function ReactorServer.labelHeight(slot: BasePart, rodLength: number): number
	if -slot.CFrame.LookVector.Y > UPRIGHT_SLOT then
		return slot.Size.Z / 2 + rodLength * 0.75 + 1.2
	end
	return slot.Size.Y / 2 + 2.6
end

-- The label's StudsOffsetWorldSpace: labelHeight straight up in the world, written in the slot's own
-- axes (that is how BillboardGui reads it; an upright slot's Up points to the players).
function ReactorServer.labelOffset(slot: BasePart, rodLength: number): Vector3
	return slot.CFrame:VectorToObjectSpace(Vector3.yAxis * ReactorServer.labelHeight(slot, rodLength))
end

-- Which way a removed rod flies: straight out of a sideways slot; up and to the front (off the
-- panel) out of an upright one.
function ReactorServer.ejectDirection(slot: BasePart): Vector3
	local out = -slot.CFrame.LookVector
	if out.Y > UPRIGHT_SLOT then
		return (slot.CFrame.UpVector + out * 0.5).Unit
	end
	return out
end

-- The prompt for a slot: fresh rods go into an empty slot by themselves; any rod in a slot
-- (working or spent) can be taken out with E.
function ReactorServer.slotLook(status: string): { ActionText: string, PromptEnabled: boolean }
	if status == "Active" then
		return { ActionText = "Remove cell", PromptEnabled = true }
	elseif status == "Spent" then
		return { ActionText = "Remove spent cell", PromptEnabled = true }
	end
	return { ActionText = "Bring a fresh cell", PromptEnabled = false }
end

-- The rod in a slot: sticks out of the panel toward the players (3/4 of it outside), its length
-- (a cylinder's X axis) pointing out of the slot's Back side.
function ReactorServer.rodCFrame(slot: BasePart, rodLength: number): CFrame
	local out = -slot.CFrame.LookVector
	local center = slot.Position + out * (slot.Size.Z / 2 + rodLength / 4)
	return CFrame.fromMatrix(center, out, slot.CFrame.UpVector)
end

-- The rod's glow: its fuel's color while working, dark when spent.
function ReactorServer.slotRodColor(slot: Reactor.Slot): Color3
	if Reactor.slotStatus(slot) == "Spent" then
		return ItemServer.SPENT_COLOR
	end
	return ItemServer.fuelColor(slot.FuelType)
end

-- Rod items that go into a free slot by themselves: fresh, not in a container, and not one that
-- was just taken out of a slot (it lands next to it and would jump straight back in).
function ReactorServer.canAutoInsert(item: Instance): boolean
	return item:GetAttribute("ItemKind") == "FuelRod"
		and item:GetAttribute("Spent") ~= true
		and item:GetAttribute("InContainer") ~= true
		and item:GetAttribute("FreshFromSlot") ~= true
end

-- The wall rack: any rod (fresh or spent) carried or dropped close to an empty section snaps in,
-- unless it is on the rack already, was just taken off it (it would snap straight back into the
-- section in the hands of whoever took it) or lies in a container.
function ReactorServer.canRack(item: Instance): boolean
	return item:GetAttribute("ItemKind") == "FuelRod"
		and item:GetAttribute("OnRack") ~= true
		and item:GetAttribute("FreshFromRack") ~= true
		and item:GetAttribute("InContainer") ~= true
end

-- Who put a rod on the rack (UserId): its holder, else who dropped it last; nil = nobody known.
function ReactorServer.rackedBy(rod: Instance): number?
	local holder = rod:GetAttribute("Holder")
	if type(holder) == "number" then
		return holder
	end
	local last = rod:GetAttribute("LastHolder")
	return if type(last) == "number" then last else nil
end

-- Is a rack section free? occupant: the rod last put there (nil = none). It is gone once the
-- rod was grabbed (ItemServer clears OnRack) or destroyed (put into the reactor).
function ReactorServer.rackSpotFree(occupant: Instance?): boolean
	return occupant == nil or occupant.Parent == nil or occupant:GetAttribute("OnRack") ~= true
end

-- Puts a rod into a rack section: standing in the section's spot, anchored until someone grabs it.
function ReactorServer.placeOnRack(rod: BasePart, spot: BasePart)
	rod.AssemblyLinearVelocity = Vector3.zero
	rod.AssemblyAngularVelocity = Vector3.zero
	rod.Anchored = true
	rod.CFrame = spot.CFrame
	rod:SetAttribute("OnRack", true)
end

-- A rack section in a running game: it only marks a spot (the real rod items stand there), so its
-- capsule look (it wears one in Studio so the rack looks right in edit mode) and any old prompt go.
function ReactorServer.hideRackSpot(spot: BasePart)
	spot.Transparency = 1
	spot.CanCollide = false
	spot.CanQuery = false
	for _, child in spot:GetChildren() do
		if child.Name == "Look" or child:IsA("ProximityPrompt") then
			child:Destroy()
		end
	end
end

local function makePrompt(part: BasePart, objectText: string): ProximityPrompt
	local prompt = part:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = objectText
	prompt.MaxActivationDistance = Config.FuelRods.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	return prompt
end

local function inReach(player: Player, part: BasePart): boolean
	local distance = Reach.getDistance(player.Character, part.Position)
	return distance ~= nil and distance <= Config.FuelRods.UseRange
end

-- The reactor panel's small screen: fuel and radiation, each colored by its level (rich text).
function ReactorServer.terminalScreen(readings: Reactor.Readings): string
	local limits = Config.Reactor
	local function part(name: string, value: any, format: string, stat: string): string
		local level = Telemetry.getLevel(value, limits[stat])
		local text = if type(value) == "number" and value == value then string.format(format, value) else "--"
		return string.format('%s <font color="%s">%s</font>', name, DashboardServer.COLORS[level], text)
	end
	return part("FUEL", readings.Fuel, "%.0f%%", "Fuel") .. "\n" .. part("RAD", readings.Radiation, "%.2f", "Radiation")
end

-- The label on the reactor panel's small Screen part (old maps: the panel's south face).
function ReactorServer.terminalLabel(panel: Instance?): TextLabel?
	local label = StatusScreen.label(panel, Enum.NormalId.Back)
	if label then
		label.RichText = true
	end
	return label
end

-- The "Open" prompt of the reactor panel (no hold). A prompt already there is reused.
function ReactorServer.makeTerminalPrompt(panel: BasePart): ProximityPrompt
	local prompt = panel:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Engine Panel"
	prompt.ActionText = "Open"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.ReactorSim.TerminalUseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = panel
	return prompt
end

export type Api = {
	releasePressure: (number) -> number,
	cleanPipes: () -> (),
	addHeat: (number) -> (),
	setPower: (any) -> number?, -- the control panel's slider; nil for a broken value
	openValve: (number) -> number, -- a won valve mini game: seconds the valve is open now
	addPressure: (number) -> (), -- extra bar (the training shift's pressure step)
}

-- award: MVP points (MvpServer.award) for a rod carried into a slot
function ReactorServer.start(day: DayApi, items: ItemServer.Api, award: ((Player, string) -> ())?): Api
	local facility = ReplicatedStorage.FacilityState
	local sim, rodsConfig = Config.ReactorSim, Config.FuelRods

	local state = Reactor.newState(sim, rodsConfig)
	local exploded = false

	local base = workspace:WaitForChild("Ship", 10)
	local core = base and base:FindFirstChild("EngineCore")
	-- the reactor hums on repeat, quietly, from the middle of its vessel (Config.Sounds)
	SoundServer.loop(core and core:FindFirstChild("ReactorVessel"), "ReactorHum")
	local slotParts = ReactorServer.getSlots(core)
	if #slotParts < rodsConfig.SlotCount then
		warn(string.format("[Reactor] found %d fuel slots, expected %d", #slotParts, rodsConfig.SlotCount))
	end
	local rooms = base and base:FindFirstChild("Rooms")
	local hall = rooms and rooms:FindFirstChild("EngineRoom")
	local rackRods = ReactorServer.getRackRods(hall and hall:FindFirstChild("Props"))

	-- the reactor panel on the ledge: short status on its small screen, E opens the terminal window
	-- (fuel, radiation, every slot) that stays live while the player stands near
	local panel = core and core:FindFirstChild("ReactorTerminal")
	local terminalLabel = ReactorServer.terminalLabel(panel)
	local terminalRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ReactorTerminalEvent") :: RemoteEvent
	local terminalWindow = LiveWindow.onRemote(terminalRemote, LiveWindow.nearPart(panel, sim.TerminalUseRange))
	local function terminalRows()
		return Reactor.terminalRows(Reactor.readings(state, sim), state, Config.Reactor)
	end
	if panel and panel:IsA("BasePart") then
		ReactorServer.makeTerminalPrompt(panel).Triggered:Connect(function(player: Player)
			terminalWindow.open(player, terminalRows())
		end)
	else
		warn("[Reactor] no ReactorTerminal, the reactor panel is off")
	end

	-- slots on the terminal: a dark hole, the rod (fuel capsule) sticking out of it and a label above
	local capsule = ItemServer.capsuleTemplate()
	local slotPrompts: { [number]: ProximityPrompt } = {}
	local slotRods: { [number]: BasePart } = {}
	local slotLabels: { [number]: TextLabel } = {}
	for i, part in slotParts do
		part.Color = Color3.fromRGB(25, 25, 28)
		part.Material = Enum.Material.SmoothPlastic
		local rodPart = Instance.new("Part")
		rodPart.Name = "SlotRod" .. i
		rodPart.Shape = Enum.PartType.Cylinder
		rodPart.Size = ItemServer.capsuleSize(capsule)
		rodPart.CFrame = ReactorServer.rodCFrame(part, rodPart.Size.X)
		rodPart.Anchored = true
		rodPart.CanCollide = false
		rodPart.CanQuery = false -- clicks and the E prompt go to the slot itself
		rodPart.CanTouch = false
		ItemServer.dressRod(rodPart, capsule)
		for _, d in rodPart:GetDescendants() do
			if d:IsA("BasePart") then
				d.CanQuery = false
			end
		end
		rodPart.Parent = core
		slotRods[i] = rodPart
		local board = Instance.new("BillboardGui")
		board.Name = "SlotLabel"
		board.Size = UDim2.fromOffset(130, 30)
		-- above the rod standing in the slot
		board.StudsOffsetWorldSpace = ReactorServer.labelOffset(part, rodPart.Size.X)
		board.MaxDistance = 40
		board.Parent = part
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = Color3.new(0, 0, 0)
		label.BackgroundTransparency = 0.35
		label.Font = Enum.Font.Code
		label.TextScaled = true
		label.Parent = board
		slotLabels[i] = label
	end
	local function refreshSlot(i: number)
		local part, slot = slotParts[i], state.Slots[i]
		if part == nil or slot == nil then
			return
		end
		local status = Reactor.slotStatus(slot)
		local look = ReactorServer.slotLook(status)
		local rodPart = slotRods[i]
		ItemServer.paintRod(rodPart, status == "Spent", slot.FuelType, status ~= "Empty")
		local label = slotLabels[i]
		label.Text = Reactor.slotLabel(slot, Config.FuelTypes)
		label.TextColor3 = if status == "Active"
			then ReactorServer.slotRodColor(slot)
			elseif status == "Spent" then Color3.fromRGB(255, 90, 80)
			else Color3.fromRGB(170, 170, 170)
		local prompt = slotPrompts[i]
		prompt.ActionText = look.ActionText
		prompt.Enabled = look.PromptEnabled and not exploded
	end
	local function refreshSlots()
		for i in slotParts do
			refreshSlot(i)
		end
	end

	-- E on an occupied slot takes the rod out (working or spent): it rolls out onto the floor and
	-- remembers its fuel type and what is left, so it can go back in later
	for i, part in slotParts do
		local prompt = makePrompt(part, "Fuel slot " .. i)
		slotPrompts[i] = prompt
		prompt.Triggered:Connect(function(player: Player)
			local slot = state.Slots[i]
			if exploded or slot == nil or not inReach(player, part) then
				return
			end
			local removed = Reactor.removeRod(state, i)
			if removed then
				local spent = removed.Fuel <= 0
				local ejectAt = ReactorServer.ejectCFrame(part, slotRods[i].Size.X)
				local rod = items.spawn(ItemServer.makeRod(ejectAt, spent, removed.FuelType, removed.Fuel))
				rod:SetAttribute("FreshFromSlot", true) -- no jumping straight back in
				rod:SetAttribute("WasInReactor", true) -- no MVP point for putting it back
				rod.AssemblyLinearVelocity = ReactorServer.ejectDirection(part) * EJECT_SPEED
				SoundServer.play(part, "FuelRodExtract")
			end
			refreshSlot(i)
		end)
	end

	-- a fresh rod (held or lying) close to an empty slot goes in by itself
	local function insertNearbyRods()
		local slots = {}
		for i, part in slotParts do
			local slot = state.Slots[i]
			slots[i] = { Position = part.Position, Free = slot ~= nil and Reactor.slotStatus(slot) == "Empty" }
		end
		for _, item in items.list() do
			-- a rod taken out of a slot may go in again once it has been moved away from the slots
			if item:GetAttribute("FreshFromSlot") == true then
				local nearest = math.huge
				for _, slotPart in slotParts do
					nearest = math.min(nearest, (slotPart.Position - item.Position).Magnitude)
				end
				if nearest > Config.Items.InsertRange + 1 then
					item:SetAttribute("FreshFromSlot", nil)
				end
			end
			if ReactorServer.canAutoInsert(item) then
				local index = Carry.nearestFreeSlot(item.Position, slots, Config.Items)
				local fuelType = item:GetAttribute("FuelType")
				local fuel = Config.FuelTypes[fuelType]
				local left = item:GetAttribute("Fuel")
				if index and Reactor.insertRod(state, index, fuel and fuel.Burn, if type(left) == "number" then left else nil, if type(fuelType) == "string" then fuelType else nil) then
					local carrier = MvpServer.rodCarrier(item)
					local carrierPlayer = if carrier then Players:GetPlayerByUserId(carrier) else nil
					if award and carrierPlayer then
						award(carrierPlayer, "Rod") -- MVP points
					end
					items.destroyItem(item)
					slots[index].Free = false
					refreshSlot(index)
					SoundServer.play(slotParts[index], "FuelRodInsert")
				end
			end
		end
	end

	-- the round's fresh rods wait on the rack (lower level, by the north wall); the rack's
	-- own rod parts only mark the spots
	for _, spot in rackRods do
		ReactorServer.hideRackSpot(spot)
	end
	local rackOccupants: { [number]: BasePart } = {} -- rack section -> the rod in it
	local function stockRack()
		table.clear(rackOccupants)
		for index, spot in rackRods do
			if index <= rodsConfig.RackSize then
				local rod = ItemServer.makeRod(spot.CFrame, false)
				ReactorServer.placeOnRack(rod, spot) -- stays on the rack until someone grabs it
				items.spawn(rod)
				rackOccupants[index] = rod
			end
		end
	end
	stockRack()

	-- any rod (held or lying) close to an empty rack section snaps into it; a rod taken off the
	-- rack must first be carried away from it before it may go back in
	local function rackNearbyRods()
		local sections = {}
		for index, spot in rackRods do
			local occupant = rackOccupants[index]
			if occupant and ReactorServer.rackSpotFree(occupant) then
				rackOccupants[index] = nil
				if occupant.Parent then
					occupant:SetAttribute("FreshFromRack", true) -- just taken off: not straight back in
				end
			end
			sections[index] = { Position = spot.Position, Free = rackOccupants[index] == nil }
		end
		for _, item in items.list() do
			if item:GetAttribute("FreshFromRack") == true then
				local nearest = math.huge
				for _, spot in rackRods do
					nearest = math.min(nearest, (spot.Position - item.Position).Magnitude)
				end
				if nearest > Config.Items.InsertRange + 1 then
					item:SetAttribute("FreshFromRack", nil)
				end
			end
			if ReactorServer.canRack(item) then
				local index = Carry.nearestFreeSlot(item.Position, sections, Config.Items)
				if index then
					local racker = ReactorServer.rackedBy(item)
					local rackerPlayer = if racker then Players:GetPlayerByUserId(racker) else nil
					local holder = items.holderOf(item)
					if holder then
						items.release(holder) -- out of the hands, into the section
					end
					if award and rackerPlayer then
						award(rackerPlayer, "Racked") -- no MVP points: the training's rack step (TutorialServer)
					end
					ReactorServer.placeOnRack(item, rackRods[index])
					rackOccupants[index] = item
					sections[index].Free = false
				end
			end
		end
	end
	-- (the pipes are not cleaned every morning: the coolant minigame cleans them, cleanPipes below)

	local function publish()
		local readings = Reactor.readings(state, sim)
		for stat, value in readings do
			facility:SetAttribute(stat, value)
		end
		facility:SetAttribute("PipeEfficiency", state.Efficiency or 1)
		facility:SetAttribute("ExtraPressure", state.ExtraPressure or 0)
		facility:SetAttribute("PowerSetting", state.Power or 1)
		facility:SetAttribute("ValveCooling", state.ValveSeconds or 0)
		if terminalLabel then
			terminalLabel.Text = ReactorServer.terminalScreen(readings)
		end
		terminalWindow.publish(terminalRows)
		return readings
	end

	local function meltdown(reason: string)
		local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
		exploded = true
		refreshSlots()
		if core then
			local vessel = core:FindFirstChild("ReactorVessel")
			if vessel and vessel:IsA("BasePart") then
				local boom = Instance.new("Explosion")
				boom.Position = vessel.Position
				boom.BlastPressure = 0
				boom.DestroyJointRadiusPercent = 0
				boom.BlastRadius = 30
				boom.Parent = workspace
			end
		end
		notice:FireAllClients("MELTDOWN: engine " .. string.lower(reason) .. " too high!")
		day.endRound("Meltdown") -- the new round's dayStarted(1) resets the reactor (below)
		exploded = false
		refreshSlots()
		publish()
	end

	refreshSlots()
	publish()

	-- Every new round (meltdown, everyone dead or a won shift): a fresh reactor and station.
	day.dayStarted:Connect(function(newDay: number)
		if newDay ~= 1 then
			return
		end
		state = Reactor.newState(sim, rodsConfig) -- back to the default power, valve closed
		items.resetRound() -- loose items gone, containers home and empty
		stockRack()
		refreshSlots()
		publish()
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(sim.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			if not exploded and not day.isRoundOver() then
				local env = {
					Day = day.getDay(),
					CoolingLevel = Upgrades.readLevel(facility:GetAttribute(Upgrades.attributeName("Cooling"))),
					PressureLevel = Upgrades.readLevel(facility:GetAttribute(Upgrades.attributeName("Pressure"))),
					Pumps = Power.pumpFactor(
						facility:GetAttribute("Blackout") == true,
						Config.Power,
						Upgrades.readLevel(facility:GetAttribute(Upgrades.attributeName("BackupGenerator"))) >= 1
					),
				}
				Reactor.step(state, dt, sim, rodsConfig, env)
				insertNearbyRods()
				rackNearbyRods()
				local readings = publish()
				refreshSlots()
				-- a training shift never explodes (Shared.GameMode)
				local reason = if GameMode.tutorial() then nil else Reactor.meltdownReason(readings, Config.Round)
				if reason then
					meltdown(reason) -- yields until the new round
					last = os.clock()
				end
			end
		end
	end)

	return {
		-- the engine's fuel slots right now (a copy): FlightServer's out-of-fuel check
		fuelSlots = function(): { Reactor.Slot }
			return ReactorServer.fuelSlots(state.Slots)
		end,
		-- basement pressure regulator; returns the bar actually released
		releasePressure = function(amount: number): number
			if exploded then
				return 0
			end
			local released = Reactor.releasePressure(state, amount)
			publish()
			return released
		end,
		-- basement coolant minigame won: the pipes are clean (PipeEfficiency back to 1)
		cleanPipes = function()
			if exploded then
				return
			end
			Reactor.cleanPipes(state)
			publish()
		end,
		-- the power panel in the Control Room (ignored during a meltdown: the new round starts at
		-- the default power)
		setPower = function(value: any): number?
			if exploded then
				return nil
			end
			local power = Reactor.setPower(state, value, Config.PowerPanel.Step)
			if power then
				publish()
			end
			return power
		end,
		-- a won valve mini game (BasementServer): the valve opens or stays open longer
		-- the training shift's pressure step
		addPressure = function(bar: number)
			Reactor.addPressure(state, bar)
			publish()
		end,
		openValve = function(seconds: number): number
			if exploded then
				return 0
			end
			local left = Reactor.openValve(state, seconds, Config.Valve.MaxCoolingSeconds)
			publish()
			return left
		end,
		-- a wrong reactor checklist (ReactorCheckServer) heats the core
		addHeat = function(degrees: number)
			if exploded then
				return
			end
			Reactor.addHeat(state, degrees)
			publish()
		end,
	}
end

return ReactorServer
