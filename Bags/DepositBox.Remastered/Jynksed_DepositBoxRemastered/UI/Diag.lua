--[[
	DepositBox Remastered - UI/Diag.lua

	/dbox status  - quick health check printed to chat
	/dbox diag    - copyable report to paste when asking for an update
]]

local addonName, ns = ...

local Diag = {}
ns.Diag = Diag

local Compat = ns.Compat
local Data = ns.Data
local Gates = ns.Gates
local Tracker = ns.Tracker

local function gateLine(def)
	local st = Gates.status[def.name] or {}
	local state
	if not st.installed then
		state = "|cffff4040DISABLED|r (" .. tostring(st.reason or "not installed") .. ")"
	elseif not Data.IsGateEnabled(def.name) then
		state = "|cffffd000OFF|r (turned off by you: /dbox gate " .. def.name .. " on)"
	else
		state = "|cff40ff40OK|r" .. (st.reason and (" (" .. st.reason .. ")") or "")
	end
	return string.format("%s [%s]: %s", def.label, def.name, state)
end

local function stripColors(s)
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function Diag.StatusLines()
	local lines = {}
	local version, build, buildDate, interface = Compat.GetBuildInfo()
	table.insert(lines, string.format("DepositBox Remastered %s | game %s (%s) interface %s",
		Compat.GetAddonVersion(), tostring(version), tostring(build), tostring(interface)))

	for _, def in ipairs(Gates.list) do
		table.insert(lines, "Gate: " .. gateLine(def))
	end

	if ns.RepairGate then
		table.insert(lines, "Repair cost source: " .. tostring(ns.RepairGate.lastCostSource))
	end

	if ns.Display.installed then
		table.insert(lines, "Purse display: |cff40ff40OK|r" .. (ns.Display.reason and (" (" .. ns.Display.reason .. ")") or ""))
	else
		table.insert(lines, "Purse display: |cffff4040DISABLED|r (" .. tostring(ns.Display.reason) .. ")")
	end

	local Broker = ns.Broker
	if Broker then
		if Broker.installed then
			local mm = Data.Ready() and Broker.GetMode() or "?"
			if mm == "minimap" and not Broker.minimapInstalled then mm = "minimap (unavailable)" end
			table.insert(lines, "Databroker feed: |cff40ff40OK|r | icon: " .. mm
				.. " | tooltip: " .. (Data.Ready() and Broker.GetTooltipAnchor() or "?")
				.. (Broker.reason and (" (" .. Broker.reason .. ")") or ""))
		else
			table.insert(lines, "Databroker feed: |cffff4040DISABLED|r (" .. tostring(Broker.reason) .. ")")
		end
	end

	if ns.Options then
		table.insert(lines, "Options panel: " .. (ns.Options.installed and "|cff40ff40OK|r" or ("|cffff4040DISABLED|r (" .. tostring(ns.Options.reason) .. ")")))
	end

	local API = ns.API
	if API and #API.integrations > 0 then
		for _, it in ipairs(API.integrations) do
			if it.installed then
				table.insert(lines, "Plugin: " .. it.label .. ": |cff40ff40OK|r")
			else
				table.insert(lines, "Plugin: " .. it.label .. ": |cffff4040DISABLED|r (" .. tostring(it.reason) .. ")")
			end
		end
	else
		table.insert(lines, "Plugins: none loaded")
	end

	table.insert(lines, "Not guarded yet in this build:")
	for _, u in ipairs(Gates.uncovered) do
		table.insert(lines, "  - " .. u)
	end
	return lines
end

function Diag.PrintStatus()
	for _, line in ipairs(Diag.StatusLines()) do
		Compat.Print(line)
	end
end

