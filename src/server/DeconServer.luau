--!strict
-- The decontamination room on the server: shower buttons, water, curtains and the bench.
-- A button (E / tap) pours water for Config.Decontamination.ShowerSeconds; only running water
-- washes radiation off (RadiationServer asks isWashed). Each player may start the water
-- Config.Decontamination.ShowersPerDay times a day (the ShowerGuideSign on the wall shows the
-- rule). Curtains open and close for everyone and never block walking (sight only). The bench
-- has seats you sit on with a prompt.
-- Rules: Shared.Decontamination. Every press is checked here: the client only triggers prompts.
--
-- Map parts it uses (built in Studio), under Rooms.Decontamination.Props:
--   Showers.<Stall> (Model)   ShowerHead (required), Button, Curtain (built closed), Drain
--   Bench                      seats are added on top of it, facing the bench's front (-Z)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Decontamination = require(ReplicatedStorage.Shared.Decontamination)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Reach = require(ReplicatedStorage.Shared.Reach)
local SoundServer = require(script.Parent.SoundServer)

local UPDATE_SECONDS = 0.1
local WATER_COLOR = Color3.fromRGB(175, 215, 255)
local BUTTON_RUNNING_COLOR = Color3.fromRGB(60, 220, 90)

export type Stall = {
	Model: Model,
	Head: BasePart,
	Button: BasePart?,
	Curtain: BasePart?,
	Drain: BasePart?,
}
export type Api = {
	-- is a player at this position below a shower with water running?
	isWashed: (position: Vector3) -> boolean,
}

local DeconServer = {}

local function childPart(parent: Instance, name: string): BasePart?
	local child = parent:FindFirstChild(name)
	return if child and child:IsA("BasePart") then child else nil
end

-- Every stall model in Props.Showers that has a ShowerHead part.
function DeconServer.findShowers(props: Instance?): { Stall }
	local stalls = {}
	local folder = props and props:FindFirstChild("Showers")
	if folder == nil then
		return stalls
	end
	for _, model in folder:GetChildren() do
		local head = if model:IsA("Model") then childPart(model, "ShowerHead") else nil
		if model:IsA("Model") and head then
			table.insert(stalls, {
				Model = model,
				Head = head,
				Button = childPart(model, "Button"),
				Curtain = childPart(model, "Curtain"),
				Drain = childPart(model, "Drain"),
			})
		end
	end
	return stalls
end

local function numbers(a: number, b: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b) })
end

local function attachmentOn(part: BasePart, name: string, offset: CFrame): Attachment
	local existing = part:FindFirstChild(name)
	if existing and existing:IsA("Attachment") then
		return existing
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.CFrame = offset
	attachment.Parent = part
	return attachment
end

local function emitterOn(attachment: Attachment, name: string, setup: (ParticleEmitter) -> ()): ParticleEmitter
	local existing = attachment:FindFirstChild(name)
	if existing and existing:IsA("ParticleEmitter") then
		return existing
	end
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(WATER_COLOR)
	emitter.LightEmission = 0.2
	setup(emitter)
	emitter.Parent = attachment
	return emitter
end

-- Falling water below the head (and a splash on the drain, if given). Off until a button press.
-- Calling it again returns the same emitters.
function DeconServer.makeWater(head: BasePart, drain: BasePart?): { ParticleEmitter }
	local spout = attachmentOn(head, "WaterSpout", CFrame.new(0, -head.Size.Y / 2 - 0.05, 0))
	local emitters = {
		emitterOn(spout, "Water", function(e)
			e.EmissionDirection = Enum.NormalId.Bottom
			e.Rate = 220
			e.Speed = NumberRange.new(14, 17)
			e.Acceleration = Vector3.new(0, -40, 0)
			e.SpreadAngle = Vector2.new(12, 12)
			e.Lifetime = NumberRange.new(0.32, 0.38) -- about the fall to the floor
			e.Size = numbers(0.25, 0.18)
			e.Squash = numbers(1.5, 1.5) -- streaks
			e.Orientation = Enum.ParticleOrientation.VelocityParallel
			e.Transparency = numbers(0.1, 0.35)
			e.Brightness = 2
		end),
	}
	if drain then
		local floor = attachmentOn(drain, "WaterSplash", CFrame.new(0, drain.Size.Y / 2 + 0.05, 0))
		table.insert(
			emitters,
			emitterOn(floor, "Splash", function(e)
				e.EmissionDirection = Enum.NormalId.Top
				e.Rate = 80
				e.Speed = NumberRange.new(3, 6)
				e.Acceleration = Vector3.new(0, -30, 0)
				e.SpreadAngle = Vector2.new(60, 60)
				e.Lifetime = NumberRange.new(0.2, 0.35)
				e.Size = numbers(0.25, 0.08)
				e.Transparency = numbers(0.2, 0.7)
				e.Brightness = 2
			end)
		)
	end
	return emitters
