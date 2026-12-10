-- Tests for StarterPlayerScripts.Client.DartsController: the aiming view at the dartboard.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local DartsController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.DartsController)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect
	local cfg = Config.Darts

	t.test("makeGui builds a hidden view with a crosshair, a score line and a Modal quit button", function()
		local ui = DartsController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Crosshair:IsA("Frame"))
		expect.truthy(ui.Info:IsA("TextLabel"))
		expect.truthy(ui.Quit:IsA("TextButton"))
		expect.truthy(ui.Quit.Modal) -- frees the first-person mouse while aiming
		ui.Gui:Destroy()
	end)

	t.test("cameraCFrame: ViewDistance in front of the board, looking at its centre", function()
		local board = CFrame.new(-55.69, 7, -40) -- front looks to world -X
		local cf = DartsController.cameraCFrame(board, 0.15, cfg)
		expect.near((cf.Position - Vector3.new(-55.69 - 0.15 - cfg.ViewDistance, 7, -40)).Magnitude, 0, 1e-4)
		expect.near((cf.LookVector - Vector3.new(1, 0, 0)).Magnitude, 0, 1e-4)
	end)

	t.test("sway stays within SwayAmount and moves over time", function()
		local moved = false
		local x0, y0 = DartsController.sway(0, cfg)
		for i = 0, 40 do
			local x, y = DartsController.sway(i * 0.05, cfg)
			expect.truthy(math.sqrt(x * x + y * y) <= cfg.SwayAmount + 1e-9)
			if math.abs(x - x0) + math.abs(y - y0) > 1e-3 then
				moved = true
			end
		end
		expect.truthy(moved)
	end)

	t.test("infoText shows darts left, the total and the last hit", function()
		expect.equal(DartsController.infoText(3, 0, nil, cfg), "Darts 3/3  |  Total 0")
		expect.equal(DartsController.infoText(1, 85, "T20", cfg), "Darts 1/3  |  Total 85  |  Last: T20")
	end)

	t.test("the aiming view uses the panel colors: yellow crosshair, score plate, hidden hit popup", function()
		local Palette = require(ReplicatedStorage.Shared.Palette)
		local ui = DartsController.makeGui()
		local ring = ui.Crosshair:FindFirstChild("Ring")
		expect.truthy(ring ~= nil)
		expect.equal(ring:FindFirstChildOfClass("UIStroke").Color, Palette.HazardYellow)
		expect.equal(ui.Info.BackgroundColor3, Palette.Graphite)
		expect.equal(ui.Info.TextColor3, Palette.HazardYellow)
		expect.truthy(ui.Hit:IsA("TextLabel"))
		expect.falsy(ui.Hit.Visible)
		expect.equal(ui.Quit.Text, "QUIT (Q)")
		ui.Gui:Destroy()
	end)
end
