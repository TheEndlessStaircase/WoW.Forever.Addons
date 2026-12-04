--[[
	DepositBox Remastered - Income.lua

	Works out where incoming gold came from, for the two optional tax
	exclusions (both OFF by default - normally ALL income is taxed):
		"Don't tax mail from my own characters"
		"Don't tax Auction House refunds"

	Reads mail only - nothing is wrapped. When gold is taken from a letter
	(TakeInboxMoney, or AutoLootMailItem which also takes the gold), we note
	the letter's sender, gold and invoice type. The matching PLAYER_MONEY a
	moment later is then labelled.
		GetInboxHeaderInfo(i) -> _, _, sender, subject, money, cod, ...
		GetInboxInvoiceInfo(i) -> invoiceType ("seller" = an AH sale)
	An outbid refund is a letter with gold, no "seller" invoice, and a
	subject matching the game's AUCTION_OUTBID_MAIL_SUBJECT text.
]]

local addonName, ns = ...

local Income = {}
ns.Income = Income

local Compat = ns.Compat
local Data = ns.Data

Income.installed = false
Income.reason = nil

local queue = {} -- { amount, category, exclude, time }

--[[
	Context for money that isn't mail (0.5.0). Each window/event sets a flag
	or a timestamp; Classify picks the most specific one that applies.
		LOOT_OPENED / LOOT_CLOSED, CHAT_MSG_MONEY ("You loot ...")  -> loot
		QUEST_COMPLETE / QUEST_FINISHED, QUEST_TURNED_IN           -> quest
		TRADE_SHOW / TRADE_CLOSED (money arrives as it closes)     -> trade
		GUILDBANKFRAME_OPENED / _CLOSED                            -> guildbank
		MAIL_SHOW / MAIL_CLOSED (gold not taken via the hooks)     -> mail
]]
local ctx = { loot = false, quest = false, trade = false, guildbank = false, mail = false }
local recent = {} -- [name] = GetTime() of the last related event

local function stamp(name) recent[name] = GetTime() end
local function isRecent(name, secs) return recent[name] and (GetTime() - recent[name]) <= secs end

local ctxFrame = CreateFrame("Frame")
local CTX_EVENTS = {
	LOOT_OPENED = function() ctx.loot = true end,
	LOOT_CLOSED = function() ctx.loot = false; stamp("loot") end,
	CHAT_MSG_MONEY = function() stamp("loot") end,
	QUEST_COMPLETE = function() ctx.quest = true end,
	QUEST_FINISHED = function() ctx.quest = false; stamp("quest") end,
	QUEST_TURNED_IN = function() stamp("quest") end,
	TRADE_SHOW = function() ctx.trade = true end,
	TRADE_CLOSED = function() ctx.trade = false; stamp("trade") end,
	GUILDBANKFRAME_OPENED = function() ctx.guildbank = true end,
	GUILDBANKFRAME_CLOSED = function() ctx.guildbank = false; stamp("guildbank") end,
	MAIL_SHOW = function() ctx.mail = true end,
	MAIL_CLOSED = function() ctx.mail = false end,
}
for e in pairs(CTX_EVENTS) do pcall(ctxFrame.RegisterEvent, ctxFrame, e) end
ctxFrame:SetScript("OnEvent", function(_, e) local fn = CTX_EVENTS[e]; if fn then fn() end end)

-- The window/activity the current money change most likely belongs to.
function Income.Context()
	if ctx.trade or isRecent("trade", 3) then return "trade" end
	if ctx.guildbank or isRecent("guildbank", 2) then return "guildbank" end
	if ctx.quest or isRecent("quest", 3) then return "quest" end
	if ctx.loot or isRecent("loot", 2) then return "loot" end
	if ctx.mail then return "mail" end
	return nil
end

