--!strict
-- Where the glowing arrows of the training shift go along a path (PathfindingService waypoints).
-- Pure math; TutorialServer finds the path, TutorialController draws the arrows.

local TutorialPath = {}

-- One arrow every `spacing` studs along the polyline (the first half a spacing in), `lift` studs
-- above it, each looking the way to go. At most maxArrows (default 200).
function TutorialPath.arrowCFrames(points: { Vector3 }, spacing: number, lift: number, maxArrows: number?): { CFrame }
	local result = {}
	if #points < 2 or not (spacing > 0) then
		return result
	end
	local limit = maxArrows or 200
	local nextAt = spacing / 2 -- distance along the path of the next arrow
	local walked = 0
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local segment = b - a
		local length = segment.Magnitude
		if length > 1e-6 then
			local dir = segment.Unit
			while nextAt <= walked + length + 1e-6 do
				local pos = a + dir * (nextAt - walked) + Vector3.new(0, lift, 0)
				table.insert(result, CFrame.lookAt(pos, pos + dir))
				if #result >= limit then
					return result
				end
				nextAt += spacing
			end
			walked += length
		end
	end
	return result
end

-- Only a found path counts, or the way to the closest spot it can reach: never a straight line
-- through walls.
function TutorialPath.isUsable(status: Enum.PathStatus?): boolean
	return status == Enum.PathStatus.Success or status == Enum.PathStatus.ClosestNoPath
end

-- Where to walk to: the target itself, then 4 spots at each of `distances` studs around it, nearest
-- first (a target inside a part, like a monitor on a desk or a breaker in a wall, can't be a path's
-- end). TutorialServer.findPath drops each spot onto the floor below it.
function TutorialPath.endCandidates(target: Vector3, distances: { number }): { Vector3 }
	local result = { target }
	for _, d in distances do
		table.insert(result, target + Vector3.new(d, 0, 0))
		table.insert(result, target + Vector3.new(-d, 0, 0))
		table.insert(result, target + Vector3.new(0, 0, d))
		table.insert(result, target + Vector3.new(0, 0, -d))
	end
	return result
end

-- Arrows that are not inside a wall (a path may shave a wall's end by a few tenths of a stud).
function TutorialPath.dropBlocked(cframes: { CFrame }, isBlocked: (Vector3) -> boolean): { CFrame }
	local kept = {}
	for _, cf in cframes do
		if not isBlocked(cf.Position) then
			table.insert(kept, cf)
		end
	end
	return kept
end

-- A new path is needed for a new target, when the player walked `distance` studs off the point the
-- old path started from, or when the last try found none (found == false: the navmesh may not have
-- been ready right after spawning; the caller tries at most every RepathSeconds).
function TutorialPath.needsNewPath(oldStart: Vector3?, oldTarget: Vector3?, now: Vector3, target: Vector3, distance: number, found: boolean?): boolean
	if oldStart == nil or oldTarget == nil or found == false then
		return true
	end
	if (oldTarget - target).Magnitude > 0.5 then
		return true
	end
	return (now - oldStart).Magnitude >= distance
end

return TutorialPath
