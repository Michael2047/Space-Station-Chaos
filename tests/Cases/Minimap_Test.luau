-- Tests for ReplicatedStorage.Shared.Minimap: the round minimap's math. The map is a 2D plan
-- (screen x = world X, screen y = world Z, north = -Z up), turned so the way the camera looks is
-- always up; the player arrow sits still in the middle.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Minimap = require(game:GetService("ReplicatedStorage").Shared.Minimap)
	local expect = t.expect
	local cfg = Config.Minimap

	-- footprints: what a part looks like from above

	t.test("footprint of a flat block is one rectangle", function()
		local rects = Minimap.footprint(CFrame.new(10, 0, 20), Vector3.new(4, 1, 2), false, 8)
		expect.equal(#rects, 1)
		expect.near(rects[1].X, 10)
		expect.near(rects[1].Z, 20)
		expect.near(rects[1].W, 4)
		expect.near(rects[1].H, 2)
		expect.near(rects[1].R, 0)
	end)

	t.test("footprint of a block turned 90 degrees is turned 90 degrees", function()
		local rects = Minimap.footprint(CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(90), 0), Vector3.new(4, 1, 2), false, 8)
		expect.near(rects[1].W, 4)
		expect.near(rects[1].H, 2)
		expect.near(math.abs(rects[1].R) % 180, 90, 1e-3)
	end)

	-- a block standing on its side (local X up) still covers its Y x Z from above
	t.test("footprint of a block lying on its side uses its other two sides", function()
		local rects = Minimap.footprint(CFrame.Angles(0, 0, math.rad(90)), Vector3.new(1, 6, 3), false, 8)
		expect.equal(#rects, 1)
		expect.near(rects[1].W * rects[1].H, 18)
	end)

	-- The floor corners are wedges lying flat (a triangle from above): drawn as strips.
	t.test("footprint of a flat-lying wedge is strips covering half of its square", function()
		local cf = CFrame.new(30, 0.5, 32) * CFrame.fromOrientation(0, math.rad(0), math.rad(90))
		local rects = Minimap.footprint(cf, Vector3.new(1, 10, 10), true, 8)
		expect.equal(#rects, 8)
		local area, cx, cz = 0, 0, 0
		for _, r in rects do
			local a = r.W * r.H
			area += a
			cx += r.X * a
			cz += r.Z * a
			-- every strip is inside the wedge's 10 x 10 square
			expect.truthy(math.abs(r.X - 30) <= 5 and math.abs(r.Z - 32) <= 5)
		end
		expect.near(area, 50, 1e-3)
		-- its middle is the triangle's middle
		local h, d = 5, 5
		local a = cf * Vector3.new(0, -h, -d)
		local b = cf * Vector3.new(0, -h, d)
		local c = cf * Vector3.new(0, h, d)
		expect.near(cx / area, (a.X + b.X + c.X) / 3, 0.7)
		expect.near(cz / area, (a.Z + b.Z + c.Z) / 3, 0.7)
	end)

	t.test("footprint of a ramp wedge (Y up) is its whole rectangle", function()
		local rects = Minimap.footprint(CFrame.new(), Vector3.new(4, 2, 6), true, 8)
		expect.equal(#rects, 1)
		expect.near(rects[1].W * rects[1].H, 24)
	end)

	t.test("verticalRange of a turned part", function()
		local lo, hi = Minimap.verticalRange(CFrame.new(0, 5, 0), Vector3.new(4, 2, 4))
		expect.near(lo, 4)
		expect.near(hi, 6)
		lo, hi = Minimap.verticalRange(CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Vector3.new(1, 10, 10))
		expect.near(lo, 0)
		expect.near(hi, 1)
	end)

	-- levels: the main deck (with the engine pit) and the engineering deck. The ship 1.5x (user,
	-- 2026-12-10): main floor y 1 (ceiling 22), the engine pit floor -17, the engineering deck -42
	-- (its ceiling, the pit floor's underside, -18)

	t.test("levelForY: up top is the main level, deep down the engineering deck", function()
		expect.equal(cfg.Levels[1].Name, "Main")
		expect.equal(Minimap.levelForY(3, cfg.Levels), 1)
		expect.equal(Minimap.levelForY(-14, cfg.Levels), 1) -- standing on the engine pit floor
		expect.equal(Minimap.levelForY(-38, cfg.Levels), 2)
		expect.equal(Minimap.levelForY(-19.5, cfg.Levels), 2) -- a CCTV camera under the engineering deck's ceiling
		expect.equal(Minimap.levelForY(0 / 0, cfg.Levels), 1)
	end)

	-- Watching CCTV the camera is Scriptable at the watched camera: the map follows the view.
	t.test("viewPoint follows the character, or the camera while it is scripted (CCTV)", function()
		local root = Vector3.new(1, 2, 3)
		local camera = CFrame.new(40, 14, -20)
		expect.equal(Minimap.viewPoint(Enum.CameraType.Custom, camera, root), root)
		expect.equal(Minimap.viewPoint(Enum.CameraType.Scriptable, camera, root), camera.Position)
		expect.equal(Minimap.viewPoint(Enum.CameraType.Scriptable, camera, nil), camera.Position)
		expect.equal(Minimap.viewPoint(Enum.CameraType.Custom, camera, nil), nil)
	end)

	t.test("a wall is on a level when it crosses the level's chest height", function()
		local main = cfg.Levels[1]
		expect.truthy(Minimap.wallOnLevel(1, 22, main))
		expect.truthy(Minimap.wallOnLevel(-17, 22, main)) -- engine room wall
		expect.falsy(Minimap.wallOnLevel(-42, -18, main)) -- engineering deck wall
		expect.truthy(Minimap.wallOnLevel(-42, -18, cfg.Levels[2]))
	end)

	t.test("a floor is on a level when its top is in the level's floor heights", function()
		local main = cfg.Levels[1]
		expect.truthy(Minimap.floorOnLevel(1, main))
		expect.truthy(Minimap.floorOnLevel(-17, main)) -- engine pit floor
		expect.falsy(Minimap.floorOnLevel(-18, main)) -- the engineering deck's ceiling under the pit
		expect.falsy(Minimap.floorOnLevel(22, main)) -- a ceiling's underside
		expect.falsy(Minimap.floorOnLevel(-42, main))
		expect.truthy(Minimap.floorOnLevel(-42, cfg.Levels[2]))
	end)

	-- turning the map

	t.test("rotationFor: looking north needs no turn", function()
		expect.near(Minimap.rotationFor(Vector3.new(0, 0, -1)), 0)
	end)

	t.test("rotationFor turns where you look to the top", function()
		for _, look in { Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, -0.5, 1).Unit } do
			local rotation = Minimap.rotationFor(look)
			local x, y = Minimap.toScreen(look.X, look.Z, rotation, 10, 1000)
			expect.near(x, 0, 1e-6)
			expect.truthy(y < 0)
		end
		expect.near(Minimap.rotationFor(Vector3.new(0, -1, 0)), 0) -- straight down: no NaN
	end)

	t.test("toScreen scales and keeps markers inside the circle", function()
		local x, y, clamped = Minimap.toScreen(10, 0, 0, 2, 100)
		expect.near(x, 20)
		expect.near(y, 0)
		expect.falsy(clamped)
		x, y, clamped = Minimap.toScreen(0, 300, 0, 2, 100)
		expect.near(x, 0)
		expect.near(y, 100)
		expect.truthy(clamped)
	end)

	-- markers

	local LAYOUT = {
		Levels = {},
		Rooms = {},
		Targets = {
			CheckReactor = { X = 1, Z = 2, Level = 1 },
			FixServerWiring = { X = 50, Z = 60, Level = 1 },
		},
		Incidents = {
			{ Attribute = "Blackout", IndexAttribute = "TrippedBreaker", Positions = { { X = 100, Z = 0, Level = 1 }, { X = 110, Z = 0, Level = 1 } } },
			{ Attribute = "ServerMalfunction", Positions = { { X = 50, Z = 60, Level = 1 } } },
		},
	}

	t.test("markers: one for every task not done yet", function()
		local tasks = { { Id = "CheckReactor", Done = false }, { Id = "Unknown", Done = false }, { Id = "FixServerWiring", Done = true } }
		local list = Minimap.markers(tasks, {}, LAYOUT)
		expect.equal(#list, 1)
		expect.equal(list[1].Kind, "Task")
		expect.equal(list[1].X, 1)
	end)

	t.test("markers: an emergency at the broken thing, the tripped breaker for a blackout", function()
		local list = Minimap.markers({}, { Blackout = true, TrippedBreaker = 2 }, LAYOUT)
		expect.equal(#list, 1)
		expect.equal(list[1].Kind, "Incident")
		expect.equal(list[1].X, 110)
		list = Minimap.markers({}, { Blackout = true, TrippedBreaker = 9 }, LAYOUT)
		expect.equal(list[1].X, 100) -- unknown breaker: the first one
	end)

	t.test("markers: a task at an emergency's spot shows only the emergency", function()
		local tasks = { { Id = "FixServerWiring", Done = false } }
		local list = Minimap.markers(tasks, { ServerMalfunction = true }, LAYOUT)
		expect.equal(#list, 1)
		expect.equal(list[1].Kind, "Incident")
	end)

	-- fires: orange markers that take the place of the breakdown at the same spot

	local FIRE_LAYOUT = {
		Levels = {},
		Rooms = {},
		Targets = {},
		Incidents = {
			{ Attribute = "Blackout", IndexAttribute = "TrippedBreaker", Positions = { { X = 100, Z = 0, Level = 1 }, { X = 110, Z = 0, Level = 1 } } },
			{ Attribute = "WiringFault", Positions = { { X = 50, Z = 60, Level = 1 } } },
			{ Attribute = "Fire_Power", IndexAttribute = "FireAt_Power", Fire = true, Positions = { { X = 100, Z = 0, Level = 1 }, { X = 110, Z = 0, Level = 1 } } },
		},
	}

	t.test("markers: a fire is marked as a fire", function()
		local list = Minimap.markers({}, { Fire_Power = true, FireAt_Power = 2 }, FIRE_LAYOUT)
		expect.equal(#list, 1)
		expect.equal(list[1].Kind, "Incident")
		expect.equal(list[1].Fire, true)
		expect.equal(list[1].X, 110)
	end)

	t.test("markers: a fire hides the breakdown marker at the same spot, not others", function()
		local attributes = { Blackout = true, TrippedBreaker = 2, Fire_Power = true, FireAt_Power = 2, WiringFault = true }
		local list = Minimap.markers({}, attributes, FIRE_LAYOUT)
		expect.equal(#list, 2)
		local fires = 0
		for _, marker in list do
			if marker.Fire then
				fires += 1
			else
				expect.equal(marker.Key, "WiringFault")
			end
		end
		expect.equal(fires, 1)
		-- the fire on the other breaker: both stay
		attributes.FireAt_Power = 1
		expect.equal(#Minimap.markers({}, attributes, FIRE_LAYOUT), 3)
	end)

	t.test("countFires counts only the fire markers", function()
		local markers = {
			{ Kind = "Incident", Key = "Blackout", X = 0, Z = 0, Level = 1 },
			{ Kind = "Incident", Key = "Fire_Power", Fire = true, X = 0, Z = 0, Level = 1 },
		}
		expect.equal(Minimap.countFires(markers), 1)
		expect.equal(Minimap.countFires({}), 0)
	end)

	t.test("statusText: a fire comes first", function()
		expect.equal(Minimap.statusText(2, 1), "FIRE!")
		expect.equal(Minimap.statusText(3, 2), "2 FIRES")
		expect.equal(Minimap.statusText(1, 0), "1 BREAKDOWN")
		expect.equal(Minimap.statusText(0, nil :: any), "ALL SYSTEMS OK")
	end)

	t.test("encodeLayout / decodeLayout keep the fire flag", function()
		local back = Minimap.decodeLayout(Minimap.encodeLayout(FIRE_LAYOUT))
		expect.equal(back.Incidents[3].Fire, true)
		expect.equal(back.Incidents[1].Fire, nil)
	end)

	-- the layout travels from the server as text

	t.test("encodeLayout / decodeLayout keep the plan", function()
		local layout = {
			Levels = { { Floors = { { X = 1, Z = 2, W = 3, H = 4, R = 45 } }, Walls = {} } },
			Rooms = { { Label = "Kitchen", X = 5, Z = 6, Level = 1 } },
			Targets = { CheckReactor = { X = 7, Z = 8, Level = 1 } },
			Incidents = LAYOUT.Incidents,
		}
		local back = Minimap.decodeLayout(Minimap.encodeLayout(layout))
		expect.equal(#back.Levels, 1)
		expect.near(back.Levels[1].Floors[1].R, 45)
		expect.equal(back.Rooms[1].Label, "Kitchen")
		expect.near(back.Targets.CheckReactor.Z, 8)
		expect.equal(back.Incidents[1].IndexAttribute, "TrippedBreaker")
		expect.near(back.Incidents[1].Positions[2].X, 110)
	end)

	t.test("decodeLayout of broken text is an empty plan", function()
		for _, text in { nil, 5, "not json", '{"Levels":5}', '{"Levels":[{"Floors":[{"X":"a"}]}]}' } do
			local layout = Minimap.decodeLayout(text)
			expect.equal(type(layout.Levels), "table")
			expect.equal(type(layout.Targets), "table")
			for _, level in layout.Levels do
				expect.equal(#level.Floors, 0)
			end
		end
	end)

	-- the new look: a steel porthole with a status plate on top

	t.test("countIncidents counts the emergencies among the markers", function()
		local markers = {
			{ Kind = "Task", Key = "a", X = 0, Z = 0, Level = 1 },
			{ Kind = "Incident", Key = "Blackout", X = 0, Z = 0, Level = 1 },
			{ Kind = "Incident", Key = "WiringFault", X = 0, Z = 0, Level = 1 },
		}
		expect.equal(Minimap.countIncidents(markers), 2)
		expect.equal(Minimap.countIncidents({}), 0)
	end)

	t.test("statusText: all OK, or how many breakdowns", function()
		expect.equal(Minimap.statusText(0), "ALL SYSTEMS OK")
		expect.equal(Minimap.statusText(1), "1 BREAKDOWN")
		expect.equal(Minimap.statusText(3), "3 BREAKDOWNS")
		expect.equal(Minimap.statusText(-1), "ALL SYSTEMS OK")
		expect.equal(Minimap.statusText(nil :: any), "ALL SYSTEMS OK")
	end)

	t.test("levelText: MAP and the level's name", function()
		expect.equal(Minimap.levelText(1, cfg.Levels), "MAP · MAIN")
		expect.equal(Minimap.levelText(2, cfg.Levels), "MAP · ENGINEERING") -- the ship's lower deck
		expect.equal(Minimap.levelText(9, cfg.Levels), "MAP")
	end)

	t.test("plateWidth fits both texts side by side with a gap and the plate's insides", function()
		-- left 90 + gap 12 + right 100 + inside 22 = 224
		expect.equal(Minimap.plateWidth(90, 100, 12, 22, 196), 224)
		-- short texts: never narrower than the minimum
		expect.equal(Minimap.plateWidth(40, 50, 12, 22, 196), 196)
		-- fractional text widths round up to whole pixels
		expect.equal(Minimap.plateWidth(90.2, 100, 12, 22, 0), 225)
		-- broken widths count as 0
		expect.equal(Minimap.plateWidth(nil :: any, 0 / 0, 12, 22, 196), 196)
		expect.equal(Minimap.plateWidth(-50, 300, 12, 22, 196), 334)
	end)

	t.test("edgeRotation points a marker on the edge away from the middle", function()
		expect.near(Minimap.edgeRotation(0, -10), 0) -- top: points up
		expect.near(Minimap.edgeRotation(10, 0), 90) -- right
		expect.near(math.abs(Minimap.edgeRotation(0, 10)), 180) -- bottom
		expect.near(Minimap.edgeRotation(-10, 0), -90) -- left
		expect.near(Minimap.edgeRotation(0, 0), 0)
	end)

	t.test("pulse grows from 0 to 1 over a period, then starts again", function()
		expect.near(Minimap.pulse(0, 1), 0)
		expect.near(Minimap.pulse(0.25, 1), 0.25)
		expect.near(Minimap.pulse(1.5, 1), 0.5)
		expect.near(Minimap.pulse(3, 2), 0.5)
		expect.near(Minimap.pulse(1, 0), 0) -- broken period
		expect.near(Minimap.pulse(0 / 0, 1), 0)
	end)

	t.test("rimRed: 0 when nothing is broken, glows 0..1 and back during a breakdown", function()
		expect.near(Minimap.rimRed(0.5, 1, false), 0)
		expect.near(Minimap.rimRed(0, 1, true), 0)
		expect.near(Minimap.rimRed(0.5, 1, true), 1)
		for time = 0, 3, 0.1 do
			local v = Minimap.rimRed(time, 1, true)
			expect.truthy(v >= 0 and v <= 1)
		end
	end)

	-- phones (user, 2026-12-08): bottom-left above the joystick, shrunk to fit between the folded
	-- task panel (TouchTopClear pixels from the top) and the joystick (TouchBottom from the bottom)

	t.test("touchScale: 1 when the minimap fits between the task panel and the joystick", function()
		local room = cfg.TouchTopClear + cfg.TouchBottom
		expect.equal(Minimap.touchScale(room + 200, 150, cfg), 1)
		expect.equal(Minimap.touchScale(room + 150, 150, cfg), 1)
	end)

	t.test("touchScale: shrinks on a short phone screen, never below TouchMinScale", function()
		local room = cfg.TouchTopClear + cfg.TouchBottom
		expect.near(Minimap.touchScale(room + 120, 150, cfg), 0.8)
		expect.equal(Minimap.touchScale(room + 1, 150, cfg), cfg.TouchMinScale)
		expect.equal(Minimap.touchScale(10, 150, cfg), cfg.TouchMinScale)
	end)

	t.test("touchScale: broken input keeps the full size", function()
		expect.equal(Minimap.touchScale(nil :: any, 150, cfg), 1)
		expect.equal(Minimap.touchScale(0 / 0, 150, cfg), 1)
		expect.equal(Minimap.touchScale(400, 0, cfg), 1)
	end)

	t.test("minimap config is read-only and sane", function()
		expect.truthy(cfg.Size > cfg.TouchSize and cfg.TouchSize > 0)
		expect.truthy(cfg.TouchSize <= 100) -- smaller on phones (user, 2026-12-09)
		expect.equal(cfg.TouchTop, nil) -- phones: no longer top-right
		expect.truthy(cfg.TouchBottom > 0 and cfg.TouchTopClear > 0)
		expect.truthy(cfg.TouchMinScale > 0 and cfg.TouchMinScale <= 1)
		expect.truthy(cfg.PixelsPerStud > 0)
		expect.truthy(cfg.WedgeStrips >= 1)
		expect.truthy(cfg.RimWidth > 0 and cfg.StatusHeight > 0)
		expect.truthy(cfg.RimPulseSeconds > 0 and cfg.PulseRingSeconds > 0)
		expect.throws(function()
			(cfg :: any).Size = 1
		end)
	end)
end
