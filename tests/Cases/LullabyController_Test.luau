-- Tests for StarterPlayerScripts.Client.LullabyController: the music box melody (SoundService
-- MusicBoxNewDay) while the player sleeps and through the end-of-day screen, gone in the morning.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local LullabyController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.LullabyController)
	local expect = t.expect

	t.test("shouldPlay: while sleeping or during the end-of-day screen, otherwise not", function()
		expect.truthy(LullabyController.shouldPlay(true, false))
		expect.truthy(LullabyController.shouldPlay(false, true))
		expect.truthy(LullabyController.shouldPlay(true, true))
		expect.falsy(LullabyController.shouldPlay(false, false))
		expect.falsy(LullabyController.shouldPlay(nil, false)) -- the attribute is nil when awake
	end)

	t.test("eveningAfter: DayEnd starts the evening, DayStart and RoundOver end it", function()
		expect.truthy(LullabyController.eveningAfter(false, "DayEnd"))
		expect.falsy(LullabyController.eveningAfter(true, "DayStart"))
		expect.falsy(LullabyController.eveningAfter(true, "RoundOver"))
		-- anything else changes nothing
		expect.truthy(LullabyController.eveningAfter(true, "Something"))
		expect.falsy(LullabyController.eveningAfter(false, nil))
	end)

	local function quick(): any
		return { Sound = "MusicBoxNewDay", FadeInSeconds = 0.05, FadeOutSeconds = 0.05 }
	end

	local function makeSound(): Sound
		local sound = Instance.new("Sound")
		sound.Volume = 0.8 -- what the user set in Studio
		return sound
	end

	t.test("prepare loops the melody and remembers its own volume", function()
		local sound = makeSound()
		local music = LullabyController.prepare(sound)
		expect.truthy(sound.Looped)
		expect.near(music.FullVolume, 0.8)
		expect.falsy(music.On)
		sound:Destroy()
	end)

	t.test("set on: plays from the start and fades up to its own volume", function()
		local sound = makeSound()
		local music = LullabyController.prepare(sound)
		LullabyController.set(music, true, quick())
		expect.truthy(sound.Playing)
		expect.equal(sound.TimePosition, 0)
		task.wait(0.3)
		expect.near(sound.Volume, 0.8, 0.01)
		sound:Destroy()
	end)

	t.test("set off: fades out, stops, and is ready at full volume again", function()
		local sound = makeSound()
		local music = LullabyController.prepare(sound)
		LullabyController.set(music, true, quick())
		task.wait(0.2)
		LullabyController.set(music, false, quick())
		task.wait(0.3)
		expect.falsy(sound.Playing)
		expect.falsy(music.On)
		sound:Destroy()
	end)

	t.test("set on again during the fade-out keeps playing (no stop from the old fade)", function()
		local sound = makeSound()
		local music = LullabyController.prepare(sound)
		LullabyController.set(music, true, quick())
		LullabyController.set(music, false, quick())
		LullabyController.set(music, true, quick())
		task.wait(0.3)
		expect.truthy(sound.Playing)
		expect.near(sound.Volume, 0.8, 0.01)
		sound:Destroy()
	end)

	t.test("set the same way twice does not restart the melody", function()
		local sound = makeSound()
		local music = LullabyController.prepare(sound)
		LullabyController.set(music, true, quick())
		task.wait(0.1)
		local before = music.Started
		LullabyController.set(music, true, quick())
		expect.equal(music.Started, before)
		sound:Destroy()
	end)

	-- the sound sits in SoundService.StationSounds (the folder of Studio originals), maybe moved later
	t.test("findSound finds the Sound by name in a folder, or right under the root", function()
		local root = Instance.new("Folder")
		local folder = Instance.new("Folder")
		folder.Name = "StationSounds"
		folder.Parent = root
		local inFolder = Instance.new("Sound")
		inFolder.Name = "MusicBoxNewDay"
		inFolder.Parent = folder
		expect.equal(LullabyController.findSound(root, "MusicBoxNewDay"), inFolder)
		-- not a Sound by that name: skipped
		inFolder:Destroy()
		local fake = Instance.new("Folder")
		fake.Name = "MusicBoxNewDay"
		fake.Parent = root
		expect.equal(LullabyController.findSound(root, "MusicBoxNewDay"), nil)
		local direct = Instance.new("Sound")
		direct.Name = "MusicBoxNewDay"
		direct.Parent = root
		expect.equal(LullabyController.findSound(root, "MusicBoxNewDay"), direct)
		expect.equal(LullabyController.findSound(root, "Nothing"), nil)
		root:Destroy()
	end)

	t.test("the place has the MusicBoxNewDay Sound in SoundService", function()
		local sound = LullabyController.findSound(game:GetService("SoundService"), Config.Sounds.Lullaby.Sound)
		expect.truthy(sound ~= nil)
		expect.truthy((sound :: Sound).SoundId ~= "")
	end)

	t.test("Config.Sounds.Lullaby names the sound and has short fades", function()
		local cfg = Config.Sounds.Lullaby
		expect.equal(cfg.Sound, "MusicBoxNewDay")
		expect.truthy(cfg.FadeInSeconds > 0 and cfg.FadeInSeconds <= 5)
		expect.truthy(cfg.FadeOutSeconds > 0 and cfg.FadeOutSeconds <= 5)
		expect.truthy(table.isfrozen(cfg))
	end)
	-- bankruptcy (user, 2026-12-07): no lullaby on a bankrupt evening, even in bed, until the morning
	t.test("silencedAfter: a bankrupt evening silences it until the next morning", function()
		expect.truthy(LullabyController.silencedAfter(false, "DayEnd", { Bankrupt = true }))
		expect.falsy(LullabyController.silencedAfter(false, "DayEnd", {}))
		expect.falsy(LullabyController.silencedAfter(false, "DayEnd", nil))
		expect.falsy(LullabyController.silencedAfter(false, "DayEnd", { Bankrupt = true, Training = true }))
		expect.truthy(LullabyController.silencedAfter(true, "RoundOver", nil)) -- the station closes: still quiet
		expect.falsy(LullabyController.silencedAfter(true, "DayStart", nil)) -- paid off: the morning
		expect.truthy(LullabyController.silencedAfter(true, "Other", nil))
	end)

	t.test("shouldPlay: silenced beats sleeping and the evening", function()
		expect.falsy(LullabyController.shouldPlay(true, true, true))
		expect.truthy(LullabyController.shouldPlay(true, false, false))
		expect.truthy(LullabyController.shouldPlay(false, true, nil))
	end)
end
