--!strict
-- One-shot sound effects the server plays on a part: a Sound played on the server replicates, so
-- everyone near the part hears it (fading out by Config.Sounds.RollOffMaxDistance). Clips, their
-- volumes and the parts of a file to play (From..To seconds) are in Config.Sounds.Clips.
-- The sound removes itself a few seconds later.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local CLEANUP_SECONDS = 5 -- every clip is shorter than this

local SoundServer = {}

-- A Sound for the clip `name` (nil for an unknown clip), not parented and not playing.
function SoundServer.make(name: string, cfg: any?): Sound?
	local settings = cfg or Config.Sounds
	local clip = settings.Clips[name]
	if clip == nil then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = clip.Id
	sound.Volume = clip.Volume
	sound.RollOffMaxDistance = clip.RollOffMax or settings.RollOffMaxDistance
	if clip.RollOffMin then
		sound.RollOffMinDistance = clip.RollOffMin
	end
	if clip.From and clip.To then
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(clip.From, clip.To)
	end
	return sound
end

-- Plays the clip on `part` after `delay` seconds (0 = now). Returns the sound when it starts now.
function SoundServer.play(part: Instance?, name: string, delay: number?, cfg: any?): Sound?
	if part == nil then
		return nil
	end
	local sound = SoundServer.make(name, cfg)
	if sound == nil then
		return nil
	end
	local function start()
		if not pcall(function()
			sound.Parent = part
		end) then
			sound:Destroy() -- the part was destroyed meanwhile (a player who left)
			return
		end
		sound:Play()
		task.delay(CLEANUP_SECONDS, function()
			sound:Destroy()
		end)
	end
	if delay and delay > 0 then
		task.delay(delay, start)
		return nil
	end
	start()
	return sound
end

-- A sound that plays on repeat on `part` for good (the reactor's hum). Calling it again returns
-- the sound already there.
function SoundServer.loop(part: Instance?, name: string, cfg: any?): Sound?
	if part == nil then
		return nil
	end
	local existing = part:FindFirstChild(name)
	if existing and existing:IsA("Sound") then
		return existing
	end
	local sound = SoundServer.make(name, cfg)
	if sound == nil then
		return nil
	end
	sound.Looped = true
	if sound.PlaybackRegionsEnabled then
		sound.LoopRegion = sound.PlaybackRegion -- repeat only the clip's part, not the whole file
	end
	sound.Parent = part
	sound:Play()
	return sound
end

-- Ends the looped sound `name` on `part` (water off, a machine stops). Nothing there: nothing happens.
function SoundServer.stopLoop(part: Instance?, name: string)
	local existing = part and part:FindFirstChild(name)
	if existing and existing:IsA("Sound") then
		existing:Stop()
		existing:Destroy()
	end
end

-- Slipping (a banana peel, a puddle): the slip sound, then the fall sound right after it.
function SoundServer.playTrip(root: BasePart?, cfg: any?)
	local settings = cfg or Config.Sounds
	SoundServer.play(root, "BananaSlip", 0, settings)
	SoundServer.play(root, "FallImpact", settings.FallDelay, settings)
end

return SoundServer
