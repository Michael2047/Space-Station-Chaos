--!strict
-- Reactor power panel on the server: E on the control desk in the Control Room opens the power
-- slider (PowerPanelController). The client sends the wanted setting ("SetPower" over
-- Remotes.PowerEvent); the server checks the distance and a cooldown, and the reactor cleans the
-- value (Reactor.setPower). Works during a blackout too (user's choice).
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Bridge.ControlDesk   the desk (E)
-- The setting is replicated as FacilityState.PowerSetting (written by ReactorServer).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PowerPanel = require(ReplicatedStorage.Shared.PowerPanel)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

local PowerPanelServer = {}

-- Where on the desk the prompt sits (desk space): left of the reactor monitor, toward the chair,
-- so it does not share a spot with the monitor's "Check reactor" prompt (both use E).
PowerPanelServer.PROMPT_OFFSET = CFrame.new(-5, 2.2, 1.5)

function PowerPanelServer.findDesk(controlRoom: Instance?): BasePart?
	local desk = controlRoom and controlRoom:FindFirstChild("ControlDesk")
	return if desk and desk:IsA("BasePart") then desk else nil
end

-- setPower(value) -> the new setting, nil for a broken value (owned by the reactor).
function PowerPanelServer.start(setPower: (any) -> number?)
	local cfg = Config.PowerPanel
	local remote = ReplicatedStorage.Remotes.PowerEvent :: RemoteEvent

	local base = workspace:WaitForChild("Ship", 10)
	local desk = PowerPanelServer.findDesk(base and base:FindFirstChild("Bridge"))
	if desk == nil then
		warn("[PowerPanel] no ControlRoom.ControlDesk, the reactor power can't be changed")
		return
	end
	local deskPart = desk :: BasePart

	local point = Instance.new("Attachment")
	point.Name = "PowerPanelPoint"
	point.CFrame = PowerPanelServer.PROMPT_OFFSET
	point.Parent = deskPart

	local function inRange(player: Player): boolean
		local distance = Reach.getDistance(player.Character, point.WorldPosition)
		return distance ~= nil and distance <= cfg.UseRange
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Reactor power"
	prompt.ActionText = "Set power"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = point
	prompt.Triggered:Connect(function(player: Player)
		if inRange(player) then
			remote:FireClient(player, "Open")
		end
	end)

	local lastSet: { [Player]: number } = {}
	RemoteGuard.connect(remote, function(player: Player, action: any, value: any)
		if action ~= "SetPower" or not inRange(player) then
			return
		end
		local now = os.clock()
		if not PowerPanel.isCooldownOver(lastSet[player], now, cfg.Cooldown) then
			return
		end
		lastSet[player] = now
		setPower(value)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastSet[player] = nil
	end)
end

return PowerPanelServer
