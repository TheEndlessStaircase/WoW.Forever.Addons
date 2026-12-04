--[[
	DepositBox Remastered - MailLoans.lua  (0.9.14)

	Gold (and postage) from your other characters as a loan, only when you
	ask for it:
	  - Inbox: "Take as loans" tick (on the panel next to Pay from). While
	    ticked, gold you take from your own characters' mail - one at a time
	    or with Open All - is a loan. Unticks itself when the mailbox closes.
	  - An opened letter from one of your characters: "Take as loan" button
	    (left of Reply) takes its gold as a loan.
	  A loan from Jynks: the gold goes into your Purse untaxed; a box
	  "Owed to Jynks" (0%, goal = what you owe) gets a debt the Purse owes
	  it, repaid from tax (Options > Loans > Mail loans % comes off the top).
	  Cash on Delivery payments are never loans.

	Postage: when you mail one of your own characters, the postage is noted
	in their data. If they take that letter as a loan, the postage is added
	to what they owe you; taken normally, the note is dropped.

	Paying back: Send Mail tab, "Repay Jynks" fills in the name and the
	box's gold and sets Pay from to that box (never a new loan). Any amount
	is fine. Once everything's paid back the box is removed.

	Mail functions used (Forever UI source, Blizzard_MailFrame):
	  GetInboxHeaderInfo(i) -> _, _, sender, subject, money, cod, daysLeft
	  TakeInboxMoney / TakeInboxItem / AutoLootMailItem (hooked, not wrapped)
	  SendMail(recipient, subject, body) (hooked), GetSendMailPrice,
	  GetSendMailMoney, MAIL_SEND_SUCCESS / MAIL_FAILED
	  InboxFrame.openMailID, OpenMailReplyButton, SendMailNameEditBox,
	  SendMailMoney (MoneyInputFrame), SendMailRadioButton_OnClick
]]

local addonName, ns = ...

local MailLoans = {}
ns.MailLoans = MailLoans

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local function G(n) return _G[n] end
local function state() return Data.char.ledger end

local loanMode = false      -- inbox tick; off when the mailbox closes
local oneShot               -- { index, time } from "Take as loan"
local handled = {}          -- letters whose postage note was dealt with

-- "Name<sep>Surname-Realm" -> "Name"
function MailLoans.ShortName(sender)
	if type(sender) ~= "string" then return "?" end
	local s = sender
	local sep = Constants and Constants.CharacterNameSeparatorConsts
		and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
	if sep and sep ~= "" then
		local i = string.find(s, sep, 1, true)
		if i then s = s:sub(1, i - 1) end
	end
	s = s:match("^([^%-]+)") or s
	s = s:match("^(%S+)") or s
	return s
end

function MailLoans.Wants(index)
	if loanMode then return true end
	return oneShot ~= nil and oneShot.index == index and (GetTime() - oneShot.time) < 3
end

function MailLoans.IsLoanMode() return loanMode end
function MailLoans.SetLoanMode(on)
	loanMode = on and true or false
	MailLoans.UpdateUI()
end

local function header(index)
	if not (index and GetInboxHeaderInfo) then return nil end
	local _, _, sender, subject, money, cod, daysLeft = GetInboxHeaderInfo(index)
	return sender, subject, tonumber(money) or 0, tonumber(cod) or 0, tonumber(daysLeft) or 0
end

local function sig(index)
	local sender, subject, _, _, daysLeft = header(index)
	return tostring(sender) .. "|" .. tostring(subject) .. "|" .. string.format("%.1f", daysLeft or 0)
end

