--!strict
-- The dead player's screen (rules: Shared.Death). While the Player attribute Dead is set: a dark
-- banner, a REVIVE button (Robux developer product, or a saved revive) and arrows to watch your own
-- body (first) and the living teammates. The camera follows the watched one in third person: hold the right mouse
-- button to turn around them, the mouse wheel zooms (Config.Death.Spectate*Zoom). The Robux purchase is granted on the
-- server (DeathServer ProcessReceipt); the client only opens Roblox's purchase prompt.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Death = require(ReplicatedStorage.Shared.Death)

export type Ui = {
	Gui: ScreenGui,
	Title: TextLabel,
	Hint: TextLabel,
	Revive: TextButton,
	Prev: TextButton,
	Next: TextButton,
	Watching: TextLabel,
	Countdown: TextLabel,
}

export type View = {
	Credits: number,
	Robux: number,
	CanBuy: boolean, -- the Robux product exists
	Watching: string?,
	Countdown: number?, -- seconds until the round ends (everyone dead)
}

-- Something to watch while dead: your own body or a living teammate.
export type Target = { Label: string, Subject: Instance }

local BODY_LABEL = "Your body"

local DeathController = {}

-- What the arrows go through: your own body first (body: its Humanoid, nil when gone), then the
-- living teammates.
function DeathController.watchTargets(body: Instance?, teammates: { Target }): { Target }
	local list: { Target } = {}
	if body then
		table.insert(list, { Label = BODY_LABEL, Subject = body })
	end
	for _, target in teammates do
		table.insert(list, target)
	end
	return list
end

local function label(parent: Instance, size: number, color: Color3, font: Enum.Font): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.TextColor3 = color
	l.Font = font
	l.TextSize = size
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBlack
	b.TextSize = 18
	b.Text = text
	b.Modal = true -- frees the mouse in first person while the dead screen is shown
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = b
	b.Parent = parent
	return b
end

