-- Tests for ServerScriptService.Server.LiveWindow: a window the server keeps live for the players
-- who opened it at a map part (diagnostics computer, reactor panel) while they stay near.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local LiveWindow = require(ServerScriptService.Server.LiveWindow)
	local expect = t.expect

	-- a fake "send" that records every message, and players that are near unless listed in `far`
	local function setup()
		local sent = {}
		local far = {}
		local window = LiveWindow.new(function(player: any, kind: string, rows: any)
			table.insert(sent, { Player = player, Kind = kind, Rows = rows })
		end, function(player: any): boolean
			return not far[player]
		end)
		return window, sent, far
	end

	t.test("open sends the rows to a player who is near and remembers them", function()
		local window, sent = setup()
		local alice = {}
		expect.truthy(window.open(alice :: any, { "row" }))
		expect.equal(#sent, 1)
		expect.equal(sent[1].Kind, "Open")
		expect.equal(sent[1].Rows[1], "row")
		expect.truthy(window.isOpen(alice :: any))
	end)

	t.test("open does nothing for a player who is too far", function()
		local window, sent, far = setup()
		local bob = {}
		far[bob] = true
		expect.falsy(window.open(bob :: any, {}))
		expect.equal(#sent, 0)
		expect.falsy(window.isOpen(bob :: any))
	end)

	t.test("publish updates near viewers and closes the window of those who walked away", function()
		local window, sent, far = setup()
		local alice, bob = {}, {}
		window.open(alice :: any, {})
		window.open(bob :: any, {})
		table.clear(sent)
		far[bob] = true
		window.publish(function()
			return { "new" }
		end)
		local kinds = {}
		for _, message in sent do
			kinds[message.Player] = message.Kind
		end
		expect.equal(kinds[alice], "Update")
		expect.equal(kinds[bob], "Close")
		expect.truthy(window.isOpen(alice :: any))
		expect.falsy(window.isOpen(bob :: any))
	end)

	t.test("publish without viewers does not even build the rows", function()
		local window, sent = setup()
		local built = false
		window.publish(function()
			built = true
			return {}
		end)
		expect.falsy(built)
		expect.equal(#sent, 0)
	end)

	t.test("close forgets the player without sending anything", function()
		local window, sent = setup()
		local alice = {}
		window.open(alice :: any, {})
		table.clear(sent)
		window.close(alice :: any)
		expect.falsy(window.isOpen(alice :: any))
		window.publish(function()
			return {}
		end)
		expect.equal(#sent, 0)
	end)

	t.test("nearPart: no part or no character is never near", function()
		local isNear = LiveWindow.nearPart(nil, 8)
		expect.falsy(isNear({ Character = nil } :: any))
		local part = Instance.new("Part")
		expect.falsy(LiveWindow.nearPart(part, 8)({ Character = nil } :: any))
		part:Destroy()
	end)
end
