--!strict
-- Replaces Roblox's default "Health" character script, which heals 1 HP every second.
-- In this game health comes back only from sleeping (later also food and medkits), so this script
-- does nothing except mark itself for the tests.

script:SetAttribute("NoRegeneration", true)
