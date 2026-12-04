--[[
	DepositBox Remastered - Slash.lua

	/dbox (or /depositbox)
]]

local addonName, ns = ...

local Compat = ns.Compat
local Data = ns.Data
local Gates = ns.Gates
local Diag = ns.Diag
local UI = ns.UI

local function printStats(label, s)
	Compat.Print(string.format("|cffffd000%s|r", label))
	Compat.Print(string.format("  Income %s  (vendor %s, other %s)",
		Compat.FormatMoneyPlain(s.income or 0),
		Compat.FormatMoneyPlain(s.income_vendor or 0),
		Compat.FormatMoneyPlain(s.income_other or 0)))
	local parts = {}
	for k, v in pairs(s) do
		local cat = k:match("^spent_(.+)$")
		if cat and v > 0 then
			table.insert(parts, cat .. " " .. Compat.FormatMoneyPlain(v))
		end
	end
	table.sort(parts)
	Compat.Print(string.format("  Spent %s%s", Compat.FormatMoneyPlain(s.spent or 0),
		#parts > 0 and ("  (" .. table.concat(parts, ", ") .. ")") or ""))
	Compat.Print(string.format("  Taxed into Deposit Box %s | untaxed income %s | purse>box %s | box>purse %s",
		Compat.FormatMoneyPlain(s.taxed or 0),
		Compat.FormatMoneyPlain(s.untaxed or 0),
		Compat.FormatMoneyPlain(s.deposited or 0),
		Compat.FormatMoneyPlain(s.withdrawn or 0)))
	if (s.paidFromBox or 0) > 0 then
		Compat.Print("  Paid from boxes " .. Compat.FormatMoneyPlain(s.paidFromBox))
	end
	Compat.Print(string.format("  Gold saved from yourself: %d blocked (%s)",
		s.blockedCount or 0, Compat.FormatMoneyPlain(s.blockedAmount or 0)))
	if (s.breach or 0) > 0 then
		Compat.Print(string.format("  Lost through unguarded spends: %s", Compat.FormatMoneyPlain(s.breach)))
	end
end

local Slash = {}
ns.Slash = Slash

local function help()
	Compat.Print("Commands:")
	Compat.Print("  /dbox - open or close the Deposit Box window")
	Compat.Print("  /dbox options - open the options panel")
	Compat.Print("  /dbox pay <box name|savings|purse> - pay from a box until the shop/service window closes")
	Compat.Print("  /dbox tax <0-100> - set the tax on income")
	Compat.Print("  /dbox stats - open the Stats window (/dbox stats chat prints a summary)")
	Compat.Print("  /dbox status - which gates are working")
	Compat.Print("  /dbox diag - copyable report for bug reports / updates")
	Compat.Print("  /dbox box delete <name> - delete a box (its gold goes to Savings)")
	Compat.Print("  /dbox destroy ignore|unignore [item] - never delete an item (junk tools); /dbox destroy list")
	Compat.Print("  /dbox icon <minimap|floating|hidden> - where the icon lives")
	Compat.Print("  /dbox icon lock | unlock | reset - floating icon")
	Compat.Print("  /dbox gate <name> <on|off> - emergency switch if a patch breaks a gate")
	local names = {}
	for _, def in ipairs(ns.Gates.list) do table.insert(names, def.name) end
	Compat.Print("    gate names: " .. table.concat(names, ", "))
end
Slash.Help = help

local function handler(msg)
	msg = strtrim(msg or "")
	local cmd, rest = msg:match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()

	if cmd == "" then
		UI.Toggle()
	elseif cmd == "tax" then
		if not Data.Ready() then return end
		if rest == "" then
			Compat.Print("Tax on income is " .. tostring(Data.GetTaxPercent()) .. "%.")
			return
		end
		local ok, p = Data.SetTaxPercent(rest)
		if ok then
			Compat.Print("Tax on income set to " .. tostring(p) .. "%.")
			UI.Refresh()
		else
			Compat.Print("Usage: /dbox tax <0-100>")
		end
	elseif cmd == "stats" and rest:lower() ~= "chat" then
		if ns.Stats then ns.Stats.Toggle() end
	elseif cmd == "stats" then
		if not Data.Ready() then return end
		printStats("Today", Data.SumStats(1))
		printStats("Last 7 days", Data.SumStats(7))
		printStats("All time", Data.SumStats(nil))
	elseif cmd == "status" then
		Diag.PrintStatus()
	elseif cmd == "diag" then
		Diag.ShowReport()
	elseif cmd == "options" or cmd == "config" then
		if ns.Options then ns.Options.Open() end
	elseif cmd == "pay" then
		if not Data.Ready() then return end
		local want = rest:lower()
		if want == "" or want == "purse" then
			ns.Tracker.SetPayFrom(nil)
			Compat.Print("Paying from your purse.")
			return
		end
		if want == "deposit" or want == "deposit box" or want == "savings" then
			ns.Tracker.SetPayFrom("deposit")
			return
		end
		for _, b in ipairs(ns.Tracker.GetBoxes()) do
			if b.name:lower() == want then
				ns.Tracker.SetPayFrom(b.id)
				return
			end
		end
		Compat.Print("No box called '" .. rest .. "'.")
	elseif cmd == "box" then
		-- /dbox box delete <name>  (0.8.8)
		if not Data.Ready() then return end
		local sub, arg = rest:match("^(%S*)%s*(.-)$")
		sub = (sub or ""):lower(); arg = strtrim(arg or "")
		if sub ~= "delete" or arg == "" then
			Compat.Print("Usage: /dbox box delete <box name>")
			return
		end
		local state = Data.char.ledger
		local found
		for _, b in ipairs(state.boxes) do
			if b.name:lower() == arg:lower() then found = b end
		end
		if not found then
			Compat.Print("No box called \"" .. arg .. "\".")
			return
		end
		local bal = found.balance
		ns.Ledger.RemoveBox(state, found.id)
		Compat.Print(string.format("Box '%s' deleted; its %s moved to %s.", found.name, Compat.FormatMoneyPlain(bal),
			#state.boxes > 0 and "Savings" or "the Deposit Box"))
		ns.Tracker.AfterChange()
	elseif cmd == "destroy" then
		if not Data.Ready() then return end
		local sub, arg = rest:match("^(%S*)%s*(.-)$")
		sub = (sub or ""):lower()
		local J = ns.Junk
		if not J then
			Compat.Print("The destroy tools are in the optional addon \"DepositBox Junk\" - enable it in the AddOn List.")
			return
		end
		if sub == "ignore" or sub == "unignore" then
			local id = J.ResolveItem(arg)
			if not id then
				Compat.Print("Usage: /dbox destroy " .. sub .. " [item]  (shift-click an item to link it)")
				return
			end
			if sub == "ignore" then J.Ignore(id) else J.Unignore(id) end
		elseif sub == "list" then
			local list = J.IgnoredList()
			Compat.Print("Never deleted (" .. #list .. "):")
			for _, id in ipairs(list) do Compat.Print("   " .. J.ItemLabel(id)) end
		else
			Compat.Print("Usage: /dbox destroy ignore [item] | unignore [item] | list")
		end
	elseif cmd == "icon" or cmd == "minimap" then
		local Broker = ns.Broker
		if not (Broker and Broker.installed and Data.Ready()) then
			Compat.Print("The icon isn't available. See /dbox status.")
			return
		end
		local arg = rest:lower()
		if cmd == "minimap" and arg == "" then
			arg = Broker.GetMode() == "minimap" and "hidden" or "minimap"
		end
		if arg == "lock" or arg == "unlock" then
			Broker.SetLocked(arg == "lock")
			Compat.Print("Floating icon " .. (arg == "lock" and "locked." or "unlocked - drag it with the left mouse button."))
		elseif arg == "reset" then
			Broker.ResetFloat()
			Compat.Print("Floating icon moved to the middle of the screen.")
		elseif Broker.SetMode(arg) then
			Compat.Print("Icon: " .. Broker.MODE_NAMES[arg] .. (arg == "hidden" and " (/dbox icon minimap to bring it back)" or ""))
		else
			Compat.Print("Usage: /dbox icon <minimap|floating|hidden|lock|unlock|reset>   (now: " .. Broker.GetMode() .. ")")
		end
		if ns.Options then ns.Options.Refresh() end
	elseif cmd == "gate" then
		if not Data.Ready() then return end
		local name, state = rest:match("^(%S+)%s+(%S+)$")
		name = name and name:lower()
		state = state and state:lower()
		if not name or not Gates.byName[name] or (state ~= "on" and state ~= "off") then
			local names = {}
			for _, def in ipairs(Gates.list) do table.insert(names, def.name) end
			Compat.Print("Usage: /dbox gate <name> <on|off>   names: " .. table.concat(names, ", "))
			return
		end
		Data.SetGateEnabled(name, state == "on")
		if state == "off" then
			Compat.Print("|cffff4040Gate '" .. name .. "' is OFF - box gold can be spent there.|r /dbox gate " .. name .. " on to restore.")
		else
			Compat.Print("Gate '" .. name .. "' is on.")
		end
	else
		help()
	end
end

SLASH_DEPOSITBOXREMASTERED1 = "/dbox"
SLASH_DEPOSITBOXREMASTERED2 = "/depositbox"
SlashCmdList["DEPOSITBOXREMASTERED"] = handler
