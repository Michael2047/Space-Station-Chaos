--!strict
-- Fire rules: when a breakdown starts a fire, putting it out with an extinguisher, burns.
-- Pure logic, no services; numbers and the systems that can burn: Config.Fire.
--
-- A fire's strength is the seconds of powder still needed to put it out (PutOutSeconds when
-- full). Sprayed, it goes down by the time sprayed; left alone it grows back by RegrowPerSecond
-- up to full. At 0 it is out for good.

local Difficulty = require(script.Parent.Difficulty)

local Fire = {}

export type System = { Id: string, Fault: string?, IndexAttribute: string?, Targets: { string }, Room: string? }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Chance that a breakdown on this day starts a fire: the tier of difficulty's Fire (cfg.Difficulty:
-- Config.Difficulty, a step every few days). A broken day number counts as day 1.
function Fire.chance(day: any, cfg: any): number
	return Difficulty.tier(day, cfg.Difficulty).Fire
end

-- roll: a random number 0..1.
function Fire.shouldIgnite(day: any, roll: any, cfg: any): boolean
	return isFinite(roll) and roll < Fire.chance(day, cfg)
end

-- Strength after dt seconds, sprayed or left alone.
function Fire.step(strength: any, sprayed: boolean, dt: any, cfg: any): number
	local s = if isFinite(strength) then math.clamp(strength, 0, cfg.PutOutSeconds) else 0
	if s <= 0 or not isFinite(dt) or dt <= 0 then
		return s
	end
	if sprayed then
		return math.max(0, s - dt)
	end
	return math.min(cfg.PutOutSeconds, s + cfg.RegrowPerSecond * dt)
end

function Fire.isOut(strength: any): boolean
	return not isFinite(strength) or strength <= 0
end

-- 0..1: how big the flames are (1 = full strength).
function Fire.intensity(strength: any, cfg: any): number
	if not isFinite(strength) then
		return 0
	end
	return math.clamp(strength / cfg.PutOutSeconds, 0, 1)
end

-- Distance from a point to a (turned) box; 0 inside it.
function Fire.boxDistance(point: Vector3, cframe: CFrame, size: Vector3): number
	local p = cframe:PointToObjectSpace(point)
	local half = size / 2
	local dx = math.max(math.abs(p.X) - half.X, 0)
	local dy = math.max(math.abs(p.Y) - half.Y, 0)
	local dz = math.max(math.abs(p.Z) - half.Z, 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Standing this close to the burning thing hurts.
function Fire.burns(point: Vector3, cframe: CFrame, size: Vector3, cfg: any): boolean
	return Fire.boxDistance(point, cframe, size) <= cfg.BurnRange
end

function Fire.damage(dt: any, cfg: any): number
	if not isFinite(dt) or dt <= 0 then
		return 0
	end
	return cfg.DamagePerSecond * dt
end

-- Does the powder (from the nozzle to where it ends) pass within SprayMargin of the fire's box?
-- Checked every half stud along the spray (it is at most a dozen studs long).
function Fire.sprayHits(from: Vector3, to: Vector3, cframe: CFrame, size: Vector3, cfg: any): boolean
	local length = (to - from).Magnitude
	local steps = math.max(1, math.ceil(length / 0.5))
	for i = 0, steps do
		local point = from:Lerp(to, i / steps)
		if Fire.boxDistance(point, cframe, size) <= cfg.SprayMargin then
			return true
		end
	end
	return false
end

-- Which map object burns: the broken one (its number in the system's IndexAttribute), else the first.
function Fire.targetPath(system: System, index: any): string?
	local targets = system.Targets
	if type(index) == "number" and targets[index] then
		return targets[index]
	end
	return targets[1]
end

-- FacilityState attributes: Fire_<Id> = true while it burns, FireAt_<Id> = which target burns.
function Fire.attribute(id: string): string
	return "Fire_" .. id
end

function Fire.indexAttribute(id: string): string
	return "FireAt_" .. id
end

-- The alarm everyone sees when a fire starts.
function Fire.alertText(system: any): string
	local room = type(system) == "table" and system.Room
	if type(room) == "string" then
		return "FIRE in the " .. room .. "! Grab a fire extinguisher"
	end
	return "FIRE on the station! Grab a fire extinguisher"
end

-- Making a fire hard to miss (FireController, ReactorAlarmController) -----------------------

-- True while any system's fire burns (FacilityState attributes).
function Fire.anyBurning(attributes: { [string]: any }, systems: { System }): boolean
	for _, system in systems do
		if attributes[Fire.attribute(system.Id)] == true then
			return true
		end
	end
	return false
end

-- The rooms with a fire, each once, in the systems' order.
function Fire.burningRooms(attributes: { [string]: any }, systems: { System }): { string }
	local rooms: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, system in systems do
		local room = system.Room
		if attributes[Fire.attribute(system.Id)] == true and type(room) == "string" and not seen[room] then
			seen[room] = true
			table.insert(rooms, room)
		end
	end
	return rooms
end

-- The banner at the top of the screen: "FIRE: SERVER ROOM"; "" without a fire.
function Fire.bannerText(rooms: { string }): string
	if #rooms == 0 then
		return ""
	end
	return "FIRE: " .. string.upper(table.concat(rooms, ", "))
end

-- 0..1: how hot it is this far from a fire's box. 1 where it burns you (BurnRange), 0 from
-- NearRange on: the orange screen edges.
function Fire.heat(distance: any, cfg: any): number
	if not isFinite(distance) then
		return 0
	end
	if distance <= cfg.BurnRange then
		return 1
	end
	return math.clamp((cfg.NearRange - distance) / (cfg.NearRange - cfg.BurnRange), 0, 1)
end

-- How the station's lamps look: "Alarm" (reactor, red), "Fire" (orange) or nil (their own look).
-- In a power cut the server sets the lamps itself, so nil.
function Fire.lampMode(alarm: boolean, blackout: boolean, fire: boolean): string?
	if blackout then
		return nil
	end
	if alarm then
		return "Alarm"
	end
	if fire then
		return "Fire"
	end
	return nil
end

return Fire
