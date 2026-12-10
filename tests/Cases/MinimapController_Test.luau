-- Tests for StarterPlayerScripts.Client.MinimapController: the round minimap in the bottom-left
-- corner (top-right on phones) with a still arrow in the middle.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local MinimapController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.MinimapController)
	local expect = t.expect
	local cfg = Config.Minimap

	local LAYOUT = {
		Levels = {
			{ Floors = { { X = 0, Z = 0, W = 20, H = 10, R = 0 }, { X = 30, Z = 0, W = 5, H = 5, R = 45 } }, Walls = { { X = 10, Z = 0, W = 1, H = 10, R = 0 } } },
			{ Floors = { { X = 0, Z = 0, W = 30, H = 30, R = 0 } }, Walls = {} },
		},
		Rooms = { { Label = "Kitchen", X = 5, Z = 5, Level = 1 }, { Label = "Basement", X = 0, Z = 0, Level = 2 } },
		Targets = {},
		Incidents = {},
	}

	t.test("on a computer the minimap is a round porthole in the bottom-left corner", function()
		local ui = MinimapController.makeGui(false)
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.ResetOnSpawn)
		-- markers and room names (ZIndex 1..3 inside the map) must draw over the map, not under it
		expect.equal(ui.Gui.ZIndexBehavior, Enum.ZIndexBehavior.Sibling)
		expect.equal(ui.Frame.AnchorPoint, Vector2.new(0, 1))
		expect.equal(ui.Frame.Position.X.Scale, 0)
		expect.equal(ui.Frame.Position.Y.Scale, 1)
		-- a ViewportFrame with a round corner clips the plan to the circle on every device
		-- (a CanvasGroup does not clip where it falls back, e.g. in Studio)
		expect.truthy(ui.Map:IsA("ViewportFrame"))
		expect.truthy(ui.Map:IsDescendantOf(ui.Frame))
		expect.equal(ui.Map.CurrentCamera, ui.Camera)
		expect.equal(ui.Map.Size, UDim2.fromOffset(cfg.Size, cfg.Size))
		expect.equal((ui.Map:FindFirstChildOfClass("UICorner") :: UICorner).CornerRadius, UDim.new(0.5, 0))
		ui.Gui:Destroy()
	end)

	t.test("a steel rim with 12 ticks goes round the map", function()
		local ui = MinimapController.makeGui(false)
		expect.equal(ui.Rim.Size, UDim2.fromOffset(cfg.Size + 2 * cfg.RimWidth, cfg.Size + 2 * cfg.RimWidth))
		expect.equal((ui.Rim:FindFirstChildOfClass("UICorner") :: UICorner).CornerRadius, UDim.new(0.5, 0))
		local ticks = 0
		for _, child in ui.Rim:GetChildren() do
			if child.Name == "Tick" then
				ticks += 1
			end
		end
		expect.equal(ticks, 12)
		expect.truthy(ui.Map.ZIndex > ui.Rim.ZIndex or ui.Map:IsDescendantOf(ui.Rim))
		ui.Gui:Destroy()
	end)

	t.test("a yellow status plate sits on the rim's bottom edge with the level and the state", function()
		local ui = MinimapController.makeGui(false)
		expect.truthy(ui.Plate:IsDescendantOf(ui.Frame))
		-- centred on the rim's bottom edge, drawn over it
		expect.equal(ui.Plate.AnchorPoint, Vector2.new(0.5, 0.5))
		expect.equal(ui.Plate.Position.Y.Offset, ui.Rim.Position.Y.Offset + ui.Rim.Size.Y.Offset)
		expect.truthy(ui.Plate.ZIndex > ui.Rim.ZIndex)
		-- the whole minimap is only half a plate taller than the rim
		expect.equal(ui.Frame.Size.Y.Offset, ui.Rim.Size.Y.Offset + math.ceil(cfg.StatusHeight / 2))
		expect.truthy(ui.LevelText:IsDescendantOf(ui.Plate))
		expect.truthy(ui.StatusText:IsDescendantOf(ui.Plate))
		ui.Gui:Destroy()
	end)

	-- bug: in the basement "MAP · BASEMENT" and "ALL SYSTEMS OK" drew over each other
	t.test("the plate is wide enough for the longest level name and the longest state side by side", function()
		local Minimap = require(game:GetService("ReplicatedStorage").Shared.Minimap)
		local TextService = game:GetService("TextService")
		local function textWidth(label: TextLabel, text: string): number
			return TextService:GetTextSize(text, label.TextSize, label.Font, Vector2.new(1e4, 1e4)).X
		end
		for _, touch in { false } do -- a phone has no plate (user, 2026-12-09)
			local ui = MinimapController.makeGui(touch)
			local longestLevel = 0
			for index in cfg.Levels do
				longestLevel = math.max(longestLevel, textWidth(ui.LevelText, Minimap.levelText(index, cfg.Levels)))
			end
			local longestState = math.max(
				textWidth(ui.StatusText, Minimap.statusText(0)),
				textWidth(ui.StatusText, "▲ " .. Minimap.statusText(99))
			)
			local screen = ui.LevelText.Parent :: Frame
			local padding = screen:FindFirstChildOfClass("UIPadding") :: UIPadding
			local textRoom = ui.Plate.Size.X.Offset + screen.Size.X.Offset - padding.PaddingLeft.Offset - padding.PaddingRight.Offset
			expect.truthy(textRoom >= longestLevel + longestState + 8)
			-- the whole minimap is as wide as the plate, so the plate does not stick out of its corner
			expect.truthy(ui.Frame.Size.X.Offset >= ui.Plate.Size.X.Offset)
			ui.Gui:Destroy()
		end
	end)

	-- user, 2026-12-08: on a phone the minimap goes bottom-left, above the joystick (the bars moved
	-- under the money in the top-right corner)
	t.test("on a phone it is smaller, bottom-left above the joystick, with a scale to fit", function()
		local ui = MinimapController.makeGui(true)
		expect.equal(ui.Frame.AnchorPoint, Vector2.new(0, 1))
		expect.equal(ui.Frame.Position, UDim2.new(0, cfg.Margin, 1, -cfg.TouchBottom))
		expect.equal(ui.Map.Size, UDim2.fromOffset(cfg.TouchSize, cfg.TouchSize))
		local scale = ui.Frame:FindFirstChild("FitScale")
		expect.truthy(scale and scale:IsA("UIScale"))
		ui.Gui:Destroy()
		-- a computer keeps its full size
		local desk = MinimapController.makeGui(false)
		expect.equal(desk.Frame:FindFirstChild("FitScale"), nil)
		desk.Gui:Destroy()
	end)

	-- user, 2026-12-09: on a phone a smaller map without the MAP · MAIN / ALL SYSTEMS OK plate, its
	-- left edge in line with the task panel's
	t.test("on a phone: no status plate, smaller, the rim's left edge in line with the task panel", function()
		local ui = MinimapController.makeGui(true)
		expect.falsy(ui.Plate.Visible)
		expect.truthy(cfg.TouchSize <= 100)
		local rimSize = cfg.TouchSize + 2 * cfg.RimWidth
		-- the frame is just the rim: nothing sticks out on the left
		expect.equal(ui.Frame.Size, UDim2.fromOffset(rimSize, rimSize))
		expect.equal(ui.Rim.AnchorPoint, Vector2.new(0.5, 0))
		expect.equal(ui.Rim.Position, UDim2.new(0.5, 0, 0, 0))
		-- the same screen space and the same left offset as the HUD's left column (the task panel)
		local HudKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.HudKit)
		local folder = Instance.new("Folder")
		local column = HudKit.leftColumn(folder)
		local hud = column.Parent :: ScreenGui
		expect.equal(ui.Gui.IgnoreGuiInset, hud.IgnoreGuiInset)
		expect.equal(ui.Gui.ScreenInsets, hud.ScreenInsets)
		expect.equal(ui.Frame.Position.X.Scale, column.Position.X.Scale)
		expect.equal(ui.Frame.Position.X.Offset, column.Position.X.Offset)
		folder:Destroy()
		ui.Gui:Destroy()
		-- a computer keeps the plate
		local desk = MinimapController.makeGui(false)
		expect.truthy(desk.Plate.Visible)
		desk.Gui:Destroy()
	end)

	t.test("showStatus: level and OK in calm times, the rim stays steel", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.showStatus(ui, "MAP · MAIN", 0, 0.5)
		expect.equal(ui.LevelText.Text, "MAP · MAIN")
		expect.equal(ui.StatusText.Text, "ALL SYSTEMS OK")
		local calm = ui.Rim.BackgroundColor3
		MinimapController.showStatus(ui, "MAP · MAIN", 1, 0.5 * cfg.RimPulseSeconds)
		expect.truthy(ui.StatusText.Text:find("1 BREAKDOWN", 1, true))
		local red = ui.Rim.BackgroundColor3
		expect.truthy(red.R > calm.R and red.G < calm.G) -- the rim glows red
		MinimapController.showStatus(ui, "MAP · MAIN", 0, 0.5)
		expect.equal(ui.Rim.BackgroundColor3, calm)
		ui.Gui:Destroy()
	end)

	t.test("the arrow is in the middle and over the plan", function()
		local ui = MinimapController.makeGui(false)
		expect.equal(ui.Arrow.AnchorPoint, Vector2.new(0.5, 0.5))
		expect.equal(ui.Arrow.Position, UDim2.fromScale(0.5, 0.5))
		expect.truthy(ui.Arrow.ZIndex > ui.Labels.ZIndex)
		ui.Gui:Destroy()
	end)

	t.test("drawLevel draws the floors, walls and room names of one level", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.drawLevel(ui, LAYOUT, 1, cfg.PixelsPerStud)
		local floors = ui.Plan:FindFirstChild("Floors") :: Folder
		local walls = ui.Plan:FindFirstChild("Walls") :: Folder
		expect.equal(#floors:GetChildren(), 2)
		expect.equal(#walls:GetChildren(), 1)
		expect.equal(#ui.Labels:GetChildren(), 1)
		-- a floor is a flat part where the rectangle is, turned like it
		local turned
		for _, part in floors:GetChildren() do
			if math.abs((part :: BasePart).Position.X - 30) < 1e-3 then
				turned = part :: BasePart
			end
		end
		expect.truthy(turned ~= nil)
		expect.near(turned.Size.X, 5)
		expect.near(turned.Size.Z, 5)
		-- its width runs the way the rectangle says (45 degrees clockwise on screen = toward +X +Z)
		local right = turned.CFrame.RightVector
		expect.near(right.X, math.cos(math.rad(45)), 1e-4)
		expect.near(right.Z, math.sin(math.rad(45)), 1e-4)
		-- walls lie above floors so they are never hidden
		local wall = walls:GetChildren()[1] :: BasePart
		expect.truthy(wall.Position.Y > turned.Position.Y)
		-- switching level redraws
		MinimapController.drawLevel(ui, LAYOUT, 2, cfg.PixelsPerStud)
		expect.equal(#floors:GetChildren(), 1)
		expect.equal(#walls:GetChildren(), 0)
		expect.equal((ui.Labels:GetChildren()[1] :: TextLabel).Text, "Basement")
		ui.Gui:Destroy()
	end)

	t.test("setView puts the camera straight above the player, the look direction up", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.drawLevel(ui, LAYOUT, 1, cfg.PixelsPerStud)
		-- rotation -90: looking east, so east is up on the map
		MinimapController.setView(ui, 10, 20, -90, cfg.PixelsPerStud)
		local cf = ui.Camera.CFrame
		expect.near(cf.Position.X, 10, 1e-3)
		expect.near(cf.Position.Z, 20, 1e-3)
		expect.truthy(cf.Position.Y > 0)
		expect.near(cf.LookVector.Y, -1, 1e-4)
		expect.near(cf.UpVector.X, 1, 1e-4)
		expect.equal(ui.Arrow.Rotation, 0)
		ui.Gui:Destroy()
	end)

	-- the camera sees exactly the circle's radius at the minimap's scale
	t.test("setView shows radius / scale studs from the middle to the edge", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.setView(ui, 0, 0, 0, cfg.PixelsPerStud)
		local height = ui.Camera.CFrame.Position.Y - MinimapController.PLAN_Y
		local half = height * math.tan(math.rad(ui.Camera.FieldOfView / 2))
		expect.near(half, (cfg.Size / 2) / cfg.PixelsPerStud, 1e-3)
		ui.Gui:Destroy()
	end)

	t.test("setView keeps room names upright on the map, hides the ones off the map", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.drawLevel(ui, LAYOUT, 1, cfg.PixelsPerStud)
		local label = ui.Labels:GetChildren()[1] :: TextLabel -- Kitchen at (5, 5)
		-- looking east: the kitchen (straight east of the player) is straight up
		MinimapController.setView(ui, 0, 5, -90, cfg.PixelsPerStud)
		expect.truthy(label.Visible)
		expect.truthy(label.Position.Y.Offset < 0)
		expect.near(label.Position.X.Offset, 0, 1e-3)
		expect.equal(label.Rotation, 0)
		MinimapController.setView(ui, 5000, 5, 0, cfg.PixelsPerStud)
		expect.falsy(label.Visible)
		ui.Gui:Destroy()
	end)

	t.test("showMarkers puts one marker per task / emergency, far ones on the edge", function()
		local ui = MinimapController.makeGui(false)
		local markers = {
			{ Kind = "Task", X = 5, Z = 0, Level = 1 },
			{ Kind = "Incident", X = 5000, Z = 0, Level = 1 },
		}
		MinimapController.showMarkers(ui, markers, 0, 0, 0, cfg.PixelsPerStud, 1, 0)
		local shown = ui.Markers:GetChildren()
		expect.equal(#shown, 2)
		local radius = cfg.Size / 2
		for _, marker in shown do
			local offset = (marker :: GuiObject).Position.X.Offset
			expect.truthy(math.abs(offset) <= radius)
		end
		-- fewer markers later: the extra ones go away
		MinimapController.showMarkers(ui, { markers[1] }, 0, 0, 0, cfg.PixelsPerStud, 1, 0)
		expect.equal(#ui.Markers:GetChildren(), 1)
		ui.Gui:Destroy()
	end)

	local function visible(marker: Instance, name: string): boolean
		local child = marker:FindFirstChild(name)
		return child ~= nil and (child :: GuiObject).Visible
	end

	t.test("showMarkers: a task is a small yellow diamond without a !", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.showMarkers(ui, { { Kind = "Task", Key = "a", X = 5, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0)
		local marker = ui.Markers:GetChildren()[1]
		expect.truthy(visible(marker, "Diamond"))
		expect.equal((marker:FindFirstChild("Diamond") :: GuiObject).Rotation, 45)
		expect.falsy(visible(marker, "Chevron"))
		expect.falsy(visible(marker, "Triangle"))
		for _, d in marker:GetDescendants() do
			if d:IsA("TextLabel") and d.Visible and (d.Parent :: GuiObject).Visible then
				expect.falsy(d.Text:find("!", 1, true))
			end
		end
		ui.Gui:Destroy()
	end)

	t.test("showMarkers: a task off the map is a chevron on the edge pointing out", function()
		local ui = MinimapController.makeGui(false)
		-- straight east of the player, the map not turned: on the right edge
		MinimapController.showMarkers(ui, { { Kind = "Task", Key = "a", X = 5000, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0)
		local marker = ui.Markers:GetChildren()[1] :: GuiObject
		expect.truthy(visible(marker, "Chevron"))
		expect.falsy(visible(marker, "Diamond"))
		expect.near((marker:FindFirstChild("Chevron") :: GuiObject).Rotation, 90, 1e-3)
		ui.Gui:Destroy()
	end)

	t.test("showMarkers: a breakdown is a red triangle with ! and a pulse ring, also on the edge", function()
		local ui = MinimapController.makeGui(false)
		for _, x in { 5, 5000 } do
			MinimapController.showMarkers(ui, { { Kind = "Incident", Key = "b", X = x, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0.3)
			local marker = ui.Markers:GetChildren()[1]
			expect.truthy(visible(marker, "Triangle"))
			expect.truthy(visible(marker, "Pulse"))
			expect.falsy(visible(marker, "Diamond"))
			expect.falsy(visible(marker, "Chevron"))
		end
		-- the same slot turns back into a task
		MinimapController.showMarkers(ui, { { Kind = "Task", Key = "a", X = 5, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0)
		local marker = ui.Markers:GetChildren()[1]
		expect.truthy(visible(marker, "Diamond"))
		expect.falsy(visible(marker, "Triangle"))
		expect.falsy(visible(marker, "Pulse"))
		ui.Gui:Destroy()
	end)
	t.test("showMarkers: a fire is an orange triangle and ring; a breakdown in the same slot turns red again", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local ui = MinimapController.makeGui(false)
		MinimapController.showMarkers(ui, { { Kind = "Incident", Key = "f", Fire = true, X = 5, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0.3)
		local marker = ui.Markers:GetChildren()[1]
		expect.truthy(visible(marker, "Triangle"))
		expect.equal((marker:FindFirstChild("Triangle") :: TextLabel).TextColor3, Palette.RustOrange)
		expect.equal((marker:FindFirstChild("Pulse") :: Frame):FindFirstChild("Ring").Color, Palette.RustOrange)
		MinimapController.showMarkers(ui, { { Kind = "Incident", Key = "b", X = 5, Z = 0, Level = 1 } }, 0, 0, 0, cfg.PixelsPerStud, 1, 0.3)
		expect.equal((marker:FindFirstChild("Triangle") :: TextLabel).TextColor3, Palette.AlarmRed)
		ui.Gui:Destroy()
	end)

	t.test("showStatus: a fire shows FIRE! on the plate", function()
		local ui = MinimapController.makeGui(false)
		MinimapController.showStatus(ui, "MAP · MAIN", 2, 0, 1)
		expect.truthy(ui.StatusText.Text:find("FIRE!", 1, true) ~= nil)
		MinimapController.showStatus(ui, "MAP · MAIN", 2, 0)
		expect.truthy(ui.StatusText.Text:find("BREAKDOWNS", 1, true) ~= nil)
		ui.Gui:Destroy()
	end)
end
