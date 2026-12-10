--!strict
-- The best player of the day (rules: Shared.Mvp, numbers: Config.Mvp).
-- Points: day tasks (DayServer taskDone) and actions other servers report with award(player, action):
-- Valve, Pressure (BasementServer), Revive (DeathServer), Rod (ReactorServer).
-- Evening: the MVP goes into the day summary (Mvp, MvpPoints), counts in the saves (MvpDays) and
-- wears a 3D crown the whole next day (until the next evening). A new round clears it all.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Mvp = require(ReplicatedStorage.Shared.Mvp)

export type DayApi = {
	taskDone: RBXScriptSignal, -- (mandatory, player?)
	onDayEnding: (() -> { [string]: any }?) -> (),
	dayStarted: RBXScriptSignal, -- (day)
	isRunning: () -> boolean,
}
export type SavesApi = {
	addMvpDay: (Player) -> (),
}
export type Api = {
	award: (Player, string) -> (), -- an action from Config.Mvp.Points
}

local MvpServer = {}

MvpServer.CROWN_NAME = "MvpCrown"

local GOLD = Color3.fromRGB(255, 196, 40)
local BAND_HEIGHT = 0.35
local BAND_WIDTH = 1.3
local SPIKES = 5

local function crownPart(name: string, size: Vector3, cf: CFrame, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic -- Metal looks brown in the station's dim light
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- A gold crown built from parts: a band, spikes with balls on top and gems at the front.
-- Its PrimaryPart (an invisible root at the band's center) is what gets welded to the head.
function MvpServer.makeCrown(): Model
	local crown = Instance.new("Model")
	crown.Name = MvpServer.CROWN_NAME

	local root = crownPart("Root", Vector3.new(0.2, 0.2, 0.2), CFrame.new(), GOLD, crown)
	root.Transparency = 1
	crown.PrimaryPart = root

	local parts: { BasePart } = {}
	local band = crownPart("Band", Vector3.new(BAND_HEIGHT, BAND_WIDTH, BAND_WIDTH), CFrame.Angles(0, 0, math.rad(90)), GOLD, crown)
	band.Shape = Enum.PartType.Cylinder -- a cylinder's axis is X: turned upright
	table.insert(parts, band)

	local radius = BAND_WIDTH / 2 - 0.08
	for i = 1, SPIKES do
		local angle = (i - 1) / SPIKES * math.pi * 2
		local x, z = math.cos(angle) * radius, math.sin(angle) * radius
		local spike = crownPart("Spike" .. i, Vector3.new(0.18, 0.45, 0.18), CFrame.new(x, BAND_HEIGHT / 2 + 0.2, z), GOLD, crown)
		local tip = crownPart("Tip" .. i, Vector3.new(0.2, 0.2, 0.2), CFrame.new(x, BAND_HEIGHT / 2 + 0.47, z), GOLD, crown)
		tip.Shape = Enum.PartType.Ball
		table.insert(parts, spike)
		table.insert(parts, tip)
	end

	local gemColors = { Color3.fromRGB(220, 30, 50), Color3.fromRGB(40, 110, 255), Color3.fromRGB(220, 30, 50) }
	for i, color in gemColors do
		local angle = math.rad(-90 + (i - 2) * 35) -- around the front (-Z)
		local cf = CFrame.new(math.cos(angle) * (BAND_WIDTH / 2), 0, math.sin(angle) * (BAND_WIDTH / 2))
		local gem = crownPart("Gem" .. i, Vector3.new(0.16, 0.16, 0.16), cf, color, crown)
		gem.Shape = Enum.PartType.Ball
		gem.Material = Enum.Material.Neon
		table.insert(parts, gem)
	end

	for _, part in parts do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = part
		weld.Parent = root
	end
	return crown
end

-- Puts the crown on the character's head (one crown at most). false without a head.
function MvpServer.putCrown(character: Model?): boolean
	if character == nil then
		return false
	end
	local head = character:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		return false
	end
	MvpServer.removeCrown(character)
	local crown = MvpServer.makeCrown()
	crown:PivotTo(head.CFrame * CFrame.new(0, head.Size.Y / 2 + BAND_HEIGHT / 2, 0))
	local weld = Instance.new("WeldConstraint")
	weld.Name = "HeadWeld"
	weld.Part0 = crown.PrimaryPart
	weld.Part1 = head
	weld.Parent = crown.PrimaryPart
	crown.Parent = character
	return true
end

function MvpServer.removeCrown(character: Model?)
	if character == nil then
		return
	end
	local crown = character:FindFirstChild(MvpServer.CROWN_NAME)
	if crown then
		crown:Destroy()
	end
end

-- Who gets the point for a rod that went into a slot: its holder, else who dropped it last.
-- A rod that was in the reactor before gives no point (no taking it out and back in again).
function MvpServer.rodCarrier(rod: Instance): number?
	if rod:GetAttribute("WasInReactor") == true then
		return nil
	end
	local holder = rod:GetAttribute("Holder")
	if type(holder) == "number" then
		return holder
	end
	local last = rod:GetAttribute("LastHolder")
	return if type(last) == "number" then last else nil
end

-- The MVP's fields in the day summary. UserId: the end-of-day screen shows their avatar face.
function MvpServer.summaryFields(player: Player, points: number): { [string]: any }
	return { Mvp = player.DisplayName, MvpUserId = player.UserId, MvpPoints = points }
end

function MvpServer.start(day: DayApi, saves: SavesApi): Api
	local cfg = Config.Mvp
	local board = Mvp.newBoard()
	local crowned: Player? = nil -- wears the crown today
	local nextCrowned: Player? = nil -- tonight's MVP: crowned tomorrow morning

	local function award(player: Player, action: string)
		if day.isRunning() then
			Mvp.award(board, player.UserId, action, cfg)
		end
	end

	day.taskDone:Connect(function(mandatory: boolean, player: Player?)
		if player then
			award(player, Mvp.taskAction(mandatory))
		end
	end)

	local function uncrown()
		if crowned then
			MvpServer.removeCrown(crowned.Character)
		end
		crowned = nil
	end

	day.onDayEnding(function()
		uncrown() -- the crown lasts until this evening
		local ids = {}
		for _, player in Players:GetPlayers() do
			table.insert(ids, player.UserId)
		end
		local id, points = Mvp.pick(board, ids, cfg)
		local player = if id then Players:GetPlayerByUserId(id) else nil
		nextCrowned = player
		if player == nil then
			return nil
		end
		saves.addMvpDay(player)
		return MvpServer.summaryFields(player, points)
	end)

	day.dayStarted:Connect(function(newDay: number)
		Mvp.reset(board)
		uncrown()
		if newDay > 1 and nextCrowned and nextCrowned.Parent == Players then
			crowned = nextCrowned
			MvpServer.putCrown(nextCrowned.Character)
		end
		nextCrowned = nil
	end)

	-- a crowned player who respawns (revive) keeps the crown
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			if player == crowned then
				character:WaitForChild("Head", 5)
				if player == crowned then
					MvpServer.putCrown(character)
				end
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		if crowned == player then
			crowned = nil
		end
		if nextCrowned == player then
			nextCrowned = nil
		end
	end)

	return { award = award }
end

return MvpServer
