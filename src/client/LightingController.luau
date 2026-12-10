--!strict
-- Client side of the station lighting (visual only, nothing here matters to the game rules):
-- old lamps with Flicker = true blink now and then, the reactor glow ring pulses, the amber
-- beacons in the reactor hall spin. The server sets the base look (LightingServer).
-- During a blackout the lamps are left alone: PowerServer owns them then (red emergency light);
-- during a reactor alarm too: ReactorAlarmController pulses them red.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local StationLighting = require(ReplicatedStorage.Shared.StationLighting)

export type FlickerTarget = { Lamp: Instance, Light: Light, Base: number, Phase: number, LampColor: Color3? }

local LightingController = {}

-- The lamps that flicker: children of the folder with Flicker = true and a light inside.
function LightingController.flickerTargets(folder: Instance?): { FlickerTarget }
	local targets = {}
	if folder == nil then
		return targets
	end
	for _, lamp in folder:GetChildren() do
		if lamp:GetAttribute("Flicker") == true then
			local light = lamp:FindFirstChildWhichIsA("Light", true)
			if light then
				local base = light:GetAttribute("BaseBrightness")
				local phase = light:GetAttribute("FlickerPhase")
				table.insert(targets, {
					Lamp = lamp,
					Light = light,
					Base = if type(base) == "number" then base else light.Brightness,
					Phase = if type(phase) == "number" then phase else 0,
				})
			end
		end
	end
	return targets
end

-- Whether the flicker keeps its hands off the lamps: in a power cut (PowerServer's red light) and in
-- a reactor alarm (ReactorAlarmController's pulsing red).
function LightingController.handsOff(blackout: boolean, alarm: boolean): boolean
	return blackout or alarm
end

-- A beacon rotor turned by angle degrees around its own up axis.
function LightingController.rotorCFrame(base: CFrame, angle: number): CFrame
	return base * CFrame.Angles(0, math.rad(angle), 0)
end

function LightingController.start()
	local cfg = Config.Lighting
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	task.spawn(function()
		local base = workspace:WaitForChild("Ship", 30)
		if base == nil then
			return
		end
		task.wait(1) -- let the server's look replicate (BaseBrightness, FlickerPhase)

		local targets = LightingController.flickerTargets(base:FindFirstChild("Lights"))
		for _, target in targets do
			-- from the config, not the part: a player joining mid-blackout would read red
			local look = StationLighting.look(StationLighting.zoneOf(target.Lamp, cfg), cfg)
			target.LampColor = look and look.LampColor
		end

		local core = base:FindFirstChild("EngineCore")
		local ring = core and core:FindFirstChild("ReactorGlowRing")
		local coreLight = ring and ring:FindFirstChildWhichIsA("Light")

		local rotors: { { Part: BasePart, Base: CFrame, Offset: number } } = {}
		local beacons = base:FindFirstChild("Beacons")
		if beacons then
			for _, beacon in beacons:GetChildren() do
				local rotor = beacon:FindFirstChild("Rotor", true)
				if rotor and rotor:IsA("BasePart") then
					local offset = beacon:GetAttribute("SpinOffset")
					table.insert(rotors, {
						Part = rotor,
						-- the rotor is built turned by its offset; spin from the unturned frame
						Base = rotor.CFrame * CFrame.Angles(0, -math.rad(if type(offset) == "number" then offset else 0), 0),
						Offset = if type(offset) == "number" then offset else 0,
					})
				end
			end
		end

		local step = 1 / cfg.UpdateHz
		local acc = 0
		local wasBlackout = false
		RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < step then
				return
			end
			acc = 0
			local t = workspace:GetServerTimeNow()
			local blackout = facility:GetAttribute("Blackout") == true
			local alarm = facility:GetAttribute("ReactorAlarm") == true

			for _, r in rotors do
				r.Part.CFrame = LightingController.rotorCFrame(r.Base, StationLighting.beaconAngle(t, r.Offset, cfg))
			end
			if coreLight then
				coreLight.Brightness = StationLighting.pulse(t, cfg)
			end

			-- lamps: hands off during a blackout (the server's red light wins) or a reactor alarm
			if LightingController.handsOff(blackout, alarm) then
				wasBlackout = true
				return
			end
			if wasBlackout then
				wasBlackout = false
				return -- one frame for the server's restored look to arrive
			end
			for _, target in targets do
				local k = StationLighting.flicker(t, target.Phase, cfg)
				target.Light.Brightness = target.Base * k
				local part = target.Light.Parent
				if target.LampColor and part and part:IsA("BasePart") then
					part.Color = target.LampColor:Lerp(Color3.new(0, 0, 0), (1 - k) * 0.6)
				end
			end
		end)
	end)
end

return LightingController
