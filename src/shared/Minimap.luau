--!strict
-- The round minimap's math (no GUI here). The plan is 2D: screen x = world X, screen y = world Z
-- (north = -Z is up before turning). The plan turns so the way the camera looks is up, around the
-- still arrow in the middle. Numbers: Config.Minimap.
--
-- Layout (sent by MinimapServer as text, read by MinimapController):
--   Levels    = { { Floors = { Rect }, Walls = { Rect } } }   index = Config.Minimap.Levels index
--   Rooms     = { { Label, X, Z, Level } }
--   Targets   = { [taskId] = Point }
--   Incidents = { { Attribute, IndexAttribute?, Fire?, Positions = { Point } } }   Fire = true: a fire
-- Rect = { X, Z (middle), W, H (studs), R (degrees, clockwise on screen) }; Point = { X, Z, Level }

local HttpService = game:GetService("HttpService")

local Minimap = {}

export type Rect = { X: number, Z: number, W: number, H: number, R: number }
export type Point = { X: number, Z: number, Level: number }
export type Room = { Label: string, X: number, Z: number, Level: number }
export type Incident = { Attribute: string, IndexAttribute: string?, Fire: boolean?, Positions: { Point } }
export type Layout = {
	Levels: { { Floors: { Rect }, Walls: { Rect } } },
	Rooms: { Room },
	Targets: { [string]: Point },
	Incidents: { Incident },
}
export type Marker = { Kind: string, Key: string, X: number, Z: number, Level: number, Fire: boolean? }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- degrees on screen (clockwise, y down) of a world direction seen from above
local function screenAngle(v: Vector3): number
	return math.deg(math.atan2(v.Z, v.X))
end

