--!strict
-- Reactor warnings (rules: Shared.ReactorAlarm, numbers: Config.ReactorAlarm). Every reactor tick it
-- reads the readings ReactorServer publishes on FacilityState and, while a reading is critical,
--   * sets FacilityState.ReactorAlarm (the clients pulse the lamps red and show the red plate) and
--     ReactorCritical (which readings, Shared.ReactorAlarm.encode: the plate names them),
--   * sounds the power-cut siren in bursts: SirenOnSeconds from the start of its sound, then
--     SirenOffSeconds quiet (not on top of the power cut's own siren).
-- Off when the round is over (meltdown, everyone dead) and in the training shift.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local ReactorAlarm = require(ReplicatedStorage.Shared.ReactorAlarm)

type DayApi = { isRoundOver: () -> boolean }

local ReactorAlarmServer = {}

-- The watched readings (cfg.Stats) from the FacilityState attributes; missing ones are left out.
function ReactorAlarmServer.readingsFrom(state: Instance, cfg: any): { [string]: any }
	local readings = {}
	for _, stat in cfg.Stats do
		readings[stat] = state:GetAttribute(stat)
	end
	return readings
end

-- The reactor siren: the power cut's siren sound, started again for every burst. In a model with no
-- position, so the whole station hears it.
function ReactorAlarmServer.makeSiren(parent: Instance, cfg: any): Sound
	local siren = Instance.new("Sound")
	siren.Name = "ReactorSiren"
	siren.SoundId = Config.Power.SirenSoundId
	siren.Volume = cfg.SirenVolume
	siren.Looped = false -- a burst is shorter than the sound (Config.ReactorAlarm.SirenOnSeconds)
	siren.Parent = parent
	return siren
end

-- One siren at a time: while the power cut's siren plays, it is the one heard.
function ReactorAlarmServer.sirenPlays(alarm: boolean, blackoutSirenPlaying: boolean): boolean
	return alarm and not blackoutSirenPlaying
end

-- Whether the warnings run: not after the round ended, not in the training shift (InTraining).
function ReactorAlarmServer.active(roundOver: boolean, training: boolean, cfg: any): boolean
	if roundOver then
		return false
	end
	return if training then cfg.InTraining == true else true
end

function ReactorAlarmServer.start(day: DayApi)
	local cfg = Config.ReactorAlarm
	local facility = ReplicatedStorage:WaitForChild("FacilityState")
	local base = workspace:WaitForChild("Ship", 10) or workspace
	local siren = ReactorAlarmServer.makeSiren(base, cfg)

	local memory = ReactorAlarm.newMemory()
	facility:SetAttribute("ReactorAlarm", false)
	facility:SetAttribute("ReactorCritical", "")
	local alarmSince: number? = nil -- when the current alarm started (the siren's bursts count from it)

	task.spawn(function()
		while true do
			task.wait(Config.ReactorSim.TickSeconds)
			local alarm = false
			local critical: { string } = {}
			local now = workspace:GetServerTimeNow()
			if ReactorAlarmServer.active(day.isRoundOver(), GameMode.tutorial(), cfg) then
				local readings = ReactorAlarmServer.readingsFrom(facility, cfg)
				critical, alarm = ReactorAlarm.update(memory, readings, now, cfg, Config.Reactor)
			else
				memory = ReactorAlarm.newMemory() -- a new round starts with a clean slate
			end
			local encoded = ReactorAlarm.encode(critical)
			if facility:GetAttribute("ReactorCritical") ~= encoded then
				facility:SetAttribute("ReactorCritical", encoded)
			end
			if facility:GetAttribute("ReactorAlarm") ~= alarm then
				facility:SetAttribute("ReactorAlarm", alarm)
			end
			if alarm and alarmSince == nil then
				alarmSince = now
			elseif not alarm then
				alarmSince = nil
			end
			local blackoutSiren = base:FindFirstChild("BlackoutSiren")
			local blackoutPlaying = blackoutSiren ~= nil and blackoutSiren:IsA("Sound") and blackoutSiren.IsPlaying
			local play = ReactorAlarmServer.sirenPlays(alarm, blackoutPlaying)
				and ReactorAlarm.sirenOn(if alarmSince then now - alarmSince else nil, cfg)
			if play and not siren.IsPlaying then
				siren.TimePosition = 0 -- every burst from the start of the sound
				siren:Play()
			elseif not play and siren.IsPlaying then
				siren:Stop()
			end
		end
	end)
end

return ReactorAlarmServer
