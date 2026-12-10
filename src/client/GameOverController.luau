--!strict
-- The game-over scene behind the end-of-shift screen (user's storyboard, 2026-12-02). On DayEvent
-- "RoundOver" this client copies ReplicatedStorage.GameOverSet (the Blender stage: our station whole
-- and in ruins, the land, the mountains) to Config.GameOver.StageOrigin, far from the map, and flies
-- its camera over it (timeline: Shared.GameOverScene).
-- Meltdown: a close-up with blinking red lights and the siren; the reactor blows up (white flash,
-- shake, shockwave rings, flying debris, a mushroom cloud cooling from fire to smoke, the station turns
-- into ruins) while the camera pulls back; at the wide shot the stats appear (ShiftController); then a
-- loop: the ruins burn, smoke rises and drifts, the cloud breathes, the camera circles.
-- Bankrupt: the station is closed (GameOverScene closing): the camera at the gate, the window groups go
-- dark one by one, the chimney stops smoking, the warning lights go out, the CLOSED sign and the chain
-- with the padlock drop onto the gate, then the same pull-back and circle.
-- Everyone dead: the same flight over the whole station, its lights blinking.
-- Meanwhile the other screens (HUD, minimap...) are hidden; "DayStart" (the new shift) puts back the
-- camera and the screens and removes the stage. Only looks: the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local DaySummary = require(ReplicatedStorage.Shared.DaySummary)
local GameOverScene = require(ReplicatedStorage.Shared.GameOverScene)
local Palette = require(ReplicatedStorage.Shared.Palette)

local GameOverController = {}

local WINDOWS = { "GlowWindows1", "GlowWindows2", "GlowWindows3", "GlowWindows4", "GlowWindows" } -- "GlowWindows": the old set
local WHOLE = { "Station", "StationOutline", "GlowBeacons", "Gate", "GateOutline", table.unpack(WINDOWS) }
local CLOSING = { "ClosedSign", "Chain", "Padlock" } -- each with its "<name>Outline"
local DARK_WINDOW = Palette.Outline
local RUINS = { "Ruins", "RuinsOutline", "Scorch" }
local SCORCH = Color3.fromHex("22262E")
local HOT = Palette.HazardYellow
local WARM = Palette.RustOrange
local SMOKE_DARK = Color3.fromHex("3A3F48")
local SMOKE_LIGHT = Color3.fromHex("8E929A")
local CLOUD_COOL = Color3.fromHex("CFC6B4") -- the mushroom cloud once cooled (warm grey, like the storyboard)
local RENDER_NAME = "GameOverCamera"
local KEEP_SHOWN = { ShiftGui = true, GameOverFlash = true, BankruptGui = true } -- the bail-out window over the gate

function GameOverController.keepShown(): { [string]: boolean }
	return table.clone(KEEP_SHOWN)
end

export type Stage = {
	Model: Model,
	Origin: CFrame,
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
-- anchored and touches nothing; the ruins wait hidden.
function GameOverController.makeStage(template: Model, origin: CFrame, scale: number?): Stage
	local s = scale or 1
	local copy = template:Clone()
	local anchor = copy:FindFirstChild("Origin")
	local from = if anchor and anchor:IsA("BasePart") then anchor.CFrame else copy:GetPivot()
	local move = origin * from:Inverse()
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
		end
	end
	if anchor and anchor:IsA("BasePart") then
		anchor.Transparency = 1
	end
	local stage: Stage = { Model = copy, Origin = origin, Puff = nil, Ring = nil }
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
	local beacons = part(stage, "GlowBeacons")
	if beacons then
		beacons.Material = Enum.Material.Neon
		beacons.Color = Palette.AlarmRed
	end
	GameOverController.setWindowsLit(stage, #WINDOWS)
	-- the closing pieces wait hidden; the sign gets its CLOSED text
	local sign = part(stage, "ClosedSign")
	if sign then
		local gui = Instance.new("SurfaceGui")
		gui.Name = "ClosedText"
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Enabled = false
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Text = "CLOSED"
		text.TextScaled = true
		text.FontFace = Font.fromName("Sarpanch", Enum.FontWeight.Bold)
		text.TextColor3 = Palette.PaperCream
		local stroke = Instance.new("UIStroke")
		stroke.Color = Palette.Outline
		stroke.Thickness = 3
		stroke.Parent = text
		local pad = Instance.new("UIPadding")
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0.12, 0), UDim.new(0.12, 0)
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0.06, 0), UDim.new(0.06, 0)
		pad.Parent = text
		text.Parent = gui
		gui.Parent = sign
	end
	for _, name in CLOSING do
		GameOverController.showPiece(stage, name, false)
	end
	local scorch = part(stage, "Scorch")
	if scorch then
		scorch.Color = SCORCH
	end
	GameOverController.setRuined(stage, false)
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

-- Groups 1..lit glow yellow, the others are dark glass (the closing station). The old one-piece
-- "GlowWindows" glows while anything is lit.
function GameOverController.setWindowsLit(stage: Stage, lit: number)
	for i, name in WINDOWS do
		local p = part(stage, name)
		if p then
			local on = if name == "GlowWindows" then lit > 0 else i <= lit
			p.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			p.Color = if on then Palette.HazardYellow else DARK_WINDOW
		end
	end
end

-- A closing piece (ClosedSign, Chain, Padlock) and its outline shown or hidden; the sign's text with it.
function GameOverController.showPiece(stage: Stage, name: string, shown: boolean)
	for _, n in { name, name .. "Outline" } do
		local p = part(stage, n)
		if p then
			p.Transparency = if shown then 0 else 1
			local gui = p:FindFirstChildOfClass("SurfaceGui")
			if gui then
				gui.Enabled = shown
			end
		end
	end
end

-- The whole station or its ruins.
function GameOverController.setRuined(stage: Stage, ruined: boolean)
	for _, name in WHOLE do
		local p = part(stage, name)
		if p then
			p.Transparency = if ruined then 1 else 0
		end
	end
	for _, name in RUINS do
		local p = part(stage, name)
		if p then
			p.Transparency = if ruined then 0 else 1
		end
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

-- The closing's camera (bankruptcy): gate = the gate's point in stage studs (full size). approach: the
-- evening's first flight from above to the gate (t = the scene's clock) instead of the closing.
function GameOverController.closingCameraCFrame(origin: CFrame, t: number, cfg: any, gate: Vector3?, approach: boolean?): CFrame
	local pos, look
	if approach then
		pos, look = GameOverScene.approachCamera(t, cfg, gate)
	else
		pos, look = GameOverScene.closingCamera(t, cfg, gate)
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

