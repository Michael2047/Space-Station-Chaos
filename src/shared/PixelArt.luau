--!strict
-- Pixel icons written as text: a grid of rows, one character per pixel ("." = empty, any other
-- character = a key in the colour table). Drawn with one Frame per run of same-coloured pixels in a
-- row, so a 16 x 16 icon takes a few dozen frames, not 256. No images to upload, and the icons keep
-- the game's chunky pixel look.

export type Run = { X: number, Y: number, Width: number, Key: string }

local PixelArt = {}

-- Runs of the same key in each row, left to right, top to bottom. X / Y are 0-based pixels.
function PixelArt.runs(grid: { string }): { Run }
	local runs: { Run } = {}
	for y, row in grid do
		local x = 1
		while x <= #row do
			local key = string.sub(row, x, x)
			local from = x
			while x < #row and string.sub(row, x + 1, x + 1) == key do
				x += 1
			end
			if key ~= "." then
				table.insert(runs, { X = from - 1, Y = y - 1, Width = x - from + 1, Key = key })
			end
			x += 1
		end
	end
	return runs
end

-- A transparent frame the size of the grid (pixelSize px per pixel) holding the pixels.
-- An unknown colour key is an error: it is a typo in the icon.
function PixelArt.draw(grid: { string }, colors: { [string]: Color3 }, pixelSize: number): Frame
	local runs = PixelArt.runs(grid)
	for _, run in runs do -- check every key first, so a bad icon leaves no half-built frame
		assert(colors[run.Key], "PixelArt: no colour for '" .. run.Key .. "'")
	end
	local width = 0
	for _, row in grid do
		width = math.max(width, #row)
	end
	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.Size = UDim2.fromOffset(width * pixelSize, #grid * pixelSize)
	icon.BackgroundTransparency = 1
	icon.BorderSizePixel = 0
	for _, run in runs do
		local pixel = Instance.new("Frame")
		pixel.Name = "Px"
		pixel.Position = UDim2.fromOffset(run.X * pixelSize, run.Y * pixelSize)
		pixel.Size = UDim2.fromOffset(run.Width * pixelSize, pixelSize)
		pixel.BackgroundColor3 = colors[run.Key]
		pixel.BorderSizePixel = 0
		pixel.Parent = icon
	end
	return icon
end

return PixelArt
