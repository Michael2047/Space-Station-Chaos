-- Tests for ServerScriptService.Server.ReactorCheckServer helpers: the "Check reactor" prompt on
-- the monitor and the REACTOR NORMS posters (one by the monitor, one in the reactor hall).
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local ReactorCheckServer = require(game:GetService("ServerScriptService").Server.ReactorCheckServer)
	local expect = t.expect
	local cfg = Config.ReactorCheck

	local function part(name: string): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		return p
	end

	t.test("makePrompt adds one Open prompt for the reactor computer, used again on a second call", function()
		local monitor = part("ReactorMonitor")
		local prompt = ReactorCheckServer.makePrompt(monitor, cfg)
		expect.equal(prompt.Parent, monitor)
		expect.equal(prompt.ActionText, "Open")
		expect.equal(prompt.ObjectText, "Reactor Computer")
		expect.equal(prompt.HoldDuration, 0)
		expect.equal(prompt.MaxActivationDistance, cfg.UseRange)
		expect.equal(ReactorCheckServer.makePrompt(monitor, cfg), prompt)
		expect.equal(#monitor:GetChildren(), 1)
		monitor:Destroy()
	end)

	-- checkState: what the CHECK tab of the reactor computer shows
	t.test("checkState: the checklist only during a shift and before it is checked", function()
		expect.equal(ReactorCheckServer.checkState(true, false), "Check")
		expect.equal(ReactorCheckServer.checkState(true, true), "Checked")
		expect.equal(ReactorCheckServer.checkState(false, false), "NoShift")
		expect.equal(ReactorCheckServer.checkState(false, true), "Checked")
	end)

	t.test("makePrompt reuses a prompt built on the map", function()
		local monitor = part("ReactorMonitor")
		local old = Instance.new("ProximityPrompt")
		old.HoldDuration = 1
		old.Parent = monitor
		expect.equal(ReactorCheckServer.makePrompt(monitor, cfg), old)
		expect.equal(old.HoldDuration, 0)
		monitor:Destroy()
	end)

	t.test("makePoster draws the norms of every checklist stat on the poster's front, once", function()
		local poster = part("ReactorNormsPoster")
		local gui = ReactorCheckServer.makePoster(poster, cfg)
		expect.equal(gui.ClassName, "SurfaceGui")
		expect.equal(gui.Parent, poster)
		expect.equal(gui.Face, Enum.NormalId.Front)
		for i = 1, #cfg.Stats do
			expect.truthy(gui:FindFirstChild("Row" .. i, true) ~= nil)
		end
		expect.equal(gui:FindFirstChild("Row" .. (#cfg.Stats + 1), true), nil)
		ReactorCheckServer.makePoster(poster, cfg)
		expect.equal(#poster:GetChildren(), 1)
		poster:Destroy()
	end)

	t.test("showPoster shows only the poster of the spot", function()
		local monitorPoster, hallPoster = part("A"), part("B")
		monitorPoster.Transparency, hallPoster.Transparency = 0, 0.2
		local posters = ReactorCheckServer.posters({ Monitor = monitorPoster, Hall = hallPoster })
		for _, p in { monitorPoster, hallPoster } do
			ReactorCheckServer.makePoster(p, cfg)
		end
		ReactorCheckServer.showPoster(posters, "Hall")
		expect.equal(monitorPoster.Transparency, 1)
		expect.falsy((monitorPoster:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui).Enabled)
		expect.near(hallPoster.Transparency, 0.2) -- back to how it was built
		expect.truthy((hallPoster:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui).Enabled)
		ReactorCheckServer.showPoster(posters, "Monitor")
		expect.equal(monitorPoster.Transparency, 0)
		expect.equal(hallPoster.Transparency, 1)
		monitorPoster:Destroy()
		hallPoster:Destroy()
	end)

	t.test("showPoster with a missing poster shows the other one anyway", function()
		local hallPoster = part("B")
		local posters = ReactorCheckServer.posters({ Monitor = nil, Hall = hallPoster })
		ReactorCheckServer.makePoster(hallPoster, cfg)
		ReactorCheckServer.showPoster(posters, "Monitor") -- no monitor poster: better the hall one than none
		expect.equal(hallPoster.Transparency, 0)
		hallPoster:Destroy()
	end)

	t.test("playerCount does not count a player who is leaving", function()
		expect.equal(ReactorCheckServer.playerCount(3, nil), 3)
		expect.equal(ReactorCheckServer.playerCount(3, true), 2)
		expect.equal(ReactorCheckServer.playerCount(0, true), 0)
	end)
end
