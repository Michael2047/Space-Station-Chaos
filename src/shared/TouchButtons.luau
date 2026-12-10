--!strict
-- Where Roblox's on-screen action buttons (ContextActionService) go on a phone, and when they show.
-- User, 2026-12-08: Roblox put Sprint right over the jump button and pushed Eat / Use off a small
-- screen. Now they sit in an arc (Config.TouchButtons.Slots), and Eat / Use / Drop / Suit off show
-- only when they can be used. User, 2026-12-09: Sprint matters more than Jump, so Sprint is big on
-- the jump button's spot and Jump a normal button above it. The client side is
-- TouchButtonsController.

local TouchButtons = {}

-- the slot name of Roblox's own jump button (TouchGui.JumpButton, not an action button)
TouchButtons.JUMP = "Jump"

local function finite(v: number): boolean
	return v == v and math.abs(v) ~= math.huge
end

-- How far (pixels) the centre of a button `steps` slots away sits from the home spot's centre:
-- 0 on the home spot's own row / column; the first step clears the home spot (its radius
-- `homeRadius`) by `gap`, every further step is one button and one gap more. Negative: left / up.
function TouchButtons.slotOffset(steps: number, homeRadius: number, button: number, gap: number): number
	if steps == 0 then
		return 0
	end
	local n = math.abs(steps)
	local distance = homeRadius + gap + button / 2 + (n - 1) * (button + gap)
	return if steps < 0 then -distance else distance
end

-- The size a slotted button is given: the big one (cfg.Big, Sprint) takes the home spot's size,
-- Roblox's jump button is shrunk to a normal button. nil: keep the size Roblox gave it.
function TouchButtons.sizeOf(action: string, button: number, homeSize: Vector2, cfg: any): Vector2?
	if cfg.Big ~= nil and action == cfg.Big then
		return homeSize
	elseif action == TouchButtons.JUMP then
		return Vector2.new(button, button)
	end
	return nil
end

export type Box = { Pos: Vector2, Size: Vector2 }

local function covers(pos: Vector2, size: Vector2, box: Box): boolean
	return pos.X < box.Pos.X + box.Size.X
		and box.Pos.X < pos.X + size.X
		and pos.Y < box.Pos.Y + box.Size.Y
		and box.Pos.Y < pos.Y + size.Y
end

-- The top-left corner of every slotted button, in the same pixels as `home` (where Roblox put the
-- jump button, its AbsolutePosition before we moved it), kept `cfg.Margin` inside a `screen`-sized
-- area. Slots count from the home spot; the big button (slot { 0, 0 }) fills it. A button that
-- would cover one of `blocked` (the HUD) takes its low slot (cfg.LowSlots) if it has one. User,
-- 2026-12-08: on a Galaxy A06 the arc's top row covered the health / RAD / sleep bars. No home
-- spot or a broken size: no spots (the buttons stay where Roblox put them).
function TouchButtons.layout(home: Vector2?, homeSize: Vector2, button: number, screen: Vector2, cfg: any, blocked: { Box }?): { [string]: Vector2 }
	local spots = {}
	if home == nil or not (finite(home.X) and finite(home.Y) and finite(homeSize.X) and finite(homeSize.Y)) then
		return spots
	end
	if not finite(button) or button <= 0 or homeSize.X <= 0 then
		return spots
	end
	local centre = home + homeSize / 2
	local radius = homeSize.X / 2
	local margin = cfg.Margin or 0
	local function spot(slot: { number }, size: Vector2): Vector2
		local x = centre.X + TouchButtons.slotOffset(slot[1], radius, button, cfg.Gap) - size.X / 2
		-- rows count upwards
		local y = centre.Y - TouchButtons.slotOffset(slot[2], radius, button, cfg.Gap) - size.Y / 2
		x = math.clamp(x, margin, math.max(margin, screen.X - margin - size.X))
		y = math.clamp(y, margin, math.max(margin, screen.Y - margin - size.Y))
		return Vector2.new(x, y)
	end
	local function inTheWay(pos: Vector2, size: Vector2): boolean
		for _, box in blocked or {} do
			if covers(pos, size, box) then
				return true
			end
		end
		return false
	end
	local low = cfg.LowSlots or {}
	for action, slot in cfg.Slots do
		local size = TouchButtons.sizeOf(action, button, homeSize, cfg) or Vector2.new(button, button)
		local pos = spot(slot, size)
		if low[action] and inTheWay(pos, size) then
			pos = spot(low[action], size)
		end
		spots[action] = pos
	end
	return spots
end

-- A GUI position (scale + offset) inside a frame at `framePos` of `frameSize`, in screen pixels.
function TouchButtons.toPixels(position: UDim2, framePos: Vector2, frameSize: Vector2): Vector2
	return framePos
		+ Vector2.new(frameSize.X * position.X.Scale + position.X.Offset, frameSize.Y * position.Y.Scale + position.Y.Offset)
end

export type Place = { Pos: UDim2, Size: UDim2 }

-- Where Roblox wants the jump button (its home spot). `current` is where it is now, `written` where
-- we last put it (nil: never). Roblox moving or resizing it (a new character, a turned screen)
-- makes that its new home; while it stays where we put it the old home is kept.
function TouchButtons.rememberHome(home: Place?, current: Place, written: Place?): Place
	if home == nil or written == nil or current.Pos ~= written.Pos or current.Size ~= written.Size then
		return current
	end
	return home
end

export type State = {
	Use: string?, -- what the selected item does (Shared.Inventory.useOf): Consume / Spray / Mop
	Holding: boolean?, -- an item is selected in the inventory
	Suit: boolean?, -- wearing a radiation suit
	WindowOpen: boolean?, -- a game window (mini game, shop, CCTV view) is open
	Sprinting: boolean?, -- the Sprint button (or Shift) is held
}

-- The walking buttons; an open game window hides them. Other actions (the CCTV view's) always show
-- while they are bound.
local WALKING = {
	Sprint = function(_: State)
		return true
	end,
	InventoryEat = function(s: State)
		return s.Use == "Consume"
	end,
	InventoryTool = function(s: State)
		return s.Use == "Spray" or s.Use == "Mop"
	end,
	InventoryDrop = function(s: State)
		return s.Holding == true
	end,
	TakeOffSuit = function(s: State)
		return s.Suit == true
	end,
}

function TouchButtons.shown(action: string, state: State): boolean
	local rule = WALKING[action]
	if rule == nil then
		return true
	end
	return not state.WindowOpen and rule(state)
end

return TouchButtons
