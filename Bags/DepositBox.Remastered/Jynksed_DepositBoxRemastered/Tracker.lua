--[[
	DepositBox Remastered - Tracker.lua

	Watches the real gold total, taxes income into your savings (split across
	boxes, the Deposit Box takes the rest), records stats, handles transfers
	and paying from a box, and keeps the savings honest.

	Words: Purse = spendable gold. Total Savings = Deposit Box + all boxes.
	Total Gold = Purse + Total Savings (your real gold).
]]

local addonName, ns = ...

local Tracker = {}
ns.Tracker = Tracker

local Ledger = ns.Ledger
local Compat = ns.Compat
local Data = ns.Data
local Gates = ns.Gates

Tracker.baselined = false
Tracker.merchantOpen = false

local function afterChange()
	if ns.Display and ns.Display.Refresh then ns.Display.Refresh() end
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
	if ns.Stats and ns.Stats.Refresh then ns.Stats.Refresh() end
	if ns.Broker and ns.Broker.Refresh then ns.Broker.Refresh() end
	if ns.PayBar and ns.PayBar.Refresh then ns.PayBar.Refresh() end
	Gates.OnMoneyChanged()
	if ns.API then ns.API.FireChanged() end
	Data.Touch()
end
Tracker.AfterChange = afterChange

local function recordBreach(amount, category)
	if amount <= 0 then return end
	Data.AddStat("breach", amount)
	Data.Log("breach", amount, category)
	Compat.Print(string.format(
		"%s left your Deposit Box through an unguarded spend (%s). It was reduced to match your gold.",
		Compat.FormatMoneyPlain(amount), category or "unknown"))
end

-- ---------------------------------------------------------------------------
-- The base pot (ledger.deposit) is called "Deposit Box" while you have no
-- boxes of your own, and "Savings" once you do (then "Deposit Box" means the
-- whole container: Savings + every box). 0.7.0
function Tracker.HasBoxes()
	return Data.Ready() and #Data.char.ledger.boxes > 0 or false
end

function Tracker.BaseName()
	return Tracker.HasBoxes() and "Savings" or "Deposit Box"
end

-- ---------------------------------------------------------------------------
-- Names for places gold can sit ("purse", "deposit", box id)
-- ---------------------------------------------------------------------------
function Tracker.SourceName(where)
	if where == "purse" then return "Purse" end
	if where == "deposit" then return Tracker.BaseName() end
	if where == "split" then return "Whole Deposit Box (by split)" end
	if Data.Ready() then
		local b = Ledger.FindBox(Data.char.ledger, where)
		if b then return b.name end
	end
	return "?"
end

-- ---------------------------------------------------------------------------
-- Pay from a box (session only, never saved)
-- ---------------------------------------------------------------------------
local payFrom -- nil = purse

-- An AH posting fee was allowed under "by %" / "reverse %": share it out
-- when the gold actually leaves.
function Tracker.ExpectFee(amount)
	Tracker.expectedFee = { amount = amount, time = GetTime() }
end

function Tracker.GetPayFrom()
	if payFrom == nil or not Data.Ready() then return nil end
	if payFrom ~= "deposit" and not Ledger.FindBox(Data.char.ledger, payFrom) then
		payFrom = nil -- box was deleted
	end
	return payFrom
end

function Tracker.SetPayFrom(where)
	if where == "purse" then where = nil end
	payFrom = where
	if where then
		Compat.Print(string.format("Paying from |cffffd000%s|r until you close the shop window.", Tracker.SourceName(where)))
	end
	afterChange()
end

-- A shop/service window closed: back to paying from the purse.
function Tracker.ClearPayFrom()
	if payFrom ~= nil then
		payFrom = nil
		Compat.Print("Paying from your purse again.")
		afterChange()
	end
end

-- ---------------------------------------------------------------------------
-- Login baseline
-- ---------------------------------------------------------------------------
function Tracker.Baseline()
	if not Data.Ready() then return end
	local state = Data.char.ledger
	local money = Compat.GetMoney()

	if state.lastSeen == nil then
		Ledger.Rebaseline(state, money)
	else
		local diff, breach = Ledger.Rebaseline(state, money)
		if diff ~= 0 then
			Data.Log("offline", diff, "login")
			Compat.Print(string.format(
				"Your gold changed by %s while DepositBox wasn't watching (another PC or addon disabled). That change was not taxed.",
				Compat.FormatMoneyPlain(diff)))
		end
		recordBreach(breach, "while offline")
	end

	Tracker.baselined = true
	afterChange()
end

local function spendCategory()
	local recent = Gates.RecentAllowedCategory()
	if recent then return recent end
	if Compat.InRepairMode() then return "repair" end
	local c = ns.Income and ns.Income.Context()
	if c == "trade" or c == "guildbank" or c == "mail" then return c end
	if Tracker.merchantOpen then return "merchant" end
	return "other"
end

