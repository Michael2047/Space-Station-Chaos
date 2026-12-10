-- Tests for StarterPlayerScripts.Client.ToiletController: the Poop prompt shows only to the
-- player sitting on that toilet.
return function(t)
	local ToiletController = require(game:GetService("StarterPlayer").StarterPlayerScripts.Client.ToiletController)
	local expect = t.expect

	local function seat(name: string): Seat
		local s = Instance.new("Seat")
		s.Name = name
		return s
	end

	t.test("poopPromptFor finds the Poop prompt of a toilet seat", function()
		local s = seat("ToiletSeat")
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PoopPrompt"
		prompt.Parent = s
		expect.equal(ToiletController.poopPromptFor(s), prompt)
		s:Destroy()
	end)

	t.test("poopPromptFor finds the prompt on the spot in front of the seat", function()
		local s = seat("ToiletSeat")
		local spot = Instance.new("Attachment")
		spot.Parent = s
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PoopPrompt"
		prompt.Parent = spot
		expect.equal(ToiletController.poopPromptFor(s), prompt)
		s:Destroy()
	end)

	-- The camera looks wherever it looked before sitting down; Roblox hides off-screen prompts. So
-- the prompt's spot follows the view: ahead of the camera and a little below the middle.
	t.test("spotPosition is ahead of the camera and a little below where it looks", function()
		local camera = CFrame.lookAt(Vector3.new(0, 5, 0), Vector3.new(0, 5, -10))
		local at = ToiletController.spotPosition(camera)
		local p = camera:PointToObjectSpace(at)
		expect.truthy(p.Z < -2 and p.Z > -4) -- ahead, close
		expect.truthy(p.Y < 0 and p.Y > -2) -- a little below the middle of the screen
		expect.near(p.X, 0, 1e-4)
	end)

	t.test("spotPosition turns with the camera", function()
		local camera = CFrame.lookAt(Vector3.new(0, 5, 0), Vector3.new(10, 5, 0))
		local at = ToiletController.spotPosition(camera)
		expect.truthy(at.X > 2) -- looking +X: the spot is at +X
	end)

	t.test("poopPromptFor is nil for any other seat or for nothing", function()
		local chair = seat("Chair")
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "PoopPrompt"
		prompt.Parent = chair
		expect.equal(ToiletController.poopPromptFor(chair), nil)
		expect.equal(ToiletController.poopPromptFor(seat("ToiletSeat")), nil) -- no prompt (yet)
		expect.equal(ToiletController.poopPromptFor(nil), nil)
		chair:Destroy()
	end)
end
