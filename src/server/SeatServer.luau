--!strict
-- Sitting on map furniture: every part under Workspace.Ship with the Sittable attribute (see
-- Shared.Seating) gets invisible Seats with a "Sit" prompt. Walking into furniture never sits you down;
-- the server checks reach and that the place is free before seating you. Jump to stand up.
-- (The kitchenette couch, the decontamination bench and the toilets have their own servers.)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Decontamination = require(ReplicatedStorage.Shared.Decontamination)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Seating = require(ReplicatedStorage.Shared.Seating)

local SeatServer = {}

-- Every part with a Sittable attribute under root.
function SeatServer.findSittable(root: Instance?): { BasePart }
	local found = {}
	if root == nil then
		return found
	end
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("Sittable") ~= nil then
			table.insert(found, d)
		end
	end
	return found
end

-- The part's seats (named SitSeat1..n), made once. Empty when its attributes are wrong.
function SeatServer.makeSeats(part: BasePart, cfg: any): { Seat }
	local seats = {}
	for _, child in part:GetChildren() do
		if child:IsA("Seat") and string.sub(child.Name, 1, 7) == "SitSeat" then
			table.insert(seats, child)
		end
	end
	if #seats > 0 then
		table.sort(seats, function(a, b)
			return a.Name < b.Name
		end)
		return seats
	end
	local spot = Seating.readSpot(part:GetAttributes())
	if spot == nil then
		return seats
	end
	local cfs = Seating.seatCFrames(part.CFrame, part.Size, spot)
	local width = Seating.seatWidth(Seating.rowLength(part.CFrame, part.Size, spot.Facing), #cfs)
	for index, cf in cfs do
		local seat = Instance.new("Seat")
		seat.Name = "SitSeat" .. index
		seat.Size = Vector3.new(width, Seating.SEAT_THICKNESS, width)
		seat.CFrame = cf
		seat.Anchored = true
		seat.CanCollide = false
		seat.CanTouch = false -- walking into it does not sit you down
		seat.CanQuery = false -- the item raycast looks through it
		seat.Transparency = 1
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = spot.Name
		prompt.ActionText = "Sit"
		prompt.MaxActivationDistance = cfg.SitRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = seat
		Exhaustion.markRest(seat) -- sitting here takes tiredness away
		seat.Parent = part
		table.insert(seats, seat)
	end
	return seats
end

local function hook(seat: Seat, cfg: any)
	local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
	if prompt == nil then
		return
	end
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
	-- a taken place shows no prompt
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		prompt.Enabled = seat.Occupant == nil
	end)
end

function SeatServer.start()
	local cfg = Config.Seating
	local base = workspace:WaitForChild("Ship", 10)
	local count = 0
	for _, part in SeatServer.findSittable(base) do
		local seats = SeatServer.makeSeats(part, cfg)
		if #seats == 0 then
			warn("[Seat] " .. part:GetFullName() .. " has Sittable but a wrong SitFacing / SitHeight")
		end
		for _, seat in seats do
			hook(seat, cfg)
			count += 1
		end
	end
	return { count = count }
end

return SeatServer