-- ---------------------------------------------------------------------------
-- Money changes
-- ---------------------------------------------------------------------------
function Tracker.OnPlayerMoney()
	if not Data.Ready() then return end

	if not Tracker.baselined then
		Tracker.Baseline()
		return
	end

	local state = Data.char.ledger
	local money = Compat.GetMoney()
	local delta = money - (state.lastSeen or money)

	-- AH posting fee shared by % / reverse % (0.8.7)
	local fee = Tracker.expectedFee
	if delta < 0 and fee and (GetTime() - fee.time) < 10 then
		Tracker.expectedFee = nil
		local amount = math.min(-delta, fee.amount)
		local purseBefore = Ledger.Spendable(state, state.lastSeen or money)
		local reverse = Data.GetSetting("ahFeeFrom") == "reverse"
		local fromSavings = Ledger.ChargeFeeShares(state, purseBefore, Data.GetTaxPercent(), amount, reverse)
		if fromSavings > 0 then
			Data.AddStat("paidFromBox", fromSavings)
			Data.Log("payfrom", fromSavings, reverse and "AH fee (reverse %)" or "AH fee (by %)")
		end
	end

	-- Purse shortfall allowed by a gate (0.9.9): borrow the part the purse
	-- couldn't pay from the lender list, before the spend is booked.
	local sf = Tracker.expectedShortfall
	if delta < 0 and sf and (GetTime() - sf) < 10 then
		Tracker.expectedShortfall = nil
		local purseBefore = Ledger.Spendable(state, state.lastSeen or money)
		local short = -delta - purseBefore
		if short > 0 then
			local taken, parts = Ledger.BorrowShortfall(state, Tracker.GetLenders(), short, true)
			if taken > 0 then
				local bits = {}
				for _, p in ipairs(parts) do
					table.insert(bits, Compat.FormatMoneyPlain(p.amount) .. " from " .. Tracker.SourceName(p.where))
				end
				Compat.Print(string.format("Purse was %s short; borrowed %s.", Compat.FormatMoneyPlain(short), table.concat(bits, ", ")))
				Data.Log("loan", taken, "purse shortfall")
			end
		end
	end

	-- Paying from a box: the spend comes out of that box first.
	local src = Tracker.GetPayFrom()
	if delta < 0 and src then
		local taken = Ledger.ChargeSource(state, src, -delta)
		if taken > 0 then
			Data.AddStat("paidFromBox", taken)
			Data.Log("payfrom", taken, Tracker.SourceName(src))
			-- "as loan" (0.9.4): the Purse borrowed what the box paid.
			-- Never for an "Owed to" box: that's paying a character back (0.9.14).
			local ob = type(src) == "number" and Ledger.FindBox(state, src)
			if Data.GetSetting("asLoan") and not (ob and ob.owedTo) then Ledger.AddLoan(state, "purse", src, taken) end
		end
	end

	local category, exclude, mailEntry = nil, false, nil
	if delta > 0 then
		category, exclude, mailEntry = ns.Income.Classify(delta, Tracker.merchantOpen)
	end

	local r = Ledger.ApplyMoneyChange(state, money, Data.GetTaxPercent(), exclude,
		{ pct = Data.GetSetting("loanRepay") or 20, mode = Data.GetSetting("loanRepayMode") or "split",
			tax = Data.GetTaxPercent(), mail = Data.GetSetting("mailLoanPct") or 20 })

	-- Mail loans (0.9.14): gold taken in loan mode from another of your
	-- characters becomes a debt to that character's "Owed to" box.
	if r.kind == Ledger.KIND_INCOME and mailEntry and mailEntry.loanFrom and ns.MailLoans then
		ns.MailLoans.OnLoanMoney(mailEntry.loanFrom, mailEntry.loanName, r.delta)
	end

	if r.kind == Ledger.KIND_INCOME then
		Data.AddStat("income", r.delta)
		Data.AddStat("income_" .. category, r.delta)
		Data.Log("income", r.delta, category)
		if exclude then
			Data.AddStat("untaxed", r.delta)
		end
		if r.taxed > 0 then
			Data.AddStat("taxed", r.taxed)
			for _, share in ipairs(r.shares or {}) do
				Data.AddStat("taxto_" .. tostring(share.id), share.amount)
			end
			Data.Log("tax", r.taxed, "savings")
		end
		if (r.toPurse or 0) > 0 then
			Data.AddStat("overflowToPurse", r.toPurse)
			Data.Log("overflow", r.toPurse, "purse")
		end
		if ns.IncomeChat then
			Compat.Try("income chat record", ns.IncomeChat.Record, r, category, exclude, Data.GetTaxPercent())
		end
	elseif r.kind == Ledger.KIND_SPEND then
		local cat = spendCategory()
		local spent = -r.delta
		Data.AddStat("spent", spent)
		Data.AddStat("spent_" .. cat, spent)
		Data.Log("spend", spent, cat)
		recordBreach(r.breach, cat)
	end

	afterChange()
end

