-- Tests for ReactorAlarmServer: it reads the reactor readings from FacilityState, sounds the siren
-- in bursts while a reading is critical and decides when the alarms are off (training shift, round over).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Config = require(ReplicatedStorage.Shared.Config)
	local ReactorAlarmServer = require(ServerScriptService.Server.ReactorAlarmServer)
	local expect = t.expect

	local cfg = Config.ReactorAlarm

	t.test("readingsFrom: the watched readings from the attributes, missing ones left out", function()
		local state = Instance.new("Folder")
		state:SetAttribute("Temperature", 650)
		state:SetAttribute("Pressure", 170)
		state:SetAttribute("Radiation", 50) -- not watched
		local readings = ReactorAlarmServer.readingsFrom(state, cfg)
		expect.equal(readings.Temperature, 650)
		expect.equal(readings.Pressure, 170)
		expect.equal(readings.Fuel, nil)
		expect.equal(readings.Radiation, nil)
		state:Destroy()
	end)

	t.test("makeSiren: the power-cut siren sound, not looping (it sounds in bursts), not playing yet", function()
		local parent = Instance.new("Folder")
		local siren = ReactorAlarmServer.makeSiren(parent, cfg)
		expect.equal(siren.Name, "ReactorSiren")
		expect.equal(siren.Parent, parent)
		expect.equal(siren.SoundId, Config.Power.SirenSoundId)
		expect.near(siren.Volume, cfg.SirenVolume, 1e-4) -- a Sound keeps it as a float
		expect.falsy(siren.Looped)
		expect.falsy(siren.IsPlaying)
		parent:Destroy()
	end)

	t.test("sirenPlays: while critical, but not on top of the power-cut siren", function()
		expect.truthy(ReactorAlarmServer.sirenPlays(true, false))
		expect.falsy(ReactorAlarmServer.sirenPlays(true, true))
		expect.falsy(ReactorAlarmServer.sirenPlays(false, false))
	end)

	t.test("active: alarms run in a round, not when it is over or in the training shift", function()
		expect.truthy(ReactorAlarmServer.active(false, false, cfg))
		expect.falsy(ReactorAlarmServer.active(true, false, cfg)) -- round over / meltdown
		expect.equal(ReactorAlarmServer.active(false, true, cfg), cfg.InTraining)
	end)
end
