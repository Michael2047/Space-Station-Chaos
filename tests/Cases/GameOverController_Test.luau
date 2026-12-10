-- Tests for StarterPlayerScripts.Client.GameOverController: the game-over scene on the client. A copy
-- of ReplicatedStorage.GameOverSet (the Blender stage: the old ship, its two halves, the tug, Earth) is
-- placed far from the map, the camera flies round it (GameOverScene); on a meltdown the ship breaks in
-- two, bankrupt it is towed home, out of fuel it goes dark and drifts; the other screens are hidden
-- meanwhile and come back after.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local GameOverController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.GameOverController)
	local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	-- A stand-in for the Blender stage, saved turned and somewhere odd, like an inserted model.
	local NAMES = { "Origin", "Earth", "Ship", "ShipOutline", "GlowWindows1", "GlowWindows2", "GlowBeacons", "GlowEngine",
		"FrontHalf", "FrontHalfOutline", "BackHalf", "BackHalfOutline", "Tug", "TugOutline", "GlowTug", "Cable", "Puff", "Ring" }
	local function fakeSet(): Model
		local model = Instance.new("Model")
		model.Name = "GameOverSet"
		local turn = CFrame.new(50, 7, -20) * CFrame.Angles(0, math.rad(88), 0)
		for _, name in NAMES do
			local part = Instance.new("Part")
			part.Name = name
			part.Size = Vector3.new(4, 4, 4)
			part.CFrame = turn * CFrame.new(if name == "Origin" then 0 else 10, 0, 0)
			part.Parent = model
		end
		return model
	end

	local ORIGIN = CFrame.new(20000, 300, 0)

	local function get(stage: any, name: string): BasePart
		return stage.Model:FindFirstChild(name) :: BasePart
	end

	t.test("makeStage: a copy placed with its Origin at the stage spot, level and unturned", function()
		local template = fakeSet()
		local stage = GameOverController.makeStage(template, ORIGIN)
		local origin = get(stage, "Origin")
		expect.near((origin.Position - ORIGIN.Position).Magnitude, 0, 1e-3)
		expect.near(origin.CFrame.LookVector:Dot(ORIGIN.LookVector), 1, 1e-4)
		expect.equal(template.Parent, nil) -- the original stays where it was
		expect.equal(origin.Transparency, 1)
		stage.Model:Destroy()
	end)

	-- Parts further than ~500 studs from the camera were not drawn at lower graphics quality: the stage
	-- is shrunk so the camera stays close.
	t.test("makeStage with a scale shrinks the stage about its Origin", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN, 0.5)
		local origin = get(stage, "Origin")
		local earth = get(stage, "Earth")
		expect.near((origin.Position - ORIGIN.Position).Magnitude, 0, 1e-3)
		expect.near((earth.Position - origin.Position).Magnitude, 5, 1e-3) -- 10 studs away before
		expect.near(earth.Size.X, 2, 1e-3)
		stage.Model:Destroy()
	end)

	t.test("makeStage: the parts stay put and touch nothing", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		for _, p in stage.Model:GetDescendants() do
			if p:IsA("BasePart") then
				expect.truthy(p.Anchored)
				expect.falsy(p.CanCollide)
				expect.falsy(p.CanQuery)
				expect.falsy(p.CanTouch)
			end
		end
		stage.Model:Destroy()
	end)

	t.test("makeStage: the whole ship shows; the halves, the tug and the cable wait; lights glow", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		for _, name in { "Ship", "ShipOutline", "GlowBeacons", "GlowEngine", "GlowWindows1" } do
			expect.equal(get(stage, name).Transparency, 0)
		end
		for _, name in { "FrontHalf", "FrontHalfOutline", "BackHalf", "BackHalfOutline", "Tug", "TugOutline", "GlowTug", "Cable" } do
			expect.equal(get(stage, name).Transparency, 1)
		end
		for _, name in { "GlowBeacons", "GlowEngine", "GlowWindows1", "GlowWindows2", "GlowTug" } do
			expect.equal(get(stage, name).Material, Enum.Material.Neon)
		end
		stage.Model:Destroy()
	end)

	-- Far parts are not drawn (Earth ~1000 studs from the camera was not, in Studio): Earth is a picture on
	-- a BillboardGui at the mesh's place (drawn at any distance, behind the nearer ship), the mesh hidden.
	t.test("makeStage: Earth is a picture as big as the mesh, behind nearer things, not lit", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN, 0.5)
		local earth = get(stage, "Earth")
		expect.equal(earth.Transparency, 1)
		local board = earth:FindFirstChildOfClass("BillboardGui")
		expect.truthy(board ~= nil)
		local b = board :: BillboardGui
		expect.equal(b.Adornee, earth)
		expect.falsy(b.AlwaysOnTop)
		expect.equal(b.LightInfluence, 0)
		expect.equal(b.Size, UDim2.new(earth.Size.X, 0, earth.Size.X, 0))
		local picture = b:FindFirstChildOfClass("ImageLabel")
		expect.truthy(picture ~= nil)
		expect.equal((picture :: ImageLabel).Image, Config.GameOver.EarthImageId)
		expect.equal((picture :: ImageLabel).BackgroundTransparency, 1)
		stage.Model:Destroy()
	end)

	-- Earth's picture is drawn over see-through things (the fading fireball): it hides in the blast's glare
	t.test("setEarthFade sets how see-through Earth's picture is; no Earth: nothing happens", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local picture = get(stage, "Earth"):FindFirstChildOfClass("BillboardGui"):FindFirstChildOfClass("ImageLabel") :: ImageLabel
		expect.equal(picture.ImageTransparency, 0)
		GameOverController.setEarthFade(stage, 0.4)
		expect.near(picture.ImageTransparency, 0.4, 1e-6)
		GameOverController.setEarthFade(stage, 0)
		expect.equal(picture.ImageTransparency, 0)
		get(stage, "Earth"):Destroy()
		GameOverController.setEarthFade(stage, 1)
		stage.Model:Destroy()
	end)

	t.test("makeStage: the effect templates are kept out of sight", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		expect.truthy(stage.Puff ~= nil and stage.Ring ~= nil)
		expect.equal((stage.Puff :: BasePart).Parent, nil)
		expect.equal((stage.Ring :: BasePart).Parent, nil)
		stage.Model:Destroy()
	end)

	t.test("setBroken swaps the whole ship for its two halves and back", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		GameOverController.setBroken(stage, true)
		for _, name in { "Ship", "ShipOutline", "GlowWindows1", "GlowWindows2", "GlowBeacons", "GlowEngine" } do
			expect.equal(get(stage, name).Transparency, 1)
		end
		for _, name in { "FrontHalf", "FrontHalfOutline", "BackHalf", "BackHalfOutline" } do
			expect.equal(get(stage, name).Transparency, 0)
		end
		expect.truthy(get(stage, "Earth"):FindFirstChildOfClass("BillboardGui") ~= nil) -- Earth's picture stays
		GameOverController.setBroken(stage, false)
		expect.equal(get(stage, "Ship").Transparency, 0)
		expect.equal(get(stage, "FrontHalf").Transparency, 1)
		stage.Model:Destroy()
	end)

	t.test("showGroup shows or hides the named parts; a missing name is skipped", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		GameOverController.showGroup(stage, { "Tug", "TugOutline", "Nothing" }, true)
		expect.equal(get(stage, "Tug").Transparency, 0)
		expect.equal(get(stage, "TugOutline").Transparency, 0)
		GameOverController.showGroup(stage, { "Tug" }, false)
		expect.equal(get(stage, "Tug").Transparency, 1)
		stage.Model:Destroy()
	end)

	-- the dead ship drifts, the tug flies in, the halves part: groups move about the stage's origin
	t.test("placeGroup moves parts about the origin (in stage studs, scaled); identity puts them back", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN, 0.5)
		local ship = get(stage, "Ship")
		local rest = ship.CFrame
		GameOverController.placeGroup(stage, { "Ship", "Nothing" }, CFrame.new(20, 0, 0))
		expect.near((ship.Position - (rest.Position + ORIGIN.RightVector * 10)).Magnitude, 0, 1e-3) -- 20 stage studs x 0.5
		GameOverController.placeGroup(stage, { "Ship" }, CFrame.Angles(0, 0, math.rad(90)))
		local offset = ship.Position - ORIGIN.Position
		local restOffset = rest.Position - ORIGIN.Position
		expect.near(offset.Magnitude, restOffset.Magnitude, 1e-3) -- turned about the origin
		GameOverController.placeGroup(stage, { "Ship" }, CFrame.identity)
		expect.near((ship.Position - rest.Position).Magnitude, 0, 1e-3)
		expect.near(ship.CFrame.LookVector:Dot(rest.LookVector), 1, 1e-4)
		stage.Model:Destroy()
	end)

	t.test("setWindowsLit: the first groups glow, the others go dark; red is the emergency light", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		GameOverController.setWindowsLit(stage, 1)
		expect.equal(get(stage, "GlowWindows1").Material, Enum.Material.Neon)
		expect.truthy(get(stage, "GlowWindows2").Material ~= Enum.Material.Neon)
		GameOverController.setWindowsLit(stage, 0)
		expect.truthy(get(stage, "GlowWindows1").Material ~= Enum.Material.Neon)
		GameOverController.setWindowsLit(stage, 2)
		expect.equal(get(stage, "GlowWindows2").Material, Enum.Material.Neon)
		local yellow = get(stage, "GlowWindows1").Color
		GameOverController.setWindowsLit(stage, 2, true)
		expect.equal(get(stage, "GlowWindows1").Material, Enum.Material.Neon)
		expect.truthy(get(stage, "GlowWindows1").Color ~= yellow)
		stage.Model:Destroy()
	end)

	t.test("setEngineGlow: full glow shows the engine flame, none hides it", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		GameOverController.setEngineGlow(stage, 1)
		expect.near(get(stage, "GlowEngine").Transparency, 0)
		GameOverController.setEngineGlow(stage, 0)
		expect.near(get(stage, "GlowEngine").Transparency, 1)
		GameOverController.setEngineGlow(stage, 0.5)
		local half = get(stage, "GlowEngine").Transparency
		expect.truthy(half > 0 and half < 1)
		stage.Model:Destroy()
	end)

	t.test("windowCount counts the window groups of the stage", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		expect.equal(GameOverController.windowCount(stage), 2)
		stage.Model:Destroy()
	end)

	t.test("the real GameOverSet: the ship, its halves, the tug, Earth and four window groups", function()
		local set = ReplicatedStorage:FindFirstChild(Config.GameOver.SetModel)
		expect.truthy(set ~= nil)
		for _, name in { "Origin", "Ship", "ShipOutline", "FrontHalf", "FrontHalfOutline", "BackHalf", "BackHalfOutline", "Tug", "TugOutline",
			"GlowTug", "Cable", "Earth", "GlowEngine", "GlowBeacons", "GlowWindows1", "GlowWindows2", "GlowWindows3", "GlowWindows4", "Puff", "Ring" } do
			expect.truthy((set :: Instance):FindFirstChild(name) ~= nil)
		end
		-- Earth stands where the towing heads (Config.GameOver.EarthPosition, from the Origin)
		local origin = (set :: Instance):FindFirstChild("Origin") :: BasePart
		local earth = (set :: Instance):FindFirstChild("Earth") :: BasePart
		local toEarth = origin.CFrame:VectorToObjectSpace(earth.Position - origin.Position)
		expect.near(toEarth.Unit:Dot(Config.GameOver.EarthPosition.Unit), 1, 0.01)
	end)

	t.test("cameraCFrame: the scene's camera, scaled with the stage and moved to its spot", function()
		local cfg = Config.GameOver
		local cam = GameOverController.cameraCFrame(ORIGIN, 0, cfg, false)
		local pos, look = GameOverScene.camera(0, cfg)
		local s = cfg.StageScale
		expect.near((cam.Position - ORIGIN:PointToWorldSpace(pos * s)).Magnitude, 0, 1e-3)
		local wanted = (ORIGIN:PointToWorldSpace(look * s) - cam.Position).Unit
		expect.near(cam.LookVector:Dot(wanted), 1, 1e-4)
	end)

	-- The place's haze (Atmosphere density 0.3) turned the far stage grey-blue: thinner during the scene.
	t.test("clearAir thins the Atmosphere and returns the old density; restoreAir puts it back", function()
		local lighting = Instance.new("Folder")
		local air = Instance.new("Atmosphere")
		air.Density = 0.3
		air.Parent = lighting
		local old = GameOverController.clearAir(lighting, 0.1)
		expect.near(air.Density, 0.1, 1e-4)
		expect.near(old :: number, 0.3, 1e-4)
		GameOverController.restoreAir(lighting, old)
		expect.near(air.Density, 0.3, 1e-4)
		expect.equal(GameOverController.clearAir(Instance.new("Folder"), 0.1), nil) -- no Atmosphere: nothing
		lighting:Destroy()
	end)

	-- The place is at midnight (ClockTime 0, the starry sky): the stage was nearly black. A brighter outdoor
	-- ambient and no exposure cut during the scene; the sky stays.
	t.test("lightStage brightens the outdoor light and returns the old values; restoreLight puts them back", function()
		local lighting = { OutdoorAmbient = Color3.fromRGB(70, 70, 70), ExposureCompensation = -0.3, ClockTime = 0 }
		local cfg = { OutdoorAmbient = Color3.fromRGB(170, 170, 180), ExposureCompensation = 0 }
		local saved = GameOverController.lightStage(lighting, cfg)
		expect.equal(lighting.OutdoorAmbient, cfg.OutdoorAmbient)
		expect.equal(lighting.ExposureCompensation, 0)
		expect.equal(lighting.ClockTime, 0) -- the night sky stays
		GameOverController.restoreLight(lighting, saved)
		expect.equal(lighting.OutdoorAmbient, Color3.fromRGB(70, 70, 70))
		expect.near(lighting.ExposureCompensation, -0.3, 1e-6)
		GameOverController.restoreLight(lighting, nil) -- nothing saved: nothing happens
		expect.near(lighting.ExposureCompensation, -0.3, 1e-6)
	end)

	-- Some screens turn themselves back on (the inventory bar did): hiding again catches them.
	t.test("hideScreens again hides a screen that came back on", function()
		local holder = Instance.new("Folder")
		local bar = Instance.new("ScreenGui")
		bar.Name = "Inventory"
		bar.Parent = holder
		GameOverController.hideScreens(holder, {})
		bar.Enabled = true -- its controller turned it back on
		local again = GameOverController.hideScreens(holder, {})
		expect.equal(#again, 1)
		expect.falsy(bar.Enabled)
		holder:Destroy()
	end)

	-- The HUD (timer, task list, minimap...) must not lie over the scene; it comes back after.
	t.test("hideScreens hides the other shown screens; showScreens brings back only those", function()
		local holder = Instance.new("Folder")
		local function gui(name: string, enabled: boolean): ScreenGui
			local g = Instance.new("ScreenGui")
			g.Name = name
			g.Enabled = enabled
			g.Parent = holder
			return g
		end
		local hud = gui("DayGui", true)
		local off = gui("ShopGui", false)
		local keep = gui("ShiftGui", true)
		local hidden = GameOverController.hideScreens(holder, { ShiftGui = true })
		expect.falsy(hud.Enabled)
		expect.falsy(off.Enabled)
		expect.truthy(keep.Enabled)
		GameOverController.showScreens(hidden)
		expect.truthy(hud.Enabled)
		expect.falsy(off.Enabled) -- it was off before: it stays off
		holder:Destroy()
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby and no "CYCLE N COMPLETE" screen; straight to the
	-- ship with the bail-out window, then the towing
	t.test("keepShown: the end screen and the bail-out window stay over the scene", function()
		local keep = GameOverController.keepShown()
		expect.truthy(keep.ShiftGui)
		expect.truthy(keep.BankruptGui)
		expect.truthy(keep.GameOverFlash)
	end)
end
