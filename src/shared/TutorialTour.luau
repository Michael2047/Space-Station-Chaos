--!strict
-- The screen math of the training's HUD tour (user, 2026-12-07; the steps: Config.Tutorial.Steps
-- with Areas, rules: Shared.Tutorial). A tour step lights up parts of the HUD: the rest of the screen
-- gets a dark see-through layer (Roblox can't blur UI, so no blur: user's choice), the lit part a
-- yellow frame, and the text window sits next to it. Pure logic, no instances.
-- Rects are { X, Y, W, H } in screen pixels, (0, 0) = the top-left corner of the whole screen.

export type Rect = { X: number, Y: number, W: number, H: number }

local TutorialTour = {}

local function rect(x: number, y: number, w: number, h: number): Rect
	return { X = x, Y = y, W = w, H = h }
end

-- The box around every rect (nil for none).
function TutorialTour.union(rects: { Rect }): Rect?
	if #rects == 0 then
		return nil
	end
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, r in rects do
		x0, y0 = math.min(x0, r.X), math.min(y0, r.Y)
		x1, y1 = math.max(x1, r.X + r.W), math.max(y1, r.Y + r.H)
	end
	return rect(x0, y0, x1 - x0, y1 - y0)
end

-- The rect with `pad` pixels of air on every side, cut to the screen.
function TutorialTour.grow(r: Rect, pad: number, screen: Vector2): Rect
	local x0, y0 = math.max(0, r.X - pad), math.max(0, r.Y - pad)
	local x1, y1 = math.min(screen.X, r.X + r.W + pad), math.min(screen.Y, r.Y + r.H + pad)
	return rect(x0, y0, x1 - x0, y1 - y0)
end

-- The dark layer: up to 4 rects that cover the screen around the hole (the whole screen without
-- one). Empty sides are left out.
function TutorialTour.dimRects(screen: Vector2, hole: Rect?): { Rect }
	if hole == nil then
		return { rect(0, 0, screen.X, screen.Y) }
	end
	local out = {}
	local function add(r: Rect)
		if r.W > 0 and r.H > 0 then
			table.insert(out, r)
		end
	end
	add(rect(0, 0, screen.X, hole.Y)) -- above, full width
	add(rect(0, hole.Y + hole.H, screen.X, screen.Y - (hole.Y + hole.H))) -- below, full width
	add(rect(0, hole.Y, hole.X, hole.H)) -- left of it
	add(rect(hole.X + hole.W, hole.Y, screen.X - (hole.X + hole.W), hole.H)) -- right of it
	return out
end

-- Where the text window (size `box`) goes: right of the hole, else left, else below, else above,
-- `gap` pixels away and always fully on the screen. No hole: the middle of the screen.
function TutorialTour.calloutPosition(screen: Vector2, hole: Rect?, box: Vector2, gap: number): Vector2
	if hole == nil then
		return Vector2.new((screen.X - box.X) / 2, (screen.Y - box.Y) / 2)
	end
	local x, y
	if hole.X + hole.W + gap + box.X <= screen.X then
		x, y = hole.X + hole.W + gap, hole.Y
	elseif hole.X - gap - box.X >= 0 then
		x, y = hole.X - gap - box.X, hole.Y
	elseif hole.Y + hole.H + gap + box.Y <= screen.Y then
		x, y = hole.X + (hole.W - box.X) / 2, hole.Y + hole.H + gap
	else
		x, y = hole.X + (hole.W - box.X) / 2, hole.Y - gap - box.Y
	end
	x = math.clamp(x, math.min(gap, screen.X - box.X), math.max(0, screen.X - box.X - gap))
	y = math.clamp(y, math.min(gap, screen.Y - box.Y), math.max(0, screen.Y - box.Y - gap))
	return Vector2.new(x, y)
end

return TutorialTour
