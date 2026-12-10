--!strict
-- Station lighting on the server: gives every building lamp its zone's warm look
-- (Shared.StationLighting, numbers in Config.Lighting), colors the reactor glow ring and sets the
-- beacon lights. Must start BEFORE PowerServer: PowerServer saves the lamps' look to restore it
-- after a blackout. Flicker, pulse and beacon spin run on the client (LightingController).
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Lights          lamps (attributes LightZone, Flicker)
--   Workspace.Ship.EngineCore.ReactorGlowRing
--   Workspace.Ship.Beacons         Beacon_* models: Dome (PointLight Glow), Rotor (SpotLight Beam)
-- Attributes it writes on each lamp light: BaseBrightness, FlickerPhase (flickering lamps only).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local StationLighting = require(ReplicatedStorage.Shared.StationLighting)

local LightingServer = {}

local function lightsOf(lamp: Instance): { Light }
	local lights = {}
	if lamp:IsA("Light") then
		table.insert(lights, lamp)
	end
	for _, d in lamp:GetDescendants() do
		if d:IsA("Light") then
			table.insert(lights, d)
		end
	end
	return lights
end

local function positionOf(lamp: Instance): Vector3
	if lamp:IsA("BasePart") then
		return lamp.Position
	elseif lamp:IsA("PVInstance") then
		return lamp:GetPivot().Position
	end
	return Vector3.zero
end

-- Gives one lamp its zone's look. Returns false when the lamp stays as built (Keep, unknown
-- zone, no light). Every light still gets BaseBrightness for the client flicker.
function LightingServer.applyLamp(lamp: Instance?, cfg: any): boolean
	if lamp == nil then
		return false
	end
	local lights = lightsOf(lamp)
	if #lights == 0 then
		return false
	end
	local look = StationLighting.look(StationLighting.zoneOf(lamp, cfg), cfg)
	local flicker = lamp:GetAttribute("Flicker") == true
	local phase = if flicker then StationLighting.phaseOf(positionOf(lamp), cfg) else nil
	for _, light in lights do
		if look then
			light.Color = look.Color
			light.Brightness = look.Brightness
			light.Shadows = look.Shadows
			if look.Range and (light:IsA("PointLight") or light:IsA("SpotLight") or light:IsA("SurfaceLight")) then
				(light :: any).Range = look.Range
			end
			local part = light.Parent
			if part and part:IsA("BasePart") then
				part.Color = look.LampColor
			end
		end
		light:SetAttribute("BaseBrightness", light.Brightness)
		light:SetAttribute("FlickerPhase", phase)
	end
	return look ~= nil
end

-- The reactor glow ring: Core Glow blue, the light pulses on the client.
function LightingServer.applyCore(ring: BasePart?, cfg: any)
	if ring == nil then
		return
	end
	ring.Color = cfg.CoreColor
	for _, light in lightsOf(ring) do
		light.Color = cfg.CoreColor
		if light:IsA("PointLight") and cfg.CoreRange then
			light.Range = cfg.CoreRange
		end
		if cfg.CorePulseMax then
			light.Brightness = cfg.CorePulseMax
		end
	end
end

-- Beacon lights (the spinning beam and the dome glow).
function LightingServer.applyBeacon(beacon: Instance, cfg: any)
	for _, light in lightsOf(beacon) do
		light.Color = cfg.BeaconColor
		if light:IsA("SpotLight") then
			light.Brightness = cfg.BeaconBrightness
			light.Range = cfg.BeaconRange
		end
	end
end

function LightingServer.start()
	local cfg = Config.Lighting
	local base = workspace:WaitForChild("Ship", 10)
	if base == nil then
		warn("[Lighting] no Ship, lighting is left as built")
		return
	end
	local lamps = base:FindFirstChild("Lights")
	if lamps then
		for _, lamp in lamps:GetChildren() do
			LightingServer.applyLamp(lamp, cfg)
		end
	end
	local core = base:FindFirstChild("EngineCore")
	local ring = core and core:FindFirstChild("ReactorGlowRing")
	LightingServer.applyCore(if ring and ring:IsA("BasePart") then ring else nil, cfg)
	local beacons = base:FindFirstChild("Beacons")
	if beacons then
		for _, beacon in beacons:GetChildren() do
			LightingServer.applyBeacon(beacon, cfg)
		end
	end
end

return LightingServer
