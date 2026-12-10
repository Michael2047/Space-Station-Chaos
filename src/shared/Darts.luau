--!strict
-- Darts in the kitchenette (pure functions, no services): dartboard scoring, the server's scatter
-- (wider when exhausted), the server's throw checks, the exhaustion a round takes off and board
-- coordinates. Board coordinates: studs from the board centre, x to the right and y up as seen
-- from the front; the Dartboard part's -X face is its front. Numbers: Config.Darts.

local Darts = {}

-- the numbers clockwise from the top
Darts.SECTORS = table.freeze({ 20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5 })

export type Session = { DartsLeft: number, LastThrow: number? }
export type ThrowDecision = "Ok" | "NotPlaying" | "NoDarts" | "TooFar" | "TooSoon"

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Points and a label ("Bull", "Outer bull", "T20", "D6", "17", "Miss") for a hit at (x, y).
function Darts.score(x: number, y: number, cfg: any): (number, string)
	if not finite(x) or not finite(y) then
		return 0, "Miss"
	end
	local r = math.sqrt(x * x + y * y) / cfg.ScoreRadius
	local rings = cfg.Rings
	if r > 1 then
		return 0, "Miss"
	elseif r <= rings.Bull then
		return 50, "Bull"
	elseif r <= rings.OuterBull then
		return 25, "Outer bull"
	end
	local deg = math.deg(math.atan2(x, y)) -- 0 at the top, 90 at the right
	local index = math.floor(((deg + 9) % 360) / 18) + 1
	local number = Darts.SECTORS[index]
	if r > rings.TrebleIn and r <= rings.TrebleOut then
		return number * 3, "T" .. number
	elseif r > rings.DoubleIn then
		return number * 2, "D" .. number
	end
	return number, tostring(number)
end

-- How far (studs) a throw may land from the aim: Spread, plus ExhaustedSpread at full exhaustion.
function Darts.spread(exhaustion: number, max: number, cfg: any): number
	local share = if finite(exhaustion) and finite(max) and max > 0 then math.clamp(exhaustion / max, 0, 1) else 0
	return cfg.Spread + cfg.ExhaustedSpread * share
end

-- The landing point: the aim moved by up to `spread`, evenly over a disc (random01Radius and
-- random01Angle are the server's random numbers, 0..1).
function Darts.scatter(x: number, y: number, spread: number, random01Radius: number, random01Angle: number): (number, number)
	local r = spread * math.sqrt(math.clamp(random01Radius, 0, 1))
	local a = 2 * math.pi * random01Angle
	return x + r * math.cos(a), y + r * math.sin(a)
end

-- The aim the client sent, kept within AimLimit of the centre; nil for broken numbers.
function Darts.clampAim(x: any, y: any, cfg: any): (number?, number?)
	if not finite(x) or not finite(y) then
		return nil, nil
	end
	local d = math.sqrt(x * x + y * y)
	if d > cfg.AimLimit then
		return x / d * cfg.AimLimit, y / d * cfg.AimLimit
	end
	return x, y
end

-- The server's check before a throw. distance: studs from the character to the board (nil = none).
function Darts.canThrow(session: Session?, now: number, distance: number?, cfg: any): ThrowDecision
	if session == nil then
		return "NotPlaying"
	elseif session.DartsLeft <= 0 then
		return "NoDarts"
	elseif not finite(distance) or (distance :: number) > cfg.ThrowRange then
		return "TooFar"
	elseif session.LastThrow ~= nil and now - session.LastThrow < cfg.ThrowCooldown - 1e-9 then
		return "TooSoon"
	end
	return "Ok"
end

-- Exhaustion a finished round takes off: ReliefBase + ReliefPerPoint per point, at most ReliefMax;
-- 0 when the player's last relief (lastAt) was less than ReliefCooldown ago.
function Darts.relief(total: number, lastAt: number?, now: number, cfg: any): number
	if lastAt ~= nil and now - lastAt < cfg.ReliefCooldown then
		return 0
	end
	local points = if finite(total) then math.max(total, 0) else 0
	return math.min(cfg.ReliefMax, cfg.ReliefBase + points * cfg.ReliefPerPoint)
end

-- Board coordinates of a world point (on or near the front face).
function Darts.toBoard(board: CFrame, point: Vector3): (number, number)
	local p = board:PointToObjectSpace(point)
	return p.Z, p.Y
end

-- The world point at (x, y) on the front face; depth = half the board's thickness (its X size / 2).
function Darts.toWorld(board: CFrame, x: number, y: number, depth: number): Vector3
	return board:PointToWorldSpace(Vector3.new(-depth, y, x))
end

-- Where a ray (the camera through the mouse) meets the front face, in board coordinates;
-- nil when it comes from behind the board or runs along it.
function Darts.rayToBoard(board: CFrame, depth: number, origin: Vector3, direction: Vector3): (number?, number?)
	local o = board:PointToObjectSpace(origin)
	local d = board:VectorToObjectSpace(direction)
	if o.X > -depth or d.X <= 1e-6 then
		return nil, nil
	end
	local k = (-depth - o.X) / d.X
	local hit = o + d * k
	return hit.Z, hit.Y
end

return Darts
