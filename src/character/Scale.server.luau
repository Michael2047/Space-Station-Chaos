--!strict
-- Makes this player's character Config.Character.Scale times bigger (see Shared.CharacterScale).
-- Runs on the server in every spawned character. It waits for the avatar's clothes and accessories
-- first: ScaleTo only scales what the character already has.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterScale = require(ReplicatedStorage.Shared.CharacterScale)
local Config = require(ReplicatedStorage.Shared.Config)

local APPEARANCE_TIMEOUT = 5 -- seconds; after this the character is scaled anyway

local character = script.Parent :: Model
local player = Players:GetPlayerFromCharacter(character)
if player and not player:HasAppearanceLoaded() then
	local started = os.clock()
	while not player:HasAppearanceLoaded() and os.clock() - started < APPEARANCE_TIMEOUT and character.Parent do
		task.wait(0.1)
	end
end
if character.Parent then
	CharacterScale.apply(character, Config.Character.Scale)
end
