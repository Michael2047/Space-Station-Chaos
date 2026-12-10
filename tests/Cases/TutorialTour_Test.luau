-- Tests for ReplicatedStorage.Shared.TutorialTour: the screen math of the training's HUD tour (user,
-- 2026-12-07). A tour step lights up parts of the HUD: the rest of the screen gets a dark see-through
-- layer (Roblox can't blur UI), the lit part a yellow frame, and a text window sits next to it.
-- Rects are { X, Y, W, H } in screen pixels, (0, 0) = the top-left corner.
return function(t)
	local TutorialTour = require(game:GetService("ReplicatedStorage").Shared.TutorialTour)
	local expect = t.expect

	local SCREEN = Vector2.new(1000, 600)

	local function rect(x, y, w, h)
		return { X = x, Y = y, W = w, H = h }
	end

	local function same(a, b)
		expect.near(a.X, b.X, 1e-4)
		expect.near(a.Y, b.Y, 1e-4)
		expect.near(a.W, b.W, 1e-4)
		expect.near(a.H, b.H, 1e-4)
	end

	-- union: one frame around several parts (e.g. the money plate and its line under it)

	t.test("union of several rects is the box around all of them", function()
		same(TutorialTour.union({ rect(10, 20, 30, 40), rect(100, 5, 10, 10) }) :: any, rect(10, 5, 100, 55))
	end)

	t.test("union of one rect is that rect, of none is nil", function()
		same(TutorialTour.union({ rect(1, 2, 3, 4) }) :: any, rect(1, 2, 3, 4))
		expect.equal(TutorialTour.union({}), nil)
	end)

	-- grow: a little air around the lit part, never off the screen

	t.test("grow adds the padding on every side", function()
		same(TutorialTour.grow(rect(100, 100, 50, 20), 8, SCREEN), rect(92, 92, 66, 36))
	end)

	t.test("grow stays on the screen", function()
		same(TutorialTour.grow(rect(2, 3, 50, 20), 8, SCREEN), rect(0, 0, 60, 31))
		same(TutorialTour.grow(rect(960, 580, 40, 20), 8, SCREEN), rect(952, 572, 48, 28))
	end)

	-- dimRects: the dark layer = up to 4 rects around the hole

	local function area(rects)
		local total = 0
		for _, r in rects do
			total += r.W * r.H
		end
		return total
	end

	t.test("dimRects covers the whole screen except the hole", function()
		local hole = rect(100, 50, 200, 100)
		local rects = TutorialTour.dimRects(SCREEN, hole)
		expect.near(area(rects), 1000 * 600 - 200 * 100, 1e-3)
		for _, r in rects do -- none overlaps the hole
			local apart = r.X + r.W <= hole.X or r.X >= hole.X + hole.W or r.Y + r.H <= hole.Y or r.Y >= hole.Y + hole.H
			expect.truthy(apart)
		end
	end)

	t.test("dimRects of a hole in a corner skips the empty sides", function()
		local rects = TutorialTour.dimRects(SCREEN, rect(0, 0, 200, 100))
		expect.equal(#rects, 2)
		expect.near(area(rects), 1000 * 600 - 200 * 100, 1e-3)
	end)

	t.test("dimRects without a hole dims the whole screen", function()
		local rects = TutorialTour.dimRects(SCREEN, nil)
		expect.equal(#rects, 1)
		same(rects[1], rect(0, 0, 1000, 600))
	end)

	-- calloutPosition: the text window next to the lit part, fully on the screen

	local BOX = Vector2.new(300, 150)

	t.test("calloutPosition: right of the hole when there is room, its top in line", function()
		local p = TutorialTour.calloutPosition(SCREEN, rect(20, 40, 200, 100), BOX, 16)
		expect.near(p.X, 20 + 200 + 16, 1e-4)
		expect.near(p.Y, 40, 1e-4)
	end)

	t.test("calloutPosition: left of a hole on the right edge", function()
		local p = TutorialTour.calloutPosition(SCREEN, rect(800, 40, 180, 100), BOX, 16)
		expect.near(p.X, 800 - 16 - 300, 1e-4)
	end)

	t.test("calloutPosition: above a wide hole at the bottom", function()
		local p = TutorialTour.calloutPosition(SCREEN, rect(100, 500, 800, 80), BOX, 16)
		expect.near(p.Y, 500 - 16 - 150, 1e-4)
		expect.truthy(p.X >= 0 and p.X + BOX.X <= SCREEN.X)
	end)

	t.test("calloutPosition: below a wide hole at the top", function()
		local p = TutorialTour.calloutPosition(SCREEN, rect(100, 10, 800, 60), BOX, 16)
		expect.near(p.Y, 10 + 60 + 16, 1e-4)
	end)

	t.test("calloutPosition: never off the screen", function()
		local p = TutorialTour.calloutPosition(SCREEN, rect(20, 560, 200, 30), BOX, 16)
		expect.truthy(p.Y + BOX.Y <= SCREEN.Y - 16 + 1e-4)
		expect.truthy(p.Y >= 0)
	end)

	t.test("calloutPosition without a hole: the middle of the screen", function()
		local p = TutorialTour.calloutPosition(SCREEN, nil, BOX, 16)
		expect.near(p.X, 350, 1e-4)
		expect.near(p.Y, 225, 1e-4)
	end)
end
