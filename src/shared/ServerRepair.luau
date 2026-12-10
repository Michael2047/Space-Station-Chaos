--!strict
-- The server-room memory minigame. The left 3x3 screen lights buttons in a sequence (buttons
-- 1..9 in reading order); the player presses the same ones in the same order on the right screen.
-- A wrong press starts the same sequence over. The sequence gets one button longer every
-- DaysPerExtra days. Pure logic, no services; numbers: Config.ServerRepair (cfg).

local ServerRepair = {}

export type Session = { Sequence: { number }, Progress: number, Buttons: number }
export type PressResult = "Next" | "Done" | "Wrong" | "Ignored"

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- A roll is a Random or a function returning 0 <= n < 1 (tests pass their own numbers).
local function rollWith(roll: any): () -> number
	if typeof(roll) == "Random" then
		return function(): number
			return roll:NextNumber()
		end
	end
	return roll
end

-- Buttons to remember on `day`: StartLength, one more every DaysPerExtra days.
function ServerRepair.sequenceLength(day: any, cfg: any): number
	local d = if isFinite(day) and day >= 1 then math.floor(day) else 1
	return cfg.StartLength + math.floor((d - 1) / cfg.DaysPerExtra)
end

-- A random sequence of buttons 1..buttons. A button may come back later, but never twice in a
-- row (two flashes in a row on one button are hard to see).
function ServerRepair.newSequence(length: number, buttons: number, roll: any): { number }
	local nextRoll = rollWith(roll)
	local sequence = {}
	for i = 1, length do
		local previous = sequence[i - 1]
		if previous == nil then
			sequence[i] = 1 + math.min(buttons - 1, math.floor(nextRoll() * buttons))
		else
			-- one of the other buttons: pick among buttons - 1, then skip over the previous one
			local pick = 1 + math.min(buttons - 2, math.floor(nextRoll() * (buttons - 1)))
			sequence[i] = if pick >= previous then pick + 1 else pick
		end
	end
	return sequence
end

function ServerRepair.newSession(sequence: { number }, buttons: number?): Session
	return { Sequence = sequence, Progress = 0, Buttons = buttons or 9 }
end

-- The server's judge of one press on the right screen. "Wrong" starts the same sequence over;
-- broken input or a press after the end is "Ignored" (not a mistake).
function ServerRepair.press(session: Session, button: any): PressResult
	local sequence = session.Sequence
	if session.Progress >= #sequence then
		return "Ignored"
	end
	if type(button) ~= "number" or button ~= math.floor(button) or button < 1 or button > session.Buttons then
		return "Ignored"
	end
	if button ~= sequence[session.Progress + 1] then
		session.Progress = 0
		return "Wrong"
	end
	session.Progress += 1
	return if session.Progress >= #sequence then "Done" else "Next"
end

-- Which button the left screen lights `t` seconds after the show starts (nil = none).
function ServerRepair.litAt(t: number, sequence: { number }, cfg: any): number?
	local since = t - cfg.StartDelay
	if since < 0 then
		return nil
	end
	local step = cfg.LitSeconds + cfg.GapSeconds
	local index = math.floor(since / step) + 1
	if index > #sequence or since - (index - 1) * step >= cfg.LitSeconds then
		return nil
	end
	return sequence[index]
end

-- Seconds from the start of the show until its last button goes dark.
function ServerRepair.showSeconds(length: number, cfg: any): number
	if length <= 0 then
		return cfg.StartDelay
	end
	return cfg.StartDelay + (length - 1) * (cfg.LitSeconds + cfg.GapSeconds) + cfg.LitSeconds
end

-- Which of `count` servers breaks.
function ServerRepair.pickServer(count: number, roll: any): number
	return 1 + math.min(count - 1, math.floor(rollWith(roll)() * count))
end

return ServerRepair
