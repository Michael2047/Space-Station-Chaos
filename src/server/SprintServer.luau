--!strict
-- Server side of sprinting: the server decides the actual WalkSpeed.
-- The client only says "I want to sprint / stop"; the request is validated in Sprint.handleRequest.
-- Tired players (missed bedtime) walk at Config.Tired.WalkSpeed and cannot sprint. The time is
-- replicated as the player attribute TiredUntil (server time) so the client can show it.
-- Carrying something heavy (player attribute CarryingHeavy, set by ItemServer) works the same way
-- with Config.Items.HeavyWalkSpeed, and so does being mentally exhausted (player attribute
-- Exhausted, set by ExhaustionServer: normal walking, no sprint); the slowest limit wins.
-- Adrenaline and coffee (player attributes AdrenalineUntil, CoffeeUntil) add their speed boost on
-- top of whatever speed applies; they do not add up (the biggest counts). Death ends them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Carry = require(ReplicatedStorage.Shared.Carry)
local Config = require(ReplicatedStorage.Shared.Config)
local Consumables = require(ReplicatedStorage.Shared.Consumables)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local Sprint = require(ReplicatedStorage.Shared.Sprint)
local RemoteGuard = require(script.Parent.RemoteGuard)

local SprintServer = {}

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

-- The player's speed limit right now (Tired, carrying something heavy, mentally exhausted; the
-- slowest wins), nil = none.
function SprintServer.speedLimitOf(player: Instance): number?
	local tired = if Sprint.isTired(player:GetAttribute("TiredUntil"), workspace:GetServerTimeNow())
		then Config.Tired.WalkSpeed
		else nil
	local heavy = if player:GetAttribute("CarryingHeavy") == true then Config.Items.HeavyWalkSpeed else nil
	local exhausted = Exhaustion.speedLimit(player:GetAttribute("Exhausted") == true, Config.Movement)
	return Carry.speedLimit(Carry.speedLimit(tired, heavy), exhausted)
end

local tiredSpeed = SprintServer.speedLimitOf

local BOOST_KINDS = Consumables.boostKinds(Config.Consumables.Items)

-- The player's boosts: item kind -> end time (from the player attributes).
function SprintServer.boostsOf(player: Instance): { [string]: any }
	local boosts = {}
	for _, kind in BOOST_KINDS do
		boosts[kind] = player:GetAttribute(Consumables.boostAttribute(kind))
	end
	return boosts
end

local function clearBoosts(player: Player)
	for _, kind in BOOST_KINDS do
		player:SetAttribute(Consumables.boostAttribute(kind), nil)
	end
end

-- The speed multiplier from adrenaline and coffee right now (1 = none).
local function boost(player: Player): number
	return Consumables.boostMultiplier(SprintServer.boostsOf(player), workspace:GetServerTimeNow(), Config.Consumables.Items)
end

-- Walk at the current limit (or normally), with adrenaline on top (a held Shift has to be pressed again).
local function applyLimit(player: Player)
	local humanoid = humanoidOf(player)
	if humanoid and humanoid.Health > 0 then
		humanoid.WalkSpeed = Sprint.getWalkSpeed(false, Config.Movement, tiredSpeed(player), boost(player))
	end
end

local function endTired(player: Player)
	player:SetAttribute("TiredUntil", nil)
	applyLimit(player)
end

function SprintServer.start()
	-- every new character spawns walking at the configured speed
	StarterPlayer.CharacterWalkSpeed = Config.Movement.WalkSpeed

	local remote = ReplicatedStorage.Remotes.SprintRequest :: RemoteEvent
	RemoteGuard.connect(remote, function(player: Player, value: any)
		Sprint.handleRequest(humanoidOf(player), value, Config.Movement, tiredSpeed(player), boost(player))
	end)

	-- a character that respawns while Tired stays Tired (adrenaline ends with death); picking up /
	-- dropping something heavy changes the speed at once
	local function watch(player: Player)
		player:GetAttributeChangedSignal("CarryingHeavy"):Connect(function()
			applyLimit(player)
		end)
		player:GetAttributeChangedSignal("Exhausted"):Connect(function()
			applyLimit(player)
		end)
		player.CharacterAdded:Connect(function(character: Model)
			clearBoosts(player)
			local humanoid = character:WaitForChild("Humanoid", 5)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid.WalkSpeed = Sprint.getWalkSpeed(false, Config.Movement, tiredSpeed(player), boost(player))
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	return {
		makeTired = function(player: Player, seconds: number)
			local untilTime = workspace:GetServerTimeNow() + seconds
			player:SetAttribute("TiredUntil", untilTime)
			applyLimit(player)
			task.delay(seconds, function()
				-- a newer makeTired or clearTired may have replaced this one
				if player.Parent == Players and player:GetAttribute("TiredUntil") == untilTime then
					endTired(player)
				end
			end)
		end,
		-- adrenaline removes Tired from one player
		endTired = function(player: Player)
			if player:GetAttribute("TiredUntil") ~= nil then
				endTired(player)
			end
		end,
		-- adrenaline / coffee (kind, default Adrenaline): its SpeedBoost on top of the player's speed
		-- for `seconds`; taking it again restarts the time
		boost = function(player: Player, seconds: number, kind: string?)
			local attribute = Consumables.boostAttribute(kind or "Adrenaline")
			local untilTime = workspace:GetServerTimeNow() + seconds
			player:SetAttribute(attribute, untilTime)
			applyLimit(player)
			task.delay(seconds, function()
				if player.Parent == Players and player:GetAttribute(attribute) == untilTime then
					player:SetAttribute(attribute, nil)
					applyLimit(player)
				end
			end)
		end,
		-- new round: nobody is Tired or boosted
		clearTired = function()
			for _, player in Players:GetPlayers() do
				clearBoosts(player)
				if player:GetAttribute("TiredUntil") ~= nil then
					endTired(player)
				else
					applyLimit(player)
				end
			end
		end,
	}
end

return SprintServer
