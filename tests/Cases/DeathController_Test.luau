-- Tests for StarterPlayerScripts.Client.DeathController: the dead player's screen and spectating.
return function(t)
	local DeathController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.DeathController)
	local expect = t.expect

	t.test("makeGui builds a hidden screen with a revive button and spectate arrows", function()
		local ui = DeathController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.truthy(ui.Revive:IsA("TextButton"))
		expect.truthy(ui.Prev:IsA("TextButton"))
		expect.truthy(ui.Next:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- first person locks the mouse; the dead screen must free it to press the buttons
	t.test("the dead screen frees the mouse (Modal button)", function()
		local ui = DeathController.makeGui()
		expect.truthy(ui.Revive.Modal)
		ui.Gui:Destroy()
	end)

	-- spectating: arrows go through the living teammates and wrap around
	t.test("nextIndex wraps around", function()
		expect.equal(DeathController.nextIndex(1, 1, 3), 2)
		expect.equal(DeathController.nextIndex(3, 1, 3), 1)
		expect.equal(DeathController.nextIndex(1, -1, 3), 3)
		expect.equal(DeathController.nextIndex(5, 1, 3), 1) -- a teammate left: back in range
		expect.equal(DeathController.nextIndex(1, 1, 0), 0) -- nobody to watch
	end)

	t.test("draw shows the revive button text and who is watched", function()
		local ui = DeathController.makeGui()
		DeathController.draw(ui, { Credits = 0, Robux = 25, Watching = "Alex", Countdown = nil, CanBuy = true })
		expect.equal(ui.Revive.Text, "REVIVE  R$ 25")
		expect.equal(ui.Watching.Text, "Watching: Alex")
		expect.equal(ui.Countdown.Text, "")
		DeathController.draw(ui, { Credits = 1, Robux = 25, Watching = nil, Countdown = 4, CanBuy = true })
		expect.equal(ui.Revive.Text, "USE SAVED REVIVE (1)")
		expect.equal(ui.Watching.Text, "Nobody to watch")
		expect.equal(ui.Countdown.Text, "Everyone is dead! Round ends in 4 s")
		ui.Gui:Destroy()
	end)

	-- the Robux product is not set up yet (id 0): no button to buy, a saved revive still works
	t.test("draw hides the revive button when it cannot be bought and there is no credit", function()
		local ui = DeathController.makeGui()
		DeathController.draw(ui, { Credits = 0, Robux = 25, CanBuy = false })
		expect.falsy(ui.Revive.Visible)
		DeathController.draw(ui, { Credits = 1, Robux = 25, CanBuy = false })
		expect.truthy(ui.Revive.Visible)
		ui.Gui:Destroy()
	end)

	-- the spectator camera: third person around the watched teammate, wheel zoom within limits

	local CFG = { SpectateMinZoom = 4, SpectateMaxZoom = 30, SpectateStartZoom = 12 }
	local function firstPersonPlayer()
		return { CameraMinZoomDistance = 0.5, CameraMaxZoomDistance = 128 } -- like a Player
	end

	t.test("startSpectateZoom pushes the camera out to the start distance and caps the zoom", function()
		local player = firstPersonPlayer()
		DeathController.startSpectateZoom(player, CFG)
		expect.equal(player.CameraMinZoomDistance, 12) -- forces the camera out of first person
		expect.equal(player.CameraMaxZoomDistance, 30)
	end)

	t.test("startSpectateZoom returns the limits from before, to restore after a revive", function()
		local saved = DeathController.startSpectateZoom(firstPersonPlayer(), CFG)
		expect.equal(saved.Min, 0.5)
		expect.equal(saved.Max, 128)
	end)

	t.test("releaseStartZoom lets the wheel zoom in down to the minimum", function()
		local player = firstPersonPlayer()
		DeathController.startSpectateZoom(player, CFG)
		DeathController.releaseStartZoom(player, CFG)
		expect.equal(player.CameraMinZoomDistance, 4)
		expect.equal(player.CameraMaxZoomDistance, 30)
	end)

	t.test("restoreZoom puts the limits from before back", function()
		local player = firstPersonPlayer()
		local saved = DeathController.startSpectateZoom(player, CFG)
		DeathController.releaseStartZoom(player, CFG)
		DeathController.restoreZoom(player, saved)
		expect.equal(player.CameraMinZoomDistance, 0.5)
		expect.equal(player.CameraMaxZoomDistance, 128)
	end)

	t.test("restoreZoom without saved limits changes nothing", function()
		local player = firstPersonPlayer()
		DeathController.startSpectateZoom(player, CFG)
		DeathController.restoreZoom(player, nil)
		expect.equal(player.CameraMinZoomDistance, 12)
	end)

	t.test("Config.Death spectator zoom: 4 to 30 studs, starting at 12", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		expect.equal(Config.Death.SpectateMinZoom, 4)
		expect.equal(Config.Death.SpectateMaxZoom, 30)
		expect.equal(Config.Death.SpectateStartZoom, 12)
	end)

	t.test("watchTargets: your own body first, then the living teammates", function()
		local body = Instance.new("Humanoid")
		local a, b = Instance.new("Humanoid"), Instance.new("Humanoid")
		local others = { { Label = "Anna", Subject = a }, { Label = "Bob", Subject = b } }
		local list = DeathController.watchTargets(body, others)
		expect.equal(#list, 3)
		expect.equal(list[1].Label, "Your body")
		expect.equal(list[1].Subject, body)
		expect.equal(list[2].Subject, a)
		expect.equal(list[3].Label, "Bob")
		-- alone: still your body to look at
		local alone = DeathController.watchTargets(body, {})
		expect.equal(#alone, 1)
		expect.equal(alone[1].Subject, body)
		-- no body (gone): only the teammates
		expect.equal(#DeathController.watchTargets(nil, others), 2)
		body:Destroy()
		a:Destroy()
		b:Destroy()
	end)
end
