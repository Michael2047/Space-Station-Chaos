--!strict
-- The station's part of the world records (Shared.Leaderboard): when a mission ends, every player's
-- record (ALL TIME) and this mission's km from Earth (THIS WEEK) go into the OrderedDataStores, then each player
-- gets their world rank for the end screen (DayEvent "Rank"). Not in training. A store that fails
-- (Studio without API access) only means no rank line.
-- Registered after PlayerDataServer, so the record already counts this shift.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local Leaderboard = require(ReplicatedStorage.Shared.Leaderboard)
local Stores = require(ReplicatedStorage.Shared.Stores)

local LeaderboardServer = {}

function LeaderboardServer.start(day: any, saves: any)
	local cfg = Config.Leaderboard
	local dayEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DayEvent") :: RemoteEvent

	day.onRoundEnding(function(_survived: number, _reason: any, distance: number)
		if GameMode.tutorial() then
			return nil
		end
		local players = Players:GetPlayers()
		local entries = Leaderboard.entries(players, distance, function(userId: number): number?
			local player = Players:GetPlayerByUserId(userId)
			local profile = player and saves.get(player)
			return profile and profile.BestDistance
		end)
		if #entries > 0 then
			task.spawn(function()
				local ok, err = pcall(function()
					local names = Leaderboard.storeNames(cfg, os.time())
					local allTime = DataStoreService:GetOrderedDataStore(Stores.live(names.AllTime))
					local week = DataStoreService:GetOrderedDataStore(Stores.live(names.Week))
					Leaderboard.submit(allTime, week, entries)
					local ids = {}
					for _, e in entries do
						table.insert(ids, e.UserId)
					end
					local texts = Leaderboard.ranks(allTime, week, ids, cfg)
					for id, text in texts do
						local player = Players:GetPlayerByUserId(id)
						if player then
							dayEvent:FireClient(player, "Rank", nil, text)
						end
					end
				end)
				if not ok then
					warn("[Leaderboard] " .. tostring(err))
				end
			end)
		end
		return nil
	end)
end

return LeaderboardServer
