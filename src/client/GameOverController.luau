--!strict
-- The game-over scene behind the end-of-mission screen (user's picks, 2026-12-10). On DayEvent
-- "RoundOver" this client copies ReplicatedStorage.GameOverSet (the Blender stage: the old ship whole
-- and in two halves, the mission-control tug, Earth far behind) to Config.GameOver.StageOrigin, far from
-- the map, and flies its camera round it (timeline: Shared.GameOverScene).
-- Meltdown: a close-up with blinking red lights and the siren; the engine blows up (white flash, shake,
-- shockwave rings, a fireball that fades fast, debris) and the ship breaks in two while the camera
-- pulls back; at the wide shot the stats appear (ShiftController); then a loop: the halves and the
-- debris drift and spin, small fires on the broken ends throw sparks, the camera circles.
-- Bankrupt: towed home (GameOverScene closing): the window groups go dark one by one, the engine glow
-- dies, the red lights go out, the tug flies in from Earth, the cable goes on, the tug tows the ship
-- toward Earth and the camera watches them go.
-- OutOfFuel: the engine sputters and dies, the windows turn red, the dead ship drifts away and rolls.
-- Everyone dead: the same flight round the whole ship, its lights blinking.
-- Meanwhile the other screens (HUD, minimap...) are hidden; "DayStart" (the new mission) puts back the
-- camera and the screens and removes the stage. Only looks: the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local DaySummary = require(ReplicatedStorage.Shared.DaySummary)
local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
local Palette = require(ReplicatedStorage.Shared.Palette)

local GameOverController = {}

local WINDOWS = { "GlowWindows1", "GlowWindows2", "GlowWindows3", "GlowWindows4" }
-- the whole ship: moves as one (the drift, the towing), gone at the blast
local SHIP = { "Ship", "ShipOutline", "GlowBeacons", "GlowEngine", table.unpack(WINDOWS) }
local FRONT_HALF = { "FrontHalf", "FrontHalfOutline" }
local BACK_HALF = { "BackHalf", "BackHalfOutline" }
local TUG = { "Tug", "TugOutline", "GlowTug" }
local CABLE = { "Cable" }
local DARK_WINDOW = Palette.Outline
local HOT = Palette.HazardYellow
local WARM = Palette.RustOrange
local ENGINE_BLUE = Color3.fromHex("6FE6FF") -- Core Glow
local RENDER_NAME = "GameOverCamera"
local KEEP_SHOWN = { ShiftGui = true, GameOverFlash = true, BankruptGui = true } -- the bail-out window over the ship

function GameOverController.keepShown(): { [string]: boolean }
	return table.clone(KEEP_SHOWN)
end

export type Stage = {
	Model: Model,
	Origin: CFrame,
	Scale: number,
	Rest: { [BasePart]: CFrame }, -- each part's place relative to Origin (world studs), for placeGroup
	Puff: BasePart?, -- templates the effects copy (kept out of the world)
	Ring: BasePart?,
}

local function part(stage: Stage, name: string): BasePart?
	local p = stage.Model:FindFirstChild(name)
	return if p and p:IsA("BasePart") then p else nil
end

-- Copies the stage and places it with its Origin part at `origin`, level and unturned, whatever pose
-- the model was saved in, shrunk by `scale` about the Origin (Config.GameOver.StageScale: far small
-- parts are not drawn at lower graphics quality, so the camera must stay close). Everything is
-- anchored and touches nothing; the halves, the tug and the cable wait hidden.
function GameOverController.makeStage(template: Model, origin: CFrame, scale: number?): Stage
	local s = scale or 1
	local copy = template:Clone()
	local anchor = copy:FindFirstChild("Origin")
	local from = if anchor and anchor:IsA("BasePart") then anchor.CFrame else copy:GetPivot()
	local move = origin * from:Inverse()
	local rest: { [BasePart]: CFrame } = {}
	for _, p in copy:GetDescendants() do
		if p:IsA("BasePart") then
			local placed = move * p.CFrame
			local offset = origin:PointToObjectSpace(placed.Position) * s
			p.Size *= s
			p.CFrame = origin * CFrame.new(offset) * (origin.Rotation:Inverse() * placed.Rotation)
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			rest[p] = origin:ToObjectSpace(p.CFrame)
		end
	end
	if anchor and anchor:IsA("BasePart") then
		anchor.Transparency = 1
	end
	local stage: Stage = { Model = copy, Origin = origin, Scale = s, Rest = rest, Puff = nil, Ring = nil }
	-- the effect templates leave the world; the effects copy them
	local function takeOut(name: string): BasePart?
		local p = part(stage, name)
		if p then
			p.Parent = nil
			if p:IsA("MeshPart") then
				p.TextureID = "" -- the game colours them
			end
		end
		return p
	end
	stage.Puff = takeOut("Puff")
	stage.Ring = takeOut("Ring")
	-- Earth: far parts are not drawn (~1000 studs away), a BillboardGui is; it stays behind nearer things
	local earth = part(stage, "Earth")
	if earth then
		earth.Transparency = 1
		local board = Instance.new("BillboardGui")
		board.Name = "EarthPicture"
		board.Adornee = earth
		board.AlwaysOnTop = false
		board.LightInfluence = 0
		board.Size = UDim2.new(earth.Size.X, 0, earth.Size.X, 0) -- studs: as big as the mesh
		local picture = Instance.new("ImageLabel")
		picture.Size = UDim2.fromScale(1, 1)
		picture.BackgroundTransparency = 1
		picture.Image = Config.GameOver.EarthImageId
		picture.Parent = board
		board.Parent = earth
	end
	for name, color in { GlowBeacons = Palette.AlarmRed, GlowEngine = ENGINE_BLUE, GlowTug = Palette.HazardYellow } do
		local p = part(stage, name)
		if p then
			p.Material = Enum.Material.Neon
			p.Color = color
			p.CastShadow = false
		end
	end
	GameOverController.setWindowsLit(stage, #WINDOWS)
	GameOverController.setBroken(stage, false)
	GameOverController.showGroup(stage, TUG, false)
	GameOverController.showGroup(stage, CABLE, false)
	return stage
end

-- How many window groups the stage has (GlowWindows1, 2, ...).
function GameOverController.windowCount(stage: Stage): number
	local n = 0
	while part(stage, "GlowWindows" .. (n + 1)) do
		n += 1
	end
	return n
end

-- Groups 1..lit glow (yellow, or red: the emergency light out of fuel), the others are dark glass.
function GameOverController.setWindowsLit(stage: Stage, lit: number, red: boolean?)
	for i, name in WINDOWS do
		local p = part(stage, name)
		if p then
			local on = i <= lit
			p.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			p.Color = if not on then DARK_WINDOW elseif red then Palette.AlarmRed else Palette.HazardYellow
		end
	end
end

-- The named parts shown or hidden (missing names are skipped).
function GameOverController.showGroup(stage: Stage, names: { string }, shown: boolean)
	for _, name in names do
		local p = part(stage, name)
		if p then
			p.Transparency = if shown then 0 else 1
		end
	end
end

-- The whole ship or its two halves.
function GameOverController.setBroken(stage: Stage, broken: boolean)
	GameOverController.showGroup(stage, SHIP, not broken)
	GameOverController.showGroup(stage, FRONT_HALF, broken)
	GameOverController.showGroup(stage, BACK_HALF, broken)
end

-- Puts the named parts at `pose` (stage studs, full size, about the Origin) in front of their resting
-- places: identity = where they were built.
function GameOverController.placeGroup(stage: Stage, names: { string }, pose: CFrame)
	local moved = CFrame.new(pose.Position * stage.Scale) * pose.Rotation
	for _, name in names do
		local p = part(stage, name)
		local rest = p and stage.Rest[p]
		if p and rest then
			p.CFrame = stage.Origin * moved * rest
		end
	end
end

-- How see-through Earth's picture is (0 = clear, 1 = gone): it hides in the blast's glare, because a
-- picture is drawn over see-through parts (the fading fireball) even when they are nearer.
function GameOverController.setEarthFade(stage: Stage, transparency: number)
	local earth = part(stage, "Earth")
	local board = earth and earth:FindFirstChildOfClass("BillboardGui")
	local picture = board and board:FindFirstChildOfClass("ImageLabel")
	if picture then
		picture.ImageTransparency = transparency
	end
end

-- The engine's blue flame: glow 1 = full, 0 = out.
function GameOverController.setEngineGlow(stage: Stage, glow: number)
	local p = part(stage, "GlowEngine")
	if p then
		p.Transparency = 1 - math.clamp(glow, 0, 1)
	end
end

-- The scene's camera at time t, scaled with the stage and moved to its spot (shaking on a meltdown).
function GameOverController.cameraCFrame(origin: CFrame, t: number, cfg: any, explosion: boolean): CFrame
	local pos, look = GameOverScene.camera(t, cfg)
	if explosion then
		pos += GameOverScene.shake(t, cfg)
	end
	local s = cfg.StageScale or 1 -- the scene is in full-size studs; the stage is shrunk
	return CFrame.lookAt(origin:PointToWorldSpace(pos * s), origin:PointToWorldSpace(look * s))
end

-- The towing's camera (bankruptcy). approach: the evening's first flight from above to the close shot
-- (t = the scene's clock) instead of the towing.
function GameOverController.closingCameraCFrame(origin: CFrame, t: number, cfg: any, approach: boolean?): CFrame
	local pos, look
	if approach then
		pos, look = GameOverScene.approachCamera(t, cfg)
	else
		pos, look = GameOverScene.closingCamera(t, cfg)
	end
	local s = cfg.StageScale or 1
	return CFrame.lookAt(origin:PointToWorldSpace(pos * s), origin:PointToWorldSpace(look * s))
end

-- Hides every shown ScreenGui in `container` except the ones named in `keep`; returns what it hid.
function GameOverController.hideScreens(container: Instance, keep: { [string]: boolean }): { ScreenGui }
	local hidden: { ScreenGui } = {}
	for _, g in container:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled and not keep[g.Name] then
			g.Enabled = false
			table.insert(hidden, g)
		end
	end
	return hidden
end

-- Thins the Atmosphere in `lighting` (a haze greys out the far stage); returns the old density, or nil
-- when there is no Atmosphere.
function GameOverController.clearAir(lighting: Instance, density: number): number?
	local air = lighting:FindFirstChildOfClass("Atmosphere")
	if air == nil then
		return nil
	end
	local old = air.Density
	air.Density = density
	return old
end

function GameOverController.restoreAir(lighting: Instance, old: number?)
	local air = lighting:FindFirstChildOfClass("Atmosphere")
	if air and old then
		air.Density = old
	end
end

-- Lights the stage at the place's midnight (the starry sky stays): a brighter outdoor ambient and no
-- exposure cut (cfg.OutdoorAmbient, cfg.ExposureCompensation). Returns the old values for restoreLight.
export type SavedLight = { OutdoorAmbient: Color3, ExposureCompensation: number }

function GameOverController.lightStage(lighting: any, cfg: any): SavedLight
	local saved = { OutdoorAmbient = lighting.OutdoorAmbient, ExposureCompensation = lighting.ExposureCompensation }
	lighting.OutdoorAmbient = cfg.OutdoorAmbient
	lighting.ExposureCompensation = cfg.ExposureCompensation
	return saved
end

function GameOverController.restoreLight(lighting: any, saved: SavedLight?)
	if saved then
		lighting.OutdoorAmbient = saved.OutdoorAmbient
		lighting.ExposureCompensation = saved.ExposureCompensation
	end
end

function GameOverController.showScreens(hidden: { ScreenGui })
	for _, g in hidden do
		if g.Parent then
			g.Enabled = true
		end
	end
end

-- ---------- the running scene ----------

local function newPuff(stage: Stage, parent: Instance, color: Color3, size: number, neon: boolean): BasePart
	local template = stage.Puff
	local p: BasePart
	if template then
		p = template:Clone()
	else
		local ball = Instance.new("Part")
		ball.Shape = Enum.PartType.Ball
		p = ball
	end
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Color = color
	p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.Size = Vector3.one * size
	p.Parent = parent
	return p
end

local function sound(parent: Instance, id: string, volume: number, looped: boolean): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.Looped = looped
	s.Parent = parent -- not in a part: heard everywhere
	return s
end

type Running = {
	Stage: Stage,
	Folder: Folder,
	Flash: ScreenGui,
	Hidden: { ScreenGui },
	SavedFov: number,
	SavedAir: number?,
	SavedLight: SavedLight,
	Holding: boolean, -- the bail-out wait: the towing stands still at the close shot (hold)
	CloseAt: number?, -- the scene's clock when the towing began (closing only)
	Started: number,
}

local running: Running? = nil

function GameOverController.stop()
	local r = running
	if r == nil then
		return
	end
	running = nil
	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_NAME)
	end)
	r.Folder:Destroy()
	r.Flash:Destroy()
	GameOverController.showScreens(r.Hidden)
	GameOverController.restoreAir(game:GetService("Lighting"), r.SavedAir)
	GameOverController.restoreLight(game:GetService("Lighting"), r.SavedLight)
	local camera = workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = r.SavedFov
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
end

-- hold: the bankrupt ship waits, still lit (the bail-out window is open): the towing begins when the
-- mission is lost (RoundOver "Bankrupt": roundOver) and the scene goes with the morning if it is paid.
function GameOverController.play(reason: any, hold: boolean?)
	GameOverController.stop()
	local cfg = Config.GameOver
	local template = ReplicatedStorage:FindFirstChild(cfg.SetModel)
	if template == nil or not template:IsA("Model") then
		warn("[GameOver] no " .. cfg.SetModel .. " model in ReplicatedStorage: no scene behind the end screen")
		return
	end
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local closing = GameOverScene.isClosing(reason) or hold == true
	local why = if closing then "Bankrupt" else reason
	local explosion = GameOverScene.isExplosion(why)
	local dark = GameOverScene.isOutOfFuel(why)
	local tl = GameOverScene.timeline(cfg)
	local origin = CFrame.new(cfg.StageOrigin)
	local S = cfg.StageScale
	local function at(v: Vector3): Vector3 -- a point of the scene (full-size studs) in the world
		return origin:PointToWorldSpace(v * S)
	end
	local stage = GameOverController.makeStage(template, origin, S)

	local folder = Instance.new("Folder")
	folder.Name = "GameOverStage"
	stage.Model.Parent = folder
	local effects = Instance.new("Folder")
	effects.Name = "Effects"
	effects.Parent = folder
	folder.Parent = workspace

	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local flashGui = Instance.new("ScreenGui")
	flashGui.Name = "GameOverFlash"
	flashGui.IgnoreGuiInset = true
	flashGui.ResetOnSpawn = false
	flashGui.DisplayOrder = 49 -- under the end screen (ShiftController, 50)
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Palette.PaperCream
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.Parent = flashGui
	flashGui.Parent = playerGui

	local r: Running = {
		Stage = stage,
		Folder = folder,
		Flash = flashGui,
		Hidden = GameOverController.hideScreens(playerGui, KEEP_SHOWN),
		SavedFov = camera.FieldOfView,
		SavedAir = GameOverController.clearAir(game:GetService("Lighting"), cfg.AtmosphereDensity),
		SavedLight = GameOverController.lightStage(game:GetService("Lighting"), cfg),
		Holding = hold == true,
		CloseAt = if hold == true then nil else 0,
		Started = os.clock(),
	}
	running = r
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = cfg.CameraFov

	local siren = sound(folder, cfg.SirenSoundId, 0.5, true)
	local boom = sound(folder, cfg.ExplosionSoundId, 1, false)
	local fire = sound(folder, cfg.FireSoundId, 0.45, true)
	if explosion then
		siren:Play()
	end

	-- the pieces of the blast, made at the start and shown on time
	local rnd = Random.new(7)
	local rings: { BasePart } = {}
	-- the fireball: a hot core and a cluster of puffs round it (one big ball read as a flat polygon)
	local fireball: { { Part: BasePart, Offset: Vector3, Scale: number, Core: boolean } } = {}
	local debris: { { Part: BasePart, V0: Vector3, Spin: Vector3, From: Vector3 } } = {}
	local fires: { { Side: number, Spot: Vector3, Parts: { BasePart }, Phase: number } } = {}
	if explosion then
		for i = 1, cfg.RingCount do
			local ring: BasePart = if stage.Ring then stage.Ring:Clone() else Instance.new("Part")
			ring.Anchored, ring.CanCollide, ring.CanQuery, ring.CanTouch, ring.CastShadow = true, false, false, false, false
			ring.Material = Enum.Material.Neon
			ring.Color = if i == 1 then Palette.PaperCream else HOT
			ring.Transparency = 1
			ring.Parent = effects
			rings[i] = ring
		end
		local core = newPuff(stage, effects, HOT, 1, true)
		core.Transparency = 1
		table.insert(fireball, { Part = core, Offset = Vector3.zero, Scale = 0.55, Core = true })
		for _ = 1, 7 do
			local puff = newPuff(stage, effects, WARM, 1, true)
			puff.Transparency = 1
			puff.CFrame = CFrame.Angles(rnd:NextNumber(0, 6), rnd:NextNumber(0, 6), rnd:NextNumber(0, 6))
			table.insert(fireball, { Part = puff, Offset = rnd:NextUnitVector() * rnd:NextNumber(0.2, 0.32), Scale = rnd:NextNumber(0.45, 0.65), Core = false })
		end
		for _ = 1, cfg.DebrisCount do
			local d = Instance.new("Part")
			d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch = true, false, false, false
			d.Size = Vector3.new(rnd:NextNumber(3, 9), rnd:NextNumber(1.5, 4), rnd:NextNumber(3, 9)) * S
			d.Color = if rnd:NextNumber() < 0.5 then Palette.Graphite else Palette.SteelGray
			d.Transparency = 1
			d.Parent = effects
			local dir = rnd:NextUnitVector()
			table.insert(debris, {
				Part = d,
				V0 = dir * rnd:NextNumber(0.3, 1) * cfg.DebrisSpeed,
				Spin = Vector3.new(rnd:NextNumber(-2, 2), rnd:NextNumber(-2, 2), rnd:NextNumber(-2, 2)),
				From = cfg.BlastPoint + Vector3.new(rnd:NextNumber(-40, 0), rnd:NextNumber(-15, 15), rnd:NextNumber(-15, 15)),
			})
		end
		for _, spot in cfg.FireSpots do
			local parts = {
				newPuff(stage, effects, Palette.AlarmRed, 6, true),
				newPuff(stage, effects, WARM, 4.5, true),
				newPuff(stage, effects, HOT, 3, true),
			}
			for _, p in parts do
				p.Transparency = 1
			end
			table.insert(fires, { Side = spot.Side, Spot = spot.Spot, Parts = parts, Phase = rnd:NextNumber(0, 6) })
		end
	end
	local sparks: { { Part: BasePart, Born: number, From: Vector3, Dir: Vector3 } } = {}
	local nextSpark = tl.BlastAt + 1

	-- a broken half's pose at time t (side -1: the nose half, +1: the engine half)
	local function halfPose(side: number, t: number): CFrame
		return GameOverScene.halfPose(side, t, cfg)
	end

	-- the towing (bankruptcy)
	local windowCount = GameOverController.windowCount(stage)
	local litNow = -1
	local function stepClosing(t: number)
		local tc = GameOverScene.closingTime(t, r.CloseAt)
		local lit = GameOverScene.windowsLit(tc, cfg, windowCount)
		if lit ~= litNow then
			litNow = lit
			GameOverController.setWindowsLit(stage, lit)
		end
		GameOverController.setEngineGlow(stage, GameOverScene.engineGlow(tc, cfg, "Bankrupt"))
		local beacons = part(stage, "GlowBeacons")
		if beacons then
			beacons.Transparency = if GameOverScene.lightsOut(tc, cfg) then 1
				elseif GameOverScene.beaconOn(t, cfg, false) then 0
				else 0.85
		end
		local tug, shown = GameOverScene.tugPose(tc, cfg)
		local tow = CFrame.new(GameOverScene.towOffset(tc, cfg))
		GameOverController.showGroup(stage, TUG, shown)
		local tugLight = part(stage, "GlowTug")
		if tugLight and shown then
			tugLight.Transparency = if GameOverScene.beaconOn(t + 0.25, cfg, false) then 0 else 0.7
		end
		GameOverController.placeGroup(stage, TUG, tow * CFrame.new(tug))
		GameOverController.showGroup(stage, CABLE, GameOverScene.cableShown(tc, cfg))
		GameOverController.placeGroup(stage, CABLE, tow)
		GameOverController.placeGroup(stage, SHIP, tow)
	end

	local started = r.Started
	local blasted = false
	local redNow = false
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 2, function()
		if running ~= r then
			return
		end
		local t = os.clock() - started
		camera.CameraType = Enum.CameraType.Scriptable -- nothing else may take the camera back meanwhile
		camera.CFrame = if closing
			then (if r.CloseAt == nil
				then GameOverController.closingCameraCFrame(origin, t, cfg, true) -- waiting: the flight from above
				else GameOverController.closingCameraCFrame(origin, GameOverScene.closingTime(t, r.CloseAt), cfg))
			else GameOverController.cameraCFrame(origin, t, cfg, explosion)
		for _, g in GameOverController.hideScreens(playerGui, KEEP_SHOWN) do -- some turn themselves back on
			table.insert(r.Hidden, g)
		end

		if closing then
			stepClosing(t)
			return
		end
		local beacons = part(stage, "GlowBeacons")
		if beacons and not blasted then
			beacons.Transparency = if GameOverScene.beaconOn(t, cfg, explosion) then 0 else 0.85
		end
		GameOverController.setEngineGlow(stage, GameOverScene.engineGlow(t, cfg, why))
		if dark then
			local red = GameOverScene.windowsRed(t, cfg)
			if red ~= redNow then
				redNow = red
				GameOverController.setWindowsLit(stage, windowCount, red)
			end
			local offset, roll = GameOverScene.fuelDrift(t, cfg)
			GameOverController.placeGroup(stage, SHIP, CFrame.new(offset) * CFrame.Angles(roll, 0, 0))
			return
		end
		if not explosion then
			return
		end

		flash.BackgroundTransparency = GameOverScene.flash(t, cfg)
		if not blasted and t >= tl.BlastAt then
			blasted = true
			GameOverController.setBroken(stage, true)
			siren:Stop()
			boom:Play()
			fire:Play()
		end
		if not blasted then
			return
		end
		local front, back = halfPose(-1, t), halfPose(1, t)
		GameOverController.placeGroup(stage, FRONT_HALF, front)
		GameOverController.placeGroup(stage, BACK_HALF, back)

		for i, ring in rings do
			local s = GameOverScene.ring(t, i, cfg)
			ring.Transparency = if s.Visible then 0.35 + 0.65 * s.Transparency else 1 -- see-through from the start
			ring.Size = Vector3.new(s.Radius * 2 + 1, 3, s.Radius * 2 + 1) * S
			-- facing the camera (a growing circle, not a line), each tipped a little differently
			ring.CFrame = CFrame.lookAt(at(cfg.BlastPoint), camera.CFrame.Position) * CFrame.Angles(math.rad(90), 0, 0)
				* CFrame.Angles(0, 0, math.rad((i - 2) * 25))
		end
		local f = GameOverScene.fireball(t, cfg)
		local heat = if f.Heat > 0.5 then HOT:Lerp(WARM, (1 - f.Heat) * 2) else WARM:Lerp(Palette.AlarmRed, 1 - f.Heat * 2)
		for _, puff in fireball do
			local size = math.max(1, f.Size * puff.Scale)
			puff.Part.Transparency = if f.Visible then f.Transparency else 1
			puff.Part.Size = Vector3.one * size * S
			puff.Part.CFrame = CFrame.new(at(cfg.BlastPoint + puff.Offset * f.Size)) * puff.Part.CFrame.Rotation
			puff.Part.Color = if puff.Core then HOT:Lerp(heat, 0.5) else heat
		end
		GameOverController.setEarthFade(stage, if f.Visible then 1 - f.Transparency else 0) -- hidden in the glare
		local since = t - tl.BlastAt
		for _, d in debris do
			local pos = d.From + GameOverScene.drift(d.V0, since, cfg)
			d.Part.Transparency = 0
			d.Part.CFrame = CFrame.new(at(pos)) * CFrame.Angles(d.Spin.X * since, d.Spin.Y * since, d.Spin.Z * since)
		end
		local fireSpots: { Vector3 } = {}
		for _, f in fires do
			local spot = (if f.Side < 0 then front else back) * f.Spot -- moves with its half
			table.insert(fireSpots, spot)
			for i, p in f.Parts do
				local k = 1 + 0.25 * math.sin(t * (7 + i) + f.Phase + i)
				local base = if i == 1 then 6 elseif i == 2 then 4.5 else 3
				p.Transparency = 0
				p.Size = Vector3.one * base * k * S
				p.CFrame = CFrame.new(at(spot + Vector3.new(0, (i - 1) * 1.2, -(i - 1) * 1.2)))
			end
		end
		-- sparks fly off the fires and fade (the loop never jumps: each one lives its own short life)
		if #fireSpots > 0 and t >= nextSpark then
			nextSpark = t + cfg.SparkEverySeconds
			local p = newPuff(stage, effects, HOT, cfg.SparkSize * S, true)
			table.insert(sparks, { Part = p, Born = t, From = fireSpots[rnd:NextInteger(1, #fireSpots)], Dir = rnd:NextUnitVector() })
		end
		for i = #sparks, 1, -1 do
			local s = sparks[i]
			local st = GameOverScene.spark(t - s.Born, cfg)
			if st == nil then
				s.Part:Destroy()
				table.remove(sparks, i)
			else
				s.Part.Size = Vector3.one * st.Size * S
				s.Part.Transparency = st.Transparency
				s.Part.CFrame = CFrame.new(at(s.From + s.Dir * st.Distance))
			end
		end
	end)
end

-- The bail-out window is open: the ship waits, still lit (already waiting: nothing).
function GameOverController.hold()
	if running and running.Holding then
		return
	end
	GameOverController.play("Bankrupt", true)
end

-- The waiting scene goes (the training's demo is over); a scene that is not waiting stays.
function GameOverController.release()
	if running and running.Holding then
		GameOverController.stop()
	end
end

-- The mission is lost: a waiting bankrupt ship is towed from where it stands; anything else starts its
-- own scene.
function GameOverController.roundOver(reason: any)
	local r = running
	if r and r.Holding and GameOverScene.isClosing(reason) then
		r.Holding = false
		r.CloseAt = os.clock() - r.Started
		return
	end
	GameOverController.play(reason)
end

function GameOverController.start()
	-- load the stage's meshes and textures now: a stage copied at the end of a mission with nothing
	-- loaded shows no ship for the first second
	task.spawn(function()
		local template = ReplicatedStorage:WaitForChild(Config.GameOver.SetModel, 30)
		local preload: { any } = { Config.GameOver.EarthImageId }
		if template then
			table.insert(preload, template)
		end
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(preload)
		end)
	end)
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent
	dayEvent.OnClientEvent:Connect(function(kind: any, _day: any, result: any)
		if kind == "RoundOver" then
			GameOverController.roundOver(if type(result) == "table" then result.Reason else nil)
		elseif kind == "DayEnd" and DaySummary.skipScreen(DaySummary.view(nil, result)) then
			GameOverController.hold() -- bankrupt evening: from above to the ship; the bail-out window follows
		elseif kind == "DayStart" then
			GameOverController.stop()
		end
	end)
end

return GameOverController
