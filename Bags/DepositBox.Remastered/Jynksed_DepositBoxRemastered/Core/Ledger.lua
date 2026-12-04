--[[
	DepositBox Remastered - Core/Ledger.lua

	PURE LUA. This file must never call the WoW API, so game patches can't
	break it and it can be unit-tested outside the game (see tests/).

	All amounts are integer copper. 1g = 100s = 10000c.

	A ledger "state" is a plain table stored per character:
		state.deposit   - copper held in the Deposit Box (the main pot)
		state.boxes     - ordered list of named boxes:
		                  { id = n, name = "Mount", split = percent, balance = copper,
		                    goal = copper (0 = no goal), overflow = type }
		state.overflowEnd - "deposit" | "purse": where overflow goes when
		                  nothing else can take it
		state.nextBoxId - id counter
		state.lastSeen  - the last real gold total the addon saw (nil = no baseline yet)

	Words used in the UI:
		Purse         = what you can spend (real gold - Total Savings)
		Total Savings = Deposit Box + every box
		Total Gold    = real gold (Purse + Total Savings)

	Places gold can sit, as used by Transfer(): "purse", "deposit", or a box id.
]]

local ns = select(2, ...)
if type(ns) ~= "table" then ns = {} end

local floor = math.floor

local Ledger = {}

--[[
	Overflow types - what happens to a box's tax once it has reached its goal:
		keep    "Overflowing"       keeps filling; the goal is just a marker
		shared  "Overflow Shared"   extra shared by split % among boxes that
		                            aren't full (Deposit Box included)
		cascade "Overflow Cascade"  extra goes to the next box down the list
		                            that isn't full
		deposit "Overflow Deposit"  extra goes to the Deposit Box (default)
		purse   "Overflow Purse"    extra goes back to spendable gold
	A box without a goal never overflows. The Deposit Box never has a goal.
	Boxes that are full (or past their goal) never RECEIVE overflow from other
	boxes. A box filled by overflow handles its own excess by its own type.
]]
Ledger.OVERFLOW_TYPES = { keep = true, shared = true, cascade = true, deposit = true, purse = true }

-- Result kinds returned by ApplyMoneyChange
Ledger.KIND_BASELINE = "baseline"
Ledger.KIND_INCOME   = "income"
Ledger.KIND_SPEND    = "spend"
Ledger.KIND_NONE     = "none"

local function toCopper(n)
	n = tonumber(n) or 0
	if n < 0 then n = 0 end
	return floor(n)
end

function Ledger.NewState()
	return { deposit = 0, boxes = {}, nextBoxId = 1, lastSeen = nil }
end

-- Make sure a state table loaded from saved data has sane fields.
function Ledger.Sanitize(state)
	state.deposit = toCopper(state.deposit)
	if state.lastSeen ~= nil then
		state.lastSeen = toCopper(state.lastSeen)
	end
	if type(state.boxes) ~= "table" then state.boxes = {} end
	local maxId = 0
	local clean = {}
	for _, b in ipairs(state.boxes) do
		if type(b) == "table" then
			b.id = tonumber(b.id) or (maxId + 1)
			if b.id > maxId then maxId = b.id end
			b.name = tostring(b.name or ("Box " .. b.id))
			b.split = tonumber(b.split) or 0
			if b.split < 0 then b.split = 0 end
			if b.split > 100 then b.split = 100 end
			b.balance = toCopper(b.balance)
			b.goal = toCopper(b.goal)
			if not Ledger.OVERFLOW_TYPES[b.overflow or ""] then b.overflow = "deposit" end
			b.takeAll = b.takeAll and true or nil
			b.repayFirst = b.repayFirst and true or nil
			-- "Owed to <character>" boxes (0.9.14)
			if type(b.owedTo) ~= "string" or b.owedTo == "" then b.owedTo = nil; b.owedName = nil end
			if b.owedTo then b.overflow = "keep"; b.split = 0; b.takeAll = nil end
			table.insert(clean, b)
		end
	end
	state.boxes = clean
	state.nextBoxId = math.max(tonumber(state.nextBoxId) or 1, maxId + 1)
	if state.overflowEnd ~= "purse" then state.overflowEnd = "deposit" end
	-- Loans (0.9.3): { id, borrower, lender, amount, owed }; where = "purse",
	-- "deposit" (Savings) or a box id.
	if type(state.loans) ~= "table" then state.loans = {} end
	local loans, maxLoan = {}, 0
	for _, l in ipairs(state.loans) do
		if type(l) == "table" and toCopper(l.owed) > 0 then
			l.id = tonumber(l.id) or (maxLoan + 1)
			if l.id > maxLoan then maxLoan = l.id end
			l.owed = toCopper(l.owed)
			l.amount = math.max(toCopper(l.amount), l.owed)
			if type(l.lender) ~= "number" and l.lender ~= "purse" then l.lender = "deposit" end
			if type(l.borrower) ~= "number" and l.borrower ~= "purse" then l.borrower = "deposit" end
			table.insert(loans, l)
		end
	end
	state.loans = loans
	state.nextLoanId = math.max(tonumber(state.nextLoanId) or 1, maxLoan + 1)
	return state
