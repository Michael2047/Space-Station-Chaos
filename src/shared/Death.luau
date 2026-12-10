--!strict
-- Death and revive rules. Pure logic, no services; players are kept by UserId.
-- A dead player watches the team until revived: by a Robux purchase (themselves) or by a teammate
-- with a defibrillator. A new day does not revive. Everyone dead ends the round (DeathServer).
-- Roblox never refunds an unprocessed purchase, so a paid revive is never lost: a dead buyer is
-- revived at once, a living one (revived meanwhile) keeps it as a credit for the next death.
-- Numbers: Config.Death.

export type State = {
	Dead: { [number]: boolean },
	Credits: { [number]: number }, -- paid revives not used yet (saved by PlayerDataServer)
	Granted: { [string]: boolean }, -- purchase ids already granted on this server
}
export type ReceiptResult = "Revive" | "Credit" | "Duplicate" | "Offline" | "Invalid"
export type DefibResult = "Ok" | "NoDefib" | "NotDead" | "Self"

local Death = {}

function Death.newState(): State
	return { Dead = {}, Credits = {}, Granted = {} }
end

function Death.isDead(state: State, userId: number): boolean
	return state.Dead[userId] == true
end

function Death.markDead(state: State, userId: number)
	state.Dead[userId] = true
end

-- true when the player was dead (and now is not)
function Death.revive(state: State, userId: number): boolean
	if not state.Dead[userId] then
		return false
	end
	state.Dead[userId] = nil
	return true
end

-- A player left the server: no longer counted as dead (credits stay for a rejoin).
function Death.forget(state: State, userId: number)
	state.Dead[userId] = nil
end

-- New round: everyone is alive again. Credits are paid Robux and stay.
function Death.reset(state: State)
	table.clear(state.Dead)
end

-- Every player in the server (by UserId) is dead; false for an empty server.
function Death.allDead(state: State, userIds: { number }): boolean
	if #userIds == 0 then
		return false
	end
	for _, id in userIds do
		if not state.Dead[id] then
			return false
		end
	end
	return true
end

function Death.credits(state: State, userId: number): number
	return state.Credits[userId] or 0
end

-- Saved revives loaded from the player's saved data (PlayerDataServer).
function Death.setCredits(state: State, userId: number, credits: any)
	local n = if type(credits) == "number" and credits == credits and math.abs(credits) ~= math.huge
		then math.max(0, math.floor(credits))
		else 0
	state.Credits[userId] = n
end

-- A "Credit" receipt that could not be saved: take it back, so the purchase is not granted and
-- Roblox offers it again later (then it is not a Duplicate).
function Death.undoCredit(state: State, userId: number, purchaseId: string)
	state.Granted[purchaseId] = nil
	state.Credits[userId] = math.max(0, Death.credits(state, userId) - 1)
end

-- A Robux revive purchase. online: the buyer is in this server.
function Death.receipt(state: State, userId: number, purchaseId: any, online: boolean): ReceiptResult
	if type(purchaseId) ~= "string" or purchaseId == "" then
		return "Invalid"
	end
	if state.Granted[purchaseId] then
		return "Duplicate"
	end
	if not online then
		return "Offline" -- not granted: Roblox gives it to us again when the player joins
	end
	state.Granted[purchaseId] = true
	if state.Dead[userId] then
		return "Revive"
	end
	state.Credits[userId] = Death.credits(state, userId) + 1
	return "Credit"
end

-- A dead player spends a saved revive. true when it worked (the caller revives them).
function Death.useCredit(state: State, userId: number): boolean
	local credits = Death.credits(state, userId)
	if not state.Dead[userId] or credits <= 0 then
		return false
	end
	state.Credits[userId] = credits - 1
	return true
end

-- Using a defibrillator on a body. heldKind: ItemKind in the user's hands.
function Death.defibCheck(heldKind: string?, targetDead: boolean, isSelf: boolean): DefibResult
	if heldKind ~= "Defibrillator" then
		return "NoDefib"
	elseif isSelf then
		return "Self"
	elseif not targetDead then
		return "NotDead"
	end
	return "Ok"
end

function Death.reviveButtonText(credits: number, robux: number): string
	if credits > 0 then
		return string.format("USE SAVED REVIVE (%d)", credits)
	end
	return "REVIVE  R$ " .. robux
end

function Death.countdownText(secondsLeft: any): string
	if type(secondsLeft) ~= "number" or secondsLeft ~= secondsLeft then
		return ""
	end
	return string.format("Everyone is dead! Round ends in %d s", math.max(0, math.ceil(secondsLeft)))
end

return Death
