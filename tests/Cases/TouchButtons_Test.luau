-- Tests for ReplicatedStorage.Shared.TouchButtons: where the on-screen action buttons go on a phone
-- and when they show. User, 2026-12-08: on a phone Roblox put Sprint right over the jump button and
-- pushed Eat / Use off the screen; the buttons now sit in an arc, and Eat / Use / Drop / Suit off
-- show only when they can be used. User, 2026-12-09: Sprint is big on the jump button's spot, Jump
-- a normal button above it.
return function(t)
	local TouchButtons = require(game:GetService("ReplicatedStorage").Shared.TouchButtons)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	-- iPhone 7 in landscape: the touch area is 666 x 316, Roblox's jump button (its home spot) 70 px
	-- at (571, 226). User, 2026-12-09: Sprint matters more than Jump, so the big corner spot is
	-- Sprint's now and Jump is a normal button right above it.
	local SCREEN = Vector2.new(666, 316)
	local HOME = Vector2.new(571, 226)
	local HOME_SIZE = Vector2.new(70, 70)
	local CFG = { Gap = 8, Margin = 4, Big = "Sprint", Slots = {
		Sprint = { 0, 0 },
		Jump = { 0, 1 },
		InventoryTool = { -1, 0 },
		TakeOffSuit = { -1, 1 },
		InventoryEat = { 0, 2 },
		InventoryDrop = { -1, 2 },
	} }

	local function overlap(aPos: Vector2, aSize: Vector2, bPos: Vector2, bSize: Vector2): boolean
		return aPos.X < bPos.X + bSize.X and bPos.X < aPos.X + aSize.X and aPos.Y < bPos.Y + bSize.Y and bPos.Y < aPos.Y + aSize.Y
	end

	t.test("slotOffset: 0 is the home spot's own line, then one button and a gap per step", function()
		-- home radius 35, button 45, gap 8: the first step is 35 + 8 + 22.5 from the home centre
		expect.equal(TouchButtons.slotOffset(0, 35, 45, 8), 0)
		expect.near(TouchButtons.slotOffset(1, 35, 45, 8), 65.5)
		expect.near(TouchButtons.slotOffset(2, 35, 45, 8), 65.5 + 53)
		expect.near(TouchButtons.slotOffset(-1, 35, 45, 8), -65.5)
	end)

	t.test("sizeOf: the big button takes the home size, Jump a normal one, the rest keep Roblox's", function()
		expect.equal(TouchButtons.sizeOf("Sprint", 45, HOME_SIZE, CFG), HOME_SIZE)
		expect.equal(TouchButtons.sizeOf("Jump", 45, HOME_SIZE, CFG), Vector2.new(45, 45))
		expect.equal(TouchButtons.sizeOf("InventoryEat", 45, HOME_SIZE, CFG), nil)
		expect.equal(TouchButtons.sizeOf("Sprint", 45, HOME_SIZE, { Slots = {} }), nil) -- no Big
	end)

	t.test("layout: big Sprint on the jump button's home spot, Jump right above it", function()
		local spots = TouchButtons.layout(HOME, HOME_SIZE, 45, SCREEN, CFG)
		expect.equal(spots.Sprint, HOME)
		local jump = spots.Jump :: Vector2
		expect.near(jump.X + 22.5, HOME.X + 35) -- same column
		expect.near(jump.Y + 45 + 8, HOME.Y) -- one gap above Sprint
		local use = spots.InventoryTool :: Vector2
		expect.near(use.Y + 22.5, HOME.Y + 35) -- Use: left of Sprint, same row
		expect.truthy(use.X + 45 <= HOME.X)
		for name, pos in spots do
			if name ~= "Sprint" then
				expect.falsy(overlap(pos, Vector2.new(45, 45), HOME, HOME_SIZE))
			end
		end
	end)

	t.test("layout: no two buttons overlap and all stay on a small phone screen", function()
		for _, case in {
			{ Screen = SCREEN, Home = HOME, Size = HOME_SIZE, Button = 45 }, -- iPhone 7
			{ Screen = Vector2.new(705, 280), Home = Vector2.new(610, 190), Size = Vector2.new(70, 70), Button = 45 }, -- Galaxy A06
			{ Screen = Vector2.new(1180, 780), Home = Vector2.new(1040, 640), Size = Vector2.new(120, 120), Button = 70 }, -- iPad
		} do
			local spots = TouchButtons.layout(case.Home, case.Size, case.Button, case.Screen, CFG)
			local list = {}
			for name, pos in spots do
				local size = TouchButtons.sizeOf(name, case.Button, case.Size, CFG) or Vector2.new(case.Button, case.Button)
				table.insert(list, { pos, size })
				expect.truthy(pos.X >= 0 and pos.Y >= 0)
				expect.truthy(pos.X + size.X <= case.Screen.X and pos.Y + size.Y <= case.Screen.Y)
			end
			expect.equal(#list, 6)
			for i = 1, #list do
				for j = i + 1, #list do
					expect.falsy(overlap(list[i][1], list[i][2], list[j][1], list[j][2]))
				end
			end
		end
	end)

	t.test("layout: a spot past the screen edge is pulled back inside, Margin px from it", function()
		-- the home spot hard in the corner: the Jump column would stick out on the right
		local spots = TouchButtons.layout(Vector2.new(640, 280), Vector2.new(70, 70), 45, Vector2.new(700, 340), CFG)
		local jump = spots.Jump :: Vector2
		expect.equal(jump.X, 700 - 4 - 45)
	end)

	-- user, 2026-12-08: on a Galaxy A06 (screen 338 px high) the arc's top row (Eat, Drop) covered
	-- the health / RAD / sleep bars under the money. A button that would cover one goes to its low
	-- slot (cfg.LowSlots): further left, lower down.
	t.test("layout: a button that would cover the HUD goes to its low slot", function()
		local cfg = table.clone(CFG)
		cfg.LowSlots = { InventoryEat = { -2, 0 }, InventoryDrop = { -2, 1 } }
		local home, size = Vector2.new(610, 190), Vector2.new(70, 70)
		local free = TouchButtons.layout(home, size, 45, Vector2.new(705, 280), cfg)
		-- the bars: right edge, down to y = 130 (over the arc's top row at y 84..129)
		local bars = { { Pos = Vector2.new(540, 0), Size = Vector2.new(165, 130) } }
		local spots = TouchButtons.layout(home, size, 45, Vector2.new(705, 280), cfg, bars)
		for _, action in { "InventoryEat", "InventoryDrop" } do
			local pos = spots[action] :: Vector2
			expect.falsy(overlap(pos, Vector2.new(45, 45), bars[1].Pos, bars[1].Size))
			expect.falsy(pos == free[action])
		end
		expect.near((spots.InventoryEat :: Vector2).Y, (spots.InventoryTool :: Vector2).Y) -- Sprint's row
		expect.near((spots.InventoryDrop :: Vector2).Y, (spots.TakeOffSuit :: Vector2).Y) -- Jump's row
		expect.equal(spots.Sprint, free.Sprint) -- clear of the bars: stay
		expect.equal(spots.Jump, free.Jump)
		expect.equal(spots.TakeOffSuit, free.TakeOffSuit)
	end)

	t.test("layout: with nothing in the way the arc stays, low slots unused", function()
		local cfg = table.clone(CFG)
		cfg.LowSlots = { InventoryEat = { -2, 0 }, InventoryDrop = { -2, 1 } }
		local plain = TouchButtons.layout(HOME, HOME_SIZE, 45, SCREEN, cfg)
		local far = TouchButtons.layout(HOME, HOME_SIZE, 45, SCREEN, cfg, { { Pos = Vector2.new(0, 0), Size = Vector2.new(50, 50) } })
		for action, pos in plain do
			expect.equal(far[action], pos)
		end
	end)

	t.test("layout: no home spot yet or a broken size gives no spots", function()
		expect.equal(next(TouchButtons.layout(nil, HOME_SIZE, 45, SCREEN, CFG)), nil)
		expect.equal(next(TouchButtons.layout(HOME, Vector2.new(0 / 0, 70), 45, SCREEN, CFG)), nil)
		expect.equal(next(TouchButtons.layout(HOME, HOME_SIZE, 0, SCREEN, CFG)), nil)
	end)

	t.test("toPixels: a scale + offset position inside a frame, in screen pixels", function()
		local frame, frameSize = Vector2.new(10, 20), Vector2.new(600, 300)
		expect.equal(TouchButtons.toPixels(UDim2.new(1, -95, 1, -90), frame, frameSize), Vector2.new(515, 230))
		expect.equal(TouchButtons.toPixels(UDim2.fromOffset(5, 6), frame, frameSize), Vector2.new(15, 26))
	end)

	-- Roblox puts the jump button back where it likes (a new character, a turned screen); then that
	-- spot is the new home. While it stays where we put it, the home is kept.
	t.test("rememberHome: Roblox's own spot is kept until Roblox moves the button again", function()
		local roblox = { Pos = UDim2.new(1, -95, 1, -90), Size = UDim2.fromOffset(70, 70) }
		local ours = { Pos = UDim2.fromOffset(500, 150), Size = UDim2.fromOffset(45, 45) }
		expect.equal(TouchButtons.rememberHome(nil, roblox, nil), roblox) -- first look
		expect.equal(TouchButtons.rememberHome(roblox, ours, ours), roblox) -- still ours: keep
		local moved = { Pos = UDim2.new(1, -170, 1, -210), Size = UDim2.fromOffset(120, 120) }
		expect.equal(TouchButtons.rememberHome(roblox, moved, ours), moved) -- Roblox moved it
		expect.equal(TouchButtons.rememberHome(roblox, roblox, nil), roblox) -- never written: Roblox's
		local resized = { Pos = ours.Pos, Size = UDim2.fromOffset(70, 70) }
		expect.equal(TouchButtons.rememberHome(roblox, resized, ours), resized) -- size reset counts too
	end)

	t.test("shown: Eat only with food or medicine in hand, Use only with a tool", function()
		expect.truthy(TouchButtons.shown("InventoryEat", { Use = "Consume" }))
		expect.falsy(TouchButtons.shown("InventoryEat", { Use = "Spray" }))
		expect.falsy(TouchButtons.shown("InventoryEat", {}))
		expect.truthy(TouchButtons.shown("InventoryTool", { Use = "Spray" }))
		expect.truthy(TouchButtons.shown("InventoryTool", { Use = "Mop" }))
		expect.falsy(TouchButtons.shown("InventoryTool", { Use = "Consume" }))
	end)

	t.test("shown: Drop only with something in hand, Suit off only in a suit", function()
		expect.truthy(TouchButtons.shown("InventoryDrop", { Holding = true }))
		expect.falsy(TouchButtons.shown("InventoryDrop", { Holding = false }))
		expect.truthy(TouchButtons.shown("TakeOffSuit", { Suit = true }))
		expect.falsy(TouchButtons.shown("TakeOffSuit", {}))
	end)

	t.test("shown: an open game window hides the walking buttons, not its own ones", function()
		local state = { Use = "Consume", Holding = true, Suit = true, WindowOpen = true }
		for _, action in { "Sprint", "InventoryEat", "InventoryDrop", "TakeOffSuit" } do
			expect.falsy(TouchButtons.shown(action, state))
		end
		expect.truthy(TouchButtons.shown("Sprint", {}))
		expect.truthy(TouchButtons.shown("SomeOtherAction", state)) -- a window's own buttons
	end)

	t.test("Config: every walking button and Jump have a slot, Sprint is the big one", function()
		local cfg = Config.TouchButtons
		for _, action in { "Sprint", "Jump", "InventoryTool", "TakeOffSuit", "InventoryEat", "InventoryDrop" } do
			expect.truthy(cfg.Slots[action] ~= nil)
		end
		expect.equal(cfg.Big, "Sprint")
		expect.equal(cfg.Slots.Sprint[1], 0)
		expect.equal(cfg.Slots.Sprint[2], 0)
		expect.equal(cfg.Slots.Jump[1], 0) -- right above Sprint
		expect.equal(cfg.Slots.Jump[2], 1)
		expect.equal(typeof(cfg.SprintOnColor), "Color3")
		-- the arc's top row has a low slot
		for _, action in { "InventoryEat", "InventoryDrop" } do
			expect.truthy(cfg.LowSlots[action] ~= nil)
		end
	end)

	-- user, 2026-12-08: Roblox draws at most 7 action buttons (ContextActionService); the 8th bound
	-- one (the CCTV view's Exit) was simply never made. Every action with an on-screen button has a
	-- slot, so the slots must stay within 7; the CCTV view uses its own buttons.
	t.test("Config: no more on-screen action buttons than Roblox draws (7)", function()
		local count = 0
		for action in Config.TouchButtons.Slots do
			if action ~= "Jump" then -- Roblox's own jump button, not an action button
				count += 1
			end
		end
		expect.truthy(count <= 7)
		for _, action in { "CctvPrev", "CctvNext", "CctvExit" } do
			expect.equal(Config.TouchButtons.Slots[action], nil)
		end
	end)

	-- user, 2026-12-08: the game is played with the phone held sideways only
	t.test("the screen stays in landscape on a phone", function()
		expect.equal(game:GetService("StarterGui").ScreenOrientation, Enum.ScreenOrientation.LandscapeSensor)
	end)
end
