--[[
	DepositBox Remastered - UI/Stats.lua

	Stats window for the current character (Accountant-style):
		Source | Income | Spent   (empty rows hidden)   Net
		Savings: taxed (per box), overflow to purse, moves, paid from boxes,
		         gold saved from yourself, unguarded losses
		Tabs: Session | Today | Week | Month | Total
	Other characters / Combined / All Characters come later as an optional
	module. Built in Lua with Blizzard templates (no XML).
]]

local addonName, ns = ...

local Stats = {}
ns.Stats = Stats

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local FRAME_NAME = "DepositBoxRemasteredStatsFrame"
local WIDTH = 430
local ROW_H = 16

local PERIODS = { "session", "today", "week", "month", "total" }
local PERIOD_NAMES = { session = "Session", today = "Today", week = "Week", month = "Month", total = "Total" }

-- One row per source. income/spent list the stat categories feeding it.
local SOURCES = {
	{ label = "Loot",                     income = { "loot" } },
	{ label = "Quest rewards",            income = { "quest" } },
	{ label = "Merchants",                income = { "vendor" }, spent = { "merchant" } },
	{ label = "Repairs",                  spent = { "repair" } },
	{ label = "Trainers",                 spent = { "trainer" } },
	{ label = "Flights",                  spent = { "travel" } },
	{ label = "Auction House",            income = { "ah_sale" }, spent = { "auction" } },
	{ label = "AH refunds",               income = { "ah_refund" } },
	{ label = "Mail",                     income = { "mail" }, spent = { "mail" } },
	{ label = "Mail from your characters", income = { "mail_own" } },
	{ label = "Trade",                    income = { "trade" }, spent = { "trade" } },
	{ label = "Bank",                     income = { "bank" }, spent = { "bank" } },
	{ label = "Guild bank",               income = { "guildbank" }, spent = { "guildbank" } },
	{ label = "Services",                 spent = { "services" } },
	{ label = "Other",                    income = { "other" }, spent = { "other" } },
}

local frame
local period = "session"
local rows = {}
local savingsLines = {}

local function sum(s, prefix, list)
	local t = 0
	for _, k in ipairs(list or {}) do t = t + (s[prefix .. k] or 0) end
	return t
end

local function money(c)
	return (c and c > 0) and Compat.FormatMoney(c) or "|cff666666-|r"
end

local function makeRow(parent)
	local r = {}
	r.label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.income = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.spent = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.income:SetJustifyH("RIGHT")
	r.spent:SetJustifyH("RIGHT")
	function r:Place(y)
		self.label:ClearAllPoints(); self.label:SetPoint("TOPLEFT", parent, "TOPLEFT", 20, y)
		self.income:ClearAllPoints(); self.income:SetPoint("TOPRIGHT", parent, "TOPLEFT", 300, y)
		self.spent:ClearAllPoints(); self.spent:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -20, y)
		self.label:Show(); self.income:Show(); self.spent:Show()
	end
	function r:Hide() self.label:Hide(); self.income:Hide(); self.spent:Hide() end
	return r
end

local function makeLine(parent)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetColorTexture(1, 0.82, 0, 0.25)
	t:SetHeight(1)
	function t:Place(y)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, y)
		self:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -18, y)
		self:Show()
	end
	return t
end

local function getSavingsLine(i)
	local l = savingsLines[i]
	if not l then
		l = makeRow(frame)
		savingsLines[i] = l
	end
	return l
end

