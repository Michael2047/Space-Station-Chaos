-- Tests for ReplicatedStorage.Shared.CameraGuard: the first-person camera never ends up inside or
-- behind a ceiling or a wall (jumping off tall furniture pushed the head into the roof and showed
-- the sky). The client casts from the body to the eye; a hit pulls the eye back in front of it.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local CameraGuard = require(ReplicatedStorage.Shared.CameraGuard)
	local Config = require(ReplicatedStorage.Shared.Config)
	local expect = t.expect

	local FROM = Vector3.new(0, 10, 0)
	local EYE = Vector3.new(0, 13, 0)

	t.test("Config.CameraGuard.Margin is a small positive gap", function()
		local margin = Config.CameraGuard.Margin
		expect.truthy(margin > 0 and margin < 1)
	end)

	t.test("clampEye leaves the eye alone when nothing is in the way", function()
		local eye = CameraGuard.clampEye(FROM, EYE, nil, 0.3)
		expect.near((eye - EYE).Magnitude, 0, 1e-6)
	end)

	t.test("clampEye pulls the eye under a ceiling it went through", function()
		-- the roof's underside is 2 above the body point, the eye 3 above it
		local eye = CameraGuard.clampEye(FROM, EYE, 2, 0.3)
		expect.near(eye.Y, 11.7, 1e-6)
		expect.near(eye.X, 0, 1e-6)
	end)

	t.test("clampEye works along any direction (a wall beside the head)", function()
		local eye = CameraGuard.clampEye(Vector3.zero, Vector3.new(4, 0, 0), 1, 0.25)
		expect.near((eye - Vector3.new(0.75, 0, 0)).Magnitude, 0, 1e-6)
	end)

	t.test("clampEye never moves the eye behind the body point", function()
		local eye = CameraGuard.clampEye(FROM, EYE, 0.1, 0.3)
		expect.near((eye - FROM).Magnitude, 0, 1e-6)
	end)

	t.test("clampEye ignores a broken hit distance", function()
		for _, bad in { 0 / 0, -1, math.huge } do
			local eye = CameraGuard.clampEye(FROM, EYE, bad, 0.3)
			expect.near((eye - EYE).Magnitude, 0, 1e-6)
		end
	end)

	t.test("clampEye with the eye on the body point stays put", function()
		local eye = CameraGuard.clampEye(FROM, FROM, 0, 0.3)
		expect.near((eye - FROM).Magnitude, 0, 1e-6)
	end)

	-- focus: where the guard's ray starts. Bug: a dead player watching a teammate who left the room
	-- had the ray start at their own body (still in that room), so the wall pulled the camera back
	-- there and it got stuck.

	local function character(name: string): (Model, BasePart, Humanoid)
		local model = Instance.new("Model")
		model.Name = name
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Parent = model
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = model
		return model, root, humanoid
	end

	local function has(list: { Instance }, item: Instance): boolean
		return table.find(list, item) ~= nil
	end

	t.test("focus: your own body while the camera follows you", function()
		local me, myRoot, myHumanoid = character("Me")
		local part, ignore = CameraGuard.focus(myHumanoid, me)
		expect.equal(part, myRoot)
		expect.truthy(has(ignore, me))
		me:Destroy()
	end)

	t.test("focus: the watched teammate's body while spectating, ignoring both bodies", function()
		local me = character("Me")
		local mate, mateRoot, mateHumanoid = character("Mate")
		local part, ignore = CameraGuard.focus(mateHumanoid, me)
		expect.equal(part, mateRoot)
		expect.truthy(has(ignore, mate))
		expect.truthy(has(ignore, me)) -- your own lying body is never the wall
		me:Destroy()
		mate:Destroy()
	end)

	t.test("focus: a part as the camera subject is used itself", function()
		local me = character("Me")
		local block = Instance.new("Part")
		local part, ignore = CameraGuard.focus(block, me)
		expect.equal(part, block)
		expect.truthy(has(ignore, block))
		me:Destroy()
		block:Destroy()
	end)

	t.test("focus: a subject without a body falls back to your own; nothing at all is nil", function()
		local me, myRoot = character("Me")
		local loose = Instance.new("Humanoid") -- not in a character
		expect.equal((CameraGuard.focus(loose, me)), myRoot)
		expect.equal((CameraGuard.focus(nil, me)), myRoot)
		local part, ignore = CameraGuard.focus(nil, nil)
		expect.equal(part, nil)
		expect.equal(#ignore, 0)
		me:Destroy()
		loose:Destroy()
	end)
end
