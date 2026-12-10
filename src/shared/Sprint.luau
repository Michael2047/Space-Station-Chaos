--!strict
-- Sprint rules shared by server and client. Pure logic, no services, so it is unit-testable.
-- A Tired player (missed bedtime) walks at the tired speed and cannot sprint.

export type MovementConfig = {
	WalkSpeed: number,
	SprintSpeed: number,
}

-- Only the fields of a Humanoid that sprinting touches (a real Humanoid fits this too).
export type HumanoidLike = {
	Health: number,
	WalkSpeed: number,
}

local Sprint = {}

local function isValidSpeed(value: any): boolean
	return type(value) == "number" and value == value and value > 0 and value ~= math.huge
end

-- Speed for the given sprint state. Bad arguments are programming errors, so they throw.
-- tiredSpeed: a speed limit (Tired, carrying something heavy); a broken value is ignored.
-- multiplier: adrenaline's boost on top of whatever speed applies (broken or <= 0 = 1).
function Sprint.getWalkSpeed(isSprinting: boolean, movement: MovementConfig, tiredSpeed: number?, multiplier: number?): number
	assert(type(isSprinting) == "boolean", "isSprinting must be a boolean")
	assert(type(movement) == "table", "movement config is required")
	assert(type(movement.WalkSpeed) == "number", "movement.WalkSpeed must be a number")
	assert(type(movement.SprintSpeed) == "number", "movement.SprintSpeed must be a number")
	local speed = if isValidSpeed(tiredSpeed)
		then tiredSpeed :: number
		elseif isSprinting then movement.SprintSpeed
		else movement.WalkSpeed
	return speed * (if isValidSpeed(multiplier) then multiplier :: number else 1)
end

-- A client may send anything over a RemoteEvent; only true/false is a valid sprint request.
function Sprint.isValidRequest(value: any): boolean
	return type(value) == "boolean"
end

-- Applies a sprint request coming from a client. Never throws on client input.
-- Returns true when the speed was changed.
function Sprint.handleRequest(
	humanoid: HumanoidLike?,
	value: any,
	movement: MovementConfig,
	tiredSpeed: number?,
	multiplier: number?
): boolean
	if not Sprint.isValidRequest(value) then
		return false
	end
	if humanoid == nil or humanoid.Health <= 0 then
		return false
	end
	humanoid.WalkSpeed = Sprint.getWalkSpeed(value, movement, tiredSpeed, multiplier)
	return true
end

-- tiredUntil: the player's TiredUntil attribute (server time), now: current server time.
function Sprint.isTired(tiredUntil: any, now: number): boolean
	return type(tiredUntil) == "number" and tiredUntil == tiredUntil and now < tiredUntil
end

return Sprint
