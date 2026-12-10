--!strict
-- Intercom Microphone rules (Control Room). Pure logic, no services.
-- One microphone: one player broadcasts at a time.

export type Facility = {
	Blackout: any,
}

export type Decision = "Start" | "Stop" | "Busy" | "Unavailable" | "TooFar" | "Ignored"

local Intercom = {}

-- Speakers need electricity.
function Intercom.isAvailable(facility: Facility): boolean
	return facility.Blackout ~= true
end

-- What happens when `requester` presses the microphone while `speaker` (or nobody) is talking.
-- distance: studs from the requester's character to the microphone, nil if there is no character.
function Intercom.decideToggle(speaker: any, requester: any, facility: Facility, distance: number?, range: number): Decision
	if requester == nil then
		return "Ignored"
	end
	if speaker == requester then
		return "Stop" -- switching off is always allowed
	end
	if speaker ~= nil then
		return "Busy"
	end
	if not Intercom.isAvailable(facility) then
		return "Unavailable"
	end
	if distance == nil or distance > range then
		return "TooFar"
	end
	return "Start"
end

-- onAirSince: when the current speaker started, nil when nobody is on air.
function Intercom.hasTalkedLongEnough(onAirSince: number?, now: number, required: number): boolean
	return onAirSince ~= nil and now - onAirSince >= required
end

-- Checked repeatedly while someone is talking.
function Intercom.shouldStop(facility: Facility, distance: number?, range: number, alive: boolean): boolean
	return not alive or not Intercom.isAvailable(facility) or distance == nil or distance > range
end

return Intercom
