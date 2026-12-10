--!strict
-- The toilet room on the server. Toilets: sit on them (prompt on the bowl, jump to stand up) and
-- flush them (click the button on top of the tank). The bowls are hollow (invisible boxes round a
-- hole): what falls in lies half in the water. Sitting on one you can poop (a Poop prompt
-- only you see, see ToiletController): a Poop item falls into the water, more pile up; anyone can
-- carry one away, and flushing that toilet removes every loose poop in its bowl. The urinal
-- flushes (prompt up high), and with F you pee (prompt lower down): a curved yellow stream from
-- the front of your body for Config.Toilet.Pee.Seconds, then a wait of Pee.CooldownSeconds. Stall doors open and
-- close for everyone with E (from inside too); a closed door blocks the way. The sink: hold E and
-- the tap runs (only for looks). Plumbing needs no power. Rules: Shared.Toilet; every press is
-- checked here.
--
-- Map parts it uses (built in Studio), under Rooms.Toilet.Props (a model counts by PrimaryPart):
--   Toilet<n> (the bowl) + ToiletTank<n>, Urinal*, StallDoor* (built closed, hinge on its -X
--   edge, its -Z side facing out of the stall), Sink, Faucet (the tap the water runs from)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DeconServer = require(script.Parent.DeconServer)
local Decontamination = require(ReplicatedStorage.Shared.Decontamination)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Toilet = require(ReplicatedStorage.Shared.Toilet)

export type ToiletFixture = { Bowl: BasePart, Tank: BasePart? }
export type Fixtures = {
	Toilets: { ToiletFixture },
	Urinals: { BasePart },
	Doors: { BasePart },
	Sink: BasePart?,
	Faucet: BasePart?,
}
export type DayApi = { dayStarted: RBXScriptSignal }
export type ItemsApi = {
	spawn: (any) -> any,
	list: () -> { BasePart },
	holderOf: (BasePart) -> Player?,
	destroyItem: (BasePart) -> (),
}

local POOP_COLOR = Color3.fromRGB(101, 67, 33)
local PEE_COLOR = Color3.fromRGB(240, 220, 60)
local BUTTON_SIZE = Vector3.new(0.25, 0.8, 0.8) -- a cylinder lying on its side: X is its height
local BUTTON_SINK = 0.05 -- studs the button is sunk into the tank's top (no flickering faces)
local BUTTON_PRESS = 0.1 -- studs it goes down when clicked

-- the running pee stream of each root part (its own part outside the character)
local streams: { [BasePart]: BasePart } = {}
-- the end of a stream that lands on a urinal (it lives on the urinal, not on the stream part)
local landings: { [BasePart]: Attachment } = {}

local ToiletServer = {}

