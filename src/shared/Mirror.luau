--!strict
-- The washroom mirror's fake reflection (pure functions, no services). Roblox has no real
-- reflections, so the client copies the room and the players into a ViewportFrame on the mirror's
-- face, reflected through the mirror's plane, and looks at them from the player's eye. A plane is a
-- CFrame on the mirror's front face whose LookVector points out of the mirror. Numbers: Config.Mirror.

local Mirror = {}

-- The plane of a mirror part: its front (-Z) face, looking out of it.
function Mirror.planeOf(part: BasePart): CFrame
	return part.CFrame * CFrame.new(0, 0, -part.Size.Z / 2)
end

-- The point as far behind the mirror as it is in front.
function Mirror.reflectPoint(plane: CFrame, point: Vector3): Vector3
	local n = plane.LookVector
	return point - 2 * (point - plane.Position):Dot(n) * n
end

local function reflectVector(plane: CFrame, v: Vector3): Vector3
	local n = plane.LookVector
	return v - 2 * v:Dot(n) * n
end

-- A part's CFrame reflected. A true mirror image is left-handed, which a CFrame can't hold, so the
-- X axis is turned back: a block, cylinder (along X) or ball still covers exactly its mirrored space;
-- an uneven mesh shows unmirrored, which nobody notices in a small mirror.
function Mirror.reflectCFrame(plane: CFrame, cf: CFrame): CFrame
	local x = -reflectVector(plane, cf.XVector)
	local y = reflectVector(plane, cf.YVector)
	local z = reflectVector(plane, cf.ZVector)
	return CFrame.fromMatrix(Mirror.reflectPoint(plane, cf.Position), x, y, z)
end

-- Is a point something the mirror shows: in front of it, within Range, within HalfWidth sideways
-- and HalfHeight up or down?
function Mirror.shows(plane: CFrame, point: Vector3, cfg: any): boolean
	local p = plane:PointToObjectSpace(point)
	local ahead = -p.Z -- the LookVector is the object's -Z
	return ahead > 0 and ahead <= cfg.Range and math.abs(p.X) <= cfg.HalfWidth and math.abs(p.Y) <= cfg.HalfHeight
end

-- Does a part (its CFrame and size) reach the space the mirror shows? Its corners in the mirror's
-- space make a box; it shows when that box meets the region in front of the mirror (Range ahead,
-- HalfWidth sideways, HalfHeight up or down). Long walls and floors count even if their centre is away.
function Mirror.showsBox(plane: CFrame, cf: CFrame, size: Vector3, cfg: any): boolean
	local h = size / 2
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local p = plane:PointToObjectSpace(cf:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)))
				lo, hi = lo:Min(p), hi:Max(p)
			end
		end
	end
	-- something thin on the mirror's own wall (the frame, a stripe) would cover the mirror from
	-- inside: left out. Walls, floors and ceilings that only end at that wall are long and stay.
	if lo.Z < 0 and hi.Z > 0 and hi.Z - lo.Z < cfg.WallDepth then
		return false
	end
	-- ahead of the mirror is the plane's -Z
	return hi.X >= -cfg.HalfWidth and lo.X <= cfg.HalfWidth and hi.Y >= -cfg.HalfHeight and lo.Y <= cfg.HalfHeight
		and lo.Z < 0 and hi.Z >= -cfg.Range
end

-- The reflection camera: at the eye, looking at the mirror's centre, with a field of view (degrees)
-- that fits the mirror's height at that distance (at most MaxFov); nil from behind the mirror.
function Mirror.camera(plane: CFrame, eye: Vector3, height: number, cfg: any): (CFrame?, number?)
	local ahead = (eye - plane.Position):Dot(plane.LookVector)
	if ahead <= 0 then
		return nil, nil
	end
	local distance = (eye - plane.Position).Magnitude
	local fov = math.deg(2 * math.atan((height / 2) / math.max(distance, 1e-3)))
	return CFrame.lookAt(eye, plane.Position), math.min(fov, cfg.MaxFov)
end

return Mirror