-- Remember the raw sender text on the box, for "Repay" (it's what Reply uses).
local function noteMailName(box, sender)
	if box and type(sender) == "string" and sender ~= "" then box.owedMail = sender end
end

local function findOwedByKey(key) return Ledger.FindOwedBox(state(), key) end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------
-- Called by the tracker once the gold has arrived (income, untaxed).
function MailLoans.OnLoanMoney(fromKey, name, amount)
	if not (Data.Ready() and fromKey and amount and amount > 0) then return end
	local b = Ledger.AddOwed(state(), fromKey, name, amount)
	if b and MailLoans.lastSender then noteMailName(b, MailLoans.lastSender) end
	Compat.Print(string.format("Borrowed %s from %s (in your Purse, untaxed). |cffffd000%s|r collects the repayments.",
		Compat.FormatMoneyPlain(amount), tostring(name), b and b.name or "?"))
	ns.Tracker.AfterChange()
end

-- The postage note for this letter: matching subject first, else the oldest
-- from that sender. Taken as a loan -> owed; taken normally -> dropped.
local function postageFor(index, consume)
	local sender, subject = header(index)
	local key = Data.FindOwnCharacter(sender)
	if not key or not Data.charKey then return nil end
	local list = Data.MailPostage(Data.charKey)
	local pick
	for i, e in ipairs(list) do
		if e.from == key and e.subject == subject then pick = i break end
	end
	if not pick then
		for i, e in ipairs(list) do
			if e.from == key then pick = i break end
		end
	end
	if not pick then return nil end
	local e = list[pick]
	if consume then table.remove(list, pick) end
	return e, key, sender
end

local function dealWithPostage(index, asLoan)
	if not Data.Ready() then return end
	local sender = header(index)
	if not Data.FindOwnCharacter(sender) then return end
	local s = sig(index)
	if handled[s] then return end
	handled[s] = true
	local e, key = postageFor(index, true)
	if not e then return end
	if asLoan and (tonumber(e.amount) or 0) > 0 then
		local b = Ledger.AddOwed(state(), key, MailLoans.ShortName(sender), e.amount)
		noteMailName(b, sender)
		Compat.Print(string.format("Postage %s added to what you owe %s.",
			Compat.FormatMoneyPlain(e.amount), MailLoans.ShortName(sender)))
		ns.Tracker.AfterChange()
	end
end

local function onTake(index)
	if not Data.Ready() then return end
	local sender = header(index)
	if Data.FindOwnCharacter(sender) then MailLoans.lastSender = sender end
	dealWithPostage(index, MailLoans.Wants(index))
	C_Timer.After(0.3, function() Compat.Try("mail loans ui", MailLoans.UpdateUI) end)
end

-- "Take as loan" on an opened letter.
function MailLoans.TakeAsLoan(index)
	if not index or index == 0 then return end
	local sender, subject, money = header(index)
	if not Data.FindOwnCharacter(sender) then return end
	oneShot = { index = index, time = GetTime() }
	MailLoans.lastSender = sender
	if money > 0 and not ns.Income.IsCODPayment(subject) then
		TakeInboxMoney(index) -- hooks note the loan; postage handled in onTake
	elseif not handled[sig(index)] and postageFor(index, false) then
		dealWithPostage(index, true)
	else
		Compat.Print("Nothing to take as a loan in this letter: no gold, and no postage was noted when it was sent.")
	end
	MailLoans.UpdateUI()
end

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------
local sending
-- (0.9.15) Postage and gold are read BEFORE the mail goes: the game clears
-- the form as it sends. Cached whenever the Send Mail form updates, and
-- again just before Send is clicked (PreClick).
local formCache = { price = 0, money = 0, t = 0 }
local hookStatus = { send = false, form = false, preclick = false }
MailLoans.hookStatus = hookStatus

local function readForm()
	local price = GetSendMailPrice and GetSendMailPrice() or 0
	local money = 0
	local box, radio = G("SendMailMoney"), G("SendMailSendMoneyButton")
	if box and G("MoneyInputFrame_GetCopper") and (not radio or radio:GetChecked()) then
		money = MoneyInputFrame_GetCopper(box) or 0
	end
	if (price or 0) > 0 then formCache.price = price end
	formCache.money = money or 0
	formCache.t = GetTime()
end
MailLoans.ReadForm = readForm

local function onSendMail(recipient, subject)
	if not Data.Ready() then return end
	local key = Data.FindOwnCharacter(recipient)
	local src = ns.Tracker.GetPayFrom()
	local box = type(src) == "number" and Ledger.FindBox(state(), src)
	local price = math.max(GetSendMailPrice and GetSendMailPrice() or 0, formCache.price or 0)
	local money = math.max(GetSendMailMoney and GetSendMailMoney() or 0, formCache.money or 0)
	sending = {
		key = key, recipient = recipient, subject = subject,
		postage = price, money = money,
		box = box and box.owedTo and box.owedTo == key and box.id or nil,
		boxBefore = box and box.balance or 0,
	}
end

local function commitSend(s)
	if not (s and Data.Ready()) then return end
	-- Postage note for your other character.
	if s.key and s.key ~= Data.charKey then
		if (s.postage or 0) > 0 then
			table.insert(Data.MailPostage(s.key), {
				from = Data.charKey, fromName = Data.identity and Data.identity.name,
				amount = s.postage, subject = s.subject, t = time(),
			})
			Compat.Print(string.format("Postage %s noted for %s (added to what they owe you if they take it as a loan).",
				Compat.FormatMoneyPlain(s.postage), MailLoans.ShortName(s.recipient)))
		else
			Compat.Print("Couldn't read the postage for that mail, so none was noted.")
		end
	end
	-- Paying back an "Owed to" box.
	if s.box and (s.money or 0) > 0 then
		local b = Ledger.FindBox(state(), s.box)
		if b then
			local who = b.owedName or "?"
			local boxPaid = math.max(0, (s.boxBefore or 0) - b.balance)
			local removed = Ledger.RepayOwed(state(), s.box, s.money, boxPaid)
			if removed then
				ns.Tracker.ClearPayFrom()
				Compat.Print(string.format("Paid %s back in full.", who))
			else
				Compat.Print(string.format("Paid %s back %s. Still owed: %s.", who,
					Compat.FormatMoneyPlain(s.money), Compat.FormatMoneyPlain(b.goal)))
			end
			ns.Tracker.AfterChange()
		end
	end
end

-- Repay: fill in the Send Mail form from an "Owed to" box.
local repayIndex = 1
local function owedWithGold()
	local list = {}
	if Data.Ready() then
		for _, b in ipairs(state().boxes) do
			if b.owedTo and b.balance > 0 then table.insert(list, b) end
		end
	end
	return list
end

local function recipientFor(b)
	if b.owedMail then return b.owedMail end
	local c = Data.db and Data.db.chars and Data.db.chars[b.owedTo]
	return (c and c.meta and (c.meta.displayName or c.meta.name)) or b.owedName
end

function MailLoans.FillRepay(b)
	if not b then return end
	local nameBox, moneyBox = G("SendMailNameEditBox"), G("SendMailMoney")
	if nameBox then nameBox:SetText(recipientFor(b) or "") end
	if G("SendMailRadioButton_OnClick") then SendMailRadioButton_OnClick(1) end
	if moneyBox and G("MoneyInputFrame_SetCopper") then MoneyInputFrame_SetCopper(moneyBox, b.balance) end
	local subj = G("SendMailSubjectEditBox")
	if subj and subj:GetText() == "" then subj:SetText("Repayment") end
	ns.Tracker.SetPayFrom(b.id)
	if G("SendMailFrame_Update") then pcall(SendMailFrame_Update) end
end

-- ---------------------------------------------------------------------------
-- UI: panel beside Pay from (inbox tick / repay button), letter button
-- ---------------------------------------------------------------------------
local panel, letterBtn

local function buildPanel()
	if panel then return panel end
	local mail = G("MailFrame")
	if not mail then return nil end
	local ok, f = pcall(CreateFrame, "Frame", "DepositBoxMailLoanPanel", mail, "BackdropTemplate")
	if not ok or not f then f = CreateFrame("Frame", "DepositBoxMailLoanPanel", mail) end
	panel = f
	panel:SetSize(150, 34)
	if panel.SetBackdrop then
		panel:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		panel:SetBackdropColor(0, 0, 0, 0.9)
		panel:SetBackdropBorderColor(0.8, 0.65, 0.2, 1)
	end

	panel.tick = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	panel.tick:SetSize(22, 22)
	panel.tick:SetPoint("LEFT", 6, 0)
	panel.tick.label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.tick.label:SetPoint("LEFT", panel.tick, "RIGHT", 2, 1)
	panel.tick.label:SetText("Take as loans")
	panel.tick:SetScript("OnClick", function(self) MailLoans.SetLoanMode(self:GetChecked()) end)
	panel.tick:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Take as loans")
		GameTooltip:AddLine("While ticked, gold you take from your other characters' mail (one at a time or with Open All) is a loan: it goes into your Purse untaxed, and an \"Owed to <name>\" box collects the repayments from your tax. Their postage is added too.", 1, 1, 1, true)
		GameTooltip:AddLine("Cash on Delivery payments and mail from anyone else are never loans. Unticks itself when you close the mailbox.", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	panel.tick:SetScript("OnLeave", GameTooltip_Hide)

	panel.repay = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.repay:SetSize(138, 22)
	panel.repay:SetPoint("CENTER")
	panel.repay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	panel.repay:SetScript("OnClick", function(_, button)
		local list = owedWithGold()
		if #list == 0 then return end
		if button == "RightButton" then
			repayIndex = repayIndex % #list + 1
			MailLoans.UpdateUI()
			return
		end
		if repayIndex > #list then repayIndex = 1 end
		MailLoans.FillRepay(list[repayIndex])
	end)
	panel.repay:SetScript("OnEnter", function(self)
		local list = owedWithGold()
		local b = list[repayIndex] or list[1]
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(b and ("Repay " .. tostring(b.owedName)) or "Repay")
		if b then
			GameTooltip:AddDoubleLine("Saved in " .. b.name, Compat.FormatMoney(b.balance), 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine("Still owed", Compat.FormatMoney(b.goal), 1, 1, 1, 1, 1, 1)
		end
		GameTooltip:AddLine("Fills in the name and the box's gold, and sets Pay from to the box. Change the amount if you like, then click Send.", 0.7, 0.7, 0.7, true)
		if #list > 1 then GameTooltip:AddLine("Right-click: next character you owe.", 0.7, 0.7, 0.7) end
		GameTooltip:Show()
	end)
	panel.repay:SetScript("OnLeave", GameTooltip_Hide)
	return panel
end

local function buildLetterButton()
	if letterBtn then return letterBtn end
	local reply = G("OpenMailReplyButton")
	if not (G("OpenMailFrame") and reply) then return nil end
	letterBtn = CreateFrame("Button", nil, G("OpenMailFrame"), "UIPanelButtonTemplate")
	letterBtn:SetSize(110, 22)
	letterBtn:SetPoint("RIGHT", reply, "LEFT", -4, 0)
	letterBtn:SetText("Take as loan")
	letterBtn:SetScript("OnClick", function()
		local box = G("InboxFrame")
		MailLoans.TakeAsLoan(box and box.openMailID)
	end)
	letterBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Take as loan")
		GameTooltip:AddLine("Takes this letter's gold as a loan from your other character (untaxed, into your Purse), with its postage. An \"Owed to\" box collects the repayments from your tax.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	letterBtn:SetScript("OnLeave", GameTooltip_Hide)
	letterBtn:Hide()
	return letterBtn
end

function MailLoans.UpdateUI()
	if not Data.Ready() then return end
	local mail = G("MailFrame")
	-- Panel next to the Pay from bar
	local p = buildPanel()
	if p then
		local inbox, send = G("InboxFrame"), G("SendMailFrame")
		local onInbox = inbox and inbox:IsShown()
		local onSend = send and send:IsShown()
		local list = owedWithGold()
		if repayIndex > #list then repayIndex = 1 end
		p.tick:SetShown(onInbox and true or false)
		p.tick.label:SetShown(onInbox and true or false)
		p.tick:SetChecked(loanMode)
		p.repay:SetShown((onSend and #list > 0) and true or false)
		if #list > 0 then p.repay:SetText("Repay " .. tostring(list[repayIndex].owedName)) end
		local want = mail and mail:IsShown() and (onInbox or (onSend and #list > 0))
		p:ClearAllPoints()
		local bar = G("DepositBoxPayBar")
		if bar and bar:IsShown() and bar:GetParent() == mail then
			p:SetPoint("TOPLEFT", bar, "TOPRIGHT", 2, 0)
		elseif mail then
			p:SetPoint("TOPLEFT", mail, "BOTTOMLEFT", 0, -34)
		end
		p:SetShown(want and true or false)
	end
	-- Letter button
	local lb = buildLetterButton()
	if lb then
		local box = G("InboxFrame")
		local id = box and box.openMailID
		local show = false
		if id and id > 0 and G("OpenMailFrame") and G("OpenMailFrame"):IsShown() then
			local sender, subject, money = header(id)
			-- (0.9.15) always on letters from your own characters
			show = Data.FindOwnCharacter(sender) ~= nil and not ns.Income.IsCODPayment(subject)
		end
		lb:SetShown(show)
	end
end

-- ---------------------------------------------------------------------------
-- Hooks / events
-- ---------------------------------------------------------------------------
function MailLoans.Install()
	for _, fn in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem" }) do
		Compat.HookSecure(fn, function(index) Compat.Try("mail loans " .. fn, onTake, index) end)
	end
	hookStatus.send = Compat.HookSecure("SendMail", function(recipient, subject) Compat.Try("mail loans send", onSendMail, recipient, subject) end) and true or false
	hookStatus.form = Compat.HookSecure("SendMailFrame_Update", function() Compat.Try("mail loans form", readForm) end) and true or false
end

-- Waiting postage notes for this character, for /dbox diag.
function MailLoans.DiagLines()
	local out = {}
	local list = Data.Ready() and Data.charKey and Data.MailPostage(Data.charKey) or {}
	local total = 0
	for _, e in ipairs(list) do total = total + (tonumber(e.amount) or 0) end
	table.insert(out, string.format("Mail loans: take-as-loans %s | postage notes waiting %d (%s) | hooks: send %s, form %s, send button %s",
		loanMode and "ON" or "off", #list, Compat.FormatMoneyPlain(total),
		hookStatus.send and "OK" or "missing", hookStatus.form and "OK" or "missing", hookStatus.preclick and "OK" or "not yet (opens with the mailbox)"))
	for _, b in ipairs(Data.Ready() and state().boxes or {}) do
		if b.owedTo then
			local l = Ledger.PurseLoanTo(state(), b.id)
			table.insert(out, string.format("  %s: saved %s, still owed %s, debt %s", b.name,
				Compat.FormatMoneyPlain(b.balance), Compat.FormatMoneyPlain(b.goal), Compat.FormatMoneyPlain(l and l.owed or 0)))
		end
	end
	return out
end

local hookedFrames = false
local function hookFrames()
	local btn = G("SendMailMailButton")
	if btn and btn.HookScript and not hookStatus.preclick then
		btn:HookScript("PreClick", function() Compat.Try("mail loans preclick", readForm) end)
		btn:HookScript("OnMouseDown", function() Compat.Try("mail loans preclick", readForm) end)
		hookStatus.preclick = true
	end
	if hookedFrames then return end
	local any = false
	for _, n in ipairs({ "InboxFrame", "SendMailFrame", "OpenMailFrame" }) do
		local f = G(n)
		if f and f.HookScript then
			f:HookScript("OnShow", function() C_Timer.After(0, function() Compat.Try("mail loans ui", MailLoans.UpdateUI) end) end)
			if n == "OpenMailFrame" then
				f:HookScript("OnHide", function() Compat.Try("mail loans ui", MailLoans.UpdateUI) end)
			end
			any = true
		end
	end
	hookedFrames = any
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e)
	if e == "MAIL_SHOW" then
		hookFrames()
		C_Timer.After(0.05, function() Compat.Try("mail loans ui", MailLoans.UpdateUI) end)
	elseif e == "MAIL_CLOSED" then
		loanMode = false
		oneShot = nil
		if panel then panel:Hide() end
	elseif e == "MAIL_INBOX_UPDATE" then
		Compat.Try("mail loans ui", MailLoans.UpdateUI)
	elseif e == "MAIL_SEND_SUCCESS" then
		local s = sending
		sending = nil
		formCache.price, formCache.money = 0, 0
		-- A moment later, so the gold has left (and Pay from has charged the box).
		C_Timer.After(1, function()
			Compat.Try("mail loans send", commitSend, s)
			Compat.Try("mail loans ui", MailLoans.UpdateUI)
		end)
	elseif e == "MAIL_FAILED" then
		sending = nil
		formCache.price, formCache.money = 0, 0
	end
end)
