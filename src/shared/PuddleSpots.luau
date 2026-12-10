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
	-- the ship (2026-12-10). Decks: main floor top y 1, the engine pit -11, the engineering deck -28.
	-- Engine room pit, south of the engine core (clear of the fuel panel and the ramp)
	table.freeze({ Id = "EngineCore", Kind = "Toxic", Position = Vector3.new(60, -11, 11) }),
	-- Engineering deck, in front of the coolant pump on the east wall
	table.freeze({ Id = "EngineeringCooling", Kind = "Water", Position = Vector3.new(70, -28, -10) }),
	-- Under leaking pipes (the map has a rusty clamp with LeakSpot = this id right above each spot;
	-- it drips while the puddle lies there, PuddleServer)
	table.freeze({ Id = "LifeSupportLeak", Kind = "Water", Position = Vector3.new(-34, 1, 16) }), -- life support
	table.freeze({ Id = "CorridorLeak", Kind = "Water", Position = Vector3.new(-64, 1, 0) }), -- the spine corridor by the crew quarters
	table.freeze({ Id = "RecyclingLeak", Kind = "Toxic", Position = Vector3.new(4, 1, 24) }), -- recycling
	table.freeze({ Id = "EngineWestLeak", Kind = "Toxic", Position = Vector3.new(50, -11, -12) }), -- engine pit, west of the core
})

-- The mop lying on the toilet room floor (between the sink and the stalls), every round.
PuddleSpots.MopStart = CFrame.new(-92, 1.4, 12)

return table.freeze(PuddleSpots)
