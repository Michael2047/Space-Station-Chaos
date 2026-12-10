--!strict
-- Which game windows are open on this client: the task mini games (every PanelKit window), shops,
-- lockers, the fridge, darts and the CCTV view. A window is a ScreenGui with the attribute GameWindow
-- = true that is Enabled. User, 2026-12-07: the training panel hides while one is open (it covered
-- their lower part, TutorialController) and the reactor power window closes when another one opens
-- (PowerPanelController). The CCTV view's gui is always enabled (its notices), so it turns the mark on
-- and off itself (setOpen).

local GameWindow = {}

GameWindow.ATTRIBUTE = "GameWindow"

-- A gui that counts as a game window while it is Enabled.
function GameWindow.mark(gui: ScreenGui)
	gui:SetAttribute(GameWindow.ATTRIBUTE, true)
end

-- For a gui that stays enabled: counts as an open window only while `open`.
function GameWindow.setOpen(gui: ScreenGui, open: boolean)
	gui:SetAttribute(GameWindow.ATTRIBUTE, open)
end

-- The open game windows among `root`'s children (the PlayerGui), without `except`.
function GameWindow.openOnes(root: Instance?, except: Instance?): { ScreenGui }
	local open = {}
	if root == nil then
		return open
	end
	for _, child in root:GetChildren() do
		if child ~= except and child:IsA("ScreenGui") and child.Enabled and child:GetAttribute(GameWindow.ATTRIBUTE) == true then
			table.insert(open, child)
		end
	end
	return open
end

function GameWindow.anyOpen(root: Instance?, except: Instance?): boolean
	return #GameWindow.openOnes(root, except) > 0
end

function GameWindow.asSet(windows: { Instance }): { [Instance]: boolean }
	local set = {}
	for _, w in windows do
		set[w] = true
	end
	return set
end

-- Small screens (user, 2026-12-08: on a phone the reactor check's Submit button was below the
-- screen): a window shrinks to fit, never grows. The least scale keeps a broken screen size from
-- making it vanish.
GameWindow.MIN_FIT_SCALE = 0.3

local function finite(value: number): boolean
	return value == value and math.abs(value) ~= math.huge
end

