-- Tests for StarterPlayerScripts.Client.GameWindow: which game windows (task mini games, shops, lockers,
-- the CCTV view) are open. User, 2026-12-07: the training panel hides while one is open (it covered
-- their lower part), and the reactor power window closes when another window opens (two hung at once).
return function(t)
	local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
	local GameWindow = require(Client.GameWindow)
	local PanelKit = require(Client.PanelKit)
	local expect = t.expect

	local function gui(root: Instance, name: string, enabled: boolean, marked: boolean?): ScreenGui
		local g = Instance.new("ScreenGui")
		g.Name = name
		g.Enabled = enabled
		if marked then
			GameWindow.mark(g)
		end
		g.Parent = root
		return g
	end

	t.test("openOnes: only marked and enabled windows, without the one left out", function()
		local root = Instance.new("Folder")
		local shop = gui(root, "ShopGui", true, true)
		gui(root, "ValveGui", false, true) -- closed
		gui(root, "HudGui", true, false) -- the HUD is no window
		local power = gui(root, "PowerPanelGui", true, true)
		local open = GameWindow.openOnes(root)
		expect.equal(#open, 2)
		local left = GameWindow.openOnes(root, power)
		expect.equal(#left, 1)
		expect.equal(left[1], shop)
		root:Destroy()
	end)

	t.test("anyOpen: false with no open window or no root", function()
		local root = Instance.new("Folder")
		gui(root, "HudGui", true, false)
		gui(root, "ValveGui", false, true)
		expect.falsy(GameWindow.anyOpen(root))
		expect.falsy(GameWindow.anyOpen(nil))
		local valve = gui(root, "WiresGui", true, true)
		expect.truthy(GameWindow.anyOpen(root))
		expect.falsy(GameWindow.anyOpen(root, valve))
		root:Destroy()
	end)

	-- the CCTV view: its gui is always enabled (the notices), so the view turns its mark on and off
	t.test("setOpen marks an always-enabled gui as an open window and back", function()
		local root = Instance.new("Folder")
		local cctv = gui(root, "ControlRoomGui", true, false)
		GameWindow.setOpen(cctv, true)
		expect.truthy(GameWindow.anyOpen(root))
		GameWindow.setOpen(cctv, false)
		expect.falsy(GameWindow.anyOpen(root))
		root:Destroy()
	end)

	-- the power window closes only when ANOTHER window opens after it (one already open when it
	-- opened must not shut it at once)
	t.test("newlyOpened: a window open now that was not open before", function()
		local a, b = Instance.new("ScreenGui"), Instance.new("ScreenGui")
		expect.falsy(GameWindow.newlyOpened({}, {}))
		expect.truthy(GameWindow.newlyOpened({}, { a }))
		expect.falsy(GameWindow.newlyOpened({ [a] = true }, { a }))
		expect.truthy(GameWindow.newlyOpened({ [a] = true }, { a, b }))
		expect.falsy(GameWindow.newlyOpened({ [a] = true, [b] = true }, { b }))
		a:Destroy()
		b:Destroy()
	end)

	t.test("asSet: the windows as a set", function()
		local a = Instance.new("ScreenGui")
		local set = GameWindow.asSet({ a })
		expect.truthy(set[a])
		expect.equal(next(GameWindow.asSet({})), nil)
		a:Destroy()
	end)

	-- small screens (user, 2026-12-08: on a phone the reactor check's Submit button was off the
	-- bottom): every game window shrinks to fit the screen, FitMargin pixels from its edges

	t.test("fitScale: 1 when the window fits, never bigger", function()
		expect.equal(GameWindow.fitScale(Vector2.new(600, 400), Vector2.new(1920, 1080), 8), 1)
		expect.equal(GameWindow.fitScale(Vector2.new(600, 400), Vector2.new(616, 416), 8), 1)
	end)

	t.test("fitScale: the tighter side decides on a short or narrow screen", function()
		-- a phone: 800 x 302 under the top bar; a 620 x 510 window -> (302 - 16) / 510
		expect.near(GameWindow.fitScale(Vector2.new(620, 510), Vector2.new(800, 302), 8), 286 / 510)
		expect.near(GameWindow.fitScale(Vector2.new(1000, 200), Vector2.new(516, 800), 8), 0.5)
	end)

	t.test("fitScale: never below the least scale, broken input keeps 1", function()
		expect.equal(GameWindow.fitScale(Vector2.new(600, 400), Vector2.new(20, 20), 8), GameWindow.MIN_FIT_SCALE)
		expect.equal(GameWindow.fitScale(Vector2.new(0, 400), Vector2.new(800, 300), 8), 1)
		expect.equal(GameWindow.fitScale(Vector2.new(600, 400), Vector2.new(0, 0), 8), 1) -- not on screen yet
		expect.equal(GameWindow.fitScale(Vector2.new(0 / 0, 400), Vector2.new(800, 300), 8), 1)
	end)

	t.test("fitToScreen: one FitScale UIScale on the window, kept up to date", function()
		local gui = Instance.new("ScreenGui")
		local window = Instance.new("Frame")
		window.Size = UDim2.fromOffset(600, 400)
		window.Parent = gui
		local area = Vector2.new(1920, 1080)
		local update = GameWindow.fitToScreen(gui, window, 8, function()
			return area
		end)
		local scale = window:FindFirstChild("FitScale") :: UIScale
		expect.truthy(scale and scale:IsA("UIScale"))
		expect.equal(scale.Scale, 1)
		area = Vector2.new(800, 216)
		update()
		expect.near(scale.Scale, 0.5)
		-- a window that grows is fitted again
		area = Vector2.new(1920, 1080)
		window.Size = UDim2.fromOffset(600, 2128) -- (1080 - 2 * 8) / 2128 = 0.5
		task.wait() -- property signals may be deferred
		expect.near(scale.Scale, 0.5)
		-- called twice: still one UIScale
		GameWindow.fitToScreen(gui, window, 8)
		local count = 0
		for _, child in window:GetChildren() do
			if child:IsA("UIScale") then
				count += 1
			end
		end
		expect.equal(count, 1)
		gui:Destroy()
	end)

	t.test("every PanelKit window shrinks to fit the screen, unless it scales itself (Fit = false)", function()
		local made = PanelKit.makeWindow({ GuiName = "TestWindow", Size = Vector2.new(300, 200), Title = "Test" })
		expect.truthy(made.Window:FindFirstChild("FitScale"))
		made.Gui:Destroy()
		local own = PanelKit.makeWindow({ GuiName = "TestWindow", Size = Vector2.new(300, 200), Title = "Test", Fit = false })
		expect.equal(own.Window:FindFirstChildOfClass("UIScale"), nil)
		own.Gui:Destroy()
	end)

	t.test("the shop, upgrades, vending machine and locker windows shrink to fit too", function()
		local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
		local made = {
			require(Client.ShopController).makeGui(),
			require(Client.UpgradeController).makeGui(),
			require(Client.KitchenController).makeVendingGui({ { Id = "Chips", Item = "Chips", Name = "Chips", Price = 15 } }),
			require(Client.LockerController).makeGui(8),
		}
		for _, ui in made do
			local scales = {}
			for _, child in ui.Window:GetChildren() do
				if child:IsA("UIScale") then
					table.insert(scales, child)
				end
			end
			expect.equal(#scales, 1)
			expect.equal(scales[1].Name, "FitScale")
			ui.Gui:Destroy()
		end
	end)

	-- Roblox uses only one UIScale per object: no window may get two
	t.test("no game window ends up with two UIScales", function()
		local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
		local function count(window: Instance): number
			local n = 0
			for _, child in window:GetChildren() do
				if child:IsA("UIScale") then
					n += 1
				end
			end
			return n
		end
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		local Bankruptcy = require(game:GetService("ReplicatedStorage").Shared.Bankruptcy)
		local bankrupt = require(Client.BankruptController).makeGui(Bankruptcy.offers(Config.RobuxShop))
		expect.equal(count(bankrupt.Window), 1)
		bankrupt.Gui:Destroy()
		local robux = require(Client.RobuxShopController).makeGui(Config.RobuxShop)
		expect.equal(count(robux.Window), 1)
		robux.Gui:Destroy()
		local shift = require(Client.ShiftController).makeGui()
		expect.equal(count(shift.Window), 1)
		shift.Gui:Destroy()
		-- the pressure gauge had its own UIScale next to FitScale (2026-12-08)
		local gauge = require(Client.GaugeController).makeGui()
		expect.equal(count(gauge.Window), 1)
		gauge.Gui:Destroy()
		-- the ventilation too (it set the scale itself and fought FitScale)
		local vent = require(Client.VentilationController).makeGui(3)
		expect.equal(count(vent.Window), 1)
		vent.Gui:Destroy()
	end)

	t.test("every PanelKit window is a game window", function()
		local made = PanelKit.makeWindow({ GuiName = "TestWindow", Size = Vector2.new(300, 200), Title = "Test" })
		local root = Instance.new("Folder")
		made.Gui.Parent = root
		expect.falsy(GameWindow.anyOpen(root)) -- built hidden
		made.Gui.Enabled = true
		expect.truthy(GameWindow.anyOpen(root))
		root:Destroy()
	end)

	-- user, 2026-12-08: on a phone the windows covered the whole screen; now at most `share` of it
	t.test("fitScale with a share: never more than that part of the screen", function()
		expect.equal(GameWindow.fitScale(Vector2.new(600, 400), Vector2.new(1920, 1080), 8, 0.85), 1)
		-- a phone: 666 x 316; a 560 x 500 window -> 0.85 * 316 / 500
		expect.near(GameWindow.fitScale(Vector2.new(560, 500), Vector2.new(666, 316), 8, 0.85), 0.85 * 316 / 500)
		-- without a share: as before (the margin only)
		expect.near(GameWindow.fitScale(Vector2.new(560, 500), Vector2.new(666, 316), 8), 300 / 500)
	end)

	t.test("fitToScreen with a share keeps the window inside that part of the screen", function()
		local gui = Instance.new("ScreenGui")
		local window = Instance.new("Frame")
		window.Size = UDim2.fromOffset(600, 400)
		window.Parent = gui
		GameWindow.fitToScreen(gui, window, 8, function()
			return Vector2.new(666, 316)
		end, 0.85)
		local scale = window:FindFirstChild("FitScale") :: UIScale
		-- UIScale.Scale is stored as a 32-bit float: compare with a little slack
		expect.truthy(400 * scale.Scale <= 0.85 * 316 + 1e-3)
		expect.truthy(600 * scale.Scale <= 0.85 * 666 + 1e-3)
		gui:Destroy()
	end)

	t.test("Config: game windows take at most 85 % of the screen", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		expect.equal(Config.PanelUi.MaxScreenShare, 0.85)
	end)
	-- user, 2026-12-08: on a phone the shrunk windows had ~8 px text (the reactor check's norms could
	-- not be read). A window still fits the screen whole (no scrolling), but on a phone it may use the
	-- whole screen, and its text grows up to Config.PanelUi.PhoneMinText (18 px) on screen as far as
	-- it fits its own box.

	t.test("phoneTextSize: text below the least on-screen size grows, bigger text stays", function()
		-- 14 at scale 0.6 = 8.4 on screen -> ceil(18 / 0.6) = 30
		expect.equal(GameWindow.phoneTextSize(14, 0.6, 18), 30)
		expect.equal(GameWindow.phoneTextSize(40, 0.6, 18), 40)
		expect.equal(GameWindow.phoneTextSize(15, 1.25, 18), 15) -- 18.75 on screen
		expect.equal(GameWindow.phoneTextSize(14, 1, 18), 18)
	end)

	t.test("phoneTextSize: broken input keeps the text size, never above Roblox's 100", function()
		expect.equal(GameWindow.phoneTextSize(14, 0, 18), 14)
		expect.equal(GameWindow.phoneTextSize(14, 0 / 0, 18), 14)
		expect.equal(GameWindow.phoneTextSize(14, 1, 0 / 0), 14)
		expect.equal(GameWindow.phoneTextSize(14, 0.01, 18), 100)
	end)

	t.test("isPhone: a touch screen without a keyboard", function()
		expect.truthy(GameWindow.isPhone(true, false))
		expect.falsy(GameWindow.isPhone(true, true))
		expect.falsy(GameWindow.isPhone(false, false))
	end)

	t.test("phoneOverride (tests) makes this device a phone and back", function()
		GameWindow.phoneOverride = true
		expect.truthy(GameWindow.onPhone())
		GameWindow.phoneOverride = nil
		expect.falsy(GameWindow.onPhone()) -- the test server
	end)

	local function phoneWindow(w: number, h: number): (ScreenGui, Frame, TextLabel)
		local gui = Instance.new("ScreenGui")
		local window = Instance.new("Frame")
		window.Size = UDim2.fromOffset(w, h)
		window.Parent = gui
		local hint = Instance.new("TextLabel")
		hint.Size = UDim2.fromOffset(200, 24)
		hint.TextSize = 14
		hint.Parent = window
		return gui, window, hint
	end

	local function maxSize(text: TextLabel): number?
		local c = text:FindFirstChild("PhoneTextSize") :: UITextSizeConstraint?
		return if c then c.MaxTextSize else nil
	end

	t.test("fitToScreen on a phone: the whole window on screen, the whole screen used, no scrolling", function()
		local gui, window = phoneWindow(620, 510)
		GameWindow.fitToScreen(gui, window, 8, function()
			return Vector2.new(705, 280)
		end, 0.85, true)
		expect.equal(gui:FindFirstChildWhichIsA("ScrollingFrame", true), nil)
		expect.equal(window.Parent, gui)
		local scale = (window:FindFirstChild("FitScale") :: UIScale).Scale
		expect.near(scale, 264 / 510, 1e-3) -- the margins only, not 85 %
		expect.truthy(510 * scale <= 280 - 16 + 1e-3) -- fits whole
		gui:Destroy()
	end)

	t.test("phone text: small text scales to fit its box, up to the readable size", function()
		local gui, window, hint = phoneWindow(620, 510)
		GameWindow.fitToScreen(gui, window, 8, function()
			return Vector2.new(705, 280)
		end, 0.85, true)
		local scale = (window:FindFirstChild("FitScale") :: UIScale).Scale
		expect.truthy(hint.TextScaled) -- never bigger than its box
		expect.equal(maxSize(hint), math.ceil(18 / scale - 1e-4))
		gui:Destroy()
	end)

	t.test("phone text: labels added later too; big text, own TextScaled and AutomaticSize left alone", function()
		local gui, window = phoneWindow(520, 400)
		GameWindow.fitToScreen(gui, window, 8, function()
			return Vector2.new(705, 280)
		end, 0.85, true)
		local scale = (window:FindFirstChild("FitScale") :: UIScale).Scale
		local row = Instance.new("Frame")
		row.Parent = window
		local norm = Instance.new("TextLabel")
		norm.TextSize = 13
		norm.Parent = row
		task.wait() -- DescendantAdded may be deferred
		expect.truthy(norm.TextScaled)
		expect.equal(maxSize(norm), math.ceil(18 / scale - 1e-4))
		norm.TextSize = 60 -- the game makes it big: as the game made it
		task.wait()
		expect.falsy(norm.TextScaled)
		expect.equal(maxSize(norm), nil)
		local own = Instance.new("TextLabel")
		own.TextScaled = true
		own.TextSize = 8
		own.Parent = window
		local auto = Instance.new("TextLabel")
		auto.AutomaticSize = Enum.AutomaticSize.Y
		auto.TextSize = 8
		auto.Parent = window
		task.wait()
		expect.equal(maxSize(own), nil)
		expect.falsy(auto.TextScaled)
		expect.equal(maxSize(auto), nil)
		gui:Destroy()
	end)

	t.test("fitToScreen off a phone: 85 % of the screen, text untouched", function()
		local gui, window, hint = phoneWindow(620, 510)
		GameWindow.fitToScreen(gui, window, 8, function()
			return Vector2.new(705, 280)
		end, 0.85)
		local scale = (window:FindFirstChild("FitScale") :: UIScale).Scale
		expect.near(scale, 0.85 * 280 / 510, 1e-3)
		expect.falsy(hint.TextScaled)
		expect.equal(maxSize(hint), nil)
		expect.equal(hint.TextSize, 14)
		gui:Destroy()
	end)

	t.test("PanelKit: Phone = true gives the phone fit; off a phone nothing changes", function()
		local made = PanelKit.makeWindow({ GuiName = "TestWindow", Size = Vector2.new(300, 200), Title = "Test", Phone = true })
		local title = made.Window:FindFirstChild("TitlePlate", true)
		expect.truthy(made.Window:FindFirstChild("FitScale"))
		expect.truthy(title ~= nil)
		made.Gui:Destroy()
		-- the test server has no touch screen: the default is the computer layout
		local plain = PanelKit.makeWindow({ GuiName = "TestWindow", Size = Vector2.new(300, 200), Title = "Test" })
		for _, d in plain.Window:GetDescendants() do
			if d.Name == "PhoneTextSize" then
				error("a computer window got phone text")
			end
		end
		plain.Gui:Destroy()
	end)

	t.test("Config: phone text up to 18 px", function()
		local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
		expect.equal(Config.PanelUi.PhoneMinText, 18)
	end)
end
