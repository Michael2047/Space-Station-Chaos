--!strict
-- Client side of darts (DartsServer). "Start" (board): the camera looks at the dartboard from the
-- throw line, a crosshair follows the mouse (or the last touch) on the board and sways a little;
-- a click / tap sends "Throw" with the aim in board coordinates (Shared.Darts). The server scatters
-- and scores the dart and answers "Hit" (label, points, left, total), then "Done" (total, relief)
-- or "Close". Q or the Quit button leaves mid-round ("Quit"). The client only aims; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Darts = require(ReplicatedStorage.Shared.Darts)
local Palette = require(ReplicatedStorage.Shared.Palette)
local PanelKit = require(script.Parent.PanelKit)

local HIT_SHOW = 0.9 -- seconds the last hit stays on screen

export type Ui = { Gui: ScreenGui, Crosshair: Frame, Info: TextLabel, Quit: TextButton, Hit: TextLabel }

local GameWindow = require(script.Parent.GameWindow)

local DartsController = {}

-- The hidden aiming view: a crosshair, a score line at the top and a Quit button. Quit is Modal,
-- which frees the mouse (locked to the middle in first person) while aiming.
function DartsController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "DartsGui"
	GameWindow.mark(gui) -- the training panel hides while it is open, the power window closes
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 25
	gui.IgnoreGuiInset = true

	-- the crosshair: a yellow ring with a cross, all with the dark outline
	local cross = Instance.new("Frame")
	cross.Name = "Crosshair"
	cross.AnchorPoint = Vector2.new(0.5, 0.5)
	cross.Size = UDim2.fromOffset(30, 30)
	cross.BackgroundTransparency = 1
	cross.Parent = gui
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.Size = UDim2.fromScale(1, 1)
	ring.BackgroundTransparency = 1
	local ringRound = Instance.new("UICorner")
	ringRound.CornerRadius = UDim.new(0.5, 0)
	ringRound.Parent = ring
	local ringLine = Instance.new("UIStroke")
	ringLine.Color = Palette.HazardYellow
	ringLine.Thickness = 3
	ringLine.Parent = ring
	ring.Parent = cross
	for _, size in { UDim2.fromOffset(44, 3), UDim2.fromOffset(3, 44) } do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromScale(0.5, 0.5)
		line.Size = size
		line.BorderSizePixel = 0
		line.BackgroundColor3 = Palette.HazardYellow
		local edge = Instance.new("UIStroke")
		edge.Color = Palette.Outline
		edge.Thickness = 1
		edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		edge.Parent = line
		line.Parent = cross
	end

	-- the score plate at the top
	local info = Instance.new("TextLabel")
	info.Name = "Info"
	info.AnchorPoint = Vector2.new(0.5, 0)
	info.Position = UDim2.new(0.5, 0, 0, 60)
	info.Size = UDim2.fromOffset(440, 40)
	info.BackgroundColor3 = Palette.Graphite
	info.TextSize = 20
	info.Text = ""
	PanelKit.text(info, "num")
	info.TextColor3 = Palette.HazardYellow
	local infoRound = Instance.new("UICorner")
	infoRound.CornerRadius = UDim.new(0, 5)
	infoRound.Parent = info
	local infoEdge = Instance.new("UIStroke")
	infoEdge.Color = Palette.Outline
	infoEdge.Thickness = 3
	infoEdge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	infoEdge.Parent = info
	info.Parent = gui

	-- the last hit pops up under the plate
	local hit = Instance.new("TextLabel")
	hit.Name = "Hit"
	hit.AnchorPoint = Vector2.new(0.5, 0)
	hit.Position = UDim2.new(0.5, 0, 0, 112)
	hit.Size = UDim2.fromOffset(320, 52)
	hit.BackgroundTransparency = 1
	hit.Rotation = 3
	hit.TextSize = 44
	hit.FontFace = PanelKit.FONT_TITLE
	hit.TextColor3 = Palette.StatusGreen
	hit.TextStrokeColor3 = Palette.Outline
	hit.TextStrokeTransparency = 0
	hit.Visible = false
	hit.Parent = gui

	local quit = Instance.new("TextButton")
	quit.Name = "Quit"
	quit.AnchorPoint = Vector2.new(0.5, 1)
	quit.Position = UDim2.new(0.5, 0, 1, -40)
	quit.Size = UDim2.fromOffset(160, 40)
	quit.TextSize = 20
	quit.Text = "Quit (Q)"
	PanelKit.button(quit, "dim")
	quit.Modal = true
	quit.Parent = gui
	return { Gui = gui, Crosshair = cross, Info = info, Quit = quit, Hit = hit }
end

-- The aiming camera: ViewDistance in front of the board's face (depth = half its thickness),
-- looking at the centre.
function DartsController.cameraCFrame(board: CFrame, depth: number, cfg: any): CFrame
	local into = board.RightVector -- the front is the board part's -X face
	local centre = board.Position - into * depth
	return CFrame.lookAt(centre - into * cfg.ViewDistance, centre)
end

