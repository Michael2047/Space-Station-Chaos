--!strict
-- The scenery around the station (meadow, mountains, river) is client-only decoration: each client
-- puts it into the world only while its player is outside or about to step out (Config.Scenery.Zones)
-- and takes it out again a little after they come back in. The server never holds it.
local Scenery = {}

export type Zone = { Min: Vector3, Max: Vector3 }

-- Is the point inside one of the boxes (edges count)?
function Scenery.inZone(pos: Vector3?, zones: { Zone }?): boolean
	if pos == nil or zones == nil then
		return false
	end
	for _, zone in zones do
		local lo, hi = zone.Min, zone.Max
		if pos.X >= lo.X and pos.X <= hi.X and pos.Y >= lo.Y and pos.Y <= hi.Y and pos.Z >= lo.Z and pos.Z <= hi.Z then
			return true
		end
	end
	return false
end

-- Is any of the points (body, camera) inside? nil entries are skipped.
function Scenery.anyInZone(points: { Vector3? }, zones: { Zone }?): boolean
	for _, p in pairs(points) do -- pairs, not #: a nil body (respawning) must not hide the camera
		if Scenery.inZone(p, zones) then
			return true
		end
	end
	return false
end

-- Should the scenery be in the world? Inside: yes at once. Outside: only until hideDelay seconds
-- have passed since the player was last inside (lastInsideAt; nil = never).
function Scenery.shouldShow(inside: boolean, now: number, lastInsideAt: number?, hideDelay: number): boolean
	if inside then
		return true
	end
	if lastInsideAt == nil then
		return false
	end
	return now - lastInsideAt < hideDelay
end

-- How far along its segment a river ripple is: starts at phase, moves speed studs per second and
-- wraps at length. A zero or broken length keeps it at the start.
function Scenery.rippleDistance(phase: number, time: number, length: number, speed: number): number
	if length ~= length or length <= 0 then
		return 0
	end
	return (phase + time * speed) % length
end

return Scenery
