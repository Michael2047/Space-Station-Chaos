-- Tests for ReplicatedStorage.Remotes in the real place. Two remotes with the same name break the
-- game quietly: the server and the client may each pick a different one, so their messages never
-- arrive (this once broke the personal lockers, the coolant and server repair windows).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local expect = t.expect

	t.test("every remote name appears only once", function()
		local seen, duplicates = {}, {}
		for _, remote in ReplicatedStorage.Remotes:GetChildren() do
			if seen[remote.Name] then
				table.insert(duplicates, remote.Name)
			end
			seen[remote.Name] = true
		end
		table.sort(duplicates)
		expect.equal(table.concat(duplicates, ", "), "")
	end)

	t.test("the remotes the inventory uses exist", function()
		for _, name in { "InventoryEvent", "CarryEvent", "Notice", "LockerEvent" } do
			local remote = ReplicatedStorage.Remotes:FindFirstChild(name)
			expect.truthy(remote ~= nil and remote:IsA("RemoteEvent"))
		end
	end)

	t.test("the darts remote exists", function()
		local remote = ReplicatedStorage.Remotes:FindFirstChild("DartsEvent")
		expect.truthy(remote ~= nil and remote:IsA("RemoteEvent"))
	end)

	t.test("the diagnostics computer remote exists", function()
		local remote = ReplicatedStorage.Remotes:FindFirstChild("DiagnosticsEvent")
		expect.truthy(remote ~= nil and remote:IsA("RemoteEvent"))
	end)

	t.test("the reactor panel remote exists", function()
		local remote = ReplicatedStorage.Remotes:FindFirstChild("ReactorTerminalEvent")
		expect.truthy(remote ~= nil and remote:IsA("RemoteEvent"))
	end)
end
