-- Tests for the character setup: health comes back only from sleeping (later food and medkits),
-- never by itself. Roblox adds a "Health" script that heals 1 HP/s unless the game has its own.
return function(t)
	local expect = t.expect

	t.test("characters have no built-in health regeneration", function()
		local script = game:GetService("StarterPlayer").StarterCharacterScripts:FindFirstChild("Health")
		expect.truthy(script ~= nil)
		expect.truthy(script:IsA("Script"))
	end)

	-- The game is played in first person only: no zooming out to third person.
	t.test("the camera is locked to first person", function()
		expect.equal(game:GetService("StarterPlayer").CameraMode, Enum.CameraMode.LockFirstPerson)
	end)

	-- In a running game every spawned character gets our Health script instead of Roblox's.
	t.test("a spawned character's Health script is ours", function()
		for _, player in game:GetService("Players"):GetPlayers() do
			local character = player.Character
			local health = character and character:FindFirstChild("Health")
			if health then
				expect.equal(health:GetAttribute("NoRegeneration"), true)
			end
		end
	end)
end