-- ---------------------------------------------------------------------------
-- Transfers (from/to: "purse", "deposit", box id; from may be "split")
-- ---------------------------------------------------------------------------
-- The brush: share Savings out (0.9.1). mode: income | tax | lowest | highest
function Tracker.DistributeSavings(mode)
	if not Data.Ready() then return {} end
	local state = Data.char.ledger
	local moved = Ledger.DistributeSavings(state, mode, Data.GetTaxPercent())
	local out = -(moved.savings or 0)
	if out > 0 then
		if (moved.purse or 0) > 0 then Data.AddStat("withdrawn", moved.purse) end
		if out - (moved.purse or 0) > 0 then Data.AddStat("moved", out - (moved.purse or 0)) end
		Data.Log("transfer", out, "Savings shared out (" .. tostring(mode) .. ")")
	end
	afterChange()
	return moved
end

function Tracker.Transfer(from, to, amount)
	if not Data.Ready() then return false, "not_ready" end
	local state = Data.char.ledger
	local ok, err
	if from == "split" then
		if to ~= "purse" then return false, "split_to_purse" end
		ok, err = Ledger.WithdrawBySplit(state, amount)
	else
		ok, err = Ledger.Transfer(state, Compat.GetMoney(), from, to, amount)
	end
	if ok then
		if to == "purse" then
			Data.AddStat("withdrawn", amount)
		elseif from == "purse" then
			Data.AddStat("deposited", amount)
		else
			Data.AddStat("moved", amount)
		end
		Data.Log("transfer", amount, Tracker.SourceName(from) .. " > " .. Tracker.SourceName(to))
		afterChange()
	end
	return ok, err
end

-- Transfer as a loan (0.9.4): "To" borrowed the amount from "From".
-- "All by %" records one loan per place it took from. Repaid from income.
function Tracker.TransferAsLoan(from, to, amount)
	if not Data.Ready() then return false, "not_ready" end
	if from == to then return false, "same" end
	local state = Data.char.ledger
	local before = { deposit = state.deposit }
	for _, b in ipairs(state.boxes) do before[b.id] = b.balance end
	local ok, err = Tracker.Transfer(from, to, amount)
	if not ok then return ok, err end
	if from == "split" then
		if before.deposit > state.deposit then Ledger.AddLoan(state, to, "deposit", before.deposit - state.deposit) end
		for _, b in ipairs(state.boxes) do
			local took = (before[b.id] or 0) - b.balance
			if took > 0 then Ledger.AddLoan(state, to, b.id, took) end
		end
	else
		Ledger.AddLoan(state, to, from, amount)
	end
	Data.Log("loan", amount, Tracker.SourceName(to) .. " borrowed from " .. (from == "split" and "All by %" or Tracker.SourceName(from)))
	afterChange()
	return true
end
Tracker.Borrow = function(borrower, lender, amount) return Tracker.TransferAsLoan(lender, borrower, amount) end

-- Purse-shortfall lenders, in priority order (0.9.9). Ids no longer valid
-- (deleted boxes) are dropped.
function Tracker.GetLenders()
	if not Data.Ready() then return {} end
	local list = Data.GetSetting("shortfallLenders")
	if type(list) ~= "table" then list = {}; Data.SetSetting("shortfallLenders", list) end
	local clean = {}
	for _, w in ipairs(list) do
		if w == "deposit" or Ledger.FindBox(Data.char.ledger, w) then table.insert(clean, w) end
	end
	if #clean ~= #list then Data.SetSetting("shortfallLenders", clean) end
	return clean
end

function Tracker.CanCoverShortfall(amount)
	if not Data.Ready() or Tracker.GetPayFrom() then return false end
	if Data.GetSetting("shortfallOn") == false then return false end
	local lenders = Tracker.GetLenders()
	return #lenders > 0 and Ledger.LenderCapacity(Data.char.ledger, lenders) >= amount
end

function Tracker.ExpectShortfall()
	Tracker.expectedShortfall = GetTime()
end

function Tracker.GetLoans()
	return Data.Ready() and Data.char.ledger.loans or {}
end

-- Debt (0.9.14): the Purse owes `lender` this much; no gold moves.
function Tracker.AddDebt(lender, amount)
	if not Data.Ready() then return false, "not_ready" end
	local l, err = Ledger.AddDebt(Data.char.ledger, lender, amount)
	if not l then return false, err end
	afterChange()
	return true
end

function Tracker.CancelLoan(id)
	if not Data.Ready() then return false end
	local ok = Ledger.CancelLoan(Data.char.ledger, id)
	if ok then afterChange() end
	return ok
end

-- Stage 1 names, still used by older code/tests.
function Tracker.Deposit(amount) return Tracker.Transfer("purse", "deposit", amount) end
function Tracker.Withdraw(amount) return Tracker.Transfer("deposit", "purse", amount) end

-- ---------------------------------------------------------------------------
-- Read-outs
-- ---------------------------------------------------------------------------
function Tracker.GetDeposit()
	return Data.Ready() and Data.char.ledger.deposit or 0
end

function Tracker.GetSpendable()
	if not Data.Ready() then return 0 end
	return Ledger.Spendable(Data.char.ledger, Compat.GetMoney())
end
Tracker.GetPurse = Tracker.GetSpendable

function Tracker.GetTotalSavings()
	if not Data.Ready() then return 0 end
	return Ledger.TotalSavings(Data.char.ledger)
end

function Tracker.GetBoxes()
	return Data.Ready() and Data.char.ledger.boxes or {}
end
