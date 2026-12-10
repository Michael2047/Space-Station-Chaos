-- Tests for StarterPlayerScripts.Client.ShopController: the ordering terminal window.
return function(t)
	local ShopController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ShopController)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	t.test("makeGui builds a hidden window with a tab for every section", function()
		local ui = ShopController.makeGui()
		expect.truthy(ui.Gui:IsA("ScreenGui"))
		expect.falsy(ui.Gui.Enabled)
		for _, section in Config.Shop.Sections do
			expect.truthy(ui.Tabs[section] ~= nil)
		end
		expect.truthy(ui.Order:IsA("TextButton"))
		ui.Gui:Destroy()
	end)

	-- First person locks the mouse; the open window must free it (a Modal button does that).
	t.test("the open window frees the mouse (Modal close button)", function()
		local ui = ShopController.makeGui()
		expect.truthy(ui.Close.Modal)
		ui.Gui:Destroy()
	end)

	-- Upgrades are bought at their own terminal in the Control Room (UpgradeController), not here.
	t.test("the ordering terminal has no Upgrades tab", function()
		local ui = ShopController.makeGui()
		expect.equal(ui.Tabs.Upgrades, nil)
		ui.Gui:Destroy()
	end)

	t.test("a goods tab has + and - buttons for every item", function()
		local ui = ShopController.makeGui()
		ShopController.showSection(ui, "Fuel", {})
		local buttons = 0
		for _, d in ui.List:GetDescendants() do
			if d:IsA("TextButton") then
				buttons += 1
			end
		end
		local fuel = 0
		for _, entry in Config.Shop.Catalog do
			if entry.Section == "Fuel" then
				fuel += 1
			end
		end
		expect.equal(buttons, fuel * 2)
		ui.Gui:Destroy()
	end)

	-- the training's order step (user, 2026-12-09): the tab and the card of each item to buy are lit
	local function hinted(object: Instance?): boolean
		return object ~= nil and object:FindFirstChild(ShopController.HINT) ~= nil
	end

	t.test("showSection with hints lights the hinted tabs and cards, nothing else", function()
		local ui = ShopController.makeGui()
		local hints = { HazmatSuit = true, U235 = true }
		ShopController.showSection(ui, "Fuel", {}, nil, hints)
		expect.truthy(hinted(ui.Tabs.Fuel))
		expect.truthy(hinted(ui.Tabs.Tools))
		expect.falsy(hinted(ui.Tabs.Food))
		expect.falsy(hinted(ui.Tabs.Medicine))
		expect.truthy(hinted(ui.List:FindFirstChild("U235")))
		expect.falsy(hinted(ui.List:FindFirstChild("U238")))
		expect.falsy(hinted(ui.List:FindFirstChild("Pu239")))
		-- the suit is bought: only the fuel is still lit; drawn again, never two strokes on one tab
		ShopController.showSection(ui, "Fuel", {}, nil, { U235 = true })
		ShopController.showSection(ui, "Fuel", {}, nil, { U235 = true })
		expect.falsy(hinted(ui.Tabs.Tools))
		expect.truthy(hinted(ui.Tabs.Fuel))
		local strokes = 0
		for _, child in ui.Tabs.Fuel:GetChildren() do
			if child.Name == ShopController.HINT then
				strokes += 1
			end
		end
		expect.equal(strokes, 1)
		-- no hints (a normal shift): nothing lit
		ShopController.showSection(ui, "Tools", {})
		for _, tab in ui.Tabs do
			expect.falsy(hinted(tab))
		end
		expect.falsy(hinted(ui.List:FindFirstChild("HazmatSuit")))
		ui.Gui:Destroy()
	end)
end
