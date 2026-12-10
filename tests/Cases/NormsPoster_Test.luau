-- Tests for ReplicatedStorage.Shared.NormsPoster: the REACTOR NORMS poster (hazard bands, title,
-- a row per stat with an icon and a green / red bar, the "Outside the norm = WARN" footer).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local NormsPoster = require(ReplicatedStorage.Shared.NormsPoster)
	local PixelArt = require(ReplicatedStorage.Shared.PixelArt)
	local expect = t.expect

	local ROWS = {
		{ Stat = "Temperature", Text = "TEMP: below 600 °C", Limit = "600 °C", Side = "Max" },
		{ Stat = "Fuel", Text = "FUEL: above 30 %", Side = "Min" },
	}

	local function part(): Part
		local p = Instance.new("Part")
		p.Size = Vector3.new(6, 5, 0.2)
		p.Anchored = true
		return p
	end

	local function find(root: Instance, name: string): any
		local found = root:FindFirstChild(name, true)
		assert(found, "no " .. name)
		return found
	end

	-- zone: the red part of a bar (scale of the bar's width), the same width on every row

	t.test("zone: red at the right end for a maximum, at the left for a minimum, the same width", function()
		local max, min = NormsPoster.zone("Max"), NormsPoster.zone("Min")
		expect.near(max.From + max.Width, 1)
		expect.equal(min.From, 0)
		expect.equal(max.Width, min.Width)
		expect.truthy(max.Width > 0 and max.Width < 0.3)
	end)

	-- build

	t.test("build: a SurfaceGui on the poster's front with the title, a row per stat and the footer", function()
		local p = part()
		local gui = NormsPoster.build(p, ROWS)
		expect.equal(gui.Parent, p)
		expect.equal(gui.Face, Enum.NormalId.Front)
		expect.equal(gui.SizingMode, Enum.SurfaceGuiSizingMode.FixedSize)
		expect.equal(gui.CanvasSize, Vector2.new(600, 500)) -- the 6 x 5 poster
		expect.truthy(gui.LightInfluence < 1) -- the room's light does not grey the paper
		expect.equal(find(gui, "Title").Text, "REACTOR NORMS")
		expect.equal(find(find(gui, "Row1"), "Text").Text, "TEMP: below 600 °C")
		expect.equal(find(find(gui, "Row2"), "Text").Text, "FUEL: above 30 %")
		expect.equal(gui:FindFirstChild("Row3", true), nil)
		expect.equal(find(find(gui, "Footer"), "Text").Text, "Outside the norm = WARN")
		expect.truthy(find(gui, "TopBand") ~= nil)
		expect.truthy(find(gui, "BottomBand") ~= nil)
		p:Destroy()
	end)

	t.test("build: every red zone is the same size; fuel's is on the left and has no limit", function()
		local p = part()
		local gui = NormsPoster.build(p, ROWS)
		local row1, row2 = find(gui, "Row1"), find(gui, "Row2")
		local red1, red2 = find(row1, "Red") :: Frame, find(row2, "Red") :: Frame
		expect.equal(red1.Size, red2.Size)
		expect.near(red1.Position.X.Scale + red1.Size.X.Scale, 1) -- temperature: red at the right end
		expect.equal(red2.Position.X.Scale, 0) -- fuel: red at the left
		local green1, green2 = find(row1, "Green") :: Frame, find(row2, "Green") :: Frame
		expect.near(green1.Size.X.Scale + red1.Size.X.Scale, 1)
		expect.near(green2.Position.X.Scale, red2.Size.X.Scale)
		expect.equal(find(row1, "Limit").Text, "600 °C")
		expect.equal(row2:FindFirstChild("Limit", true), nil)
		-- the tick sits where green meets red
		expect.near(find(row1, "Tick").Position.X.Scale, red1.Position.X.Scale)
		expect.near(find(row2, "Tick").Position.X.Scale, red2.Size.X.Scale)
		p:Destroy()
	end)

	t.test("build: an icon for every stat, none for a stat it has no icon for", function()
		local p = part()
		local gui = NormsPoster.build(p, {
			{ Stat = "Radiation", Text = "RADIATION:", Limit = "5.00 mSv/h", Side = "Max" },
			{ Stat = "Mystery", Text = "MYSTERY: below 1", Limit = "1", Side = "Max" },
		})
		expect.truthy(#find(find(gui, "Row1"), "Icon"):GetChildren() > 0)
		expect.equal(find(gui, "Row2"):FindFirstChild("Icon", true), nil)
		expect.equal(find(find(gui, "Row2"), "Text").Text, "MYSTERY: below 1")
		p:Destroy()
	end)

	t.test("build again replaces the poster: one SurfaceGui", function()
		local p = part()
		NormsPoster.build(p, ROWS)
		local gui = NormsPoster.build(p, ROWS)
		local guis = 0
		for _, child in p:GetChildren() do
			if child:IsA("SurfaceGui") then
				guis += 1
			end
		end
		expect.equal(guis, 1)
		expect.equal(gui.Parent, p)
		p:Destroy()
	end)

	-- the pixel icons

	t.test("every icon is a 16 x 16 grid of the poster's colours", function()
		local count = 0
		for name, grid in NormsPoster.ICONS do
			count += 1
			expect.equal(#grid, 16)
			for y, row in grid do
				assert(#row == 16, name .. " row " .. y .. " is " .. #row .. " wide")
			end
			for _, run in PixelArt.runs(grid) do
				assert(NormsPoster.COLORS[run.Key], name .. ": unknown colour " .. run.Key)
			end
		end
		expect.equal(count, 6) -- five stats and the warning sign
	end)
end
