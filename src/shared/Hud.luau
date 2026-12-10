--!strict
-- What the HUD shows: the rows of the task panel, the health / RAD / sleep bar texts and fills,
-- and how much the HUD shrinks on short screens. Pure logic, no services; numbers: Config.Hud.
-- The HUD itself is built by the client (HudKit).

local DayCycle = require(script.Parent.DayCycle)
local Palette = require(script.Parent.Palette)
local Radiation = require(script.Parent.Radiation)

export type Row = {
	Kind: "Day" | "Header" | "Task" | "None",
	Text: string, -- rich text for a Task row
	Key: string?, -- Task rows: the task's Id (or title), to find the row again
	Done: boolean?,
}

local PROGRESS_COLOR = "#" .. Palette.HazardYellow:ToHex()
local DONE_COLOR = "#" .. Palette.Muted:ToHex()

local Hud = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function escapeRich(text: string): string
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function keyOf(task: DayCycle.ShownTask): string
	return task.Id or task.Title
end

-- A task's text (rich text): the title, then its progress highlighted. No box in front: a done
-- task is struck through and greyed (the check mark right of it is drawn by HudKit).
function Hud.taskText(task: DayCycle.ShownTask): string
	if task.Done then
		local line = escapeRich(task.Title)
		if task.Progress then
			line ..= ": " .. escapeRich(task.Progress)
		end
		return '<font color="' .. DONE_COLOR .. '"><s>' .. line .. "</s></font>"
	end
	local line = escapeRich(task.Title)
	if task.Progress then
		line ..= ': <font color="' .. PROGRESS_COLOR .. '">' .. escapeRich(task.Progress) .. "</font>"
	end
	return line
end

-- The task panel top to bottom: the day, the mandatory tasks, the optional tasks.
function Hud.taskRows(day: any, tasks: { DayCycle.ShownTask }): { Row }
	local rows: { Row } = {
		{ Kind = "Day", Text = "Cycle " .. (if isFinite(day) then tostring(day) else "?") },
	}
	local function section(title: string, mandatory: boolean)
		table.insert(rows, { Kind = "Header", Text = title })
		local any = false
		for _, task in tasks do
			if task.Mandatory == mandatory then
				any = true
				table.insert(rows, { Kind = "Task", Text = Hud.taskText(task), Key = keyOf(task), Done = task.Done })
			end
		end
		if not any then
			table.insert(rows, { Kind = "None", Text = "(none)" })
		end
	end
	section("Mandatory Tasks:", true)
	section("Optional Tasks:", false)
	return rows
end

-- Tasks that were open in `before` and are done in `after` (by key): they flash. A first list
-- (before empty) or a task that was not there before does not flash.
function Hud.newlyDone(before: { DayCycle.ShownTask }, after: { DayCycle.ShownTask }): { [string]: true }
	local wasOpen: { [string]: boolean } = {}
	for _, task in before do
		wasOpen[keyOf(task)] = not task.Done
	end
	local done: { [string]: true } = {}
	for _, task in after do
		local key = keyOf(task)
		if task.Done and wasOpen[key] == true then
			done[key] = true
		end
	end
	return done
end

-- The folded task panel's one line: "Day 3   Tasks 2/5" (mandatory tasks done / all mandatory).
function Hud.taskSummary(day: any, tasks: { DayCycle.ShownTask }?): string
	local done, total = 0, 0
	for _, task in tasks or {} do
		if task.Mandatory then
			total += 1
			if task.Done then
				done += 1
			end
		end
	end
	return string.format("Cycle %s   Tasks %d/%d", if isFinite(day) then tostring(day) else "?", done, total)
end

-- The hint in the task panel's corner: "[T] Hide" while open, "[T] Show" while folded. On a phone
-- there is no key (a tap on the panel): just "Hide" / "Show".
function Hud.toggleHint(collapsed: boolean, key: Enum.KeyCode, phone: boolean?): string
	local word = if collapsed then "Show" else "Hide"
	if phone then
		return word
	end
	return "[" .. key.Name .. "] " .. word
end