-- Thins the Atmosphere in `lighting` (the place's haze greys out the far stage); returns the old
-- density, or nil when there is no Atmosphere.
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
	Connection: RBXScriptConnection?,
	Holding: boolean, -- the bail-out wait: the closing stands still at the gate (hold)
	CloseAt: number?, -- the scene's clock when the closing began (closing only)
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
	if r.Connection then
		r.Connection:Disconnect()
	end
	r.Folder:Destroy()
	r.Flash:Destroy()
	GameOverController.showScreens(r.Hidden)
	GameOverController.restoreAir(game:GetService("Lighting"), r.SavedAir)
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

-- hold: the bankrupt station waits at the gate (the bail-out window is open): the closing begins when
-- the shift is lost (RoundOver "Bankrupt": closeNow) and the scene goes with the morning if it is paid.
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
	local explosion = GameOverScene.isExplosion(reason)
	local closing = GameOverScene.isClosing(reason) or hold == true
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
		Connection = nil,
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
	local cloud: { { Spec: GameOverScene.CloudPuff, Part: BasePart } } = {}
	local debris: { { Part: BasePart, V0: Vector3, Spin: Vector3 } } = {}
	local fires: { { Spot: Vector3, Parts: { BasePart }, Phase: number } } = {}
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
		for _, spec in GameOverScene.cloudPuffs(cfg) do
			local p = newPuff(stage, effects, HOT, 1, true)
			p.Transparency = 1
			p.CFrame = CFrame.Angles(rnd:NextNumber(0, 6), rnd:NextNumber(0, 6), 0) -- each puff turned its own way
			table.insert(cloud, { Spec = spec, Part = p })
		end
		for _ = 1, cfg.DebrisCount do
			local d = Instance.new("Part")
			d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch = true, false, false, false
			d.Size = Vector3.new(rnd:NextNumber(2, 6), rnd:NextNumber(1.5, 4), rnd:NextNumber(2, 6)) * S
			d.Color = if rnd:NextNumber() < 0.5 then Palette.Graphite else Palette.SteelGray
			d.Transparency = 1
			d.Parent = effects
			local a = rnd:NextNumber(0, 2 * math.pi)
			local out = rnd:NextNumber(30, 90)
			table.insert(debris, {
				Part = d,
				V0 = Vector3.new(math.cos(a) * out, rnd:NextNumber(60, 130), math.sin(a) * out),
				Spin = Vector3.new(rnd:NextNumber(-6, 6), rnd:NextNumber(-6, 6), rnd:NextNumber(-6, 6)),
			})
		end
		for i = 1, cfg.FireCount do
			local a = 2 * math.pi * i / cfg.FireCount + rnd:NextNumber(-0.3, 0.3)
			local d = rnd:NextNumber(10, 55)
			local spot = Vector3.new(10 + math.cos(a) * d, 2, 10 + math.sin(a) * d)
			local parts = {
				newPuff(stage, effects, Palette.AlarmRed, 10, true),
				newPuff(stage, effects, WARM, 8, true),
				newPuff(stage, effects, HOT, 5, true),
			}
			for _, p in parts do
				p.Transparency = 1
			end
			table.insert(fires, { Spot = spot, Parts = parts, Phase = rnd:NextNumber(0, 6) })
		end
	end
	local smoke: { { Part: BasePart, Born: number, From: Vector3, Light: boolean? } } = {}
	local nextSmoke = tl.BlastAt + 1.5

	-- the closing (bankruptcy): where the gate is, and the dropping pieces' resting places
	local gatePart = part(stage, "Gate")
	local gate = if gatePart then origin:PointToObjectSpace(gatePart.Position) / S else nil
	local drops: { { Parts: { BasePart }, Rest: { CFrame }, At: number } } = {}
	local windowCount = GameOverController.windowCount(stage)
	local litNow = windowCount
	if closing then
		local c = cfg.Closing
		for _, name in CLOSING do
			local parts, rest = {}, {}
			for _, n in { name, name .. "Outline" } do
				local p = part(stage, n)
				if p then
					table.insert(parts, p)
					table.insert(rest, p.CFrame)
				end
			end
			table.insert(drops, { Parts = parts, Rest = rest, At = if name == "ClosedSign" then c.SignSeconds else c.ChainSeconds })
		end
		nextSmoke = 0
	end

	-- smoke puffs rise, grow and fade (the ruins' column, the closing station's chimney)
	local function moveSmoke(t: number)
		for i = #smoke, 1, -1 do
			local s = smoke[i]
			local st = GameOverScene.smoke(t - s.Born, cfg)
			if st == nil then
				s.Part:Destroy()
				table.remove(smoke, i)
			else
				s.Part.Size = Vector3.one * st.Size * S
				s.Part.Transparency = st.Transparency
				local k = (t - s.Born) / cfg.SmokeLifeSeconds
				s.Part.Color = if s.Light then SMOKE_LIGHT:Lerp(CLOUD_COOL, k) else SMOKE_DARK:Lerp(SMOKE_LIGHT, k)
				s.Part.CFrame = CFrame.new(at(s.From + st.Offset)) * s.Part.CFrame.Rotation
			end
		end
	end

	-- t: the scene's clock (the smoke); the closing's own clock stands still while the window waits
	local function stepClosing(t: number)
		local c = cfg.Closing
		local tc = GameOverScene.closingTime(t, r.CloseAt)
		local lit = GameOverScene.windowsLit(tc, cfg, windowCount)
		if lit ~= litNow then
			litNow = lit
			GameOverController.setWindowsLit(stage, lit)
		end
		local beacons = part(stage, "GlowBeacons")
		if beacons then
			beacons.Transparency = if GameOverScene.lightsOut(tc, cfg) then 1
				elseif GameOverScene.beaconOn(t, cfg, false) then 0
				else 0.85
		end
		for _, d in drops do
			local h = GameOverScene.dropOffset(tc, d.At, cfg)
			for i, p in d.Parts do
				p.Transparency = if h == nil then 1 else 0
				p.CFrame = d.Rest[i] + Vector3.new(0, (h or 0) * S, 0)
			end
			local sign = d.Parts[1]
			local gui = sign and sign:FindFirstChildOfClass("SurfaceGui")
			if gui then
				gui.Enabled = h ~= nil
			end
		end
		if GameOverScene.smoking(tc, cfg) and t >= nextSmoke then -- the chimney, until the station stops
			nextSmoke = t + c.SmokeEverySeconds
			local p = newPuff(stage, effects, SMOKE_LIGHT, cfg.SmokeStartSize * 0.5, false)
			p.CFrame = CFrame.Angles(rnd:NextNumber(0, 6), rnd:NextNumber(0, 6), 0)
			table.insert(smoke, { Part = p, Born = t, From = c.ChimneyTop, Light = true }) -- white steam, not soot
		end
		moveSmoke(t)
	end

	local started = r.Started
	local blasted = false
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 2, function()
		if running ~= r then
			return
		end
		local t = os.clock() - started
		camera.CameraType = Enum.CameraType.Scriptable -- nothing else may take the camera back meanwhile
		camera.CFrame = if closing
			then (if r.CloseAt == nil
				then GameOverController.closingCameraCFrame(origin, t, cfg, gate, true) -- waiting: the flight to the gate
				else GameOverController.closingCameraCFrame(origin, GameOverScene.closingTime(t, r.CloseAt), cfg, gate))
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
		if not explosion then
			return
		end

		flash.BackgroundTransparency = GameOverScene.flash(t, cfg)
		if not blasted and t >= tl.BlastAt then
			blasted = true
			GameOverController.setRuined(stage, true)
			siren:Stop()
			boom:Play()
			fire:Play()
		end
		if not blasted then
			return
		end

		for i, ring in rings do
			local s = GameOverScene.ring(t, i, cfg)
			ring.Transparency = if s.Visible then s.Transparency else 1
			ring.Size = Vector3.new(s.Radius * 2 + 1, 3, s.Radius * 2 + 1) * S
			ring.CFrame = CFrame.new(at(Vector3.new(10, 4 + i * 2, 10)))
		end
		for _, c in cloud do
			local s = GameOverScene.puff(c.Spec, t, cfg)
			local p = c.Part
			if s.Visible then
				p.Transparency = 0
				p.Size = Vector3.one * s.Size * S
				p.CFrame = CFrame.new(at(s.Offset + Vector3.new(10, 0, 10))) * p.CFrame.Rotation
				local hot = if s.Heat > 0.5 then HOT:Lerp(WARM, (1 - s.Heat) * 2) else WARM:Lerp(CLOUD_COOL, 1 - s.Heat * 2)
				p.Color = hot
				p.Material = if s.Heat > 0.35 then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
		end
		local since = t - tl.BlastAt
		for _, d in debris do
			local pos = GameOverScene.debris(Vector3.new(10, 6, 10), d.V0, since, cfg)
			local flying = pos.Y > 6.01 or since < 0.05
			d.Part.Transparency = 0
			d.Part.CFrame = CFrame.new(at(pos))
				* CFrame.Angles(d.Spin.X * (if flying then since else 1), d.Spin.Y * (if flying then since else 1), d.Spin.Z)
		end
		for _, f in fires do
			for i, p in f.Parts do
				local k = 1 + 0.25 * math.sin(t * (7 + i) + f.Phase + i)
				local base = if i == 1 then 10 elseif i == 2 then 8 else 5
				p.Transparency = 0
				p.Size = Vector3.one * base * k * S
				p.CFrame = CFrame.new(at(f.Spot + Vector3.new(0, base * 0.5 * k + (i - 1) * 3, 0)))
			end
		end
		-- the endless smoke column from the ruins
		if t >= nextSmoke then
			nextSmoke = t + cfg.SmokeEverySeconds
			local f = if #fires > 0 then fires[rnd:NextInteger(1, #fires)] else nil
			local from = if f then f.Spot + Vector3.new(0, 10, 0) else Vector3.new(10, 10, 10)
			local p = newPuff(stage, effects, SMOKE_DARK, cfg.SmokeStartSize, false)
			p.CFrame = CFrame.Angles(rnd:NextNumber(0, 6), rnd:NextNumber(0, 6), 0)
			table.insert(smoke, { Part = p, Born = t, From = from })
		end
		moveSmoke(t)
	end)
end

-- The bail-out window is open: the station waits at the gate, still lit (already waiting: nothing).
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

-- The shift is lost: a waiting bankrupt station closes from where it stands; anything else starts
-- its own scene.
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
	-- load the stage's meshes and textures now: a stage copied at the end of a shift with nothing
	-- loaded shows no station for the first second
	task.spawn(function()
		local template = ReplicatedStorage:WaitForChild(Config.GameOver.SetModel, 30)
		if template then
			pcall(function()
				game:GetService("ContentProvider"):PreloadAsync({ template })
			end)
		end
	end)
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent
	dayEvent.OnClientEvent:Connect(function(kind: any, _day: any, result: any)
		if kind == "RoundOver" then
			GameOverController.roundOver(if type(result) == "table" then result.Reason else nil)
		elseif kind == "DayEnd" and DaySummary.skipScreen(DaySummary.view(nil, result)) then
			GameOverController.hold() -- bankrupt evening: from above to the gate; the bail-out window follows
		elseif kind == "DayStart" then
			GameOverController.stop()
		end
	end)
end

return GameOverController
