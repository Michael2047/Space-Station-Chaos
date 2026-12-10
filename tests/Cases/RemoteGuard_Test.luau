-- Tests for ServerScriptService.Server.RemoteGuard: every RemoteEvent handler goes through it. One
-- rate limit per player and event (Shared.RateLimit, Config.RemoteGuard), checked once even when
-- several modules listen to the same event; spammers are kicked (only warned in Studio).
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local RemoteGuard = require(ServerScriptService.Server.RemoteGuard)
	local expect = t.expect

	local CFG = { Rate = 10, Burst = 3, KickDrops = 5, KickWindowSeconds = 10, KickMessage = "Too many requests" }

	-- a guard with a test clock and a record of kicks / warnings
	local function make(studio: boolean)
		local clock = { now = 0 }
		local kicked, warned = {}, {}
		local guard = RemoteGuard.new(CFG, {
			now = function()
				return clock.now
			end,
			kick = function(player: any, message: string)
				table.insert(kicked, { player, message })
			end,
			warn = function(text: string)
				table.insert(warned, text)
			end,
			studio = studio,
		})
		return guard, clock, kicked, warned
	end

	local A = { Name = "A", UserId = 1 }
	local B = { Name = "B", UserId = 2 }

	t.test("handle: every handler of the event gets the message, with the player and the arguments", function()
		local guard = make(false)
		local got = {}
		guard:add("Ev", function(player, x, y)
			table.insert(got, { "first", player, x, y })
		end)
		guard:add("Ev", function(player, x)
			table.insert(got, { "second", player, x })
		end)
		guard:handle("Ev", A, 1, 2)
		expect.equal(#got, 2)
		expect.equal(got[1][2], A)
		expect.equal(got[1][3], 1)
		expect.equal(got[1][4], 2)
		expect.equal(got[2][1], "second")
	end)

	t.test("handle: past the limit nothing is handled; one message counts once for all handlers", function()
		local guard = make(false)
		local first, second = 0, 0
		guard:add("Ev", function()
			first += 1
		end)
		guard:add("Ev", function()
			second += 1
		end)
		for _ = 1, 10 do
			guard:handle("Ev", A)
		end
		expect.equal(first, 3) -- Burst
		expect.equal(second, 3)
	end)

	t.test("handle: each player and each event has its own limit", function()
		local guard = make(false)
		local count = {}
		guard:add("Ev", function(player)
			count[player.Name] = (count[player.Name] or 0) + 1
		end)
		guard:add("Other", function(player)
			count["Other" .. player.Name] = (count["Other" .. player.Name] or 0) + 1
		end)
		for _ = 1, 5 do
			guard:handle("Ev", A)
			guard:handle("Ev", B)
			guard:handle("Other", A)
		end
		expect.equal(count.A, 3)
		expect.equal(count.B, 3)
		expect.equal(count.OtherA, 3)
	end)

	t.test("handle: the limit refills with time", function()
		local guard, clock = make(false)
		local n = 0
		guard:add("Ev", function()
			n += 1
		end)
		for _ = 1, 5 do
			guard:handle("Ev", A)
		end
		clock.now = 1 -- 10 tokens back, but at most Burst
		for _ = 1, 5 do
			guard:handle("Ev", A)
		end
		expect.equal(n, 6)
	end)

	t.test("handle: a handler that errors does not stop the others", function()
		local guard = make(false)
		local reached = false
		guard:add("Ev", function()
			error("boom")
		end)
		guard:add("Ev", function()
			reached = true
		end)
		guard:handle("Ev", A)
		expect.truthy(reached)
	end)

	t.test("spam: kicked once after KickDrops refused messages, with the message", function()
		local guard, _, kicked = make(false)
		guard:add("Ev", function() end)
		for _ = 1, 3 + 5 + 10 do
			guard:handle("Ev", A)
		end
		expect.equal(#kicked, 1)
		expect.equal(kicked[1][1], A)
		expect.equal(kicked[1][2], CFG.KickMessage)
	end)

	t.test("spam in Studio: a warning, no kick", function()
		local guard, _, kicked, warned = make(true)
		guard:add("Ev", function() end)
		for _ = 1, 3 + 5 do
			guard:handle("Ev", A)
		end
		expect.equal(#kicked, 0)
		expect.equal(#warned, 1)
		expect.truthy(warned[1]:find("Ev", 1, true) ~= nil)
	end)

	t.test("forget: a player who left starts clean if they come back", function()
		local guard = make(false)
		local n = 0
		guard:add("Ev", function()
			n += 1
		end)
		for _ = 1, 5 do
			guard:handle("Ev", A)
		end
		guard:forget(A)
		guard:handle("Ev", A)
		expect.equal(n, 4)
	end)

	-- every server module listens through the guard: none connects to OnServerEvent itself
	t.test("no server module connects to a RemoteEvent around the guard", function()
		local offenders = {}
		local read = 0
		for _, script in ServerScriptService.Server:GetDescendants() do
			if script:IsA("LuaSourceContainer") and script.Name ~= "RemoteGuard" then
				local ok, source = pcall(function()
					return (script :: any).Source
				end)
				if ok and type(source) == "string" then
					read += 1
				end
				if ok and type(source) == "string" and (source:find("OnServerEvent", 1, true) or source:find("OnServerInvoke", 1, true)) then
					table.insert(offenders, script.Name)
				end
			end
		end
		expect.truthy(read > 20) -- the sources were really read
		expect.equal(table.concat(offenders, ", "), "")
	end)
end
