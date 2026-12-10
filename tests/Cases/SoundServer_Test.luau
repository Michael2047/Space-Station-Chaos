-- Tests for ServerScriptService.Server.SoundServer: one-shot sounds the server plays on a part
-- (everyone near hears them), with the ids and parts of clips from Config.Sounds.
return function(t)
	local SoundServer = require(game:GetService("ServerScriptService").Server.SoundServer)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	local CFG = {
		RollOffMaxDistance = 50,
		FallDelay = 0.2,
		Clips = {
			Plain = { Id = "rbxassetid://1", Volume = 0.7 },
			Part = { Id = "rbxassetid://2", Volume = 0.5, From = 0.4, To = 1.2 },
		},
	}

	local function soundsIn(parent: Instance): { Sound }
		local list = {}
		for _, c in parent:GetChildren() do
			if c:IsA("Sound") then
				table.insert(list, c)
			end
		end
		return list
	end

	-- make: a Sound set up from its clip

	t.test("make sets the id, volume, name and hearing range", function()
		local s = SoundServer.make("Plain", CFG)
		expect.equal(s.Name, "Plain")
		expect.equal(s.SoundId, "rbxassetid://1")
		expect.near(s.Volume, 0.7, 1e-6)
		expect.equal(s.RollOffMaxDistance, 50)
		expect.falsy(s.PlaybackRegionsEnabled)
		s:Destroy()
	end)

	t.test("make plays only From..To of a clip that has them", function()
		local s = SoundServer.make("Part", CFG)
		expect.truthy(s.PlaybackRegionsEnabled)
		expect.near(s.PlaybackRegion.Min, 0.4, 1e-6)
		expect.near(s.PlaybackRegion.Max, 1.2, 1e-6)
		s:Destroy()
	end)

	t.test("make of an unknown clip is nil", function()
		expect.equal(SoundServer.make("Nope", CFG), nil)
	end)

	-- play: puts the sound on the part and starts it

	t.test("play puts the sound on the part", function()
		local part = Instance.new("Part")
		local s = SoundServer.play(part, "Plain", 0, CFG)
		expect.truthy(s ~= nil)
		expect.equal((s :: Sound).Parent, part)
		expect.equal(#soundsIn(part), 1)
		part:Destroy()
	end)

	t.test("play with a delay adds the sound only after it", function()
		local part = Instance.new("Part")
		SoundServer.play(part, "Plain", 0.1, CFG)
		expect.equal(#soundsIn(part), 0)
		task.wait(0.2)
		expect.equal(#soundsIn(part), 1)
		part:Destroy()
	end)

	t.test("play without a part or with an unknown clip does nothing", function()
		expect.equal(SoundServer.play(nil, "Plain", 0, CFG), nil)
		local part = Instance.new("Part")
		expect.equal(SoundServer.play(part, "Nope", 0, CFG), nil)
		expect.equal(#soundsIn(part), 0)
		part:Destroy()
	end)

	-- playTrip: the slip sound, and the fall sound right after it

	t.test("playTrip plays the slip now and the fall FallDelay later, on the body", function()
		local cfg = {
			RollOffMaxDistance = 50,
			FallDelay = 0.1,
			Clips = { BananaSlip = { Id = "rbxassetid://3", Volume = 1 }, FallImpact = { Id = "rbxassetid://4", Volume = 1 } },
		}
		local root = Instance.new("Part")
		SoundServer.playTrip(root, cfg)
		expect.truthy(root:FindFirstChild("BananaSlip") ~= nil)
		expect.equal(root:FindFirstChild("FallImpact"), nil)
		task.wait(0.2)
		expect.truthy(root:FindFirstChild("FallImpact") ~= nil)
		root:Destroy()
	end)

	-- the game's clips

	t.test("Config.Sounds has every clip the game plays, with an asset id and a volume", function()
		local clips = Config.Sounds.Clips
		for _, name in { "BananaSlip", "FallImpact", "MopBreak", "Locker", "MicOn", "MicOff" } do
			local clip = clips[name]
			expect.truthy(clip ~= nil)
			expect.truthy(string.match(clip.Id, "^rbxassetid://%d+$") ~= nil)
			expect.truthy(clip.Volume > 0 and clip.Volume <= 1)
		end
		expect.truthy(Config.Sounds.RollOffMaxDistance > 0)
	end)

	-- the punching bag's "Huss huss huss" (user, 2026-12-09): the HussHussHussSound file, heard near the bag
	t.test("Config.Sounds has the bag's huss clip, heard as far as a punch", function()
		local huss = Config.Sounds.Clips.BagHuss
		expect.truthy(huss ~= nil)
		expect.equal(huss.Id, "rbxassetid://91554347444647")
		expect.truthy(huss.Volume > 0 and huss.Volume <= 1)
		expect.equal(huss.RollOffMax, Config.Sounds.Clips.BagHit.RollOffMax)
	end)

	-- the hazmat suit: a zipper when it goes on and off (heard nearby), a quiet breathing loop
	-- inside the helmet (only the wearer hears it, SuitController)
	t.test("Config.Sounds has the suit's zippers and a quiet looping breath", function()
		local clips = Config.Sounds.Clips
		for _, name in { "SuitOn", "SuitOff", "SuitBreathing" } do
			local clip = clips[name]
			expect.truthy(clip ~= nil)
			expect.truthy(string.match(clip.Id, "^rbxassetid://%d+$") ~= nil)
			expect.truthy(clip.Volume > 0 and clip.Volume <= 1)
		end
		expect.truthy(clips.SuitBreathing.Volume <= 0.4) -- in the background, never over the game
	end)

	-- the user found the suit too loud (2026-12-06): both zippers and the breath, 40% quieter
	t.test("the suit's zippers and its breathing are 40% quieter than before", function()
		local clips = Config.Sounds.Clips
		expect.near(clips.SuitOn.Volume, 0.7 * 0.6, 1e-6)
		expect.near(clips.SuitOff.Volume, 0.7 * 0.6, 1e-6)
		expect.near(clips.SuitBreathing.Volume, 0.25 * 0.6, 1e-6)
	end)

	t.test("the fall sound starts right after the slip sound", function()
		expect.near(Config.Sounds.FallDelay, 0.2, 0.05) -- BananaSlip is 0.2 s long
	end)

	t.test("the intercom clip: the first click turns the mic on, the second turns it off", function()
		local on, off = Config.Sounds.Clips.MicOn, Config.Sounds.Clips.MicOff
		expect.equal(on.Id, off.Id) -- one file with both clicks
		expect.truthy(on.From < on.To and on.To <= off.From and off.From < off.To)
	end)

	-- loop: a sound that keeps playing on a part (the reactor's hum)

	t.test("loop plays a looped sound on the part", function()
		local part = Instance.new("Part")
		local s = SoundServer.loop(part, "Plain", CFG) :: Sound
		expect.equal(s.Parent, part)
		expect.truthy(s.Looped)
		expect.equal(s.Name, "Plain")
		part:Destroy()
	end)

	t.test("loop again on the same part keeps the one sound", function()
		local part = Instance.new("Part")
		local a = SoundServer.loop(part, "Plain", CFG)
		local b = SoundServer.loop(part, "Plain", CFG)
		expect.equal(a, b)
		local count = 0
		for _, c in part:GetChildren() do
			if c:IsA("Sound") then
				count += 1
			end
		end
		expect.equal(count, 1)
		part:Destroy()
	end)

	t.test("loop without a part or with an unknown clip does nothing", function()
		expect.equal(SoundServer.loop(nil, "Plain", CFG), nil)
		expect.equal(SoundServer.loop(Instance.new("Part"), "Nope", CFG), nil)
	end)

	t.test("loop of a clip with From..To repeats only that part", function()
		local part = Instance.new("Part")
		local s = SoundServer.loop(part, "Part", CFG) :: Sound
		expect.truthy(s.PlaybackRegionsEnabled)
		expect.near(s.LoopRegion.Min, 0.4, 1e-6)
		expect.near(s.LoopRegion.Max, 1.2, 1e-6)
		part:Destroy()
	end)

	-- stopLoop: ends a looped sound (the shower's water stops, the conveyor is switched off)

	t.test("stopLoop removes the looped sound from the part", function()
		local part = Instance.new("Part")
		SoundServer.loop(part, "Plain", CFG)
		SoundServer.stopLoop(part, "Plain")
		expect.equal(part:FindFirstChild("Plain"), nil)
		part:Destroy()
	end)

	t.test("stopLoop without that sound or without a part does nothing", function()
		local part = Instance.new("Part")
		SoundServer.stopLoop(part, "Plain")
		SoundServer.stopLoop(nil, "Plain")
		expect.equal(#part:GetChildren(), 0)
		part:Destroy()
	end)

	t.test("after stopLoop the loop can start again", function()
		local part = Instance.new("Part")
		local a = SoundServer.loop(part, "Plain", CFG)
		SoundServer.stopLoop(part, "Plain")
		local b = SoundServer.loop(part, "Plain", CFG)
		expect.truthy(b ~= nil and b ~= a)
		expect.equal((b :: Sound).Parent, part)
		part:Destroy()
	end)

	t.test("Config.Sounds has the station's machine and action sounds", function()
		local clips = Config.Sounds.Clips
		for _, name in {
			"CoffeeBrew", "Drink", "FridgeOpen", "FridgeClose", "VendingBuy", "ConveyorRun", "ConveyorSwitch",
			"WarehouseOrder", "Shower", "CctvSwitch", "CctvEnter", "CctvExit", "MicrowaveRun", "MicrowaveDone",
			"FuelRodInsert", "FuelRodExtract", "StoreItem", "Extinguisher",
		} do
			local clip = clips[name]
			if clip == nil then
				error("no clip " .. name)
			end
			expect.truthy(string.match(clip.Id, "^rbxassetid://%d+$") ~= nil)
			expect.truthy(clip.Volume > 0 and clip.Volume <= 1)
			if clip.From or clip.To then
				expect.truthy(clip.From >= 0 and clip.From < clip.To)
			end
		end
	end)

	t.test("the fridge clip: the door opens in its first part and shuts in the second", function()
		local open, close = Config.Sounds.Clips.FridgeOpen, Config.Sounds.Clips.FridgeClose
		expect.equal(open.Id, close.Id)
		expect.truthy(open.To <= close.From)
	end)

	t.test("the CCTV clip: the screen turns on in its first part and off in the second", function()
		local enter, exit = Config.Sounds.Clips.CctvEnter, Config.Sounds.Clips.CctvExit
		expect.equal(enter.Id, exit.Id)
		expect.truthy(enter.To <= exit.From)
	end)

	t.test("fuel rods in and out and storing an item share the insert sound", function()
		local clips = Config.Sounds.Clips
		expect.equal(clips.FuelRodExtract.Id, clips.FuelRodInsert.Id)
		expect.equal(clips.StoreItem.Id, clips.FuelRodInsert.Id)
	end)

	t.test("make uses a clip's own hearing range when it has one", function()
		local cfg = { RollOffMaxDistance = 60, Clips = { Far = { Id = "rbxassetid://5", Volume = 0.2, RollOffMin = 12, RollOffMax = 90 } } }
		local s = SoundServer.make("Far", cfg) :: Sound
		expect.equal(s.RollOffMinDistance, 12)
		expect.equal(s.RollOffMaxDistance, 90)
		s:Destroy()
	end)

	t.test("the reactor hum is quiet and heard in the whole hall, from inside the vessel", function()
		local hum = Config.Sounds.Clips.ReactorHum
		expect.truthy(hum.Volume > 0 and hum.Volume <= 0.3)
		expect.truthy(hum.RollOffMin >= 11) -- full volume anywhere next to the 22-stud vessel
		expect.truthy(hum.RollOffMax > hum.RollOffMin)
	end)

	t.test("the real reactor hums: a looped ReactorHum sound plays in the reactor vessel", function()
		local vessel = workspace.Ship.EngineCore.ReactorVessel
		local hum = vessel:FindFirstChild("ReactorHum")
		expect.truthy(hum ~= nil and hum:IsA("Sound"))
		expect.truthy((hum :: Sound).Looped)
		expect.truthy((hum :: Sound).Playing)
	end)

	t.test("the intercom clicks are 20% quieter than the first 0.7", function()
		expect.near(Config.Sounds.Clips.MicOn.Volume, 0.56, 1e-6)
		expect.near(Config.Sounds.Clips.MicOff.Volume, 0.56, 1e-6)
	end)
end
