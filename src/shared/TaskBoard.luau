--!strict
-- What the corkboard in the kitchenette shows: one paper note per task of the day, pinned on the
-- cork, mandatory tasks first. Pure logic, no services; TaskBoardServer draws it.

local TaskBoard = {}

TaskBoard.MAX_COLUMNS = 4 -- notes in one row
TaskBoard.MAX_TILT = 4 -- degrees a note hangs crooked at most

export type Task = { Id: string, Title: string, Mandatory: boolean, Done: boolean, DoneBy: string? }
export type Note = {
	Id: string,
	Title: string,
	Mandatory: boolean,
	Done: boolean,
	DoneBy: string?,
	Progress: string?, -- e.g. the cycle's distance "120,000 / 350,000 km"
}

-- The notes in board order: mandatory tasks first, each group in the list's order.
function TaskBoard.notes(tasks: { Task }?, progress: { [string]: string }?): { Note }
	local notes = {}
	for _, mandatory in { true, false } do
		for _, task in tasks or {} do
			if task.Mandatory == mandatory then
				table.insert(notes, {
					Id = task.Id,
					Title = task.Title,
					Mandatory = task.Mandatory,
					Done = task.Done,
					DoneBy = task.DoneBy,
					Progress = progress and progress[task.Id],
				})
			end
		end
	end
	return notes
end

-- Columns and rows for `count` notes: up to MAX_COLUMNS in a row, the rows as even as possible.
function TaskBoard.grid(count: number): (number, number)
	if count <= 0 then
		return 1, 1
	end
	local rows = math.ceil(count / TaskBoard.MAX_COLUMNS)
	return math.ceil(count / rows), rows
end

-- How crooked note `index` hangs (degrees): neighbours lean opposite ways, never quite straight.
local TILTS = { 1, 0.5, 0.75, 0.35, 0.9, 0.6 }
function TaskBoard.tilt(index: number): number
	local size = TILTS[(index - 1) % #TILTS + 1]
	local sign = if index % 2 == 1 then -1 else 1
	return sign * math.max(1, size * TaskBoard.MAX_TILT)
end

function TaskBoard.headerText(day: number?): string
	return string.format("CYCLE %s TASKS", if type(day) == "number" then tostring(day) else "?")
end

-- The name written under the DONE stamp ("" when no player did it, e.g. the energy quota).
function TaskBoard.doneByText(doneBy: string?): string
	return if type(doneBy) == "string" then doneBy else ""
end

return TaskBoard
