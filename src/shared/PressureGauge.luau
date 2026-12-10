--!strict
-- Pressure release mini game at the basement regulator. Pure logic, no services; random rolls
-- and times are passed in. A needle swings across the gauge (0 = left, 1 = right) and back;
-- the player clicks while it is in the green zone. GaugeHits hits in a row release the pressure,
-- a miss starts over. The server keeps the session and decides every click.

export type Session = {
	Start: number, -- server time when the needle was at 0
	Zone: number, -- center of the green zone, 0..1
	Hits: number, -- hits in a row so far
	LastClick: number?, -- server time of the last accepted click
}

export type Result = "Hit" | "Miss" | "Done" | "Ignored"

local PressureGauge = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Needle position 0..1 at time `now`: 0 -> 1 in the first half of the period, back to 0 in the second.
function PressureGauge.needle(startTime: number, now: number, period: number): number
	if not isFinite(now) or not isFinite(period) or period <= 0 or now <= startTime then
		return 0
	end
	local phase = ((now - startTime) % period) / period -- 0..1
	return if phase <= 0.5 then phase * 2 else (1 - phase) * 2
end

-- Center of a green zone `width` wide that lies fully on the gauge; roll 0..1.
function PressureGauge.zoneCenter(roll: number, width: number): number
	local r = if isFinite(roll) then math.clamp(roll, 0, 1) else 0.5
	return width / 2 + r * (1 - width)
end

function PressureGauge.isHit(position: number, center: number, width: number): boolean
	return math.abs(position - center) <= width / 2 + 1e-9
end

-- The one rule for a hit at server time `time`: the needle is in the zone, which counts
-- GaugeHitTolerance wider on each side (the screen shows the needle about a frame late).
-- The server judges with it; the client uses it to show the result without waiting.
function PressureGauge.isHitAt(startTime: number, zone: number, time: number, cfg: any): boolean
	local position = PressureGauge.needle(startTime, time, cfg.GaugePeriod)
	local tolerance = cfg.GaugeHitTolerance or 0
	return PressureGauge.isHit(position, zone, cfg.GaugeZoneWidth + 2 * tolerance)
end

-- When the client says it clicked (its estimate of server time). Network delay makes it a bit
-- in the past; anything older than GaugeMaxLag, in the future or broken uses the server time.
function PressureGauge.clickTime(claimed: any, now: number, cfg: any): number
	if isFinite(claimed) and claimed <= now and claimed >= now - cfg.GaugeMaxLag then
		return claimed
	end
	return now
end

function PressureGauge.newSession(startTime: number, zone: number): Session
	return { Start = startTime, Zone = zone, Hits = 0, LastClick = nil }
end

-- One click at server time `time`. A new green zone (from `roll`) after every counted click.
function PressureGauge.click(session: Session, time: number, roll: number, cfg: any): Result
	if session.Hits >= cfg.GaugeHits then
		return "Ignored" -- already done: never release twice
	end
	if session.LastClick ~= nil and time - session.LastClick < cfg.GaugeClickCooldown then
		return "Ignored" -- spam clicking does not work
	end
	session.LastClick = time
	local hit = PressureGauge.isHitAt(session.Start, session.Zone, time, cfg)
	session.Zone = PressureGauge.zoneCenter(roll, cfg.GaugeZoneWidth)
	if not hit then
		session.Hits = 0
		return "Miss"
	end
	session.Hits += 1
	return if session.Hits >= cfg.GaugeHits then "Done" else "Hit"
end

-- Dots under the gauge: ● for every hit so far, ○ for the rest.
function PressureGauge.progressText(hits: number, needed: number): string
	local h = math.clamp(hits, 0, needed)
	local dots = {}
	for i = 1, needed do
		dots[i] = if i <= h then "●" else "○"
	end
	return table.concat(dots, " ")
end

return PressureGauge
