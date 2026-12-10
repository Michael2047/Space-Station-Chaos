-- Tests for ServerScriptService.Server.ShopServer helpers: the delivery box and the terminal screen.
return function(t)
	local ShopServer = require(game:GetService("ServerScriptService").Server.ShopServer)
	local expect = t.expect

	-- makeBox: the crate the drone drops. It is an item: a short click opens it, holding carries it.

	t.test("makeBox is a carriable item that remembers its contents", function()
		local box = ShopServer.makeBox(CFrame.new(0, 50, 0), { "U235", "Banana", "Banana" })
		expect.truthy(box:IsA("BasePart"))
		expect.equal(box:GetAttribute("ItemKind"), "DeliveryBox")
		expect.equal(box:GetAttribute("Contents"), "U235,Banana,Banana")
		expect.falsy(box.Anchored) -- it falls onto the platform
		box:Destroy()
	end)

	-- Opening is a short click handled by the carry controls, not a ClickDetector.
	t.test("makeBox has no ClickDetector", function()
		local box = ShopServer.makeBox(CFrame.new(), { "U235" })
		expect.equal(box:FindFirstChildOfClass("ClickDetector"), nil)
		box:Destroy()
	end)

	t.test("boxContents reads the ids back", function()
		local box = ShopServer.makeBox(CFrame.new(), { "U235", "Banana" })
		expect.deepEqual(ShopServer.boxContents(box), { "U235", "Banana" })
		box:SetAttribute("Contents", nil)
		expect.deepEqual(ShopServer.boxContents(box), {})
		box:Destroy()
	end)

	-- screenText: what the terminal's own screen shows

	t.test("screenText shows the state of the terminal", function()
		expect.equal(ShopServer.screenText(false, nil, 100), "ORDER TERMINAL\nPress E")
		expect.equal(ShopServer.screenText(true, nil, 100), "OFFLINE\nNo power")
		expect.equal(ShopServer.screenText(false, 105, 100), "ORDER TERMINAL\nDelivery in 5 s")
	end)

	-- the ship (2026-12-10): the box drops through the cargo hatch into the Cargo Bay
	t.test("arrivedText names the Cargo Bay", function()
		expect.equal(ShopServer.arrivedText(), "Delivery arrived in the Cargo Bay")
	end)
end
