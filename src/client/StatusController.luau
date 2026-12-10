--!strict
-- The three status bars under the task panel (HUD left column, HudKit; on a phone under the team
-- money in the right column):
--   health  "85 / 100"              green, yellow when low, red when critical (Config.Hud)
--   RAD     "RAD: 15% | SUIT: 60%"  fills to the worse of body and suit, coloured by its level; from
--           Config.Radiation.BarAlarmFrom % on the body its outline pulses red
--   sleep   "18%"                   mental exhaustion (the dark edges / blinks: MindController)
-- Roblox's own health bar is switched off. Reads the Humanoid and the player attributes
-- RadiationBody / RadiationSuit / Exhaustion; decides nothing itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Exhaustion = require(ReplicatedStorage.Shared.Exhaustion)
local Hud = require(ReplicatedStorage.Shared.Hud)
local Palette = require(ReplicatedStorage.Shared.Palette)
local Radiation = require(ReplicatedStorage.Shared.Radiation)

local HudKit = require(script.Parent.HudKit)

local SLEEP_COLOR = Color3.fromRGB(150, 110, 255)
local HEALTH_COLORS = { Good = Palette.StatusGreen, Low = Palette.HazardYellow, Critical = Palette.AlarmRed }
local RADIATION_COLORS = { Low = Palette.HazardYellow, Medium = Palette.RustOrange, High = Palette.AlarmRed }

local StatusController = {}

function StatusController.start()
	local player = Players.LocalPlayer
	local hudCfg = Config.Hud
	-- under the task panel; on a phone under the money (top right: user, 2026-12-08)
	local phone = Hud.isPhone(UserInputService.TouchEnabled, UserInputService.KeyboardEnabled)
	local column = HudKit.statusColumn(player:WaitForChild("PlayerGui"), phone)

	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false) -- our own bar instead
	end)

	-- a phone: narrow bars, as wide as their text (user, 2026-12-08)
	local health = HudKit.makeBar("Health", phone)
	local radiation = HudKit.makeBar("Radiation", phone)
	local sleep = HudKit.makeBar("Sleep", phone)
	for order, bar in { health, radiation, sleep } do
		bar.Frame.LayoutOrder = 1 + order -- under the task panel (1)
		bar.Frame:SetAttribute("TourArea", ({ "Health", "Radiation", "Sleep" })[order]) -- the training's HUD tour
		bar.Frame.Parent = column
	end

	-- health: follows the current character's Humanoid
	local humanoidConnections: { RBXScriptConnection } = {}
	local function showHealth(humanoid: Humanoid?)
		local value = if humanoid then humanoid.Health else nil
		local max = if humanoid then humanoid.MaxHealth else nil
		local share = Hud.share(value, max)
		HudKit.setBar(health, share, Hud.healthText(value, max), HEALTH_COLORS[Hud.healthLevel(share, hudCfg)])
	end
	local function watchCharacter(character: Model?)
		for _, connection in humanoidConnections do
			connection:Disconnect()
		end
		table.clear(humanoidConnections)
		local humanoid = character and character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			local function refresh()
				showHealth(humanoid)
			end
			table.insert(humanoidConnections, humanoid.HealthChanged:Connect(refresh))
			table.insert(humanoidConnections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(refresh))
			refresh()
		else
			showHealth(nil)
		end
	end
	player.CharacterAdded:Connect(watchCharacter)
	task.spawn(watchCharacter, player.Character)

	local function showRadiation()
		local suit, body = player:GetAttribute("RadiationSuit"), player:GetAttribute("RadiationBody")
		local value = Hud.radiationValue(suit, body)
		local level = Radiation.barLevel(value, Config.Radiation)
		HudKit.setBar(radiation, Hud.share(value, Config.Radiation.Max), Hud.radiationText(suit, body, phone), RADIATION_COLORS[level])
		HudKit.setRadiationIcon(radiation, Hud.wearingSuit(suit)) -- a helmet while the suit is on
		HudKit.setBarAlarm(radiation, Radiation.barAlarm(body, Config.Radiation)) -- a sick body: the outline pulses red
	end

	local function showSleep()
		local cfg = Config.Exhaustion
		local raw = player:GetAttribute("Exhaustion")
		local value = if type(raw) == "number" and raw == raw then math.clamp(raw, 0, cfg.Max) else 0
		HudKit.setBar(sleep, Hud.share(value, cfg.Max), Exhaustion.percentText(value), SLEEP_COLOR)
	end

	player.AttributeChanged:Connect(function(name: string)
		if name == "RadiationSuit" or name == "RadiationBody" then
			showRadiation()
		elseif name == "Exhaustion" then
			showSleep()
		end
	end)
	showRadiation()
	showSleep()
end

return StatusController
