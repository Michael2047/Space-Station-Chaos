--!strict
-- The three "fitness" day tasks (user, 2026-12-05), pure logic, numbers in Config.Fitness:
--   * Water the plants: hold E at each potted plant; done when every plant is watered (once a day each).
--   * Run on the treadmill: E steps on it, RunSeconds of running; stepping off starts over.
--     One runner at a time.
--   * Punch the bag: the team's hits of the day, at most one hit per MinInterval per player; done at Hits.
--     After a hit the clients swing the bag (swingTilt, swingCFrame).

local Fitness = {}

local function finite(v: any): boolean
	return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

-- "2/5" next to the task on the corkboard (never more than the total).
function Fitness.progressText(done: any, total: number): string
	local d = if finite(done) then math.clamp(math.floor(done), 0, total) else 0
	return string.format("%d/%d", d, total)
end

-- plants ----------------------------------------------------------------------------------------

export type Plants = { Watered: { [string]: boolean } }

function Fitness.newPlants(): Plants
	return { Watered = {} }
end

-- "Ok" | "Already" | "TooFar" | "Unknown" (no plant id). distance: studs from the character (nil = none).
function Fitness.water(plants: Plants, id: string?, distance: number?, cfg: any): string
	if type(id) ~= "string" then
		return "Unknown"
	end
	if distance == nil or not finite(distance) or distance > cfg.Plants.UseRange then
		return "TooFar"
	end
	if plants.Watered[id] then
		return "Already"
	end
	plants.Watered[id] = true
	return "Ok"
end

function Fitness.isWatered(plants: Plants, id: string): boolean
	return plants.Watered[id] == true
end

function Fitness.wateredCount(plants: Plants): number
	local n = 0
	for _ in plants.Watered do
		n += 1
	end
	return n
end

-- Every one of `total` plants watered (false with no plants at all).
function Fitness.allWatered(plants: Plants, total: number): boolean
	return total > 0 and Fitness.wateredCount(plants) >= total
end

-- treadmill -------------------------------------------------------------------------------------

-- "Ok" | "Busy" (someone else runs) | "AlreadyRunning" | "TooFar" | "Dead"
function Fitness.canRun(runner: any, player: any, distance: number?, alive: boolean, cfg: any): string
	if not alive then
		return "Dead"
	elseif runner == player then
		return "AlreadyRunning"
	elseif runner ~= nil then
		return "Busy"
	elseif distance == nil or not finite(distance) or distance > cfg.Treadmill.UseRange then
		return "TooFar"
	end
	return "Ok"
end

-- How much of the run is done: 0..1.
function Fitness.runShare(startedAt: number?, now: number, cfg: any): number
	if startedAt == nil or not finite(startedAt) or not finite(now) then
		return 0
	end
	return math.clamp((now - startedAt) / cfg.Treadmill.RunSeconds, 0, 1)
end

function Fitness.runDone(startedAt: number?, now: number, cfg: any): boolean
	return startedAt ~= nil and Fitness.runShare(startedAt, now, cfg) >= 1
end

-- "23 s" left on the bar.
function Fitness.runLeftText(startedAt: number, now: number, cfg: any): string
	local left = cfg.Treadmill.RunSeconds * (1 - Fitness.runShare(startedAt, now, cfg))
	return string.format("%d s", math.ceil(left - 1e-6))
end

-- punching bag ----------------------------------------------------------------------------------

export type Bag = { Hits: number }

function Fitness.newBag(): Bag
	return { Hits = 0 }
end

-- "Ok" | "TooFast" | "TooFar" | "Dead". lastHit: this player's last counted hit (nil = none).
function Fitness.canPunch(lastHit: number?, now: number, distance: number?, alive: boolean, cfg: any): string
	if not alive then
		return "Dead"
	elseif distance == nil or not finite(distance) or distance > cfg.Bag.UseRange then
		return "TooFar"
	elseif lastHit ~= nil and not (now - lastHit >= cfg.Bag.MinInterval) then
		return "TooFast"
	end
	return "Ok"
end

-- Counts a hit; true only for the hit that reaches cfg.Bag.Hits (the task is done once).
function Fitness.punch(bag: Bag, cfg: any): boolean
	bag.Hits += 1
	return bag.Hits == cfg.Bag.Hits
end

-- "Huss huss huss" on the bag (cfg.Bag: ComboHits, ComboSeconds, ComboCooldown, HussSeconds).
-- Recent: each player's counted punches still inside the combo window; LastAt: when it last played.
export type Huss = { Recent: { [any]: { number } }, LastAt: number? }

function Fitness.newHuss(): Huss
	return { Recent = {}, LastAt = nil }
end

-- A counted punch by `who` at `now` (finished: it finished the bag task). True: play the clip now.
-- A combo of ComboHits punches within ComboSeconds plays it outside the ComboCooldown after the last
-- time; a finishing punch plays it anyway, unless it is still playing (HussSeconds).
function Fitness.huss(state: Huss, who: any, now: number, finished: boolean, cfg: any): boolean
	local bag = cfg.Bag
	local recent = {}
	for _, at in state.Recent[who] or {} do
		if now - at <= bag.ComboSeconds then
			table.insert(recent, at)
		end
	end
	table.insert(recent, now)
	state.Recent[who] = recent
	local last = state.LastAt
	local play
	if finished then
		play = last == nil or now - last >= bag.HussSeconds
	else
		play = #recent >= bag.ComboHits and (last == nil or now - last >= bag.ComboCooldown)
	end
	if play then
		state.LastAt = now
		state.Recent[who] = nil -- a new combo starts from the next punch
	end
	return play
end

-- A player who left: their combo goes.
function Fitness.forgetHuss(state: Huss, who: any)
	state.Recent[who] = nil
end

-- How far the bag leans t seconds after a hit pushed it along `push` (horizontal part only), as a
-- vector of radians: X = lean towards +X, Z = lean towards +Z. A damped swing: out to SwingDegrees
-- at a quarter of SwingSeconds, back past the middle, still at SwingSeconds.
function Fitness.swingTilt(push: Vector3, t: number, cfg: any): Vector3
	local flat = Vector3.new(push.X, 0, push.Z)
	local duration = cfg.Bag.SwingSeconds
	if flat.Magnitude < 1e-6 or not finite(t) or t <= 0 or t >= duration then
		return Vector3.zero
	end
	local k = t / duration
	local angle = math.rad(cfg.Bag.SwingDegrees) * math.sin(2 * math.pi * k) * (1 - k * 0.6) / 0.85
	-- the 0.85 makes the first peak (k = 0.25: sin 1, damping 0.85) exactly SwingDegrees
	return flat.Unit * angle
end

-- A part of the bag turned about the hang point by a tilt from swingTilt.
function Fitness.swingCFrame(part: CFrame, hang: Vector3, tilt: Vector3): CFrame
	if tilt.Magnitude < 1e-9 then
		return part
	end
	-- the bottom (below the hang point) goes to +X when turning about +Z, to +Z when turning about -X
	local turn = CFrame.Angles(-tilt.Z, 0, tilt.X)
	return CFrame.new(hang) * turn * CFrame.new(-hang) * part
end

return Fitness
