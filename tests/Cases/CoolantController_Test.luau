-- Tests for StarterPlayerScripts.Client.CoolantController: the window with the 3 water containers.
return function(t)
	local CoolantController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.CoolantController)
	local expect = t.expect
	local D = 5

	t.test("makeGui builds a hidden window with a container per level", function()
		local ui = CoolantController.makeGui(3, D)
		expect.falsy(ui.Gui.Enabled)
		expect.equal(#ui.Tubes, 3)
		for _, tube in ui.Tubes do
			expect.truthy(tube.Frame:IsDescendantOf(ui.Window))
			expect.truthy(tube.Water:IsDescendantOf(tube.Frame))
			expect.truthy(tube.Target:IsDescendantOf(tube.Frame))
			expect.truthy(tube.Outline:IsA("UIStroke"))
			expect.falsy(tube.Outline.Enabled) -- only the selected one is outlined
		end
		ui.Gui:Destroy()
	end)

	-- the water comes in whole divisions: a mark between each two
	t.test("each container shows its divisions with Divisions - 1 marks", function()
		local ui = CoolantController.makeGui(3, D)
		for _, tube in ui.Tubes do
			expect.equal(#tube.Marks, D - 1)
			for i, mark in tube.Marks do
				expect.near(mark.Position.Y.Scale, 1 - i / D) -- from the bottom up
			end
		end
		ui.Gui:Destroy()
	end)

	-- the target line must stand out on the water and on the glass
	t.test("the target line is thick, wider than the container and outlined", function()
		local ui = CoolantController.makeGui(3, D)
		local line = ui.Tubes[1].Target
		expect.truthy(line.Size.Y.Offset >= 5)
		expect.truthy(line.Size.X.Offset >= 20) -- sticks out on both sides
		expect.truthy(line:FindFirstChildOfClass("UIStroke") ~= nil)
		expect.truthy(line.ZIndex > ui.Tubes[1].Water.ZIndex)
		for _, mark in ui.Tubes[1].Marks do
			expect.truthy(line.Size.Y.Offset > mark.Size.Y.Offset) -- not mixed up with a mark
		end
		ui.Gui:Destroy()
	end)

	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = CoolantController.makeGui(3, D)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	t.test("the containers stand side by side and do not overlap", function()
		local ui = CoolantController.makeGui(3, D)
		for i = 2, 3 do
			local a, b = ui.Tubes[i - 1].Frame, ui.Tubes[i].Frame
			expect.truthy(b.Position.X.Offset - a.Position.X.Offset >= a.Size.X.Offset)
		end
		ui.Gui:Destroy()
	end)

	t.test("showLevels fills each container by divisions and puts the target line at the target", function()
		local ui = CoolantController.makeGui(3, D)
		CoolantController.showLevels(ui, { 0, 5, 4 }, 3, D)
		expect.near(ui.Tubes[1].Water.Size.Y.Scale, 0)
		expect.near(ui.Tubes[2].Water.Size.Y.Scale, 1)
		expect.near(ui.Tubes[3].Water.Size.Y.Scale, 4 / D)
		for _, tube in ui.Tubes do
			expect.near(tube.Target.Position.Y.Scale, 1 - 3 / D) -- measured from the top
		end
		expect.equal(ui.Tubes[3].Label.Text, "4 / 5")
		ui.Gui:Destroy()
	end)

	t.test("showLevels clamps broken levels", function()
		local ui = CoolantController.makeGui(3, D)
		CoolantController.showLevels(ui, { -1, 9, 0 / 0 }, 3, D)
		expect.near(ui.Tubes[1].Water.Size.Y.Scale, 0)
		expect.near(ui.Tubes[2].Water.Size.Y.Scale, 1)
		expect.near(ui.Tubes[3].Water.Size.Y.Scale, 0)
		ui.Gui:Destroy()
	end)

	-- The selected container is outlined and lifted a little; back down after the pour.
	t.test("setLifted outlines and lifts a container, and puts it back", function()
		local ui = CoolantController.makeGui(3, D)
		local tube = ui.Tubes[2]
		local restY = tube.Frame.Position.Y.Offset
		CoolantController.setLifted(ui, 2, true)
		expect.truthy(tube.Outline.Enabled)
		expect.truthy(tube.Frame.Position.Y.Offset < restY) -- up on screen
		expect.falsy(ui.Tubes[1].Outline.Enabled)
		CoolantController.setLifted(ui, 2, false)
		expect.falsy(tube.Outline.Enabled)
		expect.equal(tube.Frame.Position.Y.Offset, restY)
		ui.Gui:Destroy()
	end)

	-- click 1: pick the first; click 2 on another: pour; click the picked one again: let it go
	t.test("pick: first click selects, a click on another pours, the same one again lets go", function()
		expect.deepEqual({ CoolantController.pick(nil, 2) }, { "Select", 2 })
		expect.deepEqual({ CoolantController.pick(2, 3) }, { "Pour", nil })
		expect.deepEqual({ CoolantController.pick(2, 2) }, { "Cancel", nil })
	end)

	t.test("isPress for a mouse press and a touch only", function()
		expect.truthy(CoolantController.isPress(Enum.UserInputType.MouseButton1))
		expect.truthy(CoolantController.isPress(Enum.UserInputType.Touch))
		expect.falsy(CoolantController.isPress(Enum.UserInputType.MouseButton2))
		expect.falsy(CoolantController.isPress(Enum.UserInputType.Keyboard))
	end)

	-- the line under each container turns green once that container holds the target amount
	t.test("lineColor: green at the target, yellow otherwise", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		expect.equal(CoolantController.lineColor(3, 3), Palette.StatusGreen)
		expect.equal(CoolantController.lineColor(2, 3), Palette.HazardYellow)
		expect.equal(CoolantController.lineColor(4, 3), Palette.HazardYellow)
		expect.equal(CoolantController.lineColor(0 / 0, 3), Palette.HazardYellow)
		expect.equal(CoolantController.lineColor(nil :: any, 3), Palette.HazardYellow)
	end)

	t.test("showLevels paints each target line by its own container", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = CoolantController.makeGui(3, D)
		CoolantController.showLevels(ui, { 3, 1, 5 }, 3, D)
		expect.equal(ui.Tubes[1].Target.BackgroundColor3, Palette.StatusGreen)
		expect.equal(ui.Tubes[2].Target.BackgroundColor3, Palette.HazardYellow)
		expect.equal(ui.Tubes[3].Target.BackgroundColor3, Palette.HazardYellow)
		CoolantController.showLevels(ui, { 3, 3, 3 }, 3, D)
		for _, tube in ui.Tubes do
			expect.equal(tube.Target.BackgroundColor3, Palette.StatusGreen)
		end
		ui.Gui:Destroy()
	end)

	-- each container: a metal cap with a neck on top, the glass, a metal foot under it
	t.test("a container has a cap above the glass and a base below it", function()
		local ui = CoolantController.makeGui(3, D)
		for _, tube in ui.Tubes do
			local cap = tube.Frame:FindFirstChild("Cap") :: Frame
			local glass = tube.Frame:FindFirstChild("Glass") :: Frame
			local base = tube.Frame:FindFirstChild("Base") :: Frame
			expect.truthy(cap and glass and base)
			expect.truthy(tube.Water:IsDescendantOf(glass))
			expect.truthy(tube.Target:IsDescendantOf(glass))
			expect.truthy(cap.Position.Y.Offset + cap.Size.Y.Offset <= glass.Position.Y.Offset + 4)
			expect.truthy(base.Position.Y.Offset >= glass.Position.Y.Offset + glass.Size.Y.Offset - 4)
			expect.truthy(base.Position.Y.Offset + base.Size.Y.Offset <= tube.Frame.Size.Y.Offset)
		end
		ui.Gui:Destroy()
	end)

	-- the station behind the containers: pipes, a valve, the rusty console they stand on
	t.test("the play area has a backdrop of pipes, a valve and a console under the containers", function()
		local ui = CoolantController.makeGui(3, D)
		local area = ui.Window:FindFirstChild("Screen") :: Frame
		local backdrop = area:FindFirstChild("Backdrop") :: Frame
		expect.truthy(backdrop ~= nil)
		expect.truthy(backdrop:FindFirstChild("Pipes") ~= nil)
		expect.truthy(backdrop:FindFirstChild("Valve", true) ~= nil)
		local console = backdrop:FindFirstChild("Console") :: Frame
		expect.truthy(console ~= nil)
		-- in window pixels: the console top is between the glass and the bottom of the containers
		local consoleTop = area.Position.Y.Offset + console.Position.Y.Offset
		local tube = ui.Tubes[1].Frame
		expect.truthy(consoleTop > tube.Position.Y.Offset + tube.Size.Y.Offset / 2)
		expect.truthy(consoleTop < tube.Position.Y.Offset + tube.Size.Y.Offset)
		-- a dark socket in the console under each container (seen when one flies off to pour)
		expect.equal(#console:FindFirstChild("Sockets"):GetChildren(), 3)
		-- scenery never takes the clicks meant for the containers
		for _, d in backdrop:GetDescendants() do
			if d:IsA("GuiObject") then
				expect.falsy(d.Active)
			end
		end
		-- the containers and their labels are drawn over the backdrop
		expect.truthy(tube.ZIndex > area.ZIndex)
		expect.truthy(ui.Tubes[1].Label.ZIndex > area.ZIndex)
		ui.Gui:Destroy()
	end)

	-- the labels stay on the console while a container flies off to pour
	t.test("the level labels belong to the window, not to the moving containers", function()
		local ui = CoolantController.makeGui(3, D)
		for _, tube in ui.Tubes do
			expect.falsy(tube.Label:IsDescendantOf(tube.Frame))
			expect.truthy(tube.Label:IsDescendantOf(ui.Window))
		end
		ui.Gui:Destroy()
	end)

	-- where the poured container goes: tilted toward the other one, its mouth just above the
	-- other one's opening so the stream falls inside
	t.test("pourPose tilts toward the target with the mouth over its opening", function()
		local height = 220
		local function mouth(center: Vector2, rotation: number): Vector2
			local r = math.rad(rotation)
			return center + Vector2.new(height / 2 * math.sin(r), -height / 2 * math.cos(r))
		end
		-- left to right: tilts clockwise (positive)
		local center, rotation = CoolantController.pourPose(100, 300, 120, height)
		expect.truthy(rotation > 30 and rotation < 90)
		local m = mouth(center, rotation)
		expect.truthy(math.abs(m.X - 300) < 30) -- over the opening
		expect.truthy(m.Y < 120 and m.Y > 120 - 50) -- just above it
		expect.truthy(center.X < 300) -- the body stays on the side it came from
		-- right to left: the mirror image
		local center2, rotation2 = CoolantController.pourPose(500, 300, 120, height)
		expect.near(rotation2, -rotation)
		local m2 = mouth(center2, rotation2)
		expect.near(m2.X - 300, -(m.X - 300), 1e-4)
		expect.near(m2.Y, m.Y, 1e-4)
		expect.truthy(center2.X > 300)
	end)

	t.test("animatePour flies, pours, comes back and calls done", function()
		local ui = CoolantController.makeGui(3, D)
		CoolantController.showLevels(ui, { 5, 0, 4 }, 3, D)
		local source = ui.Tubes[1].Frame
		local restPos = source.Position
		local restZ = source.ZIndex
		local finished = false
		CoolantController.animatePour(ui, 1, 2, 5, 0, D, { FlySeconds = 0.02, PourSeconds = 0.03, ReturnSeconds = 0.02 }, function()
			finished = true
		end)
		local waited = 0
		while not finished and waited < 2 do
			waited += task.wait()
		end
		expect.truthy(finished)
		expect.equal(source.Position, restPos)
		expect.near(source.Rotation, 0)
		expect.equal(source.ZIndex, restZ)
		expect.falsy(ui.Stream.Visible)
		expect.falsy(ui.Tubes[1].Outline.Enabled)
		expect.falsy(ui.Tubes[2].Outline.Enabled)
		-- the water moved one division
		expect.near(ui.Tubes[1].Water.Size.Y.Scale, 4 / D)
		expect.near(ui.Tubes[2].Water.Size.Y.Scale, 1 / D)
		-- no splash drops left behind
		expect.equal(#ui.Window:FindFirstChild("Splash"):GetChildren(), 0)
		ui.Gui:Destroy()
	end)

	-- closing or reopening the window mid-pour: everything back at once, the old pour never finishes
	t.test("stopPour puts a pour in progress back and done is never called", function()
		local ui = CoolantController.makeGui(3, D)
		CoolantController.showLevels(ui, { 5, 0, 4 }, 3, D)
		local source = ui.Tubes[3].Frame
		local restPos = source.Position
		local called = false
		CoolantController.animatePour(ui, 3, 2, 4, 0, D, { FlySeconds = 0.05, PourSeconds = 0.3, ReturnSeconds = 0.05 }, function()
			called = true
		end)
		task.wait(0.12) -- in the middle of the pour
		CoolantController.stopPour(ui)
		expect.equal(source.Position, restPos)
		expect.near(source.Rotation, 0)
		expect.falsy(ui.Stream.Visible)
		expect.falsy(ui.Tubes[3].Outline.Enabled)
		expect.equal(#ui.Splash:GetChildren(), 0)
		task.wait(0.5)
		expect.falsy(called)
		expect.equal(source.Position, restPos) -- the stopped pour moved nothing afterwards
		ui.Gui:Destroy()
	end)

	t.test("animatePour ignores containers that do not exist", function()
		local ui = CoolantController.makeGui(3, D)
		local called = false
		CoolantController.animatePour(ui, 1, 9, 5, 0, D, { FlySeconds = 0.01, PourSeconds = 0.01, ReturnSeconds = 0.01 }, function()
			called = true
		end)
		expect.truthy(called) -- done at once, nothing to show
		expect.falsy(ui.Stream.Visible)
		ui.Gui:Destroy()
	end)

	t.test("the window has the station panel look (PanelKit)", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = CoolantController.makeGui(3, 5)
		local window = ui.Close.Parent :: Frame
		expect.equal(ui.Gui.Name, "CoolantGui")
		expect.equal(window.BackgroundColor3, Palette.Graphite)
		expect.truthy(window:FindFirstChild("HazardStripe") ~= nil)
		expect.equal(ui.Close.BackgroundColor3, Palette.AlarmRed)
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)
end
