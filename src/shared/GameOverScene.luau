--!strict
-- The game-over scene's timeline (pure logic, no services; the scene itself is GameOverController,
-- numbers in Config.GameOver). User's storyboard, 2026-12-02: a close-up of the station with blinking
-- warning lights; the reactor blows up (flash, shake, shockwave rings, debris, a mushroom cloud) while
-- the camera pulls back; at the wide shot the stats appear; then a loop that never jumps: the ruins
-- burn and smoke, the cloud breathes, the camera circles slowly. Without a meltdown: the same flight.
-- Bankruptcy (user, 2026-12-07) closes the station instead (Config.GameOver.Closing): the camera at the
-- gate, the windows go dark group by group, the chimney stops smoking, the warning lights go out, a
-- CLOSED sign and a chain with a padlock drop onto the gate, then the same pull-back and wide circle.
-- Positions are in the stage's own space: the station at the origin, up = +Y, its front to -Z.

local GameOverScene = {}

export type Timeline = { BlastAt: number, PullbackAt: number, WideAt: number }
export type Ring = { Visible: boolean, Radius: number, Transparency: number }
export type CloudPuff = { Target: Vector3, Size: number, Delay: number, Phase: number }
export type PuffState = { Visible: boolean, Offset: Vector3, Size: number, Heat: number }
export type SmokeState = { Offset: Vector3, Size: number, Transparency: number }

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

