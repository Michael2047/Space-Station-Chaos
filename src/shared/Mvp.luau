--!strict
-- The best player of the day (MVP). Pure logic, no services; players are kept by UserId.
-- Points come from tasks and actions that save the station (Config.Mvp.Points). At the end of the
-- day the MVP is the player still here with the most points; a tie goes to whoever reached that
-- score first. Fewer than Config.Mvp.MinPlayers players (playing alone): no MVP.

export type Board = {
	Points: { [number]: number },
	ReachedAt: { [number]: number }, -- when the player's current score was reached (order)
	Seq: number,
}

local Mvp = {}

function Mvp.newBoard(): Board
	return { Points = {}, ReachedAt = {}, Seq = 0 }
end

function Mvp.reset(board: Board)
	table.clear(board.Points)
	table.clear(board.ReachedAt)
	board.Seq = 0
end

function Mvp.pointsOf(board: Board, userId: number): number
	return board.Points[userId] or 0
end

function Mvp.pointsFor(action: any, cfg: any): number
	local points = if type(action) == "string" then cfg.Points[action] else nil
	return if type(points) == "number" then points else 0
end

function Mvp.taskAction(mandatory: boolean): string
	return if mandatory then "MandatoryTask" else "OptionalTask"
end

-- true when the action gave points.
function Mvp.award(board: Board, userId: number, action: any, cfg: any): boolean
	local points = Mvp.pointsFor(action, cfg)
	if points <= 0 then
		return false
	end
	board.Seq += 1
	board.Points[userId] = Mvp.pointsOf(board, userId) + points
	board.ReachedAt[userId] = board.Seq
	return true
end

-- The MVP among `present` (UserIds still in the server): (userId, points), or nil.
function Mvp.pick(board: Board, present: { number }, cfg: any): (number?, number)
	if #present < cfg.MinPlayers then
		return nil, 0
	end
	local best: number? = nil
	local bestPoints = 0
	for _, id in present do
		local points = Mvp.pointsOf(board, id)
		if points > 0 then
			local better = best == nil
				or points > bestPoints
				or (points == bestPoints and board.ReachedAt[id] < board.ReachedAt[best :: number])
			if better then
				best, bestPoints = id, points
			end
		end
	end
	return best, bestPoints
end

return Mvp
