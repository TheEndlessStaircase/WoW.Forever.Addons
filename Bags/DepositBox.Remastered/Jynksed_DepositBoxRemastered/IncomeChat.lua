--[[
	DepositBox Remastered - IncomeChat.lua

	Chat messages for incoming gold, showing where it went.
	Styles (setting incomeStyle): off | compact | normal (default) | verbose

	compact:
		(coin) +2g 40s  loot
		   Purse 1g 20s  |  Saved 1g 20s
	normal:
		(coin) +2g 40s  loot
		Purse : 1g 20s
		   Deposit Box : 1g 20s
		      Mount : 36s
		      Dual Spec : 24s
		      Savings : 60s
	verbose: normal + tax rate, each box's share %, and goal bars.

	Income arriving within a few seconds is grouped into one message
	(incomeGroup). While a vendor, mailbox or Auction House window is open,
	income is collected silently and shown as ONE message when the window
	closes (0.6.2). Messages below incomeMin are skipped. Optionally hides the
	game's own "You loot ..." money line (hideLootLine) via the standard chat
	message filter - only that one message type, and only while income
	messages are on.
]]

local addonName, ns = ...

local IncomeChat = {}
ns.IncomeChat = IncomeChat

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local GROUP_SECONDS = 3
local COIN = "|TInterface\\Icons\\INV_Misc_Coin_01:14:14:0:0|t"

local C_GREEN = "|cff40ff40"
local C_GREY = "|cff9d9d9d"
local C_GOLD = "|cffffd100"
local C_SOFTGOLD = "|cffe6c56b"
local C_WHITE = "|cffffffff"

IncomeChat.STYLES = { "off", "compact", "normal", "verbose" }
IncomeChat.STYLE_NAMES = { off = "Blizzard default", compact = "Compact", normal = "Normal", verbose = "Verbose" }

local SOURCE_NAMES = {
	loot = "loot", quest = "quest", vendor = "vendor", mail = "mail",
	mail_own = "mail (your character)", ah_sale = "auction sale", ah_refund = "auction refund",
	trade = "trade", guildbank = "guild bank", bank = "bank", other = "income",
}

-- Short money text: only the parts that aren't zero ("1g 20s", "36s", "42c").
local function m(c)
	c = math.floor(tonumber(c) or 0)
	local g = math.floor(c / 10000)
	local s = math.floor((c % 10000) / 100)
	local k = c % 100
	local parts = {}
	if g > 0 then table.insert(parts, g .. "g") end
	if s > 0 then table.insert(parts, s .. "s") end
	if k > 0 or #parts == 0 then table.insert(parts, k .. "c") end
	return table.concat(parts, " ")
end

-- ---------------------------------------------------------------------------
-- Grouping buffer
-- ---------------------------------------------------------------------------
local group      -- current group or nil
local generation = 0

-- Windows that hold income messages until they close.
local held = { merchant = false, mail = false, auction = false }
local heldSince = {}
-- Safety (0.8.4): a window that seems "open" for over 2 minutes is treated
-- as closed (its close event may have been missed), so messages never get
-- stuck. Zoning / reloading also clears it.
local HOLD_LIMIT = 120
local function isHeld()
	local now = GetTime()
	for w, on in pairs(held) do
		if on and heldSince[w] and now - heldSince[w] > HOLD_LIMIT then held[w] = false end
	end
	return held.merchant or held.mail or held.auction
end

function IncomeChat.HoldState()
	local parts = {}
	for w, on in pairs(held) do
		if on then table.insert(parts, w .. " (" .. math.floor(GetTime() - (heldSince[w] or GetTime())) .. "s)") end
	end
	return #parts > 0 and ("holding for " .. table.concat(parts, ", ")) or "not holding"
end
IncomeChat.IsHeld = isHeld

local function newGroup()
	return { delta = 0, purse = 0, taxed = 0, toPurse = 0, gains = {}, full = {},
		sources = {}, n = 0, taxedAny = false, taxPct = nil }
end