local function build()
	frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(WIDTH, 400)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetScript("OnShow", function() Stats.Refresh() end)
	frame:SetPoint("CENTER", UIParent, "CENTER", 220, 40)
	frame:Hide()
	tinsert(UISpecialFrames, FRAME_NAME)
	if frame.TitleText then frame.TitleText:SetText("DepositBox Stats") end

	frame.who = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.who:SetPoint("TOPLEFT", 20, -32)
	frame.since = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.since:SetPoint("TOPRIGHT", -20, -34)

	frame.head = makeRow(frame)
	for _, fs in ipairs({ frame.head.label, frame.head.income, frame.head.spent }) do
		fs:SetFontObject("GameFontNormal")
	end
	frame.head.label:SetText("Source")
	frame.head.income:SetText("Income")
	frame.head.spent:SetText("Spent")

	for i = 1, #SOURCES do rows[i] = makeRow(frame) end
	frame.line1 = makeLine(frame)
	frame.net = makeRow(frame)
	frame.net.label:SetFontObject("GameFontNormal")
	frame.line2 = makeLine(frame)
	frame.savingsHead = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.savingsHead:SetText("Deposit Box")
	frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	frame.empty:SetText("Nothing recorded for this period yet.")

	-- Period tabs (selected one is disabled = highlighted)
	frame.tabs = {}
	local tabW = math.floor((WIDTH - 40) / #PERIODS)
	for i, p in ipairs(PERIODS) do
		local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		b:SetSize(tabW - 4, 22)
		b:SetPoint("BOTTOMLEFT", 20 + (i - 1) * tabW, 12)
		b:SetText(PERIOD_NAMES[p])
		b:SetScript("OnClick", function() period = p; Stats.Refresh() end)
		frame.tabs[p] = b
	end
end

local function boxName(id)
	if id == "deposit" then return ns.Tracker.BaseName() end
	if Data.Ready() then
		local b = Ledger.FindBox(Data.char.ledger, tonumber(id))
		if b then return b.name end
	end
	return "Deleted box"
end

function Stats.Refresh()
	if not frame or not frame:IsShown() or not Data.Ready() then return end
	local s = Data.SumPeriod(period)

	frame.who:SetText(tostring(Data.identity and Data.identity.displayName or Data.charKey))
	if period == "session" and Data.char.stats.sessionStart then
		frame.since:SetText("since " .. date("%H:%M", Data.char.stats.sessionStart))
	elseif period ~= "total" and period ~= "session" then
		frame.since:SetText("from " .. tostring(Data.PeriodStart(period)))
	else
		frame.since:SetText("")
	end
	for p, b in pairs(frame.tabs) do b:SetEnabled(p ~= period) end

	local y = -54
	frame.head:Place(y); y = y - 20

	local totalIn, totalOut, shown = 0, 0, 0
	for i, src in ipairs(SOURCES) do
		local inc = sum(s, "income_", src.income)
		local out = sum(s, "spent_", src.spent)
		local row = rows[i]
		if inc > 0 or out > 0 then
			row.label:SetText(src.label)
			row.income:SetText(src.income and money(inc) or "")
			row.spent:SetText(src.spent and money(out) or "")
			row:Place(y); y = y - ROW_H
			shown = shown + 1
		else
			row:Hide()
		end
		totalIn = totalIn + inc
		totalOut = totalOut + out
	end
	if shown == 0 then
		frame.empty:ClearAllPoints(); frame.empty:SetPoint("TOPLEFT", 20, y); frame.empty:Show()
		y = y - ROW_H
	else
		frame.empty:Hide()
	end

	y = y - 4
	frame.line1:Place(y); y = y - 6
	local net = totalIn - totalOut
	frame.net.label:SetText("Net")
	frame.net.income:SetText("")
	frame.net.spent:SetText((net >= 0 and "|cff40ff40+" or "|cffff5050-") .. Compat.FormatMoneyPlain(math.abs(net)) .. "|r")
	frame.net:Place(y); y = y - 22
	frame.line2:Place(y + 4)

	frame.savingsHead:ClearAllPoints(); frame.savingsHead:SetPoint("TOPLEFT", 20, y); y = y - 20

	-- Savings lines: label, value (empty values skipped)
	local lines = {}
	local function add(label, value, always)
		if always or (value and value > 0) then table.insert(lines, { label, money(value) }) end
	end
	add("Taxed into Deposit Box", s.taxed or 0, true)
	local shares = {}
	for k, v in pairs(s) do
		local id = k:match("^taxto_(.+)$")
		if id and v > 0 then table.insert(shares, { id = id, v = v }) end
	end
	table.sort(shares, function(a, b)
		-- Savings (the base pot) listed last, under the boxes
		if a.id == "deposit" then return false elseif b.id == "deposit" then return true end
		return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
	end)
	for _, sh in ipairs(shares) do add("    " .. boxName(sh.id), sh.v) end
	add("Overflow back to purse", s.overflowToPurse)
	add("Untaxed income (exclusions)", s.untaxed)
	add("Moved Deposit Box > purse", s.withdrawn)
	add("Moved purse > Deposit Box", s.deposited)
	add("Moved between boxes", s.moved)
	add("Paid from boxes", s.paidFromBox)
	local blocked = s.blockedCount or 0
	table.insert(lines, { "Gold saved from yourself",
		string.format("%d blocked  %s", blocked, Compat.FormatMoneyPlain(s.blockedAmount or 0)) })
	if (s.breach or 0) > 0 then
		table.insert(lines, { "|cffff6060Lost through unguarded spends|r", money(s.breach) })
	end

	for i, l in ipairs(lines) do
		local row = getSavingsLine(i)
		row.label:SetText(l[1])
		row.income:SetText("")
		row.spent:SetText(l[2])
		row:Place(y); y = y - ROW_H
	end
	for i = #lines + 1, #savingsLines do savingsLines[i]:Hide() end

	frame:SetHeight(-y + 48)
end

function Stats.Toggle()
	if not Data.Ready() then
		Compat.Print("Not ready yet - try again in a moment.")
		return
	end
	if not frame then build() end
	if frame:IsShown() then frame:Hide() else frame:Show() end
end

function DepositBoxRemastered_ToggleStats()
	Stats.Toggle()
end

BINDING_NAME_DEPOSITBOXREMASTERED_STATS = "Open / close Stats"
