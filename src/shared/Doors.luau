-- Room doors (DoorServer): where a door's leaf is when open or closed, how long it moves, the prompt.
-- Kinds (Config.Doors.Kinds): Hinge swings on the leaf's local -X edge out to its -Z side; Shutter (the
-- storage roller shutter) and Blast (the reactor blast doors) slide straight up, Keep studs left below.
local Doors = {}

function Doors.promptText(open: boolean): string
	return if open then "Close" else "Open"
end

function Doors.leafCFrame(closed: CFrame, size: Vector3, kind: string, open: boolean, cfg: any): CFrame
	local k = cfg.Kinds[kind]
	if not open or not k then
		return closed
	end
	if kind == "Hinge" then
		local half = size.X / 2
		return closed * CFrame.new(-half, 0, 0) * CFrame.Angles(0, math.rad(k.OpenAngle), 0) * CFrame.new(half, 0, 0)
	end
	return closed + Vector3.new(0, size.Y - k.Keep, 0)
end

function Doors.moveSeconds(kind: string, cfg: any): number
	local k = cfg.Kinds[kind]
	return if k then k.Seconds else 0
end

-- The server's reach check: distance nil (no living character) or NaN never reaches.
function Doors.inReach(distance: number?, range: number): boolean
	return distance ~= nil and distance == distance and distance <= range
end

-- automatic doors -----------------------------------------------------------------------------------

function Doors.isAuto(kind: string, cfg: any): boolean
	local k = cfg.Kinds[kind]
	return k ~= nil and k.Auto == true
end

function Doors.anyoneNear(positions: { Vector3 }, centre: Vector3, range: number): boolean
	for _, p in positions do
		if (p - centre).Magnitude <= range then
			return true
		end
	end
	return false
end

-- Whether an automatic door should be open now: while someone is near; once nobody is, an open door
-- stays open until AutoCloseSeconds after lastNear (when someone was last near).
function Doors.autoOpen(open: boolean, near: boolean, lastNear: number, now: number, cfg: any): boolean
	if near then
		return true
	end
	return open and now - lastNear < cfg.AutoCloseSeconds
end

-- Where a hinged door's E prompt sits on the leaf: by the handle (the leaf's +X edge, the hinge is -X).
function Doors.handleOffset(size: Vector3): Vector3
	return Vector3.new(size.X / 2 - 0.45, -0.3, 0)
end

-- A press counts only when the last move is over.
function Doors.canToggle(busyUntil: number?, now: number): boolean
	return busyUntil == nil or now >= busyUntil
end

return Doors
