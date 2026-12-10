-- Stage 2 (user, 2026-12-10): texts players read no longer use the old station game's words.
-- Reactor -> Engine, Day -> Cycle, Shift -> Mission, Power Money -> Credits (CR), fuel rod -> fuel cell,
-- the fuels Hydrogen / Deuterium / Antimatter. Only what players see changes: module names, Config keys,
-- item ids (FuelRod, U235...), map part names and DataStore keys keep the old words.
--
-- The guard reads the source of every game script and checks its string literals. A literal counts as
-- a text players read when it has a space or a line break, is a piece of a sentence (a leading or
-- trailing space: "Day " .. n) or is an upper-case word ("PM"). Ids like "FuelRod" or "ReactorRoom"
-- and log lines ("[Day] ...") are left out.
return function(t)
	local expect = t.expect

	-- every string literal of Luau source (comments skipped): { { line, text } }
	local function stringsOf(src: string): { { any } }
		local out = {}
		local i, n, line = 1, #src, 1
		while i <= n do
			local j = string.find(src, "[\n%-%[\"'`]", i)
			if j == nil then
				break
			end
			i = j
			local c = string.sub(src, i, i)
			if c == "\n" then
				line += 1
				i += 1
			elseif c == "-" then
				if string.sub(src, i, i + 1) == "--" then
					local eq = string.match(src, "^%-%-%[(=*)%[", i)
					local stop
					if eq then
						local close = "]" .. eq .. "]"
						local e = string.find(src, close, i, true)
						stop = if e then e + #close else n + 1
					else
						stop = string.find(src, "\n", i, true) or n + 1
					end
					line += select(2, string.gsub(string.sub(src, i, stop - 1), "\n", ""))
					i = stop
				else
					i += 1
				end
			elseif c == "[" then
				local eq = string.match(src, "^%[(=*)%[", i)
				if eq then
					local open, close = 2 + #eq, "]" .. eq .. "]"
					local e = string.find(src, close, i + open, true) or n + 1
					table.insert(out, { line, string.sub(src, i + open, e - 1) })
					line += select(2, string.gsub(string.sub(src, i, e), "\n", ""))
					i = e + #close
				else
					i += 1
				end
			else
				local k = i + 1
				local buf = {}
				while k <= n do
					local d = string.sub(src, k, k)
					if d == c or d == "\n" then
						break
					end
					if d == "\\" then
						table.insert(buf, string.sub(src, k, k + 1))
						k += 2
					else
						table.insert(buf, d)
						k += 1
					end
				end
				table.insert(out, { line, table.concat(buf) })
				i = k + 1
			end
		end
		return out
	end

	local function isPlayerText(s: string): boolean
		if string.match(s, "^%s*%[") then
			return false -- a log line: "[Day] no beds found ..."
		end
		local trimmed = string.match(s, "^%s*(.-)%s*$") :: string
		if string.find(trimmed, " ", 1, true) or string.find(s, "\\n", 1, true) or string.find(s, "\n", 1, true) or trimmed ~= s then
			return true
		end
		return #s > 1 and string.upper(s) == s and string.lower(s) ~= s -- "PM", "REACTOR"
	end

	local OLD = {
		"reactor",
		"power money",
		"%f[%w]pm%f[%W]",
		"%f[%w]rods?%f[%W]",
		"%f[%w]shifts?%f[%W]",
		"%f[%w]days?%f[%W]",
		"uranium",
		"plutonium",
		"u%-23[58]",
		"pu%-239",
		"station",
		"%f[%w]night%f[%W]",
		"tonight",
		-- space names for the systems and things (user, 2026-12-10)
		"server",
		"ventilation",
		"wooden",
		"lake",
		"%f[%w]sell%f[%W]",
		"%f[%w]sold%f[%W]",
		"sale pad",
	}

	local function oldWordIn(s: string): string?
		local low = string.gsub(string.lower(s), "space station chaos", "") -- the game's own title
		for _, pattern in OLD do
			local found = string.match(low, pattern)
			if found then
				return found
			end
		end
		return nil
	end

	-- "<line>: <text>" for every player text with an old word
	local function oldTexts(src: string): { string }
		local hits = {}
		for _, entry in stringsOf(src) do
			local text = entry[2]
			if isPlayerText(text) and oldWordIn(text) then
				table.insert(hits, entry[1] .. ": " .. text)
			end
		end
		return hits
	end

	-- the scanner itself

	t.test("stringsOf: string literals with their lines, comments skipped", function()
		local src = 'local a = "Day " .. n -- the day ends\n--[[ a "Reactor" note ]]\nlocal b = \'FuelRod\'\nlocal c = [[two\nlines]]\nlocal d = `x {y}`'
		local found = stringsOf(src)
		expect.equal(#found, 4)
		expect.deepEqual(found[1], { 1, "Day " })
		expect.deepEqual(found[2], { 3, "FuelRod" })
		expect.deepEqual(found[3], { 4, "two\nlines" })
		expect.deepEqual(found[4], { 6, "x {y}" })
	end)

	t.test("stringsOf: escaped quotes stay inside the literal", function()
		local found = stringsOf('x = "say \\"hi\\" now"')
		expect.equal(#found, 1)
		expect.equal(found[1][2], 'say \\"hi\\" now')
	end)

	t.test("isPlayerText: sentences, sentence pieces and upper-case words; not ids or logs", function()
		expect.truthy(isPlayerText("Not enough Power Money"))
		expect.truthy(isPlayerText("Day "))
		expect.truthy(isPlayerText(" Power Money"))
		expect.truthy(isPlayerText("PM"))
		expect.truthy(isPlayerText("DAYS SURVIVED\\n"))
		expect.falsy(isPlayerText("FuelRod"))
		expect.falsy(isPlayerText("Reactor"))
		expect.falsy(isPlayerText("Bridge.ReactorNormsPoster"))
		expect.falsy(isPlayerText("[Day] no beds found in CrewQuarters.Props"))
		expect.falsy(isPlayerText("U"))
	end)

	t.test("oldWordIn: whole old words, not parts of other words", function()
		expect.equal(oldWordIn("REACTOR CRITICAL"), "reactor")
		expect.equal(oldWordIn("Day %d: %s!"), "day")
		expect.equal(oldWordIn("Coffee machine (%d PM)"), "pm")
		expect.equal(oldWordIn("Remove spent rod"), "rod")
		expect.equal(oldWordIn("This cycle: +%s - fines"), nil)
		expect.equal(oldWordIn("The engine is checked today"), nil) -- "today" is not "day"
		expect.equal(oldWordIn("Welcome to Space Station Chaos"), nil) -- the game's title
		expect.equal(oldWordIn("Fuel cells burn out"), nil)
		expect.equal(oldWordIn("Fix server wiring"), "server")
		expect.equal(oldWordIn("Sold Sealed waste box for 30"), "sold")
		expect.equal(oldWordIn("Jettison sealed waste"), nil)
		expect.equal(oldWordIn("Air recycler fixed by Bob"), nil)
	end)

	t.test("oldTexts: lists the lines of old player texts only", function()
		local src = 'local a = "Not enough Power Money"\nlocal id = "FuelRod"\nwarn("[Reactor] no slots")\nlocal b = "Not enough Credits"'
		expect.deepEqual(oldTexts(src), { "1: Not enough Power Money" })
	end)

	-- the guard

	t.test("no text players read uses the old station game's words", function()
		local roots: { Instance } = {}
		local function add(parent: Instance?, name: string)
			local child = parent and parent:FindFirstChild(name)
			if child then
				table.insert(roots, child)
			end
		end
		add(game:GetService("ReplicatedStorage"), "Shared")
		add(game:GetService("ServerScriptService"), "Server")
		local starterPlayer = game:GetService("StarterPlayer")
		add(starterPlayer, "StarterPlayerScripts")
		add(starterPlayer, "StarterCharacterScripts")
		expect.truthy(#roots >= 3)

		local hits, scanned = {}, 0
		for _, root in roots do
			local scripts = root:GetDescendants()
			table.insert(scripts, root)
			for _, s in scripts do
				if s:IsA("LuaSourceContainer") then
					local ok, src = pcall(function()
						return (s :: any).Source
					end)
					if not ok then
						-- Source needs plugin rights (the command bar or Studio MCP run the tests)
						print("[PlayerTexts_Test] skipped: script source is not readable here")
						return
					end
					scanned += 1
					for _, hit in oldTexts(src) do
						table.insert(hits, s:GetFullName() .. ":" .. hit)
					end
				end
			end
		end
		expect.truthy(scanned > 50)
		if #hits > 0 then
			local shown = {}
			for i = 1, math.min(#hits, 20) do
				shown[i] = hits[i]
			end
			error(string.format("%d old texts:\n%s", #hits, table.concat(shown, "\n")))
		end
	end)
end