local function subjectPattern(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
	p = p:gsub("%%%%s", ".+"):gsub("%%%%d", "%%d+")
	return "^" .. p .. "$"
end

local function isAHRefund(index, subject)
	local invoiceType = GetInboxInvoiceInfo and GetInboxInvoiceInfo(index)
	if invoiceType == "seller" then return false end
	local pat = subjectPattern(_G.AUCTION_OUTBID_MAIL_SUBJECT)
	return pat and type(subject) == "string" and subject:match(pat) ~= nil or false
end

local function noteMail(index)
	if not index or not GetInboxHeaderInfo then return end
	local _, _, sender, subject, money = GetInboxHeaderInfo(index)
	money = tonumber(money) or 0
	if money <= 0 then return end

	local category, exclude = "mail", false
	local entry = { amount = money, time = GetTime() }
	local ownKey = Data.FindOwnCharacter(sender)
	if ownKey then
		category = "mail_own"
		exclude = Data.GetSetting("excludeOwnMail") and true or false
		-- Mail loans (0.9.14): taken in loan mode -> a loan, never taxed.
		-- Cash on Delivery payments are payment for items, never a loan.
		if ns.MailLoans and ns.MailLoans.Wants(index) and not Income.IsCODPayment(subject) then
			entry.loanFrom, entry.loanName = ownKey, ns.MailLoans.ShortName(sender)
			exclude = true
		end
	elseif isAHRefund(index, subject) then
		category = "ah_refund"
		exclude = Data.GetSetting("excludeAHRefunds") and true or false
	elseif GetInboxInvoiceInfo and GetInboxInvoiceInfo(index) == "seller" then
		category = "ah_sale"
	end
	entry.category, entry.exclude = category, exclude
	table.insert(queue, entry)
end

function Income.IsCODPayment(subject)
	local pat = subjectPattern(_G.COD_PAYMENT)
	return pat and type(subject) == "string" and subject:match(pat) ~= nil or false
end

-- Your own gold coming back out of a bank is never taxed (0.6.3).
local function noteBankWithdraw(category, amount)
	amount = tonumber(amount) or 0
	if amount <= 0 then return end
	table.insert(queue, { amount = amount, category = category, exclude = true, time = GetTime() })
end

function Income.Install()
	-- Bank (warband/account): C_Bank.WithdrawMoney(bankType, amount)
	if C_Bank and type(C_Bank.WithdrawMoney) == "function" then
		hooksecurefunc(C_Bank, "WithdrawMoney", function(_, amount)
			Compat.Try("income bank", noteBankWithdraw, "bank", amount)
		end)
	end
	-- Guild bank: WithdrawGuildBankMoney(amount)
	Compat.HookSecure("WithdrawGuildBankMoney", function(amount)
		Compat.Try("income guild bank", noteBankWithdraw, "guildbank", amount)
	end)

	local hooked = 0
	for _, fn in ipairs({ "TakeInboxMoney", "AutoLootMailItem" }) do
		local ok = Compat.HookSecure(fn, function(index)
			Compat.Try("income " .. fn, noteMail, index)
		end)
		if ok then hooked = hooked + 1 end
	end
	if hooked == 0 then
		Income.reason = "mail money functions not found (exclusions unavailable)"
		return false
	end
	Income.installed = true
	return true
end

--[[
	Called by the tracker for every income. Returns category, exclude, and
	the queued mail entry (has loanFrom/loanName for mail loans, 0.9.14).
	Prefers a queued letter with the exact same amount, else the oldest
	recent one; entries older than 10 seconds are dropped.
]]
function Income.Classify(amount, merchantOpen)
	local now = GetTime()
	for i = #queue, 1, -1 do
		if now - queue[i].time > 10 then table.remove(queue, i) end
	end
	for i, e in ipairs(queue) do
		if e.amount == amount then
			table.remove(queue, i)
			return e.category, e.exclude, e
		end
	end
	if #queue > 0 then
		local e = table.remove(queue, 1)
		return e.category, e.exclude, e
	end
	local c = Income.Context()
	-- Gold arriving while the guild bank is open is a withdrawal: untaxed.
	if c == "guildbank" then return c, true end
	if c then return c, false end
	return merchantOpen and "vendor" or "other", false
end
