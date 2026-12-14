-- Tests for StarterPlayerScripts.Client.DaySummaryController: the end-of-day screen. A low-poly 3D
-- clock (a disc behind a cover with a 60-degree window, in a ViewportFrame) turns from night to day,
-- then a station panel shows the day's rows one by one (user's design, 2026-12-02). Here: how the
-- screen is built and filled; the timing itself is tested in DaySummary_Test.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local DaySummaryController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.DaySummaryController)
	local DaySummary = require(ReplicatedStorage.Shared.DaySummary)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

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
	}

	-- A stand-in for ReplicatedStorage.DayClock (the Blender model): body and disc, each with an outline.
	local function fakeClock(): Model
		local model = Instance.new("Model")
		model.Name = "DayClock"
		for _, name in { "ClockBody", "ClockBodyOutline", "ClockDisc", "ClockDiscOutline" } do
			local part = Instance.new("Part")
			part.Name = name
			part.Size = Vector3.new(4.3, 4.3, if string.find(name, "Disc") then 0.2 else 0.6)
			part.CFrame = CFrame.new(10, 20, if string.find(name, "Disc") then 0.06 else 0)
			part.Parent = model
		end
		return model
	end

	-- the row shows the distance flown against the plan, in km (CLAUDE.md: the energy plan became a
	-- distance plan)
	t.test("makeScreen: the quota row is the distance quota", function()
		local screen = DaySummaryController.makeScreen(nil)
		expect.equal(screen.Rows.Quota:FindFirstChild("Label").Text, "Distance quota")
		screen.Gui:Destroy()
	end)

	t.test("makeScreen: a hidden screen with the clock and every row", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		expect.falsy(screen.Gui.Enabled)
		expect.falsy(screen.Gui.ResetOnSpawn)
		expect.truthy(screen.Gui.IgnoreGuiInset) -- the black covers the top bar too
		-- Global (this place's default) drew the panel over its own rows and title
		expect.equal(screen.Gui.ZIndexBehavior, Enum.ZIndexBehavior.Sibling)
		for _, kind in { "Mandatory", "Optional", "Quota", "Route", "Mvp", "Earnings" } do
			expect.truthy(screen.Rows[kind] ~= nil)
		end
		screen.Gui:Destroy()
	end)

	-- training (user, 2026-12-07): the screen stays up after the rows and shows BACK TO LOBBY
	t.test("makeScreen: a hidden BACK TO LOBBY button under the panel; showLobby shows it", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		local lobby = screen.Lobby
		expect.truthy(lobby:IsA("TextButton"))
		expect.equal(lobby.Text, "BACK TO LOBBY")
		expect.falsy(lobby.Visible)
		expect.truthy(lobby.Modal) -- frees the first-person mouse
		expect.truthy(lobby:IsDescendantOf(screen.Window))
		-- the mouse arrow shows with the button (the game hides it in first person; Modal only frees it)
		local input = { MouseIconEnabled = true }
		DaySummaryController.showLobby(screen, false, input) -- already hidden (every day in the real game)
		expect.truthy(input.MouseIconEnabled) -- the cursor is not touched
		input.MouseIconEnabled = false
		DaySummaryController.showLobby(screen, true, input)
		expect.truthy(lobby.Visible)
		expect.truthy(input.MouseIconEnabled)
		DaySummaryController.showLobby(screen, false, input)
		expect.falsy(lobby.Visible)
		expect.falsy(input.MouseIconEnabled)
		screen.Gui:Destroy()
	end)

	-- what BACK TO LOBBY did, under the button (user, 2026-12-07: pressing it seemed to do nothing)
	t.test("lobbyResult: a line under BACK TO LOBBY says what happened", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		local status = screen.LobbyStatus
		expect.truthy(status:IsA("TextLabel"))
		expect.falsy(status.Visible)
		local input = { MouseIconEnabled = false }
		DaySummaryController.showLobby(screen, true, input)
		DaySummaryController.lobbyResult(screen, "Leaving")
		expect.truthy(status.Visible)
		expect.truthy(string.find(status.Text, "lobby") ~= nil)
		expect.falsy(screen.Lobby.Active) -- one teleport at a time
		DaySummaryController.lobbyResult(screen, "Studio")
		expect.truthy(string.find(status.Text, "Studio") ~= nil)
		expect.truthy(screen.Lobby.Active)
		DaySummaryController.lobbyResult(screen, "Failed")
		expect.truthy(string.find(status.Text, "again") ~= nil)
		expect.truthy(screen.Lobby.Active)
		DaySummaryController.showLobby(screen, false, input) -- the screen goes: the line too
		expect.falsy(status.Visible)
		screen.Gui:Destroy()
	end)

	t.test("play with stay: the screen does not hide itself after the rows", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		DaySummaryController.play(screen, DaySummary.view(1, FULL), true)
		local token = screen.Token
		expect.truthy(screen.Gui.Enabled)
		expect.truthy(screen.Stay)
		DaySummaryController.play(screen, DaySummary.view(1, FULL))
		expect.falsy(screen.Stay)
		expect.truthy(screen.Token > token)
		screen.Gui:Destroy()
	end)

	-- A CanvasGroup draws into a texture: the whole panel came out blurry (user, 2026-12-02).
	t.test("makeScreen: no CanvasGroup anywhere (they blur text)", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		expect.equal(screen.Gui:FindFirstChildWhichIsA("CanvasGroup", true), nil)
		screen.Gui:Destroy()
	end)

	-- Full-screen frames with a UIGradient (a vignette) over the clock stopped its ViewportFrame
	-- from drawing at all (found 2026-12-02): the vignette is baked into the background pictures.
	-- Only the panel's hazard stripe may use gradients (it does not overlap the clock).
	t.test("makeScreen: no UIGradient outside the panel", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		for _, d in screen.Gui:GetDescendants() do
			if d:IsA("UIGradient") then
				expect.truthy(d:IsDescendantOf(screen.Window))
			end
		end
		screen.Gui:Destroy()
	end)

	-- The background (user, 2026-12-02): our station at night, turning to morning with the clock.
	t.test("makeScreen: night and morning backgrounds as 2 x 2 tiles behind the clock and the panel", function()
		local cfg = Config.DaySummary
		local screen = DaySummaryController.makeScreen(fakeClock())
		expect.equal(#screen.NightTiles, 4)
		expect.equal(#screen.MorningTiles, 4)
		for i = 1, 4 do
			expect.equal(screen.NightTiles[i].Image, cfg.NightImages[i])
			expect.equal(screen.MorningTiles[i].Image, cfg.MorningImages[i])
		end
		-- tile 1 top left, 2 top right, 3 bottom left, 4 bottom right; each a quarter of the screen
		local t4 = screen.NightTiles[4]
		expect.near(t4.Position.X.Scale, 0.5)
		expect.near(t4.Position.Y.Scale, 0.5)
		expect.near(t4.Size.X.Scale, 0.5)
		expect.near(t4.Size.Y.Scale, 0.5)
		-- the morning lies over the night; the clock and the panel over both
		expect.truthy(screen.MorningTiles[1].ZIndex >= screen.NightTiles[1].ZIndex)
		expect.truthy(screen.Clock.ZIndex > screen.Dim.ZIndex)
		expect.truthy(screen.Window.ZIndex > screen.Dim.ZIndex)
		screen.Gui:Destroy()
	end)

	t.test("applyBackdrop: hidden, night, half way and morning", function()
		local cfg = Config.DaySummary
		local screen = DaySummaryController.makeScreen(fakeClock())
		DaySummaryController.applyBackdrop(screen, 0, 0) -- not shown: all see-through
		expect.near(screen.NightTiles[1].ImageTransparency, 1)
		expect.near(screen.Back.BackgroundTransparency, 1)
		expect.near(screen.Dim.BackgroundTransparency, 1)
		DaySummaryController.applyBackdrop(screen, 1, 0) -- night
		expect.near(screen.NightTiles[1].ImageTransparency, 0)
		expect.near(screen.MorningTiles[1].ImageTransparency, 1)
		expect.near(screen.Back.BackgroundTransparency, 0)
		expect.near(screen.Dim.BackgroundTransparency, 1 - cfg.BackdropDim)
		DaySummaryController.applyBackdrop(screen, 1, 0.5)
		expect.near(screen.MorningTiles[1].ImageTransparency, 0.5)
		DaySummaryController.applyBackdrop(screen, 1, 1) -- morning
		expect.near(screen.MorningTiles[4].ImageTransparency, 0)
		screen.Gui:Destroy()
	end)

	t.test("makeScreen: a copy of the clock model in a ViewportFrame with its own camera", function()
		local template = fakeClock()
		local screen = DaySummaryController.makeScreen(template)
		local view = screen.View
		expect.truthy(view:IsA("ViewportFrame"))
		expect.truthy(view.CurrentCamera ~= nil and view.CurrentCamera.Parent == view)
		expect.truthy(screen.Clock3D ~= nil and screen.Clock3D:IsDescendantOf(view))
		expect.equal(template.Parent, nil) -- the original stays where it was
		expect.equal(#screen.DiscParts, 2) -- the disc and its outline turn together
		screen.Gui:Destroy()
	end)

	-- Without the model (not inserted yet) the screen still works, just without a clock.
	-- The porthole that replaced the sun-and-moon clock (user, 2026-12-10), as inserted in Studio
	-- (art/cycle-screen/cycle_porthole.py): a body and a disc, each with its outline, the face to -Z.
	t.test("the real porthole in ReplicatedStorage: body, disc and their outlines", function()
		local model = game:GetService("ReplicatedStorage"):FindFirstChild(Config.DaySummary.ClockModel)
		if model == nil then
			error("no " .. Config.DaySummary.ClockModel .. " model in ReplicatedStorage")
		end
		for _, name in { "ClockBody", "ClockBodyOutline", "ClockDisc", "ClockDiscOutline" } do
			local part = model:FindFirstChild(name, true)
			expect.truthy(part ~= nil and part:IsA("BasePart"))
		end
		local screen = DaySummaryController.makeScreen(model)
		expect.truthy(screen.Clock3D ~= nil)
		expect.equal(#screen.DiscParts, 2)
		-- the face looks to -Z: the disc sits behind the hull plate (+Z of the body's middle)
		local body = screen.Clock3D:FindFirstChild("ClockBody", true) :: BasePart
		expect.near(body.CFrame.Position.Z, 0, 0.001)
		local disc = screen.Clock3D:FindFirstChild("ClockDisc", true) :: BasePart
		expect.truthy(disc.CFrame.Position.Z > 0)
		-- as wide as the old clock: the camera stands off by the body's radius
		expect.near(math.max(body.Size.X, body.Size.Y), 4.3, 0.2)
		screen.Gui:Destroy()
	end)

	t.test("makeScreen without the clock model: no clock, no error", function()
		local screen = DaySummaryController.makeScreen(nil)
		expect.equal(screen.Clock3D, nil)
		expect.equal(#screen.DiscParts, 0)
		DaySummaryController.setDisc(screen, 90) -- does nothing
		screen.Gui:Destroy()
	end)

	t.test("setDisc turns the disc parts about the clock's face axis, the body stays", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		local body = screen.Clock3D:FindFirstChild("ClockBody", true) :: BasePart
		local bodyBefore = body.CFrame
		local disc = screen.DiscParts[1]
		local discBefore = disc.CFrame
		DaySummaryController.setDisc(screen, 180)
		expect.near((body.CFrame.Position - bodyBefore.Position).Magnitude, 0)
		expect.near((disc.Position - discBefore.Position).Magnitude, 0) -- turns in place
		expect.near(disc.CFrame.UpVector:Dot(discBefore.UpVector), -1, 1e-4) -- upside down
		expect.near(disc.CFrame.LookVector:Dot(discBefore.LookVector), 1, 1e-4) -- same face axis
		DaySummaryController.setDisc(screen, 0)
		expect.near(disc.CFrame.UpVector:Dot(discBefore.UpVector), 1, 1e-4) -- back to night
		screen.Gui:Destroy()
	end)

	t.test("discCFrame: 0 keeps the rest pose, 90 is a quarter turn about the face axis", function()
		local rest = CFrame.new(1, 2, 3)
		expect.near((DaySummaryController.discCFrame(rest, 0).Position - rest.Position).Magnitude, 0)
		local q = DaySummaryController.discCFrame(rest, 90)
		expect.near(math.abs(q.UpVector:Dot(rest.RightVector)), 1, 1e-4)
		expect.near(q.LookVector:Dot(rest.LookVector), 1, 1e-4)
	end)

	-- No side to side sway any more (user, 2026-12-02): one still camera, a little from above.
	t.test("cameraCFrame looks at the clock's face from the front, a little from above", function()
		local cfg = Config.DaySummary
		local cam = DaySummaryController.cameraCFrame(cfg, 2)
		expect.truthy(cam.Position.Z < 0) -- the model's face looks to -Z
		expect.truthy(cam.Position.Y > 0) -- from above
		expect.near(cam.Position.X, 0) -- straight on, not swung to a side
		expect.truthy(cam.LookVector.Z > 0.9)
		expect.near(cam.Position.Magnitude, cfg.CameraDistance * 2, 1e-3)
	end)

	-- The clock is as wide as the stats panel (user, 2026-12-02).
	t.test("the clock seen in its frame is as wide as the panel", function()
		local cfg = Config.DaySummary
		local screen = DaySummaryController.makeScreen(fakeClock())
		local seen = screen.Clock.Size.X.Offset / (cfg.CameraDistance * math.tan(math.rad(cfg.CameraFov / 2)))
		expect.near(seen, screen.Window.Size.X.Offset, 1)
		screen.Gui:Destroy()
	end)

	-- The panel lies over the lower half of the clock; the clock keeps its full size.
	t.test("the panel is drawn over the clock", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		expect.truthy(screen.Window.ZIndex > screen.Clock.ZIndex)
		screen.Gui:Destroy()
	end)

	t.test("play: after the turn the clock keeps its size and the panel's top is at its centre", function()
		local cfg = Config.DaySummary
		local screen = DaySummaryController.makeScreen(fakeClock())
		DaySummaryController.play(screen, DaySummary.view(2, FULL))
		local tl = DaySummary.timeline(5, cfg)
		task.wait(tl.ClockEnd + cfg.RowStepSeconds + 0.3) -- the panel has slid in
		local s = screen.WindowScale.Scale
		expect.near(screen.ClockScale.Scale, s, 1e-3) -- not shrunk
		expect.near(screen.Window.Position.Y.Scale, screen.Clock.Position.Y.Scale)
		expect.near(screen.Window.Position.Y.Offset, screen.Clock.Position.Y.Offset, 0.5)
		DaySummaryController.hide(screen)
		screen.Gui:Destroy()
	end)

	t.test("fill: ticks, counts, the quota bar, the MVP face and the money", function()
		local screen = DaySummaryController.makeScreen()
		local shown = DaySummaryController.fill(screen, DaySummary.view(3, FULL))
		expect.equal(#shown, 5)
		expect.equal(shown[1], screen.Rows.Mandatory)
		expect.equal(shown[5], screen.Rows.Earnings)
		expect.equal(screen.Headline.Text, "CYCLE 3 COMPLETE")
		expect.equal(screen.WindowTitle.Text, "MISSION REPORT · CYCLE 3")

		expect.equal(screen.Rows.Mandatory:FindFirstChild("Icon", true).Image, Config.DaySummary.CheckImage)
		expect.equal(screen.Rows.Quota:FindFirstChild("Icon", true).Image, Config.DaySummary.CrossImage)
		expect.equal(screen.Rows.Optional:FindFirstChild("Value", true).Text, "1/3")

		local lit = 0
		for _, pip in screen.Rows.Optional:FindFirstChild("Pips", true):GetChildren() do
			if pip:IsA("Frame") then
				lit += if pip:GetAttribute("Lit") then 1 else 0
			end
		end
		expect.equal(lit, 1)

		local bar = screen.Rows.Quota:FindFirstChild("Fill", true)
		expect.near(bar.Size.X.Scale, 41200 / 44500)
		expect.equal(screen.Rows.Quota:FindFirstChild("Detail", true).Text, "Required 445,000 km · Flown 412,000 km")

		expect.equal(screen.Rows.Mvp:FindFirstChild("Face", true).Image, DaySummaryController.faceImage(123))
		expect.equal(screen.Rows.Mvp:FindFirstChild("Value", true).Text, "Alex")
		expect.equal(screen.Rows.Earnings:FindFirstChild("Value", true).Text, "+496")
		expect.equal(screen.Rows.Earnings:FindFirstChild("Detail", true).Text, "Distance +412 · Waste +150 · Fine -66")
		screen.Gui:Destroy()
	end)

	-- the route row (user, 2026-12-10): planets passed this cycle and the next one, from Config.Flight
	t.test("fill: the route row with the planets passed this cycle and the next one", function()
		local screen = DaySummaryController.makeScreen()
		local summary = table.clone(FULL)
		summary.Distance = 1000000
		summary.CycleDistance = 700000
		summary.PlanDistance = 2800000
		local shown = DaySummaryController.fill(screen, DaySummary.view(3, summary))
		expect.equal(#shown, 6)
		expect.equal(shown[4], screen.Rows.Route)
		expect.equal(screen.Rows.Route:FindFirstChild("Label").Text, "Route")
		local Flight = require(ReplicatedStorage.Shared.Flight)
		expect.equal(screen.Rows.Route:FindFirstChild("Detail", true).Text, Flight.routeText(1000000, 700000, Config.Flight))
		expect.equal(screen.Rows.Quota:FindFirstChild("Detail", true).Text, "Required 2.80M km · Flown 700,000 km")
		expect.near(screen.Rows.Quota:FindFirstChild("Fill", true).Size.X.Scale, 0.25) -- the bar matches the km
		screen.Gui:Destroy()
	end)

	t.test("fill: no quota row and no MVP row when the summary has none", function()
		local screen = DaySummaryController.makeScreen()
		local shown = DaySummaryController.fill(screen, DaySummary.view(1, { MandatoryDone = 0, MandatoryTotal = 2 }))
		expect.equal(#shown, 3)
		expect.equal(shown[2], screen.Rows.Optional)
		expect.equal(shown[3], screen.Rows.Earnings)
		expect.falsy(screen.Rows.Quota.Visible)
		expect.falsy(screen.Rows.Mvp.Visible)
		expect.equal(screen.Rows.Mandatory:FindFirstChild("Icon", true).Image, Config.DaySummary.CrossImage)
		screen.Gui:Destroy()
	end)

	-- Filled again the next evening: the rows from yesterday must not stay.
	t.test("fill twice: the second day's rows replace the first day's", function()
		local screen = DaySummaryController.makeScreen()
		DaySummaryController.fill(screen, DaySummary.view(3, FULL))
		DaySummaryController.fill(screen, DaySummary.view(4, { OptionalDone = 0, OptionalTotal = 3 }))
		expect.falsy(screen.Rows.Mvp.Visible)
		local lit = 0
		for _, pip in screen.Rows.Optional:FindFirstChild("Pips", true):GetChildren() do
			if pip:IsA("Frame") and pip:GetAttribute("Lit") then
				lit += 1
			end
		end
		expect.equal(lit, 0)
		screen.Gui:Destroy()
	end)

	-- A silly number of optional tasks must not draw hundreds of pips.
	t.test("fill: at most MAX_PIPS pips", function()
		local screen = DaySummaryController.makeScreen()
		DaySummaryController.fill(screen, DaySummary.view(1, { OptionalDone = 500, OptionalTotal = 1000 }))
		local pips = 0
		for _, pip in screen.Rows.Optional:FindFirstChild("Pips", true):GetChildren() do
			if pip:IsA("Frame") then
				pips += 1
			end
		end
		expect.equal(pips, DaySummaryController.MAX_PIPS)
		screen.Gui:Destroy()
	end)

	-- A new evening that starts while the old screen is still fading out must stay on screen.
	t.test("play right after hide: the fade-out does not hide the new screen", function()
		local screen = DaySummaryController.makeScreen(fakeClock())
		DaySummaryController.play(screen, DaySummary.view(1, {}))
		DaySummaryController.hide(screen)
		DaySummaryController.play(screen, DaySummary.view(2, {}))
		task.wait(1.2) -- longer than the fade-out
		expect.truthy(screen.Gui.Enabled)
		expect.near(screen.Back.BackgroundTransparency, 0) -- still black
		expect.truthy(screen.ClockScale.Scale > 0) -- the clock was not shrunk away
		DaySummaryController.hide(screen)
		screen.Gui:Destroy()
	end)

	t.test("faceImage: the avatar headshot thumbnail of a user", function()
		expect.equal(DaySummaryController.faceImage(123), "rbxthumb://type=AvatarHeadShot&id=123&w=150&h=150")
	end)

	-- Preview for testing (user, 2026-12-02): in Studio the screen shows PreviewSeconds after spawning.

	t.test("shouldPreview: only in Studio and only with a positive delay", function()
		expect.truthy(DaySummaryController.shouldPreview(true, 5))
		expect.falsy(DaySummaryController.shouldPreview(false, 5)) -- never in the live game
		expect.falsy(DaySummaryController.shouldPreview(true, nil)) -- switched off
		expect.falsy(DaySummaryController.shouldPreview(true, 0))
		expect.falsy(DaySummaryController.shouldPreview(true, -1))
		expect.falsy(DaySummaryController.shouldPreview(true, 0 / 0))
	end)

	t.test("previewSummary fills every row, with the player as the MVP", function()
		local summary = DaySummaryController.previewSummary({ DisplayName = "Alex", UserId = 123 } :: any)
		local view = DaySummary.view(3, summary)
		expect.deepEqual(DaySummary.rows(view), { "Mandatory", "Optional", "Quota", "Route", "Mvp", "Earnings" })
		expect.equal((view.Mvp :: any).UserId, 123)
		expect.equal((view.Mvp :: any).Name, "Alex")
		expect.truthy(view.Earnings.Sales > 0 and view.Earnings.Fine > 0) -- the whole breakdown shows
		expect.truthy((view.PlanDistance :: any) > (view.CycleDistance :: any)) -- the sample quota is missed
	end)
end