local function bar(frac)
	local k = math.floor(math.min(1, frac) * 8 + 0.0001)
	local col = frac >= 1 and C_GREEN or C_GOLD
	return col .. "[" .. string.rep("#", k) .. "|r" .. C_GREY .. string.rep("-", 8 - k) .. "]|r"
end

local function sourceText(g)
	local only, count = nil, 0
	for s in pairs(g.sources) do only = s; count = count + 1 end
	local name = (count == 1) and (SOURCE_NAMES[only] or only) or "income"
	if g.n > 1 then name = name .. " x" .. g.n end
	return name
end

local function emit(lines)
	for _, l in ipairs(lines) do DEFAULT_CHAT_FRAME:AddMessage(l) end
end

local function flush()
	local g = group
	group = nil
	if not g or g.n == 0 then return end
	local style = Data.GetSetting("incomeStyle") or "normal"
	if style == "off" then return end
	if g.delta < (Data.GetSetting("incomeMin") or 0) then return end

	local state = Data.Ready() and Data.char.ledger
	local header = COIN .. " " .. C_GREEN .. "+" .. m(g.delta) .. "|r  " .. C_GREY .. sourceText(g) .. "|r"
	local lines = {}

	if not g.taxedAny then
		if style == "verbose" then header = header .. C_GREY .. "  · untaxed|r" end
		table.insert(lines, header)
		if style == "compact" then
			table.insert(lines, "   " .. C_WHITE .. "Purse " .. m(g.purse) .. "|r " .. C_GREY .. "(untaxed)|r")
		else
			table.insert(lines, C_WHITE .. "Purse : " .. m(g.purse) .. "|r " .. C_GREY .. "(untaxed)|r")
		end
		emit(lines)
		return
	end

	if style == "verbose" and g.taxPct then
		header = header .. C_GREY .. "  · " .. tostring(g.taxPct) .. "% tax|r"
	end
	table.insert(lines, header)

	if style == "compact" then
		table.insert(lines, "   " .. C_WHITE .. "Purse " .. m(g.purse) .. "|r  " .. C_GREY .. "|||r  "
			.. C_SOFTGOLD .. "Saved|r " .. C_WHITE .. m(g.taxed) .. "|r")
		emit(lines)
		return
	end

	local purseLine = C_WHITE .. "Purse : " .. m(g.purse) .. "|r"
	if style == "verbose" and g.toPurse > 0 then
		purseLine = purseLine .. C_GREY .. "  (+" .. m(g.toPurse) .. " overflow)|r"
	end
	table.insert(lines, purseLine)
	if g.taxed > 0 then
		table.insert(lines, "   " .. C_GOLD .. "Deposit Box|r : " .. C_WHITE .. m(g.taxed) .. "|r")
	end

	for _, b in ipairs(state and state.boxes or {}) do
		local gain = g.gains[b.id] or 0
		local isFull = g.full[b.id]
		if gain > 0 or isFull then
			local line = "      " .. C_SOFTGOLD .. b.name .. "|r : "
			if isFull and gain == 0 then
				line = line .. C_GREEN .. "full|r"
			else
				line = line .. C_WHITE .. m(gain) .. "|r"
				if isFull then line = line .. " " .. C_GREEN .. "full|r" end
			end
			if style == "verbose" then
				line = line .. "  " .. C_GREY .. tostring(b.split) .. "%|r"
				if b.goal and b.goal > 0 then
					local frac = b.balance / b.goal
					line = line .. "  " .. bar(frac) .. " " .. C_GREY .. math.floor(math.min(1, frac) * 100) .. "%|r"
				end
			end
			table.insert(lines, line)
		end
	end

	local dep = g.gains.deposit or 0
	if dep > 0 and state and #state.boxes > 0 then
		local line = "      " .. C_SOFTGOLD .. "Savings|r : " .. C_WHITE .. m(dep) .. "|r"
		if style == "verbose" and state then
			line = line .. "  " .. C_GREY .. tostring(Ledger.DepositSplit(state)) .. "%|r"
		end
		table.insert(lines, line)
	end
	emit(lines)
end