-- Only a meltdown blows the station up (user's choice); won / everyone dead: a quiet flight.
function GameOverScene.isExplosion(reason: any): boolean
	return reason == "Meltdown"
end

function GameOverScene.isClosing(reason: any): boolean
	return reason == "Bankrupt"
end

function GameOverScene.timeline(cfg: any): Timeline
	local blast = cfg.WarningSeconds
	local pull = blast + cfg.BlastSeconds
	return { BlastAt = blast, PullbackAt = pull, WideAt = pull + cfg.PullbackSeconds }
end

-- How long before the stats appear (the closing of a bankrupt station has its own timeline).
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

-- A piece of debris thrown from `from` with velocity v0 at the blast, t seconds later; it stays
-- where it lands (the ground is the start height).
function GameOverScene.debris(from: Vector3, v0: Vector3, t: any, cfg: any): Vector3
	local s = math.max(0, time(t))
	local land = 2 * v0.Y / cfg.Gravity -- when it is back at the start height
	local landed = v0.Y <= 0 or s >= land
	if landed then
		s = math.max(0, land)
	end
	local p = from + v0 * s + Vector3.new(0, -0.5 * cfg.Gravity * s * s, 0)
	return Vector3.new(p.X, if landed then from.Y else math.max(p.Y, from.Y), p.Z) -- exactly on the ground
end

-- The mushroom cloud's puffs: a stem going up and a wide, flat cap on top. Deterministic.
function GameOverScene.cloudPuffs(cfg: any): { CloudPuff }
	local puffs: { CloudPuff } = {}
	local stem = 8
	for i = 1, stem do
		local k = i / stem
		local sway = math.sin(i * 1.7) * 6
		table.insert(puffs, {
			Target = Vector3.new(sway, cfg.StemHeight * k * 0.85, math.cos(i * 2.3) * 6),
			Size = 34 + 10 * (1 - k),
			Delay = k * 1.2,
			Phase = i * 0.9,
		})
	end
	local capY = cfg.StemHeight
	table.insert(puffs, { Target = Vector3.new(0, capY + 18, 0), Size = 80, Delay = 1.4, Phase = 0.3 })
	for ring = 1, 2 do
		local count = if ring == 1 then 6 else 9
		local r = cfg.CapRadius * (if ring == 1 then 0.45 else 0.95)
		for i = 1, count do
			local a = 2 * math.pi * (i - 1) / count + ring * 0.4
			table.insert(puffs, {
				Target = Vector3.new(math.cos(a) * r, capY + (if ring == 1 then 22 else 0) + math.sin(i * 3.1) * 6, math.sin(a) * r),
				Size = if ring == 1 then 62 else 50,
				Delay = 1.5 + ring * 0.3 + i * 0.03,
				Phase = i * 1.3 + ring,
			})
		end
	end
	return puffs
end

-- One cloud puff at time t: rises from the ground to its place and grows (eased), hot (fire orange)
-- at first and cooling to smoke; once grown it only breathes a little, so the loop never jumps.
function GameOverScene.puff(p: CloudPuff, t: any, cfg: any): PuffState
	local since = time(t) - GameOverScene.timeline(cfg).BlastAt - p.Delay
	if since < 0 then
		return { Visible = false, Offset = Vector3.zero, Size = 0, Heat = 1 }
	end
	local k = 1 - (1 - math.clamp(since / cfg.CloudGrowSeconds, 0, 1)) ^ 2
	local start = Vector3.new(p.Target.X * 0.2, 6, p.Target.Z * 0.2)
	local breathe = 1 + 0.04 * math.sin(time(t) * 0.7 + p.Phase)
	return {
		Visible = true,
		Offset = start:Lerp(p.Target, k),
		Size = p.Size * (0.25 + 0.75 * k) * breathe,
		Heat = 1 - math.clamp(since / cfg.CloudHeatSeconds, 0, 1),
	}
end

-- The endless smoke from the ruins: one puff `age` seconds after it left; nil before or after its life.
function GameOverScene.smoke(age: any, cfg: any): SmokeState?
	if not isNumber(age) or age < 0 or age > cfg.SmokeLifeSeconds then
		return nil
	end
	local k = age / cfg.SmokeLifeSeconds
	return {
		Offset = Vector3.new(cfg.SmokeDrift * age, cfg.SmokeRise * age, 0),
		Size = cfg.SmokeStartSize + (cfg.SmokeEndSize - cfg.SmokeStartSize) * k,
		Transparency = 0.15 + 0.85 * k * k,
	}
end

-- The red warning lights: blinking twice a second; on a meltdown they are gone after the blast.
function GameOverScene.beaconOn(t: any, cfg: any, explosion: boolean): boolean
	local s = time(t)
	if explosion and s >= GameOverScene.timeline(cfg).BlastAt then
		return false
	end
	return math.floor(s * 4) % 2 == 0
end

-- ---------- the closing (bankruptcy) ----------

-- The closing's own clock: it stands at 0 while the bail-out window waits (closeAt nil: the station
-- still lit at the gate), then counts from closeAt (the shift's end) on the scene's clock.
function GameOverScene.closingTime(elapsed: number, closeAt: number?): number
	if closeAt == nil then
		return 0
	end
	return math.max(0, elapsed - closeAt)
end

-- How many of `count` window groups still glow at time t (the last group goes dark first).
function GameOverScene.windowsLit(t: any, cfg: any, count: number): number
	local c = cfg.Closing
	local s = time(t)
	if s < c.WindowsStartSeconds then
		return count
	end
	local gone = math.floor((s - c.WindowsStartSeconds) / c.WindowStepSeconds + 1e-9) + 1
	return math.max(0, count - gone)
end

-- The chimney still smokes (no new puffs after SmokeStopSeconds).
function GameOverScene.smoking(t: any, cfg: any): boolean
	return time(t) < cfg.Closing.SmokeStopSeconds
end

-- The red warning lights are out.
function GameOverScene.lightsOut(t: any, cfg: any): boolean
	return time(t) >= cfg.Closing.LightsOutSeconds
end

-- How high above its place a dropping piece (the sign, the chain) is at time t; nil before it drops.
-- Falls with gravity's ease-in, then one small bounce (never below 0), then rests at 0.
function GameOverScene.dropOffset(t: any, startAt: number, cfg: any): number?
	local c = cfg.Closing
	local since = time(t) - startAt
	if since < 0 then
		return nil
	end
	local k = since / c.DropSeconds
	if k < 1 then
		return c.DropHeight * (1 - k * k)
	end
	local b = (k - 1) / 0.5 -- the bounce lasts half a fall
	if b < 1 then
		return c.DropHeight * 0.06 * 4 * b * (1 - b)
	end
	return 0
end

-- The bankrupt evening's first shot: from high above the station down to the gate (closingCamera at
-- 0) in ApproachSeconds, eased; then it stays at the gate.
function GameOverScene.approachCamera(t: any, cfg: any, gate: Vector3?): (Vector3, Vector3)
	local c = cfg.Closing
	local closePos, closeLook = GameOverScene.closingCamera(0, cfg, gate)
	local topPos = Vector3.new(0, c.TopHeight, -c.TopBack)
	local topLook = Vector3.new(0, 0, 0)
	local k = smooth(math.clamp(time(t) / c.ApproachSeconds, 0, 1))
	return topPos:Lerp(closePos, k), topLook:Lerp(closeLook, k)
end

-- The closing's camera: at the gate (gate: its point in stage studs; nil = the station's front) until
-- the pull-back, then eased out to the same wide circle as the other endings.
function GameOverScene.closingCamera(t: any, cfg: any, gate: Vector3?): (Vector3, Vector3)
	local c = cfg.Closing
	local g = if typeof(gate) == "Vector3" then gate else Vector3.new(0, 5, -80)
	local s = time(t)
	local closePos, closeLook = g + c.CameraOffset, g + c.LookOffset
	local wideAt = c.PullbackAtSeconds + c.PullbackSeconds
	local wideYaw = cfg.WideYawDegrees + math.max(0, s - wideAt) * cfg.OrbitDegreesPerSecond
	local widePos = around(wideYaw, cfg.WideDistance, cfg.WideHeight)
	local wideLook = Vector3.new(0, cfg.WideLookHeight, 0)
	if s < c.PullbackAtSeconds then
		return closePos, closeLook
	elseif s >= wideAt then
		return widePos, wideLook
	end
	local k = smooth((s - c.PullbackAtSeconds) / c.PullbackSeconds)
	return closePos:Lerp(widePos, k), closeLook:Lerp(wideLook, k)
end

return GameOverScene
