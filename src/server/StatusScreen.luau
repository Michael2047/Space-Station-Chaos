--!strict
-- The text on a small status screen of a map prop (basement status boards, reactor panel).
-- The prop's map part has a small child part "Screen" sitting on the model's screen glass; the text
-- goes on its front. A part without one (an old map) gets the text on its own `face`.

local StatusScreen = {}

StatusScreen.BACKGROUND = Color3.fromHex("#0E1418") -- the models' screen glass
StatusScreen.TEXT = Color3.fromHex("#7EE04B") -- Status Green

function StatusScreen.label(part: Instance?, face: Enum.NormalId): TextLabel?
	if part == nil or not part:IsA("BasePart") then
		return nil
	end
	local screen = part:FindFirstChild("Screen")
	local target: BasePart = if screen and screen:IsA("BasePart") then screen else part
	local gui = target:FindFirstChild("StatusGui") :: SurfaceGui?
	if gui == nil then
		local made = Instance.new("SurfaceGui")
		made.Name = "StatusGui"
		made.Face = if target == part then face else Enum.NormalId.Front
		made.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		made.PixelsPerStud = 100 -- the text keeps its shape on any screen size
		made.LightInfluence = 0
		made.Parent = target
		gui = made
	end
	local existing = (gui :: SurfaceGui):FindFirstChild("Text")
	if existing and existing:IsA("TextLabel") then
		return existing
	end
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BorderSizePixel = 0
	label.BackgroundColor3 = StatusScreen.BACKGROUND
	label.TextColor3 = StatusScreen.TEXT
	label.Font = Enum.Font.Code
	label.TextScaled = true
	label.Text = ""
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 24)
	padding.PaddingRight = UDim.new(0, 24)
	padding.PaddingTop = UDim.new(0, 18)
	padding.PaddingBottom = UDim.new(0, 18)
	padding.Parent = label
	label.Parent = gui
	return label
end

return StatusScreen
