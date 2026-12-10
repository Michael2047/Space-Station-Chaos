--!strict
-- Client side of the pressure release mini game at the basement regulator (PressureGauge).
-- The server opens it (BasementEvent "OpenGauge", startTime, zone) and judges every click;
-- this only draws the swinging needle and sends ("GaugeClick", serverTimeOfTheClick).
-- Click/tap RELEASE or the gauge (or press Space) while the needle is in the green zone.
-- The press counts the moment the button goes down (not on release), and the hit/miss shows at
-- once (PressureGauge.isHitAt, the server's own rule); the server's answer then confirms it.
-- On small (phone) screens the window shrinks to fit.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local PressureGauge = require(ReplicatedStorage.Shared.PressureGauge)

local PanelKit = require(script.Parent.PanelKit)
local Palette = require(ReplicatedStorage.Shared.Palette)

local CLOSE_DISTANCE_EXTRA = 3 -- studs beyond UseRange before the window closes on its own
local FLASH_SECONDS = 0.35
local HIT_COLOR = Palette.StatusGreen
local MISS_COLOR = Palette.AlarmRed
local TEXT_COLOR = Palette.PaperCream
local TOP = PanelKit.TOP + 12
local SPACE_ACTION = "PressureGaugeRelease"
local ANSWER_TIMEOUT = 1 -- seconds to wait for the server's answer before allowing a new press

local GaugeController = {}

GaugeController.WINDOW_SIZE = Vector2.new(460, 232) -- fits a phone at full size (PhoneWindows_Test)

export type Ui = {
	Gui: ScreenGui,
	Window: Frame,
	Close: TextButton,
	Bar: Frame,
	Zone: Frame,
	Needle: Frame,
	Progress: TextLabel,
	Release: TextButton,
}

-- The press counts when the mouse button goes down or a finger touches (InputBegan).
-- input: an InputObject (or a stand-in with UserInputType in tests).
function GaugeController.isPress(input: { UserInputType: Enum.UserInputType }): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- Builds the (hidden) window. The close button is Modal: while the window is open it frees the
-- mouse, which is otherwise locked to the middle of the screen in first person.
function GaugeController.makeGui(): Ui
	local panel = PanelKit.makeWindow({
		GuiName = "GaugeGui",
		Size = GaugeController.WINDOW_SIZE,
		Title = "Pressure release",
		Tag = "PRV-01",
		DisplayOrder = 10, -- above the HUD (day label, radiation bar)
	})
	local gui, window, close = panel.Gui, panel.Window, panel.Close

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(24, TOP)
	bar.Size = UDim2.new(1, -48, 0, 40)
	PanelKit.screen(bar)
	bar.Active = true -- a big target for fingers: tapping the gauge counts too
	bar.Parent = window

	local zone = Instance.new("Frame")
	zone.Name = "Zone"
	zone.Size = UDim2.fromScale(0.15, 1)
	zone.BackgroundColor3 = HIT_COLOR
	zone.BorderSizePixel = 0
	zone.Parent = bar

	local needle = Instance.new("Frame")
	needle.Name = "Needle"
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromScale(0, 0.5)
	needle.Size = UDim2.new(0, 6, 1, 16)
	needle.BackgroundColor3 = TEXT_COLOR
	needle.BorderSizePixel = 0
	needle.ZIndex = 2
	needle.Parent = bar

	local progress = Instance.new("TextLabel")
	progress.Position = UDim2.fromOffset(24, TOP + 52)
	progress.Size = UDim2.new(1, -48, 0, 30)
	progress.BackgroundTransparency = 1
	progress.TextSize = 22
	PanelKit.text(progress, "num")
	progress.Parent = window

	local release = Instance.new("TextButton")
	release.AnchorPoint = Vector2.new(0.5, 0)
	release.Position = UDim2.new(0.5, 0, 0, TOP + 90)
	release.Size = UDim2.fromOffset(260, 56)
	release.TextSize = 26
	release.Text = "RELEASE"
	PanelKit.button(release)
	release.Parent = window

	return {
		Gui = gui,
		Window = window,
		Close = close,
		Bar = bar,
		Zone = zone,
		Needle = needle,
		Progress = progress,
		Release = release,
	}
end

function GaugeController.placeZone(ui: Ui, center: number, width: number)
	ui.Zone.Position = UDim2.fromScale(center - width / 2, 0)
	ui.Zone.Size = UDim2.fromScale(width, 1)
end

function GaugeController.placeNeedle(ui: Ui, position: number)
	ui.Needle.Position = UDim2.fromScale(position, 0.5)
end

local function regulatorPart(): BasePart?
	local base = workspace:FindFirstChild("Ship")
	local rooms = base and base:FindFirstChild("Rooms")
	local basement = rooms and rooms:FindFirstChild("EngineeringDeck")
	local props = basement and basement:FindFirstChild("Props")
	local part = props and props:FindFirstChild("PressureRegulator")
	return if part and part:IsA("BasePart") then part else nil
end

function GaugeController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BasementEvent") :: RemoteEvent
	local cfg = Config.Basement

	local ui = GaugeController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local startTime = 0
	local zone = 0.5
	local hits = 0
	local lastPress: number? = nil
	local waiting = false -- a press was sent; the server's answer (and the new zone) is on its way
	local regulator: BasePart? = nil
	local flashToken = 0

	local function showProgress(hits: number)
		ui.Progress.Text = PressureGauge.progressText(hits, cfg.GaugeHits)
	end

	local function flash(color: Color3)
		flashToken += 1
		local token = flashToken
		ui.Progress.TextColor3 = color
		ui.Needle.BackgroundColor3 = color
		task.delay(FLASH_SECONDS, function()
			if token == flashToken then
				ui.Progress.TextColor3 = TEXT_COLOR
				ui.Needle.BackgroundColor3 = TEXT_COLOR
			end
		end)
	end

	-- while the window is open: Space releases (instead of jumping) and the regulator's E prompt
	-- is hidden on this client, so pressing E does not restart the game
	local hiddenPrompt: ProximityPrompt? = nil
	local function setPlaying(on: boolean)
		local prompt = regulator and regulator:FindFirstChildOfClass("ProximityPrompt")
		if on and prompt then
			prompt.Enabled = false
			hiddenPrompt = prompt
		elseif not on and hiddenPrompt then
			hiddenPrompt.Enabled = true
			hiddenPrompt = nil
		end
	end

	local function closeWindow(tellServer: boolean)
		if not ui.Gui.Enabled then
			return
		end
		ui.Gui.Enabled = false
		ContextActionService:UnbindAction(SPACE_ACTION)
		setPlaying(false)
		UserInputService.MouseIconEnabled = false -- first person: the crosshair dot is the cursor
		if tellServer then
			remote:FireServer("CloseGauge")
		end
	end

	local function press()
		if not ui.Gui.Enabled then
			return
		end
		local now = workspace:GetServerTimeNow()
		-- same cooldown as the server, so a press the server would ignore is not shown as a hit;
		-- and no press while the new zone is still on its way (it would aim at the old one)
		if lastPress ~= nil then
			local since = now - lastPress
			if since < cfg.GaugeClickCooldown or (waiting and since < ANSWER_TIMEOUT) then
				return
			end
		end
		lastPress = now
		remote:FireServer("GaugeClick", now)
		-- show the result at once with the server's own rule; its answer confirms or corrects it
		local hit = PressureGauge.isHitAt(startTime, zone, now, cfg)
		hits = if hit then hits + 1 else 0
		showProgress(hits)
		flash(if hit then HIT_COLOR else MISS_COLOR)
		if not hit then
			PanelKit.flashError(ui.Window)
		end
		waiting = true
		ui.Zone.BackgroundTransparency = 0.7 -- the next zone comes with the answer
	end

	for _, target in { ui.Release, ui.Bar } :: { GuiObject } do
		target.InputBegan:Connect(function(input: InputObject)
			if GaugeController.isPress(input) then
				press()
			end
		end)
	end
	ui.Close.Activated:Connect(function()
		closeWindow(true)
	end)

	remote.OnClientEvent:Connect(function(kind: any, a: any, b: any, c: any)
		if kind == "OpenGauge" and type(a) == "number" and type(b) == "number" then
			startTime = a
			zone = b
			hits = 0
			lastPress = nil
			waiting = false
			ui.Zone.BackgroundTransparency = 0
			GaugeController.placeZone(ui, b, cfg.GaugeZoneWidth)
			showProgress(0)
			regulator = regulatorPart()
			ui.Gui.Enabled = true
			UserInputService.MouseIconEnabled = true
			setPlaying(true)
			ContextActionService:BindActionAtPriority(SPACE_ACTION, function(_, state: Enum.UserInputState)
				if state == Enum.UserInputState.Begin then
					press()
				end
				return Enum.ContextActionResult.Sink -- no jumping while playing
			end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Space)
		elseif kind == "Gauge" and type(b) == "number" and type(c) == "number" then
			-- the server's word is final: fix the shown result only if the guess was wrong
			if b ~= hits then
				hits = b
				showProgress(hits)
				if a == "Hit" or a == "Miss" then
					flash(if a == "Miss" then MISS_COLOR else HIT_COLOR)
				end
			end
			zone = c
			waiting = false
			ui.Zone.BackgroundTransparency = 0
			GaugeController.placeZone(ui, c, cfg.GaugeZoneWidth)
		elseif kind == "CloseGauge" then
			closeWindow(false)
		end
	end)

	RunService.RenderStepped:Connect(function()
		if not ui.Gui.Enabled then
			return
		end
		GaugeController.placeNeedle(ui, PressureGauge.needle(startTime, workspace:GetServerTimeNow(), cfg.GaugePeriod))
		-- walking away (or dying) closes the window
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local far = true
		if regulator and root and root:IsA("BasePart") then
			far = (regulator.Position - root.Position).Magnitude > cfg.UseRange + CLOSE_DISTANCE_EXTRA
		end
		if far then
			closeWindow(true)
		end
	end)
end

return GaugeController
