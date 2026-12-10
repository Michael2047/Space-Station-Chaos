--!strict
-- Darts in the kitchenette. E at the dartboard (Rooms.Galley.Props.Dartboard, its -X face is
-- the front) starts a round for one player at a time; the client aims (DartsController) and sends
-- "Throw" with an aim point in board coordinates. The server checks the player, the distance and
-- the pace, scatters the dart itself (wider when exhausted), scores it (Shared.Darts), flies a dart
-- into the board and tells the client. After the last dart the round's relief comes off the
-- player's exhaustion (once per Config.Darts.ReliefCooldown). Walking away, dying or leaving ends
-- the round without relief.
-- Remotes.DartsEvent: server -> client "Start" (board) | "Hit" (label, points, left, total) |
--   "Done" (total, relief) | "Close"; client -> server "Throw" (x, y) | "Quit".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Darts = require(ReplicatedStorage.Shared.Darts)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

local DartsServer = {}

export type Round = { DartsLeft: number, LastThrow: number?, Total: number }
export type Game = { Player: any?, Session: Round?, LastRelief: { [any]: number } }
export type ThrowResult = {
	Decision: string,
	X: number?,
	Y: number?,
	Points: number?,
	Label: string?,
	Left: number?,
	Total: number?,
	Done: boolean?,
}

function DartsServer.newGame(): Game
	return { Player = nil, Session = nil, LastRelief = {} }
end

-- A player steps up to the board: "Ok", "AlreadyPlaying" or "Busy" (someone else is playing).
function DartsServer.begin(g: Game, player: any, cfg: any): string
	if g.Player == player then
		return "AlreadyPlaying"
	elseif g.Player ~= nil then
		return "Busy"
	end
	g.Player = player
	g.Session = { DartsLeft = cfg.DartsPerRound, LastThrow = nil, Total = 0 }
	return "Ok"
end

-- One throw. distance: studs from the character to the board (nil = no character); exhaustion and
-- max: the player's exhaustion; random01Radius / random01Angle: the server's random numbers.
function DartsServer.throw(
	g: Game,
	player: any,
	aimX: any,
	aimY: any,
	distance: number?,
	now: number,
	exhaustion: number?,
	max: number,
	random01Radius: number,
	random01Angle: number,
	cfg: any
): ThrowResult
	local session = if g.Player == player then g.Session else nil
	local decision = Darts.canThrow(session, now, distance, cfg)
	if decision ~= "Ok" or session == nil then
		return { Decision = decision }
	end
	local x, y = Darts.clampAim(aimX, aimY, cfg)
	if x == nil or y == nil then
		return { Decision = "BadAim" }
	end
	local spread = Darts.spread(exhaustion :: number, max, cfg)
	local hitX, hitY = Darts.scatter(x, y, spread, random01Radius, random01Angle)
	local points, label = Darts.score(hitX, hitY, cfg)
	session.DartsLeft -= 1
	session.LastThrow = now
	session.Total += points
	return {
		Decision = "Ok",
		X = hitX,
		Y = hitY,
		Points = points,
		Label = label,
		Left = session.DartsLeft,
		Total = session.Total,
		Done = session.DartsLeft <= 0,
	}
end

-- The player's round ends (all darts thrown, or they walked away / quit). Returns the exhaustion
-- relief (0 for an unfinished round or within the cooldown) and the round's total. Frees the board.
function DartsServer.finish(g: Game, player: any, now: number, cfg: any): (number, number)
	if g.Player ~= player or g.Session == nil then
		return 0, 0
	end
	local session = g.Session :: Round
	g.Player = nil
	g.Session = nil
	if session.DartsLeft > 0 then
		return 0, session.Total
	end
	local relief = Darts.relief(session.Total, g.LastRelief[player], now, cfg)
	if relief > 0 then
		g.LastRelief[player] = now
	end
	return relief, session.Total
end

-- The Dartboard part in the kitchenette props.
function DartsServer.findBoard(props: Instance?): BasePart?
	local board = props and props:FindFirstChild("Dartboard")
	return if board and board:IsA("BasePart") then board else nil
end

