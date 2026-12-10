--!strict
-- CCTV Security Monitor: a player at the monitor looks through the security cameras.
-- The server decides who may view and which camera they see; the client only asks
-- "next / previous / exit" and moves its own camera to the part the server sends.
--
-- Remote CctvEvent:
--   client -> server: ("Step", 1 | -1), ("Exit")
--   server -> client: ("View", cameraCFrame, label, index, count), ("Stop", reason?)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cctv = require(ReplicatedStorage.Shared.Cctv)
local Config = require(ReplicatedStorage.Shared.Config)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local CctvServer = {}

-- Camera parts in the folder, by "Order" attribute, then by name (parts without Order go last).
function CctvServer.getCameras(folder: Instance?): { BasePart }
	local cameras = {}
	if folder == nil then
		return cameras
	end
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(cameras, child)
		end
	end
	table.sort(cameras, function(a, b)
		local oa, ob = a:GetAttribute("Order"), b:GetAttribute("Order")
		oa = if type(oa) == "number" then oa else math.huge
		ob = if type(ob) == "number" then ob else math.huge
		if oa ~= ob then
			return oa < ob
		end
		return a.Name < b.Name
	end)
	return cameras
end

function CctvServer.cameraLabel(camera: BasePart): string
	local label = camera:GetAttribute("Label")
	return if type(label) == "string" and label ~= "" then label else camera.Name
end

-- Where a player looks from: `ahead` studs past the camera part's front (its -Z face), so the
-- view starts outside the camera model that is built round the part, looking the same way.
function CctvServer.viewCFrame(camera: BasePart, ahead: number): CFrame
	return camera.CFrame * CFrame.new(0, 0, -(camera.Size.Z / 2 + ahead))
end

type Viewer ={ Index: number, LastSwitch: number?, Seen: { [number]: boolean } }

-- onTask: the day task "Inspect all cameras" is done by seeing every camera in one session.
function CctvServer.start(
	state: Instance,
	monitor: BasePart,
	cameraFolder: Instance?,
	remote: RemoteEvent,
	notice: RemoteEvent,
	onTask: ((string, Player) -> ())?
)
	local settings = Config.ControlRoom.Cctv
	local viewers: { [Player]: Viewer } = {}

	local function facility()
		return state:GetAttributes() :: any
	end

	local function show(player: Player, viewer: Viewer)
		local cameras = CctvServer.getCameras(cameraFolder)
		viewer.Index = Cctv.nextIndex(viewer.Index, #cameras, 0) -- clamp if cameras were removed
		local camera = cameras[viewer.Index]
		-- send the CFrame, not the part: with streaming the part may not exist on the client
		local view = CctvServer.viewCFrame(camera, settings.ViewAhead)
		remote:FireClient(player, "View", view, CctvServer.cameraLabel(camera), viewer.Index, #cameras)
		if onTask and Cctv.markSeen(viewer.Seen, viewer.Index, #cameras) then
			onTask("InspectCameras", player)
		end
	end

	local function stop(player: Player, reason: string?)
		if viewers[player] then
			viewers[player] = nil
			remote:FireClient(player, "Stop", reason)
			SoundServer.play(monitor, "CctvExit")
		end
	end

	local function check(player: Player): (boolean, string?)
		local distance = Reach.getDistance(player.Character, monitor.Position)
		return Cctv.canView(facility(), #CctvServer.getCameras(cameraFolder), distance, settings.UseRange)
	end

	-- Monitor screen: tells players whether the cameras work right now.
	local screen = monitor:FindFirstChild("ScreenText", true)
	local function redrawScreen()
		if screen and screen:IsA("TextLabel") then
			screen.Text = if Cctv.isAvailable(facility()) then "CCTV\nONLINE" else "NO SIGNAL"
		end
	end
	state.AttributeChanged:Connect(redrawScreen)
	redrawScreen()

	local prompt = monitor:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "CCTV Computer"
	prompt.ActionText = "View cameras"
	prompt.MaxActivationDistance = settings.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = monitor

	prompt.Triggered:Connect(function(player: Player)
		if viewers[player] then
			return
		end
		local ok, reason = check(player)
		if not ok then
			if reason == "NoSignal" then
				notice:FireClient(player, "CCTV: no signal")
			elseif reason == "NoCameras" then
				notice:FireClient(player, "CCTV: no cameras installed")
			end
			return
		end
		local viewer = { Index = 1, LastSwitch = nil, Seen = {} }
		viewers[player] = viewer
		SoundServer.play(monitor, "CctvEnter")
		show(player, viewer)
	end)

	RemoteGuard.connect(remote, function(player: Player, action: any, step: any)
		local viewer = viewers[player]
		if viewer == nil then
			return
		end
		if action == "Exit" then
			stop(player, nil)
		elseif action == "Step" and Cctv.isValidStep(step) then
			local now = os.clock()
			if not Cctv.isCooldownOver(viewer.LastSwitch, now, settings.SwitchCooldown) then
				return
			end
			local ok, reason = check(player)
			if not ok then
				stop(player, reason)
				return
			end
			viewer.LastSwitch = now
			viewer.Index = Cctv.nextIndex(viewer.Index, #CctvServer.getCameras(cameraFolder), step)
			SoundServer.play(monitor, "CctvSwitch")
			show(player, viewer)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		viewers[player] = nil
	end)

	-- Kick viewers out on blackout / server malfunction, death, or walking away.
	task.spawn(function()
		while true do
			task.wait(Config.ControlRoom.CheckInterval)
			for player in viewers do
				local ok, reason = check(player)
				if not ok then
					stop(player, reason)
				end
			end
		end
	end)
end

return CctvServer