function DeathController.makeGui(): Ui
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeathGui"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 40

	local top = Instance.new("Frame")
	top.Size = UDim2.new(1, 0, 0, 120)
	top.BackgroundColor3 = Color3.fromRGB(40, 0, 0)
	top.BackgroundTransparency = 0.25
	top.BorderSizePixel = 0
	top.Parent = gui

	local title = label(top, 36, Color3.fromRGB(255, 80, 80), Enum.Font.GothamBlack)
	title.Position = UDim2.fromOffset(0, 14)
	title.Size = UDim2.new(1, 0, 0, 44)
	title.Text = "YOU DIED"

	local hint = label(top, 16, Color3.fromRGB(230, 230, 230), Enum.Font.GothamMedium)
	hint.Position = UDim2.fromOffset(0, 60)
	hint.Size = UDim2.new(1, 0, 0, 22)
	hint.Text = string.format(
		"A teammate can bring you back with a Defibrillator (Storage terminal, ⚡ %d)",
		(function()
			for _, entry in Config.Shop.Catalog do
				if entry.Id == "Defibrillator" then
					return entry.Price
				end
			end
			return 0
		end)()
	)

	local countdown = label(top, 18, Color3.fromRGB(255, 200, 60), Enum.Font.GothamBold)
	countdown.Name = "Countdown"
	countdown.Position = UDim2.fromOffset(0, 86)
	countdown.Size = UDim2.new(1, 0, 0, 24)

	local revive = button(gui, "REVIVE", Color3.fromRGB(40, 150, 80))
	revive.Name = "Revive"
	revive.AnchorPoint = Vector2.new(0.5, 1)
	revive.Position = UDim2.new(0.5, 0, 1, -40)
	revive.Size = UDim2.fromOffset(280, 54)

	local prev = button(gui, "<", Color3.fromRGB(60, 60, 70))
	prev.Name = "Prev"
	prev.AnchorPoint = Vector2.new(1, 1)
	prev.Position = UDim2.new(0.5, -160, 1, -40)
	prev.Size = UDim2.fromOffset(54, 54)

	local nextButton = button(gui, ">", Color3.fromRGB(60, 60, 70))
	nextButton.Name = "Next"
	nextButton.AnchorPoint = Vector2.new(0, 1)
	nextButton.Position = UDim2.new(0.5, 160, 1, -40)
	nextButton.Size = UDim2.fromOffset(54, 54)

	local watching = label(gui, 16, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	watching.Name = "Watching"
	watching.AnchorPoint = Vector2.new(0.5, 1)
	watching.Position = UDim2.new(0.5, 0, 1, -102)
	watching.Size = UDim2.fromOffset(400, 24)

	return { Gui = gui, Title = title, Hint = hint, Revive = revive, Prev = prev, Next = nextButton, Watching = watching, Countdown = countdown }
end

-- The watched teammate after pressing an arrow (step -1 / +1); wraps around, 0 when nobody is left.
function DeathController.nextIndex(current: number, step: number, count: number): number
	if count <= 0 then
		return 0
	end
	local i = if current >= 1 and current <= count then current else (if step > 0 then 0 else 1)
	return (i - 1 + step) % count + 1
end

export type ZoomLimits = { Min: number, Max: number }

-- The spectator camera's zoom. Roblox's camera keeps its distance between the player's
-- CameraMin/MaxZoomDistance, so a minimum above the current distance pushes it out. target: the
-- Player (tests pass a table with the same two fields); cfg: Config.Death.
-- Dying: out of first person to SpectateStartZoom, at most SpectateMaxZoom. Returns the limits from
-- before, for restoreZoom.
function DeathController.startSpectateZoom(target: any, cfg: any): ZoomLimits
	local saved = { Min = target.CameraMinZoomDistance, Max = target.CameraMaxZoomDistance }
	target.CameraMaxZoomDistance = cfg.SpectateMaxZoom
	target.CameraMinZoomDistance = cfg.SpectateStartZoom
	return saved
end

-- A moment later (once the camera moved out): the wheel may zoom in down to SpectateMinZoom.
function DeathController.releaseStartZoom(target: any, cfg: any)
	target.CameraMinZoomDistance = cfg.SpectateMinZoom
end

-- Revived: the limits from before the death (first person again).
function DeathController.restoreZoom(target: any, saved: ZoomLimits?)
	if saved == nil then
		return
	end
	target.CameraMaxZoomDistance = saved.Max
	target.CameraMinZoomDistance = saved.Min
end

function DeathController.draw(ui: Ui, view: View)
	ui.Revive.Text = Death.reviveButtonText(view.Credits, view.Robux)
	ui.Revive.Visible = view.Credits > 0 or view.CanBuy
	ui.Watching.Text = if view.Watching then "Watching: " .. view.Watching else "Nobody to watch"
	ui.Countdown.Text = Death.countdownText(view.Countdown)
end

function DeathController.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DeathEvent") :: RemoteEvent
	local dayState = ReplicatedStorage:WaitForChild("DayState")
	local cfg = Config.Death

	local ui = DeathController.makeGui()
	ui.Gui.Parent = player:WaitForChild("PlayerGui")

	local watchIndex = 0

	local function livingTeammates(): { DeathController.Target }
		local list = {}
		for _, other in Players:GetPlayers() do
			if other ~= player and other:GetAttribute("Dead") ~= true then
				local humanoid = other.Character and other.Character:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health > 0 then
					table.insert(list, { Label = other.DisplayName, Subject = humanoid })
				end
			end
		end
		return list
	end

	-- your own body, then the living teammates
	local function targets(): { DeathController.Target }
		local character = player.Character
		return DeathController.watchTargets(character and character:FindFirstChildOfClass("Humanoid"), livingTeammates())
	end

	local function credits(): number
		local c = player:GetAttribute("ReviveCredits")
		return if type(c) == "number" then c else 0
	end

	local function refresh()
		local camera = workspace.CurrentCamera
		local list = targets()
		if watchIndex < 1 or watchIndex > #list then
			watchIndex = if #list > 0 then 1 else 0
		end
		local watched = list[watchIndex]
		if watched and camera.CameraSubject ~= watched.Subject then
			camera.CameraSubject = watched.Subject :: any
		end
		local endsAt = dayState:GetAttribute("AllDeadEndsAt")
		DeathController.draw(ui, {
			Credits = credits(),
			Robux = cfg.ReviveRobux,
			CanBuy = cfg.ReviveProductId ~= 0,
			Watching = watched and watched.Label,
			Countdown = if type(endsAt) == "number" then endsAt - workspace:GetServerTimeNow() else nil,
		})
	end

	local savedZoom: DeathController.ZoomLimits? = nil -- zoom limits from before dying

	local function setDead(dead: boolean)
		ui.Gui.Enabled = dead
		UserInputService.MouseIconEnabled = dead
		if dead then
			-- third person while watching someone else (first person would put us in their head):
			-- hold the right mouse button to turn around them, the wheel zooms
			player.CameraMode = Enum.CameraMode.Classic
			if savedZoom == nil then
				savedZoom = DeathController.startSpectateZoom(player, cfg)
				task.delay(0.2, function()
					if player:GetAttribute("Dead") == true and savedZoom ~= nil then
						DeathController.releaseStartZoom(player, cfg)
					end
				end)
			end
			watchIndex = 0
			refresh()
		else
			DeathController.restoreZoom(player, savedZoom)
			savedZoom = nil
			player.CameraMode = Enum.CameraMode.LockFirstPerson
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				workspace.CurrentCamera.CameraSubject = humanoid
			end
		end
	end

	ui.Prev.Activated:Connect(function()
		watchIndex = DeathController.nextIndex(watchIndex, -1, #targets())
		refresh()
	end)
	ui.Next.Activated:Connect(function()
		watchIndex = DeathController.nextIndex(watchIndex, 1, #targets())
		refresh()
	end)
	ui.Revive.Activated:Connect(function()
		if credits() > 0 then
			remote:FireServer("UseCredit")
		elseif cfg.ReviveProductId ~= 0 then
			MarketplaceService:PromptProductPurchase(player, cfg.ReviveProductId)
		end
	end)

	player:GetAttributeChangedSignal("Dead"):Connect(function()
		setDead(player:GetAttribute("Dead") == true)
	end)
	player.CharacterAdded:Connect(function()
		if player:GetAttribute("Dead") ~= true and ui.Gui.Enabled then
			setDead(false)
		end
	end)
	setDead(player:GetAttribute("Dead") == true)

	RunService.Heartbeat:Connect(function()
		if ui.Gui.Enabled then
			refresh()
		end
	end)
end

return DeathController
