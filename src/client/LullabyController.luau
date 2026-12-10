--!strict
-- The music box melody (SoundService.StationSounds.MusicBoxNewDay, Config.Sounds.Lullaby) on repeat while this
-- player sleeps in a bed (player attribute Sleeping, set by DayServer) and through the end-of-day
-- screen (DayEvent "DayEnd" until "DayStart" or "RoundOver"). It fades in when they lie down and out
-- when they get up or the morning comes. Only this player hears it. Decides nothing for the server.
-- A bankrupt evening (user, 2026-12-07) is quiet: no melody, even in bed, until the next morning.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local DaySummary = require(ReplicatedStorage.Shared.DaySummary)

local LullabyController = {}

export type Music = {
	Sound: Sound,
	FullVolume: number, -- the Volume set on the Sound in Studio
	On: boolean,
	Started: number, -- how many times it started from the beginning
	Fade: Tween?,
}

function LullabyController.shouldPlay(sleeping: any, evening: boolean, silenced: boolean?): boolean
	if silenced then
		return false
	end
	return sleeping == true or evening
end

-- Quiet after a bankrupt evening's DayEnd (its summary says Bankrupt) until the next DayStart.
function LullabyController.silencedAfter(silenced: boolean, kind: any, summary: any): boolean
	if kind == "DayEnd" then
		return DaySummary.skipScreen(DaySummary.view(nil, summary))
	elseif kind == "DayStart" then
		return false
	end
	return silenced
end

-- Whether the end-of-day screen is up after a DayEvent of this kind.
function LullabyController.eveningAfter(evening: boolean, kind: any): boolean
	if kind == "DayEnd" then
		return true
	elseif kind == "DayStart" or kind == "RoundOver" then
		return false
	end
	return evening
end

-- The first Sound called `name` anywhere under root (it is kept in SoundService.StationSounds).
function LullabyController.findSound(root: Instance, name: string): Sound?
	for _, d in root:GetDescendants() do
		if d.Name == name and d:IsA("Sound") then
			return d
		end
	end
	return nil
end

function LullabyController.prepare(sound: Sound): Music
	sound.Looped = true
	return { Sound = sound, FullVolume = sound.Volume, On = false, Started = 0, Fade = nil }
end

-- Fades the melody in (from the start) or out (then stops it). Asking the same twice does nothing.
function LullabyController.set(music: Music, on: boolean, cfg: any)
	if music.On == on then
		return
	end
	music.On = on
	if music.Fade then
		music.Fade:Cancel()
		music.Fade = nil
	end
	local sound = music.Sound
	if on then
		if not sound.Playing then
			sound.Volume = 0
			sound.TimePosition = 0
			sound:Play()
			music.Started += 1
		end
		local fade = TweenService:Create(sound, TweenInfo.new(cfg.FadeInSeconds), { Volume = music.FullVolume })
		music.Fade = fade
		fade:Play()
	else
		local fade = TweenService:Create(sound, TweenInfo.new(cfg.FadeOutSeconds), { Volume = 0 })
		music.Fade = fade
		fade.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed and not music.On then
				sound:Stop()
				sound.Volume = music.FullVolume
			end
		end)
		fade:Play()
	end
end

function LullabyController.start()
	local player = Players.LocalPlayer
	local cfg = Config.Sounds.Lullaby
	-- it may still be replicating when the client starts: look again for a few seconds
	local found = LullabyController.findSound(SoundService, cfg.Sound)
	local waited = 0
	while found == nil and waited < 10 do
		waited += task.wait(0.5)
		found = LullabyController.findSound(SoundService, cfg.Sound)
	end
	if found == nil then
		warn("[Lullaby] no Sound " .. cfg.Sound .. " in SoundService, no music while sleeping")
		return
	end
	local music = LullabyController.prepare(found)
	local evening = false
	local silenced = false

	local function update()
		LullabyController.set(music, LullabyController.shouldPlay(player:GetAttribute("Sleeping"), evening, silenced), cfg)
	end

	player:GetAttributeChangedSignal("Sleeping"):Connect(update)
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent
	dayEvent.OnClientEvent:Connect(function(kind: any, _day: any, summary: any)
		evening = LullabyController.eveningAfter(evening, kind)
		silenced = LullabyController.silencedAfter(silenced, kind, summary)
		update()
	end)
	update()
end

return LullabyController
