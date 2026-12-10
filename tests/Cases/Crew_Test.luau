-- Tests for ReplicatedStorage.Shared.Crew: the station side of the lobby.
-- A crew from the lobby arrives in a reserved server; the station waits for the whole crew
-- (at most Config.Lobby.CrewWaitSeconds) before the first day starts. After a meltdown each
-- player can play again or go back to the lobby.
return function(t)
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local Crew = require(game:GetService("ReplicatedStorage").Shared.Crew)
	local expect = t.expect

	-- what kind of server this is

	t.test("Studio playtest is Studio", function()
		expect.equal(Crew.serverKind("", 0, true), "Studio")
		expect.equal(Crew.serverKind("abc", 0, true), "Studio")
	end)

	t.test("a reserved server (from the lobby) is Reserved", function()
		expect.equal(Crew.serverKind("abc", 0, false), "Reserved")
	end)

	t.test("a normal server is Public", function()
		expect.equal(Crew.serverKind("", 0, false), "Public")
	end)

	t.test("a player's private (VIP) server is Vip", function()
		expect.equal(Crew.serverKind("abc", 12345, false), "Vip")
	end)

	-- the crew size sent by the lobby (comes through the client: never trust it)

	t.test("crew size is read from the teleport data", function()
		expect.equal(Crew.readSize({ CrewSize = 3 }), 3)
	end)

	t.test("missing or broken crew size gives nil", function()
		expect.equal(Crew.readSize(nil), nil)
		expect.equal(Crew.readSize("3"), nil)
		expect.equal(Crew.readSize({}), nil)
		expect.equal(Crew.readSize({ CrewSize = "3" }), nil)
		expect.equal(Crew.readSize({ CrewSize = 0 / 0 }), nil)
	end)

	t.test("crew size is clamped to the biggest room and rounded", function()
		expect.equal(Crew.readSize({ CrewSize = 999 }), 4)
		expect.equal(Crew.readSize({ CrewSize = -5 }), 1)
		expect.equal(Crew.readSize({ CrewSize = 2.6 }), 3)
	end)

	-- waiting for the crew

	t.test("the crew is ready when everyone arrived", function()
		expect.truthy(Crew.ready(3, 3, 100, 101, 30))
		expect.truthy(Crew.ready(4, 3, 100, 101, 30))
	end)

	t.test("the crew is not ready while someone is missing", function()
		expect.falsy(Crew.ready(2, 3, 100, 129, 30))
	end)

	t.test("the crew is ready when the wait runs out", function()
		expect.truthy(Crew.ready(2, 3, 100, 130, 30))
	end)

	t.test("unknown crew size does not wait", function()
		expect.truthy(Crew.ready(1, nil, 100, 100, 30))
	end)

	t.test("waiting text shows who arrived", function()
		expect.equal(Crew.waitText(2, 3), "WAITING FOR CREW 2/3")
	end)

	-- the lobby from the station

	local on = { LobbyPlaceId = 111, BounceToLobby = true }
	local off = { LobbyPlaceId = 111, BounceToLobby = false }
	local noLobby = { LobbyPlaceId = 0, BounceToLobby = true }

	t.test("public servers send players to the lobby", function()
		expect.truthy(Crew.shouldBounce("Public", on))
	end)

	t.test("no bounce when it is off, there is no lobby, or the server is not public", function()
		expect.falsy(Crew.shouldBounce("Public", off))
		expect.falsy(Crew.shouldBounce("Public", noLobby))
		expect.falsy(Crew.shouldBounce("Reserved", on))
		expect.falsy(Crew.shouldBounce("Studio", on))
		expect.falsy(Crew.shouldBounce("Vip", on))
	end)

	t.test("exit to lobby works in live servers when the lobby exists", function()
		expect.truthy(Crew.canExitToLobby("Reserved", on))
		expect.truthy(Crew.canExitToLobby("Public", off))
		expect.truthy(Crew.canExitToLobby("Vip", off))
	end)

	t.test("no exit to lobby in Studio or without a lobby", function()
		expect.falsy(Crew.canExitToLobby("Studio", on))
		expect.falsy(Crew.canExitToLobby("Reserved", noLobby))
	end)

	-- the training shift (2026-11-29): the lobby sends one player with TeleportData { Mode = "Tutorial" };
	-- in Studio the place's Workspace attribute StudioTutorial turns it on for testing
	t.test("readMode reads the tutorial mode from the teleport data", function()
		expect.equal(Crew.readMode({ Mode = "Tutorial", CrewSize = 1 }), "Tutorial")
		expect.equal(Crew.readMode({ CrewSize = 2 }), nil)
		expect.equal(Crew.readMode({ Mode = "Party" }), nil)
		expect.equal(Crew.readMode(nil), nil)
	end)

	t.test("isTutorial: a reserved tutorial server, or Studio with the test switch", function()
		expect.truthy(Crew.isTutorial("Reserved", { Mode = "Tutorial" }, false))
		expect.falsy(Crew.isTutorial("Reserved", { CrewSize = 1 }, false))
		expect.truthy(Crew.isTutorial("Studio", nil, true))
		expect.falsy(Crew.isTutorial("Studio", nil, false))
		expect.falsy(Crew.isTutorial("Public", { Mode = "Tutorial" }, true)) -- only a reserved server
	end)

	t.test("the real config is wired the same way", function()
		expect.equal(type(Config.Lobby.BounceToLobby), "boolean")
	end)
end
