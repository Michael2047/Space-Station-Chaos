--!strict
-- CCTV Security Monitor rules (Control Room). Pure logic, no services.

-- Facility-wide flags, written by the server (malfunction / power systems).
export type Facility = {
	Blackout: any,
}

export type DenyReason = "NoSignal" | "NoCameras" | "TooFar"

local Cctv = {}

-- Cameras go dark during a blackout. Broken server wiring only breaks the reactor dashboard.
function Cctv.isAvailable(facility: Facility): boolean
	return facility.Blackout ~= true
end

-- The client may only ask for the previous (-1) or next (1) camera.
function Cctv.isValidStep(value: any): boolean
	return value == 1 or value == -1
end

-- Wraps around both ends; a stale out-of-range index is brought back into range.
function Cctv.nextIndex(current: number, count: number, step: number): number
	assert(count >= 1, "there must be at least one camera")
	return (current - 1 + step) % count + 1
end

-- distance: studs from the player's character to the monitor, nil if there is no character.
function Cctv.canView(facility: Facility, cameraCount: number, distance: number?, range: number): (boolean, DenyReason?)
	if not Cctv.isAvailable(facility) then
		return false, "NoSignal"
	end
	if cameraCount < 1 then
		return false, "NoCameras"
	end
	if distance == nil or distance > range then
		return false, "TooFar"
	end
	return true, nil
end

-- Caption while looking through a camera, e.g. "CAM 2/4  REACTOR CORE".
function Cctv.hudText(label: any, index: any, count: any): string
	local function num(v: any): string
		return if type(v) == "number" and v == v then tostring(v) else "?"
	end
	return string.format("CAM %s/%s  %s", num(index), num(count), if type(label) == "string" then label else "")
end

-- Remembers a viewed camera; true when all `count` cameras have been seen.
function Cctv.markSeen(seen: { [number]: boolean }, index: number, count: number): boolean
	if index >= 1 and index <= count then
		seen[index] = true
	end
	for i = 1, count do
		if not seen[i] then
			return false
		end
	end
	return count >= 1
end

function Cctv.isCooldownOver(lastTime: number?, now: number, cooldown: number): boolean
	return lastTime == nil or now - lastTime >= cooldown
end

return Cctv
