-- Tests for StarterPlayerScripts.Client.FitnessController: the treadmill's time bar and what counts
-- as a click on the punching bag.
return function(t)
	local FitnessController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.FitnessController)
	local expect = t.expect

	t.test("makeRunBar: a hidden bar with a fill and a label, never in the way of clicks", function()
		local gui = FitnessController.makeRunBar()
		expect.equal(gui.Enabled, false)
		local frame = gui:FindFirstChild("Bar", true)
		expect.truthy(frame ~= nil)
		expect.truthy(frame:FindFirstChild("Fill", true) ~= nil)
		expect.truthy(frame:FindFirstChild("Label", true) ~= nil)
		for _, d in gui:GetDescendants() do
			if d:IsA("GuiObject") then
				expect.falsy(d.Active)
			end
			expect.falsy(d:IsA("CanvasGroup")) -- they blur text
		end
		gui:Destroy()
	end)

	t.test("setRunBar fills the bar, writes the text and shows it; nil hides it", function()
		local gui = FitnessController.makeRunBar()
		FitnessController.setRunBar(gui, 0.25, "23 s")
		expect.truthy(gui.Enabled)
		local fill = gui:FindFirstChild("Fill", true) :: Frame
		expect.near(fill.Size.X.Scale, 0.25, 1e-6)
		expect.truthy(string.find((gui:FindFirstChild("Label", true) :: TextLabel).Text, "23 s", 1, true) ~= nil)
		FitnessController.setRunBar(gui, 2, "0 s")
		expect.near(fill.Size.X.Scale, 1, 1e-6) -- clamped
		FitnessController.setRunBar(gui, nil, nil)
		expect.falsy(gui.Enabled)
		gui:Destroy()
	end)

	t.test("isBagHit: only the bag's hitbox (or a part of the bag model)", function()
		local bag = Instance.new("Model")
		local hitbox = Instance.new("Part")
		hitbox.Name = "Hitbox"
		hitbox.Parent = bag
		local other = Instance.new("Part")
		expect.truthy(FitnessController.isBagHit(hitbox, bag))
		expect.falsy(FitnessController.isBagHit(other, bag))
		expect.falsy(FitnessController.isBagHit(nil, bag))
		expect.falsy(FitnessController.isBagHit(hitbox, nil))
		bag:Destroy()
		other:Destroy()
	end)
	-- runCamera: on RunStart the camera turns to look where the runner faces (into the room, user
	-- 2026-12-06), level, from where it is; a missing or vertical facing keeps the camera as it is.

	t.test("runCamera looks level along the runner's facing from the same spot", function()
		local cam = CFrame.lookAt(Vector3.new(1, 7, 2), Vector3.new(1, 0, 3)) -- looking down
		local cf = FitnessController.runCamera(cam, Vector3.new(-1, 0.3, -1))
		expect.near((cf.Position - cam.Position).Magnitude, 0, 1e-6)
		expect.near(cf.LookVector.Y, 0, 1e-6)
		expect.near(cf.LookVector:Dot(Vector3.new(-1, 0, -1).Unit), 1, 1e-6)
	end)

	t.test("runCamera without a usable facing leaves the camera alone", function()
		local cam = CFrame.new(1, 2, 3)
		expect.equal(FitnessController.runCamera(cam, nil), cam)
		expect.equal(FitnessController.runCamera(cam, Vector3.new(0, 1, 0)), cam)
	end)
end
