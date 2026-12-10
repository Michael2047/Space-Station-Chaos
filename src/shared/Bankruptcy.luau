--!strict
-- Bankruptcy (user, 2026-12-07). Pure logic, no services; the number: Config.Economy.BailoutSeconds.
-- In the evening the closed day's fines (missed quota, missed mandatory tasks) may be bigger than the
-- team's money plus the day's earnings (Economy.debt). Then, before the next morning, everyone sees
-- STATION BANKRUPT with the debt, a countdown and buttons to buy team money for Robux
-- (Config.RobuxShop, Kind "Money"). Debt paid off in time: the morning comes. Otherwise the shift is
-- lost (Shift reason "Bankrupt").
-- Server: EconomyServer.runBailout; client: BankruptController.

local Economy = require(script.Parent.Economy)
local RobuxShop = require(script.Parent.RobuxShop)

export type Status = "Paid" | "Waiting" | "Bankrupt"

local Bankruptcy = {}

local function isNumber(v: any): boolean
	return type(v) == "number" and v == v
end

-- debt: what is left to pay off; now / endsAt: server times. Broken debt counts as paid (never end a
-- shift by mistake), a broken end time as over (never wait forever).
function Bankruptcy.status(debt: any, now: number, endsAt: any): Status
	if not isNumber(debt) or debt <= 0 then
		return "Paid"
	end
	if not isNumber(endsAt) or now >= endsAt then
		return "Bankrupt"
	end
	return "Waiting"
end

function Bankruptcy.noticeText(debt: number, seconds: number): string
	return string.format(
		"The station is bankrupt! Pay off %s Power Money within %d s or the shift ends",
		Economy.formatMoney(debt),
		seconds
	)
end

function Bankruptcy.debtText(debt: any): string
	if not isNumber(debt) then
		return "DEBT: --"
	end
	return "DEBT: " .. Economy.formatMoney(debt) .. " Power Money"
end

-- Rounded up: 0 s only when the time is really over.
function Bankruptcy.countdownText(secondsLeft: any): string
	if not isNumber(secondsLeft) then
		return ""
	end
	return string.format("The station closes in %d s", math.max(0, math.ceil(secondsLeft - 1e-9)))
end

-- Where the debt comes from (in the window): "Balance 80 + earned 210 - fines 620 = -330".
function Bankruptcy.breakdownText(money: any, earned: any, fine: any): string
	if not isNumber(money) or not isNumber(earned) or not isNumber(fine) then
		return ""
	end
	return string.format(
		"Balance %s + earned %s - fines %s = %s",
		Economy.formatMoney(money),
		Economy.formatMoney(earned),
		Economy.formatMoney(fine),
		Economy.formatMoney(money + earned - fine)
	)
end

-- Buying more than once (user, 2026-12-07): a purchase that pays a part off (the debt went down but
-- is not gone) starts the bail-out time again from now; anything else keeps the old end.
function Bankruptcy.restartEndsAt(oldDebt: number, newDebt: number, now: number, endsAt: number, seconds: number): number
	if newDebt < oldDebt and newDebt > 0 then
		return now + seconds
	end
	return endsAt
end

-- After a part is paid: "Paid 500 · still needed 309" ("" before any payment or when all is paid).
function Bankruptcy.progressText(paid: any, debt: any): string
	if not isNumber(paid) or paid <= 0 or not isNumber(debt) or debt <= 0 then
		return ""
	end
	return string.format("Paid %s · still needed %s", Economy.formatMoney(paid), Economy.formatMoney(debt))
end

-- The cheapest offer (offers sorted by Amount, Bankruptcy.offers) that pays `debt` off: its index.
function Bankruptcy.coveringOffer(offers: { any }, debt: any): number?
	if not isNumber(debt) or debt <= 0 then
		return nil
	end
	for i, product in offers do
		if type(product.Amount) == "number" and product.Amount >= debt then
			return i
		end
	end
	return nil
end

function Bankruptcy.paidText(): string
	return "Debt paid off! The station keeps running"
end

-- The buttons: team money products that exist on Roblox (ProductId ~= 0), smallest amount first.
function Bankruptcy.offers(cfg: any): { RobuxShop.Product }
	local list = {}
	if type(cfg) ~= "table" or type(cfg.Products) ~= "table" then
		return list
	end
	for _, p in cfg.Products do
		if type(p) == "table" and p.Kind == "Money" and type(p.Amount) == "number" and p.Amount > 0
			and type(p.ProductId) == "number" and p.ProductId ~= 0 then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		return (a.Amount :: number) < (b.Amount :: number)
	end)
	return list
end

function Bankruptcy.offerText(product: any): string
	return string.format("+%s Power Money  ·  %s", Economy.formatMoney(product.Amount), RobuxShop.priceText(product.Robux))
end

-- The training's demo window (Config.Tutorial.BankruptDemo): made-up numbers, the whole bail-out time.
function Bankruptcy.demoView(demo: any, seconds: number): { [string]: number }
	local d = if type(demo) == "table" then demo else {}
	local money = if type(d.Money) == "number" then d.Money else 0
	local earned = if type(d.Earned) == "number" then d.Earned else 0
	local fine = if type(d.Fine) == "number" then d.Fine else 0
	return {
		Debt = math.max(0, math.ceil(fine - earned - money)),
		Money = money,
		Earned = earned,
		Fine = fine,
		SecondsLeft = seconds,
	}
end

function Bankruptcy.demoHint(seconds: number): string
	return string.format("Training demo: nothing is bought here. In a real shift the team has %d s to pay, or the station closes.", seconds)
end

return Bankruptcy
