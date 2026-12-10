-- Tests for the server glue of the Control Room: facility state setup, dashboard text, camera list.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local FacilityState = require(ServerScriptService.Server.FacilityState)
	local DashboardServer = require(ServerScriptService.Server.DashboardServer)
	local CctvServer = require(ServerScriptService.Server.CctvServer)
	local IntercomServer = require(ServerScriptService.Server.IntercomServer)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	-- IntercomServer.getEmitters

	t.test("getEmitters returns one emitter per speaker part and adds missing ones", function()
		local folder = Instance.new("Folder")
		local withEmitter = Instance.new("Part")
		local existing = Instance.new("AudioEmitter")
		existing.Parent = withEmitter
		withEmitter.Parent = folder
		local bare = Instance.new("Part")
		bare.Parent = folder
		Instance.new("Folder", folder) -- not a speaker, ignored

		local emitters = IntercomServer.getEmitters(folder)
		expect.equal(#emitters, 2)
		expect.truthy(table.find(emitters, existing) ~= nil)
		expect.truthy(bare:FindFirstChildOfClass("AudioEmitter") ~= nil)
		-- calling again does not stack extra emitters
		IntercomServer.getEmitters(folder)
		expect.equal(#bare:GetChildren(), 1)
		folder:Destroy()
	end)

	t.test("getEmitters of a missing folder is empty", function()
		expect.equal(#IntercomServer.getEmitters(nil), 0)
	end)

	-- IntercomServer.connectVoice: the voice passes the old intercom effects before the speakers

	-- Follows the wires from `from`: the class names on the way and how many emitters are at the end.
	local function trace(links, from)
		local path, current = {}, from
		while true do
			local targets = {}
			for _, link in links do
				if link:IsA("Wire") and link.SourceInstance == current then
					table.insert(targets, link.TargetInstance)
				end
			end
			if #targets == 0 or targets[1]:IsA("AudioEmitter") then
				return path, targets
			end
			expect.equal(#targets, 1) -- one chain, no clean copy of the voice next to it
			current = targets[1]
			table.insert(path, current)
		end
	end

	t.test("connectVoice sends the voice through the effects to every speaker", function()
		local voice = Config.ControlRoom.Intercom.Voice
		local parent = Instance.new("Part")
		local input = Instance.new("AudioDeviceInput")
		local emitters = { Instance.new("AudioEmitter"), Instance.new("AudioEmitter") }
		local path, ends = trace(IntercomServer.connectVoice(input, emitters, parent, voice), input)

		local classes = {}
		for i, effect in path do
			classes[i] = effect.ClassName
			expect.equal(effect.Parent, parent)
		end
		expect.deepEqual(classes, { "AudioFilter", "AudioDistortion", "AudioFilter", "AudioTremolo", "AudioFader" })
		expect.equal(path[1].FilterType, Enum.AudioFilterType.Highpass24dB)
		expect.near(path[1].Frequency, voice.LowCut, 0.01)
		expect.near(path[2].Level, voice.Distortion, 1e-4)
		expect.equal(path[3].FilterType, Enum.AudioFilterType.Lowpass24dB)
		expect.near(path[3].Frequency, voice.HighCut, 0.01)
		expect.near(path[4].Depth, voice.WobbleDepth, 1e-4)
		expect.near(path[4].Frequency, voice.WobbleRate, 1e-4)
		expect.near(path[5].Volume, voice.Volume, 1e-4)
		expect.equal(#ends, 2)
		expect.truthy(table.find(ends, emitters[1]) and table.find(ends, emitters[2]))
		parent:Destroy()
	end)

	t.test("destroying what connectVoice returns leaves nothing behind", function()
		local parent = Instance.new("Part")
		local emitter = Instance.new("AudioEmitter")
		local links = IntercomServer.connectVoice(
			Instance.new("AudioDeviceInput"),
			{ emitter },
			parent,
			Config.ControlRoom.Intercom.Voice
		)
		expect.truthy(#parent:GetChildren() > 0)
		for _, link in links do
			link:Destroy()
		end
		expect.equal(#parent:GetChildren(), 0)
		expect.equal(#emitter:GetChildren(), 0)
		parent:Destroy()
	end)

	t.test("connectVoice without speakers does not break", function()
		local parent = Instance.new("Part")
		local input = Instance.new("AudioDeviceInput")
		local _, ends = trace(IntercomServer.connectVoice(input, {}, parent, Config.ControlRoom.Intercom.Voice), input)
		expect.equal(#ends, 0)
		parent:Destroy()
	end)

	local REACTOR = {
		Temperature = { Start = 280, Warning = 600, Danger = 800, BadWhen = "High" },
		Power = { Start = 0 },
	}

	-- FacilityState.init

	t.test("init writes reactor start values and clears failure flags", function()
		local folder = Instance.new("Folder")
		folder:SetAttribute("Blackout", true)
		FacilityState.init(folder, REACTOR)
		expect.equal(folder:GetAttribute("Temperature"), 280)
		expect.equal(folder:GetAttribute("Power"), 0)
		expect.equal(folder:GetAttribute("Blackout"), false)
		expect.equal(folder:GetAttribute("ServerMalfunction"), false)
		folder:Destroy()
	end)

	-- DashboardServer.render

	local rows = {
		{ Stat = "Temperature", Label = "TEMP", Text = "650 °C", Level = "Warning" },
		{ Stat = "Fuel", Label = "FUEL", Text = "--", Level = "Unknown" },
	}

	t.test("render lists every row with its label and value", function()
		local text = DashboardServer.render(rows)
		expect.truthy(string.find(text, "TEMP", 1, true))
		expect.truthy(string.find(text, "650 °C", 1, true))
		expect.truthy(string.find(text, "FUEL", 1, true))
		expect.truthy(string.find(text, "--", 1, true))
	end)

	-- The header shows the worst level, so a glance tells if something is wrong.
	t.test("render header shows the worst level", function()
		expect.truthy(string.find(DashboardServer.render(rows), "UNKNOWN", 1, true))
		local ok = { { Stat = "Power", Label = "POWER", Text = "0 MW", Level = "Normal" } }
		expect.truthy(string.find(DashboardServer.render(ok), "NORMAL", 1, true))
	end)

	t.test("render colors a row by its level", function()
		local text = DashboardServer.render(rows)
		expect.truthy(string.find(text, DashboardServer.COLORS.Warning, 1, true))
	end)

	-- Broken server wiring: the dashboard loses the reactor data and the check is blocked.

	t.test("renderNoSignal tells the players to fix the wiring in Life Support", function()
		local text = DashboardServer.renderNoSignal()
		expect.truthy(string.find(text, "NO SIGNAL", 1, true))
		expect.truthy(string.find(text, "wiring", 1, true))
		expect.truthy(string.find(text, "Life Support", 1, true))
	end)

	t.test("canCheck is false only while the servers are broken", function()
		expect.truthy(DashboardServer.canCheck({ ServerMalfunction = false }))
		expect.truthy(DashboardServer.canCheck({})) -- flag not set yet = working
		expect.falsy(DashboardServer.canCheck({ ServerMalfunction = true }))
	end)

	t.test("text shows the numbers when the servers work and NO SIGNAL when they don't", function()
		local reactor = { Temperature = 300, Fuel = 80, Power = 120, Pressure = 150 }
		local working = DashboardServer.text(reactor)
		expect.truthy(string.find(working, "TEMP", 1, true))
		reactor.ServerMalfunction = true
		local broken = DashboardServer.text(reactor)
		expect.truthy(string.find(broken, "NO SIGNAL", 1, true))
		expect.falsy(string.find(broken, "300", 1, true)) -- the real numbers are hidden
	end)

	-- DashboardServer.screenText: the small screen on the reactor computer (numbers only by E)
	t.test("screenText shows only the worst level, no numbers", function()
		local text = DashboardServer.screenText({ Temperature = 300, Fuel = 80, Power = 120, Pressure = 150 })
		expect.truthy(string.find(text, "ENGINE", 1, true))
		expect.falsy(string.find(text, "300", 1, true))
		expect.falsy(string.find(text, "TEMP", 1, true))
	end)

	t.test("screenText goes DANGER in red when the core is far too hot", function()
		local text = DashboardServer.screenText({ Temperature = 100000, Fuel = 80, Power = 120, Pressure = 150 })
		expect.truthy(string.find(text, "DANGER", 1, true))
		expect.truthy(string.find(text, DashboardServer.COLORS.Danger, 1, true))
	end)

	t.test("screenText is NO SIGNAL while the servers are broken", function()
		local text = DashboardServer.screenText({ Temperature = 100000, ServerMalfunction = true })
		expect.truthy(string.find(text, "NO SIGNAL", 1, true))
		expect.falsy(string.find(text, "DANGER", 1, true))
	end)

	t.test("screenText of an empty state does not break", function()
		expect.truthy(string.find(DashboardServer.screenText({}), "ENGINE", 1, true))
	end)

	-- CctvServer.getCameras

	local function makeCamera(parent, name, order)
		local part = Instance.new("Part")
		part.Name = name
		if order then
			part:SetAttribute("Order", order)
		end
		part.Parent = parent
		return part
	end

	t.test("getCameras sorts by Order, then by name", function()
		local folder = Instance.new("Folder")
		makeCamera(folder, "Storage", 2)
		makeCamera(folder, "Reactor", 1)
		makeCamera(folder, "Zeta")
		makeCamera(folder, "Alpha")
		Instance.new("Folder", folder) -- not a camera, ignored
		local names = {}
		for i, cam in CctvServer.getCameras(folder) do
			names[i] = cam.Name
		end
		expect.deepEqual(names, { "Reactor", "Storage", "Alpha", "Zeta" })
		folder:Destroy()
	end)

	t.test("getCameras of a missing folder is empty", function()
		expect.equal(#CctvServer.getCameras(nil), 0)
	end)

	-- CctvServer.cameraLabel

	t.test("cameraLabel uses the Label attribute, else the part name", function()
		local folder = Instance.new("Folder")
		local a = makeCamera(folder, "Cam_Reactor")
		a:SetAttribute("Label", "REACTOR CORE")
		local b = makeCamera(folder, "Cam_Storage")
		expect.equal(CctvServer.cameraLabel(a), "REACTOR CORE")
		expect.equal(CctvServer.cameraLabel(b), "Cam_Storage")
		folder:Destroy()
	end)

	-- CctvServer.viewCFrame: the view starts in front of the camera's lens, not inside its model

	t.test("viewCFrame is ViewAhead past the front of the camera, looking the same way", function()
		local cam = Instance.new("Part")
		cam.Size = Vector3.new(0.7, 0.6, 1.3)
		cam.CFrame = CFrame.lookAt(Vector3.new(10, 20, 30), Vector3.new(0, 15, 40))
		local view = CctvServer.viewCFrame(cam, 0.25)
		local ahead = cam.CFrame:PointToObjectSpace(view.Position)
		expect.near(ahead.X, 0, 1e-4)
		expect.near(ahead.Y, 0, 1e-4)
		expect.near(ahead.Z, -(1.3 / 2 + 0.25), 1e-4) -- the front is the part's -Z
		expect.near(view.LookVector:Dot(cam.CFrame.LookVector), 1, 1e-4)
		cam:Destroy()
	end)

	t.test("viewCFrame with no extra distance sits on the camera's front face", function()
		local cam = Instance.new("Part")
		cam.Size = Vector3.new(1, 1, 2)
		local view = CctvServer.viewCFrame(cam, 0)
		expect.near(cam.CFrame:PointToObjectSpace(view.Position).Z, -1, 1e-4)
		cam:Destroy()
	end)

	t.test("Config: the view starts a little in front of the camera", function()
		local ahead = Config.ControlRoom.Cctv.ViewAhead
		expect.truthy(type(ahead) == "number" and ahead > 0 and ahead < 2)
	end)

	-- the real map: no camera looks out from inside a camera or mount model

	t.test("every real camera view starts outside the camera and mount models", function()
		local cameras = CctvServer.getCameras(workspace.Ship.CctvCameras)
		expect.truthy(#cameras > 0)
		local models = {}
		for _, m in workspace.Ship.Decor.PropModels:GetChildren() do
			if m:IsA("Model") and (m.Name == "CctvCamera" or m.Name == "CctvMount") then
				table.insert(models, m)
			end
		end
		for _, cam in cameras do
			local eye = CctvServer.viewCFrame(cam, Config.ControlRoom.Cctv.ViewAhead).Position
			for _, m in models do
				local box, size = m:GetBoundingBox()
				local p = box:PointToObjectSpace(eye)
				local inside = math.abs(p.X) < size.X / 2 and math.abs(p.Y) < size.Y / 2 and math.abs(p.Z) < size.Z / 2
				if inside then
					error(cam.Name .. " looks out from inside " .. m.Name)
				end
			end
		end
	end)
end
