-- Tests for ReplicatedStorage.Shared.PixelArt: pixel icons written as text grids, drawn with one
-- frame per run of same-coloured pixels in a row.
return function(t)
	local PixelArt = require(game:GetService("ReplicatedStorage").Shared.PixelArt)
	local expect = t.expect

	local K, Y = Color3.fromRGB(0, 0, 0), Color3.fromRGB(255, 200, 0)

	-- runs: 0-based X / Y, Width in pixels, the colour key; "." is an empty pixel

	t.test("runs: one run per stretch of the same colour in a row, '.' is empty", function()
		local runs = PixelArt.runs({ "kky.", ".yyk" })
		expect.equal(#runs, 4)
		local want = {
			{ 0, 0, 2, "k" },
			{ 2, 0, 1, "y" },
			{ 1, 1, 2, "y" },
			{ 3, 1, 1, "k" },
		}
		for i, w in want do
			expect.equal(runs[i].X, w[1])
			expect.equal(runs[i].Y, w[2])
			expect.equal(runs[i].Width, w[3])
			expect.equal(runs[i].Key, w[4])
		end
	end)

	t.test("runs of an empty grid or empty rows is empty", function()
		expect.equal(#PixelArt.runs({}), 0)
		expect.equal(#PixelArt.runs({ "....", "" }), 0)
	end)

	-- draw: a transparent frame the size of the grid, a frame per run

	t.test("draw: a frame of the grid's size with a pixel frame per run", function()
		local icon = PixelArt.draw({ "kk", "y." }, { k = K, y = Y }, 4)
		expect.equal(icon.Size, UDim2.fromOffset(8, 8))
		expect.equal(icon.BackgroundTransparency, 1)
		local pixels = icon:GetChildren()
		expect.equal(#pixels, 2)
		table.sort(pixels, function(a, b)
			return (a :: Frame).Position.Y.Offset < (b :: Frame).Position.Y.Offset
		end)
		local top, bottom = pixels[1] :: Frame, pixels[2] :: Frame
		expect.equal(top.Position, UDim2.fromOffset(0, 0))
		expect.equal(top.Size, UDim2.fromOffset(8, 4))
		expect.equal(top.BackgroundColor3, K)
		expect.equal(top.BorderSizePixel, 0)
		expect.equal(bottom.Position, UDim2.fromOffset(0, 4))
		expect.equal(bottom.Size, UDim2.fromOffset(4, 4))
		expect.equal(bottom.BackgroundColor3, Y)
		icon:Destroy()
	end)

	t.test("draw: an unknown colour key is an error (a typo in an icon)", function()
		expect.throws(function()
			PixelArt.draw({ "kq" }, { k = K }, 2)
		end)
	end)
end
