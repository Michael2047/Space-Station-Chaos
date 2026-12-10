--!strict
-- A window the server keeps live for the players who opened it at a map part (E on the basement
-- diagnostics computer, E on the reactor panel). The server decides who may see it (near the part),
-- sends the rows and updates them; a player who walks away gets "Close".
-- Messages (InfoWindowController on the client):
--   server -> client: ("Open", rows), ("Update", rows), ("Close")
--   client -> server: ("Close")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

export type Window = {
	-- opens the window for a player who is near; false if they are not
	open: (player: Player, rows: any) -> boolean,
	-- sends fresh rows to every viewer still near (getRows runs only if someone looks)
	publish: (getRows: () -> any) -> (),
	-- the player closed the window or left
	close: (player: Player) -> (),
	isOpen: (player: Player) -> boolean,
}

local LiveWindow = {}

function LiveWindow.new(send: (Player, string, any) -> (), isNear: (Player) -> boolean): Window
	local viewers: { [Player]: boolean } = {}
	return {
		open = function(player: Player, rows: any): boolean
			if not isNear(player) then
				return false
			end
			viewers[player] = true
			send(player, "Open", rows)
			return true
		end,
		publish = function(getRows: () -> any)
			if next(viewers) == nil then
				return
			end
			local rows = getRows()
			for player in viewers do
				if isNear(player) then
					send(player, "Update", rows)
				else -- walked away (or died): the window closes
					viewers[player] = nil
					send(player, "Close", nil)
				end
			end
		end,
		close = function(player: Player)
			viewers[player] = nil
		end,
		isOpen = function(player: Player): boolean
			return viewers[player] == true
		end,
	}
end

-- "Is this player within `range` studs of the part?" (no part or no living character: no)
function LiveWindow.nearPart(part: Instance?, range: number): (Player) -> boolean
	return function(player: Player): boolean
		if part == nil or not part:IsA("BasePart") then
			return false
		end
		local distance = Reach.getDistance(player.Character, part.Position)
		return distance ~= nil and distance <= range
	end
end

-- A window on a RemoteEvent: the client's "Close" and leaving players are handled here.
function LiveWindow.onRemote(remote: RemoteEvent, isNear: (Player) -> boolean): Window
	local window = LiveWindow.new(function(player: Player, kind: string, rows: any)
		remote:FireClient(player, kind, rows)
	end, isNear)
	RemoteGuard.connect(remote, function(player: Player, action: any)
		if action == "Close" then
			window.close(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		window.close(player)
	end)
	return window
end

return LiveWindow