-- What a part covers seen from above: one rectangle, or strips for a wedge lying flat (its
-- triangle side up; a wedge's triangle is in its local Y-Z: tall at the back +Z, nothing at -Z).
function Minimap.footprint(cframe: CFrame, size: Vector3, isWedge: boolean, strips: number): { Rect }
	local axes = { cframe.RightVector, cframe.UpVector, cframe.LookVector }
	local sizes = { size.X, size.Y, size.Z }
	local vertical = 1
	for i = 2, 3 do
		if math.abs(axes[i].Y) > math.abs(axes[vertical].Y) then
			vertical = i
		end
	end

	if isWedge and vertical == 1 then
		local rects = {}
		local n = math.max(1, math.floor(strips))
		local h, d = size.Y / 2, size.Z / 2
		local width = size.Z / n
		local up = cframe.UpVector
		local rotation = screenAngle(up)
		for i = 1, n do
			local z = -d + (i - 0.5) * width
			local length = h * (z + d) / d -- the triangle's height at this strip
			local middle = cframe * Vector3.new(0, -h + length / 2, z)
			table.insert(rects, { X = middle.X, Z = middle.Z, W = length, H = width, R = rotation })
		end
		return rects
	end

	local a, b
	if vertical == 1 then
		a, b = 2, 3
	elseif vertical == 2 then
		a, b = 1, 3
	else
		a, b = 1, 2
	end
	local flatA = Vector3.new(axes[a].X, 0, axes[a].Z)
	local flatB = Vector3.new(axes[b].X, 0, axes[b].Z)
	return {
		{
			X = cframe.Position.X,
			Z = cframe.Position.Z,
			W = sizes[a] * flatA.Magnitude,
			H = sizes[b] * flatB.Magnitude,
			R = screenAngle(axes[a]),
		},
	}
end

-- The lowest and highest point of a (turned) box.
function Minimap.verticalRange(cframe: CFrame, size: Vector3): (number, number)
	local half = math.abs(cframe.RightVector.Y) * size.X / 2
		+ math.abs(cframe.UpVector.Y) * size.Y / 2
		+ math.abs(cframe.LookVector.Y) * size.Z / 2
	return cframe.Position.Y - half, cframe.Position.Y + half
end

-- Which level (index in levels, top first) a player at height y is on.
function Minimap.levelForY(y: number, levels: { any }): number
	if not finite(y) then
		return 1
	end
	for index, level in levels do
		if y >= level.PlayerMinY then
			return index
		end
	end
	return #levels
end

-- A wall shows on a level when it crosses the level's chest height (ProbeY).
function Minimap.wallOnLevel(minY: number, maxY: number, level: any): boolean
	return minY <= level.ProbeY and maxY >= level.ProbeY
end

-- A floor shows on a level when its top is in the level's floor heights.
function Minimap.floorOnLevel(topY: number, level: any): boolean
	return topY >= level.FloorMinY and topY <= level.FloorMaxY
end

-- The point the map is centred on: the character, or the camera while a script moves it (the
-- CCTV view puts a Scriptable camera at the watched camera). nil = nothing to show yet.
function Minimap.viewPoint(cameraType: Enum.CameraType, cameraCFrame: CFrame, rootPosition: Vector3?): Vector3?
	if cameraType == Enum.CameraType.Scriptable then
		return cameraCFrame.Position
	end
	return rootPosition
end

-- How far (degrees, clockwise) to turn the plan so the look direction points up.
function Minimap.rotationFor(look: Vector3): number
	local x, z = look.X, look.Z
	if not (finite(x) and finite(z)) or x * x + z * z < 1e-9 then
		return 0
	end
	return -math.deg(math.atan2(x, -z))
end

-- Where a world offset from the player (dx, dz studs) is on the turned plan, in pixels from the
-- middle; past the circle's radius it sits on the edge (clamped = true).
function Minimap.toScreen(dx: number, dz: number, rotation: number, scale: number, radius: number): (number, number, boolean)
	local r = math.rad(rotation)
	local c, s = math.cos(r), math.sin(r)
	local x = (dx * c - dz * s) * scale
	local y = (dx * s + dz * c) * scale
	local length = math.sqrt(x * x + y * y)
	if length > radius and length > 0 then
		return x * radius / length, y * radius / length, true
	end
	return x, y, false
end

-- The markers to show: every emergency going on (FacilityState attributes) and every task not
-- done yet that has a place. A task at an emergency's spot shows only the emergency; a fire on a
-- broken thing shows only the fire.
local function samePlace(a: { X: number, Z: number }, b: { X: number, Z: number }): boolean
	return math.abs(a.X - b.X) < 1 and math.abs(a.Z - b.Z) < 1
end

function Minimap.markers(tasks: { any }, attributes: { [string]: any }, layout: Layout): { Marker }
	local found: { Marker } = {}
	for _, incident in layout.Incidents do
		if attributes[incident.Attribute] == true then
			local index = incident.IndexAttribute and attributes[incident.IndexAttribute]
			local point = (type(index) == "number" and incident.Positions[index]) or incident.Positions[1]
			if point then
				table.insert(found, {
					Kind = "Incident",
					Key = incident.Attribute,
					X = point.X,
					Z = point.Z,
					Level = point.Level,
					Fire = if incident.Fire == true then true else nil,
				})
			end
		end
	end
	local list: { Marker } = {}
	for _, marker in found do
		local hidden = false
		if not marker.Fire then
			for _, other in found do
				if other.Fire and samePlace(other, marker) then
					hidden = true
					break
				end
			end
		end
		if not hidden then
			table.insert(list, marker)
		end
	end
	local incidents = #list
	for _, task in tasks do
		local point = type(task.Id) == "string" and layout.Targets[task.Id] or nil
		if point and task.Done ~= true then
			local taken = false
			for i = 1, incidents do
				local other = list[i]
				if samePlace(other, point) then
					taken = true
					break
				end
			end
			if not taken then
				table.insert(list, { Kind = "Task", Key = task.Id, X = point.X, Z = point.Z, Level = point.Level })
			end
		end
	end
	return list
end

-- How many emergencies are among the markers.
function Minimap.countIncidents(markers: { Marker }): number
	local count = 0
	for _, marker in markers do
		if marker.Kind == "Incident" then
			count += 1
		end
	end
	return count
end

-- How many fires are among the markers.
function Minimap.countFires(markers: { Marker }): number
	local count = 0
	for _, marker in markers do
		if marker.Fire then
			count += 1
		end
	end
	return count
end

-- The status plate's right side: "ALL SYSTEMS OK", "1 BREAKDOWN", "2 BREAKDOWNS"; a fire comes
-- first: "FIRE!", "2 FIRES".
function Minimap.statusText(incidents: number, fires: number?): string
	if finite(fires) and (fires :: number) >= 1 then
		local count = math.floor(fires :: number)
		return if count == 1 then "FIRE!" else count .. " FIRES"
	end
	if not finite(incidents) or incidents < 1 then
		return "ALL SYSTEMS OK"
	end
	local count = math.floor(incidents)
	return count .. (if count == 1 then " BREAKDOWN" else " BREAKDOWNS")
end

-- The status plate's left side: "MAP · MAIN" (the level's Name from Config.Minimap.Levels).
function Minimap.levelText(levelIndex: number, levels: { any }): string
	local level = levels[levelIndex]
	if level and type(level.Name) == "string" then
		return "MAP · " .. string.upper(level.Name)
	end
	return "MAP"
end

