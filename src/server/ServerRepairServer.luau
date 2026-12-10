--!strict
-- Server rack repair on the server. When the servers wear out (WearServer, system "Servers") one
-- random server rack in the server room breaks: the reactor dashboard shows NO SIGNAL
-- (FacilityState ServerFault -> ServerMalfunction), the rack's light strip blinks red, a
-- "Repair server" prompt appears on it and the task "Repair the broken server" is added. E opens a
-- memory minigame (ServerRepair): the left screen shows a sequence, the player repeats it on the
-- right. The client shows; the server knows the sequence and judges every press. A separate fault
-- from the wiring (WiresServer).
-- Map parts it uses (built in Studio), under Rooms.LifeSupport.Props:
--   Server<n> (the racks) and ServerLights<n> (each rack's light strip, optional)
-- Remote ServerRepairEvent:
--   server -> client: ("Open", sequence), ("Wrong"), ("Done"), ("Close")
--   client -> server: ("Press", button), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DayTasks = require(ReplicatedStorage.Shared.DayTasks)
local FacilityState = require(script.Parent.FacilityState)
local Reach = require(ReplicatedStorage.Shared.Reach)
local ServerRepair = require(ReplicatedStorage.Shared.ServerRepair)
local WearServer = require(script.Parent.WearServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local BROKEN_COLOR = Color3.fromRGB(230, 30, 30)
local BLINK_SECONDS = 0.5

export type DayApi = {
	completeTask: (string, Player?) -> (),
	addTask: (DayTasks.Definition) -> boolean,
	getDay: () -> number,
	dayStarted: RBXScriptSignal,
}
export type Server = { Part: BasePart, Light: BasePart? }
export type LightLook = { Color: Color3, Material: Enum.Material }

local ServerRepairServer = {}

-- The racks Server1, Server2, ... in number order, each with its light strip ServerLights<n>.
function ServerRepairServer.findServers(props: Instance?): { Server }
	local servers: { Server } = {}
	if props == nil then
		return servers
	end
	local numbered: { { Number: number, Server: Server } } = {}
	for _, child in props:GetChildren() do
		local number = tonumber(string.match(child.Name, "^Server(%d+)$"))
		if number and child:IsA("BasePart") then
			local light = props:FindFirstChild("ServerLights" .. number)
			table.insert(numbered, {
				Number = number,
				Server = { Part = child, Light = if light and light:IsA("BasePart") then light else nil },
			})
		end
	end
	table.sort(numbered, function(a, b)
		return a.Number < b.Number
	end)
	for i, entry in numbered do
		servers[i] = entry.Server
	end
	return servers
end

-- The rack's repair prompt: off until this rack breaks. Calling it again returns the same prompt.
function ServerRepairServer.makePrompt(server: BasePart, cfg: any): ProximityPrompt
	local existing = server:FindFirstChild("RepairPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RepairPrompt"
	prompt.ObjectText = "Computer"
	prompt.ActionText = "Repair computer"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = server
	return prompt
end

-- Paints a light strip: "Broken" is red (on = glowing, off = the dark half of a blink),
-- "Ok" is how it was built.
function ServerRepairServer.setLight(light: BasePart, built: LightLook, state: "Broken" | "Ok", on: boolean)
	if state == "Ok" then
		light.Color = built.Color
		light.Material = built.Material
	else
		light.Color = BROKEN_COLOR
		light.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
end

function ServerRepairServer.start(day: DayApi, wear: WearServer.Api)
	local cfg = Config.ServerRepair
	local facility = ReplicatedStorage.FacilityState
	local remote = ReplicatedStorage.Remotes.ServerRepairEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("LifeSupport")
	local servers = ServerRepairServer.findServers(room and room:FindFirstChild("Props"))
	if #servers == 0 then
		-- a breakdown nobody can fix would block the dashboard for good
		warn("[ServerRepair] no Server racks in the server room, server breakdowns are off")
		return
	end

	local prompts: { ProximityPrompt } = {}
	local looks: { [BasePart]: LightLook } = {}
	for i, server in servers do
		prompts[i] = ServerRepairServer.makePrompt(server.Part, cfg)
		local light = server.Light
		if light then
			looks[light] = { Color = light.Color, Material = light.Material }
		end
	end

	local broken: number? = nil -- which rack is broken
	local token = 0 -- changes with every breakdown and repair, stops old blink loops
	local sessions: { [Player]: ServerRepair.Session } = {}

	local function near(player: Player): boolean
		local index = broken
		if index == nil then
			return false
		end
		local distance = Reach.getDistance(player.Character, servers[index].Part.Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	local function closeAll()
		for player in sessions do
			remote:FireClient(player, "Close")
		end
		table.clear(sessions)
	end

	local function repair(byPlayer: Player?)
		local index = broken
		if index == nil then
			return
		end
		broken = nil
		token += 1
		wear.repaired("Servers")
		FacilityState.setFault(facility, "ServerFault", false)
		facility:SetAttribute("BrokenServer", nil)
		prompts[index].Enabled = false
		local light = servers[index].Light
		if light then
			ServerRepairServer.setLight(light, looks[light], "Ok", true)
		end
		if byPlayer then
			sessions[byPlayer] = nil
			remote:FireClient(byPlayer, "Done") -- the winner's window shows the win, then closes
		end
		closeAll()
		if byPlayer then
			-- the screen shows only the newest notice: the task's own notice first, ours last
			day.completeTask(cfg.Task.Id, byPlayer)
			notice:FireAllClients("Computer " .. index .. " repaired by " .. byPlayer.DisplayName)
		end
	end

	local function breakServer()
		if broken then
			return
		end
		local index = ServerRepair.pickServer(#servers, rng)
		broken = index
		token += 1
		wear.markBroken("Servers")
		facility:SetAttribute("BrokenServer", index)
		FacilityState.setFault(facility, "ServerFault", true)
		prompts[index].Enabled = true
		day.addTask(cfg.Task) -- its "New task" notice first, so the alarm below stays on screen
		notice:FireAllClients(ServerRepairServer.downText(index))
		-- the rack's light strip blinks red so it is easy to find
		local light = servers[index].Light
		if light then
			local myToken = token
			local look = looks[light]
			task.spawn(function()
				local on = true
				while token == myToken do
					ServerRepairServer.setLight(light, look, "Broken", on)
					task.wait(BLINK_SECONDS)
					on = not on
				end
			end)
		end
	end

	for i, prompt in prompts do
		prompt.Triggered:Connect(function(player: Player)
			if broken ~= i or not near(player) then
				return
			end
			local length = ServerRepair.sequenceLength(day.getDay(), cfg)
			local sequence = ServerRepair.newSequence(length, cfg.Buttons, rng)
			sessions[player] = ServerRepair.newSession(sequence, cfg.Buttons) -- E again: a new sequence
			remote:FireClient(player, "Open", sequence)
		end)
	end

	RemoteGuard.connect(remote, function(player: Player, kind: any, button: any)
		if kind == "Close" then
			sessions[player] = nil
			return
		end
		local session = sessions[player]
		if kind ~= "Press" or session == nil or broken == nil then
			return
		end
		if not near(player) then -- walked away: the window closes
			sessions[player] = nil
			remote:FireClient(player, "Close")
			return
		end
		local result = ServerRepair.press(session, button)
		if result == "Wrong" then
			remote:FireClient(player, "Wrong") -- the client shows the same sequence again
		elseif result == "Done" then
			repair(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)

	FacilityState.setFault(facility, "ServerFault", false)

	-- a new day lists the task again while a rack is still broken;
	-- a new round (day 1) starts with working servers
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			repair(nil)
		elseif broken then
			day.addTask(cfg.Task)
		end
	end)

	-- the servers' wear decides when one breaks
	wear.register("Servers", breakServer)
end

-- The alarm when a rack goes down: which one and where (the racks are in Life Support).
function ServerRepairServer.downText(index: number?): string
	local name = if type(index) == "number" then "COMPUTER " .. index else "COMPUTER"
	return name .. " DOWN! Repair it in Life Support"
end

return ServerRepairServer
