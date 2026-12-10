--!strict
-- The game-over scene's timeline (pure logic, no services; the scene itself is GameOverController,
-- numbers in Config.GameOver). The old ship in space with Earth far behind it (user's picks, 2026-12-10):
-- Meltdown: a close-up with blinking red lights; the stern engine blows up (flash, shake, shockwave
-- rings, a fireball that fades fast) while the camera pulls back; the ship breaks in two and the halves
-- and the debris drift apart and spin, no gravity; at the wide shot the stats appear; then a loop that
-- never jumps: sparks and small fires on the wreck, the camera circles slowly.
-- Bankrupt (Config.GameOver.Closing): the windows go dark group by group, the engine glow dies, a
-- mission-control tug flies in, hooks the ship with a cable and tows it back toward Earth.
-- OutOfFuel (Config.GameOver.Dark): the engine sputters and dies, the windows turn red, the ship drifts
-- slowly away. Won / everyone dead: the same flight round the quiet ship.
-- Positions are in the stage's own space: the ship's break point at the origin, up = +Y, the nose to
-- -X, the side the camera starts on to -Z.

local GameOverScene = {}

export type Timeline = { BlastAt: number, PullbackAt: number, WideAt: number }
export type Ring = { Visible: boolean, Radius: number, Transparency: number }
export type Fireball = { Visible: boolean, Size: number, Transparency: number, Heat: number }
export type Spark = { Distance: number, Size: number, Transparency: number }

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

local function time(t: any): number
	return if isNumber(t) then t else 0
end

local function smooth(k: number): number -- ease in and out, 0..1
	k = math.clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

-- 0 at u = 0 with no speed, then quick, then creeping up to 1: a push that starts gently and never stops
-- short of a limit (the towing, the dead ship's drift), so the endless loop stays in the shot.
local function gentle(u: number): number
	if u <= 0 then
		return 0
	end
	return 1 - (1 + u) * math.exp(-u)
end

-- Only a meltdown blows the ship up; won / everyone dead: a quiet flight.
function GameOverScene.isExplosion(reason: any): boolean
	return reason == "Meltdown"
end

-- Bankrupt: towed home ("the closing": its own clock and camera).
function GameOverScene.isClosing(reason: any): boolean
	return reason == "Bankrupt"
end

function GameOverScene.isOutOfFuel(reason: any): boolean
	return reason == "OutOfFuel"
end

function GameOverScene.timeline(cfg: any): Timeline
	local blast = cfg.WarningSeconds
	local pull = blast + cfg.BlastSeconds
	return { BlastAt = blast, PullbackAt = pull, WideAt = pull + cfg.PullbackSeconds }
end

-- How long before the stats appear (the towing has its own timeline).
function GameOverScene.introSeconds(cfg: any, reason: any?): number
	if GameOverScene.isClosing(reason) then
		local c = cfg.Closing
		return c.PullbackAtSeconds + c.PullbackSeconds
	end
	return GameOverScene.timeline(cfg).WideAt
end

local function around(yawDeg: number, distance: number, height: number): Vector3
	local yaw = math.rad(yawDeg)
	return Vector3.new(math.sin(yaw) * distance, height, -math.cos(yaw) * distance) -- yaw 0 = in front (-Z)
end

-- The camera at time t: where it stands and the point it looks at. Close and slowly pushing in before
-- the blast, pulling back after it (eased), then circling at the wide distance forever.
function GameOverScene.camera(t: any, cfg: any): (Vector3, Vector3)
	local s = time(t)
	local tl = GameOverScene.timeline(cfg)
	local closeEnd = cfg.CloseDistance * 0.9 -- pushed in a little by the blast
	local yaw, dist, height, lookH
	if s < tl.PullbackAt then
		local k = math.clamp(s / tl.PullbackAt, 0, 1)
		yaw = cfg.CloseYawDegrees
		dist = cfg.CloseDistance + (closeEnd - cfg.CloseDistance) * k
		height = cfg.CloseHeight
		lookH = cfg.CloseLookHeight
	elseif s < tl.WideAt then
		local k = smooth((s - tl.PullbackAt) / (tl.WideAt - tl.PullbackAt))
		yaw = cfg.CloseYawDegrees + (cfg.WideYawDegrees - cfg.CloseYawDegrees) * k
		dist = closeEnd + (cfg.WideDistance - closeEnd) * k
		height = cfg.CloseHeight + (cfg.WideHeight - cfg.CloseHeight) * k
		lookH = cfg.CloseLookHeight + (cfg.WideLookHeight - cfg.CloseLookHeight) * k
	else
		yaw = cfg.WideYawDegrees + (s - tl.WideAt) * cfg.OrbitDegreesPerSecond
		dist, height, lookH = cfg.WideDistance, cfg.WideHeight, cfg.WideLookHeight
	end
	return around(yaw, dist, height), Vector3.new(0, lookH, 0)
end

-- ---------- the meltdown ----------

-- The camera shake of the blast: a quick wobble that dies away (studs, added to the position).
function GameOverScene.shake(t: any, cfg: any): Vector3
	local since = time(t) - GameOverScene.timeline(cfg).BlastAt
	if since < 0 or since >= cfg.ShakeSeconds then
		return Vector3.zero
	end
	local a = cfg.ShakeStuds * (1 - since / cfg.ShakeSeconds) ^ 2
	return Vector3.new(math.sin(since * 61), math.sin(since * 47 + 1.3), math.sin(since * 53 + 2.1)) * a
end

-- The white flash: its transparency (1 = none). Full at the blast, gone after FlashSeconds.
function GameOverScene.flash(t: any, cfg: any): number
	local since = time(t) - GameOverScene.timeline(cfg).BlastAt
	if since < 0 then
		return 1
	end
	return math.clamp(since / cfg.FlashSeconds, 0, 1)
end

-- Shockwave ring i (1..RingCount): each starts RingDelaySeconds after the one before, races out to
-- RingRadius and fades.
function GameOverScene.ring(t: any, i: number, cfg: any): Ring
	local start = GameOverScene.timeline(cfg).BlastAt + (i - 1) * cfg.RingDelaySeconds
	local k = (time(t) - start) / cfg.RingSeconds
	if k < 0 or k >= 1 then
		return { Visible = false, Radius = 0, Transparency = 1 }
	end
	local out = 1 - (1 - k) ^ 3 -- fast, then slowing
	return { Visible = true, Radius = cfg.RingRadius * out, Transparency = k }
end

-- How far a piece pushed with velocity v0 at the blast has drifted `since` seconds later. No gravity:
-- straight out along the push, slowing down (DriftSeconds), never further than v0 * DriftSeconds.
function GameOverScene.drift(v0: Vector3, since: any, cfg: any): Vector3
	local s = time(since)
	if s <= 0 then
		return Vector3.zero
	end
	return v0 * cfg.DriftSeconds * (1 - math.exp(-s / cfg.DriftSeconds))
end

-- One half of the broken ship at scene time t, as a CFrame about the break point (the origin) to put
-- in front of its resting place. side: -1 the nose half, +1 the engine half. Whole before the blast;
-- then they part along the ship (up to BreakSeparation), tip opposite ways and keep turning slowly.
function GameOverScene.halfPose(side: number, t: any, cfg: any): CFrame
	local since = time(t) - GameOverScene.timeline(cfg).BlastAt
	if since <= 0 then
		return CFrame.identity
	end
	local k = 1 - math.exp(-since / cfg.DriftSeconds)
	local tilt = math.rad(cfg.BreakTiltDegrees) * k + math.rad(cfg.BreakSpinDegreesPerSecond) * since
	return CFrame.new(side * cfg.BreakSeparation * k, 0, 0) * CFrame.Angles(0, 0, side * tilt)
end

-- The fireball at the engine: grows fast to FireballSize, hot at first, fades and is gone after
-- FireballSeconds (no air to feed it: no mushroom cloud in space).
function GameOverScene.fireball(t: any, cfg: any): Fireball
	local since = time(t) - GameOverScene.timeline(cfg).BlastAt
	if since < 0 or since >= cfg.FireballSeconds then
		return { Visible = false, Size = 0, Transparency = 1, Heat = 0 }
	end
	local grow = 1 - (1 - math.clamp(since / cfg.FireballGrowSeconds, 0, 1)) ^ 2
	local fade = math.clamp((since - cfg.FireballGrowSeconds) / (cfg.FireballSeconds - cfg.FireballGrowSeconds), 0, 1)
	return {
		Visible = true,
		Size = cfg.FireballSize * (0.2 + 0.8 * grow) * (1 + 0.15 * fade),
		Transparency = fade,
		Heat = 1 - since / cfg.FireballSeconds,
	}
end

-- A spark from a fire on the wreck, `age` seconds after it left its spot: how far it has flown, its size
-- and transparency; nil before or after its life.
function GameOverScene.spark(age: any, cfg: any): Spark?
	if not isNumber(age) or age < 0 or age > cfg.SparkLifeSeconds then
		return nil
	end
	local k = age / cfg.SparkLifeSeconds
	return { Distance = cfg.SparkSpeed * age, Size = cfg.SparkSize * (1 - 0.5 * k), Transparency = k }
end

-- The red warning lights: blinking twice a second; on a meltdown they are gone after the blast.
function GameOverScene.beaconOn(t: any, cfg: any, explosion: boolean): boolean
	local s = time(t)
	if explosion and s >= GameOverScene.timeline(cfg).BlastAt then
		return false
	end
	return math.floor(s * 4) % 2 == 0
end

-- ---------- the engine ----------

-- The engine's blue glow, 1 = full, 0 = out. A meltdown blows it away; out of fuel it sputters (on and
-- off, weaker and weaker) for SputterSeconds and dies; towed (t = the towing's own clock) it fades out
-- from EngineOffSeconds; otherwise it burns steady.
function GameOverScene.engineGlow(t: any, cfg: any, reason: any): number
	local s = time(t)
	if GameOverScene.isExplosion(reason) then
		return if s < GameOverScene.timeline(cfg).BlastAt then 1 else 0
	elseif GameOverScene.isOutOfFuel(reason) then
		local d = cfg.Dark
		if s >= d.SputterSeconds then
			return 0
		end
		local on = math.floor(s * 6) % 3 ~= 2
		return if on then 1 - 0.6 * s / d.SputterSeconds else 0.1
	elseif GameOverScene.isClosing(reason) then
		local c = cfg.Closing
		return 1 - math.clamp((s - c.EngineOffSeconds) / c.EngineFadeSeconds, 0, 1)
	end
	return 1
end

-- ---------- out of fuel ----------

-- The windows switch to the red emergency light.
function GameOverScene.windowsRed(t: any, cfg: any): boolean
	return isNumber(t) and t >= cfg.Dark.RedSeconds
end

-- The dead ship's drift from DriftAtSeconds: its offset (studs, slowly away along DriftDirection, never
-- past DriftDistance) and its roll about its long axis (radians, growing slowly).
function GameOverScene.fuelDrift(t: any, cfg: any): (Vector3, number)
	local d = cfg.Dark
	local u = math.max(0, time(t) - d.DriftAtSeconds)
	local offset = d.DriftDirection.Unit * d.DriftDistance * gentle(u / d.DriftSeconds)
	local roll = math.rad(d.RollDegreesPerSecond) * (u - 2 * (1 - math.exp(-u / 2))) -- picks up speed in ~2 s
	return offset, roll
end

-- ---------- bankrupt: towed home ----------

-- The towing's own clock: it stands at 0 while the bail-out window waits (closeAt nil: the ship still
-- lit), then counts from closeAt (the mission's end) on the scene's clock.
function GameOverScene.closingTime(elapsed: number, closeAt: number?): number
	if closeAt == nil then
		return 0
	end
	return math.max(0, elapsed - closeAt)
end

-- How many of `count` window groups still glow at time t (the last group goes dark first).
function GameOverScene.windowsLit(t: any, cfg: any, count: number): number
	local c = cfg.Closing
	if not isNumber(t) then
		return count
	end
	local s = t :: number
	if s < c.WindowsStartSeconds then
		return count
	end
	local gone = math.floor((s - c.WindowsStartSeconds) / c.WindowStepSeconds + 1e-9) + 1
	return math.max(0, count - gone)
end

-- The red warning lights are out.
function GameOverScene.lightsOut(t: any, cfg: any): boolean
	return time(t) >= cfg.Closing.LightsOutSeconds
end

-- The tug: its offset from its place at the ship's stern (where it is built in the stage) and whether
-- it is shown. Far off (TugFrom, toward Earth) and hidden until TugArriveAtSeconds, then it flies in
-- (eased in and out) and stops at its place.
function GameOverScene.tugPose(t: any, cfg: any): (Vector3, boolean)
	local c = cfg.Closing
	local s = time(t)
	if s < c.TugArriveAtSeconds then
		return c.TugFrom, false
	end
	local k = smooth((s - c.TugArriveAtSeconds) / c.TugArriveSeconds)
	return c.TugFrom * (1 - k), true
end

-- The tow cable between the tug and the ship.
function GameOverScene.cableShown(t: any, cfg: any): boolean
	return time(t) >= cfg.Closing.CableSeconds
end

-- How far the tug has towed the ship (and itself) toward Earth: nothing until TowAtSeconds, then a
-- gentle start, never further than TowDistance.
function GameOverScene.towOffset(t: any, cfg: any): Vector3
	local c = cfg.Closing
	local u = (time(t) - c.TowAtSeconds) / c.TowSeconds
	return cfg.EarthPosition.Unit * c.TowDistance * gentle(u)
end

-- The towing's camera: the close shot (CameraOffset, looking at LookOffset) until the pull-back, then
-- eased out to FollowCamera, from where it keeps looking at the towed ship going home.
function GameOverScene.closingCamera(t: any, cfg: any): (Vector3, Vector3)
	local c = cfg.Closing
	local s = time(t)
	if s < c.PullbackAtSeconds then
		return c.CameraOffset, c.LookOffset
	end
	local k = smooth((s - c.PullbackAtSeconds) / c.PullbackSeconds)
	local ship = GameOverScene.towOffset(s, cfg)
	return c.CameraOffset:Lerp(c.FollowCamera, k), c.LookOffset:Lerp(ship, k)
end

-- The bankrupt evening's first shot: from high above the ship down to the close shot (closingCamera at
-- 0) in ApproachSeconds, eased; then it stays there.
function GameOverScene.approachCamera(t: any, cfg: any): (Vector3, Vector3)
	local c = cfg.Closing
	local closePos, closeLook = GameOverScene.closingCamera(0, cfg)
	local topPos = Vector3.new(0, c.TopHeight, -c.TopBack)
	local k = smooth(math.clamp(time(t) / c.ApproachSeconds, 0, 1))
	return topPos:Lerp(closePos, k), Vector3.zero:Lerp(closeLook, k)
end

return GameOverScene
