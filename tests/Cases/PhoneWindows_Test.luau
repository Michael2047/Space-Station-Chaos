-- User, 2026-12-08: on a phone every game window must fit the screen WHOLE and have big text. Each
-- window has a compact phone layout that shows at full size (scale 1) on a Galaxy A06, the smallest
-- phone we test on (705 x 280 for the GUI, FitMargin 8 px round it): at most 689 x 264 pixels,
-- nothing sticking out of it, and no text smaller than MIN_TEXT (the equipment tag on the title
-- plate is decoration).
return function(t)
	local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local GameWindow = require(Client.GameWindow)
	local expect = t.expect

	local MAX = Vector2.new(705 - 16, 280 - 16)
	local MIN_TEXT = 14

	local builds: { [string]: () -> any } = {
		ReactorCheck = function()
			return require(Client.ReactorCheckController).makeGui()
		end,
		Gauge = function()
			return require(Client.GaugeController).makeGui()
		end,
		Breaker = function()
			return require(Client.BreakerController).makeGui(Config.Breaker)
		end,
		Wires = function()
			return require(Client.WiresController).makeGui(#Config.Wires.Colors)
		end,
		ServerRepair = function()
			return require(Client.ServerRepairController).makeGui(Config.ServerRepair.Buttons)
		end,
		Ventilation = function()
			return require(Client.VentilationController).makeGui(Config.Ventilation.TrashCount)
		end,
		Valve = function()
			return require(Client.ValveController).makeGui()
		end,
		Coolant = function()
			return require(Client.CoolantController).makeGui(Config.Coolant.Containers, Config.Coolant.Divisions)
		end,
		PowerPanel = function()
			return require(Client.PowerPanelController).makeGui()
		end,
		Shop = function()
			return require(Client.ShopController).makeGui()
		end,
		Upgrades = function()
			return require(Client.UpgradeController).makeGui()
		end,
		Locker = function()
			return require(Client.LockerController).makeGui(Config.Lockers.Slots)
		end,
		Fridge = function()
			return require(Client.LockerController).makeGui(Config.Kitchen.Fridge.Slots, "FRIDGE  (click food to take it)", "FridgeGui")
		end,
		Vending = function()
			return require(Client.KitchenController).makeVendingGui(Config.Kitchen.Vending.Snacks)
		end,
		Diagnostics = function()
			local Info = require(Client.InfoWindowController)
			return Info.makeGui(Info.WINDOWS.Diagnostics)
		end,
		ReactorTerminal = function()
			local Info = require(Client.InfoWindowController)
			return Info.makeGui(Info.WINDOWS.ReactorTerminal)
		end,
	}

	local function shownSize(text: TextLabel | TextButton): number
		local c = text:FindFirstChildWhichIsA("UITextSizeConstraint")
		return if text.TextScaled and c then c.MaxTextSize else text.TextSize
	end

	-- the problems of one window built in the phone layout
	local function problems(name: string, ui: any): { string }
		local found = {}
		local window: Frame = ui.Window or ui.Gui:FindFirstChild("Window")
		local w, h = window.Size.X.Offset, window.Size.Y.Offset
		if w > MAX.X or h > MAX.Y then
			table.insert(found, string.format("%s: %dx%d is bigger than %dx%d", name, w, h, MAX.X, MAX.Y))
		end
		-- where it sits on the A06's screen (705 x 280): whole, nothing off an edge
		local area = Vector2.new(705, 280)
		local left = window.Position.X.Scale * area.X + window.Position.X.Offset - window.AnchorPoint.X * w
		local top = window.Position.Y.Scale * area.Y + window.Position.Y.Offset - window.AnchorPoint.Y * h
		if left < 0 or top < 0 or left + w > area.X or top + h > area.Y then
			table.insert(found, string.format("%s: off the screen (%d,%d %dx%d)", name, left, top, w, h))
		end
		for _, child in window:GetChildren() do
			-- the stamp and the vent's trash are placed when the game opens
			if child:IsA("GuiObject") and child.Visible and child.Name ~= "Stamp" and not string.match(child.Name, "^Trash") then
				local p, z = child.Position, child.Size
				local cw = z.X.Scale * w + z.X.Offset
				local ch = z.Y.Scale * h + z.Y.Offset
				local x = p.X.Scale * w + p.X.Offset - child.AnchorPoint.X * cw
				local y = p.Y.Scale * h + p.Y.Offset - child.AnchorPoint.Y * ch
				if x < -1 or y < -1 or x + cw > w + 1 or y + ch > h + 1 then
					table.insert(found, string.format("%s: %s sticks out (%d,%d %dx%d)", name, child.Name, x, y, cw, ch))
				end
			end
		end
		local plate = window:FindFirstChild("TitlePlate")
		for _, d in window:GetDescendants() do
			if (d:IsA("TextLabel") or d:IsA("TextButton")) and not (plate and d:IsDescendantOf(plate)) and d.Name ~= "Tag" and d.Text ~= "" then
				if shownSize(d) < MIN_TEXT then
					table.insert(found, string.format("%s: %q is %d px", name, d.Text, shownSize(d)))
				end
			end
		end
		return found
	end

	t.test("every game window has a phone layout that fits a Galaxy A06 at full size", function()
		GameWindow.phoneOverride = true
		local all = {}
		local ok, err = pcall(function()
			for name, build in builds do
				local ui = build()
				for _, p in problems(name, ui) do
					table.insert(all, p)
				end
				ui.Gui:Destroy()
			end
		end)
		GameWindow.phoneOverride = nil
		if not ok then
			error(err)
		end
		if #all > 0 then
			table.sort(all)
			error(#all .. " problem(s):\n" .. table.concat(all, "\n"))
		end
	end)

	t.test("on a computer the windows keep their size (only phones get the compact layout)", function()
		expect.equal(require(Client.ReactorCheckController).makeGui().Window.Size, UDim2.fromOffset(620, 490))
	end)
end
