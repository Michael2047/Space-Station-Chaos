--!nocheck
-- Z-fighting detector for Roblox Studio.
-- Run through the Roblox Studio MCP tool execute_luau (datamodel_type "Edit").
-- Finds pairs of visible faces that lie in the same plane, face the same way and overlap:
-- that is exactly what flickers in game (z-fighting).
--
-- Settings: TARGET is what you just built/changed. It is compared against EVERY part in
-- workspace, so z-fighting with old geometry (floors, walls) is found too.

-- one instance or a list, e.g. { workspace.NuclearBase.Rooms.CoolingSystem, workspace.Ground }
local TARGET = workspace
local PLANE_EPS = 0.02 -- faces closer than this along the normal count as coplanar
local MIN_OVERLAP = 0.05 -- min overlap (studs) along each in-plane axis to report
local MAX_REPORT = 80
local CELL = 16

local function isBlock(p)
	return p:IsA("Part") and p.Shape == Enum.PartType.Block
end
local function isCyl(p)
	return p:IsA("Part") and p.Shape == Enum.PartType.Cylinder
end
local function visible(p)
	if p.Transparency >= 1 or p:IsA("Terrain") then
		return false
	end
	local m = p:FindFirstAncestorWhichIsA("Model")
	return not (m and m:FindFirstChildOfClass("Humanoid")) -- ignore player characters in Play mode
end

-- faces of a part: {n = normal, c = center, u, hu, v, hv, approx}
local function faces(p)
	local cf, s = p.CFrame, p.Size
	local ax = { cf.RightVector, cf.UpVector, -cf.LookVector }
	local h = { s.X / 2, s.Y / 2, s.Z / 2 }
	local list = {}
	if isBlock(p) then
		for i = 1, 3 do
			local j, k = i % 3 + 1, (i + 1) % 3 + 1
			for _, sg in { 1, -1 } do
				local n = ax[i] * sg
				table.insert(list, { n = n, c = cf.Position + n * h[i], u = ax[j], hu = h[j], v = ax[k], hv = h[k] })
			end
		end
	elseif isCyl(p) then
		-- end caps only (local X axis), approximated by the cap's bounding square
		local r = math.min(h[2], h[3])
		for _, sg in { 1, -1 } do
			local n = ax[1] * sg
			table.insert(list, { n = n, c = cf.Position + n * h[1], u = ax[2], hu = r, v = ax[3], hv = r, approx = true })
		end
	end
	return list
end

local function aabb(p)
	local cf, s = p.CFrame, p.Size / 2
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local e = Vector3.new(
		math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z,
		math.abs(r.Y) * s.X + math.abs(u.Y) * s.Y + math.abs(l.Y) * s.Z,
		math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z
	)
	return cf.Position - e, cf.Position + e
end

local function inside(p, pt)
	if not (isBlock(p) and visible(p)) then
		return false
	end
	local l = p.CFrame:PointToObjectSpace(pt)
	local h = p.Size / 2
	return math.abs(l.X) < h.X - 1e-3 and math.abs(l.Y) < h.Y - 1e-3 and math.abs(l.Z) < h.Z - 1e-3
end

-- spatial grid over all visible parts in workspace
local all, grid = {}, {}
local skipped = 0
for _, d in workspace:GetDescendants() do
	if d:IsA("BasePart") and visible(d) then
		if isBlock(d) or isCyl(d) then
			table.insert(all, d)
		else
			skipped += 1
		end
	end
end
local idx, box = {}, {}
for i, p in all do
	idx[p] = i
	local mn, mx = aabb(p)
	box[p] = { mn, mx }
	for x = math.floor(mn.X / CELL), math.floor(mx.X / CELL) do
		for y = math.floor(mn.Y / CELL), math.floor(mx.Y / CELL) do
			for z = math.floor(mn.Z / CELL), math.floor(mx.Z / CELL) do
				local key = x .. "," .. y .. "," .. z
				grid[key] = grid[key] or {}
				table.insert(grid[key], p)
			end
		end
	end
end
local function near(p, pad)
	local mn, mx = box[p][1] - Vector3.one * pad, box[p][2] + Vector3.one * pad
	local seen, out = {}, {}
	for x = math.floor(mn.X / CELL), math.floor(mx.X / CELL) do
		for y = math.floor(mn.Y / CELL), math.floor(mx.Y / CELL) do
			for z = math.floor(mn.Z / CELL), math.floor(mx.Z / CELL) do
				for _, q in grid[x .. "," .. y .. "," .. z] or {} do
					if not seen[q] then
						seen[q] = true
						local a, b = box[q][1], box[q][2]
						if a.X <= mx.X and b.X >= mn.X and a.Y <= mx.Y and b.Y >= mn.Y and a.Z <= mx.Z and b.Z >= mn.Z then
							table.insert(out, q)
						end
					end
				end
			end
		end
	end
	return out
end

local function proj(f, a)
	return f.c:Dot(a), math.abs(f.u:Dot(a)) * f.hu + math.abs(f.v:Dot(a)) * f.hv
end

