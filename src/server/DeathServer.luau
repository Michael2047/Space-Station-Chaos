--!strict
-- Death and revive on the server (rules: Shared.Death, numbers: Config.Death).
-- At 0 HP a player dies: the body goes limp (ragdoll) and stays where it fell (no auto respawn;
-- living players can bump and push it, or drag it with the left mouse button like an item:
-- ItemServer.addBody), the held item drops, and
-- the player watches the team (DeathController) until revived:
--   * a Robux revive (developer product Config.Death.ReviveProductId), bought by the dead player;
--     its receipt (ReceiptRouter) grants it (a living buyer keeps it as a saved revive)
--   * a teammate holding a Defibrillator (shop) holds E on the body; the defibrillator is used up
-- Revived with a defibrillator: up where the body lies (bodySpot); a Robux revive (and the training's)
-- wakes up next to a bed in the Living Quarters. A new day does not revive.
-- Everyone dead: Config.Death.AllDeadSeconds to revive, then the round ends (like a meltdown).
-- Replicated: Player attributes Dead (true while dead) and ReviveCredits (saved revives);
-- DayState.AllDeadEndsAt (server time the round ends while everyone is dead, nil otherwise).
-- Remote DeathEvent: client -> server ("UseCredit") spends a saved revive.
-- Saved revives are kept between visits (PlayerDataServer): a credit is granted to Roblox only once
-- it is saved, otherwise Roblox offers the purchase again later.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterScale = require(ReplicatedStorage.Shared.CharacterScale)
local Config = require(ReplicatedStorage.Shared.Config)
local Death = require(ReplicatedStorage.Shared.Death)
local GameMode = require(ReplicatedStorage.Shared.GameMode)
local DayServer = require(script.Parent.DayServer)
local ItemServer = require(script.Parent.ItemServer)
local Reach = require(ReplicatedStorage.Shared.Reach)
local RemoteGuard = require(script.Parent.RemoteGuard)

export type DayApi = {
	dayStarted: RBXScriptSignal,
	isRunning: () -> boolean,
	endRound: (("Meltdown" | "AllDead")?) -> (),
}

-- What DeathServer needs from PlayerDataServer (saved revives).
export type SavesApi = {
	loaded: RBXScriptSignal, -- (player, profile)
	get: (Player) -> { ReviveCredits: number }?,
	grantCredit: (Player, string, number) -> boolean, -- yields: true once saved
	hasPurchase: (Player, string) -> boolean,
	setCredits: (Player, number) -> (),
}

-- What processReceipt needs about the buyer (passed in, so it is testable).
export type ReceiptDeps = {
	productId: number, -- Config.Death.ReviveProductId (0 = none)
	online: boolean, -- the buyer is in this server
	hasPurchase: (string) -> boolean, -- already granted and saved (on any server)
	grantCredit: (string, number) -> boolean, -- save the new credit count with the purchase id
	revive: () -> (), -- the buyer is dead: bring them back
	credited: () -> (), -- a credit was saved: show it
}
export type ReceiptDecision = "Granted" | "NotProcessedYet"

local ReceiptRouter = require(script.Parent.ReceiptRouter)

local DeathServer = {}

-- A Robux revive purchase (MarketplaceService.ProcessReceipt). Never "Granted" before the buyer
-- really got it: a revive now, or a credit that is saved.
function DeathServer.processReceipt(state: Death.State, info: { [string]: any }, deps: ReceiptDeps): ReceiptDecision
	if deps.productId == 0 or info.ProductId ~= deps.productId then
		return "NotProcessedYet"
	end
	local purchaseId = info.PurchaseId
	if deps.online and type(purchaseId) == "string" and deps.hasPurchase(purchaseId) then
		return "Granted" -- saved earlier (Roblox did not hear back): do not give it twice
	end
	local result = Death.receipt(state, info.PlayerId, purchaseId, deps.online)
	if result == "Revive" then
		deps.revive()
	elseif result == "Credit" then
		if not deps.grantCredit(purchaseId, Death.credits(state, info.PlayerId)) then
			Death.undoCredit(state, info.PlayerId, purchaseId)
			return "NotProcessedYet"
		end
		deps.credited()
	elseif result == "Offline" or result == "Invalid" then
		return "NotProcessedYet"
	end
	return "Granted"
end

-- How far a ragdoll's joints bend (degrees): loose, but no limb folds through the body.
local RAGDOLL_SWING = 60
local RAGDOLL_TWIST = 45

-- A dead body goes limp: every limb joint (Motor6D) is switched off and replaced by a ball socket at
-- the same place, so the body falls over and lies on the floor. The root joint stays: the invisible
-- root part rides along with the torso (no collisions, no mass, so it does not hold the body up)
-- and the body prompt on it stays at the body. The limbs become solid: they lie on the floor and
-- living players bump into the body and can push it. A revive loads a fresh character.
function DeathServer.ragdoll(character: Model?)
	if character == nil then
		return
	end
	for _, motor in character:GetDescendants() do
		if motor:IsA("Motor6D") and motor.Name ~= "RootJoint" and motor.Part0 and motor.Part1 then
			local parent = motor.Parent :: Instance
			if parent:FindFirstChild("RagdollSocket_" .. motor.Name) == nil then
				local a0 = Instance.new("Attachment")
				a0.Name = "RagdollA0_" .. motor.Name
				a0.CFrame = motor.C0
				a0.Parent = motor.Part0
				local a1 = Instance.new("Attachment")
				a1.Name = "RagdollA1_" .. motor.Name
				a1.CFrame = motor.C1
				a1.Parent = motor.Part1
				local socket = Instance.new("BallSocketConstraint")
				socket.Name = "RagdollSocket_" .. motor.Name
				socket.Attachment0 = a0
				socket.Attachment1 = a1
				socket.LimitsEnabled = true
				socket.UpperAngle = RAGDOLL_SWING
				socket.TwistLimitsEnabled = true
				socket.TwistLowerAngle = -RAGDOLL_TWIST
				socket.TwistUpperAngle = RAGDOLL_TWIST
				socket.Parent = parent
			end
			motor.Enabled = false
		end
	end
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") then
			if part.Name == "HumanoidRootPart" then
				part.CanCollide = false
				part.Massless = true
			else
				part.CanCollide = true
			end
		end
	end
end

-- Players.RespawnTime while this server runs: nobody comes back by themselves.
DeathServer.NO_RESPAWN_SECONDS = 1e9

-- The hold-E prompt on a body (a teammate with a defibrillator uses it).
function DeathServer.makeBodyPrompt(root: BasePart, displayName: string): ProximityPrompt
	local cfg = Config.Death
	local prompt = root:FindFirstChild("RevivePrompt") :: ProximityPrompt?
	if prompt == nil then
		local made = Instance.new("ProximityPrompt")
		made.Name = "RevivePrompt"
		made.Parent = root
		prompt = made
	end
	local p = prompt :: ProximityPrompt
	p.ObjectText = displayName .. " (dead)"
	p.ActionText = "Use defibrillator"
	p.HoldDuration = cfg.DefibHoldSeconds
	p.MaxActivationDistance = cfg.DefibRange
	p.RequiresLineOfSight = false
	return p
end

local FLOOR_RAY = 12 -- studs looked down from the body for the floor

-- The top of the floor under a body: a ray down that only hits solid parts (no trigger zones) and
-- skips `ignore` (the characters). nil when nothing is under it.
function DeathServer.floorUnder(position: Vector3, ignore: { Instance }): Vector3?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local hit = workspace:Raycast(position, Vector3.new(0, -FLOOR_RAY, 0), params)
	return if hit then hit.Position else nil
end

-- Where a player revived with a defibrillator stands: upright over the body, standHeight above the
-- floor under it (or above the body without one), facing the way the body faced (a ragdoll lies
-- tilted: only its turn counts; a body facing straight up or down goes by where its head points).
function DeathServer.bodySpot(body: CFrame, floor: Vector3?, standHeight: number): CFrame
	local y = (if floor then floor.Y else body.Position.Y) + standHeight
	local pos = Vector3.new(body.Position.X, y, body.Position.Z)
	local flat = Vector3.new(body.LookVector.X, 0, body.LookVector.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(body.UpVector.X, 0, body.UpVector.Z)
	end
	if flat.Magnitude < 1e-3 then
		return CFrame.new(pos)
	end
	return CFrame.lookAt(pos, pos + flat.Unit)
end

-- How high a fresh (upright) character's root stands above the floor: from the root down to the
-- bottom of the character's box, its feet. Measured, not HipHeight: R6 rigs have HipHeight 0 and
-- characters can be scaled. Without a humanoid or root: Config.Death.ReviveStandHeight.
function DeathServer.standHeight(character: Model?): number
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or humanoid == nil or root == nil or not root:IsA("BasePart") then
		return Config.Death.ReviveStandHeight
	end
	local box, size = character:GetBoundingBox()
	local height = root.Position.Y - (box.Position.Y - size.Y / 2)
	if height ~= height or height <= 0 then
		return Config.Death.ReviveStandHeight
	end
	return height
end

-- Stands a fresh character with its feet on `ground` (a spot on the floor). The character's own
-- script scales it up a moment after it spawns: scale it now (ScaleTo is absolute, so twice changes
-- nothing) so the full-size body is measured and does not sink into the floor when it grows.
-- The root is placed, not the model's pivot (the game's characters pivot on the Head).
function DeathServer.standUp(character: Model, ground: CFrame, scale: number)
	CharacterScale.apply(character, scale)
	local target = ground + Vector3.new(0, DeathServer.standHeight(character), 0)
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		character:PivotTo(target * root.CFrame:ToObjectSpace(character:GetPivot()))
	else
		character:PivotTo(target)
	end
end

-- Where a revived player stands: next to a bed (roll 0..1 picks which). nil without beds.
function DeathServer.wakeSpot(props: Instance?, roll: number): CFrame?
	local beds = DayServer.getBeds(props)
	if #beds == 0 then
		return nil
	end
	local index = math.clamp(math.floor(roll * #beds) + 1, 1, #beds)
	return DayServer.wakeCFrame(beds[index])
end

export type InventoryApi = {
	selected: (Player) -> BasePart?,
	consume: (Player, BasePart) -> (),
	dropAll: (Player) -> (),
}

function DeathServer.start(
	day: DayApi,
	items: ItemServer.Api,
	saves: SavesApi,
	award: ((Player, string) -> ())?,
	inventory: InventoryApi,
	router: ReceiptRouter.Router
)
	local cfg = Config.Death
	local state = Death.newState()
	local notice = ReplicatedStorage.Remotes.Notice :: RemoteEvent
	local remote = ReplicatedStorage.Remotes.DeathEvent :: RemoteEvent
	local dayState = ReplicatedStorage.DayState
	local rng = Random.new()

	Players.RespawnTime = DeathServer.NO_RESPAWN_SECONDS

	local function bedsFolder(): Instance?
		local base = workspace:FindFirstChild("Ship")
		local rooms = base and base:FindFirstChild("Rooms")
		local quarters = rooms and rooms:FindFirstChild("CrewQuarters")
		return quarters and quarters:FindFirstChild("Props")
	end

	local function userIds(): { number }
		local ids = {}
		for _, player in Players:GetPlayers() do
			table.insert(ids, player.UserId)
		end
		return ids
	end

	local function publish(player: Player)
		player:SetAttribute("Dead", if Death.isDead(state, player.UserId) then true else nil)
		player:SetAttribute("ReviveCredits", Death.credits(state, player.UserId))
	end

	-- everyone dead: a countdown, then the round ends (unless someone gets revived)
	local allDeadToken = 0
	local function checkAllDead()
		if GameMode.tutorial() then
			return -- training: the round never ends (the dead get up by themselves)
		end
		if not Death.allDead(state, userIds()) then
			if dayState:GetAttribute("AllDeadEndsAt") ~= nil then
				allDeadToken += 1
				dayState:SetAttribute("AllDeadEndsAt", nil)
			end
			return
		end
		if dayState:GetAttribute("AllDeadEndsAt") ~= nil or not day.isRunning() then
			return -- already counting, or a round end / day change is on its way
		end
		allDeadToken += 1
		local myToken = allDeadToken
		dayState:SetAttribute("AllDeadEndsAt", workspace:GetServerTimeNow() + cfg.AllDeadSeconds)
		notice:FireAllClients(string.format("Everyone is dead! Revive within %d s or the round ends", cfg.AllDeadSeconds))
		task.delay(cfg.AllDeadSeconds, function()
			if allDeadToken ~= myToken then
				return
			end
			dayState:SetAttribute("AllDeadEndsAt", nil)
			if Death.allDead(state, userIds()) and day.isRunning() then
				day.endRound("AllDead") -- yields; everyone respawns on day 1 (dayStarted resets the dead below)
			end
		end)
	end

	-- back to life (a fresh character: full health, no radiation) standing on `ground` (a spot on the
	-- floor), or else next to a bed in the Living Quarters
	local function revive(player: Player, how: string, ground: CFrame?)
		if not Death.revive(state, player.UserId) then
			return
		end
		publish(player)
		checkAllDead()
		local spot = if ground then nil else DeathServer.wakeSpot(bedsFolder(), rng:NextNumber())
		local ok, err = pcall(function()
			player:LoadCharacter()
		end)
		if not ok then
			warn("[Death] could not revive " .. player.Name .. ": " .. tostring(err))
			return
		end
		local character = player.Character
		if ground and character then
			DeathServer.standUp(character, ground, Config.Character.Scale)
		elseif spot and character then
			character:PivotTo(spot)
		end
		notice:FireAllClients(string.format("%s is back (%s)", player.DisplayName, how))
	end

	local function onDied(player: Player, character: Model)
		if Death.isDead(state, player.UserId) or player.Character ~= character then
			return
		end
		Death.markDead(state, player.UserId)
		items.release(player) -- the body keeps nothing in its hands
		inventory.dropAll(player) -- and its whole inventory falls around it
		DeathServer.ragdoll(character) -- the body goes limp and falls over
		local body = character:FindFirstChild("HumanoidRootPart")
		if body and body:IsA("BasePart") then
			if body:CanSetNetworkOwnership() then
				body:SetNetworkOwner(nil) -- the server moves the body: everyone sees it lie the same way
			end
			items.addBody(body) -- teammates can drag it like an item (left mouse button)
		end
		publish(player)
		notice:FireAllClients(player.DisplayName .. " died")
		if GameMode.tutorial() then
			-- training: no defibrillator or Robux needed, up again next to a bed in a moment
			task.delay(Config.Tutorial.ReviveSeconds, function()
				if player.Parent and player.Character == character then
					revive(player, "training")
				end
			end)
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local prompt = DeathServer.makeBodyPrompt(root, player.DisplayName)
			prompt.Triggered:Connect(function(rescuer: Player)
				if not Death.isDead(state, player.UserId) or player.Character ~= character then
					return -- already revived (or a new round)
				end
				local held = inventory.selected(rescuer) -- the defibrillator selected in the inventory
				local kind = held and held:GetAttribute("ItemKind")
				local distance = Reach.getDistance(rescuer.Character, root.Position)
				if distance == nil or distance > cfg.DefibRange then
					return
				end
				local decision = Death.defibCheck(if type(kind) == "string" then kind else nil, true, rescuer == player)
				if decision == "NoDefib" then
					notice:FireClient(rescuer, "Select a Defibrillator in your inventory (buy one at the Storage terminal)")
					return
				elseif decision ~= "Ok" then
					return
				end
				inventory.consume(rescuer, held :: BasePart) -- one use
				-- up where the body lies (measured before the new character replaces the body)
				local characters: { Instance } = {}
				for _, other in Players:GetPlayers() do
					if other.Character then
						table.insert(characters, other.Character)
					end
				end
				local ground = DeathServer.bodySpot(root.CFrame, DeathServer.floorUnder(root.Position, characters), 0)
				revive(player, "defibrillator by " .. rescuer.DisplayName, ground)
				if award then
					award(rescuer, "Revive") -- MVP points
				end
			end)
		end
		checkAllDead()
	end

	-- saved revives from the player's saved data
	saves.loaded:Connect(function(player: Player, profile: { ReviveCredits: number })
		Death.setCredits(state, player.UserId, profile.ReviveCredits)
		publish(player)
	end)

	local function watch(player: Player)
		local profile = saves.get(player)
		if profile then
			Death.setCredits(state, player.UserId, profile.ReviveCredits)
		end
		publish(player)
		player.CharacterAdded:Connect(function(character: Model)
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid.BreakJointsOnDeath = false -- the body stays in one piece on the floor
				humanoid.Died:Connect(function()
					onDied(player, character)
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
		if player.Character then
			local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.BreakJointsOnDeath = false
				local character = player.Character
				humanoid.Died:Connect(function()
					onDied(player, character)
				end)
			end
		end
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		Death.forget(state, player.UserId)
		task.defer(checkAllDead) -- after the player is gone from GetPlayers
	end)

	-- a new round (meltdown or everyone dead): DayServer respawned everyone
	day.dayStarted:Connect(function(newDay: number)
		if newDay == 1 then
			Death.reset(state)
			allDeadToken += 1
			dayState:SetAttribute("AllDeadEndsAt", nil)
			for _, player in Players:GetPlayers() do
				publish(player)
			end
		end
	end)

	-- a saved revive (a Robux revive bought while alive)
	RemoteGuard.connect(remote, function(player: Player, action: any)
		if action == "UseCredit" and Death.useCredit(state, player.UserId) then
			saves.setCredits(player, Death.credits(state, player.UserId)) -- saved with the next save
			publish(player)
			revive(player, "saved revive")
		end
	end)

	-- Robux revive (through the ReceiptRouter: the Robux shop has its own products)
	router.register(cfg.ReviveProductId, function(info: { [string]: any }): ReceiptRouter.Decision
		local player = Players:GetPlayerByUserId(info.PlayerId)
		local decision = DeathServer.processReceipt(state, info, {
			productId = cfg.ReviveProductId,
			online = player ~= nil,
			hasPurchase = function(purchaseId: string): boolean
				return player ~= nil and saves.hasPurchase(player, purchaseId)
			end,
			grantCredit = function(purchaseId: string, credits: number): boolean
				return player ~= nil and saves.grantCredit(player, purchaseId, credits)
			end,
			revive = function()
				if player then
					revive(player, "Robux revive")
				end
			end,
			credited = function()
				if player then
					publish(player)
					notice:FireClient(player, "Revive saved for your next death")
				end
			end,
		})
		return decision
	end)
end

return DeathServer
