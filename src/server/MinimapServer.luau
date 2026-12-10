--!strict
-- The minimap's plan, made on the server: players' clients only have the parts near them
-- (StreamingEnabled), so the server measures the floors and walls of the whole map once, plus
-- room names and where tasks and emergencies are, and puts it as text in
-- ReplicatedStorage.MinimapLayout (a StringValue). MinimapController draws it.
-- What to measure: Config.Minimap (Sources, Levels, Rooms, TaskTargets, Incidents).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Minimap = require(ReplicatedStorage.Shared.Minimap)

local MinimapServer = {}

-- The instance at a dotted path under root ("Rooms.Galley.Props.Panel"), nil if missing.
function MinimapServer.resolve(root: Instance?, path: string): Instance?
	local current = root
	for name in path:gmatch("[^%.]+") do
		if current == nil then
			return nil
		end
		current = current:FindFirstChild(name)
	end
	return current
end

-- Where a part or a model is.
function MinimapServer.positionOf(instance: Instance?): Vector3?
	if instance == nil then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance.Position
	end
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function round(value: number): number
	return math.round(value * 100) / 100
end

local function roundRect(rect: Minimap.Rect): Minimap.Rect
	return { X = round(rect.X), Z = round(rect.Z), W = round(rect.W), H = round(rect.H), R = round(rect.R) }
end

-- the parts of one source: the instance itself if it is a part, else its (direct or all) parts
local function partsOf(source: Instance, recursive: boolean): { BasePart }
	local parts = {}
	if source:IsA("BasePart") then
		table.insert(parts, source)
		return parts
	end
	for _, child in (if recursive then source:GetDescendants() else source:GetChildren()) do
		if child:IsA("BasePart") then
			table.insert(parts, child)
		end
	end
	return parts
end

local function levelOfPoint(position: Vector3, levels: { any }): number
	return Minimap.levelForY(position.Y, levels)
end

local function point(position: Vector3, levels: { any }): Minimap.Point
	return { X = round(position.X), Z = round(position.Z), Level = levelOfPoint(position, levels) }
end

-- Measures the map under base (Workspace.Ship) into a layout.
function MinimapServer.collect(base: Instance, cfg: any): Minimap.Layout
	local layout = Minimap.emptyLayout()
	for _ in cfg.Levels do
		table.insert(layout.Levels, { Floors = {}, Walls = {} })
	end

	local seen: { [BasePart]: boolean } = {}
	for _, source in cfg.Sources do
		local instance = MinimapServer.resolve(base, source.Path)
		if instance then
			for _, part in partsOf(instance, source.Recursive) do
				if not seen[part] and part.Transparency < 1 then
					seen[part] = true
					local lo, hi = Minimap.verticalRange(part.CFrame, part.Size)
					local flat = hi - lo <= cfg.FloorMaxThickness
					local rects = Minimap.footprint(part.CFrame, part.Size, part:IsA("WedgePart"), cfg.WedgeStrips)
					for index, level in cfg.Levels do
						local on = if flat then Minimap.floorOnLevel(hi, level) else Minimap.wallOnLevel(lo, hi, level)
						if on then
							local into = if flat then layout.Levels[index].Floors else layout.Levels[index].Walls
							for _, rect in rects do
								table.insert(into, roundRect(rect))
							end
						end
					end
				end
			end
		end
	end

	-- room names in the middle of the room's parts
	for _, room in cfg.Rooms do
		local instance = MinimapServer.resolve(base, room.Path)
		local min, max
		if instance then
			for _, part in partsOf(instance, true) do
				local half = part.Size / 2
				local lo, hi = part.Position - half, part.Position + half
				min = if min then min:Min(lo) else lo
				max = if max then max:Max(hi) else hi
			end
		end
		if min and max then
			local middle = (min + max) / 2
			table.insert(layout.Rooms, { Label = room.Label, X = round(middle.X), Z = round(middle.Z), Level = room.Level })
		end
	end

	for id, path in cfg.TaskTargets do
		local position = MinimapServer.positionOf(MinimapServer.resolve(base, path))
		if position then
			layout.Targets[id] = point(position, cfg.Levels)
		end
	end

	for _, incident in cfg.Incidents do
		local positions = {}
		for _, path in incident.Targets do
			local position = MinimapServer.positionOf(MinimapServer.resolve(base, path))
			if position then
				table.insert(positions, point(position, cfg.Levels))
			end
		end
		table.insert(layout.Incidents, {
			Attribute = incident.Attribute,
			IndexAttribute = incident.IndexAttribute,
			Fire = if incident.Fire == true then true else nil,
			Positions = positions,
		})
	end
	return layout
end

function MinimapServer.start()
	local cfg = Config.Minimap
	local value = Instance.new("StringValue")
	value.Name = "MinimapLayout"
	local base = workspace:WaitForChild("Ship", 10)
	if base then
		local layout = MinimapServer.collect(base, cfg)
		value.Value = Minimap.encodeLayout(layout)
	else
		warn("[Minimap] no Workspace.Ship: the minimap is empty")
		value.Value = Minimap.encodeLayout(Minimap.emptyLayout())
	end
	value.Parent = ReplicatedStorage
end

return MinimapServer
