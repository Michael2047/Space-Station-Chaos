--!strict
-- Sitting on map furniture (chairs, couches, bean bags). A map part becomes sittable with attributes:
--   Sittable   number of places on it (true = 1)
--   SitFacing  Vector3, the world direction a sitter looks (flattened onto the floor)
--   SitHeight  studs from the part's bottom face up to the seat surface
--   SitName    optional prompt title ("Chair" by default)
-- SeatServer reads them and puts invisible Seats there. Pure helpers, no instances.

local Seating = {}

Seating.SEAT_THICKNESS = 0.2
Seating.MAX_SEAT_WIDTH = 2

export type Spot = {
	Seats: number,
	Facing: Vector3,
	Height: number,
	Name: string,
}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- The part's sit setup from its attributes (a table like Instance:GetAttributes()), or nil when the
-- part is not sittable or is set up wrong.
function Seating.readSpot(attrs: { [string]: any }): Spot?
	local count = attrs.Sittable
	if count == true then
		count = 1
	end
	if not isFinite(count) or count < 1 then
		return nil
	end
	local facing = attrs.SitFacing
	if typeof(facing) ~= "Vector3" then
		return nil
	end
	local flat = Vector3.new(facing.X, 0, facing.Z)
	if not isFinite(flat.X) or not isFinite(flat.Z) or flat.Magnitude < 1e-3 then
		return nil
	end
	local height = attrs.SitHeight
	if not isFinite(height) or height <= 0 then
		return nil
	end
	local name = attrs.SitName
	return {
		Seats = math.floor(count),
		Facing = flat.Unit,
		Height = height,
		Name = if type(name) == "string" and name ~= "" then name else "Chair",
	}
end

-- How wide each of `count` seats is on a row `length` studs long.
function Seating.seatWidth(length: number, count: number): number
	return math.min(Seating.MAX_SEAT_WIDTH, length / count)
end

-- Length of the part (any turn) measured along a world direction.
local function extent(cf: CFrame, size: Vector3, dir: Vector3): number
	return math.abs(dir:Dot(cf.RightVector)) * size.X
		+ math.abs(dir:Dot(cf.UpVector)) * size.Y
		+ math.abs(dir:Dot(cf.LookVector)) * size.Z
end

-- How long the row of seats on a part is: the part's length across the facing.
function Seating.rowLength(partCFrame: CFrame, partSize: Vector3, facing: Vector3): number
	return extent(partCFrame, partSize, facing:Cross(Vector3.yAxis).Unit)
end

-- CFrames of the seats on a part: side by side across the facing, centred on the part, the seat top at
-- Height above the part's bottom, each looking along Facing.
function Seating.seatCFrames(partCFrame: CFrame, partSize: Vector3, spot: Spot): { CFrame }
	local cfs = {}
	if spot.Seats < 1 then
		return cfs
	end
	local across = spot.Facing:Cross(Vector3.yAxis).Unit
	local length = Seating.rowLength(partCFrame, partSize, spot.Facing)
	local bottom = partCFrame.Position.Y - extent(partCFrame, partSize, Vector3.yAxis) / 2
	local y = bottom + spot.Height - Seating.SEAT_THICKNESS / 2
	local spacing = length / spot.Seats
	for i = 1, spot.Seats do
		local offset = -length / 2 + spacing * (i - 0.5)
		local flat = partCFrame.Position + across * offset
		local pos = Vector3.new(flat.X, y, flat.Z)
		table.insert(cfs, CFrame.lookAt(pos, pos + spot.Facing))
	end
	return cfs
end

return Seating
