--!strict
-- Toilet room rules: cooldowns, flushing, stall doors, toilet seats, the hollow bowl, pooping (a
-- brick that falls into the bowl's water)
-- and peeing (a curved stream in front of the body). Pure logic, no services; numbers:
-- Config.Toilet (cfg). The sink has no rules: it is only for looks.

local Toilet = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Has `seconds` passed since `last`? Never used (nil) or a broken time counts as over.
function Toilet.cooldownOver(last: any, now: any, seconds: number): boolean
	if not isFinite(last) or not isFinite(now) then
		return true
	end
	return now - last >= seconds
end

-- flushing ------------------------------------------------------------------------------------

function Toilet.canFlush(lastFlush: any, now: any, cfg: any): boolean
	return Toilet.cooldownOver(lastFlush, now, cfg.FlushCooldownSeconds)
end

-- stall doors ---------------------------------------------------------------------------------

function Toilet.doorPromptText(open: boolean): string
	return if open then "Close door" else "Open door"
end

-- Where the door is: closed as built; open turned DoorOpenAngle on its local -X edge (the hinge)
-- so that it swings out to its -Z side.
function Toilet.doorCFrame(closedCFrame: CFrame, size: Vector3, open: boolean, cfg: any): CFrame
	if not open then
		return closedCFrame
	end
	local half = size.X / 2
	return closedCFrame
		* CFrame.new(-half, 0, 0)
		* CFrame.Angles(0, math.rad(cfg.DoorOpenAngle), 0)
		* CFrame.new(half, 0, 0)
end

-- toilet seats --------------------------------------------------------------------------------

-- On top of the bowl, looking away from the tank (level). No tank: the bowl's own facing.
function Toilet.seatCFrame(bowlCFrame: CFrame, bowlSize: Vector3, tank: Vector3?): CFrame
	local top = bowlCFrame * Vector3.new(0, bowlSize.Y / 2 + 0.1, 0)
	local look = bowlCFrame.LookVector
	if tank then
		local away = Vector3.new(top.X - tank.X, 0, top.Z - tank.Z)
		if away.Magnitude > 1e-3 then
			look = away.Unit
		end
	end
	return CFrame.lookAt(top, top + Vector3.new(look.X, 0, look.Z))
end

-- pooping -------------------------------------------------------------------------------------

export type PoopDecision = "Ok" | "NotSeated" | "Cooldown"

-- May this player poop now? seated: on this toilet's seat. No limit per bowl: they stack.
function Toilet.poopDecision(seated: boolean, lastPoop: any, now: any, cfg: any): PoopDecision
	if not seated then
		return "NotSeated"
	elseif not Toilet.cooldownOver(lastPoop, now, cfg.Poop.CooldownSeconds) then
		return "Cooldown"
	end
	return "Ok"
end

-- What the player is told when pooping is refused (nil: nothing to say).
function Toilet.poopText(decision: PoopDecision): string?
	if decision == "Cooldown" then
		return "Nothing comes out yet..."
	end
	return nil
end

-- the hollow bowl: heights are in the bowl part's space (0 = its middle)

-- The water's surface.
function Toilet.waterHeight(bowlSize: Vector3, cfg: any): number
	return bowlSize.Y / 2 - cfg.Bowl.WaterBelowTop
end

-- The floor of the hole: half a poop under the water, so a poop lying on it is half in the water.
function Toilet.floorHeight(bowlSize: Vector3, cfg: any): number
	return Toilet.waterHeight(bowlSize, cfg) - cfg.Poop.Size.Y / 2
end

export type Box = { Name: string, Offset: CFrame, Size: Vector3 }

-- The invisible boxes that make the bowl hollow (offsets in the bowl part's space): a base from the
-- bottom up to the floor, and four walls from the floor to the top round the hole in the middle.
function Toilet.bowlColliders(bowlSize: Vector3, cfg: any): { Box }
	local half = bowlSize / 2
	local hole = cfg.Bowl.HoleSize
	local floor = Toilet.floorHeight(bowlSize, cfg)
	local wallHeight = half.Y - floor
	local wallY = (floor + half.Y) / 2
	local side = half.X - hole.X / 2 -- the walls left and right of the hole
	local depth = half.Z - hole.Y / 2 -- the walls in front of and behind it
	return {
		{ Name = "BowlBase", Offset = CFrame.new(0, (-half.Y + floor) / 2, 0), Size = Vector3.new(bowlSize.X, floor + half.Y, bowlSize.Z) },
		{ Name = "BowlWallLeft", Offset = CFrame.new(-half.X + side / 2, wallY, 0), Size = Vector3.new(side, wallHeight, bowlSize.Z) },
		{ Name = "BowlWallRight", Offset = CFrame.new(half.X - side / 2, wallY, 0), Size = Vector3.new(side, wallHeight, bowlSize.Z) },
		{ Name = "BowlWallBack", Offset = CFrame.new(0, wallY, -half.Z + depth / 2), Size = Vector3.new(hole.X, wallHeight, depth) },
		{ Name = "BowlWallFront", Offset = CFrame.new(0, wallY, half.Z - depth / 2), Size = Vector3.new(hole.X, wallHeight, depth) },
	}
end

-- Where a new poop starts: over the middle of the hole, DropGap above where it comes to rest (or
-- above the highest poop already in the bowl, at `taken`), lying level, lengthwise along the bowl.
function Toilet.poopDropCFrame(bowlCFrame: CFrame, bowlSize: Vector3, taken: { Vector3 }, cfg: any): CFrame
	local h = cfg.Poop.Size.Y
	local gap = cfg.Bowl.DropGap
	local y = Toilet.floorHeight(bowlSize, cfg) + h / 2 + gap
	for _, position in taken do
		y = math.max(y, bowlCFrame:PointToObjectSpace(position).Y + h + gap)
	end
	return bowlCFrame * CFrame.new(0, y, 0) * CFrame.Angles(0, math.rad(90), 0)
end

-- Is a point in the bowl: over its top, however high (a stack of poop can be tall), or sunk into it?
function Toilet.isInBowl(position: Vector3, bowlCFrame: CFrame, bowlSize: Vector3): boolean
	local p = bowlCFrame:PointToObjectSpace(position)
	local half = bowlSize / 2
	local eps = 1e-3 -- a point exactly on an edge counts as in
	return math.abs(p.X) <= half.X + eps and math.abs(p.Z) <= half.Z + eps and p.Y >= 0
end

-- peeing --------------------------------------------------------------------------------------

-- May the player pee again? lastPee: when their last stream started. It runs Pee.Seconds, then
-- they wait Pee.CooldownSeconds.
function Toilet.canPee(lastPee: any, now: any, cfg: any): boolean
	return Toilet.cooldownOver(lastPee, now, cfg.Pee.Seconds + cfg.Pee.CooldownSeconds)
end

-- Where the stream lands on the urinal: the point of its surface nearest the player, at basin
-- height (a little below its middle), so whoever looks at the urinal sees the stream arrive.
function Toilet.peeTarget(bodyCFrame: CFrame, bodySize: Vector3, rootPosition: Vector3): Vector3
	local p = bodyCFrame:PointToObjectSpace(rootPosition)
	local half = bodySize / 2
	local y = math.clamp(-0.4, -half.Y, half.Y)
	return bodyCFrame * Vector3.new(math.clamp(p.X, -half.X, half.X), y, math.clamp(p.Z, -half.Z, half.Z))
end

-- The two ends of the stream, relative to the character's root part. A beam bends along each
-- attachment's X axis, so the start's X axis points forward and up: the stream arcs out, then falls.
function Toilet.peeStream(cfg: any): (CFrame, CFrame)
	local pee = cfg.Pee
	local out = Vector3.new(0, 0.45, -1).Unit -- forward (-Z) and up
	local from = CFrame.fromMatrix(pee.Start, out, Vector3.xAxis:Cross(out)) -- Y: perpendicular to `out`, upward
	return from, CFrame.new(pee.End)
end

return Toilet
