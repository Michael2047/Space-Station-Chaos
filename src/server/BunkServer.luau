--!strict
-- Bunk beds in the living quarters. The BunkBed model is only a picture; every bunk (a Bed part with
-- another right above it, see Shared.Bunk) gets, at start:
--   BunkLadder  an invisible TrussPart where the model's ladder is, so you can climb it
--   BunkSeat    on the top bed: touching it (at the top of the ladder) sits you on the edge of the bunk.
--               The room is too low to stand up there (the body is 6.5 tall), so you sit.
--   BunkSeat    on the lower bed, with BunkSitZone over the mattress: walking into the bunk (your torso
--               enters the zone) sits you on it, instead of the body wedging itself between the mattress
--               and the top bunk (R6 legs don't collide, so they walk through the mattress).
-- Jump to get up: the server puts you on the floor in front of the bed (seat attribute StandUpAt).
-- Sleeping stays the bed's own "Sleep" prompt (DayServer).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bunk = require(ReplicatedStorage.Shared.Bunk)
local Config = require(ReplicatedStorage.Shared.Config)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)

local BunkServer = {}

local function bedsIn(folder: Instance): { BasePart }
	local beds = {}
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") and child.Name:match("^Bed%d+$") then
			table.insert(beds, child)
		end
	end
	return beds
end

-- y of the floor under a point (nil when there is none within 20 studs), ignoring the bunk's own parts
local function floorBelow(at: Vector3, ignore: { Instance }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(at, Vector3.new(0, -20, 0), params)
	return if hit then hit.Position.Y else nil
end

-- touch: whether touching the seat sits you (the top seat). The lower seat is sat on by its zone instead:
-- a climber's swinging legs brush it.
local function makeSeat(bed: BasePart, cf: CFrame, size: Vector3, standUpAt: CFrame, touch: boolean): Seat
	local seat = Instance.new("Seat")
	seat.Name = "BunkSeat"
	seat.Size = size
	seat.CFrame = cf
	seat.Anchored = true
	seat.CanCollide = false
	seat.CanTouch = touch
	seat.CanQuery = false -- the item raycast looks through it
	seat.Transparency = 1
	seat:SetAttribute("StandUpAt", standUpAt)
	Exhaustion.markRest(seat) -- sitting on a bed takes tiredness away
	seat.Parent = bed
	return seat
end

-- Makes the ladders and seats for every bunk among folder's Bed parts (once; a second call finds
-- them). Returns how many bunks have a ladder.
function BunkServer.build(folder: Instance, cfg: any): { ladders: number, seats: { Seat }, zones: { [BasePart]: Seat } }
	local beds = bedsIn(folder)
	local shapes = {}
	for i, bed in beds do
		shapes[i] = { CFrame = bed.CFrame, Size = bed.Size }
	end
	local made = { ladders = 0, seats = {}, zones = {} }
	for _, pair in Bunk.pairs(shapes) do
		local lower, upper = beds[pair.lower], beds[pair.upper]
		-- the floor right in front of a spot on the bed's front (x, z in the bed's frame)
		local function floorAt(x: number, z: number): number?
			local at = lower.CFrame:PointToWorldSpace(Vector3.new(x, lower.Size.Y / 2 + 2, z))
			return floorBelow(at, { lower, upper })
		end
		local ladderFloor = floorAt(Bunk.ladderX(lower.Size, cfg), lower.Size.Z / 2 + cfg.LadderFront + 1)
		if ladderFloor == nil then
			warn("[Bunk] no floor in front of " .. lower:GetFullName())
			continue
		end
		local ladder = lower:FindFirstChild("BunkLadder")
		if ladder == nil then
			local cf, size = Bunk.ladder(lower.CFrame, lower.Size, upper.CFrame, upper.Size, ladderFloor, cfg)
			local truss = Instance.new("TrussPart")
			truss.Name = "BunkLadder"
			truss.Size = size
			truss.CFrame = cf
			truss.Anchored = true
			truss.CanCollide = true
			truss.CanQuery = false
			truss.Transparency = 1
			truss.Parent = lower
		end
		made.ladders += 1
		for _, bed in { lower, upper } do
			local seat = bed:FindFirstChild("BunkSeat")
			if seat == nil then
				local cf, size
				local standX
				if bed == upper then
					cf, size = Bunk.topSeat(bed.CFrame, bed.Size, cfg)
					standX = Bunk.ladderX(bed.Size, cfg)
				else
					cf, size = Bunk.lowSeat(bed.CFrame, bed.Size, cfg)
					standX = bed.CFrame:PointToObjectSpace(cf.Position).X
				end
				local standZ = bed.Size.Z / 2 + cfg.StandOut
				local floorY = floorAt(standX, standZ) or ladderFloor -- the beds of a bunk share one turn
				seat = makeSeat(bed, cf, size, Bunk.standCFrame(bed.CFrame, bed.Size, standX, floorY, cfg), bed == upper)
			end
			table.insert(made.seats, seat :: Seat)
		end
		local zone = lower:FindFirstChild("BunkSitZone")
		if zone == nil then
			local cf, size = Bunk.lowZone(lower.CFrame, lower.Size, upper.CFrame, upper.Size, cfg)
			local part = Instance.new("Part")
			part.Name = "BunkSitZone"
			part.Size = size
			part.CFrame = cf
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = true
			part.CanQuery = false
			part.Transparency = 1
			part.Parent = lower
			zone = part
		end
		made.zones[zone :: BasePart] = lower:FindFirstChild("BunkSeat") :: Seat
	end
	return made