-- Pixels wide the status plate must be so its left text (leftWidth) and right text (rightWidth)
-- sit side by side with gap pixels between them; inside = the plate's own borders and padding.
-- Never narrower than minWidth; broken or negative text widths count as 0.
function Minimap.plateWidth(leftWidth: number, rightWidth: number, gap: number, inside: number, minWidth: number): number
	local function width(value: number): number
		return if finite(value) and value > 0 then value else 0
	end
	local needed = width(leftWidth) + width(rightWidth) + width(gap) + width(inside)
	return math.max(math.ceil(needed), width(minWidth))
end

-- The minimap's size on a phone screen `viewportHeight` pixels tall: it sits above the joystick
-- (cfg.TouchBottom from the bottom) and must stay under the folded task panel (cfg.TouchTopClear
-- from the top), so a `frameHeight` tall minimap shrinks to fit, not below cfg.TouchMinScale and
-- never bigger than 1 (broken input: 1).
function Minimap.touchScale(viewportHeight: any, frameHeight: any, cfg: any): number
	if not finite(viewportHeight) or viewportHeight <= 0 or not finite(frameHeight) or frameHeight <= 0 then
		return 1
	end
	local room = viewportHeight - cfg.TouchTopClear - cfg.TouchBottom
	return math.clamp(room / frameHeight, cfg.TouchMinScale, 1)
end

-- Degrees (clockwise, 0 = up) that turn a marker on the edge at (px, py) pixels from the middle
-- so it points out of the map.
function Minimap.edgeRotation(px: number, py: number): number
	if not (finite(px) and finite(py)) or px * px + py * py < 1e-9 then
		return 0
	end
	return math.deg(math.atan2(px, -py))
end

-- 0 at the start of a period, growing to 1 at its end, then again (broken input: 0).
function Minimap.pulse(time: number, period: number): number
	if not (finite(time) and finite(period)) or period <= 0 then
		return 0
	end
	return (time % period) / period
end

-- How red the rim is: 0 while nothing is broken; during a breakdown it glows up to 1 and back
-- once every period.
function Minimap.rimRed(time: number, period: number, broken: boolean): number
	if not broken then
		return 0
	end
	return (1 - math.cos(Minimap.pulse(time, period) * 2 * math.pi)) / 2
end

function Minimap.emptyLayout(): Layout
	return { Levels = {}, Rooms = {}, Targets = {}, Incidents = {} }
end

function Minimap.encodeLayout(layout: Layout): string
	return HttpService:JSONEncode(layout)
end

local function readPoint(value: any): Point?
	if type(value) == "table" and finite(value.X) and finite(value.Z) and finite(value.Level) then
		return { X = value.X, Z = value.Z, Level = value.Level }
	end
	return nil
end

local function readRects(value: any): { Rect }
	local rects = {}
	if type(value) ~= "table" then
		return rects
	end
	for _, r in value do
		if type(r) == "table" and finite(r.X) and finite(r.Z) and finite(r.W) and finite(r.H) and finite(r.R) then
			table.insert(rects, { X = r.X, Z = r.Z, W = r.W, H = r.H, R = r.R })
		end
	end
	return rects
end

local function list(value: any): { any }
	return if type(value) == "table" then value else {}
end

-- Reads the layout text back; anything broken is left out (never crash on bad input).
function Minimap.decodeLayout(text: any): Layout
	local layout = Minimap.emptyLayout()
	if type(text) ~= "string" then
		return layout
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
	if not ok or type(data) ~= "table" then
		return layout
	end
	for _, level in list(data.Levels) do
		if type(level) == "table" then
			table.insert(layout.Levels, { Floors = readRects(level.Floors), Walls = readRects(level.Walls) })
		end
	end
	for _, room in list(data.Rooms) do
		if type(room) == "table" and type(room.Label) == "string" then
			local point = readPoint(room)
			if point then
				table.insert(layout.Rooms, { Label = room.Label, X = point.X, Z = point.Z, Level = point.Level })
			end
		end
	end
	for id, value in list(data.Targets) do
		local point = readPoint(value)
		if type(id) == "string" and point then
			layout.Targets[id] = point
		end
	end
	for _, incident in list(data.Incidents) do
		if type(incident) == "table" and type(incident.Attribute) == "string" then
			local positions = {}
			for _, value in list(incident.Positions) do
				local point = readPoint(value)
				if point then
					table.insert(positions, point)
				end
			end
			table.insert(layout.Incidents, {
				Attribute = incident.Attribute,
				IndexAttribute = if type(incident.IndexAttribute) == "string" then incident.IndexAttribute else nil,
				Fire = if incident.Fire == true then true else nil,
				Positions = positions,
			})
		end
	end
	return layout
end

return Minimap