-- The aim's sway at time `t` (seconds): a slow figure of eight, at most SwayAmount studs.
function DartsController.sway(t: number, cfg: any): (number, number)
	local w = 2 * math.pi * cfg.SwaySpeed
	local x, y = math.sin(w * t), math.sin(2 * w * t) * 0.5
	local k = cfg.SwayAmount / math.sqrt(1.25)
	return x * k, y * k
end

-- "Darts 2/3  |  Total 45  |  Last: T20"
function DartsController.infoText(left: number, total: number, last: string?, cfg: any): string
	local text = string.format("Darts %d/%d  |  Total %d", left, cfg.DartsPerRound, total)
	if last then
		text ..= "  |  Last: " .. last
	end
	return text
end

function DartsController.start()
	local cfg = Config.Darts
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DartsEvent") :: RemoteEvent
	local ui = DartsController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local board: BasePart? = nil
	local pointer: Vector2? = nil -- the last mouse / touch position on screen
	local startedAt = 0
	local left, total, last = cfg.DartsPerRound, 0, nil :: string?
	local savedType: Enum.CameraType? = nil
	local savedCFrame: CFrame? = nil
	local connection: RBXScriptConnection? = nil
	local round = 0 -- a new round cancels the old round's delayed close
	local hitShown = 0 -- a new hit cancels the old one's delayed hide

	-- the aim on the board (with sway) and its point on screen
	local function aim(): (number?, number?, Vector3?)
		local camera = workspace.CurrentCamera
		if board == nil or camera == nil then
			return nil, nil, nil
		end
		local at = pointer or camera.ViewportSize / 2
		local ray = camera:ViewportPointToRay(at.X, at.Y)
		local depth = board.Size.X / 2
		local x, y = Darts.rayToBoard(board.CFrame, depth, ray.Origin, ray.Direction)
		if x == nil or y == nil then
			return nil, nil, nil
		end
		local sx, sy = DartsController.sway(os.clock() - startedAt, cfg)
		x, y = x + sx, y + sy
		return x, y, Darts.toWorld(board.CFrame, x, y, depth)
	end

	local function close()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		board = nil
		ui.Gui.Enabled = false
		ui.Hit.Visible = false
		local camera = workspace.CurrentCamera
		if camera and savedType then
			camera.CameraType = savedType
			if savedCFrame then
				camera.CFrame = savedCFrame
			end
		end
		savedType, savedCFrame = nil, nil
	end

	local function open(b: BasePart)
		if board then
			close()
		end
		round += 1
		board = b
		pointer = nil
		startedAt = os.clock()
		left, total, last = cfg.DartsPerRound, 0, nil
		ui.Info.Text = DartsController.infoText(left, total, last, cfg)
		ui.Gui.Enabled = true
		local camera = workspace.CurrentCamera
		savedType, savedCFrame = camera.CameraType, camera.CFrame
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = DartsController.cameraCFrame(b.CFrame, b.Size.X / 2, cfg)
		connection = RunService.RenderStepped:Connect(function()
			local _, _, world = aim()
			local cam = workspace.CurrentCamera
			if world and cam then
				local screen = cam:WorldToViewportPoint(world)
				ui.Crosshair.Visible = true
				ui.Crosshair.Position = UDim2.fromOffset(screen.X, screen.Y)
			else
				ui.Crosshair.Visible = false
			end
		end)
	end

	ui.Quit.Activated:Connect(function()
		remote:FireServer("Quit")
		close()
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			pointer = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if board == nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Q then
			remote:FireServer("Quit")
			close()
			return
		end
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if input.UserInputType == Enum.UserInputType.Touch then
				pointer = Vector2.new(input.Position.X, input.Position.Y)
			end
			local x, y = aim()
			if x and y and left > 0 then
				remote:FireServer("Throw", x, y)
			end
		end
	end)

	remote.OnClientEvent:Connect(function(action: string, a: any, b: any, c: any, d: any)
		if action == "Start" and typeof(a) == "Instance" and a:IsA("BasePart") then
			open(a)
		elseif action == "Hit" then
			last, left, total = a, c, d
			ui.Info.Text = DartsController.infoText(left, total, if b and b > 0 then string.format("%s (%d)", last, b) else last, cfg)
			-- the hit pops up for a moment: green for points, red for a miss
			local scored = type(b) == "number" and b > 0
			ui.Hit.Text = if scored then string.format("%s  +%d", tostring(a), b) else "MISS"
			ui.Hit.TextColor3 = if scored then Palette.StatusGreen else Palette.AlarmRed
			ui.Hit.Visible = true
			hitShown += 1
			local mine = hitShown
			task.delay(HIT_SHOW, function()
				if hitShown == mine then
					ui.Hit.Visible = false
				end
			end)
		elseif action == "Done" then
			ui.Info.Text = string.format("Round over: %d points", a)
			local thisRound = round
			task.delay(1.2, function()
				if round == thisRound then
					close()
				end
			end)
		elseif action == "Close" then
			close()
		end
	end)
	player.CharacterRemoving:Connect(close)
end

return DartsController
