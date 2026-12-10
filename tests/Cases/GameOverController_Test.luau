-- Tests for StarterPlayerScripts.Client.GameOverController: the game-over scene on the client. A copy
-- of ReplicatedStorage.GameOverSet (the Blender stage) is placed far from the map, the camera flies
-- over it (GameOverScene), on a meltdown the station turns into ruins; the other screens are hidden
-- meanwhile and come back after.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local GameOverController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.GameOverController)
	local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	-- A stand-in for the Blender stage, saved turned and somewhere odd, like an inserted model.
	local function fakeSet(): Model
		local model = Instance.new("Model")
		model.Name = "GameOverSet"
		local turn = CFrame.new(50, 7, -20) * CFrame.Angles(0, math.rad(88), 0)
		for _, name in { "Origin", "Land", "Station", "StationOutline", "GlowWindows1", "GlowWindows2", "GlowBeacons", "Ruins", "RuinsOutline", "Scorch", "Puff", "Ring",
			"Gate", "GateOutline", "ClosedSign", "ClosedSignOutline", "Chain", "ChainOutline", "Padlock", "PadlockOutline" } do
			local part = Instance.new("Part")
			part.Name = name
			part.Size = Vector3.new(4, 4, 4)
			part.CFrame = turn * CFrame.new(if name == "Origin" then 0 else 10, 0, 0)
			part.Parent = model
		end
		return model
	end

	local ORIGIN = CFrame.new(20000, 300, 0)

	t.test("makeStage: a copy placed with its Origin at the stage spot, level and unturned", function()
		local template = fakeSet()
		local stage = GameOverController.makeStage(template, ORIGIN)
		local origin = stage.Model:FindFirstChild("Origin") :: BasePart
		expect.near((origin.Position - ORIGIN.Position).Magnitude, 0, 1e-3)
		expect.near(origin.CFrame.LookVector:Dot(ORIGIN.LookVector), 1, 1e-4)
		expect.equal(template.Parent, nil) -- the original stays where it was
		expect.equal(origin.Transparency, 1)
		stage.Model:Destroy()
	end)

	-- Parts further than ~500 studs from the camera were not drawn at lower graphics quality (the cloud's
	-- stem, the fires, the smoke): the stage is shrunk so the camera stays close.
	t.test("makeStage with a scale shrinks the stage about its Origin", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN, 0.5)
		local origin = stage.Model:FindFirstChild("Origin") :: BasePart
		local land = stage.Model:FindFirstChild("Land") :: BasePart
		expect.near((origin.Position - ORIGIN.Position).Magnitude, 0, 1e-3)
		expect.near((land.Position - origin.Position).Magnitude, 5, 1e-3) -- 10 studs away before
		expect.near(land.Size.X, 2, 1e-3)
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

	t.test("makeStage: the whole station shows, the ruins wait; lights glow", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local m = stage.Model
		expect.equal((m:FindFirstChild("Station") :: BasePart).Transparency, 0)
		expect.equal((m:FindFirstChild("Ruins") :: BasePart).Transparency, 1)
		expect.equal((m:FindFirstChild("Scorch") :: BasePart).Transparency, 1)
		expect.equal((m:FindFirstChild("GlowBeacons") :: BasePart).Material, Enum.Material.Neon)
		expect.equal((m:FindFirstChild("GlowWindows1") :: BasePart).Material, Enum.Material.Neon)
		expect.equal((m:FindFirstChild("GlowWindows2") :: BasePart).Material, Enum.Material.Neon)
		stage.Model:Destroy()
	end)

	t.test("makeStage: the effect templates are kept out of sight", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		expect.truthy(stage.Puff ~= nil and stage.Ring ~= nil)
		expect.equal(stage.Puff.Parent, nil)
		expect.equal(stage.Ring.Parent, nil)
		stage.Model:Destroy()
	end)

	t.test("setRuined swaps the station for the ruins and back", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local m = stage.Model
		GameOverController.setRuined(stage, true)
		for _, name in { "Station", "StationOutline", "GlowWindows1", "GlowWindows2", "GlowBeacons", "Gate", "GateOutline" } do
			expect.equal((m:FindFirstChild(name) :: BasePart).Transparency, 1)
		end
		for _, name in { "Ruins", "RuinsOutline", "Scorch" } do
			expect.equal((m:FindFirstChild(name) :: BasePart).Transparency, 0)
		end
		GameOverController.setRuined(stage, false)
		expect.equal((m:FindFirstChild("Station") :: BasePart).Transparency, 0)
		expect.equal((m:FindFirstChild("Ruins") :: BasePart).Transparency, 1)
		stage.Model:Destroy()
	end)

	-- bankruptcy: the closing pieces (sign, chain, padlock) wait hidden; the sign says CLOSED
	t.test("makeStage: the closing pieces wait hidden; the sign says CLOSED on its front", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local m = stage.Model
		for _, name in { "ClosedSign", "ClosedSignOutline", "Chain", "ChainOutline", "Padlock", "PadlockOutline" } do
			expect.equal((m:FindFirstChild(name) :: BasePart).Transparency, 1)
		end
		expect.equal((m:FindFirstChild("Gate") :: BasePart).Transparency, 0)
		local gui = (m:FindFirstChild("ClosedSign") :: BasePart):FindFirstChildOfClass("SurfaceGui")
		expect.truthy(gui ~= nil)
		expect.equal((gui :: SurfaceGui).Face, Enum.NormalId.Front)
		local label = (gui :: SurfaceGui):FindFirstChildOfClass("TextLabel")
		expect.equal((label :: TextLabel).Text, "CLOSED")
		expect.falsy((gui :: SurfaceGui).Enabled) -- hidden with the sign
		stage.Model:Destroy()
	end)

	t.test("showPiece shows a closing piece with its outline (and the sign's text)", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local m = stage.Model
		GameOverController.showPiece(stage, "ClosedSign", true)
		expect.equal((m:FindFirstChild("ClosedSign") :: BasePart).Transparency, 0)
		expect.equal((m:FindFirstChild("ClosedSignOutline") :: BasePart).Transparency, 0)
		expect.truthy(((m:FindFirstChild("ClosedSign") :: BasePart):FindFirstChildOfClass("SurfaceGui") :: SurfaceGui).Enabled)
		GameOverController.showPiece(stage, "ClosedSign", false)
		expect.equal((m:FindFirstChild("ClosedSign") :: BasePart).Transparency, 1)
		GameOverController.showPiece(stage, "Nothing", true) -- a missing piece: nothing happens
		stage.Model:Destroy()
	end)

	t.test("setWindowsLit: the first groups glow, the others go dark", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		local m = stage.Model
		GameOverController.setWindowsLit(stage, 1)
		expect.equal((m:FindFirstChild("GlowWindows1") :: BasePart).Material, Enum.Material.Neon)
		expect.truthy((m:FindFirstChild("GlowWindows2") :: BasePart).Material ~= Enum.Material.Neon)
		GameOverController.setWindowsLit(stage, 0)
		expect.truthy((m:FindFirstChild("GlowWindows1") :: BasePart).Material ~= Enum.Material.Neon)
		GameOverController.setWindowsLit(stage, 2)
		expect.equal((m:FindFirstChild("GlowWindows2") :: BasePart).Material, Enum.Material.Neon)
		stage.Model:Destroy()
	end)

	t.test("windowCount counts the window groups of the stage", function()
		local stage = GameOverController.makeStage(fakeSet(), ORIGIN)
		expect.equal(GameOverController.windowCount(stage), 2)
		stage.Model:Destroy()
	end)

	t.test("the real GameOverSet has the closing parts and four window groups", function()
		local set = ReplicatedStorage:FindFirstChild(Config.GameOver.SetModel)
		expect.truthy(set ~= nil)
		for _, name in { "Gate", "GateOutline", "ClosedSign", "ClosedSignOutline", "Chain", "ChainOutline", "Padlock", "PadlockOutline",
			"GlowWindows1", "GlowWindows2", "GlowWindows3", "GlowWindows4", "Station", "Ruins", "Origin", "Puff", "Ring" } do
			expect.truthy((set :: Instance):FindFirstChild(name) ~= nil)
		end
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
	-- bankruptcy (user, 2026-12-07): no lullaby and no "DAY N COMPLETE" screen; straight to the
	-- station's gate with the bail-out window, then the closing
	t.test("keepShown: the end screen and the bail-out window stay over the scene", function()
		local keep = GameOverController.keepShown()
		expect.truthy(keep.ShiftGui)
		expect.truthy(keep.BankruptGui)
		expect.truthy(keep.GameOverFlash)
	end)
end
