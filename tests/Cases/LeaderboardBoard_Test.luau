-- Tests for ReplicatedStorage.Shared.LeaderboardBoard: a records board on a lobby wall part (user,
-- 2026-12-07: two boards side by side, ALL TIME and THIS WEEK, top 10, the station panel look).
return function(t)
	local LeaderboardBoard = require(game:GetService("ReplicatedStorage").Shared.LeaderboardBoard)
	local expect = t.expect

	local function part(): Part
		local p = Instance.new("Part")
		p.Size = Vector3.new(14, 18, 1)
		return p
	end

	t.test("build: a SurfaceGui on the part's front with the title and 10 empty rows", function()
		local p = part()
		local ui = LeaderboardBoard.build(p, "ALL TIME", 10)
		expect.truthy(ui.Gui:IsA("SurfaceGui"))
		expect.equal(ui.Gui.Parent, p)
		expect.equal(ui.Gui.Face, Enum.NormalId.Front)
		expect.equal(ui.Title.Text, "ALL TIME")
		expect.equal(#ui.Rows, 10)
		expect.truthy(ui.Empty.Visible) -- nothing loaded yet
		p:Destroy()
	end)

	t.test("draw: rank, avatar, name and km per row; the rest hidden", function()
		local p = part()
		local ui = LeaderboardBoard.build(p, "THIS WEEK", 10)
		LeaderboardBoard.draw(ui, { { Rank = 1, UserId = 11, Km = 1234567 }, { Rank = 2, UserId = 22, Km = 350000 } }, { [11] = "alice" })
		local r1 = ui.Rows[1]
		expect.truthy(r1.Frame.Visible)
		expect.equal(r1.Rank.Text, "#1")
		expect.equal(r1.Name.Text, "alice")
		expect.equal(r1.Distance.Text, "1.23M km")
		expect.equal(r1.Distance.Name, "Distance")
		expect.equal(r1.Avatar.Image, "rbxthumb://type=AvatarHeadShot&id=11&w=150&h=150")
		expect.equal(ui.Rows[2].Name.Text, "Player 22") -- the name not known yet
		expect.equal(ui.Rows[2].Distance.Text, "350,000 km")
		expect.falsy(ui.Rows[3].Frame.Visible)
		expect.falsy(ui.Empty.Visible)
		LeaderboardBoard.draw(ui, {}, {})
		expect.truthy(ui.Empty.Visible)
		expect.falsy(ui.Rows[1].Frame.Visible)
		p:Destroy()
	end)
	t.test("find: the AllTime and Week parts in Workspace.Lobby.Leaderboards; missing ones are nil", function()
		local folder = Instance.new("Folder")
		local a = part()
		a.Name = "AllTime"
		a.Parent = folder
		local found = LeaderboardBoard.find(folder)
		expect.equal(found.AllTime, a)
		expect.equal(found.Week, nil)
		expect.deepEqual(LeaderboardBoard.find(nil), {})
		folder:Destroy()
	end)
end
