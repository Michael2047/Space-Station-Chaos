--!strict
-- Power & blackouts on the server. When the power grid is worn out (WearServer decides) a blackout
-- trips one breaker at the outdoor substation:
-- the building lamps switch to dim red emergency light, the cooling pumps lose power
-- (ReactorServer reads FacilityState.Blackout), CCTV and intercom switch off (they already
-- watch Blackout). E on the tripped breaker opens the breaker mini game (Shared.BreakerGame):
-- balance three linked phases, then the MAIN lever. Too early: a shock (damage) and a new puzzle.
-- The server keeps each player's puzzle and judges the lever.
-- Map parts it uses (built in Studio):
--   Workspace.Ship.Rooms.PowerRoom.Props.BreakerT1, BreakerT1_Switch (and T2)
--   Workspace.Ship.Lights   building lamps (Neon parts with a PointLight)
-- FacilityState attributes: Blackout (bool), BlackoutSince (server time), TrippedBreaker (number)
-- Remote BreakerEvent:
--   server -> client: ("Open", offsets, start), ("Shock", offsets, start), ("Done"), ("Close")
--   client -> server: ("Pull", sliders), ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BreakerGame = require(ReplicatedStorage.Shared.BreakerGame)
local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Power = require(ReplicatedStorage.Shared.Power)
local Reach = require(ReplicatedStorage.Shared.Reach)
local WearServer = require(script.Parent.WearServer)
local RemoteGuard = require(script.Parent.RemoteGuard)

local SWITCH_ON = Color3.fromRGB(40, 200, 60)
local SWITCH_TRIPPED = Color3.fromRGB(230, 30, 30)
local EMERGENCY = Color3.fromRGB(255, 40, 30)

export type Breaker = { Index: number, Cabinet: BasePart, Switch: BasePart }
export type DayApi = { dayStarted: RBXScriptSignal }

local PowerServer = {}

PowerServer.TRIP_DROP = 1.5 -- studs the handle drops when the breaker trips

function PowerServer.getBreakers(props: Instance?): { Breaker }
	local breakers = {}
	if props == nil then
		return breakers
	end
	for _, child in props:GetChildren() do
		local n = child:IsA("BasePart") and tonumber(child.Name:match("^BreakerT(%d+)$"))
		if n then
			local switch = props:FindFirstChild(child.Name .. "_Switch")
			if switch and switch:IsA("BasePart") then
				table.insert(breakers, { Index = n, Cabinet = child :: BasePart, Switch = switch })
			end
		end
	end
	table.sort(breakers, function(a, b)
		return a.Index < b.Index
	end)
	return breakers
end

function PowerServer.switchCFrame(base: CFrame, tripped: boolean): CFrame
	return if tripped then base - Vector3.new(0, PowerServer.TRIP_DROP, 0) else base
end

-- The breaker's E prompt: opens the mini game at once. Calling it again returns the same prompt
-- (one built in Studio is reused).
function PowerServer.makePrompt(cabinet: BasePart, index: number, cfg: any): ProximityPrompt
	local prompt = cabinet:FindFirstChildOfClass("ProximityPrompt") or Instance.new("ProximityPrompt")
	prompt.ObjectText = "Breaker T" .. index
	prompt.ActionText = "Reset breaker"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = cabinet
	return prompt
end

-- HP an early lever takes (the training shift is a safe mode: no damage).
function PowerServer.shockDamage(tutorial: boolean, cfg: any): number
	return if tutorial then 0 else cfg.ShockDamage
end

function PowerServer.getLights(folders: { Instance? }): { PointLight }
	local lights = {}
	for _, folder in folders do
		if folder then
			for _, d in folder:GetDescendants() do
				if d:IsA("PointLight") then
					table.insert(lights, d)
				end
			end
		end
	end
	return lights
end

