-- User, 2026-12-08: no instructions in the mini game windows (they took room and made the windows
-- shrink on a phone). Status lines (WRONG!, REPAIRED!, ...) stay.
return function(t)
	local Client = game:GetService("StarterPlayer").StarterPlayerScripts.Client
	local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
	local expect = t.expect

	-- words only an instruction uses
	local INSTRUCTION_WORDS = { "Drag ", "Click", "Tap ", "Hold ", "Mark every", "More power", "propeller", "Fill every", "same order" }

	local builds = {
		Wires = function()
			return require(Client.WiresController).makeGui(4)
		end,
		Breaker = function()
			return require(Client.BreakerController).makeGui(Config.Breaker)
		end,
		Coolant = function()
			return require(Client.CoolantController).makeGui(3, 5)
		end,
		Gauge = function()
			return require(Client.GaugeController).makeGui()
		end,
		PowerPanel = function()
			return require(Client.PowerPanelController).makeGui()
		end,
		ServerRepair = function()
			return require(Client.ServerRepairController).makeGui(4)
		end,
		Valve = function()
			return require(Client.ValveController).makeGui()
		end,
		Ventilation = function()
			return require(Client.VentilationController).makeGui(4)
		end,
		ReactorCheck = function()
			return require(Client.ReactorCheckController).makeGui()
		end,
	}

	t.test("no mini game window shows an instruction", function()
		for name, build in builds do
			local ui = build()
			for _, d in ui.Gui:GetDescendants() do
				if d:IsA("TextLabel") or d:IsA("TextButton") then
					for _, word in INSTRUCTION_WORDS do
						if string.find(d.Text, word, 1, true) then
							ui.Gui:Destroy()
							error(name .. " still says: " .. d.Text)
						end
					end
				end
			end
			expect.equal((ui :: any).Hint, nil)
			ui.Gui:Destroy()
		end
	end)

	t.test("the hint text helpers are gone", function()
		expect.equal((require(Client.GaugeController) :: any).hintText, nil)
		expect.equal((require(Client.ValveController) :: any).hintText, nil)
	end)

	t.test("the breaker and the server repair say nothing like an instruction when they open", function()
		expect.equal(require(Client.BreakerController).OPEN_STATUS, "")
		local yourTurn = require(Client.ServerRepairController).YOUR_TURN_STATUS
		expect.equal(yourTurn, "Your turn!")
	end)
end
