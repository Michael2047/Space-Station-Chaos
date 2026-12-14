-- Tests for ReplicatedStorage.Shared.DaySummary: what the end-of-day screen shows (user's list,
-- 2026-12-02: mandatory tasks done?, optional n/total, energy quota met?, MVP face, earnings with a
-- breakdown) and the timeline of its animation (the clock turns from night to day, then the rows).
return function(t)
	local DaySummary = require(game:GetService("ReplicatedStorage").Shared.DaySummary)
	local expect = t.expect

	local CFG = {
		ClockInSeconds = 0.4,
		NightSeconds = 0.5,
		SpinSeconds = 1.2,
		SunSeconds = 0.4,
		RowStepSeconds = 0.4,
		HoldSeconds = 5,
	}

	local FULL = {
		MandatoryDone = 2,
		MandatoryTotal = 2,
		OptionalDone = 1,
		OptionalTotal = 3,
		Energy = 41200,
		Quota = 44500,
		Earned = 412,
		Sales = 150,
		Fine = 66,
		Mvp = "Alex",
		MvpUserId = 123,
		MvpPoints = 11,
		Distance = 1500,
		CycleDistance = 1000,
		PlanDistance = 26000,
	}

	-- the route on the screen (user, 2026-12-10): a test route with two planets
	local ROUTE = {
		KmPerMJ = 10,
		Planets = {
			{ Name = "Moon", Distance = 1000, KmPerMJ = 100 },
			{ Name = "Mars", Distance = 50000, KmPerMJ = 250 },
		},
	}

	-- view: the summary the server sent (anything may be missing) -> what the rows show

	t.test("view of a full summary", function()
		local v = DaySummary.view(3, FULL)
		expect.equal(v.Day, 3)
		expect.equal(v.MandatoryOk, true)
		expect.equal(v.OptionalDone, 1)
		expect.equal(v.OptionalTotal, 3)
		expect.equal(v.Energy, 41200)
		expect.equal(v.Quota, 44500)
		expect.equal(v.QuotaOk, false)
		expect.deepEqual(v.Mvp, { Name = "Alex", UserId = 123, Points = 11 })
		expect.deepEqual(v.Earnings, { Energy = 412, Sales = 150, Tasks = 0, Fine = 66, Total = 496 })
	end)

	t.test("view: the ship's distance (mission and cycle) for the route row; missing or broken = none", function()
		local v = DaySummary.view(3, FULL)
		expect.equal(v.Distance, 1500)
		expect.equal(v.CycleDistance, 1000)
		local w = DaySummary.view(3, { Distance = "far", CycleDistance = -5 })
		expect.equal(w.Distance, nil)
		expect.equal(v.PlanDistance, 26000)
		expect.equal(w.PlanDistance, nil)
		expect.equal(DaySummary.view(3, { Distance = 1500, PlanDistance = 0 / 0 }).PlanDistance, nil)
		expect.equal(DaySummary.view(3, { Distance = 1500, CycleDistance = -5 }).CycleDistance, 0)
	end)

	t.test("view: a mandatory task left undone is a fail", function()
		local v = DaySummary.view(1, { MandatoryDone = 1, MandatoryTotal = 2 })
		expect.equal(v.MandatoryOk, false)
	end)

	t.test("view: the quota is met when the energy reaches it exactly", function()
		local v = DaySummary.view(1, { Energy = 35000, Quota = 35000 })
		expect.equal(v.QuotaOk, true)
	end)

	t.test("view: without energy numbers there is no quota row", function()
		local v = DaySummary.view(1, { MandatoryDone = 1, MandatoryTotal = 1 })
		expect.equal(v.Energy, nil)
		expect.equal(v.Quota, nil)
		expect.equal(v.QuotaOk, nil)
	end)

	-- Playing alone there is no MVP (Config.Mvp.MinPlayers): the row is hidden (user's choice).
	t.test("view: no MVP without a name, an id or points", function()
		expect.equal(DaySummary.view(1, { Mvp = "Alex", MvpPoints = 3 }).Mvp, nil)
		expect.equal(DaySummary.view(1, { MvpUserId = 5, MvpPoints = 3 }).Mvp, nil)
		expect.equal(DaySummary.view(1, { Mvp = "Alex", MvpUserId = 5 }).Mvp, nil)
	end)

	-- A missed quota can cost more than the day brought in.
	t.test("view: the total can go below zero", function()
		local v = DaySummary.view(2, { Earned = 50, Fine = 600 })
		expect.deepEqual(v.Earnings, { Energy = 50, Sales = 0, Tasks = 0, Fine = 600, Total = -550 })
	end)

	t.test("view tolerates a broken summary", function()
		local v = DaySummary.view(nil, nil)
		expect.equal(v.Day, nil)
		expect.equal(v.MandatoryOk, true) -- 0 of 0
		expect.equal(v.OptionalDone, 0)
		expect.equal(v.OptionalTotal, 0)
		expect.equal(v.Mvp, nil)
		expect.deepEqual(v.Earnings, { Energy = 0, Sales = 0, Tasks = 0, Fine = 0, Total = 0 })
		local w = DaySummary.view(0 / 0, { Earned = 0 / 0, Fine = -5, Sales = math.huge, OptionalDone = "x" })
		expect.equal(w.Day, nil)
		expect.deepEqual(w.Earnings, { Energy = 0, Sales = 0, Tasks = 0, Fine = 0, Total = 0 })
		expect.equal(w.OptionalDone, 0)
	end)

	-- rows: which rows the screen shows, in order

	t.test("rows of a full view", function()
		expect.deepEqual(DaySummary.rows(DaySummary.view(3, FULL)), { "Mandatory", "Optional", "Quota", "Route", "Mvp", "Earnings" })
	end)

	t.test("rows skip the quota and the MVP when they are unknown", function()
		expect.deepEqual(DaySummary.rows(DaySummary.view(3, {})), { "Mandatory", "Optional", "Earnings" })
	end)

	-- the training day has no optional tasks (user, 2026-12-07): no "0/0" row
	t.test("rows of a training day skip the optional tasks", function()
		local summary = table.clone(FULL)
		summary.Training = true
		local view = DaySummary.view(1, summary)
		expect.truthy(view.Training)
		expect.deepEqual(DaySummary.rows(view), { "Mandatory", "Quota", "Route", "Mvp", "Earnings" })
		expect.falsy(DaySummary.view(1, FULL).Training)
	end)

	t.test("MAX_ROWS is the longest list of rows", function()
		expect.equal(DaySummary.MAX_ROWS, #DaySummary.rows(DaySummary.view(3, FULL)))
	end)

	-- texts

	t.test("titleText", function()
		expect.equal(DaySummary.titleText(3), "CYCLE 3 COMPLETE")
		expect.equal(DaySummary.titleText(nil), "CYCLE COMPLETE")
	end)

	t.test("countText", function()
		expect.equal(DaySummary.countText(3, 3), "3/3")
		expect.equal(DaySummary.countText(0, 2), "0/2")
	end)

	-- the cycle's plan in km (user, 2026-12-10): energy stays MJ inside, the screen shows km
	t.test("quotaText: required first, then flown, in km (user's order)", function()
		expect.equal(DaySummary.quotaText(445000, 412000), "Required 445,000 km · Flown 412,000 km")
	end)

	-- honest km: the server's plan and the km really flown; without them the MJ at the start speed
	t.test("quotaKm: the plan and the km really flown this cycle", function()
		local plan, flown = DaySummary.quotaKm(DaySummary.view(3, FULL), ROUTE)
		expect.equal(plan, 26000)
		expect.equal(flown, 1000)
	end)

	t.test("quotaKm: without the ship's distance the energy at the start speed", function()
		local plan, flown = DaySummary.quotaKm(DaySummary.view(3, { Energy = 412, Quota = 445 }), ROUTE)
		expect.equal(plan, 4450)
		expect.equal(flown, 4120)
		local noPlan, none = DaySummary.quotaKm(DaySummary.view(3, {}), ROUTE)
		expect.equal(noPlan, 0)
		expect.equal(none, 0)
	end)

	-- quotaShare: how full the energy bar is (0..1)
	t.test("quotaShare", function()
		expect.near(DaySummary.quotaShare(41200, 44500), 41200 / 44500)
		expect.equal(DaySummary.quotaShare(50000, 35000), 1)
		expect.equal(DaySummary.quotaShare(0, 35000), 0)
		expect.equal(DaySummary.quotaShare(100, 0), 1) -- no quota: met
		expect.equal(DaySummary.quotaShare(nil, 35000), 0)
		expect.equal(DaySummary.quotaShare(0 / 0, 35000), 0)
	end)

	t.test("signedMoney", function()
		expect.equal(DaySummary.signedMoney(412), "+412")
		expect.equal(DaySummary.signedMoney(-66), "-66")
		expect.equal(DaySummary.signedMoney(0), "0")
	end)

	t.test("breakdownText shows energy always, waste and fine only when there were any", function()
		expect.equal(
			DaySummary.breakdownText({ Energy = 412, Sales = 150, Tasks = 0, Fine = 66, Total = 496 }),
			"Distance +412 · Waste +150 · Fine -66"
		)
		expect.equal(DaySummary.breakdownText({ Energy = 380, Sales = 0, Tasks = 0, Fine = 0, Total = 380 }), "Distance +380")
	end)

	-- Money for optional day tasks (Economy.reward, summary field Bonus) is part of the day's earnings.
	t.test("view counts the task bonus in the total", function()
		local v = DaySummary.view(2, { Earned = 400, Sales = 50, Bonus = 80, Fine = 100 })
		expect.deepEqual(v.Earnings, { Energy = 400, Sales = 50, Tasks = 80, Fine = 100, Total = 430 })
		expect.equal(DaySummary.view(2, { Bonus = -80 }).Earnings.Tasks, 0)
	end)

	t.test("breakdownText shows the task bonus when there was any", function()
		expect.equal(
			DaySummary.breakdownText({ Energy = 400, Sales = 50, Tasks = 80, Fine = 100, Total = 430 }),
			"Distance +400 · Waste +50 · Tasks +80 · Fine -100"
		)
	end)

	t.test("mvpPointsText", function()
		expect.equal(DaySummary.mvpPointsText(11), "11 pts")
		expect.equal(DaySummary.mvpPointsText(1), "1 pt")
	end)

	-- timeline: the clock appears, shows the night, turns, shows the sun; then one row per step

	t.test("timeline of the clock and the rows", function()
		local tl = DaySummary.timeline(5, CFG)
		expect.near(tl.SpinStart, 0.9)
		expect.near(tl.SpinEnd, 2.1)
		expect.near(tl.ClockEnd, 2.5)
		expect.equal(#tl.RowAt, 5)
		expect.near(tl.RowAt[1], 2.9)
		expect.near(tl.RowAt[5], 4.5)
		expect.near(tl.End, 9.5)
	end)

	t.test("timeline with no rows ends after the clock and the hold", function()
		local tl = DaySummary.timeline(0, CFG)
		expect.equal(#tl.RowAt, 0)
		expect.near(tl.End, 7.5)
		expect.near(DaySummary.timeline(-3, CFG).End, 7.5)
	end)

	-- The server waits this long before the next morning: long enough for every row.
	t.test("longestSeconds fits the most rows", function()
		expect.near(DaySummary.longestSeconds(CFG), DaySummary.timeline(DaySummary.MAX_ROWS, CFG).End)
	end)

	-- discRotation: degrees the disc has turned at time t (0 = night on top, 180 = day on top)

	t.test("discRotation stays at night before the spin and at day after it", function()
		expect.equal(DaySummary.discRotation(0, CFG), 0)
		expect.equal(DaySummary.discRotation(0.9, CFG), 0)
		expect.equal(DaySummary.discRotation(2.1, CFG), 180)
		expect.equal(DaySummary.discRotation(30, CFG), 180)
	end)

	t.test("discRotation is half way in the middle of the spin and always moves forward", function()
		expect.near(DaySummary.discRotation(1.5, CFG), 90, 1e-6)
		local last = -1
		for i = 0, 30 do
			local deg = DaySummary.discRotation(0.9 + i * 0.04, CFG)
			expect.truthy(deg >= last)
			last = deg
		end
	end)

	-- layout (user, 2026-12-02): the title, then the clock, whose lower half the panel covers; the
	-- whole stack centred on the screen. Offsets from the screen's centre, before scaling.
	t.test("layout: the panel's top edge is at the clock's centre", function()
		local l = DaySummary.layout(460, 400, 56)
		expect.near(l.PanelTop, l.ClockCenter)
	end)

	t.test("layout: the stack (title, top half of the clock, panel) is centred", function()
		local l = DaySummary.layout(460, 400, 56)
		local top = l.ClockCenter - 230 - 56
		local bottom = l.PanelTop + 400
		expect.near(top, -bottom)
	end)

	-- clockFrameSize (user, 2026-12-02: the clock as wide as the panel): the ViewportFrame is bigger
	-- than the clock in it, by the margin the camera leaves round it.
	t.test("clockFrameSize: the clock seen in the frame is exactly the wanted width", function()
		local cam = { CameraDistance = 4.4, CameraFov = 30 }
		local frame = DaySummary.clockFrameSize(560, cam)
		local seen = frame / (cam.CameraDistance * math.tan(math.rad(cam.CameraFov / 2)))
		expect.near(seen, 560, 1e-6)
		expect.truthy(frame > 560) -- the frame has the margin
	end)

	-- morningShare: how much of the morning background shows (0 night .. 1 morning), with the disc
	t.test("morningShare follows the disc: night before the turn, morning after it", function()
		expect.equal(DaySummary.morningShare(0, CFG), 0)
		expect.near(DaySummary.morningShare(1.5, CFG), 0.5, 1e-6)
		expect.equal(DaySummary.morningShare(30, CFG), 1)
		expect.equal(DaySummary.morningShare(nil, CFG), 0)
	end)

	t.test("discRotation tolerates a broken time", function()
		expect.equal(DaySummary.discRotation(0 / 0, CFG), 0)
		expect.equal(DaySummary.discRotation(nil, CFG), 0)
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby and no "DAY N COMPLETE" screen; straight to the
	-- station's gate with the bail-out window, then the closing
	t.test("view.Bankrupt and skipScreen: a bankrupt evening shows no end-of-day screen (training does)", function()
		expect.truthy(DaySummary.view(3, { Bankrupt = true }).Bankrupt)
		expect.falsy(DaySummary.view(3, {}).Bankrupt)
		expect.truthy(DaySummary.skipScreen(DaySummary.view(3, { Bankrupt = true })))
		expect.falsy(DaySummary.skipScreen(DaySummary.view(3, {})))
		expect.falsy(DaySummary.skipScreen(DaySummary.view(1, { Bankrupt = true, Training = true })))
	end)

	-- displayScale (user, 2026-12-08: on a phone the shift report ran off the bottom): the screen
	-- scales with the screen height, and the whole stack (title, upper half of the clock, panel)
	-- always fits with a margin.
	t.test("displayScale: by the screen height on a computer, the stack fits", function()
		local cfg = { DesignHeight = 900, MinScale = 0.5, MaxScale = 1.25, ScreenMargin = 8 }
		expect.near(DaySummary.displayScale(900, 700, cfg), 1)
		expect.near(DaySummary.displayScale(1440, 700, cfg), 1.25) -- never bigger than MaxScale
	end)

	t.test("displayScale: a short phone screen shrinks it until the stack fits", function()
		local cfg = { DesignHeight = 900, MinScale = 0.5, MaxScale = 1.25, ScreenMargin = 8 }
		-- iPhone 7: 374 px high; a 56 + 280 + 408 = 744 px stack
		local s = DaySummary.displayScale(374, 744, cfg)
		expect.truthy(744 * s <= 374 - 16 + 1e-6)
		expect.near(s, (374 - 16) / 744)
	end)

	t.test("displayScale: on a phone where it fits, not smaller than MinScale", function()
		local cfg = { DesignHeight = 900, MinScale = 0.5, MaxScale = 1.25, ScreenMargin = 8 }
		-- 374 px high and a short stack (300 px): by height it would be 0.42, MinScale keeps 0.5
		expect.near(DaySummary.displayScale(374, 300, cfg), 0.5)
	end)

	t.test("displayScale: broken input keeps a usable scale", function()
		local cfg = { DesignHeight = 900, MinScale = 0.5, MaxScale = 1.25, ScreenMargin = 8 }
		expect.near(DaySummary.displayScale(0 / 0, 744, cfg), 1)
		expect.near(DaySummary.displayScale(900, 0, cfg), 1)
		expect.truthy(DaySummary.displayScale(10, 744, cfg) > 0) -- a tiny screen: small, not zero
	end)

	-- user, 2026-12-08: at most ScreenShare of the screen height
	t.test("displayScale: with a ScreenShare the stack takes at most that part of the screen", function()
		local cfg = { DesignHeight = 900, MinScale = 0.5, MaxScale = 1.25, ScreenMargin = 8, ScreenShare = 0.85 }
		local s = DaySummary.displayScale(374, 744, cfg)
		expect.near(s, 0.85 * 374 / 744)
		expect.near(DaySummary.displayScale(1080, 700, cfg), 1.2) -- plenty of room: by height
	end)

	t.test("Config.DaySummary has the scale settings", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		expect.equal(Config.DaySummary.DesignHeight, 900)
		expect.truthy(Config.DaySummary.MaxScale >= 1)
		expect.truthy(Config.DaySummary.MinScale > 0 and Config.DaySummary.MinScale <= 1)
		expect.truthy(Config.DaySummary.ScreenMargin >= 0)
		expect.equal(Config.DaySummary.ScreenShare, 0.85)
	end)
end
