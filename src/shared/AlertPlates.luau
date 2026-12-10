--!strict
-- Where the alarm plates go under the day timer (Config.AlertPlates): the reactor's on top, a fire's
-- under it, each only while it shows; and how far the status lines under them move down. Pure logic.
-- Used by ReactorAlarmController, FireController and DayController, so they always agree.

export type Layout = {
	Reactor: number?, -- the reactor plate's top (pixels), nil while hidden
	Fire: number?, -- the fire plate's top
	Shift: number, -- pixels the status lines move down
}

local AlertPlates = {}

function AlertPlates.layout(reactor: boolean, fire: boolean, cfg: any): Layout
	local top = cfg.Top
	local step = cfg.Height + cfg.Gap
	local layout: Layout = { Shift = 0 }
	if reactor then
		layout.Reactor = top
		top += step
		layout.Shift += step
	end
	if fire then
		layout.Fire = top
		layout.Shift += step
	end
	return layout
end

return AlertPlates
