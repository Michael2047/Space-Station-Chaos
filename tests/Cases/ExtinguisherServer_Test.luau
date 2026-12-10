-- Tests for ServerScriptService.Server.ExtinguisherServer helpers.
return function(t)
	local ExtinguisherServer = require(game:GetService("ServerScriptService").Server.ExtinguisherServer)
	local expect = t.expect

	-- findMounts: the invisible mount parts (Storage Warehouse, the corridor by the server room)

	t.test("findMounts finds every part named ExtinguisherMount (storage, corridor...)", function()
		local folder = Instance.new("Folder")
		local storage = Instance.new("Folder")
		storage.Parent = folder
		local a = Instance.new("Part")
		a.Name = "ExtinguisherMount"
		a.Parent = storage
		local b = Instance.new("Part")
		b.Name = "ExtinguisherMount"
		b.Parent = folder
		local other = Instance.new("Part")
		other.Name = "ExtinguisherBracket"
		other.Parent = folder
		local found = ExtinguisherServer.findMounts(folder)
		expect.equal(#found, 2)
		expect.truthy((found[1] == a or found[1] == b) and (found[2] == a or found[2] == b) and found[1] ~= found[2])
		expect.equal(#ExtinguisherServer.findMounts(nil), 0)
		folder:Destroy()
	end)

	-- isMountFree: an extinguisher hangs on a mount only when none hangs there already

	t.test("isMountFree: taken by an extinguisher hanging on it, not by one hanging on another mount", function()
		local cfg = { MountRange = 2 }
		local mount = Vector3.new(0, 0, 0)
		expect.truthy(ExtinguisherServer.isMountFree(mount, {}, cfg))
		local onIt = { Position = Vector3.new(0.5, 0, 0), OnMount = true }
		local onOther = { Position = Vector3.new(50, 0, 0), OnMount = true }
		local lyingClose = { Position = Vector3.new(1, 0, 0), OnMount = false }
		expect.falsy(ExtinguisherServer.isMountFree(mount, { onIt }, cfg))
		expect.truthy(ExtinguisherServer.isMountFree(mount, { onOther }, cfg))
		expect.truthy(ExtinguisherServer.isMountFree(mount, { lyingClose }, cfg)) -- not hung up yet
	end)

	t.test("awayFromAll: an extinguisher taken off a mount must leave every mount before it hangs again", function()
		local cfg = { MountRange = 2 }
		local mounts = { Vector3.new(0, 0, 0), Vector3.new(40, 0, 0) }
		expect.falsy(ExtinguisherServer.awayFromAll(Vector3.new(2.5, 0, 0), mounts, cfg))
		expect.falsy(ExtinguisherServer.awayFromAll(Vector3.new(41, 0, 0), mounts, cfg))
		expect.truthy(ExtinguisherServer.awayFromAll(Vector3.new(20, 0, 0), mounts, cfg))
		expect.truthy(ExtinguisherServer.awayFromAll(Vector3.new(20, 0, 0), {}, cfg))
	end)

	-- setSpray: the hand copy's powder on/off for everyone, plus Spraying for the holder's own screen
	t.test("setSpray switches the spray and marks the copy Spraying", function()
		local visual = Instance.new("Model")
		local part = Instance.new("Part")
		part.Parent = visual
		local spray = Instance.new("ParticleEmitter")
		spray.Name = "Spray"
		spray.Enabled = false
		spray.Parent = part
		ExtinguisherServer.setSpray(visual, true)
		expect.truthy(spray.Enabled)
		expect.equal(visual:GetAttribute("Spraying"), true)
		ExtinguisherServer.setSpray(visual, false)
		expect.falsy(spray.Enabled)
		expect.equal(visual:GetAttribute("Spraying"), nil)
		visual:Destroy()
	end)

	-- isExtinguisher: only fire extinguishers spray

	t.test("isExtinguisher by item kind", function()
		local ext = Instance.new("Part")
		ext:SetAttribute("ItemKind", "FireExtinguisher")
		local rod = Instance.new("Part")
		rod:SetAttribute("ItemKind", "FuelRod")
		expect.truthy(ExtinguisherServer.isExtinguisher(ext))
		expect.falsy(ExtinguisherServer.isExtinguisher(rod))
		expect.falsy(ExtinguisherServer.isExtinguisher(nil))
		ext:Destroy()
		rod:Destroy()
	end)
end
