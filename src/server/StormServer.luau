--!strict
-- Solar storms on the server (rules: Shared.Storm, numbers: Config.Storm). Every CheckSeconds it
-- steps the storm, warns the crew and sounds a low siren at the warning. RadiationServer asks rate()
-- for every player; EconomyServer takes the shields' share of the energy.
--
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Bridge.ShieldButton       E raises / lowers the shields
--   Workspace.Ship.RadiationZones            parts with Zone = Config.Storm.ShelterZone: the shelter
--
-- Replicated as attributes of ReplicatedStorage.FacilityState (clients only read them):
--   StormPhase ("Calm" / "Warning" / "Storm"), StormEndsAt (server time), ShieldsUp
-- A power cut or the end of the cycle lowers the shields. No storms in the training.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Palette = require(ReplicatedStorage.Shared.Palette)
local Radiation = require(ReplicatedStorage.Shared.Radiation)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Storm = require(ReplicatedStorage.Shared.Storm)

export type Zone = { Part: BasePart, Zone: string }
export type Deps = {
	isRunning: () -> boolean, -- the cycle runs
	distance: () -> number, -- km from Earth
	zones: { Zone }, -- RadiationServer.getZones
}
export type Api = { rate: (position: Vector3) -> number }

local StormServer = {}

-- The storm's radiation (% per second) at a place.
function StormServer.rateAt(position: Vector3, zones: { Zone }, phase: any, shieldsUp: boolean, cfg: any): number
	local sheltered = false
	for _, zone in zones do
		if zone.Zone == cfg.ShelterZone and Radiation.isInside(zone.Part.CFrame, zone.Part.Size, position) then
			sheltered = true
			break
		end
	end
	return Storm.rate(phase, sheltered, shieldsUp, cfg)
end

function StormServer.findButton(ship: Instance?): BasePart?
	local bridge = ship and ship:FindFirstChild("Bridge")
	local button = bridge and bridge:FindFirstChild("ShieldButton")
	return if button and button:IsA("BasePart") then button else nil
end

function StormServer.makePrompt(button: BasePart): ProximityPrompt
	local prompt = button:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Shields"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Storm.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = button
	return prompt
end

function StormServer.drawButton(button: BasePart, prompt: ProximityPrompt, up: boolean)
	prompt.ActionText = Storm.actionText(up, Config.Storm)
	button.Material = if up then Enum.Material.Neon else Enum.Material.SmoothPlastic
	button.Color = if up then Palette.ReactorBlue else Palette.HazardYellow
end

function StormServer.mayPress(last: number?, now: number, cfg: any): boolean
	return last == nil or now - last >= cfg.ButtonCooldown
end

local function makeSiren(parent: Instance): Sound
	local siren = Instance.new("Sound")
	siren.Name = "StormSiren"
	siren.SoundId = Config.Power.SirenSoundId
	siren.Volume = Config.Storm.SirenVolume
	siren.PlaybackSpeed = Config.Storm.SirenSpeed -- lower than the engine's and the power cut's
	siren.Looped = false
	siren.Parent = parent
	return siren
end

function StormServer.start(deps: Deps): Api
	local cfg = Config.Storm
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local ship = workspace:WaitForChild("Ship", 10)
	local rng = Random.new()
	local state = Storm.newState()
	local shieldsUp = false

	local button = StormServer.findButton(ship)
	local prompt = if button then StormServer.makePrompt(button) else nil

	local function publish()
		facility:SetAttribute("StormPhase", state.Phase)
		facility:SetAttribute("StormEndsAt", state.EndsAt)
	end
	local function setShields(up: boolean)
		shieldsUp = up
		facility:SetAttribute("ShieldsUp", up)
		if button and prompt then
			StormServer.drawButton(button, prompt, up)
		end
	end
	publish()
	setShields(false)

	if button and prompt then
		local lastPress: number? = nil
		prompt.Triggered:Connect(function(player: Player)
			local distance = Reach.getDistance(player.Character, button.Position) -- nil when dead
			local now = os.clock()
			if distance == nil or distance > cfg.UseRange or not deps.isRunning() or not StormServer.mayPress(lastPress, now, cfg) then
				return
			end
			lastPress = now
			local result = Storm.toggleShields(shieldsUp, facility:GetAttribute("Blackout") == true)
			if result == "NoPower" then
				notice:FireClient(player, Storm.shieldText(result, cfg))
				return
			end
			setShields(result == "Up")
			notice:FireAllClients(Storm.shieldText(result, cfg))
		end)
	else
		warn("[Storm] no ShieldButton in Ship.Bridge, the shields are off")
	end

	local api: Api = {
		rate = function(position: Vector3): number
			return StormServer.rateAt(position, deps.zones, state.Phase, shieldsUp, cfg)
		end,
	}
	if GameMode.tutorial() then
		return api -- the training: no storms
	end

	local siren = makeSiren(ship or workspace)
	local function warnCrew()
		publish()
		notice:FireAllClients(Storm.noticeText("Warning", cfg))
		siren.TimePosition = 0
		siren:Play()
		task.delay(cfg.SirenSeconds, function()
			siren:Stop()
		end)
	end

	task.spawn(function()
		while true do
			task.wait(cfg.CheckSeconds)
			local running = deps.isRunning()
			if shieldsUp and (not running or facility:GetAttribute("Blackout") == true) then
				setShields(false)
				if running then
					notice:FireAllClients(Storm.shieldText("NoPower", cfg))
				end
			end
			local stormy = Storm.isStormy(deps.distance(), Config.Flight, cfg)
			local event = Storm.step(state, workspace:GetServerTimeNow(), running, stormy, rng:NextNumber(), cfg)
			if event == "Warning" then
				warnCrew()
			elseif event ~= nil then
				publish()
				local text = Storm.noticeText(event, cfg)
				if text then
					notice:FireAllClients(text)
				end
			end
		end
	end)

	-- Studio only: a storm without waiting for it (execute_luau: ServerStorage.StormStudioStart:Invoke())
	if RunService:IsStudio() then
		local now = Instance.new("BindableFunction")
		now.Name = "StormStudioStart"
		now.OnInvoke = function(): boolean
			local started = Storm.force(state, workspace:GetServerTimeNow(), cfg)
			if started then
				warnCrew()
			end
			return started
		end
		now.Parent = ServerStorage
	end

	return api
end

return StormServer