end

function DeconServer.setWater(emitters: { ParticleEmitter }, on: boolean)
	for _, emitter in emitters do
		emitter.Enabled = on
	end
end

-- Shapes the curtain part open (bunched at one side) or closed; the Open attribute tells clients.
function DeconServer.applyCurtain(curtain: BasePart, closedCFrame: CFrame, closedSize: Vector3, open: boolean, cfg: any)
	local cframe, size = Decontamination.curtainShape(closedCFrame, closedSize, open, cfg)
	curtain.Size = size
	curtain.CFrame = cframe
	curtain:SetAttribute("Open", open)
end

-- Invisible seats along the bench's length on its top, facing the way the bench faces; each with
-- a "Sit" prompt. Calling it again returns the seats already there.
function DeconServer.makeSeats(bench: BasePart, cfg: any): { Seat }
	local seats = {}
	for _, child in bench:GetChildren() do
		if child:IsA("Seat") then
			table.insert(seats, child)
		end
	end
	if #seats > 0 then
		table.sort(seats, function(a, b)
			return a.Name < b.Name
		end)
		return seats
	end
	local offsets = Decontamination.seatOffsets(bench.Size.X, cfg.BenchSeats)
	local width = if #offsets > 0 then math.min(2, bench.Size.X / #offsets) else 2
	for index, offset in offsets do
		local seat = Instance.new("Seat")
		seat.Name = "BenchSeat" .. index
		seat.Size = Vector3.new(width, 0.2, math.min(2, bench.Size.Z))
		seat.CFrame = bench.CFrame * CFrame.new(offset, bench.Size.Y / 2 + 0.1, 0)
		seat.Anchored = true
		seat.CanCollide = false
		seat.CanTouch = false -- walking into the bench does not sit you down
		seat.CanQuery = false -- the item raycast looks through it
		seat.Transparency = 1
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "Bench"
		prompt.ActionText = "Sit"
		prompt.MaxActivationDistance = cfg.SitRange
		prompt.RequiresLineOfSight = false
		prompt.Parent = seat
		Exhaustion.markRest(seat) -- sitting here takes tiredness away
		seat.Parent = bench
		table.insert(seats, seat)
	end
	return seats
end

local function makePrompt(part: BasePart, objectText: string, actionText: string, range: number): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.MaxActivationDistance = range
	prompt.RequiresLineOfSight = false -- reachable through a closed curtain
	prompt.Parent = part
	return prompt
end

local function inReach(player: Player, part: BasePart, range: number): boolean
	return Decontamination.inReach(Reach.getDistance(player.Character, part.Position), range)
end

