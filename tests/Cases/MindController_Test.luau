-- Tests for StarterPlayerScripts.Client.MindController: the dark screen edges / blinks of a
-- mentally exhausted player (the sleep bar itself is in the HUD: StatusController / HudKit).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local MindController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.MindController)
	local expect = t.expect
	local cfg = Config.Exhaustion

	t.test("makeGui builds the dark edges and a blink cover, no bar", function()
		local ui = MindController.makeGui()
		expect.truthy(ui.EffectsGui:IsA("ScreenGui"))
		expect.falsy(ui.EffectsGui.ResetOnSpawn)
		expect.truthy(#ui.Edges >= 4)
		expect.truthy(ui.Blink:IsA("Frame"))
		expect.equal(ui.Blink.BackgroundTransparency, 1) -- no blink at first
		expect.equal(ui.Edges[1].Parent, ui.EffectsGui)
		expect.equal(ui.EffectsGui:FindFirstChild("MindPanel", true), nil)
		ui.EffectsGui:Destroy()
		ui.BlinkGui:Destroy()
	end)

	-- the dark edges sit under the HUD (task list, bars stay readable)
	t.test("the dark edges are drawn under the HUD", function()
		local ui = MindController.makeGui()
		expect.truthy(ui.EffectsGui.DisplayOrder < 10) -- HudGui is 10
		ui.EffectsGui:Destroy()
		ui.BlinkGui:Destroy()
	end)

	t.test("show hides the dark edges below EffectsFrom and shows them above", function()
		local ui = MindController.makeGui()
		MindController.show(ui, cfg.EffectsFrom - 5, cfg)
		for _, edge in ui.Edges do
			expect.falsy(edge.Visible)
		end
		MindController.show(ui, cfg.Max, cfg)
		for _, edge in ui.Edges do
			expect.truthy(edge.Visible)
		end
		ui.EffectsGui:Destroy()
		ui.BlinkGui:Destroy()
	end)

	-- The blink still covers the whole screen, top bar included, over the HUD.
	t.test("the blink covers the whole screen over the HUD", function()
		local ui = MindController.makeGui()
		expect.equal(ui.Blink.Parent, ui.BlinkGui)
		expect.truthy(ui.BlinkGui.IgnoreGuiInset)
		expect.truthy(ui.BlinkGui.DisplayOrder > 10)
		expect.falsy(ui.BlinkGui.ResetOnSpawn)
		ui.EffectsGui:Destroy()
		ui.BlinkGui:Destroy()
	end)
end
