--!strict
-- Mental exhaustion on the server: every player's player attributes Exhaustion (0..Max) and
-- Exhausted (no sprint, read by SprintServer). Grows while the day runs (faster with a
-- contaminated body and during a blackout / malfunction), drops while sitting on furniture (any seat
-- marked by Exhaustion.markRest: chairs, couches, bean bags, benches, beds), and a night's sleep clears it. The client only shows it (MindController).
--
-- Map (Workspace.Ship.Rooms.Galley.Props):
--   Couch   a Part, or a Model with its PrimaryPart as the seat cushion; seats go on top of it,
--           side by side along its X, facing its front (-Z)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Decontamination = require(ReplicatedStorage.Shared.Decontamination)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local Reach = require(ReplicatedStorage.Shared.Reach)

local ExhaustionServer = {}

-- The couch's seat part: a part named Couch, or the PrimaryPart of a Couch model.
function ExhaustionServer.findCouch(props: Instance?): BasePart?
	local couch = props and props:FindFirstChild("Couch")
	if couch == nil then
		return nil
	end
	if couch:IsA("BasePart") then
		return couch
	end
	if couch:IsA("Model") then
		return couch.PrimaryPart
	end
	return nil
end

-- Invisible seats along the couch on its top, facing the couch's front; each with a "Sit" prompt.
-- Calling it again returns the seats already there.
function ExhaustionServer.makeCouchSeats(couch: BasePart, cfg: any): { Seat }
	local seats = {}
	for _, child in couch:GetChildren() do
		if child:IsA("Seat") then
			table.insert(seats, child)
		end
	end
	if #seats > 0 then
		table.sort(seats, function(a, b)
			return a.Name < b.Name
		end)
		return seats
	end
	local offsets = Decontamination.seatOffsets(couch.Size.X, cfg.CouchSeats)
	local width = if #offsets > 0 then math.min(2, couch.Size.X / #offsets) else 2
	for index, offset in offsets do
		local seat = Instance.new("Seat")
		seat.Name = "CouchSeat" .. index
		seat.Size = Vector3.new(width, 0.2, math.min(2, couch.Size.Z))
		seat.CFrame = couch.CFrame * CFrame.new(offset, couch.Size.Y / 2 + 0.1, 0)
		seat.Anchored = true
		seat.CanCollide = false
		seat.CanTouch = false -- walking into the couch does not sit you down
		seat.CanQuery = false -- the item raycast looks through it
		seat.Transparency = 1
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "Couch"
		prompt.ActionText = "Sit"
		prompt.MaxActivationDistance = cfg.SitRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = seat
		Exhaustion.markRest(seat)
		seat.Parent = couch
		table.insert(seats, seat)
	end
	return seats
end

-- What ExhaustionServer needs from DayServer.
export type DayApi = {
	isRunning: () -> boolean,
	dayStarted: RBXScriptSignal,
}

function ExhaustionServer.start(day: DayApi?)
	local cfg = Config.Exhaustion
	local facility = ReplicatedStorage:WaitForChild("FacilityState")

	-- the kitchenette couch (optional: the other furniture still rests you)
	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local kitchen = rooms and rooms:FindFirstChild("Galley")
	local couch = ExhaustionServer.findCouch(kitchen and kitchen:FindFirstChild("Props"))
	if couch then
		for _, seat in ExhaustionServer.makeCouchSeats(couch, cfg) do
			local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.Triggered:Connect(function(player: Player)
					local character = player.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if humanoid == nil or humanoid.Health <= 0 or humanoid.Sit then
						return
					end
					local distance = Reach.getDistance(character, seat.Position)
					if Decontamination.canSit(seat.Occupant ~= nil, distance, cfg) then
						seat:Sit(humanoid)
					end
				end)
				-- a taken seat shows no prompt
				seat:GetPropertyChangedSignal("Occupant"):Connect(function()
					prompt.Enabled = seat.Occupant == nil
				end)
			end
		end
	else
		warn("[Exhaustion] no Couch in Galley.Props")
	end

	local function set(player: Player, value: number)
		player:SetAttribute("Exhaustion", value)
		local was = player:GetAttribute("Exhausted") == true
		local now = Exhaustion.isExhausted(was, value, cfg)
		if now ~= was then
			player:SetAttribute("Exhausted", now)
		end
	end

	-- sitting on furniture (the server made and marked the seat; the client cannot fake SeatPart into one)
	local function resting(player: Player): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid ~= nil and humanoid.Health > 0 and Exhaustion.restsOn(humanoid.SeatPart)
	end

	local function join(player: Player)
		set(player, 0)
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end

	-- the morning: sleepers (not Tired) wake up fresh; a new round starts everyone fresh
	if day then
		day.dayStarted:Connect(function(dayNumber: number)
			for _, player in Players:GetPlayers() do
				local slept = dayNumber == 1 or player:GetAttribute("TiredUntil") == nil
				set(player, Exhaustion.morningValue(player:GetAttribute("Exhaustion"), slept))
			end
		end)
	end

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(cfg.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			local incident = Exhaustion.isIncident(facility:GetAttributes())
			local running = day == nil or day.isRunning()
			for _, player in Players:GetPlayers() do
				local value = player:GetAttribute("Exhaustion")
				if resting(player) then
					set(player, Exhaustion.rest(value, dt, cfg))
				elseif running then
					local rate = Exhaustion.rate(player:GetAttribute("RadiationBody"), incident, cfg)
					set(player, Exhaustion.grow(value, dt, rate, cfg))
				end
			end
		end
	end)
end

return ExhaustionServer
