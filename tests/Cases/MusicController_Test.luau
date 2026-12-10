-- Tests for StarterPlayerScripts.Client.MusicController: quiet background songs from
-- SoundService.StationSounds.Music, off during the end-of-day screen and the game-over scene, at
-- volume 0 while the lullaby plays (sleeping).
return function(t)
	local MusicController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.MusicController)
	local expect = t.expect

	local cfg = { Folder = "Music", Volume = 0.15, FadeSeconds = 0.05 }

	local function makeSong(name: string): Sound
		local s = Instance.new("Sound")
		s.Name = name
		s.Volume = 0.5 -- the Studio volume: the config's Volume is used instead
		return s
	end

	local function rollOf(values: { number }): () -> number
		local i = 0
		return function(): number
			i += 1
			return values[(i - 1) % #values + 1]
		end
	end

	-- the songs: every Sound in the folder, in name order (new ones added in Studio count too)
	t.test("findSongs lists the Sounds of the folder by name, nothing without the folder", function()
		local root = Instance.new("Folder")
		expect.equal(#MusicController.findSongs(root, "Music"), 0)
		local folder = Instance.new("Folder")
		folder.Name = "Music"
		folder.Parent = root
		makeSong("Cool Vibes").Parent = folder
		makeSong("Bossa Breeze").Parent = folder
		Instance.new("Folder").Parent = folder -- not a song
		local songs = MusicController.findSongs(root, "Music")
		expect.equal(#songs, 2)
		expect.equal(songs[1].Name, "Bossa Breeze")
		expect.equal(songs[2].Name, "Cool Vibes")
		root:Destroy()
	end)

	t.test("nextSong picks at random but never the same song twice in a row", function()
		local a, b, c = makeSong("A"), makeSong("B"), makeSong("C")
		local songs = { a, b, c }
		expect.equal(MusicController.nextSong(songs, nil, rollOf({ 0 })), a)
		expect.equal(MusicController.nextSong(songs, nil, rollOf({ 0.99 })), c)
		for _, r in { 0, 0.3, 0.5, 0.7, 0.99 } do
			expect.truthy(MusicController.nextSong(songs, b, rollOf({ r })) ~= b)
			expect.truthy(MusicController.nextSong(songs, a, rollOf({ r })) ~= a)
		end
		-- every other song can come next
		local seen = {}
		for _, r in { 0, 0.99 } do
			seen[MusicController.nextSong(songs, a, rollOf({ r }))] = true
		end
		expect.truthy(seen[b] and seen[c])
	end)

	t.test("nextSong with one song repeats it, with none gives nil", function()
		local a = makeSong("A")
		expect.equal(MusicController.nextSong({ a }, a, rollOf({ 0.5 })), a)
		expect.equal(MusicController.nextSong({}, nil, rollOf({ 0.5 })), nil)
	end)

	t.test("pausedAfter: DayEnd and RoundOver stop the music, DayStart brings it back", function()
		expect.truthy(MusicController.pausedAfter(false, "DayEnd"))
		expect.truthy(MusicController.pausedAfter(false, "RoundOver"))
		expect.falsy(MusicController.pausedAfter(true, "DayStart"))
		expect.truthy(MusicController.pausedAfter(true, "Something")) -- other events change nothing
		expect.falsy(MusicController.pausedAfter(false, nil))
	end)

	t.test("mode: Off while paused, Muted while sleeping (the lullaby), On otherwise", function()
		expect.equal(MusicController.mode(false, nil), "On")
		expect.equal(MusicController.mode(false, false), "On")
		expect.equal(MusicController.mode(false, true), "Muted")
		expect.equal(MusicController.mode(true, nil), "Off")
		expect.equal(MusicController.mode(true, true), "Off")
	end)

	t.test("set On starts a song from the beginning and fades it up to the config volume", function()
		local a, b = makeSong("A"), makeSong("B")
		local music = MusicController.prepare({ a, b }, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		expect.equal(music.Current, a)
		expect.truthy(a.Playing)
		expect.falsy(a.Looped) -- the next song follows when it ends
		task.wait(0.3)
		expect.near(a.Volume, 0.15, 0.01)
		a:Stop()
	end)

	t.test("set Muted keeps the song going at volume 0, On brings it back", function()
		local a = makeSong("A")
		local music = MusicController.prepare({ a }, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		task.wait(0.2)
		MusicController.set(music, "Muted", cfg)
		task.wait(0.3)
		expect.truthy(a.Playing)
		expect.near(a.Volume, 0, 0.001)
		MusicController.set(music, "On", cfg)
		task.wait(0.3)
		expect.truthy(a.Playing)
		expect.equal(music.Current, a) -- the same song, not a new one
		expect.near(a.Volume, 0.15, 0.01)
		a:Stop()
	end)

	t.test("set Muted with nothing playing starts nothing; On then starts a song", function()
		local a = makeSong("A")
		local music = MusicController.prepare({ a }, rollOf({ 0 }))
		MusicController.set(music, "Muted", cfg)
		expect.equal(music.Current, nil)
		expect.falsy(a.Playing)
		MusicController.set(music, "On", cfg)
		expect.equal(music.Current, a)
		expect.truthy(a.Playing)
		a:Stop()
	end)

	t.test("set Off fades out and stops; On afterwards starts the next song", function()
		local a, b = makeSong("A"), makeSong("B")
		local music = MusicController.prepare({ a, b }, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		task.wait(0.2)
		MusicController.set(music, "Off", cfg)
		task.wait(0.3)
		expect.falsy(a.Playing)
		MusicController.set(music, "On", cfg)
		expect.equal(music.Current, b) -- a new morning, a new song
		expect.truthy(b.Playing)
		b:Stop()
	end)

	t.test("set On again during the fade-out keeps the song (no stop from the old fade)", function()
		local a, b = makeSong("A"), makeSong("B")
		local music = MusicController.prepare({ a, b }, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		task.wait(0.2)
		MusicController.set(music, "Off", cfg)
		MusicController.set(music, "On", cfg)
		task.wait(0.3)
		expect.equal(music.Current, a)
		expect.truthy(a.Playing)
		expect.near(a.Volume, 0.15, 0.01)
		a:Stop()
	end)

	t.test("songEnded plays another song, but not while Off", function()
		local a, b = makeSong("A"), makeSong("B")
		local music = MusicController.prepare({ a, b }, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		a:Stop()
		MusicController.songEnded(music, cfg)
		expect.equal(music.Current, b)
		expect.truthy(b.Playing)
		-- muted (sleeping): the next song starts silently
		b:Stop()
		MusicController.set(music, "Muted", cfg)
		MusicController.songEnded(music, cfg)
		expect.equal(music.Current, a)
		expect.truthy(a.Playing)
		task.wait(0.2)
		expect.near(a.Volume, 0, 0.001)
		-- off: nothing new starts
		MusicController.set(music, "Off", cfg)
		task.wait(0.2)
		MusicController.songEnded(music, cfg)
		expect.falsy(a.Playing)
		expect.falsy(b.Playing)
	end)

	-- the lobby's songs are asset ids in the config: a Sound for each
	t.test("makeSongs makes a Sound per id under the parent, in the same order", function()
		local parent = Instance.new("Folder")
		local songs = MusicController.makeSongs({ "rbxassetid://1", "rbxassetid://2" }, parent)
		expect.equal(#songs, 2)
		expect.equal(songs[1].SoundId, "rbxassetid://1")
		expect.equal(songs[2].SoundId, "rbxassetid://2")
		for _, song in songs do
			expect.equal(song.Parent, parent)
			expect.falsy(song.Looped)
		end
		expect.truthy(songs[1].Name ~= songs[2].Name)
		expect.equal(#MusicController.makeSongs({}, parent), 0) -- no ids: no songs
		parent:Destroy()
	end)

	-- the lobby: nothing pauses it, a random song plays at once
	t.test("playAlways starts a random song at once and stays On", function()
		local a, b = makeSong("A"), makeSong("B")
		local music = MusicController.playAlways({ a, b }, cfg, rollOf({ 0.99 }))
		expect.equal(music.Mode, "On")
		expect.equal(music.Current, b)
		expect.truthy(b.Playing)
		task.wait(0.3)
		expect.near(b.Volume, 0.15, 0.01)
		b:Stop()
	end)

	t.test("playAlways with no songs does not error", function()
		local music = MusicController.playAlways({}, cfg, rollOf({ 0 }))
		expect.equal(music.Current, nil)
	end)

	t.test("startLobby plays one of the config's lobby songs from SoundService.LobbyMusic", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local SoundService = game:GetService("SoundService")
		MusicController.startLobby()
		local folder = SoundService:FindFirstChild("LobbyMusic")
		expect.truthy(folder ~= nil)
		local songs = folder:GetChildren()
		expect.equal(#songs, #Config.Music.LobbySongs)
		local playing = 0
		for _, song in songs do
			expect.truthy(table.find(Config.Music.LobbySongs, (song :: Sound).SoundId) ~= nil)
			if (song :: Sound).Playing then
				playing += 1
			end
		end
		expect.equal(playing, 1)
		-- the lobby has its own volume (Config.Music.LobbyVolume), not the station's
		task.wait(Config.Music.FadeSeconds + 0.3)
		for _, song in songs do
			if (song :: Sound).Playing then
				expect.near((song :: Sound).Volume, Config.Music.LobbyVolume, 0.01)
			end
		end
		folder:Destroy()
	end)

	t.test("with no songs set does nothing and does not error", function()
		local music = MusicController.prepare({}, rollOf({ 0 }))
		MusicController.set(music, "On", cfg)
		MusicController.songEnded(music, cfg)
		MusicController.set(music, "Off", cfg)
		expect.equal(music.Current, nil)
	end)
end
