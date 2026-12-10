--!strict
-- Upgrades on the server: the upgrade terminal in the Control Room and the levels the team bought
-- with Power Money (rules: Shared.Upgrades). E on the terminal opens the upgrade window
-- (UpgradeController); the client sends "Buy" with an upgrade id over Remotes.UpgradeEvent and the
-- server checks distance, power, level and money, takes the money and installs it at once.
-- A new round (meltdown) resets every upgrade to level 0. Offline during a blackout.
-- Map parts it uses (built in Studio):
--   Rooms.Bridge.Props.UpgradeTerminal        the terminal (E)
--   Rooms.Bridge.Props.UpgradeTerminalScreen  its screen
-- FacilityState attributes (clients and ReactorServer only read them): Upgrade_<Id> = level.
-- Wear upgrades (Config.Upgrades Wear = <system>) also set that system's level in WearServer.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Reach = require(ReplicatedStorage.Shared.Reach)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local RemoteGuard = require(script.Parent.RemoteGuard)

export type EconomyApi = { money: () -> number, spend: (number) -> boolean }
export type WearApi = { setUpgradeLevel: (id: string, level: number) -> () }
export type DayApi = { dayStarted: RBXScriptSignal }

export type Api = {
	level: (id: string) -> number,
	-- the decision and, when bought, the new level
	buy: (id: any, blackout: boolean) -> (Upgrades.BuyDecision, number?),
	reset: () -> (),
}

local UpgradeServer = {}

-- What the terminal's own screen shows.
function UpgradeServer.screenText(blackout: boolean): string
	return if blackout then "OFFLINE\nNo power" else "UPGRADE TERMINAL\nPress E"
end

-- The terminal and its screen in the Control Room props (nil without the terminal).
function UpgradeServer.findTerminal(props: Instance?): (BasePart?, BasePart?)
	local terminal = props and props:FindFirstChild("UpgradeTerminal")
	if not (terminal and terminal:IsA("BasePart")) then
		return nil, nil
	end
	local screen = (props :: Instance):FindFirstChild("UpgradeTerminalScreen")
	return terminal, if screen and screen:IsA("BasePart") then screen else nil
end

-- The upgrade state with its dependencies passed in (tests use fakes).
function UpgradeServer.new(facility: Instance, economy: EconomyApi, wear: WearApi, cfg: any): Api
	local levels = Upgrades.newLevels(cfg)

	local function publish(def: Upgrades.Definition)
		local level = levels[def.Id]
		facility:SetAttribute(Upgrades.attributeName(def.Id), level)
		if def.Wear then
			wear.setUpgradeLevel(def.Wear, level)
		end
	end

	local function publishAll()
		for _, def in cfg.List do
			publish(def)
		end
	end

	publishAll()

	return {
		level = function(id: string): number
			return levels[id] or 0
		end,
		buy = function(id: any, blackout: boolean): (Upgrades.BuyDecision, number?)
			local decision = Upgrades.canBuy(id, levels, economy.money(), blackout, cfg)
			if decision ~= "Ok" then
				return decision, nil
			end
			local def = Upgrades.find(id, cfg) :: Upgrades.Definition
			local price = Upgrades.nextPrice(def, levels[def.Id]) :: number
			if not economy.spend(price) then
				return "NotEnoughMoney", nil
			end
			local level = Upgrades.buy(levels, def.Id, cfg)
			publish(def)
			return "Ok", level
		end,
		reset = function()
			for id in levels do
				levels[id] = 0
			end
			publishAll()
		end,
	}
end

function UpgradeServer.start(day: DayApi, economy: EconomyApi, wear: WearApi): Api
	local cfg = Config.Upgrades
	local facility = ReplicatedStorage.FacilityState
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local remote = ReplicatedStorage.Remotes.UpgradeEvent :: RemoteEvent
	local api = UpgradeServer.new(facility, economy, wear, cfg)

	-- a new round (after a meltdown) starts on day 1 without upgrades, like the money
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			api.reset()
		end
	end)

	local base = workspace:WaitForChild("Ship", 10)
	local rooms = base and base:FindFirstChild("Rooms")
	local controlRoom = rooms and rooms:FindFirstChild("Bridge")
	local terminal, screen = UpgradeServer.findTerminal(controlRoom and controlRoom:FindFirstChild("Props"))
	if terminal == nil then
		warn("[Upgrades] no UpgradeTerminal in ControlRoom.Props, upgrades cannot be bought")
		return api
	end
	local terminalPart = terminal :: BasePart

	local function isBlackout(): boolean
		return facility:GetAttribute("Blackout") == true
	end

	local function inRange(player: Player): boolean
		local distance = Reach.getDistance(player.Character, terminalPart.Position)
		return distance ~= nil and distance <= cfg.UseRange
	end

	-- the terminal's screen
	if screen then
		local gui = Instance.new("SurfaceGui")
		gui.Name = "UpgradeScreen"
		gui.Face = Enum.NormalId.Right -- like the ordering terminal: the screen faces the terminal's +X side
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 60
		gui.Parent = screen
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = Color3.fromRGB(10, 26, 14)
		label.TextColor3 = Color3.fromRGB(120, 255, 140)
		label.Font = Enum.Font.Code
		label.TextScaled = true
		label.Parent = gui
		local function draw()
			label.Text = UpgradeServer.screenText(isBlackout())
		end
		draw()
		facility:GetAttributeChangedSignal("Blackout"):Connect(draw)
	end

	-- E on the terminal: open the upgrade window (not during a blackout)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Upgrade terminal"
	prompt.ActionText = "Use terminal"
	prompt.MaxActivationDistance = cfg.UseRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = terminalPart
	prompt.Triggered:Connect(function(player: Player)
		if not inRange(player) then
			return
		end
		if isBlackout() then
			notice:FireClient(player, "The terminal is offline: no power")
			return
		end
		remote:FireClient(player, "Open")
	end)

	-- "Buy" from the window: the client only names the upgrade, the server checks everything
	RemoteGuard.connect(remote, function(player: Player, action: any, id: any)
		if action ~= "Buy" or type(id) ~= "string" or not inRange(player) then
			return
		end
		local decision, level = api.buy(id, isBlackout())
		if decision ~= "Ok" then
			remote:FireClient(player, "Result", false, Upgrades.resultText(decision))
			return
		end
		local def = Upgrades.find(id, cfg) :: Upgrades.Definition
		local what = def.Name .. (if Upgrades.maxLevel(def) > 1 then " level " .. tostring(level) else "")
		remote:FireClient(player, "Result", true, what .. " installed")
		notice:FireAllClients(string.format("%s installed %s", player.DisplayName, what))
	end)

	return api
end

return UpgradeServer
