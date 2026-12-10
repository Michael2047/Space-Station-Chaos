-- Tests for StarterPlayerScripts.Client.SuitController: what the wearer of a hazmat suit sees and
-- hears (the helmet visor on screen, the breathing inside the helmet, the "take it off" hint).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local SuitController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.SuitController)
	local expect = t.expect
	local cfg = Config.Hud

	t.test("makeVisor: a full-screen layer under the HUD, off at first", function()
		local visor = SuitController.makeVisor(cfg)
		expect.truthy(visor.Gui:IsA("ScreenGui"))
		expect.truthy(visor.Gui.IgnoreGuiInset) -- reaches the real screen corners
		expect.falsy(visor.Gui.ResetOnSpawn)
		expect.truthy(visor.Gui.DisplayOrder < 10) -- the HUD (10) stays on top and readable
		expect.falsy(visor.Gui.Enabled)
		expect.truthy(visor.Tint:IsA("Frame"))
		expect.truthy(visor.Mask:IsA("Frame"))
		expect.truthy(visor.Rim:IsA("Frame"))
		visor.Gui:Destroy()
	end)

	t.test("makeVisor: no CanvasGroup (they did not clip and blur text)", function()
		local visor = SuitController.makeVisor(cfg)
		for _, d in visor.Gui:GetDescendants() do
			expect.falsy(d:IsA("CanvasGroup"))
		end
		visor.Gui:Destroy()
	end)

	t.test("setAmount 1 shows the visor at its configured strength, 0 hides it", function()
		local visor = SuitController.makeVisor(cfg)
		SuitController.setAmount(visor, 1, cfg)
		expect.truthy(visor.Gui.Enabled)
		expect.near(visor.Tint.BackgroundTransparency, cfg.VisorTintTransparency)
		local mask = visor.Mask:FindFirstChildOfClass("UIStroke") :: UIStroke
		expect.near(mask.Transparency, cfg.VisorMaskTransparency)
		SuitController.setAmount(visor, 0, cfg)
		expect.falsy(visor.Gui.Enabled)
		expect.near(visor.Tint.BackgroundTransparency, 1)
		expect.near(mask.Transparency, 1)
		visor.Gui:Destroy()
	end)

	t.test("setAmount half way is half as strong; out-of-range amounts are clamped", function()
		local visor = SuitController.makeVisor(cfg)
		SuitController.setAmount(visor, 0.5, cfg)
		expect.near(visor.Tint.BackgroundTransparency, 1 - (1 - cfg.VisorTintTransparency) * 0.5)
		SuitController.setAmount(visor, 5, cfg)
		expect.near(visor.Tint.BackgroundTransparency, cfg.VisorTintTransparency)
		SuitController.setAmount(visor, -1, cfg)
		expect.falsy(visor.Gui.Enabled)
		visor.Gui:Destroy()
	end)

	t.test("hintText: computers are told G, phones the Suit off button", function()
		local pc = SuitController.hintText(false)
		local phone = SuitController.hintText(true)
		expect.truthy(string.find(pc, "[G]", 1, true) ~= nil)
		expect.truthy(string.find(phone, "Suit off", 1, true) ~= nil)
		expect.falsy(string.find(phone, "[G]", 1, true))
	end)

	t.test("makeHint: a small hidden label at the bottom middle, above the bunk hint", function()
		local gui = SuitController.makeHint()
		local label = gui:FindFirstChild("Hint", true)
		expect.truthy(label ~= nil and label:IsA("TextLabel"))
		expect.falsy(gui.Enabled)
		expect.falsy(gui.ResetOnSpawn)
		expect.near(label.AnchorPoint.X, 0.5)
		expect.near(label.Position.X.Scale, 0.5)
		expect.near(label.Position.Y.Scale, 1)
		expect.truthy(-label.Position.Y.Offset > 116 + 20) -- clear of the bunk hint (116 px, 20 tall)
		expect.truthy(label.TextSize <= 16) -- small
		gui:Destroy()
	end)

	t.test("makeBreathing: the breathing clip on repeat, quiet, not playing yet", function()
		local sound = SuitController.makeBreathing(Config.Sounds)
		local clip = Config.Sounds.Clips.SuitBreathing
		expect.equal(sound.SoundId, clip.Id)
		expect.near(sound.Volume, clip.Volume)
		expect.truthy(sound.Looped)
		expect.falsy(sound.IsPlaying)
		sound:Destroy()
	end)
end
