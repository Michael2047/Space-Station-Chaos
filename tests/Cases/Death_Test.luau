-- Tests for ReplicatedStorage.Shared.Death: who is dead, reviving, Robux receipts and the
-- defibrillator check. A dead player watches the team until revived (Robux or a defibrillator);
-- a new day does not revive. Everyone dead ends the round.
return function(t)
	local Death = require(game:GetService("ReplicatedStorage").Shared.Death)
	local expect = t.expect

	-- dead / revive

	t.test("a new state has nobody dead and no credits", function()
		local s = Death.newState()
		expect.falsy(Death.isDead(s, 1))
		expect.equal(Death.credits(s, 1), 0)
	end)

	t.test("markDead and revive", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.truthy(Death.isDead(s, 1))
		expect.truthy(Death.revive(s, 1))
		expect.falsy(Death.isDead(s, 1))
	end)

	t.test("revive of someone alive does nothing", function()
		local s = Death.newState()
		expect.falsy(Death.revive(s, 1))
	end)

	-- allDead: the round ends when every player in the server is dead

	t.test("allDead only when every player is dead", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.truthy(Death.allDead(s, { 1 }))
		expect.falsy(Death.allDead(s, { 1, 2 }))
		Death.markDead(s, 2)
		expect.truthy(Death.allDead(s, { 1, 2 }))
	end)

	t.test("allDead is false for an empty server", function()
		expect.falsy(Death.allDead(Death.newState(), {}))
	end)

	-- a player who left counts neither way; forget clears them
	t.test("forget removes a player who left", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		Death.forget(s, 1)
		expect.falsy(Death.isDead(s, 1))
	end)

	t.test("reset (new round) revives everyone and keeps nothing", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		Death.markDead(s, 2)
		Death.reset(s)
		expect.falsy(Death.isDead(s, 1))
		expect.falsy(Death.isDead(s, 2))
	end)

	-- receipt: a Robux revive purchase. Roblox never refunds an unprocessed purchase, so a paid
	-- revive is never lost: dead -> revive now; alive (revived meanwhile) -> saved as a credit.

	t.test("receipt of a dead player revives", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.equal(Death.receipt(s, 1, "p1", true), "Revive")
	end)

	t.test("receipt of a living player becomes a credit", function()
		local s = Death.newState()
		expect.equal(Death.receipt(s, 1, "p1", true), "Credit")
		expect.equal(Death.credits(s, 1), 1)
	end)

	t.test("the same purchase is granted only once", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.equal(Death.receipt(s, 1, "p1", true), "Revive")
		expect.equal(Death.receipt(s, 1, "p1", true), "Duplicate")
		expect.equal(Death.credits(s, 1), 0)
	end)

	t.test("receipt of a player not in the server waits", function()
		local s = Death.newState()
		expect.equal(Death.receipt(s, 1, "p1", false), "Offline")
		expect.equal(Death.credits(s, 1), 0)
		-- not marked as granted: it comes again when the player joins
		expect.equal(Death.receipt(s, 1, "p1", true), "Credit")
	end)

	t.test("receipt ignores a missing purchase id", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.equal(Death.receipt(s, 1, nil, true), "Invalid")
	end)

	-- useCredit: a saved revive brings a dead player back

	t.test("useCredit revives a dead player with a credit", function()
		local s = Death.newState()
		Death.receipt(s, 1, "p1", true) -- alive: credit
		Death.markDead(s, 1)
		expect.truthy(Death.useCredit(s, 1))
		expect.equal(Death.credits(s, 1), 0)
	end)

	t.test("useCredit does nothing without a credit or while alive", function()
		local s = Death.newState()
		Death.markDead(s, 1)
		expect.falsy(Death.useCredit(s, 1))
		local s2 = Death.newState()
		Death.receipt(s2, 1, "p1", true)
		expect.falsy(Death.useCredit(s2, 1)) -- alive
		expect.equal(Death.credits(s2, 1), 1)
	end)

	-- credits are paid Robux: a new round keeps them
	t.test("reset keeps the credits", function()
		local s = Death.newState()
		Death.receipt(s, 1, "p1", true)
		Death.reset(s)
		expect.equal(Death.credits(s, 1), 1)
	end)

	-- defibCheck: using a defibrillator on a body

	t.test("defibCheck", function()
		expect.equal(Death.defibCheck("Defibrillator", true, false), "Ok")
		expect.equal(Death.defibCheck(nil, true, false), "NoDefib")
		expect.equal(Death.defibCheck("Bandage", true, false), "NoDefib")
		expect.equal(Death.defibCheck("Defibrillator", false, false), "NotDead")
		expect.equal(Death.defibCheck("Defibrillator", true, true), "Self")
	end)

	-- saved revives come from the player's saved data (PlayerDataServer)

	t.test("setCredits sets the saved revives, whole and never below 0", function()
		local s = Death.newState()
		Death.setCredits(s, 1, 3)
		expect.equal(Death.credits(s, 1), 3)
		Death.setCredits(s, 1, -2)
		expect.equal(Death.credits(s, 1), 0)
		Death.setCredits(s, 1, 0 / 0)
		expect.equal(Death.credits(s, 1), 0)
		Death.setCredits(s, 1, 2.9)
		expect.equal(Death.credits(s, 1), 2)
	end)

	-- a credit that could not be saved: undone, so Roblox offers the purchase again later
	t.test("undoCredit takes back a credit receipt", function()
		local s = Death.newState()
		expect.equal(Death.receipt(s, 1, "p1", true), "Credit")
		Death.undoCredit(s, 1, "p1")
		expect.equal(Death.credits(s, 1), 0)
		expect.equal(Death.receipt(s, 1, "p1", true), "Credit") -- not a Duplicate any more
	end)

	t.test("undoCredit never goes below 0", function()
		local s = Death.newState()
		Death.undoCredit(s, 1, "p1")
		expect.equal(Death.credits(s, 1), 0)
	end)

	-- texts on the dead player's screen

	t.test("reviveButtonText", function()
		expect.equal(Death.reviveButtonText(0, 25), "REVIVE  R$ 25")
		expect.equal(Death.reviveButtonText(2, 25), "USE SAVED REVIVE (2)")
	end)

	t.test("countdownText for everyone dead", function()
		expect.equal(Death.countdownText(12.3), "Everyone is dead! Round ends in 13 s")
		expect.equal(Death.countdownText(0), "Everyone is dead! Round ends in 0 s")
		expect.equal(Death.countdownText(nil), "")
	end)
end