local function partOf(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	elseif instance:IsA("Model") then
		return instance.PrimaryPart
	end
	return nil
end

function ToiletServer.findFixtures(props: Instance?): Fixtures
	local found: Fixtures = { Toilets = {}, Urinals = {}, Doors = {}, Sink = nil, Faucet = nil }
	if props == nil then
		return found
	end
	local tanks: { [string]: BasePart } = {}
	local bowls: { [string]: BasePart } = {}
	for _, child in props:GetChildren() do
		local part = partOf(child)
		if part == nil then
			continue
		end
		local name = child.Name
		local tankNumber = string.match(name, "^ToiletTank(%d+)$")
		local bowlNumber = string.match(name, "^Toilet(%d+)$")
		if tankNumber then
			tanks[tankNumber] = part
		elseif bowlNumber then
			bowls[bowlNumber] = part
		elseif string.sub(name, 1, 6) == "Urinal" then
			table.insert(found.Urinals, part)
		elseif string.sub(name, 1, 9) == "StallDoor" then
			table.insert(found.Doors, part)
		elseif name == "Sink" then
			found.Sink = part
		elseif name == "Faucet" then
			found.Faucet = part
		end
	end
	for number, bowl in bowls do
		table.insert(found.Toilets, { Bowl = bowl, Tank = tanks[number] })
	end
	return found
end

-- An invisible seat on the bowl with a "Sit" prompt. Calling it again returns the same seat.
function ToiletServer.makeSeat(bowl: BasePart, tank: BasePart?, cfg: any): Seat
	local existing = bowl:FindFirstChild("ToiletSeat")
	if existing and existing:IsA("Seat") then
		return existing
	end
	local seat = Instance.new("Seat")
	seat.Name = "ToiletSeat"
	seat.Size = Vector3.new(math.min(2, bowl.Size.X), 0.2, math.min(2, bowl.Size.Z))
	seat.CFrame = Toilet.seatCFrame(bowl.CFrame, bowl.Size, tank and tank.Position)
	seat.Anchored = true
	seat.CanCollide = false
	seat.CanTouch = false -- walking into the toilet does not sit you down
	seat.CanQuery = false -- the item raycast looks through it
	seat.Transparency = 1
	-- the Sit prompt hangs above the toilet, where a player walking up to it looks
	local spot = Instance.new("Attachment")
	spot.Name = "SitSpot"
	spot.Position = Vector3.new(0, 2, 0)
	spot.Parent = seat
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SitPrompt"
	prompt.ObjectText = "Toilet"
	prompt.ActionText = "Sit"
	prompt.MaxActivationDistance = cfg.SitRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = spot
	seat.Parent = bowl
	return seat
end

function ToiletServer.makeSound(part: BasePart, name: string, soundId: string): Sound
	local existing = part:FindFirstChild(name)
	if existing and existing:IsA("Sound") then
		return existing
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = soundId
	sound.RollOffMaxDistance = 60
	sound.Volume = 0.8
	sound.Parent = part
	return sound
end

-- The shower's water, made short: from the tap down to the basin only. Off at first.
function ToiletServer.makeTapWater(faucet: BasePart): { ParticleEmitter }
	local emitters = DeconServer.makeWater(faucet, nil)
	for _, emitter in emitters do
		emitter.Rate = 120
		emitter.Speed = NumberRange.new(4, 5)
		emitter.SpreadAngle = Vector2.new(4, 4)
		emitter.Lifetime = NumberRange.new(0.1, 0.12)
		emitter.Size = NumberSequence.new(0.12)
	end
	return emitters
end

-- Puts the door at `cframe` and carries the parts inside it (the handle) along.
function ToiletServer.moveDoor(door: BasePart, cframe: CFrame)
	local from = door.CFrame
	for _, child in door:GetDescendants() do
		if child:IsA("BasePart") then
			child.CFrame = cframe * from:ToObjectSpace(child.CFrame)
		end
	end
	door.CFrame = cframe
end

-- The bowl made hollow: the bowl part stops colliding and invisible boxes (Toilet.bowlColliders)
-- inside it take over, round a hole down to a floor under the water. Whatever falls in (a poop, a
-- dropped item) lies half in the water. Calling it again returns the same boxes.
function ToiletServer.makeBowlColliders(bowl: BasePart, cfg: any): { BasePart }
	bowl.CanCollide = false
	-- what falls in lies inside the bowl part's box: the grab ray (CarryController) must reach it
	bowl.CanQuery = false
	local made = {}
	for _, shape in Toilet.bowlColliders(bowl.Size, cfg) do
		local existing = bowl:FindFirstChild(shape.Name)
		local box: BasePart
		if existing and existing:IsA("BasePart") then
			box = existing
		else
			box = Instance.new("Part")
			box.Name = shape.Name
			box.Parent = bowl
		end
		box.Size = shape.Size
		box.CFrame = bowl.CFrame * shape.Offset
		box.Anchored = true
		box.CanCollide = true
		box.CanQuery = false -- grabbing what lies in the bowl looks through it
		box.CanTouch = false
		box.Transparency = 1
		box.CastShadow = false
		table.insert(made, box)
	end
	return made
end

-- The poop: a brown brick item that falls (into the bowl's water) until someone grabs it.
function ToiletServer.makePoop(cframe: CFrame, cfg: any): BasePart
	local poop = Instance.new("Part")
	poop.Name = "Poop"
	poop.Size = cfg.Poop.Size
	poop.Color = POOP_COLOR
	poop.Material = Enum.Material.Slate
	poop.CFrame = cframe
	poop.Anchored = false
	poop:SetAttribute("ItemKind", "Poop")
	return poop
end

-- The Poop prompt of a toilet seat. Off for everyone: the player sitting there turns it on for
-- themselves only (ToiletController). It hangs in front of the seat a little below eye level: in
-- first person the seat itself is under the screen, and Roblox shows no prompt that is off screen.
-- Calling it again returns the same prompt.
function ToiletServer.makePoopPrompt(seat: BasePart, cfg: any): ProximityPrompt
	local existing = seat:FindFirstChild("PoopPrompt", true)
	if existing and existing:IsA("ProximityPrompt") then
		return existing
	end
	local spot = Instance.new("Attachment")
	spot.Name = "PoopSpot"
	spot.Position = Vector3.new(0, 1.8, -2.5) -- the seat looks -Z
	spot.Parent = seat
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PoopPrompt"
	prompt.ObjectText = "Toilet"
	prompt.ActionText = "Poop"
	prompt.MaxActivationDistance = cfg.SitRange
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = spot
	return prompt
end

-- The loose poops (nobody holds them) lying in this bowl, however high they are stacked.
function ToiletServer.poopsInBowl(items: { BasePart }, bowl: BasePart, holderOf: (BasePart) -> any): { BasePart }
	local found = {}
	for _, item in items do
		if
			item:GetAttribute("ItemKind") == "Poop"
			and not holderOf(item)
			and Toilet.isInBowl(item.Position, bowl.CFrame, bowl.Size)
		then
			table.insert(found, item)
		end
	end
	return found
end

-- Stops the root part's pee stream. With `only`: just if that is still its stream (the timer of
-- an older stream must not stop a newer one).
function ToiletServer.stopStream(root: BasePart, only: BasePart?)
	local stream = streams[root]
	if stream == nil or (only ~= nil and only ~= stream) then
		return
	end
	streams[root] = nil
	local landing = landings[stream]
	if landing then
		landings[stream] = nil
		landing:Destroy() -- the urinal keeps nothing once the stream is gone
	end
	stream:Destroy()
end

-- The pee stream: a curved yellow beam and its sound on an invisible part welded to the root part
-- (it moves with the player). The part stays outside the character: in first person the camera
-- hides everything inside your own character, and you would not see your own stream. Starting
-- again replaces the running one; it goes away with the root part. At a urinal it lands on the
-- urinal (Toilet.peeTarget) so the player looking at it sees it arrive; without one it falls in
-- front of the body (Config.Toilet.Pee.End).
function ToiletServer.startStream(root: BasePart, cfg: any, urinal: BasePart?): BasePart
	ToiletServer.stopStream(root)
	local stream = Instance.new("Part")
	stream.Name = "PeeStream"
	stream.Size = Vector3.new(0.2, 0.2, 0.2)
	stream.Transparency = 1
	stream.CanCollide = false
	stream.CanQuery = false
	stream.CanTouch = false
	stream.Massless = true
	stream.CFrame = root.CFrame
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = stream
	weld.Parent = stream
	local fromCFrame, toCFrame = Toilet.peeStream(cfg)
	local from = Instance.new("Attachment")
	from.Name = "PeeFrom"
	from.CFrame = fromCFrame
	from.Parent = stream
	local to = Instance.new("Attachment")
	to.Name = "PeeTo"
	if urinal then
		to.Parent = urinal
		to.WorldPosition = Toilet.peeTarget(urinal.CFrame, urinal.Size, root.Position)
		landings[stream] = to
	else
		to.CFrame = toCFrame
		to.Parent = stream
	end
	local beam = Instance.new("Beam")
	beam.Attachment0 = from
	beam.Attachment1 = to
	beam.Color = ColorSequence.new(PEE_COLOR)
	beam.Width0 = cfg.Pee.Width
	beam.Width1 = cfg.Pee.Width * 0.6
	beam.CurveSize0 = cfg.Pee.Curve
	beam.Segments = 16
	beam.FaceCamera = true
	beam.LightEmission = 0.2
	beam.Transparency = NumberSequence.new(0.15)
	beam.Enabled = cfg.Pee.ShowStream == true -- switched off in the config: only the sound plays
	beam.Parent = stream
	local sound = ToiletServer.makeSound(stream, "PeeSound", cfg.Pee.SoundId)
	sound.Looped = true -- for as long as the stream runs
	stream.Parent = workspace
	sound:Play()
	streams[root] = stream
	-- the player left, died and respawned...: the stream goes with the root part
	local gone: RBXScriptConnection? = nil
	gone = root.Destroying:Connect(function()
		ToiletServer.stopStream(root, stream)
	end)
	stream.Destroying:Connect(function()
		if gone then
			gone:Disconnect()
		end
		if streams[root] == stream then
			streams[root] = nil
		end
	end)
	return stream
end

-- Where the urinal's two prompts hang: Flush above the urinal, Pee lower down at the basin, so
-- the two prompts never cover each other. Calling it again returns the same spots.
function ToiletServer.urinalSpots(body: BasePart): (Attachment, Attachment)
	local function spot(name: string, y: number): Attachment
		local existing = body:FindFirstChild(name)
		if existing and existing:IsA("Attachment") then
			return existing
		end
		local attachment = Instance.new("Attachment")
		attachment.Name = name
		attachment.Position = Vector3.new(0, y, 0)
		attachment.Parent = body
		return attachment
	end
	return spot("FlushSpot", body.Size.Y / 2 + 0.9), spot("PeeSpot", -0.4)
end

-- The flush button: a round metal button standing on top of the tank, clicked to flush (no prompt:
-- a prompt there would cover the poop you want to pick up). Calling it again returns the same one.
function ToiletServer.makeFlushButton(tank: BasePart, cfg: any): BasePart
	local existing = tank:FindFirstChild("FlushButton")
	if existing and existing:IsA("BasePart") then
		return existing
	end
	local button = Instance.new("Part")
	button.Name = "FlushButton"
	button.Shape = Enum.PartType.Cylinder
	button.Size = BUTTON_SIZE
	button.Color = Color3.fromRGB(200, 200, 205)
	button.Material = Enum.Material.Metal
	button.Anchored = true
	button.CanCollide = false
	local height = BUTTON_SIZE.X
	-- a cylinder's axis is its X: turned so that it points up
	button.CFrame = tank.CFrame
		* CFrame.new(0, tank.Size.Y / 2 + height / 2 - BUTTON_SINK, 0)
		* CFrame.Angles(0, 0, math.rad(90))
	local click = Instance.new("ClickDetector")
	click.MaxActivationDistance = cfg.UseRange
	click.Parent = button
	button.Parent = tank
	return button
end

local function makePrompt(parent: Instance, objectText: string, actionText: string, cfg: any): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ToiletPrompt"
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false -- a door is reachable from both sides
	prompt.Parent = parent -- a part, or a spot (attachment) on it
	return prompt
end

-- The urinal's Pee prompt: on R (F eats the food selected in the inventory), Y on a gamepad.
function ToiletServer.makePeePrompt(spot: Instance, cfg: any): ProximityPrompt
	local prompt = makePrompt(spot, "Urinal", "Pee", cfg)
	prompt.Name = "PeePrompt"
	prompt.KeyboardKeyCode = Enum.KeyCode.R
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	return prompt
end

local function inReach(player: Player, part: BasePart, range: number): boolean
	return Decontamination.inReach(Reach.getDistance(player.Character, part.Position), range)
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end
	return humanoid
end

function ToiletServer.start(day: DayApi?, items: ItemsApi)
	local cfg = Config.Toilet
	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local room = rooms and rooms:FindFirstChild("Toilet")
	local props = room and room:FindFirstChild("Props")
	local fixtures = ToiletServer.findFixtures(props)
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent

	-- flushing: one cooldown per fixture; a toilet also flushes away the poop in its bowl.
	-- Returns what to call when someone presses the flush (a prompt or a button).
	local function makeFlush(part: BasePart, bowl: BasePart?): (Player) -> boolean
		local sound = ToiletServer.makeSound(part, "FlushSound", cfg.FlushSoundId)
		local lastFlush: number? = nil
		return function(player: Player): boolean
			local now = os.clock()
			if not inReach(player, part, cfg.UseRange) or not Toilet.canFlush(lastFlush, now, cfg) then
				return false
			end
			lastFlush = now
			sound:Play()
			if bowl then
				for _, poop in ToiletServer.poopsInBowl(items.list(), bowl, items.holderOf) do
					items.destroyItem(poop)
				end
			end
			return true
		end
	end

	-- pooping: one cooldown per player, checked here (never trust the client); no limit per bowl
	local lastPoop: { [Player]: number } = {}
	local function addPoop(seat: Seat, bowl: BasePart)
		local sound = ToiletServer.makeSound(bowl, "PoopSound", cfg.Poop.SoundId)
		ToiletServer.makePoopPrompt(seat, cfg).Triggered:Connect(function(player: Player)
			local humanoid = humanoidOf(player)
			local seated = humanoid ~= nil and seat.Occupant == humanoid
			local now = os.clock()
			local decision = Toilet.poopDecision(seated, lastPoop[player], now, cfg)
			if decision ~= "Ok" then
				local text = Toilet.poopText(decision)
				if text then
					notice:FireClient(player, text)
				end
				return
			end
			local taken = {}
			for _, poop in ToiletServer.poopsInBowl(items.list(), bowl, items.holderOf) do
				table.insert(taken, poop.Position)
			end
			lastPoop[player] = now
			items.spawn(ToiletServer.makePoop(Toilet.poopDropCFrame(bowl.CFrame, bowl.Size, taken, cfg), cfg))
			sound.TimePosition = 0
			sound:Play()
		end)
	end

	for _, fixture in fixtures.Toilets do
		ToiletServer.makeBowlColliders(fixture.Bowl, cfg)
		local seat = ToiletServer.makeSeat(fixture.Bowl, fixture.Tank, cfg)
		local found = seat:FindFirstChild("SitPrompt", true)
		local prompt: ProximityPrompt? = if found and found:IsA("ProximityPrompt") then found else nil
		addPoop(seat, fixture.Bowl)
		if prompt then
			prompt.Triggered:Connect(function(player: Player)
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid == nil or humanoid.Health <= 0 then
					return
				end
				if Decontamination.canSit(seat.Occupant ~= nil, Reach.getDistance(character, seat.Position), cfg) then
					seat:Sit(humanoid)
				end
			end)
			seat:GetPropertyChangedSignal("Occupant"):Connect(function()
				prompt.Enabled = seat.Occupant == nil
			end)
		end
		-- the flush button on the tank (on the bowl if there is no tank): click it
		local button = ToiletServer.makeFlushButton(fixture.Tank or fixture.Bowl, cfg)
		local flush = makeFlush(button, fixture.Bowl)
		local rest = button.CFrame
		local click = button:FindFirstChildOfClass("ClickDetector") :: ClickDetector
		click.MouseClick:Connect(function(player: Player)
			if flush(player) then
				button.CFrame = rest * CFrame.new(-BUTTON_PRESS, 0, 0) -- pushed in (its X points up)
				task.delay(0.3, function()
					button.CFrame = rest
				end)
			end
		end)
	end

	-- the urinal: Flush (E) up high, Pee (R) lower down, so the prompts do not cover each other.
	-- One stream per player, then a wait (Toilet.canPee); checked here, never trust the client.
	local lastPee: { [Player]: number } = {}
	for _, urinal in fixtures.Urinals do
		local flushSpot, peeSpot = ToiletServer.urinalSpots(urinal)
		local flush = makeFlush(urinal, nil)
		makePrompt(flushSpot, "Urinal", "Flush", cfg).Triggered:Connect(function(player: Player)
			flush(player)
		end)
		local prompt = ToiletServer.makePeePrompt(peeSpot, cfg)
		prompt.Triggered:Connect(function(player: Player)
			local humanoid = humanoidOf(player)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid == nil or root == nil or not root:IsA("BasePart") or not inReach(player, urinal, cfg.UseRange) then
				return
			end
			local now = os.clock()
			if not Toilet.canPee(lastPee[player], now, cfg) then
				return -- still peeing, or the wait after it is not over
			end
			lastPee[player] = now
			local stream = ToiletServer.startStream(root, cfg, urinal)
			-- always the full Pee.Seconds, even if the player walks away
			task.delay(cfg.Pee.Seconds, function()
				ToiletServer.stopStream(root, stream)
			end)
		end)
	end

	-- stall doors: built closed, start open
	type Door = { Part: BasePart, Closed: CFrame, Open: boolean, Prompt: ProximityPrompt }
	local doors: { Door } = {}
	local function setDoor(door: Door, open: boolean)
		door.Open = open
		ToiletServer.moveDoor(door.Part, Toilet.doorCFrame(door.Closed, door.Part.Size, open, cfg))
		door.Part:SetAttribute("Open", open)
		door.Prompt.ActionText = Toilet.doorPromptText(open)
	end
	for _, part in fixtures.Doors do
		local door: Door = {
			Part = part,
			Closed = part.CFrame,
			Open = true,
			Prompt = makePrompt(part, "Stall door", Toilet.doorPromptText(true), cfg),
		}
		part.Anchored = true
		setDoor(door, true)
		door.Prompt.Triggered:Connect(function(player: Player)
			if inReach(player, part, cfg.UseRange) then
				setDoor(door, not door.Open)
			end
		end)
		table.insert(doors, door)
	end

	-- the sink: hold E and the tap runs a little while for everyone to see (only for looks)
	local sink = fixtures.Sink
	if sink then
		local tap = fixtures.Faucet or sink
		local water = if fixtures.Faucet then ToiletServer.makeTapWater(fixtures.Faucet) else {}
		local sound = ToiletServer.makeSound(tap, "TapSound", cfg.Sink.SoundId)
		local runToken = 0
		local prompt = makePrompt(sink, "Sink", "Wash hands", cfg)
		prompt.HoldDuration = cfg.Sink.HoldSeconds
		prompt.Triggered:Connect(function(player: Player)
			if not inReach(player, sink, cfg.UseRange) then
				return
			end
			runToken += 1
			local token = runToken
			DeconServer.setWater(water, true)
			sound.TimePosition = 0
			sound:Play()
			task.delay(cfg.Sink.WaterSeconds, function()
				if token == runToken then
					DeconServer.setWater(water, false)
					sound:Stop()
				end
			end)
		end)
	else
		warn("[Toilet] no Sink in Toilet.Props")
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		lastPoop[player] = nil
		lastPee[player] = nil
	end)

	-- a new round (after a meltdown): doors open, everybody may poop and pee at once (poop items are
	-- cleared with all loose items by ItemServer.resetRound)
	if day then
		day.dayStarted:Connect(function(newDay: number)
			if newDay == 1 then
				table.clear(lastPoop)
				table.clear(lastPee)
				for _, door in doors do
					setDoor(door, true)
				end
			end
		end)
	end
end

return ToiletServer
