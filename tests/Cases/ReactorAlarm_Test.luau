-- Tests for ReplicatedStorage.Shared.ReactorAlarm: which reactor readings are critical, the plate's
-- text, when the siren sounds and how the red lamps pulse (Config.ReactorAlarm).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local ReactorAlarm = require(ReplicatedStorage.Shared.ReactorAlarm)
	local expect = t.expect

	local cfg = Config.ReactorAlarm
	local limits = Config.Reactor

	-- readings that are fine everywhere
	local function calm(): { [string]: number }
		return { Temperature = 300, Pressure = 150, Fuel = 100 }
	end

	t.test("Config.ReactorAlarm: temperature and pressure, not low fuel; the siren 6 s on, 15 s off", function()
		expect.equal(#cfg.Stats, 2)
		expect.equal(table.find(cfg.Stats, "Fuel"), nil) -- low fuel is no alarm (user's choice, 2026-12-05)
		for _, stat in { "Temperature", "Pressure" } do
			expect.truthy(table.find(cfg.Stats, stat) ~= nil)
			expect.truthy(limits[stat].Warning ~= nil and limits[stat].Danger ~= nil)
			expect.equal(type(cfg.Names[stat]), "string")
		end
		expect.equal(cfg.SirenOnSeconds, 6) -- user's choice, 2026-12-05
		expect.equal(cfg.SirenOffSeconds, 15)
		expect.truthy(cfg.SirenHoldSeconds >= 0)
		expect.truthy(cfg.PulseSeconds > 0)
		expect.truthy(cfg.LightLow >= 0 and cfg.LightLow < cfg.LightHigh)
		expect.truthy(cfg.SirenVolume > 0 and cfg.SirenVolume <= 1)
		-- the old centre pop-up is gone
		expect.equal(cfg.ShowSeconds, nil)
		expect.equal(cfg.RepeatSeconds, nil)
	end)

	t.test("levelOf: warning and danger from Config.Reactor, low fuel too; a broken reading is normal", function()
		expect.equal(ReactorAlarm.levelOf("Temperature", 300, limits), "Normal")
		expect.equal(ReactorAlarm.levelOf("Temperature", 600, limits), "Warning")
		expect.equal(ReactorAlarm.levelOf("Temperature", 850, limits), "Danger")
		expect.equal(ReactorAlarm.levelOf("Pressure", 185, limits), "Warning")
		expect.equal(ReactorAlarm.levelOf("Pressure", 200, limits), "Danger")
		expect.equal(ReactorAlarm.levelOf("Fuel", 25, limits), "Warning")
		expect.equal(ReactorAlarm.levelOf("Fuel", 5, limits), "Danger")
		expect.equal(ReactorAlarm.levelOf("Temperature", nil, limits), "Normal")
		expect.equal(ReactorAlarm.levelOf("Temperature", 0 / 0, limits), "Normal")
		expect.equal(ReactorAlarm.levelOf("Nope", 5, limits), "Normal")
	end)

	-- update: which readings are critical now, and whether the alarm (siren, red lamps, plate) is on

	t.test("update: nothing while the reactor is fine", function()
		local memory = ReactorAlarm.newMemory()
		local critical, alarm = ReactorAlarm.update(memory, calm(), 0, cfg, limits)
		expect.deepEqual(critical, {})
		expect.falsy(alarm)
	end)

	t.test("update: warning-level readings are not critical", function()
		local memory = ReactorAlarm.newMemory()
		local warm = calm()
		warm.Temperature = 650
		warm.Pressure = 185
		warm.Fuel = 25
		local critical, alarm = ReactorAlarm.update(memory, warm, 0, cfg, limits)
		expect.deepEqual(critical, {})
		expect.falsy(alarm)
	end)

	t.test("update: the critical readings in the order of Config.ReactorAlarm.Stats; a warning beside them is left out", function()
		local memory = ReactorAlarm.newMemory()
		local r = calm()
		r.Pressure = 210 -- danger
		r.Temperature = 820 -- danger
		local critical, alarm = ReactorAlarm.update(memory, r, 0, cfg, limits)
		expect.deepEqual(critical, { "Temperature", "Pressure" })
		expect.truthy(alarm)
		local warm = calm()
		warm.Pressure = 185 -- warning only
		warm.Temperature = 820
		expect.deepEqual((ReactorAlarm.update(ReactorAlarm.newMemory(), warm, 0, cfg, limits)), { "Temperature" })
	end)

	t.test("update: the alarm holds SirenHoldSeconds after the danger is gone, still naming what it was", function()
		local memory = ReactorAlarm.newMemory()
		local r = calm()
		r.Pressure = 210
		local critical, on = ReactorAlarm.update(memory, r, 10, cfg, limits)
		expect.truthy(on)
		expect.deepEqual(critical, { "Pressure" })
		r.Pressure = 190
		local held, still = ReactorAlarm.update(memory, r, 10 + cfg.SirenHoldSeconds - 0.1, cfg, limits)
		expect.truthy(still)
		expect.deepEqual(held, { "Pressure" }) -- no flicker of the plate's text on the line
		local gone, off = ReactorAlarm.update(memory, r, 10 + cfg.SirenHoldSeconds + 0.1, cfg, limits)
		expect.falsy(off)
		expect.deepEqual(gone, {})
	end)

	t.test("update: fuel at its danger level raises no alarm", function()
		local r = calm()
		r.Fuel = 5
		local critical, alarm = ReactorAlarm.update(ReactorAlarm.newMemory(), r, 0, cfg, limits)
		expect.deepEqual(critical, {})
		expect.falsy(alarm)
	end)

	t.test("update: missing readings are ignored", function()
		local memory = ReactorAlarm.newMemory()
		local critical, alarm = ReactorAlarm.update(memory, {}, 0, cfg, limits)
		expect.deepEqual(critical, {})
		expect.falsy(alarm)
	end)

	-- the critical readings travel to the clients as one FacilityState attribute

	t.test("encode / decode: the critical readings as text; decode keeps only known stats, once", function()
		expect.equal(ReactorAlarm.encode({ "Temperature", "Pressure" }), "Temperature,Pressure")
		expect.equal(ReactorAlarm.encode({}), "")
		expect.deepEqual(ReactorAlarm.decode("Temperature,Pressure", cfg), { "Temperature", "Pressure" })
		expect.deepEqual(ReactorAlarm.decode("Pressure,Nope,Fuel,Pressure,Temperature", cfg), { "Temperature", "Pressure" })
		expect.deepEqual(ReactorAlarm.decode("", cfg), {})
		expect.deepEqual(ReactorAlarm.decode(nil, cfg), {})
		expect.deepEqual(ReactorAlarm.decode(5, cfg), {})
	end)

	-- the plate at the top of the screen (the same look as the fire plate)

	t.test("bannerText: REACTOR CRITICAL and what is critical; a general one while only held; empty when calm", function()
		expect.equal(ReactorAlarm.bannerText({ "Temperature" }, true, cfg), "REACTOR CRITICAL: " .. cfg.Names.Temperature)
		expect.equal(
			ReactorAlarm.bannerText({ "Temperature", "Pressure" }, true, cfg),
			"REACTOR CRITICAL: " .. cfg.Names.Temperature .. ", " .. cfg.Names.Pressure
		)
		expect.equal(ReactorAlarm.bannerText({}, true, cfg), "REACTOR CRITICAL")
		expect.equal(ReactorAlarm.bannerText({ "Temperature" }, false, cfg), "")
		expect.equal(ReactorAlarm.bannerText({}, false, cfg), "")
	end)

	-- the siren: SirenOnSeconds of sound, SirenOffSeconds of quiet, from the start of the alarm

	t.test("sirenOn: on for SirenOnSeconds from the alarm's start, then quiet, then again", function()
		local on, off = cfg.SirenOnSeconds, cfg.SirenOffSeconds
		expect.truthy(ReactorAlarm.sirenOn(0, cfg))
		expect.truthy(ReactorAlarm.sirenOn(on - 0.1, cfg))
		expect.falsy(ReactorAlarm.sirenOn(on + 0.1, cfg))
		expect.falsy(ReactorAlarm.sirenOn(on + off - 0.1, cfg))
		expect.truthy(ReactorAlarm.sirenOn(on + off + 0.1, cfg)) -- the next round
		expect.truthy(ReactorAlarm.sirenOn(3 * (on + off) + 1, cfg))
	end)

	t.test("sirenOn: broken or negative time is quiet", function()
		expect.falsy(ReactorAlarm.sirenOn(-1, cfg))
		expect.falsy(ReactorAlarm.sirenOn(0 / 0, cfg))
		expect.falsy(ReactorAlarm.sirenOn(math.huge, cfg))
		expect.falsy(ReactorAlarm.sirenOn(nil, cfg))
	end)

	t.test("pulse: dark at the start of a pulse, bright half way, always 0..1", function()
		expect.near(ReactorAlarm.pulse(0, cfg), 0, 1e-6)
		expect.near(ReactorAlarm.pulse(cfg.PulseSeconds / 2, cfg), 1, 1e-6)
		expect.near(ReactorAlarm.pulse(cfg.PulseSeconds, cfg), 0, 1e-6)
		for i = 0, 40 do
			local p = ReactorAlarm.pulse(i * 0.137, cfg)
			expect.truthy(p >= 0 and p <= 1)
		end
		expect.equal(ReactorAlarm.pulse(0 / 0, cfg), 0)
	end)

	t.test("lampLook: red, between LightLow and LightHigh", function()
		local color, brightness, partColor = ReactorAlarm.lampLook(0, cfg)
		expect.equal(color, cfg.LightColor)
		expect.near(brightness, cfg.LightLow, 1e-6)
		expect.equal(partColor, cfg.LampLow)
		local _, bright, partBright = ReactorAlarm.lampLook(1, cfg)
		expect.near(bright, cfg.LightHigh, 1e-6)
		expect.equal(partBright, cfg.LampHigh)
	end)
end