-- How much a window `size` pixels big must shrink to fit in `area` (the gui's size), `margin`
-- pixels from each edge and, with a `share` (0..1), in that part of the area's width and height
-- (user, 2026-12-08: windows covered a phone's whole screen): 1 when it fits; broken or zero sizes
-- (not on screen yet): 1.
function GameWindow.fitScale(size: Vector2, area: Vector2, margin: number, share: number?): number
	if not (finite(size.X) and finite(size.Y) and finite(area.X) and finite(area.Y)) then
		return 1
	end
	if size.X <= 0 or size.Y <= 0 or area.X <= 0 or area.Y <= 0 then
		return 1
	end
	local part = share or 1
	local width = math.min(area.X - 2 * margin, area.X * part)
	local height = math.min(area.Y - 2 * margin, area.Y * part)
	local scale = math.min(width / size.X, height / size.Y)
	return math.clamp(scale, GameWindow.MIN_FIT_SCALE, 1)
end

-- Phones (user, 2026-12-08: in the shrunk windows the text was ~8 px, the reactor check's norms
-- could not be read). A window still fits the screen whole (no scrolling: user, 2026-12-08), but on
-- a phone it may use the whole screen, not MaxScreenShare of it, and its text grows up to
-- PhoneMinText on screen as far as it fits its own box (TextScaled with a UITextSizeConstraint).

-- A phone or tablet: a touch screen and no keyboard (a touch laptop is a computer; Hud.isPhone).
function GameWindow.isPhone(touchEnabled: boolean, keyboardEnabled: boolean): boolean
	local Hud = require(game:GetService("ReplicatedStorage").Shared.Hud)
	return Hud.isPhone(touchEnabled, keyboardEnabled)
end

-- Tests: true / false makes this device a phone or not (nil: the real device).
GameWindow.phoneOverride = nil :: boolean?

-- This device (UserInputService). Only a client has a screen: the server (unit tests build windows
-- there) is never a phone, though in Studio it reports touch and no keyboard.
function GameWindow.onPhone(): boolean
	if GameWindow.phoneOverride ~= nil then
		return GameWindow.phoneOverride
	end
	if not game:GetService("RunService"):IsClient() then
		return false
	end
	local UserInputService = game:GetService("UserInputService")
	return GameWindow.isPhone(UserInputService.TouchEnabled, UserInputService.KeyboardEnabled)
end

-- The TextSize that shows `textSize` at least `minText` pixels big in a window scaled by `scale`
-- (bigger text stays; Roblox draws at most 100). Broken input: `textSize`.
function GameWindow.phoneTextSize(textSize: number, scale: number, minText: number): number
	if not (finite(textSize) and finite(scale) and finite(minText)) or scale <= 0 then
		return textSize
	end
	if textSize * scale >= minText - 1e-4 then
		return textSize
	end
	return math.min(math.ceil(minText / scale - 1e-4), 100)
end

local SCALED_ATTRIBUTE = "PhoneTextScaled" -- this module turned TextScaled on
local CONSTRAINT = "PhoneTextSize"

local function isText(object: Instance): boolean
	return object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox")
end

-- Lets every small text in `window` grow up to the size that shows it `minText` pixels big at
-- `scale()`, but only as far as it fits its box: TextScaled, capped by a UITextSizeConstraint. Texts
-- the game scales itself, and boxes that size themselves (AutomaticSize), are left alone. Runs now,
-- for texts added later and when the game sets a new TextSize.
local function keepTextReadable(window: GuiObject, scale: () -> number, minText: number): () -> ()
	local watched: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function apply(text: any)
		local ours = text:GetAttribute(SCALED_ATTRIBUTE) == true
		if (text.TextScaled and not ours) or text.AutomaticSize ~= Enum.AutomaticSize.None then
			return
		end
		local wanted = GameWindow.phoneTextSize(text.TextSize, scale(), minText)
		local constraint = text:FindFirstChild(CONSTRAINT) :: UITextSizeConstraint?
		if wanted <= text.TextSize then
			-- big enough already: as the game made it
			if ours then
				text.TextScaled = false
				text:SetAttribute(SCALED_ATTRIBUTE, nil)
			end
			if constraint then
				constraint:Destroy()
			end
			return
		end
		if constraint == nil then
			local made = Instance.new("UITextSizeConstraint")
			made.Name = CONSTRAINT
			made.MinTextSize = 1
			made.Parent = text
			constraint = made
		end
		(constraint :: UITextSizeConstraint).MaxTextSize = wanted
		text:SetAttribute(SCALED_ATTRIBUTE, true)
		text.TextScaled = true
	end
	local function watch(object: Instance)
		if not isText(object) or watched[object] then
			return
		end
		watched[object] = true
		local text = object :: any
		text:GetPropertyChangedSignal("TextSize"):Connect(function()
			apply(text)
		end)
		apply(text)
	end
	for _, object in window:GetDescendants() do
		watch(object)
	end
	window.DescendantAdded:Connect(watch)
	return function()
		for object in watched do
			if object.Parent then
				apply(object)
			end
		end
	end
end

-- Gives `window` (a frame sized in pixels) a UIScale "FitScale" that keeps it inside `gui`'s screen
-- area (at most `share` of it, see fitScale): updated when the screen or the window's size changes,
-- and when the gui opens. `areaOf` (tests) replaces the gui's AbsoluteSize. `phone`: the whole
-- screen (margins only) and readable text (see above). Returns the update function. Called again:
-- the same UIScale is reused.
function GameWindow.fitToScreen(gui: ScreenGui, window: GuiObject, margin: number, areaOf: (() -> Vector2)?, share: number?, phone: boolean?): () -> ()
	local scale = window:FindFirstChild("FitScale") :: UIScale?
	if scale == nil then
		local made = Instance.new("UIScale")
		made.Name = "FitScale"
		made.Parent = window
		scale = made
	end
	local fit = scale :: UIScale
	local refreshText: (() -> ())? = nil
	local function update()
		local area = if areaOf then areaOf() else gui.AbsoluteSize
		local size = Vector2.new(window.Size.X.Offset, window.Size.Y.Offset)
		fit.Scale = GameWindow.fitScale(size, area, margin, if phone then nil else share)
		if refreshText then
			refreshText()
		end
	end
	if phone then
		local cfg = require(game:GetService("ReplicatedStorage").Shared.Config).PanelUi
		refreshText = keepTextReadable(window, function()
			return fit.Scale
		end, cfg.PhoneMinText)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	gui:GetPropertyChangedSignal("Enabled"):Connect(update)
	window:GetPropertyChangedSignal("Size"):Connect(update)
	update()
	return update
end

-- Is one of `now` not in `before` (a window that opened since the last look)?
function GameWindow.newlyOpened(before: { [Instance]: boolean }, now: { Instance }): boolean
	for _, w in now do
		if not before[w] then
			return true
		end
	end
	return false
end

return GameWindow
