--!strict
-- Quiet background music for this player (user, 2026-12-07): the songs in
-- SoundService.StationSounds.<Config.Music.Folder> play one after another in random order, never the
-- same song twice in a row, at Config.Music.Volume.
--   * Off during the end-of-day screen (DayEvent "DayEnd") and the game-over scene ("RoundOver"):
--     it fades out and stops; the next "DayStart" fades in a new song.
--   * Muted while the player sleeps in a bed (player attribute Sleeping): the lullaby plays then
--     (LullabyController), so the song goes on at volume 0 and fades back when they get up.
-- The lobby place plays Config.Music.LobbySongs the same way (startLobby) at LobbyVolume, never paused.
-- Only looks and sounds: decides nothing for the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)

local MusicController = {}

export type Mode = "On" | "Muted" | "Off"
export type Music = {
	Songs: { Sound },
	Roll: () -> number, -- 0 <= n < 1
	Current: Sound?,
	Mode: Mode,
	Fade: Tween?,
}

-- The songs: every Sound directly in root's descendant folder `folder`, in name order.
function MusicController.findSongs(root: Instance, folder: string): { Sound }
	local songs = {}
	local found = root:FindFirstChild(folder, true)
	if found then
		for _, child in found:GetChildren() do
			if child:IsA("Sound") then
				table.insert(songs, child)
			end
		end
	end
	table.sort(songs, function(a, b)
		return a.Name < b.Name
	end)
	return songs
end

-- A random song, not `last` when there is any other one. nil without songs.
function MusicController.nextSong(songs: { Sound }, last: Sound?, roll: () -> number): Sound?
	local choices = {}
	for _, song in songs do
		if song ~= last then
			table.insert(choices, song)
		end
	end
	if #choices == 0 then
		return songs[1] -- one song only (or none): it repeats
	end
	local index = math.clamp(math.floor(roll() * #choices) + 1, 1, #choices)
	return choices[index]
end

-- Whether the music is paused after a DayEvent of this kind.
function MusicController.pausedAfter(paused: boolean, kind: any): boolean
	if kind == "DayEnd" or kind == "RoundOver" then
		return true
	elseif kind == "DayStart" then
		return false
	end
	return paused
end

-- What the music does: off while paused, silent while sleeping, on otherwise.
function MusicController.mode(paused: boolean, sleeping: any): Mode
	if paused then
		return "Off"
	elseif sleeping == true then
		return "Muted"
	end
	return "On"
end

function MusicController.prepare(songs: { Sound }, roll: () -> number): Music
	for _, song in songs do
		song.Looped = false -- the next song follows when one ends
	end
	return { Songs = songs, Roll = roll, Current = nil, Mode = "Off", Fade = nil }
end

local function fadeTo(music: Music, volume: number, cfg: any, after: (() -> ())?)
	if music.Fade then
		music.Fade:Cancel()
		music.Fade = nil
	end
	local song = music.Current
	if song == nil then
		return
	end
	local fade = TweenService:Create(song, TweenInfo.new(cfg.FadeSeconds), { Volume = volume })
	music.Fade = fade
	if after then
		fade.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed then
				after()
			end
		end)
	end
	fade:Play()
end

local function volumeFor(mode: Mode, cfg: any): number
	return if mode == "On" then cfg.Volume else 0
end

-- Starts the next song from the beginning (silent), then fades it to the mode's volume.
local function startNext(music: Music, cfg: any)
	local song = MusicController.nextSong(music.Songs, music.Current, music.Roll)
	if song == nil then
		return
	end
	if music.Current and music.Current ~= song then
		music.Current:Stop()
	end
	music.Current = song
	song.Volume = 0
	song.TimePosition = 0
	song:Play()
	fadeTo(music, volumeFor(music.Mode, cfg), cfg)
end

-- Switches to a mode: On fades the song in (a new one if none is playing), Muted fades it to 0 and
-- keeps it going (starts nothing), Off fades it out and stops it.
function MusicController.set(music: Music, mode: Mode, cfg: any)
	music.Mode = mode
	local song = music.Current
	if mode == "Off" then
		if song and song.Playing then
			fadeTo(music, 0, cfg, function()
				if music.Mode == "Off" then
					song:Stop()
				end
			end)
		end
		return
	end
	if song and song.Playing then
		fadeTo(music, volumeFor(mode, cfg), cfg)
	elseif mode == "On" then
		startNext(music, cfg) -- muted with nothing playing: nothing to start yet
	end
end

-- A song played to its end: the next one starts, unless the music is off.
function MusicController.songEnded(music: Music, cfg: any)
	if music.Mode == "Off" then
		return
	end
	startNext(music, cfg)
end

-- Plays the next song each time the current one ends (once per song).
local function followEnds(music: Music, cfg: any)
	for _, song in music.Songs do
		song.Ended:Connect(function()
			if music.Current == song then
				MusicController.songEnded(music, cfg)
			end
		end)
	end
end

-- A Sound for each asset id under `parent`, in the same order (the lobby's songs: Config.Music.LobbySongs).
function MusicController.makeSongs(ids: { string }, parent: Instance): { Sound }
	local songs = {}
	for i, id in ids do
		local song = Instance.new("Sound")
		song.Name = "Song" .. i
		song.SoundId = id
		song.Looped = false
		song.Parent = parent
		songs[i] = song
	end
	return songs
end

-- Music that never pauses (the lobby): a random song at once, then the next whenever one ends.
function MusicController.playAlways(songs: { Sound }, cfg: any, roll: () -> number): Music
	local music = MusicController.prepare(songs, roll)
	followEnds(music, cfg)
	MusicController.set(music, "On", cfg)
	return music
end

-- The lobby place's client (src/lobby/client): its songs, only for this player.
function MusicController.startLobby()
	local cfg = Config.Music
	local folder = Instance.new("Folder")
	folder.Name = "LobbyMusic"
	folder.Parent = SoundService -- not in the world: heard the same everywhere, only by this player
	local rng = Random.new()
	local lobbyCfg = { Volume = cfg.LobbyVolume, FadeSeconds = cfg.FadeSeconds }
	MusicController.playAlways(MusicController.makeSongs(cfg.LobbySongs, folder), lobbyCfg, function(): number
		return rng:NextNumber()
	end)
end

function MusicController.start()
	local player = Players.LocalPlayer
	local cfg = Config.Music
	-- the songs may still be replicating when the client starts: look again for a few seconds
	local songs = MusicController.findSongs(SoundService, cfg.Folder)
	local waited = 0
	while #songs == 0 and waited < 10 do
		waited += task.wait(0.5)
		songs = MusicController.findSongs(SoundService, cfg.Folder)
	end
	if #songs == 0 then
		warn("[Music] no songs in SoundService ... " .. cfg.Folder .. ", no background music")
		return
	end
	local rng = Random.new()
	local music = MusicController.prepare(songs, function(): number
		return rng:NextNumber()
	end)
	followEnds(music, cfg)

	local paused = false
	local function update()
		local mode = MusicController.mode(paused, player:GetAttribute("Sleeping"))
		if mode ~= music.Mode then
			MusicController.set(music, mode, cfg)
		end
	end

	player:GetAttributeChangedSignal("Sleeping"):Connect(update)
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent
	dayEvent.OnClientEvent:Connect(function(kind: any)
		paused = MusicController.pausedAfter(paused, kind)
		update()
	end)
	update()
end

return MusicController
