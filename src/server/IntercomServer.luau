--!strict
-- Intercom Microphone. A player at the Control Room microphone broadcasts their voice
-- through every intercom speaker in the station (Roblox audio API: the player's
-- AudioDeviceInput is wired through old-intercom effects to the AudioEmitter inside each speaker part).
-- Everything happens on the server; the client only presses the prompt.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Intercom = require(ReplicatedStorage.Shared.Intercom)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)

local ON_AIR_COLOR = Color3.fromRGB(255, 60, 60)

type VoiceSound = {
	LowCut: number,
	HighCut: number,
	Distortion: number,
	WobbleDepth: number,
	WobbleRate: number,
	Volume: number,
}

local IntercomServer = {}

-- AudioEmitters of all speakers (a speaker part without one gets one).
function IntercomServer.getEmitters(folder: Instance?): { AudioEmitter }
	local emitters = {}
	if folder == nil then
		return emitters
	end
	for _, speaker in folder:GetChildren() do
		if speaker:IsA("BasePart") then
			local emitter = speaker:FindFirstChildOfClass("AudioEmitter")
			if emitter == nil then
				emitter = Instance.new("AudioEmitter")
				emitter.Parent = speaker
			end
			table.insert(emitters, emitter :: AudioEmitter)
		end
	end
	return emitters
end

-- Wires the voice to the speakers through one chain of effects (made inside `parent`) that makes it
-- sound like an old intercom: no bass, overdriven, muffled, shaking a little.
-- Returns everything it made; destroy it all to go off air.
function IntercomServer.connectVoice(
	input: Instance,
	emitters: { AudioEmitter },
	parent: Instance,
	voice: VoiceSound
): { Instance }
	local lowCut = Instance.new("AudioFilter")
	lowCut.FilterType = Enum.AudioFilterType.Highpass24dB
	lowCut.Frequency = voice.LowCut

	local distortion = Instance.new("AudioDistortion")
	distortion.Level = voice.Distortion

	-- after the distortion: also takes the harsh hiss off it
	local highCut = Instance.new("AudioFilter")
	highCut.FilterType = Enum.AudioFilterType.Lowpass24dB
	highCut.Frequency = voice.HighCut

	local wobble = Instance.new("AudioTremolo")
	wobble.Depth = voice.WobbleDepth
	wobble.Frequency = voice.WobbleRate

	local volume = Instance.new("AudioFader")
	volume.Volume = voice.Volume

	local links: { Instance } = {}
	local function connect(source: Instance, target: Instance)
		local wire = Instance.new("Wire")
		wire.SourceInstance = source
		wire.TargetInstance = target
		wire.Parent = target
		table.insert(links, wire)
	end

	local last = input
	for _, effect in { lowCut, distortion, highCut, wobble, volume } :: { Instance } do
		effect.Parent = parent
		table.insert(links, effect)
		connect(last, effect)
		last = effect
	end
	for _, emitter in emitters do
		connect(last, emitter)
	end
	return links
end

-- onTask: the day task "Make an announcement" is done by staying on air long enough.
function IntercomServer.start(
	state: Instance,
	microphone: BasePart,
	speakerFolder: Instance?,
	notice: RemoteEvent,
	onTask: ((string, Player) -> ())?
)
	local range = Config.ControlRoom.Intercom.UseRange
	local speaker: Player? = nil
	local onAirSince: number? = nil
	local links: { Instance } = {} -- wires and effects of the current broadcast
	local idleColor = microphone.Color

	local prompt = microphone:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Intercom"
	prompt.MaxActivationDistance = range
	prompt.RequiresLineOfSight = false
	prompt.Parent = microphone

	local function refresh()
		prompt.ActionText = if speaker then "Stop talking" else "Talk"
		prompt.ObjectText = if speaker then "Intercom (on air: " .. speaker.DisplayName .. ")" else "Intercom"
		microphone.Color = if speaker then ON_AIR_COLOR else idleColor
	end

	local function stop()
		if speaker then
			SoundServer.play(microphone, "MicOff") -- the second click
		end
		for _, link in links do
			link:Destroy()
		end
		table.clear(links)
		speaker = nil
		onAirSince = nil
		refresh()
	end

	local function start(player: Player): boolean
		local input = player:FindFirstChildOfClass("AudioDeviceInput")
		if input == nil then
			notice:FireClient(player, "Intercom: enable voice chat to talk")
			return false
		end
		links = IntercomServer.connectVoice(
			input,
			IntercomServer.getEmitters(speakerFolder),
			microphone,
			Config.ControlRoom.Intercom.Voice
		)
		speaker = player
		onAirSince = os.clock()
		refresh()
		SoundServer.play(microphone, "MicOn") -- the first click
		return true
	end

	prompt.Triggered:Connect(function(player: Player)
		local distance = Reach.getDistance(player.Character, microphone.Position)
		local decision = Intercom.decideToggle(speaker, player, state:GetAttributes() :: any, distance, range)
		if decision == "Start" then
			start(player)
		elseif decision == "Stop" then
			stop()
		elseif decision == "Busy" then
			notice:FireClient(player, "Intercom is in use")
		elseif decision == "Unavailable" then
			notice:FireClient(player, "Intercom: no power")
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		if player == speaker then
			stop()
		end
	end)

	-- Switch off when the speaker walks away, dies, or the power goes out.
	task.spawn(function()
		while true do
			task.wait(Config.ControlRoom.CheckInterval)
			local current = speaker
			if current then
				local character = current.Character
				local distance = Reach.getDistance(character, microphone.Position)
				if Intercom.shouldStop(state:GetAttributes() :: any, distance, range, Reach.isAlive(character)) then
					stop()
				elseif onTask and Intercom.hasTalkedLongEnough(onAirSince, os.clock(), Config.Day.AnnouncementSeconds) then
					onTask("Announcement", current) -- the day's task list ignores repeats
				end
			end
		end
	end)

	refresh()
end

return IntercomServer