-- A dart in the board at (x, y): its tip (the model's -Z) points into the front face. template:
-- the dart's look (ServerStorage.ItemModels.Dart, pivot = its middle, 1 long); nil = a plain part.
local TIP_IN = 0.12 -- studs of the tip inside the board
function DartsServer.stickDart(board: BasePart, x: number, y: number, template: Model?): Model
	local front = Darts.toWorld(board.CFrame, x, y, board.Size.X / 2)
	local into = board.CFrame.RightVector -- the front is the -X face, so +X points into the board
	local centre = front - into * (0.5 - TIP_IN)
	local cf = CFrame.lookAt(centre, centre + into)
	local dart: Model
	if template then
		dart = template:Clone()
	else
		dart = Instance.new("Model")
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(0.12, 0.12, 1)
		body.Color = Color3.fromRGB(232, 65, 60)
		body.Material = Enum.Material.SmoothPlastic
		body.Parent = dart
		dart.WorldPivot = body.CFrame
	end
	dart.Name = "Dart"
	for _, p in dart:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
		end
	end
	dart:PivotTo(cf)
	return dart
end

function DartsServer.start()
	local cfg = Config.Darts
	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local kitchen = rooms and rooms:FindFirstChild("Galley")
	local board = DartsServer.findBoard(kitchen and kitchen:FindFirstChild("Props"))
	if board == nil then
		warn("[Darts] no Dartboard in Galley.Props: no darts")
		return
	end
	local remote = ReplicatedStorage.Remotes.DartsEvent :: RemoteEvent
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local items = ServerStorage:FindFirstChild("ItemModels")
	local function template(): Model?
		local m = items and items:FindFirstChild("Dart")
		return if m and m:IsA("Model") then m else nil
	end
	local rng = Random.new()
	local g = DartsServer.newGame()
	local stuck = Instance.new("Folder")
	stuck.Name = "DartsInBoard"
	stuck.Parent = board

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DartsPrompt"
	prompt.ObjectText = "Dartboard"
	prompt.ActionText = "Play darts"
	prompt.MaxActivationDistance = cfg.PromptRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = board

	local function clearDarts(delaySeconds: number)
		local old = stuck:GetChildren()
		task.delay(delaySeconds, function()
			for _, d in old do
				d:Destroy()
			end
		end)
	end

	local function endRound(player: Player, tell: boolean)
		local relief, total = DartsServer.finish(g, player, os.clock(), cfg)
		prompt.Enabled = true
		clearDarts(cfg.ClearSeconds)
		if relief > 0 then
			local value = player:GetAttribute("Exhaustion")
			if type(value) == "number" then
				player:SetAttribute("Exhaustion", math.max(value - relief, 0))
			end
		end
		if tell and player.Parent then
			remote:FireClient(player, "Done", total, relief)
			if relief > 0 then
				notice:FireClient(player, string.format("Darts: %d points - you feel calmer", total))
			else
				notice:FireClient(player, string.format("Darts: %d points", total))
			end
		elseif player.Parent then
			remote:FireClient(player, "Close")
		end
	end

	prompt.Triggered:Connect(function(player: Player)
		local distance = Reach.getDistance(player.Character, board.Position)
		if distance == nil or distance > cfg.PromptRange + 1 then
			return
		end
		local result = DartsServer.begin(g, player, cfg)
		if result == "Busy" then
			notice:FireClient(player, "Someone is playing darts")
		elseif result == "Ok" then
			prompt.Enabled = false
			remote:FireClient(player, "Start", board)
		end
	end)

	-- the dart flies from the player's head to the board in a few steps, then stays there
	local function fly(player: Player, x: number, y: number)
		local dart = DartsServer.stickDart(board, x, y, template())
		local target = dart:GetPivot()
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local from = if head and head:IsA("BasePart") then head.Position else target.Position - board.CFrame.RightVector * 6
		dart:PivotTo(CFrame.lookAt(from, target.Position))
		dart.Parent = stuck
		local steps = 6
		for i = 1, steps do
			task.wait(cfg.FlySeconds / steps)
			if dart.Parent == nil then
				return
			end
			dart:PivotTo(CFrame.lookAt(from:Lerp(target.Position, i / steps), target.Position):Lerp(target, i / steps))
		end
		dart:PivotTo(target)
	end

	RemoteGuard.connect(remote, function(player: Player, action: any, x: any, y: any)
		if action == "Throw" then
			local distance = Reach.getDistance(player.Character, board.Position)
			local exhaustion = player:GetAttribute("Exhaustion")
			local r = DartsServer.throw(g, player, x, y, distance, os.clock(), if type(exhaustion) == "number" then exhaustion else 0,
				Config.Exhaustion.Max, rng:NextNumber(), rng:NextNumber(), cfg)
			if r.Decision == "TooFar" then
				endRound(player, false)
				notice:FireClient(player, "Too far from the dartboard")
			elseif r.Decision == "Ok" then
				task.spawn(fly, player, r.X :: number, r.Y :: number)
				remote:FireClient(player, "Hit", r.Label, r.Points, r.Left, r.Total)
				if r.Done then
					task.delay(cfg.FlySeconds + 0.5, endRound, player, true)
				end
			end
		elseif action == "Quit" then
			if g.Player == player and g.Session and g.Session.DartsLeft > 0 then
				endRound(player, false)
			end
		end
	end)

	-- walking away or dying ends the round; leaving the game frees the board
	task.spawn(function()
		while true do
			task.wait(0.5)
			local player = g.Player :: Player?
			if player and g.Session and g.Session.DartsLeft > 0 then
				local distance = Reach.getDistance(player.Character, board.Position)
				if distance == nil or distance > cfg.ThrowRange then
					endRound(player, false)
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		g.LastRelief[player] = nil
		if g.Player == player then
			DartsServer.finish(g, player, os.clock(), cfg)
			prompt.Enabled = true
			clearDarts(0)
		end
	end)
end

return DartsServer