end

-- ---------------------------------------------------------------------------
-- Boxes
-- ---------------------------------------------------------------------------
function Ledger.FindBox(state, id)
	for i, b in ipairs(state.boxes) do
		if b.id == id then return b, i end
	end
	return nil
end

function Ledger.SplitTotal(state)
	local t = 0
	for _, b in ipairs(state.boxes) do t = t + b.split end
	return t
end

-- Percent of the tax the Deposit Box keeps (whatever the boxes don't claim).
function Ledger.DepositSplit(state)
	local r = 100 - Ledger.SplitTotal(state)
	if r < 0 then r = 0 end
	return r
end

function Ledger.TotalSavings(state)
	local t = state.deposit
	for _, b in ipairs(state.boxes) do t = t + b.balance end
	return t
end

function Ledger.AddBox(state, name, split)
	split = tonumber(split) or 0
	if split < 0 then split = 0 end
	if Ledger.SplitTotal(state) + split > 100 then return nil, "split_over" end
	local box = { id = state.nextBoxId, name = tostring(name or "Box"), split = split, balance = 0, goal = 0, overflow = "deposit" }
	state.nextBoxId = state.nextBoxId + 1
	table.insert(state.boxes, box)
	return box
end

function Ledger.SetBoxSplit(state, id, split)
	local box = Ledger.FindBox(state, id)
	if not box then return false, "no_box" end
	split = tonumber(split)
	if not split or split < 0 then return false, "bad_split" end
	if box.owedTo and split ~= 0 then return false, "owed_box" end -- 0.9.14: always 0%
	if Ledger.SplitTotal(state) - box.split + split > 100 then return false, "split_over" end
	box.split = split
	return true
end

function Ledger.SetBoxGoal(state, id, goal)
	local box = Ledger.FindBox(state, id)
	if not box then return false, "no_box" end
	box.goal = toCopper(goal)
	return true
end

--[[
	Split `amount` copper by `weights` (out of `total`, or their sum),
	whole coppers only, nothing lost: round every share down, then give the
	spare coppers one each to the largest leftovers (ties: earlier first).
]]
function Ledger.FairSplit(amount, weights, total)
	amount = toCopper(amount)
	local out = {}
	if not total then
		total = 0
		for _, w in ipairs(weights) do total = total + (tonumber(w) or 0) end
	end
	if amount <= 0 or total <= 0 then
		for i = 1, #weights do out[i] = 0 end
		return out
	end
	local given, rest = 0, {}
	for i, w in ipairs(weights) do
		local exact = amount * (tonumber(w) or 0) / total
		local whole = floor(exact)
		out[i] = whole
		given = given + whole
		table.insert(rest, { i = i, frac = exact - whole })
	end
	table.sort(rest, function(a, b)
		if a.frac ~= b.frac then return a.frac > b.frac end
		return a.i < b.i
	end)
	local spare = amount - given
	local k = 1
	while spare > 0 and #rest > 0 do
		out[rest[k].i] = out[rest[k].i] + 1
		spare = spare - 1
		k = k + 1
		if k > #rest then k = 1 end
	end
	return out
end

--[[
	The brush (0.9.1) - share Savings (state.deposit) out. modes:
		"income"  like new income: (100 - tax)% to the purse, tax% split by %
		"tax"     all of it split by % like the taxed part of income
		"lowest"  all of it into the box with the smallest goal (not full)
		"highest" all of it into the box with the largest goal (not full)
	The % modes use the income rules (fair rounding, Savings keeps its own %,
	full boxes overflow by their setting). In the goal modes the chosen box's
	own overflow setting decides what happens past its goal.
	Returns { [box id] = gained, purse = to purse, savings = net change }.
]]
function Ledger.DistributeSavings(state, mode, taxPercent)
	local before = { deposit = state.deposit }
	for _, b in ipairs(state.boxes) do before[b.id] = b.balance end
	local amount = state.deposit
	local toPurse = 0
	if amount > 0 then
		if mode == "income" or mode == "tax" then
			local taxed = (mode == "income") and Ledger.CalcTax(amount, taxPercent) or amount
			state.deposit = 0
			toPurse = amount - taxed
			local _, over = Ledger.DistributeTax(state, taxed)
			toPurse = toPurse + (over or 0)
		else
			-- All of Savings into ONE box: the lowest (or highest) goal that
			-- isn't full; no-goal boxes never chosen; ties = higher in list.
			-- Past its goal, that box's overflow setting decides (0.9.1).
			local target
			for _, b in ipairs(state.boxes) do
				if b.goal > 0 and b.balance < b.goal and not b.owedTo then
					if not target
						or (mode == "highest" and b.goal > target.goal)
						or (mode ~= "highest" and b.goal < target.goal) then
						target = b
					end
				end
			end
			if target then
				state.deposit = 0
				local acc = { purse = 0 }
				Ledger._Receive(state, target.id, amount, acc, 0)
				toPurse = acc.purse
			end
		end
	end
	local moved = { purse = toPurse, savings = state.deposit - before.deposit }
	for _, b in ipairs(state.boxes) do
		local g = b.balance - (before[b.id] or 0)
		if g > 0 then moved[b.id] = g end
	end
	return moved
end

-- Record a loan (the gold itself is moved with Ledger.Transfer).
function Ledger.AddLoan(state, borrower, lender, amount)
	amount = toCopper(amount)
	if amount <= 0 or borrower == lender then return nil end
	state.loans = state.loans or {}
	-- Same borrower and lender again: add to that loan (0.9.4), so it still
	-- counts as ONE loan for the repayment split.
	for _, l in ipairs(state.loans) do
		if l.borrower == borrower and l.lender == lender then
			l.amount = l.amount + amount
			l.owed = l.owed + amount
			return l
		end
	end
	local l = { id = state.nextLoanId or 1, borrower = borrower, lender = lender, amount = amount, owed = amount }
	state.nextLoanId = l.id + 1
	table.insert(state.loans, l)
	return l
end

function Ledger.CancelLoan(state, id)
	for i, l in ipairs(state.loans or {}) do
		if l.id == id then
			table.remove(state.loans, i)
			local b = type(l.lender) == "number" and Ledger.FindBox(state, l.lender)
			if b and b.owedTo then
				b.goal = math.max(0, b.goal - l.owed)
				Ledger.TidyOwed(state, b.id)
			end
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Debts and "Owed to" boxes (0.9.14)
-- ---------------------------------------------------------------------------
--[[
	A debt is a loan the Purse owes a box with no gold moving: repaid from
	the tax like any loan.
	An "Owed to <character>" box holds what this character is saving to pay
	another of your characters back (gold or postage they sent). Its goal is
	what's still owed: goal = balance + the Purse's debt to it. 0% split, no
	overflow in or out; mailing the gold back lowers the goal, and once the
	goal is 0 and no debt is left the box is removed.
]]
local function purseLoanTo(state, boxId)
	for _, l in ipairs(state.loans or {}) do
		if l.borrower == "purse" and l.lender == boxId and l.owed > 0 then return l end
	end
	return nil
end
Ledger.PurseLoanTo = purseLoanTo

function Ledger.AddDebt(state, lender, amount)
	amount = toCopper(amount)
	if amount <= 0 then return nil, "no_amount" end
	if lender ~= "deposit" and not Ledger.FindBox(state, lender) then return nil, "no_box" end
	local b = type(lender) == "number" and Ledger.FindBox(state, lender)
	if b and b.owedTo then b.goal = b.goal + amount end
	return Ledger.AddLoan(state, "purse", lender, amount)
end

function Ledger.FindOwedBox(state, key)
	for _, b in ipairs(state.boxes) do
		if b.owedTo == key then return b end
	end
	return nil
end

-- Borrowed `amount` from character `key` (display `name`): box + debt.
function Ledger.AddOwed(state, key, name, amount)
	amount = toCopper(amount)
	if amount <= 0 or not key then return nil end
	local b = Ledger.FindOwedBox(state, key)
	if not b then
		b = { id = state.nextBoxId, name = "Owed to " .. tostring(name or key), split = 0,
			balance = 0, goal = 0, overflow = "keep", owedTo = key, owedName = name }
		state.nextBoxId = state.nextBoxId + 1
		table.insert(state.boxes, b)
	end
	Ledger.AddDebt(state, b.id, amount)
	return b
end

--[[ Mailed `sent` copper back to the box's character. `boxPaid` is what
     came out of the box (gold + any postage); the Purse covered the rest of
     the gold, which pays off debt directly. Returns true if the box was
     removed (all paid back). ]]
function Ledger.RepayOwed(state, boxId, sent, boxPaid)
	local b = Ledger.FindBox(state, boxId)
	if not (b and b.owedTo) then return false end
	sent, boxPaid = toCopper(sent), toCopper(boxPaid)
	local extra = math.max(0, sent - boxPaid)
	b.goal = math.max(0, b.goal - boxPaid - extra)
	local l = purseLoanTo(state, boxId)
	if l and extra > 0 then
		l.owed = math.max(0, l.owed - extra)
		if l.owed == 0 then Ledger.CancelLoanRaw(state, l.id) end
	end
	return Ledger.TidyOwed(state, boxId)
end

function Ledger.CancelLoanRaw(state, id)
	for i, l in ipairs(state.loans or {}) do
		if l.id == id then table.remove(state.loans, i); return true end
	end
	return false
end

-- Remove an "Owed to" box once nothing is owed (goal 0, no debt). Any gold
-- still in it goes to Savings, like deleting a box.
function Ledger.TidyOwed(state, boxId)
	local b = Ledger.FindBox(state, boxId)
	if not (b and b.owedTo) then return false end
	if b.goal > 0 or purseLoanTo(state, boxId) then return false end
	Ledger.RemoveBox(state, boxId)
	return true
end

--[[
	Purse shortfall (0.9.9): take `shortfall` from the lenders in order
	("deposit" = Savings, or box ids), each giving what it can, and record a
	loan (Purse borrowed from it) per lender. Returns the total taken and a
	list of { where, amount }. Takes nothing if they can't cover it all
	unless allowPartial.
]]
function Ledger.LenderCapacity(state, lenders)
	local total = 0
	for _, w in ipairs(lenders or {}) do total = total + (Ledger.BalanceOf(state, 0, w) or 0) end
	return total
end

function Ledger.BorrowShortfall(state, lenders, shortfall, allowPartial)
	shortfall = toCopper(shortfall)
	if shortfall <= 0 then return 0, {} end
	if not allowPartial and Ledger.LenderCapacity(state, lenders) < shortfall then return 0, {} end
	local taken, parts = 0, {}
	for _, w in ipairs(lenders or {}) do
		if taken >= shortfall then break end
		local have = Ledger.BalanceOf(state, 0, w) or 0
		local give = math.min(have, shortfall - taken)
		if give > 0 then
			if w == "deposit" then
				state.deposit = state.deposit - give
			else
				local b = Ledger.FindBox(state, w)
				if b then b.balance = b.balance - give end
			end
			Ledger.AddLoan(state, "purse", w, give)
			taken = taken + give
			table.insert(parts, { where = w, amount = give })
		end
	end
	return taken, parts
end

function Ledger.SetBoxRepayFirst(state, id, on)
	local b = Ledger.FindBox(state, id)
	if not b then return false end
	b.repayFirst = on and true or nil
	return true
end

function Ledger.SetBoxTakeAll(state, id, on)
	local b = Ledger.FindBox(state, id)
	if not b then return false end
	b.takeAll = on and true or nil
	return true
end

-- The ticked box currently taking all the tax (nil if none / all full).
function Ledger.ActiveTakeAll(state)
	for _, b in ipairs(state.boxes) do
		if b.takeAll and not Ledger.IsFull(b) then return b end
	end
	return nil
end

function Ledger.SetBoxOverflow(state, id, kind)
	local box = Ledger.FindBox(state, id)
	if not box then return false, "no_box" end
	if not Ledger.OVERFLOW_TYPES[kind] then return false, "bad_overflow" end
	box.overflow = kind
	return true
end

function Ledger.SetOverflowEnd(state, where)
	if where ~= "deposit" and where ~= "purse" then return false end
	state.overflowEnd = where
	return true
end

function Ledger.IsFull(box)
	return box.goal > 0 and box.balance >= box.goal
end

-- Deleting a box moves its balance into the Deposit Box (never the purse).
function Ledger.RemoveBox(state, id)
	local box, i = Ledger.FindBox(state, id)
	if not box then return false, "no_box" end
	state.deposit = state.deposit + box.balance
	table.remove(state.boxes, i)
	-- Its gold went to Savings: loans it gave are now owed to Savings,
	-- loans it took are owed by Savings.
	for _, l in ipairs(state.loans or {}) do
		if l.lender == id then l.lender = "deposit" end
		if l.borrower == id then l.borrower = "deposit" end
	end
	return true
end

function Ledger.MoveBox(state, id, delta)
	local _, i = Ledger.FindBox(state, id)
	if not i then return false end
	local j = i + delta
	if j < 1 or j > #state.boxes then return false end
	state.boxes[i], state.boxes[j] = state.boxes[j], state.boxes[i]
	return true
end

-- Tax on an income amount. percent may be fractional (e.g. 12.5).
-- Always rounds down, never exceeds the income, never negative.
function Ledger.CalcTax(income, percent)
	income = toCopper(income)
	percent = tonumber(percent) or 0
	if percent <= 0 or income <= 0 then return 0 end
	if percent >= 100 then return income end
	local tax = floor(income * percent / 100)
	if tax > income then tax = income end
	return tax
end

-- Gold the player may spend right now.
function Ledger.Spendable(state, money)
	local s = toCopper(money) - Ledger.TotalSavings(state)
	if s < 0 then s = 0 end
	return s
end

function Ledger.CanAfford(state, money, cost)
	return toCopper(cost) <= Ledger.Spendable(state, money)
end

-- Keep the Deposit Box from ever holding more than the real gold total.
-- Returns the amount removed (0 if nothing had to change).
-- Takes from the Deposit Box first, then boxes from the bottom of the list up.
function Ledger.Clamp(state, money)
	money = toCopper(money)
	local over = Ledger.TotalSavings(state) - money
	if over <= 0 then return 0 end
	local removed = over
	local take = math.min(over, state.deposit)
	state.deposit = state.deposit - take
	over = over - take
	for i = #state.boxes, 1, -1 do
		if over <= 0 then break end
		local b = state.boxes[i]
		take = math.min(over, b.balance)
		b.balance = b.balance - take
		over = over - take
	end
	return removed
end

-- ---------------------------------------------------------------------------
-- Tax distribution with goals and overflow
-- ---------------------------------------------------------------------------
local MAX_DEPTH = 64

local overflowFrom -- forward declaration

-- Add `amount` to a place; a box that passes its goal overflows.
-- `acc.purse` collects gold that goes back to the purse.
local function receive(state, where, amount, acc, depth)
	if amount <= 0 then return end
	if where == "purse" then
		acc.purse = acc.purse + amount
		return
	end
	if where == "deposit" then
		state.deposit = state.deposit + amount
		return
	end
	local box = Ledger.FindBox(state, where)
	if not box then
		state.deposit = state.deposit + amount
		return
	end
	box.balance = box.balance + amount
	if box.goal > 0 and box.overflow ~= "keep" and box.balance > box.goal then
		local excess = box.balance - box.goal
		box.balance = box.goal
		overflowFrom(state, box, excess, acc, depth + 1)
	end
end
Ledger._Receive = receive -- used by the brush above

local function toEnd(state, amount, acc, depth)
	receive(state, state.overflowEnd == "purse" and "purse" or "deposit", amount, acc, depth)
end

-- Can this box take OTHER boxes' overflow?
local function canTakeOverflow(b, from)
	if b.owedTo then return false end -- "Owed to" boxes only fill from repayments
	return b ~= from and not (b.goal > 0 and b.balance >= b.goal)
end

overflowFrom = function(state, box, excess, acc, depth)
	if excess <= 0 then return end
	if depth > MAX_DEPTH then
		toEnd(state, excess, acc, depth)
		return
	end
	local kind = box.overflow

	if kind == "purse" then
		receive(state, "purse", excess, acc, depth)

	elseif kind == "cascade" then
		local _, i = Ledger.FindBox(state, box.id)
		for j = (i or 0) + 1, #state.boxes do
			local nb = state.boxes[j]
			if canTakeOverflow(nb, box) then
				receive(state, nb.id, excess, acc, depth)
				return
			end
		end
		toEnd(state, excess, acc, depth)

	elseif kind == "shared" then
		-- Rescale the split % over everyone who can still take gold.
		local takers, W = {}, 0
		local dw = Ledger.DepositSplit(state)
		if dw > 0 then
			table.insert(takers, { where = "deposit", w = dw })
			W = W + dw
		end
		for _, b in ipairs(state.boxes) do
			if b.split > 0 and canTakeOverflow(b, box) then
				table.insert(takers, { where = b.id, w = b.split })
				W = W + b.split
			end
		end
		if W == 0 then
			toEnd(state, excess, acc, depth)
			return
		end
		local given = 0
		local shares = {}
		for k, t in ipairs(takers) do
			shares[k] = floor(excess * t.w / W)
			given = given + shares[k]
		end
		-- Rounding leftovers: the Deposit Box if it's taking part, else the first taker.
		shares[1] = shares[1] + (excess - given)
		for k, t in ipairs(takers) do
			receive(state, t.where, shares[k], acc, depth)
		end

	else -- "deposit" (and anything unknown)
		receive(state, "deposit", excess, acc, depth)
	end
end

--[[
	Share `tax` out: each box gets floor(tax * split / 100), the Deposit Box
	gets everything else (its own share plus rounding leftovers). Boxes past
	their goal overflow as set.
	Returns shares, toPurse:
		shares  - list { {id = boxId | "deposit", amount = net gain}, ... }
		toPurse - copper that overflowed back to the purse (not saved)
]]
function Ledger.DistributeTax(state, tax, repayPercent)
	tax = toCopper(tax)
	local shares = {}
	if tax <= 0 then return shares, 0 end

	local before = { deposit = state.deposit }
	for _, b in ipairs(state.boxes) do before[b.id] = b.balance end

	local acc = { purse = 0 }

	--[[ Loan repayments (0.9.10). repay = number (percent, evenly) or
	     { pct, mode = "split" | "order" | "even", tax = tax %, mail = % }.
	     0. Loans owed to "Owed to" boxes get `mail` % of the pot first.
	     1. Loans owed to "Repay first" boxes, in box-list order, paid in full.
	     2. The rest of the pot by mode:
	        split - weighted by the lender's % (box split, Savings' %, the
	                purse's keep %); all zero -> evenly
	        order - one at a time, lenders in list order (Purse, boxes, Savings)
	        even  - equal shares
	     Spare passes on; once every loan is paid the rest goes to the boxes. ]]
	local rp = type(repayPercent) == "table" and repayPercent or { pct = repayPercent, mode = "even" }
	local pct = tonumber(rp.pct) or 0
	if pct > 0 and #(state.loans or {}) > 0 then
		local pot = math.min(tax, floor(tax * math.min(pct, 100) / 100))
		local paidTotal = 0
		local function pay(l, amt)
			amt = math.min(amt, l.owed, pot)
			if amt <= 0 then return 0 end
			l.owed = l.owed - amt
			pot = pot - amt
			paidTotal = paidTotal + amt
			receive(state, l.lender, amt, acc, 0)
			return amt
		end
		local function rank(where)
			if where == "purse" then return 0 end
			if where == "deposit" then return 100000 end
			local _, i = Ledger.FindBox(state, where)
			return i or 99999
		end
		local function byLender(list)
			table.sort(list, function(a, b)
				local ra, rb = rank(a.lender), rank(b.lender)
				if ra ~= rb then return ra < rb end
				return a.id < b.id
			end)
			return list
		end
		-- 0. Mail loans (0.9.14): this % of the pot goes first to loans owed
		--    to "Owed to" boxes, evenly; anything they don't need passes on.
		local mailPct = tonumber(rp.mail) or 0
		if mailPct > 0 then
			local slice = math.min(pot, floor(pot * math.min(mailPct, 100) / 100))
			for _ = 1, 20 do
				if slice <= 0 then break end
				local owedLoans, ws = {}, {}
				for _, l in ipairs(state.loans) do
					local b = l.owed > 0 and type(l.lender) == "number" and Ledger.FindBox(state, l.lender)
					if b and b.owedTo then table.insert(owedLoans, l); table.insert(ws, 1) end
				end
				if #owedLoans == 0 then break end
				local parts = Ledger.FairSplit(slice, ws)
				local paidRound = 0
				for k, l in ipairs(owedLoans) do paidRound = paidRound + pay(l, parts[k]) end
				slice = slice - paidRound
				if paidRound == 0 then break end
			end
		end
		-- 1. "Repay first" boxes
		local first = {}
		for _, l in ipairs(state.loans) do
			if l.owed > 0 and type(l.lender) == "number" then
				local b = Ledger.FindBox(state, l.lender)
				if b and b.repayFirst then table.insert(first, l) end
			end
		end
		for _, l in ipairs(byLender(first)) do
			if pot <= 0 then break end
			pay(l, l.owed)
		end
		-- 2. the rest by mode
		local mode = rp.mode or "split"
		if mode == "order" then
			local rest = {}
			for _, l in ipairs(state.loans) do if l.owed > 0 then table.insert(rest, l) end end
			for _, l in ipairs(byLender(rest)) do
				if pot <= 0 then break end
				pay(l, l.owed)
			end
		else
			local taxPct = tonumber(rp.tax) or 0
			local function weight(l)
				if mode ~= "split" then return 1 end
				if l.lender == "purse" then return math.max(0, 100 - taxPct) end
				if l.lender == "deposit" then return Ledger.DepositSplit(state) end
				local b = Ledger.FindBox(state, l.lender)
				return b and b.split or 0
			end
			for _ = 1, 20 do
				if pot <= 0 then break end
				local active, ws, sum = {}, {}, 0
				for _, l in ipairs(state.loans) do
					if l.owed > 0 then
						table.insert(active, l)
						local w = weight(l)
						table.insert(ws, w)
						sum = sum + w
					end
				end
				if #active == 0 then break end
				if sum <= 0 then for k = 1, #ws do ws[k] = 1 end end
				local parts = Ledger.FairSplit(pot, ws)
				local paidRound = 0
				for k, l in ipairs(active) do paidRound = paidRound + pay(l, parts[k]) end
				if paidRound == 0 then break end
			end
		end
		-- close paid-off loans
		local open = {}
		for _, l in ipairs(state.loans) do if l.owed > 0 then table.insert(open, l) end end
		state.loans = open
		tax = tax - paidTotal
		state.lastRepaid = paidTotal
	end
	if tax <= 0 then
		if state.deposit > before.deposit then
			table.insert(shares, { id = "deposit", amount = state.deposit - before.deposit })
		end
		for _, b in ipairs(state.boxes) do
			local gain = b.balance - (before[b.id] or 0)
			if gain > 0 then table.insert(shares, { id = b.id, amount = gain }) end
		end
		return shares, acc.purse
	end
	local given = 0
	local plan = {}

	--[[ "All" boxes (0.8.9): ticked boxes take ALL of the tax, in list
	     order. The first ticked box that isn't full takes it; if it fills
	     part-way, the rest goes to the next ticked box. Once every ticked
	     box is full, the normal % splits apply to what's left. ]]
	for _, b in ipairs(state.boxes) do
		if tax <= 0 then break end
		if b.takeAll and not Ledger.IsFull(b) then
			local room = (b.goal > 0) and (b.goal - b.balance) or tax
			local take = math.min(tax, room)
			if take > 0 then
				b.balance = b.balance + take
				tax = tax - take
			end
		end
	end
	if tax <= 0 then
		for _, b in ipairs(state.boxes) do
			local gain = b.balance - (before[b.id] or 0)
			if gain > 0 then table.insert(shares, { id = b.id, amount = gain }) end
		end
		return shares, acc.purse
	end

	-- Fair rounding (0.9.0): each box gets its % rounded down, then the
	-- spare coppers go to whoever lost the most to rounding (ties: higher in
	-- the list first, Savings last). Savings only gets its own share.
	local weights = {}
	for _, b in ipairs(state.boxes) do table.insert(weights, b.split) end
	table.insert(weights, Ledger.DepositSplit(state))
	local parts = Ledger.FairSplit(tax, weights, 100)
	for i, b in ipairs(state.boxes) do
		local share = parts[i] or 0
		if share > 0 then
			table.insert(plan, { id = b.id, amount = share })
			given = given + share
		end
	end
	for _, p in ipairs(plan) do
		receive(state, p.id, p.amount, acc, 0)
	end
	receive(state, "deposit", tax - given, acc, 0)

	if state.deposit > before.deposit then
		table.insert(shares, { id = "deposit", amount = state.deposit - before.deposit })
	end
	for _, b in ipairs(state.boxes) do
		local gain = b.balance - (before[b.id] or 0)
		if gain > 0 then table.insert(shares, { id = b.id, amount = gain }) end
	end
	return shares, acc.purse
end

--[[
	Feed a new real gold total into the ledger.

	Returns a result table:
		kind    - baseline | income | spend | none
		delta   - newMoney - lastSeen (0 for baseline)
		taxed   - copper moved into the Deposit Box from this income
		breach  - copper that left the Deposit Box because real gold fell
		          below the box balance (an unguarded spend)
]]
function Ledger.ApplyMoneyChange(state, newMoney, taxPercent, noTax, repayPercent)
	newMoney = toCopper(newMoney)
	local result = { kind = Ledger.KIND_NONE, delta = 0, taxed = 0, breach = 0 }

	if state.lastSeen == nil then
		state.lastSeen = newMoney
		result.kind = Ledger.KIND_BASELINE
		result.breach = Ledger.Clamp(state, newMoney)
		return result
	end

	local delta = newMoney - state.lastSeen
	result.delta = delta

	if delta > 0 then
		result.kind = Ledger.KIND_INCOME
		local tax = noTax and 0 or Ledger.CalcTax(delta, taxPercent)
		result.shares, result.toPurse = Ledger.DistributeTax(state, tax, repayPercent)
		result.taxed = tax - (result.toPurse or 0)
	elseif delta < 0 then
		result.kind = Ledger.KIND_SPEND
	end

	result.breach = Ledger.Clamp(state, newMoney)
	state.lastSeen = newMoney
	return result
end

--[[
	Re-sync to a real gold total WITHOUT taxing the difference.
	Used on login when gold changed while the addon wasn't watching
	(another PC, addon disabled, etc.).
	Returns: difference (newMoney - old lastSeen, or 0), breach
]]
function Ledger.Rebaseline(state, newMoney)
	newMoney = toCopper(newMoney)
	local diff = 0
	if state.lastSeen ~= nil then
		diff = newMoney - state.lastSeen
	end
	state.lastSeen = newMoney
	local breach = Ledger.Clamp(state, newMoney)
	return diff, breach
end

-- ---------------------------------------------------------------------------
-- Transfers. Gold never really moves; only the ledger changes.
-- ---------------------------------------------------------------------------
function Ledger.BalanceOf(state, money, where)
	if where == "purse" then return Ledger.Spendable(state, money) end
	if where == "deposit" then return state.deposit end
	local b = Ledger.FindBox(state, where)
	return b and b.balance or nil
end

local function adjust(state, where, delta)
	if where == "purse" then return end -- the purse is whatever savings don't hold
	if where == "deposit" then
		state.deposit = state.deposit + delta
		return
	end
	local b = Ledger.FindBox(state, where)
	b.balance = b.balance + delta
end

-- Returns ok, errorKey   (errors: zero, same, no_box, short)
function Ledger.Transfer(state, money, from, to, amount)
	amount = toCopper(amount)
	if amount <= 0 then return false, "zero" end
	if from == to then return false, "same" end
	local have = Ledger.BalanceOf(state, money, from)
	if have == nil or Ledger.BalanceOf(state, money, to) == nil then return false, "no_box" end
	if amount > have then return false, "short" end
	adjust(state, from, -amount)
	adjust(state, to, amount)
	return true
end

-- Old names kept for callers/tests.
function Ledger.DepositToBox(state, money, amount)
	local ok, err = Ledger.Transfer(state, money, "purse", "deposit", amount)
	if not ok and err == "short" then err = "bag_short" end
	return ok, err
end

function Ledger.WithdrawToBag(state, amount)
	local ok, err = Ledger.Transfer(state, 0, "deposit", "purse", amount)
	if not ok and err == "short" then err = "box_short" end
	return ok, err
end

--[[
	Withdraw `amount` from ALL savings to the purse, shared by the tax split
	(Deposit Box weight = its remainder %). If a source can't cover its share,
	the shortfall is spread over the others the same way. Fails only if Total
	Savings is short. Returns ok, errorKey, takes { [where] = amount }.
]]
function Ledger.WithdrawBySplit(state, amount)
	amount = toCopper(amount)
	if amount <= 0 then return false, "zero" end
	if amount > Ledger.TotalSavings(state) then return false, "short" end

	local sources = { { where = "deposit", weight = Ledger.DepositSplit(state), get = function() return state.deposit end } }
	for _, b in ipairs(state.boxes) do
		local box = b
		table.insert(sources, { where = box.id, weight = box.split, get = function() return box.balance end })
	end

	local takes = {}
	local remaining = amount
	for _ = 1, 50 do
		if remaining <= 0 then break end
		local active, W = {}, 0
		for _, src in ipairs(sources) do
			if src.get() > 0 and src.weight > 0 then
				table.insert(active, src)
				W = W + src.weight
			end
		end
		if W == 0 then
			-- Only zero-weight sources still hold gold: share evenly.
			for _, src in ipairs(sources) do
				if src.get() > 0 then src.weight = 1; table.insert(active, src); W = W + 1 end
			end
		end
		if W == 0 then break end
		local progressed = 0
		for _, src in ipairs(active) do
			local want = floor(remaining * src.weight / W)
			local take = math.min(want, src.get())
			if take > 0 then
				adjust(state, src.where, -take)
				takes[src.where] = (takes[src.where] or 0) + take
				progressed = progressed + take
			end
		end
		remaining = remaining - progressed
		if progressed == 0 then
			-- Rounding crumbs: take copper by copper from whoever has some.
			for _, src in ipairs(sources) do
				if remaining <= 0 then break end
				local take = math.min(remaining, src.get())
				if take > 0 then
					adjust(state, src.where, -take)
					takes[src.where] = (takes[src.where] or 0) + take
					remaining = remaining - take
				end
			end
		end
	end
	return true, nil, takes
end

--[[
	Pay-from-box: a spend of `spent` copper just happened while `source`
	(deposit or box id) was selected. Take it from that source first so the
	purse is only used for whatever the source couldn't cover.
	Returns the amount taken from the source.
]]
function Ledger.ChargeSource(state, source, spent)
	spent = toCopper(spent)
	if spent <= 0 or not source or source == "purse" then return 0 end
	local have = Ledger.BalanceOf(state, 0, source)
	if not have then return 0 end
	local take = math.min(have, spent)
	if take > 0 then adjust(state, source, -take) end
	return take
end

--[[
	Share a fee between the purse and every pot (0.8.7), for Auction House
	posting fees. Weights:
		by %       purse = 100 - tax, Deposit Box = tax; inside it each box by
		           its split and Savings by the rest.
		reverse %  every percentage flipped (p -> 100 - p) and re-weighted.
	A pot that can't pay its share passes the rest to the others (by
	weight). Charges the savings pots; the purse part is just the gold that
	leaves. Returns the total taken from savings and { [where] = amount }.
	purseBalance = what the purse holds before the fee.
]]
function Ledger.ChargeFeeShares(state, purseBalance, taxPercent, amount, reverse)
	amount = toCopper(amount)
	if amount <= 0 then return 0, {} end
	local tax = tonumber(taxPercent) or 0
	local function flip(p) return reverse and (100 - p) or p end
	local pots = {}
	table.insert(pots, { where = "purse", w = flip(100 - tax), have = math.max(0, purseBalance or 0) })
	local depW = flip(tax)
	local inner = {}
	local innerTotal = 0
	for _, b in ipairs(state.boxes) do
		local w = flip(b.split)
		table.insert(inner, { where = b.id, w = w, have = b.balance })
		innerTotal = innerTotal + w
	end
	local sw = flip(Ledger.DepositSplit(state))
	table.insert(inner, { where = "deposit", w = sw, have = state.deposit })
	innerTotal = innerTotal + sw
	for _, p in ipairs(inner) do
		p.w = innerTotal > 0 and (depW * p.w / innerTotal) or 0
		table.insert(pots, p)
	end
	-- Hand out by weight; pots that run dry pass the rest on.
	local taken = {}
	local left = amount
	for _ = 1, 10 do
		if left <= 0 then break end
		local total = 0
		for _, p in ipairs(pots) do if p.have > 0 then total = total + p.w end end
		if total <= 0 then
			-- no weights left: take from anything that still has gold
			for _, p in ipairs(pots) do if p.have > 0 then total = total + 1; p.w = 1 end end
			if total <= 0 then break end
		end
		local round = left
		for i, p in ipairs(pots) do
			if p.have > 0 and left > 0 then
				local share = math.floor(round * p.w / total)
				if share < 1 and i == #pots then share = left end
				share = math.min(share, p.have, left)
				p.have = p.have - share
				left = left - share
				taken[p.where] = (taken[p.where] or 0) + share
			end
		end
		-- rounding remainder: first pot that can still pay
		if left > 0 and left < #pots then
			for _, p in ipairs(pots) do
				if p.have > 0 then
					local s = math.min(p.have, left)
					p.have = p.have - s; left = left - s
					taken[p.where] = (taken[p.where] or 0) + s
					if left <= 0 then break end
				end
			end
		end
	end
	-- Charge the savings pots (purse part needs no bookkeeping).
	local fromSavings = 0
	for where, amt in pairs(taken) do
		if where ~= "purse" and amt > 0 then
			adjust(state, where, -amt)
			fromSavings = fromSavings + amt
		end
	end
	return fromSavings, taken
end

ns.Ledger = Ledger
return Ledger