-- A shower button press by a player (UserId): starts the water only while the player has a shower
-- left today (`used` counts today's showers, `limit` = Decontamination.showerLimit).
function DeconServer.pressButton(
	shower: Decontamination.Shower,
	used: { [number]: number },
	userId: number,
	limit: number,
	now: number,
	cfg: any
): boolean
	if not Decontamination.tryUseShower(used, userId, limit) then
		return false
	end
	Decontamination.startWater(shower, now, cfg)
	return true
end

-- day: its dayStarted gives everyone their shower back every morning (nil = never reset).
function DeconServer.start(day: { dayStarted: RBXScriptSignal }?): Api
	local cfg = Config.Decontamination
	local notice = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notice") :: RemoteEvent
	local used: { [number]: number } = {} -- today's showers by UserId (kept when a player rejoins)
	local limit = Decontamination.showerLimit(GameMode.tutorial(), cfg)
	if day then
		day.dayStarted:Connect(function()
			table.clear(used)
		end)
	end
	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local decon = rooms and rooms:FindFirstChild("Decontamination")
	local props = decon and decon:FindFirstChild("Props")

	type Running = { Stall: Stall, Shower: Decontamination.Shower, Water: { ParticleEmitter }, On: boolean, ButtonColor: Color3? }
	local showers: { Running } = {}

	local stalls = DeconServer.findShowers(props)
	if #stalls == 0 then
		warn("[Decon] no Showers in Decontamination.Props, nobody can wash off radiation")
	end
	for _, stall in stalls do
		local entry: Running = {
			Stall = stall,
			Shower = Decontamination.newShower(),
			Water = DeconServer.makeWater(stall.Head, stall.Drain),
			On = false,
			ButtonColor = stall.Button and stall.Button.Color,
		}
		table.insert(showers, entry)

		local button = stall.Button
		if button then
			makePrompt(button, "Shower", "Start water", cfg.ButtonRange).Triggered:Connect(function(player: Player)
				if not inReach(player, button, cfg.ButtonRange) then
					return
				end
				if not DeconServer.pressButton(entry.Shower, used, player.UserId, limit, os.clock(), cfg) then
					notice:FireClient(player, Decontamination.usedUpText())
				end
			end)
		else
			warn("[Decon] " .. stall.Model.Name .. " has no Button, its water never runs")
		end

		local curtain = stall.Curtain
		if curtain then
			local closedCFrame, closedSize = curtain.CFrame, curtain.Size
			local open = true
			DeconServer.applyCurtain(curtain, closedCFrame, closedSize, open, cfg)
			local prompt = makePrompt(curtain, "Curtain", Decontamination.curtainPromptText(open), cfg.CurtainRange)
			prompt.Triggered:Connect(function(player: Player)
				if not inReach(player, curtain, cfg.CurtainRange) then
					return
				end
				open = not open
				DeconServer.applyCurtain(curtain, closedCFrame, closedSize, open, cfg)
				prompt.ActionText = Decontamination.curtainPromptText(open)
			end)
		end
	end

	-- the bench: sit with a prompt (the server seats you), jump to stand up
	local bench = props and props:FindFirstChild("Bench")
	if bench and bench:IsA("BasePart") then
		for _, seat in DeconServer.makeSeats(bench, cfg) do
			local prompt = seat:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.Triggered:Connect(function(player: Player)
					local character = player.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if humanoid == nil or humanoid.Health <= 0 then
						return
					end
					local distance = Reach.getDistance(character, seat.Position)
					if Decontamination.canSit(seat.Occupant ~= nil, distance, cfg) then
						seat:Sit(humanoid)
					end
				end)
				-- a taken seat shows no prompt
				seat:GetPropertyChangedSignal("Occupant"):Connect(function()
					prompt.Enabled = seat.Occupant == nil
				end)
			end
		end
	end

	-- water on and off as the timers run out; the button lights green while it pours
	task.spawn(function()
		while true do
			task.wait(UPDATE_SECONDS)
			local now = os.clock()
			for _, entry in showers do
				local running = Decontamination.isRunning(entry.Shower, now)
				if running ~= entry.On then
					entry.On = running
					DeconServer.setWater(entry.Water, running)
					if running then
						SoundServer.loop(entry.Stall.Head, "Shower")
					else
						SoundServer.stopLoop(entry.Stall.Head, "Shower")
					end
					local button = entry.Stall.Button
					if button and entry.ButtonColor then
						button.Color = if running then BUTTON_RUNNING_COLOR else entry.ButtonColor
					end
				end
			end
		end
	end)

	return {
		isWashed = function(position: Vector3): boolean
			local now = os.clock()
			local heads = {}
			for _, entry in showers do
				table.insert(heads, {
					Position = entry.Stall.Head.Position,
					Running = Decontamination.isRunning(entry.Shower, now),
				})
			end
			return Decontamination.isWashed(heads, position, Config.Radiation)
		end,
	}
end

return DeconServer