end

-- Whether a touching part counts for the lower bunk's zone: the body itself (R6 torso, head, root),
-- not the limbs (a climber's legs swing into it) or hats.
local BODY = { Torso = true, Head = true, HumanoidRootPart = true, UpperTorso = true, LowerTorso = true }
function BunkServer.isBody(partName: string): boolean
	return BODY[partName] == true
end

-- Whether the zone may sit someone down: the seat is switched on and free, and they are alive and
-- not sitting already.
function BunkServer.canSit(paused: boolean, occupied: boolean, health: number, sitting: boolean): boolean
	return not paused and not occupied and health > 0 and not sitting
end

-- Where a player who just left the seat should go: its StandUpAt, or nil when they are anchored
-- (DayServer lays sleepers on the bed and anchors them; leave them there).
function BunkServer.standUpTarget(seat: Seat, anchored: boolean): CFrame?
	if anchored then
		return nil
	end
	local at = seat:GetAttribute("StandUpAt")
	return if typeof(at) == "CFrame" then at else nil
end

-- Turns the seat off for seconds: a player who jumps off falls back through it (the lower bunk's top
-- frame bounces the jump) and would sit straight down again.
function BunkServer.pause(seat: Seat, seconds: number)
	seat.Disabled = true
	task.delay(seconds, function()
		seat.Disabled = false
	end)
end

local function watch(seat: Seat, cfg: any)
	local sitter: Humanoid? = nil
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		local left = sitter
		sitter = seat.Occupant
		if left == nil or seat.Occupant ~= nil then
			return
		end
		BunkServer.pause(seat, cfg.ReseatDelay)
		local character = left.Parent
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (character and character:IsA("Model") and root and root:IsA("BasePart")) or left.Health <= 0 then
			return
		end
		local target = BunkServer.standUpTarget(seat, root.Anchored)
		if target then
			character:PivotTo(target)
		end
	end)
end

function BunkServer.start()
	local quarters = workspace:WaitForChild("Ship", 10)
	quarters = quarters and quarters:FindFirstChild("Rooms")
	quarters = quarters and quarters:FindFirstChild("CrewQuarters")
	local props = quarters and quarters:FindFirstChild("Props")
	if props == nil then
		warn("[Bunk] no CrewQuarters.Props, bunks have no ladders")
		return { ladders = 0 }
	end
	local made = BunkServer.build(props, Config.Bunk)
	for _, seat in made.seats do
		watch(seat, Config.Bunk)
	end
	for zone, seat in made.zones do
		zone.Touched:Connect(function(hit: BasePart)
			if not BunkServer.isBody(hit.Name) then
				return
			end
			local character = hit.Parent
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid == nil then
				return
			end
			local root = character:FindFirstChild("HumanoidRootPart")
			local sleeping = root ~= nil and root:IsA("BasePart") and root.Anchored -- DayServer's sleeper
			if not sleeping and BunkServer.canSit(seat.Disabled, seat.Occupant ~= nil, humanoid.Health, humanoid.Sit) then
				seat:Sit(humanoid)
			end
		end)
	end
	return { ladders = made.ladders }
end

return BunkServer
