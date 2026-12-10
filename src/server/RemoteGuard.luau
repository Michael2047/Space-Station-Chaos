--!strict
-- Every server module listens to RemoteEvents through here (never OnServerEvent itself; a test
-- checks it). Never trust the client: one rate limit per player and event (Shared.RateLimit,
-- Config.RemoteGuard), checked once per message even when several modules listen to the same event;
-- messages past the limit are dropped. A player who keeps spamming (KickDrops dropped messages
-- within KickWindowSeconds; no person clicks that fast) is kicked; in Studio only a warning.
--
--   RemoteGuard.connect(remote, function(player, ...) ... end)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local RateLimit = require(ReplicatedStorage.Shared.RateLimit)

type Handler = (Player, ...any) -> ()
type Deps = {
	now: () -> number,
	kick: (any, string) -> (),
	warn: (string) -> (),
	studio: boolean,
}

local Guard = {}
Guard.__index = Guard

export type Guard = typeof(setmetatable(
	{} :: {
		cfg: any,
		deps: Deps,
		handlers: { [string]: { Handler } },
		buckets: { [any]: { [string]: RateLimit.Bucket } },
		strikes: { [any]: RateLimit.Strikes },
		kicked: { [any]: boolean },
	},
	Guard
))

local RemoteGuard = {}

-- A guard with its own clock, kick and warning (tests pass stand-ins).
function RemoteGuard.new(cfg: any, deps: Deps): Guard
	return setmetatable({
		cfg = cfg,
		deps = deps,
		handlers = {},
		buckets = {},
		strikes = {},
		kicked = {},
	}, Guard)
end

-- Adds a handler for the event `name`; returns true for the first one (connect the event then).
function Guard.add(self: Guard, name: string, handler: Handler): boolean
	local list = self.handlers[name]
	local first = list == nil
	if list == nil then
		list = {}
		self.handlers[name] = list
	end
	table.insert(list :: { Handler }, handler)
	return first
end

-- One message from a player: every handler of the event gets it, if the limit allows.
function Guard.handle(self: Guard, name: string, player: any, ...: any)
	local now = self.deps.now()
	local mine = self.buckets[player]
	if mine == nil then
		mine = {}
		self.buckets[player] = mine
	end
	local bucket = (mine :: any)[name]
	if bucket == nil then
		bucket = RateLimit.newBucket(self.cfg, now)
		;(mine :: any)[name] = bucket
	end
	if not RateLimit.take(bucket, now, self.cfg) then
		local strikes = self.strikes[player]
		if strikes == nil then
			strikes = RateLimit.newStrikes()
			self.strikes[player] = strikes
		end
		if RateLimit.drop(strikes :: RateLimit.Strikes, now, self.cfg) and not self.kicked[player] then
			self.kicked[player] = true
			if self.deps.studio then
				self.deps.warn(string.format("RemoteGuard: %s spams %s (would be kicked outside Studio)", tostring(player.Name), name))
			else
				self.deps.kick(player, self.cfg.KickMessage)
			end
		end
		return
	end
	for _, handler in self.handlers[name] or {} do
		-- each in its own thread, like separate connections: an error or a wait in one handler
		-- does not stop or hold up the others
		task.spawn(handler, player, ...)
	end
end

-- A player left: their limits go (and they start clean if they come back).
function Guard.forget(self: Guard, player: any)
	self.buckets[player] = nil
	self.strikes[player] = nil
	self.kicked[player] = nil
end

-- The game's guard.
local shared: Guard? = nil
local function game(): Guard
	if shared == nil then
		local guard = RemoteGuard.new(Config.RemoteGuard, {
			now = os.clock,
			kick = function(player: any, message: string)
				player:Kick(message)
			end,
			warn = warn,
			studio = RunService:IsStudio(),
		})
		Players.PlayerRemoving:Connect(function(player: Player)
			guard:forget(player)
		end)
		shared = guard
	end
	return shared :: Guard
end

-- Listens to a RemoteEvent through the guard. Several modules may listen to the same event.
function RemoteGuard.connect(remote: RemoteEvent, handler: Handler)
	local guard = game()
	local name = remote:GetFullName()
	if guard:add(name, handler) then
		remote.OnServerEvent:Connect(function(player: Player, ...: any)
			guard:handle(name, player, ...)
		end)
	end
end

return RemoteGuard
