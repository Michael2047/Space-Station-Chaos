--!strict
-- The slip animation (puddles, banana peels), played on the client by EffectController with
-- Config.Trip. The body tips backwards around its feet onto its back (faster and faster, like a
-- real fall) while the feet slide forward (slowing down); it never slides into a wall in front, and
-- slides a bit further when a wall behind would be in the way of the falling body. Then the lying
-- body glides on along the floor, slowing down (Config.Trip.GlideDistance), but not into a wall,
-- up a step or off the floor's edge. Getting up is the same motion backwards, on the feet where
-- the glide ended.
local TripFall = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- How far the feet slide: the trip's slide speed over half the fall (they slow down to a stop).
function TripFall.slideFor(slideSpeed: number, cfg: any): number
	if not isFinite(slideSpeed) or slideSpeed <= 0 then
		return 0
	end
	return slideSpeed * cfg.FallSeconds / 2
end

-- The slide to use. forwardFree / backFree: free room in front of the feet / behind them (nil:
-- nothing in the way); reach: how far the lying body reaches behind the feet; padding: room kept
-- to walls. Never through the wall in front, even if the body then touches the one behind.
function TripFall.planSlide(want: number, forwardFree: number?, backFree: number?, reach: number, padding: number): number
	local forwardMax = if forwardFree ~= nil then math.max(0, forwardFree - padding) else math.huge
	local slide = math.min(math.max(want, 0), forwardMax)
	if backFree ~= nil then
		local needed = reach + padding - backFree
		slide = math.max(slide, math.min(needed, forwardMax))
	end
	return math.max(slide, 0)
end

-- How far the lying body has glided `t` seconds after landing: fast at first, slowing to a stop at
-- `distance` after GlideSeconds. Broken input glides nowhere.
function TripFall.glideOffset(t: any, distance: any, cfg: any): number
	if not isFinite(t) or t <= 0 or not isFinite(distance) or distance <= 0 then
		return 0
	end
	local a = math.clamp(t / cfg.GlideSeconds, 0, 1)
	return distance * (1 - (1 - a) * (1 - a))
end

-- The glide to use after the fall slid `slide`: never closer than `padding` to the wall in front.
-- forwardFree: free room ahead of where the feet stood (nil: nothing in the way).
function TripFall.planGlide(want: number, slide: number, forwardFree: number?, padding: number): number
	local glide = math.max(want, 0)
	if forwardFree ~= nil then
		glide = math.min(glide, forwardFree - padding - slide)
	end
	return math.max(glide, 0)
end

-- How far ahead the floor stays level: heights[i] is the floor (i - 1) * FloorStep ahead (nil: no
-- floor there), floorY the floor the body lies on. Stops at the last level sample before a step, a
-- drop or a hole.
function TripFall.levelRun(heights: { number? }, floorY: number, cfg: any): number
	local run = 0
	for i = 1, #heights do
		local h = heights[i]
		if h == nil or math.abs(h - floorY) > cfg.FloorTolerance then
			break
		end
		run = (i - 1) * cfg.FloorStep
	end
	return run
end

-- The facing on the floor plane (unit); straight up or down falls back to -Z.
function TripFall.flatForward(look: Vector3): Vector3
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-4 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

-- The root part during the fall. feet: the floor point under the standing body; forward: flat unit
-- facing; slide: how far the feet slide; rootHeight: the standing root above the feet; lift: the lying
-- root above the floor (half the torso's depth); alpha 0 = standing .. 1 = lying on the back.
function TripFall.rootCFrame(feet: Vector3, forward: Vector3, slide: number, rootHeight: number, lift: number, alpha: number): CFrame
	local a = math.clamp(alpha, 0, 1)
	local tilt = (math.pi / 2) * a * a -- tips over faster and faster
	local slid = slide * (1 - (1 - a) * (1 - a)) -- the feet slow down
	local foot = feet + forward * slid
	local position = foot
		+ Vector3.new(0, rootHeight * math.cos(tilt) + lift * math.sin(tilt), 0)
		- forward * (rootHeight * math.sin(tilt))
	local upright = CFrame.lookAt(Vector3.zero, forward)
	return CFrame.new(position) * upright * CFrame.Angles(tilt, 0, 0)
end

-- The root part while getting up from lying with its feet at `feet`: beta 0 = lying .. 1 = standing.
function TripFall.getUpCFrame(feet: Vector3, forward: Vector3, rootHeight: number, lift: number, beta: number): CFrame
	return TripFall.rootCFrame(feet, forward, 0, rootHeight, lift, 1 - math.clamp(beta, 0, 1))
end

return TripFall