function Diag.BuildReport()
	local out = {}
	local function add(s) table.insert(out, s) end

	add("=== DepositBox Remastered diagnostics ===")
	for _, line in ipairs(Diag.StatusLines()) do
		add(stripColors(line))
	end

	add("")
	add("Data schema: " .. tostring(Data.SCHEMA) .. " | character: " .. tostring(Data.charKey))
	if Data.identity then
		add("Identity: style " .. tostring(Data.identity.style) .. " | ruleset " .. tostring(Data.identity.ruleset)
			.. " | realm " .. tostring(Data.identity.realm))
	end
	if Data.Ready() then
		add("Tax: " .. tostring(Data.GetTaxPercent()) .. "%")
		add("Purse: " .. Compat.FormatMoneyPlain(Tracker.GetPurse())
			.. " | Deposit Box (total): " .. Compat.FormatMoneyPlain(Tracker.GetTotalSavings())
			.. " | " .. Tracker.BaseName() .. " (base): " .. Compat.FormatMoneyPlain(Tracker.GetDeposit())
			.. " | Total Gold: " .. Compat.FormatMoneyPlain(Compat.GetMoney()))
		for _, b in ipairs(Tracker.GetBoxes()) do
			add(string.format("  Box '%s' (id %d): %s, split %s%%, goal %s, %s", b.name, b.id,
				Compat.FormatMoneyPlain(b.balance), tostring(b.split),
				b.goal > 0 and Compat.FormatMoneyPlain(b.goal) or "none", tostring(b.overflow)))
		end
		do
			add("Overflow end point: " .. tostring(Data.char.ledger.overflowEnd)
				.. " | chat: " .. tostring(Data.GetSetting("chatStyle"))
				.. " | sound: " .. tostring(Data.GetSetting("blockSound")))
		end
		add("Exclusions: own-character mail " .. (Data.GetSetting("excludeOwnMail") and "untaxed" or "taxed")
			.. " | AH refunds " .. (Data.GetSetting("excludeAHRefunds") and "untaxed" or "taxed")
			.. " | income detection " .. (ns.Income.installed and "OK" or tostring(ns.Income.reason)))
		add("Income messages: " .. tostring(Data.GetSetting("incomeStyle"))
			.. " | min " .. Compat.FormatMoneyPlain(Data.GetSetting("incomeMin") or 0)
			.. " | group " .. tostring(Data.GetSetting("incomeGroup"))
			.. " | hide game loot line " .. tostring(Data.GetSetting("hideLootLine"))
			.. (ns.IncomeChat.installed and "" or (" (" .. tostring(ns.IncomeChat.reason) .. ")")))
		add("Income messages: " .. ns.IncomeChat.HoldState())
		add("Auction House gold display: " .. (ns.Display.ahHooked and "shows Purse" or "not hooked yet (loads with the Auction House)"))
		add("Loans: " .. #(Data.char.ledger.loans or {}) .. " active | repayments " .. tostring(Data.GetSetting("loanRepay")) .. "% of the tax, " .. tostring(Data.GetSetting("loanRepayMode"))
			.. " | purse shortfalls " .. (Data.GetSetting("shortfallOn") == false and "OFF" or "on"))
		local src = Tracker.GetPayFrom()
		add("Paying from: " .. (src and Tracker.SourceName(src) or "Purse"))
		if ns.MailLoans and ns.MailLoans.DiagLines then
			for _, l in ipairs(ns.MailLoans.DiagLines()) do add(l) end
		end
	end

	if ns.Junk and ns.Junk.trace and #ns.Junk.trace > 0 then
		add("")
		add("Junk / loot swap trace:")
		for _, t in ipairs(ns.Junk.trace) do add("  " .. t) end
	end
	add("")
	add("Recent errors (" .. #Compat.errors .. "):")
	if #Compat.errors == 0 then
		add("  none")
	else
		for _, e in ipairs(Compat.errors) do
			add("  " .. e)
		end
	end

	add("")
	add("Recent activity:")
	if Data.Ready() then
		local log = Data.char.stats.log
		local first = math.max(1, #log - 14)
		for i = first, #log do
			local e = log[i]
			add(string.format("  %s %s %s %s", date("%m-%d %H:%M", e.t), tostring(e.k),
				Compat.FormatMoneyPlain(e.a or 0), tostring(e.c or "")))
		end
	end

	return table.concat(out, "\n")
end

-- Copyable report window ------------------------------------------------------
local frame

local function build()
	frame = CreateFrame("Frame", "DepositBoxRemasteredDiagFrame", UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(520, 380)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	tinsert(UISpecialFrames, "DepositBoxRemasteredDiagFrame")
	if frame.TitleText then
		frame.TitleText:SetText("DepositBox diagnostics - Ctrl+A, Ctrl+C to copy")
	end

	local scroll = CreateFrame("ScrollFrame", "DepositBoxRemasteredDiagScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -32)
	scroll:SetPoint("BOTTOMRIGHT", -32, 12)

	local edit = CreateFrame("EditBox", nil, scroll)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetFontObject("ChatFontNormal")
	edit:SetWidth(460)
	edit:SetScript("OnEscapePressed", function() frame:Hide() end)
	scroll:SetScrollChild(edit)
	frame.edit = edit
end

function Diag.ShowReport()
	if not frame then build() end
	frame.edit:SetText(Diag.BuildReport())
	frame:Show()
	frame.edit:SetFocus()
	frame.edit:HighlightText()
end