-- returns overlap center (Vector3) and sizes along f1.u / f1.v, or nil
local function overlap(f1, f2)
	if f1.n:Dot(f2.n) < 0.999 or math.abs(f1.n:Dot(f2.c - f1.c)) > PLANE_EPS then
		return nil
	end
	for _, a in { f1.u, f1.v, f2.u, f2.v } do
		local c1, r1 = proj(f1, a)
		local c2, r2 = proj(f2, a)
		if math.min(c1 + r1, c2 + r2) - math.max(c1 - r1, c2 - r2) < MIN_OVERLAP then
			return nil
		end
	end
	local center, sizes = f1.c, {}
	for _, a in { f1.u, f1.v } do
		local c1, r1 = proj(f1, a)
		local c2, r2 = proj(f2, a)
		local lo, hi = math.max(c1 - r1, c2 - r2), math.min(c1 + r1, c2 + r2)
		center += a * ((lo + hi) / 2 - c1)
		table.insert(sizes, { a = a, half = (hi - lo) / 2 })
	end
	return center, sizes
end

local function hidden(pt, sizes, n, p1, p2)
	-- hidden only if every sample point just in front of the face is buried in a third part
	local samples = { pt }
	for _, sx in { -0.8, 0.8 } do
		for _, sy in { -0.8, 0.8 } do
			table.insert(samples, pt + sizes[1].a * sizes[1].half * sx + sizes[2].a * sizes[2].half * sy)
		end
	end
	for _, s in samples do
		local q = s + n * 0.05
		local buried = false
		for _, o in near(p1, 0.1) do
			if o ~= p1 and o ~= p2 and inside(o, q) then
				buried = true
				break
			end
		end
		if not buried then
			return false
		end
	end
	return true
end

local function name(p)
	return (p:GetFullName():gsub("^Workspace%.", ""))
end
local function faceName(p, n)
	local l = p.CFrame:VectorToObjectSpace(n)
	if math.abs(l.X) > 0.9 then
		return l.X > 0 and "Right" or "Left"
	elseif math.abs(l.Y) > 0.9 then
		return l.Y > 0 and "Top" or "Bottom"
	end
	return l.Z > 0 and "Back" or "Front"
end

local targets, isTarget = {}, {}
for _, root in (typeof(TARGET) == "table" and TARGET or { TARGET }) do
	local list = root:GetDescendants()
	table.insert(list, root)
	for _, d in list do
		if idx[d] and not isTarget[d] then
			isTarget[d] = true
			table.insert(targets, d)
		end
	end
end

local report, done, n = {}, {}, 0
for ti, p in targets do
	local fp = faces(p)
	for _, q in near(p, PLANE_EPS) do
		if q ~= p then
			local key = math.min(idx[p], idx[q]) .. ":" .. math.max(idx[p], idx[q])
			if not done[key] then
				done[key] = true
				for _, f1 in fp do
					for _, f2 in faces(q) do
						local pt, sizes = overlap(f1, f2)
						if pt and not hidden(pt, sizes, f1.n, p, q) then
							n += 1
							if #report < MAX_REPORT then
								table.insert(report, string.format(
									"%s.%s <-> %s.%s  at (%.1f, %.1f, %.1f) ~%.1fx%.1f%s",
									name(p), faceName(p, f1.n), name(q), faceName(q, f2.n),
									pt.X, pt.Y, pt.Z, sizes[1].half * 2, sizes[2].half * 2,
									(f1.approx or f2.approx) and " (cylinder cap, approx)" or ""
								))
							end
						end
					end
				end
			end
		end
	end
	-- coaxial cylinders of equal radius overlapping along the axis: their sides z-fight
	if isCyl(p) then
		for _, q in near(p, PLANE_EPS) do
			if q ~= p and isCyl(q) and (isTarget[q] == nil or idx[p] < idx[q]) then
				local a1, a2 = p.CFrame.RightVector, q.CFrame.RightVector
				local r1, r2 = math.min(p.Size.Y, p.Size.Z) / 2, math.min(q.Size.Y, q.Size.Z) / 2
				local d = q.Position - p.Position
				local off = d - a1 * d:Dot(a1)
				if math.abs(a1:Dot(a2)) > 0.999 and off.Magnitude < PLANE_EPS and math.abs(r1 - r2) < PLANE_EPS then
					local t = d:Dot(a1)
					local ov = math.min(p.Size.X / 2, t + q.Size.X / 2) - math.max(-p.Size.X / 2, t - q.Size.X / 2)
					if ov > MIN_OVERLAP then
						n += 1
						table.insert(report, string.format("%s <-> %s  coaxial cylinder sides overlap %.1f", name(p), name(q), ov))
					end
				end
			end
		end
	end
	if ti % 150 == 0 then
		task.wait()
	end
end

table.insert(report, 1, string.format(
	"Z-FIGHT CHECK: %d target parts, %d problems%s, %d non-block/cylinder parts not checked",
	#targets, n, n > MAX_REPORT and (" (showing " .. MAX_REPORT .. ")") or "", skipped
))
return table.concat(report, "\n")
