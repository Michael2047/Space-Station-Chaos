--!strict
-- Valve mini game rules (basement valve wheels). Pure logic, no services.
-- A / D turn the valve's needle on a dial from -MaxAngle to MaxAngle degrees. The green zone (ZoneWidth
-- degrees) drives along the dial at ZoneSpeed and turns around at random (every TurnMinSeconds to
-- TurnMaxSeconds it reverses with TurnChance) and at the ends. While the needle is in the zone a bar
-- fills; outside it drains DrainRate times slower. A full bar (FillSeconds) opens the valve.
-- The zone's whole path comes from a seed (rand01), so the client draws exactly the zone the server
-- means; the server refuses a win that came before the bar could possibly be full.
-- Numbers: Config.Valve.

export type Session = {
	Seed: number, -- the zone's path
	Start: number, -- server time the game started (the zone's t = 0)
}
export type FinishResult = "Done" | "TooFast"

local Palette = require(script.Parent.Palette)

local ValveGame = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- The needle after holding A (-1) / D (+1) for dt seconds; it stops at the ends of the dial.
function ValveGame.turn(angle: any, direction: number, dt: any, cfg: any): number
	local a = if isFinite(angle) then angle else 0
	if not isFinite(dt) or dt <= 0 then
		return math.clamp(a, -cfg.MaxAngle, cfg.MaxAngle)
	end
	return math.clamp(a + direction * cfg.TurnSpeed * dt, -cfg.MaxAngle, cfg.MaxAngle)
end

function ValveGame.inZone(angle: any, center: number, cfg: any): boolean
	return isFinite(angle) and math.abs(angle - center) <= cfg.ZoneWidth / 2
end

-- A new zone center: the whole zone on the dial, at least MinJump from the previous one (nil = none).
function ValveGame.pickZone(roll: any, previous: number?, cfg: any): number
	local r = if isFinite(roll) then math.clamp(roll, 0, 1) else 0
	local lo, hi = -cfg.MaxAngle + cfg.ZoneWidth / 2, cfg.MaxAngle - cfg.ZoneWidth / 2
	-- the allowed stretches of the dial
	local ranges: { { number } } = {}
	if previous == nil then
		ranges = { { lo, hi } }
	else
		if previous - cfg.MinJump > lo then
			table.insert(ranges, { lo, math.min(hi, previous - cfg.MinJump) })
		end
		if previous + cfg.MinJump < hi then
			table.insert(ranges, { math.max(lo, previous + cfg.MinJump), hi })
		end
		if #ranges == 0 then -- cannot happen with a sane config: take the far end
			return if previous < 0 then hi else lo
		end
	end
	local total = 0
	for _, range in ranges do
		total += range[2] - range[1]
	end
	local pos = r * total
	for _, range in ranges do
		local length = range[2] - range[1]
		if pos <= length then
			return range[1] + pos
		end
		pos -= length
	end
	local last = ranges[#ranges]
	return last[2]
end

local TWO32 = 4294967296

-- a * b mod 2^32 without losing digits (a, b below 2^32)
local function mul32(a: number, b: number): number
	local hi, lo = a // 65536, a % 65536
	return ((hi * b) % TWO32 * 65536 + lo * b) % TWO32
end

-- A number in 0..1 from a seed and a step: the same on every machine (integer hash, no math.random).
function ValveGame.rand01(seed: any, k: any): number
	local s = if isFinite(seed) then math.floor(math.abs(seed)) % 1048576 else 0
	local n = if isFinite(k) then math.floor(math.abs(k)) % 65536 else 0
	local h = (s * 374761393 + n * 668265263 + 2654435) % TWO32
	h = bit32.bxor(h, bit32.rshift(h, 15))
	h = mul32(h, 2246822519)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 3266489917)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h / TWO32
end

local MAX_SEGMENTS = 2000 -- a zone path far longer than any game

-- Center of the green zone `t` seconds into the game with this seed. It starts at least MinJump from
-- the needle's start (0), drives at ZoneSpeed, bounces off the ends of the dial and, at the end of
-- every leg (TurnMinSeconds..TurnMaxSeconds long), turns around with TurnChance.
function ValveGame.zoneAt(seed: number, t: any, cfg: any): number
	local lo, hi = -cfg.MaxAngle + cfg.ZoneWidth / 2, cfg.MaxAngle - cfg.ZoneWidth / 2
	local span = hi - lo
	local pos = ValveGame.pickZone(ValveGame.rand01(seed, 0), 0, cfg)
	if not isFinite(t) or t <= 0 or span <= 0 then
		return pos
	end
	local dir = if ValveGame.rand01(seed, 1) < 0.5 then -1 else 1
	local left = t
	local k = 2
	for _ = 1, MAX_SEGMENTS do
		local leg = cfg.TurnMinSeconds + (cfg.TurnMaxSeconds - cfg.TurnMinSeconds) * ValveGame.rand01(seed, k)
		local step = math.min(leg, left)
		-- move with bounces: unfold onto a line, then fold back into lo..hi
		local u = pos - lo + dir * cfg.ZoneSpeed * step
		local q = math.floor(u / span)
		local r = u - q * span
		if q % 2 == 0 then
			pos = lo + r
		else
			pos = hi - r
			dir = -dir
		end
		left -= step
		if left <= 0 then
			break
		end
		if ValveGame.rand01(seed, k + 1) < cfg.TurnChance then
			dir = -dir
		end
		k += 2
	end
	return math.clamp(pos, lo, hi)
end

-- The bar after dt seconds: +dt with the needle in the zone, -dt * DrainRate outside, 0..FillSeconds.
function ValveGame.fill(current: any, inZone: boolean, dt: any, cfg: any): number
	local f = if isFinite(current) then current else 0
	if isFinite(dt) and dt > 0 then
		f += if inZone then dt else -dt * cfg.DrainRate
	end
	return math.clamp(f, 0, cfg.FillSeconds)
end

function ValveGame.isFull(current: any, cfg: any): boolean
	return isFinite(current) and current >= cfg.FillSeconds
end

-- A new game: the zone's path seed and the server time it starts.
function ValveGame.newSession(now: number, seed: number): Session
	return { Seed = seed, Start = now }
end

-- The client says the bar is full: real only if FillSeconds could have passed since the start.
function ValveGame.finish(session: Session, now: any, cfg: any): FinishResult
	if not isFinite(now) then
		return "TooFast"
	end
	return if now - session.Start + cfg.LagTolerance >= cfg.FillSeconds then "Done" else "TooFast"
end

local function colored(color: Color3, text: string): string
	return string.format('<font color="#%s">%s</font>', color:ToHex(), text)
end

-- The status board above the pipes (rich text): is the cooling valve open (and for how long), and how
-- clean the pipes are (Reactor efficiency). Closed = yellow (turn a wheel); pipes go yellow / red as they
-- clog (cfg.PipeWarning / cfg.PipeDanger, shares of 1).
function ValveGame.statusText(secondsLeft: any, efficiency: any, cfg: any): string
	local valve
	if isFinite(secondsLeft) and secondsLeft > 0 then
		local s = math.ceil(secondsLeft)
		valve = colored(Palette.StatusGreen, string.format("OPEN %d:%02d", s // 60, s % 60))
	else
		valve = colored(Palette.HazardYellow, "CLOSED")
	end
	local pipes = "--"
	if isFinite(efficiency) then
		local color = if efficiency >= cfg.PipeWarning
			then Palette.StatusGreen
			elseif efficiency >= cfg.PipeDanger then Palette.HazardYellow
			else Palette.AlarmRed
		pipes = colored(color, string.format("%.0f%%", efficiency * 100))
	end
	return "COOLING VALVE: " .. valve .. "\nPIPES CLEAN: " .. pipes
end

return ValveGame
