--!strict
-- What players see of the reactor alarm (rules: Shared.ReactorAlarm, Config.ReactorAlarm):
--   * a red plate (AlertPlate, the fire plate's look) right under the day timer, "▲ REACTOR
--     CRITICAL: TEMPERATURE", pulsing with the lamps, while FacilityState.ReactorAlarm is set; it
--     names what ReactorCritical lists. A fire's plate goes under it (Shared.AlertPlates). Under the
--     HUD and every window, so it never covers a mini game.
--   * while FacilityState.ReactorAlarm is set: every station lamp pulses red. A power cut wins (its
--     dim red light comes from the server); when the alarm ends the lamps get their own look back.
--   * while a fire burns (FacilityState Fire_<Id>) and there is no reactor alarm: the lamps pulse
--     orange (Config.Fire.Lamp; Shared.Fire.lampMode picks the look).
-- The siren is played by the server. Decides nothing itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AlertPlates = require(ReplicatedStorage.Shared.AlertPlates)
local Config = require(ReplicatedStorage.Shared.Config)
local Fire = require(ReplicatedStorage.Shared.Fire)
local Palette = require(ReplicatedStorage.Shared.Palette)
local ReactorAlarm = require(ReplicatedStorage.Shared.ReactorAlarm)

local AlertPlate = require(script.Parent.AlertPlate)

export type Banner = AlertPlate.Plate
export type Lamp = { Light: Light, Color: Color3, Brightness: number, Part: BasePart?, PartColor: Color3? }

local ReactorAlarmController = {}

function ReactorAlarmController.makeBanner(): Banner
	return AlertPlate.make("ReactorAlarmGui", Palette.AlarmRed)
end

-- Shows the plate with this text at this height ("" hides it); it pulses with the red lamps.
function ReactorAlarmController.showBanner(banner: Banner, text: string, time: number, top: number)
	local cfg = Config.ReactorAlarm
	AlertPlate.show(banner, text, top, Palette.AlarmRed, Palette.PaperCream, ReactorAlarm.pulse(time, cfg)) -- flashes light, not orange like a fire
end

-- Every light in the station's lamps, with the look it has now (to put back after the alarm).
function ReactorAlarmController.collectLamps(folder: Instance?): { Lamp }
	local lamps: { Lamp } = {}
	if folder == nil then
		return lamps
	end
	for _, d in folder:GetDescendants() do
		if d:IsA("Light") then
			local part = d.Parent
			local isPart = part ~= nil and part:IsA("BasePart")
			table.insert(lamps, {
				Light = d,
				Color = d.Color,
				Brightness = d.Brightness,
				Part = if isPart then part :: BasePart else nil,
				PartColor = if isPart then (part :: BasePart).Color else nil,
			})
		end
	end
	return lamps
end

-- The lamps at pulse p (0 dark .. 1 bright): red.
function ReactorAlarmController.applyAlarm(lamps: { Lamp }, p: number, cfg: any)
	local color, brightness, partColor = ReactorAlarm.lampLook(p, cfg)
	for _, lamp in lamps do
		lamp.Light.Color = color
		lamp.Light.Brightness = brightness
		if lamp.Part then
			lamp.Part.Color = partColor
		end
	end
end

function ReactorAlarmController.restore(lamps: { Lamp })
	for _, lamp in lamps do
		lamp.Light.Color = lamp.Color
		lamp.Light.Brightness = lamp.Brightness
		if lamp.Part and lamp.PartColor then
			lamp.Part.Color = lamp.PartColor
		end
	end
end

function ReactorAlarmController.start()
	local player = Players.LocalPlayer
	local cfg = Config.ReactorAlarm
	local facility = ReplicatedStorage:WaitForChild("FacilityState")

	-- the red plate under the day timer
	local banner = ReactorAlarmController.makeBanner()
	banner.Gui.Parent = player:WaitForChild("PlayerGui")
	RunService.RenderStepped:Connect(function()
		local alarm = facility:GetAttribute("ReactorAlarm") == true
		local critical = ReactorAlarm.decode(facility:GetAttribute("ReactorCritical"), cfg)
		local burning = Fire.anyBurning(facility:GetAttributes(), Config.Fire.Systems)
		local layout = AlertPlates.layout(alarm, burning, Config.AlertPlates)
		local text = ReactorAlarm.bannerText(critical, alarm, cfg)
		ReactorAlarmController.showBanner(banner, text, workspace:GetServerTimeNow(), layout.Reactor or Config.AlertPlates.Top)
	end)

	-- the red lamps
	task.spawn(function()
		local base = workspace:WaitForChild("Ship", 30)
		if base == nil then
			return
		end
		local lampsFolder = base:FindFirstChild("Lights")
		local lamps: { Lamp }? = nil
		local step = 1 / Config.Lighting.UpdateHz
		local acc = 0
		local blackoutSeenAt = -math.huge
		RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < step then
				return
			end
			acc = 0
			local alarm = facility:GetAttribute("ReactorAlarm") == true
			local blackout = facility:GetAttribute("Blackout") == true
			if blackout then
				blackoutSeenAt = os.clock()
			end
			-- right after a power cut the server's restored lamp look may still be on its way: wait a
			-- moment before saving it as the look to put back
			local settled = os.clock() - blackoutSeenAt > 0.5
			local mode = Fire.lampMode(alarm, blackout, Fire.anyBurning(facility:GetAttributes(), Config.Fire.Systems))
			if mode ~= nil and (lamps ~= nil or settled) then
				if lamps == nil then
					lamps = ReactorAlarmController.collectLamps(lampsFolder) -- their look before the alarm
				end
				local look = if mode == "Fire" then Config.Fire.Lamp else cfg -- orange for a fire, red for the reactor
				ReactorAlarmController.applyAlarm(lamps :: { Lamp }, ReactorAlarm.pulse(workspace:GetServerTimeNow(), look), look)
			elseif lamps ~= nil then
				if not blackout then
					ReactorAlarmController.restore(lamps)
				end -- in a power cut the server has set the lamps itself
				lamps = nil
			end
		end)
	end)
end

return ReactorAlarmController
