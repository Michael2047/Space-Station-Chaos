--!strict
-- Where puddles appear (PuddleServer) and where the mop lies at the start of every round.
-- Edit this list to add, move or remove puddle spots:
--   Id        a unique name for the spot
--   Kind      "Water" or "Toxic" (Config.Puddles.Kinds)
--   Position  a point ON the floor (Y = the floor's top surface): the puddle lies flat on it
-- A spot with a missing id, an unknown kind or no position is skipped (Shared.Puddles.validSpots).
-- How often puddles come back and what they do: Config.Puddles.

local PuddleSpots = {}

PuddleSpots.Spots = table.freeze({
	-- the ship (1.5x, 2026-12-10). Decks: main floor top y 1, the engine pit -17, the engineering deck -42.
	-- Engine room pit, south of the engine core (clear of the fuel panel and the ramp)
	table.freeze({ Id = "EngineCore", Kind = "Toxic", Position = Vector3.new(90, -17, 16.5) }),
	-- Engineering deck, in front of the coolant pump on the east wall
	table.freeze({ Id = "EngineeringCooling", Kind = "Water", Position = Vector3.new(105, -42, -15) }),
	-- Under leaking pipes (the map has a rusty clamp with LeakSpot = this id right above each spot;
	-- it drips while the puddle lies there, PuddleServer)
	table.freeze({ Id = "LifeSupportLeak", Kind = "Water", Position = Vector3.new(-51, 1, 24) }), -- life support
	table.freeze({ Id = "CorridorLeak", Kind = "Water", Position = Vector3.new(-96, 1, 0) }), -- the spine corridor by the crew quarters
	table.freeze({ Id = "RecyclingLeak", Kind = "Toxic", Position = Vector3.new(6, 1, 36) }), -- recycling
	table.freeze({ Id = "EngineWestLeak", Kind = "Toxic", Position = Vector3.new(75, -17, -18) }), -- engine pit, west of the core
})

-- The mop lying on the toilet room floor (between the sink and the stalls), every round.
PuddleSpots.MopStart = CFrame.new(-138, 1.4, 18)

return table.freeze(PuddleSpots)
