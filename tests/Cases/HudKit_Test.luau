-- Tests for StarterPlayerScripts.Client.HudKit: the pieces of the HUD (task panel with the hazard
-- frame, the health / RAD / sleep bars, the team money plate) built from plain UI shapes.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Config)
	local Hud = require(ReplicatedStorage.Shared.Hud)
	local HudKit = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.HudKit)
	local expect = t.expect

	local TASKS = {
		{ Id = "ProduceEnergy", Title = "Produce the energy quota", Mandatory = true, Done = false, Progress = "1 / 2 GJ" },
		{ Id = "CheckReactor", Title = "Check the reactor", Mandatory = true, Done = true },
		{ Id = "InspectCameras", Title = "Inspect all cameras", Mandatory = false, Done = false },
	}

	-- the left column: task panel on top, the bars under it (they move down as the list grows)

	t.test("leftColumn makes one HudGui with a stacking column, and finds it again", function()
		local holder = Instance.new("Folder")
		local column = HudKit.leftColumn(holder)
		expect.truthy(column:IsA("Frame"))
		local gui = holder:FindFirstChild("HudGui")
		expect.truthy(gui and gui:IsA("ScreenGui"))
		expect.falsy((gui :: ScreenGui).ResetOnSpawn)
		expect.truthy(column:FindFirstChildOfClass("UIListLayout") ~= nil)
		expect.truthy(column:FindFirstChildOfClass("UIScale") ~= nil)
		expect.equal(HudKit.leftColumn(holder), column)
		holder:Destroy()
	end)

	-- the right column (user, 2026-12-08): the team money in the top-right corner, and on phones the
	-- health / RAD / sleep bars under it (the minimap takes the bottom-left corner there)

	t.test("rightColumn: a stacking column in the top-right corner of the same HudGui, found again", function()
		local holder = Instance.new("Folder")
		local left = HudKit.leftColumn(holder)
		local right = HudKit.rightColumn(holder)
		expect.truthy(right:IsA("Frame"))
		expect.truthy(right ~= left)
		expect.equal(right.Parent, left.Parent) -- one HudGui
		expect.equal(right.AnchorPoint, Vector2.new(1, 0))
		expect.equal(right.Position.X.Scale, 1)
		expect.equal(right.Position.Y.Scale, 0)
		local layout = right:FindFirstChildOfClass("UIListLayout")
		expect.truthy(layout ~= nil)
		expect.equal((layout :: UIListLayout).HorizontalAlignment, Enum.HorizontalAlignment.Right)
		expect.truthy(right:FindFirstChildOfClass("UIScale") ~= nil)
		expect.equal(HudKit.rightColumn(holder), right)
		holder:Destroy()
	end)

	t.test("statusColumn: the bars go under the task panel on a computer, under the money on a phone", function()
		local holder = Instance.new("Folder")
		expect.equal(HudKit.statusColumn(holder, false), HudKit.leftColumn(holder))
		expect.equal(HudKit.statusColumn(holder, true), HudKit.rightColumn(holder))
		holder:Destroy()
	end)

	-- the task panel

	t.test("makeTaskPanel: a yellow hazard plate with striped edges around a dark screen", function()
		local panel = HudKit.makeTaskPanel()
		expect.truthy(panel.Holder:IsA("Frame"))
		expect.truthy(panel.Plate:IsDescendantOf(panel.Holder))
		expect.truthy(panel.Screen:IsDescendantOf(panel.Plate))
		expect.truthy(panel.Rows:IsDescendantOf(panel.Screen))
		expect.equal(#panel.Stripes, 2) -- top and bottom
		for _, strip in panel.Stripes do
			-- the slanted bars are unrotated tiles cut by a gradient, clipped by the strip
			expect.truthy(strip.ClipsDescendants)
			for _, d in strip:GetDescendants() do
				if d:IsA("GuiObject") then
					expect.equal(d.Rotation, 0) -- rotated children would not be clipped
				end
			end
		end
		panel.Holder:Destroy()
	end)

	-- CanvasGroups did not clip on the test machine and blur text: none in the HUD
	t.test("no CanvasGroup anywhere in the HUD pieces", function()
		local panel = HudKit.makeTaskPanel()
		local pieces: { Instance } = { panel.Holder, HudKit.makeMoneyPanel().Frame }
		for _, icon in { "Health", "Radiation", "Sleep" } do
			table.insert(pieces, HudKit.makeBar(icon).Frame)
		end
		for _, piece in pieces do
			expect.falsy(piece:IsA("CanvasGroup"))
			for _, d in piece:GetDescendants() do
				expect.falsy(d:IsA("CanvasGroup"))
			end
			piece:Destroy()
		end
	end)

	local function taskRows(panel): { Frame }
		local list = {}
		for _, child in panel.Rows:GetChildren() do
			if child:IsA("Frame") and child.Name == "Task" then
				table.insert(list, child)
			end
		end
		table.sort(list, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		return list
	end

	t.test("showTasks: one row per task, keyed for the flash", function()
		local panel = HudKit.makeTaskPanel()
		local byKey = HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		expect.equal(#taskRows(panel), 3)
		expect.truthy(byKey.ProduceEnergy ~= nil)
		expect.truthy(byKey.CheckReactor ~= nil)
		panel.Holder:Destroy()
	end)

	t.test("showTasks: a done task shows a check mark right of its struck-through text", function()
		local panel = HudKit.makeTaskPanel()
		local byKey = HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		local done = byKey.CheckReactor
		local open = byKey.ProduceEnergy
		local doneText = done:FindFirstChild("Text") :: TextLabel
		local check = done:FindFirstChild("Check") :: GuiObject
		expect.truthy(check.Visible)
		expect.truthy(check.LayoutOrder > doneText.LayoutOrder) -- on the right of the text
		expect.truthy(doneText.Text:find("<s>", 1, true))
		expect.falsy((open:FindFirstChild("Check") :: GuiObject).Visible)
		panel.Holder:Destroy()
	end)

	t.test("showTasks again replaces the rows (no duplicates)", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		HudKit.showTasks(panel, Hud.taskRows(2, { TASKS[1] }))
		expect.equal(#taskRows(panel), 1)
		panel.Holder:Destroy()
	end)

	t.test("flashRow and playDayStart run and leave the panel in place", function()
		local panel = HudKit.makeTaskPanel()
		local byKey = HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		HudKit.flashRow(byKey.CheckReactor, Config.Hud)
		HudKit.playDayStart(panel, Config.Hud)
		expect.truthy(byKey.CheckReactor.Parent ~= nil)
		panel.Holder:Destroy()
	end)

	-- the see-through task panel: backgrounds fade, the text stays solid

	local function isBackground(panel, object: Instance): boolean
		return table.find(panel.Backgrounds, object) ~= nil
	end

	t.test("setPanelTransparency: the plate, screen, stripes, screws and brackets go see-through", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		expect.truthy(isBackground(panel, panel.Plate))
		expect.truthy(isBackground(panel, panel.Screen))
		local tiles, screws, brackets = 0, 0, 0
		for _, d in panel.Body:GetDescendants() do
			if d.Name == "Tile" then
				tiles += 1
				expect.truthy(isBackground(panel, d))
			elseif d.Name == "Screw" then
				screws += 1
				expect.truthy(isBackground(panel, d))
			elseif d.Name == "BracketLeft" or d.Name == "BracketRight" then
				brackets += 1
				expect.truthy(isBackground(panel, d))
			end
		end
		expect.truthy(tiles > 0)
		expect.equal(screws, 4)
		expect.equal(brackets, 2)
		-- the strips are fully covered by their tiles: no second gold layer under the bars
		for _, strip in panel.Stripes do
			expect.equal(strip.BackgroundTransparency, 1)
		end

		HudKit.setPanelTransparency(panel, 0.5)
		for _, part in panel.Backgrounds do
			expect.near(part.BackgroundTransparency, 0.5)
		end
		-- the words are not faded
		for _, d in panel.Holder:GetDescendants() do
			if d:IsA("TextLabel") then
				expect.equal(d.TextTransparency, 0)
				expect.truthy(not isBackground(panel, d))
			end
		end
		expect.equal(panel.Toggle.BackgroundTransparency, 1)
		expect.equal(panel.Rows.BackgroundTransparency, 1)

		HudKit.setPanelTransparency(panel, 0)
		for _, part in panel.Backgrounds do
			expect.equal(part.BackgroundTransparency, 0)
		end
		panel.Holder:Destroy()
	end)

	t.test("setPanelTransparency keeps the value between 0 and 1", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.setPanelTransparency(panel, -3)
		expect.equal(panel.Plate.BackgroundTransparency, 0)
		HudKit.setPanelTransparency(panel, 7)
		expect.equal(panel.Plate.BackgroundTransparency, 1)
		panel.Holder:Destroy()
	end)

	local function quickCfg(slide: number): any
		return {
			SlideSeconds = slide,
			FlashCount = 1,
			FlashSeconds = 0.04,
			TaskPanelTransparency = 0.5,
			TaskPanelFadeSeconds = 0.04,
		}
	end

	t.test("playDayStart: solid while it slides in and flashes, then fades to see-through", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.setPanelTransparency(panel, 0.5)
		HudKit.playDayStart(panel, quickCfg(0.04))
		expect.equal(panel.Plate.BackgroundTransparency, 0) -- solid right away
		expect.equal(panel.Screen.BackgroundTransparency, 0)
		task.wait(0.5)
		for _, part in panel.Backgrounds do
			expect.near(part.BackgroundTransparency, 0.5, 0.01)
		end
		panel.Holder:Destroy()
	end)

	t.test("playDayStart again: the older run does not fade the panel early", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.playDayStart(panel, quickCfg(0.04))
		HudKit.playDayStart(panel, quickCfg(1.5)) -- a new day right after: still sliding in
		task.wait(0.5)
		expect.equal(panel.Plate.BackgroundTransparency, 0)
		panel.Holder:Destroy()
	end)

	t.test("playDayStart on a removed panel does not error", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.playDayStart(panel, quickCfg(0.04))
		panel.Holder:Destroy()
		task.wait(0.3)
		expect.truthy(true)
	end)

	-- folding the task panel

	t.test("setTasksCollapsed: folded shows one summary line and the hint, open shows the rows", function()
		local panel = HudKit.makeTaskPanel()
		HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		HudKit.setTasksCollapsed(panel, true, "Cycle 1   Tasks 1/2", "[T] Show")
		expect.falsy(panel.Rows.Visible)
		expect.truthy(panel.Summary.Visible)
		expect.equal(panel.Summary.Text, "Cycle 1   Tasks 1/2")
		expect.equal(panel.Hint.Text, "[T] Show")
		expect.truthy(panel.Hint.Visible)
		HudKit.setTasksCollapsed(panel, false, "Cycle 1   Tasks 1/2", "[T] Hide")
		expect.truthy(panel.Rows.Visible)
		expect.falsy(panel.Summary.Visible)
		expect.equal(panel.Hint.Text, "[T] Hide")
		-- the rows survive folding
		expect.equal(#taskRows(panel), 3)
		panel.Holder:Destroy()
	end)

	-- folded, the panel is only as wide as its line (user, 2026-12-08): the words are not cut
	t.test("setTasksCollapsed: folded, the panel narrows to fit its line; open, full width again", function()
		local TextService = game:GetService("TextService")
		local panel = HudKit.makeTaskPanel()
		HudKit.showTasks(panel, Hud.taskRows(1, TASKS))
		HudKit.setTasksCollapsed(panel, true, "Cycle 1   Tasks 1/2", "Show")
		local width = panel.Holder.Size.X.Offset
		expect.truthy(width < HudKit.PANEL_WIDTH)
		-- room for the whole summary and the hint
		local summary = TextService:GetTextSize("Cycle 1   Tasks 1/2", panel.Summary.TextSize, panel.Summary.Font, Vector2.new(1e4, 1e4))
		local hint = TextService:GetTextSize("Show", panel.Hint.TextSize, panel.Hint.Font, Vector2.new(1e4, 1e4))
		expect.truthy(width >= summary.X + hint.X + 48)
		-- a longer line widens it
		HudKit.setTasksCollapsed(panel, true, "Cycle 12   Tasks 10/12", "[T] Show")
		expect.truthy(panel.Holder.Size.X.Offset > width)
		HudKit.setTasksCollapsed(panel, false, "Cycle 12   Tasks 10/12", "[T] Hide")
		expect.equal(panel.Holder.Size.X.Offset, HudKit.PANEL_WIDTH)
		panel.Holder:Destroy()
	end)

	t.test("makeTaskPanel: a see-through button over the whole panel for a tap, open at first", function()
		local panel = HudKit.makeTaskPanel()
		expect.truthy(panel.Toggle:IsA("GuiButton"))
		expect.truthy(panel.Toggle:IsDescendantOf(panel.Holder))
		expect.equal(panel.Toggle.BackgroundTransparency, 1)
		expect.equal(panel.Toggle.Size, UDim2.fromScale(1, 1))
		expect.equal(panel.Toggle.Text, "")
		expect.truthy(panel.Rows.Visible)
		expect.falsy(panel.Summary.Visible)
		-- showing new rows while folded keeps it folded
		HudKit.setTasksCollapsed(panel, true, "x", "y")
		HudKit.showTasks(panel, Hud.taskRows(2, TASKS))
		expect.falsy(panel.Rows.Visible)
		panel.Holder:Destroy()
	end)

	-- the bars

	t.test("makeBar has a round icon, a fill and centred text; setBar fills and writes", function()
		for _, icon in { "Health", "Radiation", "Sleep" } do
			local bar = HudKit.makeBar(icon)
			expect.truthy(bar.Frame:IsA("Frame"))
			expect.truthy(bar.Icon:IsDescendantOf(bar.Frame))
			HudKit.setBar(bar, 0.25, "25%", Color3.fromRGB(10, 200, 10))
			expect.near(bar.Fill.Size.X.Scale, 0.25)
			expect.equal(bar.Text.Text, "25%")
			expect.equal(bar.Fill.BackgroundColor3, Color3.fromRGB(10, 200, 10))
			bar.Frame:Destroy()
		end
	end)

	-- phones (user, 2026-12-08): the bars as small as they can be and still read: the same icon,
	-- height and text size, only as wide as the longest text ("RAD: 100%", "SUIT 100%", "100 / 100")
	t.test("makeBar compact: much narrower, same height, its longest texts still fit at full size", function()
		local TextService = game:GetService("TextService")
		local wide = HudKit.makeBar("Radiation")
		for _, icon in { "Health", "Radiation", "Sleep" } do
			local bar = HudKit.makeBar(icon, true)
			expect.truthy(bar.Frame.Size.X.Offset <= wide.Frame.Size.X.Offset / 2)
			expect.equal(bar.Frame.Size.Y.Offset, wide.Frame.Size.Y.Offset)
			expect.equal(bar.Text.TextSize, wide.Text.TextSize)
			-- the text area: the bar's width less the icon and the paddings (FillArea's offsets)
			local area = bar.Frame.Size.X.Offset + bar.Text.Parent.Size.X.Offset - bar.Icon.Size.X.Offset / 2
			for _, text in { "RAD: 100%", "SUIT 100%", "100 / 100" } do
				local width = TextService:GetTextSize(text, bar.Text.TextSize, bar.Text.Font, Vector2.new(1e4, 1e4)).X
				expect.truthy(width <= area)
			end
			bar.Frame:Destroy()
		end
		wide.Frame:Destroy()
	end)

	-- the little z's of the sleep icon sit fully inside its inner circle
	t.test("the sleep icon's z letters stay inside the circle", function()
		local bar = HudKit.makeBar("Sleep")
		local inner = bar.Icon:FindFirstChild("Inner") :: Frame
		local radius = inner.Size.X.Offset / 2
		local count = 0
		for _, z in inner:GetChildren() do
			if z:IsA("TextLabel") and z.Name:sub(1, 1) == "Z" then
				count += 1
				expect.equal(z.Position.X.Scale, 0.5) -- placed from the circle's centre
				expect.equal(z.Position.Y.Scale, 0.5)
				local left = z.Position.X.Offset - z.AnchorPoint.X * z.Size.X.Offset
				local top = z.Position.Y.Offset - z.AnchorPoint.Y * z.Size.Y.Offset
				for _, corner in { Vector2.new(left, top), Vector2.new(left + z.Size.X.Offset, top), Vector2.new(left, top + z.Size.Y.Offset), Vector2.new(left + z.Size.X.Offset, top + z.Size.Y.Offset) } do
					expect.truthy(corner.Magnitude <= radius - 1)
				end
			end
		end
		expect.equal(count, 2)
		bar.Frame:Destroy()
	end)

	-- the top of the first z lines up with the top edge of the moon (a lowercase z reaches about
	-- 0.2 of its text size above its label's centre)
	t.test("the first z's top is level with the moon's top", function()
		local bar = HudKit.makeBar("Sleep")
		local inner = bar.Icon:FindFirstChild("Inner") :: Frame
		local moon = inner:FindFirstChild("Moon") :: Frame
		local z = inner:FindFirstChild("Z1") :: TextLabel
		local moonTop = moon.Position.Y.Offset - moon.AnchorPoint.Y * moon.Size.Y.Offset
		local zCentre = z.Position.Y.Offset + (0.5 - z.AnchorPoint.Y) * z.Size.Y.Offset
		local zTop = zCentre - 0.2 * z.TextSize
		expect.truthy(math.abs(zTop - moonTop) <= 1.5)
		bar.Frame:Destroy()
	end)

	-- while the suit is on, the RAD icon shows a helmet instead of the trefoil
	t.test("the RAD icon swaps between the trefoil and a helmet", function()
		local bar = HudKit.makeBar("Radiation")
		local trefoil = bar.Icon:FindFirstChild("Inner") :: Frame
		local helmet = bar.Icon:FindFirstChild("Helmet") :: Frame
		expect.truthy(trefoil ~= nil and helmet ~= nil)
		expect.truthy(trefoil.Visible)
		expect.falsy(helmet.Visible)
		HudKit.setRadiationIcon(bar, true)
		expect.falsy(trefoil.Visible)
		expect.truthy(helmet.Visible)
		HudKit.setRadiationIcon(bar, false)
		expect.truthy(trefoil.Visible)
		expect.falsy(helmet.Visible)
		bar.Frame:Destroy()
	end)

	t.test("setBar keeps the fill inside 0..1", function()
		local bar = HudKit.makeBar("Health")
		HudKit.setBar(bar, 3, "x", Color3.new(0, 1, 0))
		expect.near(bar.Fill.Size.X.Scale, 1)
		HudKit.setBar(bar, -1, "x", Color3.new(0, 1, 0))
		expect.near(bar.Fill.Size.X.Scale, 0)
		bar.Frame:Destroy()
	end)

	-- the money plate

	t.test("makeMoneyPanel: coin icon, TEAM tag, amount and the earned-today line", function()
		local money = HudKit.makeMoneyPanel()
		expect.truthy(money.Frame:IsA("Frame"))
		expect.truthy(money.Amount:IsA("TextLabel"))
		expect.truthy(money.Today:IsA("TextLabel"))
		local team = money.Frame:FindFirstChild("Team", true) :: TextLabel?
		expect.truthy(team ~= nil and team.Text == "TEAM")
		expect.truthy(money.Frame:FindFirstChild("CoinIcon", true) ~= nil)
		money.Frame:Destroy()
	end)

	-- the distance from Earth under the money, the out-of-fuel countdown under it (user, 2026-12-10)
	t.test("makeMoneyPanel: a distance line and a hidden red out-of-fuel line, in that order under the money", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local money = HudKit.makeMoneyPanel()
		expect.truthy(money.Distance:IsA("TextLabel"))
		expect.truthy(money.OutOfFuel:IsA("TextLabel"))
		expect.equal(money.Distance.Parent, money.Frame)
		expect.equal(money.OutOfFuel.Parent, money.Frame)
		expect.truthy(money.Today.LayoutOrder < money.Distance.LayoutOrder)
		expect.truthy(money.Distance.LayoutOrder < money.OutOfFuel.LayoutOrder)
		expect.equal(money.OutOfFuel.TextColor3, Palette.AlarmRed)
		expect.falsy(money.OutOfFuel.Visible)
		money.Frame:Destroy()
	end)

	-- the next planet on the route (user, 2026-12-10): a line under the distance, hidden past the last
	t.test("makeMoneyPanel / setFlight: the next planet line under the distance", function()
		local money = HudKit.makeMoneyPanel()
		expect.truthy(money.Next:IsA("TextLabel"))
		expect.equal(money.Next.Parent, money.Frame)
		expect.truthy(money.Distance.LayoutOrder < money.Next.LayoutOrder)
		expect.truthy(money.Next.LayoutOrder < money.OutOfFuel.LayoutOrder)
		HudKit.setFlight(money, { Distance = "EARTH 1,500 km", Next = "NEXT: MARS 48,500 km" })
		expect.truthy(money.Next.Visible)
		expect.equal(money.Next.Text, "NEXT: MARS 48,500 km")
		HudKit.setFlight(money, { Distance = "EARTH 9.00B km" })
		expect.falsy(money.Next.Visible)
		money.Frame:Destroy()
	end)

	t.test("setFlight: the distance always, the warning only while it counts down", function()
		local money = HudKit.makeMoneyPanel()
		HudKit.setFlight(money, { Distance = "EARTH 350,000 km", Warning = "OUT OF FUEL 0:23" })
		expect.equal(money.Distance.Text, "EARTH 350,000 km")
		expect.truthy(money.OutOfFuel.Visible)
		expect.equal(money.OutOfFuel.Text, "OUT OF FUEL 0:23")
		HudKit.setFlight(money, { Distance = "EARTH 360,000 km", Warning = nil })
		expect.equal(money.Distance.Text, "EARTH 360,000 km")
		expect.falsy(money.OutOfFuel.Visible)
		money.Frame:Destroy()
	end)

	-- the forecast under the money (user, 2026-12-07): green when tonight's fines are covered, red and
	-- blinking when the station will go bankrupt, cream as before without fines
	t.test("setForecastMood: colors by mood", function()
		local Palette = require(game:GetService("ReplicatedStorage").Shared.Palette)
		local money = HudKit.makeMoneyPanel()
		HudKit.setForecastMood(money.Today, "Normal", 0)
		expect.equal(money.Today.TextColor3, Palette.PaperCream)
		expect.equal(money.Today.TextTransparency, 0)
		HudKit.setForecastMood(money.Today, "Fine", 0)
		expect.equal(money.Today.TextColor3, Palette.StatusGreen)
		HudKit.setForecastMood(money.Today, "Bankrupt", 0)
		expect.equal(money.Today.TextColor3, Palette.AlarmRed)
		money.Frame:Destroy()
	end)

	t.test("setForecastMood: bankrupt blinks (fades and comes back), the others stay solid", function()
		local money = HudKit.makeMoneyPanel()
		local seen = {}
		for i = 0, 20 do
			HudKit.setForecastMood(money.Today, "Bankrupt", i * 0.05)
			seen[money.Today.TextTransparency > 0.3] = true
		end
		expect.truthy(seen[true] and seen[false])
		HudKit.setForecastMood(money.Today, "Fine", 0.37)
		expect.equal(money.Today.TextTransparency, 0)
		money.Frame:Destroy()
	end)

	t.test("makeMoneyPanel: a wide plate, a big round badge over its left end, TEAM top right", function()
		local money = HudKit.makeMoneyPanel()
		local plate = money.Frame:FindFirstChild("Plate") :: Frame
		expect.truthy(plate ~= nil)
		expect.truthy(plate.Size.X.Offset >= 250) -- wide even for a small amount
		local badge = plate:FindFirstChild("Badge") :: Frame
		expect.truthy(badge ~= nil)
		expect.truthy(badge.Size.Y.Offset > plate.Size.Y.Offset) -- sticks out above and below
		expect.truthy(badge.Position.X.Offset <= 0) -- over the plate's left end
		local team = plate:FindFirstChild("Team", true) :: TextLabel
		expect.equal(team.AnchorPoint.X, 1)
		expect.equal(team.Position.X.Scale, 1)
		expect.equal(money.Amount.TextXAlignment, Enum.TextXAlignment.Left)
		expect.truthy(money.Amount.Position.X.Offset >= badge.Position.X.Offset + badge.Size.X.Offset)
		money.Frame:Destroy()
	end)

	t.test("makeMoneyPanel: the icon is a stack of round coins, the top one with a $", function()
		local money = HudKit.makeMoneyPanel()
		local icon = money.Frame:FindFirstChild("CoinIcon", true) :: Frame
		expect.equal(#icon:GetChildren(), 4)
		local lastY, lastZ = math.huge, -math.huge
		for i = 1, 4 do
			local coin = icon:FindFirstChild("Coin" .. i) :: Frame
			expect.truthy(coin ~= nil)
			local face = coin:FindFirstChild("Face") :: Frame
			local side = coin:FindFirstChild("Side") :: Frame
			expect.truthy(face ~= nil and side ~= nil)
			expect.truthy(face.Size.X.Offset > face.Size.Y.Offset) -- seen from above at an angle
			expect.equal(face.Size.X.Offset, side.Size.X.Offset) -- the same coin
			expect.truthy(side.Size.Y.Offset > face.Size.Y.Offset) -- its edge shows under the face
			expect.truthy(coin.Position.Y.Offset < lastY) -- each coin sits higher
			expect.truthy(face.ZIndex > lastZ) -- and in front of the one below
			lastY, lastZ = coin.Position.Y.Offset, face.ZIndex
			expect.equal(face:FindFirstChild("Sign") ~= nil, i == 4)
		end
		expect.equal(icon:FindFirstChild("Disc", true), nil) -- no more flat bars
		-- the stack fills most of the badge's dark well but stays inside it
		local well = icon.Parent :: Frame
		expect.truthy(icon.Size.X.Offset <= well.Size.X.Offset and icon.Size.Y.Offset <= well.Size.Y.Offset)
		expect.truthy(icon.Size.Y.Offset >= well.Size.Y.Offset * 0.65)
		money.Frame:Destroy()
	end)

	t.test("setBarAlarm pulses the bar's outline reddish and stops back at the dark outline", function()
		local Palette = require(ReplicatedStorage.Shared.Palette)
		local bar = HudKit.makeBar("Radiation")
		local stroke = (bar.Frame:FindFirstChild("Track") :: Frame):FindFirstChildOfClass("UIStroke") :: UIStroke
		expect.equal(stroke.Color, Palette.Outline)
		HudKit.setBarAlarm(bar, true)
		HudKit.setBarAlarm(bar, true) -- again: still one pulse
		expect.truthy(bar.Frame:GetAttribute("Alarm") == true)
		task.wait(Config.Radiation.BarAlarmPulseSeconds / 2)
		expect.truthy(stroke.Color ~= Palette.Outline) -- on its way to red
		expect.truthy(stroke.Color.R > Palette.Outline.R)
		HudKit.setBarAlarm(bar, false)
		expect.falsy(bar.Frame:GetAttribute("Alarm") == true)
		expect.equal(stroke.Color, Palette.Outline)
		task.wait(0.1)
		expect.equal(stroke.Color, Palette.Outline) -- the pulse really stopped
		bar.Frame:Destroy()
	end)
end
