--!strict
-- Control Room: Main Diagnostic Dashboard, CCTV Security Monitor, Intercom Microphone.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Bridge.ReactorMonitor   reactor computer box (TextLabel "StatsText" on its Screen)
--   Workspace.Ship.Bridge.CctvMonitor      CCTV computer box (TextLabel "ScreenText" on its Screen)
--   Workspace.Ship.Bridge.Microphone       intercom microphone
--   Workspace.Ship.CctvCameras                  camera parts (attributes: Label, Order)
--   Workspace.Ship.IntercomSpeakers             speaker parts in other rooms
-- A missing part only switches off that device (with a warning); the rest keeps working.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CctvServer = require(script.Parent.CctvServer)
local DashboardServer = require(script.Parent.DashboardServer)
local FacilityState = require(script.Parent.FacilityState)
local IntercomServer = require(script.Parent.IntercomServer)

local ControlRoomServer = {}

local function findPart(parent: Instance?, name: string): BasePart?
	local part = parent and parent:FindFirstChild(name)
	if part and part:IsA("BasePart") then
		return part
	end
	warn("[ControlRoom] missing part " .. name .. ", device disabled")
	return nil
end

-- onTask(taskId, player): called when a player does something that finishes a day task.
function ControlRoomServer.start(onTask: (string, Player) -> ())
	local state = ReplicatedStorage.FacilityState
	local remotes = ReplicatedStorage.Remotes
	FacilityState.init(state, Config.Reactor)

	local base = workspace:WaitForChild("Ship", 10)
	local room = base and base:FindFirstChild("Bridge")

	local dashboard = findPart(room, "ReactorMonitor")
	if dashboard then
		DashboardServer.start(state, dashboard)
	end

	local cctvMonitor = findPart(room, "CctvMonitor")
	if cctvMonitor then
		CctvServer.start(state, cctvMonitor, base and base:FindFirstChild("CctvCameras"), remotes.CctvEvent, remotes.Notice, onTask)
	end

	local microphone = findPart(room, "Microphone")
	if microphone then
		IntercomServer.start(state, microphone, base and base:FindFirstChild("IntercomSpeakers"), remotes.Notice, onTask)
	end
end

return ControlRoomServer
