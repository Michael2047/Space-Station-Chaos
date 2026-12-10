-- Tests for StarterPlayerScripts.Client.TutorialController: the training panel (step text, NEXT and
-- SKIP on the steps that wait for NEXT) and the glowing arrows on the floor.
return function(t)
	local TutorialController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.TutorialController)
	local expect = t.expect

	local STEPS = {
		{ Id = "Welcome", Text = "Welcome to the training shift!", Until = "Next" },
		{ Id = "Check", Text = "Check the reactor.", Until = "Task:CheckReactor", Target = "ControlRoom.ReactorMonitor" },
	}

	t.test("makeGui builds a hidden panel with the text and both buttons", function()
		local ui = TutorialController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		expect.equal(ui.Next.Text, "NEXT")
		expect.equal(ui.Skip.Text, "SKIP TRAINING")
		ui.Gui:Destroy()
	end)

	t.test("draw shows the step, its number and NEXT/SKIP only when the step waits for NEXT", function()
		local ui = TutorialController.makeGui()
		TutorialController.draw(ui, STEPS, 1)
		expect.truthy(ui.Gui.Enabled)
		expect.equal(ui.Text.Text, "Welcome to the training shift!")
		expect.equal(ui.Step.Text, "TRAINING 1/2")
		expect.truthy(ui.Next.Visible)
		expect.truthy(ui.Skip.Visible)
		expect.truthy(ui.Next.Modal) -- frees the first-person mouse
		TutorialController.draw(ui, STEPS, 2)
		expect.equal(ui.Text.Text, "Check the reactor.")
		-- an action step: the first-person mouse stays locked, so no buttons to click
		expect.falsy(ui.Next.Visible)
		expect.falsy(ui.Skip.Visible)
		ui.Gui:Destroy()
	end)

	t.test("draw of no step hides the panel", function()
		local ui = TutorialController.makeGui()
		TutorialController.draw(ui, STEPS, 1)
		TutorialController.draw(ui, STEPS, nil)
		expect.falsy(ui.Gui.Enabled)
		ui.Gui:Destroy()
	end)

	-- user, 2026-12-07: the panel covered the lower part of the task windows; it hides while one is open
	-- and comes back with the same step when it closes
	t.test("draw hides the panel while a game window is open", function()
		local ui = TutorialController.makeGui()
		TutorialController.draw(ui, STEPS, 1, true)
		expect.falsy(ui.Gui.Enabled)
		TutorialController.draw(ui, STEPS, 1, false)
		expect.truthy(ui.Gui.Enabled)
		expect.equal(ui.Text.Text, "Welcome to the training shift!")
		ui.Gui:Destroy()
	end)

	t.test("the panel sits at the bottom of the screen", function()
		local ui = TutorialController.makeGui()
		expect.truthy(ui.Panel.Position.Y.Scale >= 0.6)
		ui.Gui:Destroy()
	end)

	-- phones (user, 2026-12-09: the panel covered the joystick and the jump button): a narrow panel
	-- with smaller text above the item slots, as tall as its text; tapping its header folds it
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local PHONE = Config.Tutorial.PhonePanel
	local LONG = { Id = "Long", Text = string.rep("Wash it off in a shower: press its button. ", 3), Until = "Washed", Target = "X" }
	local PHONE_STEPS = { STEPS[1], STEPS[2], LONG }

	t.test("on a phone the panel is narrow, its text smaller, above the item slots", function()
		local ui = TutorialController.makeGui(true)
		expect.equal(ui.Panel.Size.X.Offset, PHONE.Width)
		expect.equal(ui.Panel.Position.X.Scale, 0.5)
		expect.equal(ui.Panel.AnchorPoint, Vector2.new(0.5, 1))
		expect.truthy(ui.Text.TextSize < 18 and ui.Text.TextSize >= 14)
		-- its bottom edge clears the phone's item slots (12 px gap + the slot)
		expect.equal(ui.Panel.Position.Y.Scale, 1)
		expect.truthy(-ui.Panel.Position.Y.Offset >= 12 + Config.Inventory.TouchSlotSize)
		expect.truthy(ui.Toggle ~= nil and ui.Toggle:IsA("TextButton"))
		ui.Gui:Destroy()
		-- a computer keeps its panel
		local desk = TutorialController.makeGui()
		expect.equal(desk.Panel.Size.X.Offset, 640)
		expect.equal(desk.Toggle, nil)
		desk.Gui:Destroy()
	end)

	t.test("on a phone the panel is as tall as its text: short text, short panel", function()
		local ui = TutorialController.makeGui(true)
		TutorialController.draw(ui, PHONE_STEPS, 2) -- one short line, no buttons
		local short = ui.Panel.Size.Y.Offset
		expect.truthy(short < 80)
		TutorialController.draw(ui, PHONE_STEPS, 3) -- several lines
		local long = ui.Panel.Size.Y.Offset
		expect.truthy(long > short)
		expect.truthy(ui.Text.Size.Y.Offset >= ui.Text.TextBounds.Y or ui.Text.TextBounds.Y == 0)
		TutorialController.draw(ui, PHONE_STEPS, 1) -- a NEXT step: room for its buttons
		expect.truthy(ui.Next.Visible)
		expect.truthy(ui.Panel.Size.Y.Offset >= ui.Next.Size.Y.Offset + 30)
		ui.Gui:Destroy()
	end)

	t.test("on a phone the header folds the panel to one line; a new step opens it again", function()
		local ui = TutorialController.makeGui(true)
		TutorialController.draw(ui, PHONE_STEPS, 3)
		local open = ui.Panel.Size.Y.Offset
		TutorialController.setCollapsed(ui, true)
		TutorialController.draw(ui, PHONE_STEPS, 3)
		expect.falsy(ui.Text.Visible)
		expect.truthy(ui.Panel.Size.Y.Offset < open)
		expect.truthy(ui.Panel.Size.Y.Offset <= 40)
		expect.truthy(ui.Step.Text:find("TRAINING 3/3", 1, true) ~= nil)
		-- the fold marker: ▲ folded (tap to open upward), ▼ open; both drawn by GothamBold (the
		-- minimap's arrow is ▲; a ▾ showed as an empty box on a phone, 2026-12-09)
		expect.truthy(ui.Step.Text:find("▲", 1, true) ~= nil)
		-- the same step drawn again (every tick) stays folded
		TutorialController.draw(ui, PHONE_STEPS, 3)
		expect.falsy(ui.Text.Visible)
		-- unfolded by hand
		TutorialController.setCollapsed(ui, false)
		TutorialController.draw(ui, PHONE_STEPS, 3)
		expect.truthy(ui.Text.Visible)
		expect.truthy(ui.Step.Text:find("▼", 1, true) ~= nil)
		expect.equal(ui.Panel.Size.Y.Offset, open)
		-- folded, then a new step: open again, so new instructions are never missed
		TutorialController.setCollapsed(ui, true)
		TutorialController.draw(ui, PHONE_STEPS, 2)
		expect.truthy(ui.Text.Visible)
		ui.Gui:Destroy()
	end)

	-- arrows: one glowing part per CFrame, reused when the path changes
	t.test("drawArrows makes one glowing arrow per spot and reuses them", function()
		local folder = Instance.new("Folder")
		local spots = { CFrame.new(0, 0, 0), CFrame.new(0, 0, -2), CFrame.new(0, 0, -4) }
		TutorialController.drawArrows(folder, spots)
		expect.equal(#folder:GetChildren(), 3)
		local first = folder:GetChildren()[1] :: BasePart
		expect.truthy(first.Anchored)
		expect.falsy(first.CanCollide)
		expect.falsy(first.CanQuery)
		expect.falsy(first.CanTouch)
		expect.equal(first.Material, Enum.Material.Neon)
		TutorialController.drawArrows(folder, { CFrame.new(1, 0, 0) })
		expect.equal(#folder:GetChildren(), 1)
		TutorialController.drawArrows(folder, {})
		expect.equal(#folder:GetChildren(), 0)
		folder:Destroy()
	end)

	t.test("drawArrows puts the arrows on their spots", function()
		local folder = Instance.new("Folder")
		TutorialController.drawArrows(folder, { CFrame.new(3, 1, 2) })
		local arrow = folder:GetChildren()[1] :: BasePart
		expect.truthy((arrow.Position - Vector3.new(3, 1, 2)).Magnitude < 0.6)
		folder:Destroy()
	end)

	-- the HUD tour (user, 2026-12-07): a dark see-through layer around the lit HUD part, a yellow
	-- frame round it and a text window with BACK / NEXT next to it

	local TOUR_STEPS = {
		{ Id = "Welcome", Title = "WELCOME", Text = "Hello there", Until = "Next", Areas = {} },
		{ Id = "Tasks", Title = "TODAY'S TASKS", Text = "Your missions", Until = "Next", Areas = { "Tasks" } },
		{ Id = "Check", Text = "Check the reactor.", Until = "Task:CheckReactor", Target = "ControlRoom.ReactorMonitor" },
	}
	local CFG = { TourDim = 0.45, TourPadding = 8, TourGap = 16, TourWidth = 380 }
	local SCREEN = Vector2.new(1000, 600)

	t.test("makeTour builds a hidden tour with a dark layer, a frame and a window with three buttons", function()
		local tour = TutorialController.makeTour(CFG)
		expect.truthy(tour.Gui:IsA("ScreenGui"))
		expect.falsy(tour.Gui.Enabled)
		expect.truthy(tour.Gui.IgnoreGuiInset) -- drawn in whole-screen pixels
		expect.equal(#tour.Dims, 4)
		for _, dim in tour.Dims do
			expect.near(dim.BackgroundTransparency, CFG.TourDim, 1e-4)
		end
		expect.equal(tour.Next.Text, "NEXT")
		expect.equal(tour.Back.Text, "BACK")
		-- no SKIP TRAINING on the tour (user, 2026-12-07)
		expect.equal(tour.Window:FindFirstChild("Skip"), nil)
		expect.truthy(tour.Next.Modal) -- the mouse is free during the tour
		tour.Gui:Destroy()
	end)

	t.test("the tour draws over the HUD and over the training panel", function()
		local tour = TutorialController.makeTour(CFG)
		local ui = TutorialController.makeGui()
		expect.truthy(tour.Gui.DisplayOrder > ui.Gui.DisplayOrder)
		expect.truthy(tour.Gui.DisplayOrder > 15) -- the inventory bar's gui
		tour.Gui:Destroy()
		ui.Gui:Destroy()
	end)

	t.test("drawTour lights up the hole: the dark layer around it, the frame on it, the window beside it", function()
		local tour = TutorialController.makeTour(CFG)
		local hole = { X = 20, Y = 40, W = 200, H = 100 }
		TutorialController.drawTour(tour, SCREEN, hole, TOUR_STEPS[2], 2, 2)
		expect.truthy(tour.Gui.Enabled)
		expect.equal(tour.Title.Text, "TODAY'S TASKS")
		expect.equal(tour.Text.Text, "Your missions")
		expect.equal(tour.Page.Text, "2/2")
		expect.truthy(tour.Frame.Visible)
		expect.equal(tour.Frame.Position.X.Offset, 20)
		expect.equal(tour.Frame.Size.X.Offset, 200)
		local shown = 0
		for _, dim in tour.Dims do
			if dim.Visible then
				shown += 1
			end
		end
		expect.equal(shown, 4) -- above, below, left and right of the hole
		expect.truthy(tour.Window.Position.X.Offset >= 20 + 200) -- right of the hole
		expect.truthy(tour.Back.Visible)
		tour.Gui:Destroy()
	end)

	t.test("drawTour without a hole: everything dark, the window in the middle, no BACK on page 1", function()
		local tour = TutorialController.makeTour(CFG)
		TutorialController.drawTour(tour, SCREEN, nil, TOUR_STEPS[1], 1, 2)
		expect.falsy(tour.Frame.Visible)
		local shown = 0
		for _, dim in tour.Dims do
			if dim.Visible then
				shown += 1
			end
		end
		expect.equal(shown, 1)
		expect.falsy(tour.Back.Visible)
		TutorialController.hideTour(tour)
		expect.falsy(tour.Gui.Enabled)
		tour.Gui:Destroy()
	end)

	-- a page that is its title alone (user, 2026-12-09): no empty text line, a shorter window
	t.test("drawTour of a page without text: the text hidden, the window only title and buttons", function()
		local tour = TutorialController.makeTour(CFG)
		TutorialController.drawTour(tour, SCREEN, nil, TOUR_STEPS[2], 2, 2)
		local withText = tour.Window.Size.Y.Offset
		expect.truthy(tour.Text.Visible)
		local titleOnly = { Id = "Map", Title = "MINIMAP", Text = "", Until = "Next", Areas = {} }
		TutorialController.drawTour(tour, SCREEN, nil, titleOnly :: any, 2, 2)
		expect.falsy(tour.Text.Visible)
		expect.equal(tour.Title.Text, "MINIMAP")
		expect.truthy(tour.Window.Size.Y.Offset < withText)
		expect.equal(tour.Window.Size.Y.Offset, TutorialController.TOUR_TOP + TutorialController.TOUR_BUTTONS + 8)
		tour.Gui:Destroy()
	end)

	t.test("draw of a tour step hides the bottom panel (the tour window shows it)", function()
		local ui = TutorialController.makeGui()
		TutorialController.draw(ui, TOUR_STEPS, 2)
		expect.falsy(ui.Gui.Enabled)
		TutorialController.draw(ui, TOUR_STEPS, 3)
		expect.truthy(ui.Gui.Enabled)
		ui.Gui:Destroy()
	end)

	-- finding the HUD parts: by their TourArea attribute, only visible ones

	local function hud(ignoreInset: boolean)
		local folder = Instance.new("Folder")
		local gui = Instance.new("ScreenGui")
		gui.IgnoreGuiInset = ignoreInset
		gui.Parent = folder
		local a = Instance.new("Frame")
		a:SetAttribute("TourArea", "Tasks")
		a.Parent = gui
		local b = Instance.new("Frame")
		b:SetAttribute("TourArea", "Money")
		b.Visible = false
		b.Parent = gui
		return folder, gui, a, b
	end

	t.test("findAreas returns the visible parts with the wanted TourArea", function()
		local folder, _, a = hud(true)
		local found = TutorialController.findAreas(folder, { "Tasks", "Money", "Nope" })
		expect.equal(#found, 1)
		expect.equal(found[1], a)
		expect.equal(#TutorialController.findAreas(folder, {}), 0)
		folder:Destroy()
	end)

	-- AbsolutePosition counts from under the top bar in every ScreenGui, even one with IgnoreGuiInset
	-- (checked in Studio: the timer drawn at Y=12 reports Y=-46 with a 58 px inset)
	t.test("screenOffset: every gui is moved down by the inset into whole-screen pixels", function()
		local folder, gui, a = hud(false)
		expect.equal(TutorialController.screenOffset(a, Vector2.new(0, 58)), Vector2.new(0, 58))
		gui.IgnoreGuiInset = true
		expect.equal(TutorialController.screenOffset(a, Vector2.new(0, 58)), Vector2.new(0, 58))
		folder:Destroy()
	end)

	-- the mouse arrow (user, 2026-12-07: it was invisible on the tour). The game hides it (first person:
	-- the crosshair dot is the cursor) and Modal only frees the mouse, so the tutorial shows it while a
	-- button of its own is up: the tour window, or NEXT on the bottom panel
	t.test("cursorWanted: on the tour and on a NEXT step, not on an action step", function()
		local ui = TutorialController.makeGui()
		local tour = TutorialController.makeTour(CFG)
		TutorialController.draw(ui, TOUR_STEPS, 3) -- an action step: no buttons
		expect.falsy(TutorialController.cursorWanted(ui, tour))
		TutorialController.drawTour(tour, SCREEN, nil, TOUR_STEPS[1], 1, 2)
		expect.truthy(TutorialController.cursorWanted(ui, tour))
		TutorialController.hideTour(tour)
		TutorialController.draw(ui, STEPS, 1) -- the bottom panel with NEXT
		expect.truthy(TutorialController.cursorWanted(ui, tour))
		TutorialController.draw(ui, STEPS, nil)
		expect.falsy(TutorialController.cursorWanted(ui, tour))
		ui.Gui:Destroy()
		tour.Gui:Destroy()
	end)

	-- the player stands still during the tour: the move keys are swallowed (like the CCTV desk)
	-- (ContextActionService works only in a LocalScript, the tests run on the server: a fake one)
	t.test("setFrozen swallows the move keys and lets them go again", function()
		local bound: { [string]: any } = {}
		local fake = {}
		function fake.BindActionAtPriority(_, name: string, handler: any, _touch: boolean, _priority: number, ...: any)
			bound[name] = { Handler = handler, Keys = { ... } }
		end
		function fake.UnbindAction(_, name: string)
			bound[name] = nil
		end
		TutorialController.setFrozen(true, fake)
		local entry = bound[TutorialController.FREEZE_ACTION]
		expect.truthy(entry ~= nil)
		expect.equal(entry.Handler(), Enum.ContextActionResult.Sink)
		expect.truthy(table.find(entry.Keys, Enum.PlayerActions.CharacterForward) ~= nil)
		expect.truthy(table.find(entry.Keys, Enum.PlayerActions.CharacterJump) ~= nil)
		TutorialController.setFrozen(false, fake)
		expect.equal(bound[TutorialController.FREEZE_ACTION], nil)
	end)

	-- the norms poster: outlined in the world while a step has Look

	t.test("setLook outlines the part at the path and removes it again", function()
		local base = Instance.new("Model")
		local room = Instance.new("Folder")
		room.Name = "ControlRoom"
		room.Parent = base
		local poster = Instance.new("Part")
		poster.Name = "ReactorNormsPoster"
		poster.Parent = room
		local holder = Instance.new("Folder")
		local h = TutorialController.setLook(holder, base, "ControlRoom.ReactorNormsPoster")
		expect.truthy(h ~= nil and h:IsA("Highlight"))
		expect.equal((h :: Highlight).Adornee, poster)
		expect.equal(#holder:GetChildren(), 1)
		TutorialController.setLook(holder, base, "ControlRoom.ReactorNormsPoster") -- same: still one
		expect.equal(#holder:GetChildren(), 1)
		expect.equal(TutorialController.setLook(holder, base, nil), nil)
		expect.equal(#holder:GetChildren(), 0)
		expect.equal(TutorialController.setLook(holder, base, "Nope.Missing"), nil)
		base:Destroy()
		holder:Destroy()
	end)

	-- several objects at once (user, 2026-12-09: the shower head and its button, the box and the lever)
	t.test("setLook outlines every path of a list, and a tagged object made during the game", function()
		local base = Instance.new("Model")
		local room = Instance.new("Folder")
		room.Name = "Room"
		room.Parent = base
		local head = Instance.new("Part")
		head.Name = "Head"
		head.Parent = room
		local button = Instance.new("Part")
		button.Name = "Button"
		button.Parent = room
		local box = Instance.new("Model")
		local holder = Instance.new("Folder")
		local tagged = function(tag: string): Instance?
			return if tag == "Box" then box else nil
		end
		local first = TutorialController.setLook(holder, base, { "Room.Head", "Room.Button", "Tag:Box", "Tag:Nope" }, nil, tagged)
		expect.equal((first :: Highlight).Adornee, head)
		local adornees = {}
		for _, h in holder:GetChildren() do
			adornees[(h :: Highlight).Adornee :: Instance] = true
		end
		expect.equal(#holder:GetChildren(), 3)
		expect.truthy(adornees[head] and adornees[button] and adornees[box])
		-- the same list again: the same highlights, none added
		TutorialController.setLook(holder, base, { "Room.Head", "Room.Button", "Tag:Box" }, nil, tagged)
		expect.equal(#holder:GetChildren(), 3)
		-- a shorter list: the others go
		TutorialController.setLook(holder, base, { "Room.Button" }, nil, tagged)
		expect.equal(#holder:GetChildren(), 1)
		expect.equal((holder:GetChildren()[1] :: Highlight).Adornee, button)
		-- no tag finder: a Tag: look is skipped
		TutorialController.setLook(holder, base, "Tag:Box")
		expect.equal(#holder:GetChildren(), 0)
		base:Destroy()
		box:Destroy()
		holder:Destroy()
	end)

	-- most map objects are an invisible old part with the visible model dressed over it
	-- (Decor.PropModels, no link back): an outline on the invisible part would show nothing

	local function model(name: string, cf: CFrame, size: Vector3, parent: Instance): Model
		local m = Instance.new("Model")
		m.Name = name
		local p = Instance.new("Part")
		p.Size = size
		p.CFrame = cf
		p.Parent = m
		m.PrimaryPart = p
		m.Parent = parent
		return m
	end

	t.test("lookAt: a visible part itself, an invisible one the model dressed over it", function()
		local props = Instance.new("Folder")
		local computer = model("StationComputer", CFrame.new(0, 3, 0), Vector3.new(4, 3.4, 2.6), props)
		model("DeskLamp", CFrame.new(1.8, 4.5, 0), Vector3.new(0.5, 1, 0.5), props) -- small, touching it
		model("Shelf", CFrame.new(40, 3, 0), Vector3.new(4, 4, 4), props) -- far away
		local monitor = Instance.new("Part")
		monitor.Size = Vector3.new(4, 3.4, 2.6)
		monitor.CFrame = CFrame.new(0, 3, 0)
		monitor.Transparency = 1
		expect.equal(TutorialController.lookAt(monitor, props), computer)
		monitor.Transparency = 0 -- a visible part (the poster, the valve wheel): itself
		expect.equal(TutorialController.lookAt(monitor, props), monitor)
		monitor.Transparency = 1
		monitor.CFrame = CFrame.new(-40, 3, 0) -- nothing dressed over it: the part (better than nothing)
		expect.equal(TutorialController.lookAt(monitor, props), monitor)
		expect.equal(TutorialController.lookAt(monitor, nil), monitor)
		local showers = Instance.new("Model") -- a model path: itself
		expect.equal(TutorialController.lookAt(showers, props), showers)
		props:Destroy()
		monitor:Destroy()
	end)

	t.test("setLook outlines the dressed model of an invisible part", function()
		local base = Instance.new("Model")
		local room = Instance.new("Folder")
		room.Name = "ControlRoom"
		room.Parent = base
		local monitor = Instance.new("Part")
		monitor.Name = "ReactorMonitor"
		monitor.Size = Vector3.new(4, 3.4, 2.6)
		monitor.Transparency = 1
		monitor.Parent = room
		local props = Instance.new("Folder")
		local computer = model("StationComputer", monitor.CFrame, monitor.Size, props)
		local holder = Instance.new("Folder")
		local h = TutorialController.setLook(holder, base, "ControlRoom.ReactorMonitor", props)
		expect.equal((h :: Highlight).Adornee, computer)
		base:Destroy()
		props:Destroy()
		holder:Destroy()
	end)
end
