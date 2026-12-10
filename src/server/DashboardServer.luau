--!strict
-- Main Diagnostic Dashboard: the small screen of the Control Room reactor computer shows the worst
-- reactor level (screenText); the numbers themselves are in the computer's STATUS tab (E).
-- render / text draw the full stats as rich text.
-- While the server wiring is broken (FacilityState.ServerMalfunction) it shows NO SIGNAL instead.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Telemetry = require(ReplicatedStorage.Shared.Telemetry)

local DashboardServer = {}

DashboardServer.COLORS = table.freeze({
	Normal = "#5CFF8A",
	Warning = "#FFD447",
	Danger = "#FF4B4B",
	Unknown = "#9A9A9A",
})

function DashboardServer.render(rows: { Telemetry.Row }): string
	local worst = Telemetry.worstLevel(rows)
	local lines = {
		string.format('<b>REACTOR STATUS: <font color="%s">%s</font></b>', DashboardServer.COLORS[worst], string.upper(worst)),
	}
	for _, row in rows do
		table.insert(lines, string.format('%s: <font color="%s">%s</font>', row.Label, DashboardServer.COLORS[row.Level], row.Text))
	end
	return table.concat(lines, "\n")
end

function DashboardServer.renderNoSignal(): string
	return string.format(
		'<b><font color="%s">NO SIGNAL</font></b>\n\nServer wiring is broken.\nFix the wires in the server room.',
		DashboardServer.COLORS.Danger
	)
end

-- The reactor data comes through the servers: no check while their wiring is broken.
function DashboardServer.canCheck(state: { [string]: any }): boolean
	return state.ServerMalfunction ~= true
end

-- What the monitor shows for the current FacilityState attributes.
function DashboardServer.text(state: { [string]: any }): string
	if not DashboardServer.canCheck(state) then
		return DashboardServer.renderNoSignal()
	end
	return DashboardServer.render(Telemetry.buildDashboard(state, Config.Reactor))
end

-- The small screen on the reactor computer: only the worst level, big. The numbers are in the
-- computer's STATUS tab (E, ReactorCheckController).
function DashboardServer.screenText(state: { [string]: any }): string
	if not DashboardServer.canCheck(state) then
		return string.format('<font color="%s">NO SIGNAL</font>', DashboardServer.COLORS.Danger)
	end
	local worst = Telemetry.worstLevel(Telemetry.buildDashboard(state, Config.Reactor))
	return string.format('REACTOR\n<font color="%s">%s</font>', DashboardServer.COLORS[worst], string.upper(worst))
end

-- The computer's E window (STATUS / CHECK tabs) is ReactorCheckServer.
function DashboardServer.start(state: Instance, monitor: BasePart)
	local label = monitor:FindFirstChild("StatsText", true)
	if label == nil or not label:IsA("TextLabel") then
		warn("[Dashboard] no StatsText TextLabel in " .. monitor:GetFullName())
		return
	end
	label.RichText = true

	local function redraw()
		label.Text = DashboardServer.screenText(state:GetAttributes())
	end
	state.AttributeChanged:Connect(redraw)
	redraw()
end

return DashboardServer
