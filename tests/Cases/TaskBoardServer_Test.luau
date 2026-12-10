-- Tests for ServerScriptService.Server.TaskBoardServer: drawing the day's task notes on the
-- kitchenette corkboard (a SurfaceGui on its front face).
return function(t)
	local TaskBoardServer = require(game:GetService("ServerScriptService").Server.TaskBoardServer)
	local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
	local expect = t.expect

	local function board(): (Part, SurfaceGui)
		local part = Instance.new("Part")
		part.Size = Vector3.new(8, 5, 0.3)
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Back
		gui.Parent = part
		local old = Instance.new("TextLabel") -- the plain text label of the old board
		old.Text = "DAILY TASKS"
		old.Parent = gui
		return part, gui
	end

	local function notesOf(gui: SurfaceGui): { Frame }
		local list = {}
		local folder = gui:FindFirstChild("Notes")
		for _, child in if folder then folder:GetChildren() else {} do
			if child:IsA("Frame") and child.Name:match("^Note%d+$") then
				table.insert(list, child)
			end
		end
		table.sort(list, function(a, b)
			return tonumber(a.Name:sub(5)) < tonumber(b.Name:sub(5))
		end)
		return list
	end

	local function textIn(frame: Instance, name: string): string?
		local label = frame:FindFirstChild(name, true)
		return if label and label:IsA("TextLabel") then label.Text else nil
	end

	local TASKS = {
		{ Id = "Cams", Title = "Inspect all cameras", Mandatory = false, Done = false },
		{ Id = "Quota", Title = "Produce the energy quota", Mandatory = true, Done = false },
		{ Id = "Check", Title = "Check the reactor", Mandatory = true, Done = true, DoneBy = "Alice" },
	}

	-- setup: the board's SurfaceGui, ready for notes

	t.test("setup keeps the board's face, removes the old text label and sizes the canvas to the part", function()
		local part, gui = board()
		local same = TaskBoardServer.setup(part)
		expect.equal(same, gui)
		expect.equal(gui.Face, Enum.NormalId.Back)
		expect.equal(gui:FindFirstChildOfClass("TextLabel"), nil)
		expect.equal(gui.SizingMode, Enum.SurfaceGuiSizingMode.PixelsPerStud)
		part:Destroy()
	end)

	t.test("setup makes a SurfaceGui on the front when the board has none", function()
		local part = Instance.new("Part")
		local gui = TaskBoardServer.setup(part)
		expect.equal(gui.Parent, part)
		expect.equal(gui.Face, Enum.NormalId.Front)
		expect.equal(TaskBoardServer.setup(part), gui)
		part:Destroy()
	end)

	-- draw: header + one note per task

	t.test("draw shows the day in the header", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 4, TASKS)
		expect.equal(textIn(gui, "HeaderText"), "CYCLE 4 TASKS")
		part:Destroy()
	end)

	t.test("draw pins one note per task, mandatory first", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, TASKS)
		local notes = notesOf(gui)
		expect.equal(#notes, 3)
		expect.equal(textIn(notes[1], "Title"), "Produce the energy quota")
		expect.equal(textIn(notes[2], "Title"), "Check the reactor")
		expect.equal(textIn(notes[3], "Title"), "Inspect all cameras")
		for _, note in notes do
			expect.truthy(note:FindFirstChild("Pin") ~= nil)
			expect.truthy(note.Rotation ~= 0)
		end
		part:Destroy()
	end)

	t.test("draw colours mandatory notes yellow and optional ones cream", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, TASKS)
		local notes = notesOf(gui)
		expect.equal(notes[1].BackgroundColor3, TaskBoardServer.MANDATORY_COLOR)
		expect.equal(notes[3].BackgroundColor3, Palette.PaperCream)
		part:Destroy()
	end)

	t.test("draw stamps DONE with the player's name on finished tasks only", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, TASKS)
		local notes = notesOf(gui)
		local stamp = notes[2]:FindFirstChild("Stamp") :: GuiObject
		expect.truthy(stamp.Visible)
		expect.equal(textIn(stamp, "StampText"), "DONE")
		expect.equal(textIn(notes[2], "DoneBy"), "Alice")
		expect.falsy((notes[1]:FindFirstChild("Stamp") :: GuiObject).Visible)
		part:Destroy()
	end)

	t.test("draw shows a task's progress under its title", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, TASKS, { Quota = "12.3 / 35.0 GJ" })
		local notes = notesOf(gui)
		expect.equal(textIn(notes[1], "Progress"), "12.3 / 35.0 GJ")
		expect.falsy((notes[2]:FindFirstChild("Progress", true) :: GuiObject).Visible)
		part:Destroy()
	end)

	-- Redrawing (the quota progress changes every few seconds) updates the same notes in place.
	t.test("draw again reuses the notes and removes ones no longer needed", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, TASKS)
		local first = notesOf(gui)[1]
		TaskBoardServer.draw(gui, 1, TASKS, { Quota = "20.0 / 35.0 GJ" })
		expect.equal(notesOf(gui)[1], first)
		expect.equal(textIn(first, "Progress"), "20.0 / 35.0 GJ")
		TaskBoardServer.draw(gui, 2, { TASKS[2] })
		expect.equal(#notesOf(gui), 1)
		part:Destroy()
	end)

	t.test("draw a task finished later turns its stamp on", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		local tasks = { { Id = "A", Title = "A", Mandatory = true, Done = false } }
		TaskBoardServer.draw(gui, 1, tasks)
		tasks[1].Done, tasks[1].DoneBy = true, "Bob"
		TaskBoardServer.draw(gui, 1, tasks)
		local note = notesOf(gui)[1]
		expect.truthy((note:FindFirstChild("Stamp") :: GuiObject).Visible)
		expect.equal(textIn(note, "DoneBy"), "Bob")
		part:Destroy()
	end)

	-- Player names are shown as plain text: markup in a name must not be read as RichText.
	t.test("draw shows a player name with markup as plain text", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, { { Id = "A", Title = "T", Mandatory = true, Done = true, DoneBy = "<b>x&y" } })
		local label = notesOf(gui)[1]:FindFirstChild("DoneBy", true) :: TextLabel
		expect.equal(label.Text, "<b>x&y")
		expect.falsy(label.RichText)
		part:Destroy()
	end)

	t.test("draw an empty day leaves no notes and a hint", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		TaskBoardServer.draw(gui, 1, {})
		expect.equal(#notesOf(gui), 0)
		expect.equal(textIn(gui, "Empty"), "No tasks today")
		part:Destroy()
	end)

	-- the notes stay on the cork, inside the frame of the board

	t.test("every note lies inside the cork area", function()
		local part, gui = board()
		TaskBoardServer.setup(part)
		local many = {}
		for i = 1, 8 do
			table.insert(many, { Id = "T" .. i, Title = "Task " .. i, Mandatory = i <= 3, Done = false })
		end
		TaskBoardServer.draw(gui, 1, many)
		local m = TaskBoardServer.MARGIN
		for _, note in notesOf(gui) do
			local p, s = note.Position, note.Size
			expect.truthy(p.X.Scale - s.X.Scale / 2 >= m.X - 1e-6 and p.X.Scale + s.X.Scale / 2 <= 1 - m.X + 1e-6)
			expect.truthy(p.Y.Scale - s.Y.Scale / 2 >= m.Y - 1e-6 and p.Y.Scale + s.Y.Scale / 2 <= 1 - m.Y + 1e-6)
		end
		part:Destroy()
	end)

	-- the real map

	t.test("the kitchenette corkboard shows today's notes", function()
		local cork = workspace.Ship.Rooms.Galley.Props.Corkboard
		local gui = cork:FindFirstChildOfClass("SurfaceGui")
		expect.truthy(gui ~= nil)
		expect.truthy(textIn(gui, "HeaderText") ~= nil)
		expect.truthy(#notesOf(gui) >= 1)
	end)
end