function PowerServer.start(day: DayApi, wear: WearServer.Api): { causeBlackout: () -> () }?
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local cfg = Config.Power
	local rng = Random.new()

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local substation = rooms and rooms:FindFirstChild("PowerRoom")
	local breakers = PowerServer.getBreakers(substation and substation:FindFirstChild("Props"))
	if #breakers == 0 then
		warn("[Power] no breakers at the substation, blackouts are off")
		return
	end

	-- building lamps (substation lamp posts stay on: they help to find the breaker)
	local lights = PowerServer.getLights({ base and base:FindFirstChild("Lights") })
	local saved: { [PointLight]: { Color: Color3, Brightness: number } } = {}
	local savedLamp: { [BasePart]: Color3 } = {}
	for _, light in lights do
		saved[light] = { Color = light.Color, Brightness = light.Brightness }
		local lamp = light.Parent
		if lamp and lamp:IsA("BasePart") then
			savedLamp[lamp] = lamp.Color
		end
	end
	local function setEmergency(on: boolean)
		for light, original in saved do
			light.Color = if on then EMERGENCY else original.Color
			light.Brightness = if on then cfg.EmergencyBrightness else original.Brightness
		end
		for lamp, color in savedLamp do
			lamp.Color = if on then Color3.fromRGB(90, 10, 10) else color
		end
	end

	local siren = Instance.new("Sound")
	siren.Name = "BlackoutSiren"
	siren.SoundId = cfg.SirenSoundId
	siren.Volume = 0.6
	siren.Parent = base

	local blackout = false
	local tripped: number? = nil
	local token = 0 -- changes with every blackout, stops old blink loops

	local switchBase: { [Breaker]: CFrame } = {}
	local prompts: { [Breaker]: ProximityPrompt } = {}
	local function drawBreaker(b: Breaker)
		local isTripped = tripped == b.Index
		b.Switch.CFrame = PowerServer.switchCFrame(switchBase[b], isTripped)
		b.Switch.Color = if isTripped then SWITCH_TRIPPED else SWITCH_ON
		b.Switch.Material = if isTripped then Enum.Material.Neon else Enum.Material.Metal
		prompts[b].Enabled = isTripped
	end

	local remote = ReplicatedStorage.Remotes.BreakerEvent :: RemoteEvent
	local breakerCfg = Config.Breaker
	local sessions: { [Player]: BreakerGame.Session } = {}

	local function finish(byPlayer: Player?)
		for player in sessions do
			remote:FireClient(player, if player == byPlayer then "Done" else "Close")
		end
		table.clear(sessions)
		blackout = false
		tripped = nil
		token += 1
		wear.repaired("Power")
		facility:SetAttribute("Blackout", false)
		facility:SetAttribute("BlackoutSince", nil)
		facility:SetAttribute("TrippedBreaker", nil)
		setEmergency(false)
		siren:Stop()
		for _, b in breakers do
			drawBreaker(b)
		end
		if byPlayer then
			notice:FireAllClients("Power restored by " .. byPlayer.DisplayName)
		end
	end

	local function startBlackout(index: number)
		if blackout then
			return
		end
		blackout = true
		wear.markBroken("Power")
		tripped = index
		token += 1
		facility:SetAttribute("Blackout", true)
		facility:SetAttribute("BlackoutSince", workspace:GetServerTimeNow())
		facility:SetAttribute("TrippedBreaker", index)
		setEmergency(true)
		siren:Play()
		for _, b in breakers do
			drawBreaker(b)
		end
		notice:FireAllClients("BLACKOUT! Reset the breaker at the substation")
		-- the tripped handle blinks so it is easy to find
		local myToken = token
		task.spawn(function()
			local on = true
			while token == myToken do
				task.wait(0.5)
				on = not on
				for _, b in breakers do
					if b.Index == tripped then
						b.Switch.Material = if on then Enum.Material.Neon else Enum.Material.Metal
					end
				end
			end
		end)
	end

	-- the tripped breaker, if the player stands at it
	local function nearTripped(player: Player): Breaker?
		for _, b in breakers do
			if blackout and tripped == b.Index then
				local distance = Reach.getDistance(player.Character, b.Cabinet.Position)
				return if distance ~= nil and distance <= breakerCfg.UseRange then b else nil
			end
		end
		return nil
	end

	-- a fresh puzzle for the player (on E, and after every shock: the needles fly apart)
	local function deal(player: Player, kind: string)
		local puzzle = BreakerGame.newPuzzle(rng, breakerCfg)
		sessions[player] = BreakerGame.newSession(puzzle, workspace:GetServerTimeNow())
		remote:FireClient(player, kind, puzzle.Offsets, puzzle.Start)
	end

	local sparks = Instance.new("ParticleEmitter") -- one burst at the cabinet on every shock
	sparks.Name = "ShockSparks"
	sparks.Enabled = false
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120))
	sparks.LightEmission = 1
	sparks.Lifetime = NumberRange.new(0.2, 0.5)
	sparks.Speed = NumberRange.new(12, 20)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Size = NumberSequence.new(0.25, 0)

	local function shock(player: Player, b: Breaker)
		local damage = PowerServer.shockDamage(GameMode.tutorial(), breakerCfg)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and damage > 0 then
			humanoid:TakeDamage(damage)
		end
		local burst = sparks:Clone()
		burst.Parent = b.Cabinet
		burst:Emit(30)
		task.delay(1, function()
			burst:Destroy()
		end)
	end

	for _, b in breakers do
		switchBase[b] = b.Switch.CFrame
		local prompt = PowerServer.makePrompt(b.Cabinet, b.Index, breakerCfg)
		prompts[b] = prompt
		prompt.Triggered:Connect(function(player: Player)
			if nearTripped(player) == b then
				deal(player, "Open")
			end
		end)
		drawBreaker(b)
	end

	RemoteGuard.connect(remote, function(player: Player, kind: any, sliders: any)
		if kind == "Close" then
			sessions[player] = nil
			return
		end
		local session = sessions[player]
		if kind ~= "Pull" or session == nil then
			return
		end
		local b = nearTripped(player)
		if b == nil then -- walked away (or the power is already back): the window closes
			sessions[player] = nil
			remote:FireClient(player, "Close")
			return
		end
		local result = BreakerGame.pull(session, sliders, workspace:GetServerTimeNow(), breakerCfg)
		if result == "Done" then
			finish(player)
		elseif result == "Shock" then
			shock(player, b)
			deal(player, "Shock")
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		sessions[player] = nil
	end)
	facility:SetAttribute("Blackout", false)

	-- a new round (day 1) ends any blackout
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 and blackout then
			finish(nil)
		end
	end)

	-- the grid's wear decides when (a random breaker trips)
	wear.register("Power", function()
		startBlackout(breakers[Power.pickBreaker(rng:NextNumber(), #breakers)].Index)
	end)

	return {
		-- other systems (e.g. overheating later) can cause a blackout; random breaker
		causeBlackout = function()
			if not blackout then
				startBlackout(breakers[Power.pickBreaker(rng:NextNumber(), #breakers)].Index)
			end
		end,
	}
end

return PowerServer
