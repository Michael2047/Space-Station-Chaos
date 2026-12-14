--!strict
-- The solar storm's plate under the day timer (Shared.Storm.bannerText): "SOLAR STORM IN 0:20: HIDE
-- IN CREW QUARTERS", yellow while the crew is in danger, blue behind the shields. It goes under the
-- engine's and the fire's plates (Shared.AlertPlates). Reads FacilityState; decides nothing itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AlertPlates = require(ReplicatedStorage.Shared.AlertPlates)
local Config = require(ReplicatedStorage.Shared.Config)
local Fire = require(ReplicatedStorage.Shared.Fire)
local Palette = require(ReplicatedStorage.Shared.Palette)
local ReactorAlarm = require(ReplicatedStorage.Shared.ReactorAlarm)
local Storm = require(ReplicatedStorage.Shared.Storm)

local AlertPlate = require(script.Parent.AlertPlate)

local StormController = {}

function StormController.makePlate(): AlertPlate.Plate
	return AlertPlate.make("StormGui", Palette.HazardYellow)
end

function StormController.plateColor(shieldsUp: boolean): Color3
	return if shieldsUp then Palette.ReactorBlue else Palette.HazardYellow
end

function StormController.draw(plate: AlertPlate.Plate, phase: any, endsAt: any, shieldsUp: boolean, now: number, top: number)
	local left = if type(endsAt) == "number" then endsAt - now else 0
	local pulse = if shieldsUp then 0 else ReactorAlarm.pulse(now, Config.ReactorAlarm)
	AlertPlate.show(plate, Storm.bannerText(phase, left, shieldsUp), top, StormController.plateColor(shieldsUp), Palette.PaperCream, pulse)
end

function StormController.start()
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local plate = StormController.makePlate()
	plate.Gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	RunService.RenderStepped:Connect(function()
		local phase = facility:GetAttribute("StormPhase")
		local burning = Fire.anyBurning(facility:GetAttributes(), Config.Fire.Systems)
		local layout = AlertPlates.layout(facility:GetAttribute("ReactorAlarm") == true, burning, Config.AlertPlates, true)
		StormController.draw(
			plate,
			phase,
			facility:GetAttribute("StormEndsAt"),
			facility:GetAttribute("ShieldsUp") == true,
			workspace:GetServerTimeNow(),
			layout.Storm or Config.AlertPlates.Top
		)
	end)
end

return StormController