-- Whether the task panel is folded after `event`: the key / a tap flips it, a new day opens it
-- (so the new list is seen). Join (the first day seen after joining) leaves it as it is: folded
-- on a phone (startsCollapsed), open on a computer.
function Hud.tasksCollapsed(collapsed: boolean, event: "Toggle" | "NewDay" | "Join"): boolean
	if event == "Toggle" then
		return not collapsed
	elseif event == "NewDay" then
		return false
	end
	return collapsed
end

-- A phone or tablet: a touch screen and no keyboard (a touch laptop is a computer).
function Hud.isPhone(touchEnabled: boolean, keyboardEnabled: boolean): boolean
	return touchEnabled == true and keyboardEnabled ~= true
end

-- Phones start with the task panel folded, so the minimap fits under it (user, 2026-12-08).
function Hud.startsCollapsed(phone: boolean): boolean
	return phone
end

-- How wide the folded task panel is: its one line (`textWidth` pixels), a `gap`, the hint
-- (`hintWidth`, none: no gap) and the `padding` round them, in whole pixels so no letter is cut;
-- never wider than the open panel (`maxWidth`, also for broken input).
function Hud.foldedWidth(textWidth: any, hintWidth: any, gap: number, padding: number, maxWidth: number): number
	if not isFinite(textWidth) or not isFinite(hintWidth) then
		return maxWidth
	end
	local width = textWidth + padding
	if hintWidth > 0 then
		width += gap + hintWidth
	end
	return math.min(math.ceil(width - 1e-9), maxWidth)
end

-- How full a bar is: value / max in 0..1 (broken input: 0).
function Hud.share(value: any, max: any): number
	if not isFinite(value) or not isFinite(max) or max <= 0 then
		return 0
	end
	return math.clamp(value / max, 0, 1)
end

-- "85 / 100": hit points rounded up, so a living player never reads 0.
function Hud.healthText(health: any, maxHealth: any): string
	if not isFinite(health) or not isFinite(maxHealth) then
		return "-- / --"
	end
	return string.format("%d / %d", math.max(0, math.ceil(health - 1e-9)), math.ceil(maxHealth - 1e-9))
end

function Hud.healthLevel(share: number, cfg: any): "Good" | "Low" | "Critical"
	if share < cfg.HealthCriticalBelow then
		return "Critical"
	elseif share < cfg.HealthLowBelow then
		return "Low"
	end
	return "Good"
end

local function percent(value: any): number
	return Radiation.barInfo(nil, value).Percent -- whole %, broken input 0
end

-- "RAD: 15%", and "RAD: 15% | SUIT: 60%" while wearing a suit. `compact` (the narrow phone bar,
-- user 2026-12-08): only "SUIT 60%" while wearing one (the icon is a helmet then).
function Hud.radiationText(suit: any, body: any, compact: boolean?): string
	if compact and isFinite(suit) then
		return "SUIT " .. percent(suit) .. "%"
	end
	local text = "RAD: " .. percent(body) .. "%"
	if isFinite(suit) then
		text ..= " | SUIT: " .. percent(suit) .. "%"
	end
	return text
end

-- What the RAD bar fills to: the worse of body and suit.
function Hud.radiationValue(suit: any, body: any): number
	return math.max(percent(body), if isFinite(suit) then percent(suit) else 0)
end

-- The player attribute RadiationSuit is a number (the suit's radiation) while a suit is worn.
function Hud.wearingSuit(suit: any): boolean
	return isFinite(suit)
end

-- The helmet visor shows while wearing a suit, alive, and seeing through your own eyes
-- (a Scriptable camera is the CCTV view or a cut scene).
function Hud.visorVisible(suit: any, alive: boolean, cameraType: Enum.CameraType): boolean
	return Hud.wearingSuit(suit) and alive and cameraType ~= Enum.CameraType.Scriptable
end

-- The message when a suit goes on.
function Hud.suitOnText(): string
	return "Hazmat suit on: press G to take it off"
end

-- The HUD's size on a screen `viewportHeight` pixels tall: 1 at DesignHeight and above.
function Hud.scale(viewportHeight: any, cfg: any): number
	if not isFinite(viewportHeight) or viewportHeight <= 0 then
		return 1
	end
	return math.clamp(viewportHeight / cfg.DesignHeight, cfg.MinScale, 1)
end

return Hud