--[[
	Called by the tracker for every income.
		r        - result of Ledger.ApplyMoneyChange (delta, taxed, shares, toPurse)
		category - income source
		exclude  - true if this income was untaxed by an exclusion
]]
function IncomeChat.Record(r, category, exclude, taxPercent)
	if (Data.GetSetting("incomeStyle") or "normal") == "off" then return end
	local state = Data.char.ledger
	group = group or newGroup()
	local g = group
	g.n = g.n + 1
	g.delta = g.delta + r.delta
	g.taxed = g.taxed + (r.taxed or 0)
	g.toPurse = g.toPurse + (r.toPurse or 0)
	g.purse = g.purse + (r.delta - (r.taxed or 0))
	g.sources[category or "other"] = true
	if not exclude and ((r.taxed or 0) > 0 or (r.toPurse or 0) > 0) then
		g.taxedAny = true
		g.taxPct = taxPercent
	end
	for _, sh in ipairs(r.shares or {}) do
		g.gains[sh.id] = (g.gains[sh.id] or 0) + sh.amount
	end
	-- A box that was due a share but is at its goal counts as "full".
	local tax = (r.taxed or 0) + (r.toPurse or 0)
	for _, b in ipairs(state.boxes) do
		local planned = math.floor(tax * b.split / 100)
		if planned > 0 and Ledger.IsFull(b) and (g.gains[b.id] or 0) < planned then
			g.full[b.id] = true
		end
	end

	-- At a vendor / mailbox / Auction House: wait for the window to close.
	if isHeld() then
		generation = generation + 1 -- cancel any pending timer
		return
	end

	if Data.GetSetting("incomeGroup") == false then
		flush()
		return
	end
	generation = generation + 1
	local mine = generation
	C_Timer.After(GROUP_SECONDS, function()
		if mine == generation then Compat.Try("income chat", flush) end
	end)
end

IncomeChat.Flush = flush -- for tests

-- Window tracking. On close, wait a moment so gold from the last sale or
-- letter (which can arrive just after the window closes) joins the message.
local CLOSE_DELAY = 1.5

local function scheduleFlush(delay)
	generation = generation + 1
	local mine = generation
	C_Timer.After(delay, function()
		if mine == generation and not isHeld() then Compat.Try("income chat", flush) end
	end)
end

local holdFrame = CreateFrame("Frame")
local HOLD_EVENTS = {
	MERCHANT_SHOW = { "merchant", true },  MERCHANT_CLOSED = { "merchant", false },
	MAIL_SHOW = { "mail", true },          MAIL_CLOSED = { "mail", false },
	AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
}
for e in pairs(HOLD_EVENTS) do pcall(holdFrame.RegisterEvent, holdFrame, e) end
pcall(holdFrame.RegisterEvent, holdFrame, "PLAYER_ENTERING_WORLD")
holdFrame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_ENTERING_WORLD" then
		local any = isHeld()
		held.merchant, held.mail, held.auction = false, false, false
		if any and group then scheduleFlush(CLOSE_DELAY) end
		return
	end
	local h = HOLD_EVENTS[event]
	if not h then return end
	local wasHeld = held[h[1]]
	held[h[1]] = h[2]
	if h[2] then heldSince[h[1]] = GetTime() end
	-- Closing (it can fire twice; only act on the real change).
	if wasHeld and not h[2] and not isHeld() and group then
		scheduleFlush(CLOSE_DELAY)
	end
end)

-- ---------------------------------------------------------------------------
-- Optional: hide the game's own "You loot ..." money line
-- ---------------------------------------------------------------------------
local function lootFilter()
	if not Data.Ready() then return false end
	if not Data.GetSetting("hideLootLine") then return false end
	if (Data.GetSetting("incomeStyle") or "normal") == "off" then return false end
	return true
end

function IncomeChat.Install()
	local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
	if not add then
		IncomeChat.reason = "chat filter API not found (can't hide the game's loot line)"
		return false
	end
	add("CHAT_MSG_MONEY", lootFilter)
	IncomeChat.installed = true
	return true
end
