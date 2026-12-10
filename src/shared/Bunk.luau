--!strict
-- Bunk beds: where a bunk's climbable ladder, its two seats and the stand-up spot go, worked out from
-- the map's Bed parts. A bed part's front is its +Z side (DayServer.wakeCFrame stands you there) and
-- its foot end is +X (the pillow is at -X); the BunkBed model's ladder is at the front of the foot end.
-- Pure helpers, no instances (BunkServer makes the parts). Numbers: Config.Bunk.

local Bunk = {}

export type Bed = { CFrame: CFrame, Size: Vector3 }
export type Pair = { lower: number, upper: number }

local SAME_SPOT = 0.5 -- studs: an upper and a lower bed this close across the floor are one bunk
local TRUSS = 2 -- a TrussPart's cross-section, and the step its length is sized in

-- Bunks among the beds: indices of each lower bed and the bed right above it. Beds with nothing above
-- or below them are left out.
function Bunk.pairs(beds: { Bed }): { Pair }
	local found = {}
	for i, low in beds do
		local best, bestY = nil, math.huge
		for j, up in beds do
			local dy = up.CFrame.Y - low.CFrame.Y
			local flat = Vector3.new(up.CFrame.X - low.CFrame.X, 0, up.CFrame.Z - low.CFrame.Z)
			if j ~= i and dy > 1 and flat.Magnitude < SAME_SPOT and dy < bestY then
				best, bestY = j, dy
			end
		end
		if best then
			table.insert(found, { lower = i, upper = best })
		end
	end
	-- a three-high stack would list its middle bed twice; keep each bed once, lowest pairs first
	table.sort(found, function(a, b)
		return beds[a.lower].CFrame.Y < beds[b.lower].CFrame.Y
	end)
	local used, out = {}, {}
	for _, p in found do
		if not used[p.lower] and not used[p.upper] then
			used[p.lower], used[p.upper] = true, true
			table.insert(out, p)
		end
	end
	return out
end

local function ladderX(size: Vector3, cfg: any): number
	return size.X / 2 - cfg.LadderFromFoot
end

-- turn only (no position) of a bed, so a part placed with it looks out of the bed's front (+Z)
local function facingOut(bedCF: CFrame): CFrame
	return bedCF.Rotation * CFrame.Angles(0, math.pi, 0)
end

-- The climbable TrussPart: from the floor up past the top mattress, at the foot end, its climbable
-- side LadderFront in front of the bed.
function Bunk.ladder(lowerCF: CFrame, lowerSize: Vector3, upperCF: CFrame, upperSize: Vector3, floorY: number, cfg: any): (CFrame, Vector3)
	local top = upperCF.Y + upperSize.Y / 2
	local height = math.max(TRUSS, math.ceil((top - floorY) / TRUSS) * TRUSS)
	local z = lowerSize.Z / 2 + cfg.LadderFront - TRUSS / 2
	local at = lowerCF:PointToWorldSpace(Vector3.new(ladderX(lowerSize, cfg), 0, z))
	local cf = CFrame.new(at.X, floorY + height / 2, at.Z) * lowerCF.Rotation
	return cf, Vector3.new(TRUSS, height, TRUSS)
end

-- The top bunk's seat: on the mattress at the ladder, reaching out over it so someone climbing the
-- ladder touches it and sits on the edge of the bunk, looking out.
function Bunk.topSeat(bedCF: CFrame, size: Vector3, cfg: any): (CFrame, Vector3)
	local seatSize = Vector3.new(cfg.TopSeatWidth, cfg.SeatThickness, cfg.TopSeatDepth)
	local z = size.Z / 2 + cfg.TopSeatReach - cfg.TopSeatDepth / 2
	local at = bedCF:PointToWorldSpace(Vector3.new(ladderX(size, cfg), size.Y / 2 + cfg.SeatThickness / 2, z))
	return CFrame.new(at) * facingOut(bedCF), seatSize
end

-- The lower bunk's seat: along the front edge of the mattress, from the head end to the ladder, its
-- top LowSeatSink down in the mattress (sitting on top, the head would be in the top bunk's frame).
function Bunk.lowSeat(bedCF: CFrame, size: Vector3, cfg: any): (CFrame, Vector3)
	local x0 = -size.X / 2 + cfg.LowSeatGap
	local x1 = ladderX(size, cfg) - TRUSS / 2 - cfg.LowSeatGap
	local z = size.Z / 2 - cfg.LowSeatDepth / 2
	local y = size.Y / 2 - cfg.LowSeatSink - cfg.SeatThickness / 2
	local at = bedCF:PointToWorldSpace(Vector3.new((x0 + x1) / 2, y, z))
	return CFrame.new(at) * facingOut(bedCF), Vector3.new(x1 - x0, cfg.SeatThickness, cfg.LowSeatDepth)
end

-- The lower bunk's sit zone: the space over the whole mattress (the seat's x range, the bed's full
-- depth) up to LowZoneGap under the top bed. A body that walks in there is sat down on the seat.
function Bunk.lowZone(lowerCF: CFrame, lowerSize: Vector3, upperCF: CFrame, upperSize: Vector3, cfg: any): (CFrame, Vector3)
	local seatCF, seatSize = Bunk.lowSeat(lowerCF, lowerSize, cfg)
	local x = lowerCF:PointToObjectSpace(seatCF.Position).X
	local bottom = lowerCF.Y + lowerSize.Y / 2
	local top = upperCF.Y - upperSize.Y / 2 - cfg.LowZoneGap
	local at = lowerCF:PointToWorldSpace(Vector3.new(x, 0, 0))
	return CFrame.new(at.X, (bottom + top) / 2, at.Z) * lowerCF.Rotation, Vector3.new(seatSize.X, top - bottom, lowerSize.Z)
end

-- Where someone who gets off a bunk seat stands: on the floor StandOut in front of the bed, at x
-- (bed frame) along it, upright, facing away from the bed.
function Bunk.standCFrame(bedCF: CFrame, size: Vector3, x: number, floorY: number, cfg: any): CFrame
	local at = bedCF:PointToWorldSpace(Vector3.new(x, 0, size.Z / 2 + cfg.StandOut))
	return CFrame.new(at.X, floorY + cfg.StandHeight, at.Z) * facingOut(bedCF)
end

-- x (bed frame) of the ladder, for the stand-up spot of the top seat
function Bunk.ladderX(size: Vector3, cfg: any): number
	return ladderX(size, cfg)
end

return Bunk
