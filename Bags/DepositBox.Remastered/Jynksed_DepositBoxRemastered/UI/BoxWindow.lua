--[[
	DepositBox Remastered - UI/BoxWindow.lua

	The Deposit Box window:
		Purse
		Deposit Box, then every box
		Total Savings (Deposit Box + boxes)   Total Gold (Purse + Total Savings)
		Transfer:  From [..]  To [..]  amount  [Transfer]
		Pay from:  [..]   (until the shop/service window closes)
	Built entirely in Lua with Blizzard templates (no XML).
	"From"/"To"/"Pay from" are cycle buttons: left-click next, right-click back.
]]

local addonName, ns = ...

local UI = {}
ns.UI = UI

local Compat = ns.Compat
local Data = ns.Data
local Tracker = ns.Tracker

local FRAME_NAME = "DepositBoxRemasteredFrame"
local WIDTH = 430
local ROW_H = 18

local frame
local boxRows = {}
local fromChoice, toChoice, payChoice = "deposit", "purse", "purse"
local debtTo -- 0.9.14: box (or "deposit") a new debt is owed to
local loanRows = {}

local ERRORS = {
	zero = "Enter an amount first.",
	same = "From and To are the same.",
	short = "There isn't that much gold there.",
	no_box = "That box no longer exists.",
	no_amount = "Enter an amount first.",
	not_ready = "DepositBox isn't ready yet.",
	split_to_purse = "\"All by %\" can only go to your Purse.",
	same = "Pick two different places to borrow between.",
	split_borrow = "Borrowing needs one place on each side.",
}

-- ---------------------------------------------------------------------------
-- Choice lists for the cycle buttons
-- ---------------------------------------------------------------------------
local function places(includeSplit, includePurse)
	local list = {}
	if includePurse then table.insert(list, "purse") end
	for _, b in ipairs(Tracker.GetBoxes()) do table.insert(list, b.id) end
	table.insert(list, "deposit") -- Savings (or Deposit Box with no boxes) last
	if includeSplit then table.insert(list, "split") end
	return list
end

local function cycle(list, current, step)
	local idx = 1
	for i, v in ipairs(list) do if v == current then idx = i break end end
	idx = idx + step
	if idx > #list then idx = 1 elseif idx < 1 then idx = #list end
	return list[idx]
end

local function valid(list, v)
	for _, x in ipairs(list) do if x == v then return true end end
	return false
end

local function makeCycleButton(parent, width, onChange)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(self, button)
		onChange(button == "RightButton" and -1 or 1)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
	end)
	return b
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
--[[
	A balance row. With "Show percentages" on, everything sits in invisible
	columns (0.7.5):
		[pct]  Name        : value   (goal%)  [goal]
	pct is right-aligned per level, names start together, colons line up,
	values start together, goal parts line up. Off: Name ... value (right).
]]
local COL = {
	pctRight = { [0] = 52, [1] = 82 }, -- right edge of the % column per level
	name = { [0] = 58, [1] = 88 },
	colon = 196, value = 206, gpct = 300, gval = 352,
}
local GREY = "|cff8c8c8c"

local function makeRow(parent, labelFont, valueFont)
	local row = {}
	row.pct = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.pct:SetJustifyH("RIGHT")
	row.label = parent:CreateFontString(nil, "OVERLAY", labelFont or "GameFontNormal")
	row.colon = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.colon:SetText(":")
	row.value = parent:CreateFontString(nil, "OVERLAY", valueFont or "GameFontHighlight")
	row.gpct = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.gval = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	-- invisible hover area for tooltips
	row.hover = CreateFrame("Frame", nil, parent)
	row.hover:SetHeight(16)
	row.hover:EnableMouse(true)
	row.hover:SetScript("OnEnter", function(self)
		if not row.tip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		for i, line in ipairs(row.tip) do
			if i == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 1, 1, 1, true) end
		end
		GameTooltip:Show()
	end)
	row.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

	function row:Place(y, level, showPct)
		level = level or 0
		for _, fs in ipairs({ self.pct, self.label, self.colon, self.value, self.gpct, self.gval }) do fs:ClearAllPoints() end
		if showPct then
			self.pct:SetPoint("TOPRIGHT", parent, "TOPLEFT", COL.pctRight[level], y)
			self.label:SetPoint("TOPLEFT", parent, "TOPLEFT", COL.name[level], y)
			self.colon:SetPoint("TOPLEFT", parent, "TOPLEFT", COL.colon, y)
			self.value:SetPoint("TOPLEFT", parent, "TOPLEFT", COL.value, y)
			self.value:SetJustifyH("LEFT")
			self.gpct:SetPoint("TOPLEFT", parent, "TOPLEFT", COL.gpct, y)
			self.gval:SetPoint("TOPLEFT", parent, "TOPLEFT", COL.gval, y)
			self.pct:Show(); self.colon:Show(); self.gpct:Show(); self.gval:Show()
		else
			self.label:SetPoint("TOPLEFT", parent, "TOPLEFT", 20 + level * 14, y)
			self.value:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -22, y)
			self.value:SetJustifyH("RIGHT")
			self.pct:Hide(); self.colon:Hide(); self.gpct:Hide(); self.gval:Hide()
		end
		self.label:Show(); self.value:Show()
		self.hover:ClearAllPoints()
		self.hover:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, y + 2)
		self.hover:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, y + 2)
		self.hover:Show()
	end
	function row:Hide()
		for _, w in ipairs({ self.pct, self.label, self.colon, self.value, self.gpct, self.gval, self.hover }) do w:Hide() end
	end
	return row
end

-- Goal colour: red -> orange -> yellow -> yellow-green -> green, blended.
local STOPS = {
	{ 0.00, 1.00, 0.15, 0.15 },
	{ 0.25, 1.00, 0.55, 0.10 },
	{ 0.50, 1.00, 0.90, 0.10 },
	{ 0.75, 0.60, 0.90, 0.20 },
	{ 1.00, 0.20, 1.00, 0.20 },
}
local function goalColour(frac)
	if frac <= 0 then frac = 0 elseif frac >= 1 then frac = 1 end
	for i = 2, #STOPS do
		local a, b = STOPS[i - 1], STOPS[i]
		if frac <= b[1] then
			local t = (frac - a[1]) / (b[1] - a[1])
			local r = a[2] + (b[2] - a[2]) * t
			local g = a[3] + (b[3] - a[3]) * t
			local bl = a[4] + (b[4] - a[4]) * t
			return string.format("|cff%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(bl * 255))
		end
	end
	return "|cff33ff33"
end
UI.GoalColour = goalColour -- for tests
UI.BoxRows = boxRows -- for tests
UI.LoanRows = loanRows -- for tests

-- Short money text for the [goal] column: "5g", "12g 50s", "40s".
local function short(c)
	c = math.floor(c or 0)
	local g, sv, k = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
	local parts = {}
	if g > 0 then table.insert(parts, g .. "g") end
	if sv > 0 then table.insert(parts, sv .. "s") end
	if k > 0 or #parts == 0 then table.insert(parts, k .. "c") end
	return table.concat(parts, " ")
end

local function showPct()
	return Data.GetSetting("showPercentages") ~= false
end

-- Goal progress bar shown under a box that has a goal.
local function makeGoalBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetHeight(9)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.95, 0.75, 0.1)
	bar:SetMinMaxValues(0, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.5)
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("RIGHT", bar, "RIGHT", 0, 9)
	bar.text:SetTextColor(0.8, 0.8, 0.8)
	function bar:Place(y)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", parent, "TOPLEFT", 34, y)
		self:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -22, y)
		self:Show()
	end
	return bar
end

local goalBars = {}

local function makeLine(parent)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetColorTexture(1, 0.82, 0, 0.25)
	t:SetHeight(1)
	function t:Place(y)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, y)
		self:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -18, y)
	end
	return t
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------
local function doTransfer()
	local amount = MoneyInputFrame_GetCopper(frame.moneyInput) or 0
	local asLoan = Data.GetSetting("asLoan")
	local ok, err
	if asLoan then
		ok, err = Tracker.TransferAsLoan(fromChoice, toChoice, amount)
	else
		ok, err = Tracker.Transfer(fromChoice, toChoice, amount)
	end
	if ok and asLoan then
		Compat.Print(string.format("%s borrowed %s from %s. It's paid back from your income.",
			Tracker.SourceName(toChoice), Compat.FormatMoneyPlain(amount),
			fromChoice == "split" and "every box (by %)" or Tracker.SourceName(fromChoice)))
	end
	if ok then
		MoneyInputFrame_ResetMoney(frame.moneyInput)
		MoneyInputFrame_ClearFocus(frame.moneyInput)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
	else
		Compat.ShowError(ERRORS[err] or tostring(err))
	end
end


-- One row of the Loans list: text + an X that cancels (click twice).
-- One Loans row (0.9.5): same columns / colours as the boxes, plus an X
-- that forgives the loan (click twice).
local function makeLoanRow()
	local row = makeRow(frame, "GameFontNormal", "GameFontHighlight")
	row.x = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	row.x:SetSize(20, 18)
	row.x:SetText("|cffff4040X|r")
	row.x:SetFrameLevel((row.hover:GetFrameLevel() or 1) + 5)
	local armed = 0
	row.x:SetScript("OnClick", function(self)
		if GetTime() > armed then
			armed = GetTime() + 5
			self:SetText("|cffffff00?|r")
			C_Timer.After(5, function() if GetTime() >= armed then self:SetText("|cffff4040X|r") end end)
			return
		end
		armed = 0
		self:SetText("|cffff4040X|r")
		local l = row.loan
		if l then
			Tracker.CancelLoan(l.id)
			Compat.Print(string.format("Forgave %s's loan from %s: %s written off.",
				Tracker.SourceName(l.borrower), Tracker.SourceName(l.lender), Compat.FormatMoneyPlain(l.owed)))
		end
	end)
	row.x:SetScript("OnEnter", function(self)
		local l = row.loan
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Forgive loan")
		if l then
			GameTooltip:AddLine(string.format("Writes off the rest of what %s owes %s (%s). The gold stays where it is.",
				Tracker.SourceName(l.borrower), Tracker.SourceName(l.lender), Compat.FormatMoneyPlain(l.owed)), 1, 1, 1, true)
		end
		GameTooltip:AddLine("Click twice.", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	row.x:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local baseHide = row.Hide
	function row:Hide() baseHide(self); self.x:Hide() end
	return row
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------
local function savePosition(self)
	local point, _, relPoint, x, y = self:GetPoint(1)
	if Data.Ready() then
		Data.char.ui.point, Data.char.ui.relPoint, Data.char.ui.x, Data.char.ui.y = point, relPoint, x, y
	end
end

local function restorePosition(self)
	self:ClearAllPoints()
	local ui = Data.Ready() and Data.char.ui
	if ui and ui.point then
		self:SetPoint(ui.point, UIParent, ui.relPoint or ui.point, ui.x or 0, ui.y or 0)
	else
		self:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	end
end

local function build()
	frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(WIDTH, 300)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition(self)
	end)
	frame:SetScript("OnShow", function() UI.Refresh() end)
	frame:Hide()
	tinsert(UISpecialFrames, FRAME_NAME)

	if frame.TitleText then frame.TitleText:SetText("DepositBox Remastered") end

	frame.purseRow = makeRow(frame, "GameFontNormalLarge", "GameFontHighlightLarge")
	frame.purseRow.label:SetText("Purse")
	frame.line1 = makeLine(frame)
	frame.depositRow = makeRow(frame)
	frame.depositRow.label:SetText("Deposit Box")
	frame.line2 = makeLine(frame)
	-- The base pot, shown last under your boxes as "Savings" (only when you have boxes).
	frame.savingsRow = makeRow(frame, "GameFontNormal", "GameFontHighlight")
	frame.savingsRow.label:SetText("Savings")
	-- Brush (0.9.1): share Savings out. Single clicks, no confirmation.
	do
		local brush = CreateFrame("Button", nil, frame)
		brush:SetSize(16, 16)
		brush:SetNormalTexture(655994)
		brush:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		brush:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		-- Which box a right-click / Alt+right-click would pick (same rule as the ledger).
		local function goalTarget(highest)
			local t
			for _, b in ipairs(Tracker.GetBoxes()) do
				if b.goal > 0 and b.balance < b.goal then
					if not t or (highest and b.goal > t.goal) or (not highest and b.goal < t.goal) then t = b end
				end
			end
			return t
		end
		brush:SetScript("OnEnter", function(self)
			local tax = Data.GetTaxPercent()
			local low, high = goalTarget(false), goalTarget(true)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddDoubleLine("Share out Savings", Compat.FormatMoney(Tracker.GetDeposit()), 1, 0.82, 0, 1, 1, 1)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(string.format("|cff00ff00Click:|r like new income - %d%% to your Purse, %d%% split between the boxes by their %%.",
				100 - tax, tax), 1, 1, 1, true)
			GameTooltip:AddLine("|cff00ff00Alt+click:|r all of Savings split between the boxes by their %.", 1, 1, 1, true)
			GameTooltip:AddLine("|cff00ff00Right-click:|r all of Savings into the box with the lowest goal ("
				.. (low and low.name or "none - no box with a goal has room") .. ").", 1, 1, 1, true)
			GameTooltip:AddLine("|cff00ff00Alt+right-click:|r all of Savings into the box with the highest goal ("
				.. (high and high.name or "none - no box with a goal has room") .. ").", 1, 1, 1, true)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Past a goal, that box's \"When the goal is reached\" setting decides where the rest goes.", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		brush:SetScript("OnLeave", function() GameTooltip:Hide() end)
		brush:SetScript("OnClick", function(_, button)
			local alt = IsAltKeyDown()
			local mode
			if button == "RightButton" then mode = alt and "highest" or "lowest"
			else mode = alt and "tax" or "income" end
			local moved = Tracker.DistributeSavings(mode)
			local parts = {}
			if (moved.purse or 0) > 0 then table.insert(parts, "Purse " .. Compat.FormatMoneyPlain(moved.purse)) end
			for _, b in ipairs(Tracker.GetBoxes()) do
				if moved[b.id] then table.insert(parts, b.name .. " " .. Compat.FormatMoneyPlain(moved[b.id])) end
			end
			if #parts == 0 then
				Compat.Print("Nothing to share out (Savings is empty, or no box can take it).")
			else
				Compat.Print("Savings shared out: " .. table.concat(parts, ", ") .. ".")
			end
		end)
		brush:Hide()
		frame.brush = brush
	end
	frame.goldRow = makeRow(frame)
	frame.goldRow.label:SetText("Total Gold")
	frame.goldRow.value:SetTextColor(0.75, 0.75, 0.75)
	frame.line3 = makeLine(frame)

	-- Transfer controls
	frame.transferLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.transferLabel:SetText("Transfer")

	frame.fromLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.fromLabel:SetText("From")
	frame.fromBtn = makeCycleButton(frame, 130, function(step)
		fromChoice = cycle(places(true, true), fromChoice, step)
		if fromChoice == "split" then toChoice = "purse" end
		UI.Refresh()
	end)
	frame.toLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.toLabel:SetText("To")
	frame.toBtn = makeCycleButton(frame, 130, function(step)
		toChoice = cycle(places(false, true), toChoice, step)
		UI.Refresh()
	end)

	frame.moneyInput = CreateFrame("Frame", FRAME_NAME .. "MoneyInput", frame, "MoneyInputFrameTemplate")

	frame.goBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.goBtn:SetSize(90, 22)
	frame.goBtn:SetText("Transfer")
	frame.goBtn:SetScript("OnClick", doTransfer)

	-- "as loan" (0.9.4): Transfer and Pay from are recorded as loans.
	frame.asLoan = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	frame.asLoan:SetSize(22, 22)
	frame.asLoan.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.asLoan.label:SetPoint("LEFT", frame.asLoan, "RIGHT", 2, 1)
	frame.asLoan.label:SetText("as loan")
	frame.asLoan:SetScript("OnClick", function(self)
		Data.SetSetting("asLoan", self:GetChecked() and true or false)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
		UI.Refresh()
	end)
	frame.loansLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.loansLabel:SetText("Loans")
	frame.lineLoans = makeLine(frame)
	local function tip(w, title, text)
		w:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(title)
			GameTooltip:AddLine(text, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		w:HookScript("OnLeave", function() GameTooltip:Hide() end)
	end
	tip(frame.fromBtn, "From", "Where the gold comes from. Click to change, right-click to go back.\n\"All by %\" takes the amount from the whole Deposit Box, from each box in proportion to its %.")
	tip(frame.toBtn, "To", "Where the gold goes. Click to change, right-click to go back.")
	tip(frame.asLoan, "as loan", "Ticked: a Transfer is recorded as a loan (To borrowed it from From), and anything you buy while paying from a box is a loan the Purse owes that box. Part of every income's tax pays loans back (set in Options > Loans). More borrowing between the same two places adds to that loan. Stays ticked until you untick it.")
	tip(frame.goBtn, "Transfer", "Moves the amount from From to To. Gold never really moves - only what DepositBox counts as purse or savings changes.")

	-- Debt (0.9.14): Debt [g][s][c] owed to [box] [Add debt]
	frame.debtLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.debtLabel:SetText("Debt")
	frame.debtToLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	frame.debtToLabel:SetText("owed to")
	frame.debtBtn = makeCycleButton(frame, 150, function(step)
		debtTo = cycle(places(false, false), debtTo, step)
		UI.Refresh()
	end)
	frame.debtInput = CreateFrame("Frame", FRAME_NAME .. "DebtInput", frame, "MoneyInputFrameTemplate")
	frame.debtGo = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.debtGo:SetSize(90, 22)
	frame.debtGo:SetText("Add debt")
	frame.debtGo:SetScript("OnClick", function()
		local amount = MoneyInputFrame_GetCopper(frame.debtInput) or 0
		if amount <= 0 then Compat.ShowError("Enter an amount first.") return end
		local ok, err = Tracker.AddDebt(debtTo, amount)
		if ok then
			Compat.Print(string.format("Debt added: Purse owes %s %s. It's paid back from your income.",
				Tracker.SourceName(debtTo), Compat.FormatMoneyPlain(amount)))
			MoneyInputFrame_ResetMoney(frame.debtInput)
			MoneyInputFrame_ClearFocus(frame.debtInput)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
		else
			Compat.ShowError(ERRORS[err] or tostring(err))
		end
	end)
	tip(frame.debtBtn, "Owed to", "The box (or Savings) the debt is paid back to. Click to change, right-click to go back.")
	tip(frame.debtGo, "Add debt", "Records that your Purse owes this box the amount - no gold moves. It's paid back from your income's tax like a loan (Options > Loans), and shows in the Loans list. Handy for gold you've sent to an alt or spent outside DepositBox. Adds to any loan the Purse already owes that box.")

	-- Pay from
	frame.payLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.payLabel:SetText("Pay from")
	frame.payBtn = makeCycleButton(frame, 150, function(step)
		local cur = Tracker.GetPayFrom() or "purse"
		local nextChoice = cycle(places(false, true), cur, step)
		Tracker.SetPayFrom(nextChoice)
	end)
	frame.payBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Pay from a box")
		GameTooltip:AddLine("Purchases come out of the chosen box first, then your purse. Goes back to Purse when you close the shop window. Every shop window also has its own Pay from dropdown.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame.payBtn:SetScript("OnLeave", GameTooltip_Hide)

	frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	frame.footer:SetTextColor(0.75, 0.75, 0.75)

	frame.statsBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.statsBtn:SetSize(60, 20)
	frame.statsBtn:SetText("Stats")
	frame.statsBtn:SetScript("OnClick", function() if ns.Stats then ns.Stats.Toggle() end end)

	frame.optionsBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.optionsBtn:SetSize(70, 20)
	frame.optionsBtn:SetText("Options")
	frame.optionsBtn:SetScript("OnClick", function() if ns.Options then ns.Options.Open() end end)

	restorePosition(frame)
end

-- Lay everything out for the current number of boxes.
local function layout()
	local boxes = Tracker.GetBoxes()
	local y = -34
	local sp = showPct()
	frame.purseRow:Place(y, 0, sp); y = y - 26
	frame.line1:Place(y + 6)
	frame.depositRow:Place(y, 0, sp); y = y - ROW_H

	for i, b in ipairs(boxes) do
		local row = boxRows[i]
		if not row then
			row = makeRow(frame, "GameFontNormal", "GameFontHighlight")
			boxRows[i] = row
		end
		row:Place(y, 1, sp)
		y = y - ROW_H
	end
	for i = #boxes + 1, #boxRows do boxRows[i]:Hide() end
	for _, bar in ipairs(goalBars) do bar:Hide() end

	if #boxes > 0 then
		frame.savingsRow:Place(y, 1, sp)
		frame.brush:ClearAllPoints()
		frame.brush:SetPoint("LEFT", frame.savingsRow.label, "RIGHT", 6, 0)
		-- Sit above the row's invisible hover area so the mouse reaches it.
		frame.brush:SetFrameLevel((frame.savingsRow.hover:GetFrameLevel() or 1) + 5)
		frame.brush:Show()
		y = y - ROW_H
	else
		frame.savingsRow:Hide()
		frame.brush:Hide()
	end

	y = y - 6
	frame.line2:Place(y + 3)
	frame.goldRow:Place(y, 0, sp); y = y - 24
	frame.line3:Place(y + 8)

	-- Loans section (only while a loan is active), styled like the boxes
	local loans = Tracker.GetLoans()
	for i = #loanRows + 1, #loans do loanRows[i] = makeLoanRow() end
	if #loans > 0 then
		frame.loansLabel:ClearAllPoints()
		frame.loansLabel:SetPoint("TOPLEFT", 20, y); frame.loansLabel:Show(); y = y - 22
	else
		frame.loansLabel:Hide()
	end
	for i, row in ipairs(loanRows) do
		if loans[i] then
			-- Top level, like Purse / Deposit Box (0.9.7): X where their %
			-- sits (left edge), name where their names start.
			row:Place(y, 0, true)
			row.label:SetWidth(COL.colon - COL.name[0] - 4)
			row.label:SetJustifyH("LEFT")
			if row.label.SetWordWrap then row.label:SetWordWrap(false) end
			row.x:ClearAllPoints(); row.x:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, y + 2)
			row.x:Show()
			y = y - ROW_H
		else
			row:Hide()
		end
	end
	if #loans > 0 then
		y = y - 4
		frame.lineLoans:Place(y + 3); frame.lineLoans:Show()
		y = y - 10
	else
		frame.lineLoans:Hide()
	end

	frame.transferLabel:ClearAllPoints()
	frame.transferLabel:SetPoint("TOPLEFT", 20, y); y = y - 20
	frame.fromLabel:ClearAllPoints()
	frame.fromLabel:SetPoint("TOPLEFT", 22, y - 4)
	frame.fromBtn:ClearAllPoints()
	frame.fromBtn:SetPoint("TOPLEFT", 54, y)
	frame.toLabel:ClearAllPoints()
	frame.toLabel:SetPoint("TOPLEFT", 192, y - 4)
	frame.toBtn:ClearAllPoints()
	frame.toBtn:SetPoint("TOPLEFT", 210, y); y = y - 28
	-- one row: [ ] as loan  [g][s][c]  [Transfer]
	frame.asLoan:ClearAllPoints()
	frame.asLoan:SetPoint("TOPLEFT", 20, y + 1)
	frame.moneyInput:ClearAllPoints()
	frame.moneyInput:SetPoint("TOPLEFT", 98, y - 2)
	frame.goBtn:ClearAllPoints()
	frame.goBtn:SetPoint("TOPRIGHT", -20, y); y = y - 32

	-- Debt: label + owed to [box], then [g][s][c] [Add debt]
	frame.debtLabel:ClearAllPoints()
	frame.debtLabel:SetPoint("TOPLEFT", 20, y - 4)
	frame.debtToLabel:ClearAllPoints()
	frame.debtToLabel:SetPoint("TOPLEFT", 98, y - 6)
	frame.debtBtn:ClearAllPoints()
	frame.debtBtn:SetPoint("TOPLEFT", 150, y); y = y - 28
	frame.debtInput:ClearAllPoints()
	frame.debtInput:SetPoint("TOPLEFT", 98, y - 2)
	frame.debtGo:ClearAllPoints()
	frame.debtGo:SetPoint("TOPRIGHT", -20, y); y = y - 32

	frame.payLabel:ClearAllPoints()
	frame.payLabel:SetPoint("TOPLEFT", 20, y - 4)
	frame.payBtn:ClearAllPoints()
	frame.payBtn:SetPoint("TOPLEFT", 92, y); y = y - 30

	frame.footer:ClearAllPoints()
	frame.footer:SetPoint("BOTTOMLEFT", 20, 14)
	frame.optionsBtn:ClearAllPoints()
	frame.optionsBtn:SetPoint("BOTTOMRIGHT", -18, 10)
	frame.statsBtn:ClearAllPoints()
	frame.statsBtn:SetPoint("RIGHT", frame.optionsBtn, "LEFT", -4, 0)

	frame:SetHeight(-y + 40)
end

function UI.Refresh()
	if not frame or not frame:IsShown() then return end
	if not Data.Ready() then return end

	layout()

	local state = Data.char.ledger
	local tax = Data.GetTaxPercent()
	local sp = showPct()
	local function pctText(n) return sp and (GREY .. tostring(n) .. "%|r") or "" end

	frame.purseRow.pct:SetText(pctText(100 - tax))
	frame.purseRow.label:SetText("Purse")
	frame.purseRow.value:SetText(Compat.FormatMoney(Tracker.GetPurse()))
	frame.purseRow.gpct:SetText(""); frame.purseRow.gval:SetText("")
	frame.purseRow.tip = { "Purse", string.format("You keep %s%% of all income; %s%% goes into the Deposit Box.", tostring(100 - tax), tostring(tax)) }

	frame.depositRow.pct:SetText(pctText(tax))
	frame.depositRow.label:SetText("Deposit Box")
	frame.depositRow.value:SetText(Compat.FormatMoney(Tracker.GetTotalSavings()))
	frame.depositRow.gpct:SetText(""); frame.depositRow.gval:SetText("")
	frame.depositRow.tip = { "Deposit Box", string.format("%s%% of all income is taxed into it.", tostring(tax)) }

	for i, b in ipairs(Tracker.GetBoxes()) do
		local row = boxRows[i]
		-- "All" boxes (0.8.9): the active one shows "all", others are dimmed.
		local active = ns.Ledger.ActiveTakeAll(Data.char.ledger)
		if not sp then
			row.pct:SetText("")
		elseif active and active.id == b.id then
			row.pct:SetText("|cffffd100all|r")
		elseif active then
			row.pct:SetText("|cff505050" .. tostring(b.split) .. "%|r")
		elseif b.takeAll then
			row.pct:SetText(pctText(b.split)) -- full: back to its %
		else
			row.pct:SetText(pctText(b.split))
		end
		row.label:SetText(b.name)
		row.value:SetText(Compat.FormatMoney(b.balance))
		if sp and b.goal and b.goal > 0 then
			local frac = b.balance / b.goal
			local txt = frac >= 1 and "(full)" or string.format("(%d%%)", math.floor(frac * 100))
			row.gpct:SetText(goalColour(frac) .. txt .. "|r")
			row.gval:SetText(GREY .. "[" .. short(b.goal) .. "]|r")
		else
			row.gpct:SetText(""); row.gval:SetText("")
		end
		if b.goal and b.goal > 0 then
			row.tip = { b.name, string.format("%s of %s goal (%d%%). Takes %s%% of the tax.",
				Compat.FormatMoneyPlain(b.balance), Compat.FormatMoneyPlain(b.goal),
				math.floor(math.min(1, b.balance / b.goal) * 100), tostring(b.split)) }
		else
			row.tip = { b.name, string.format("Takes %s%% of the tax. No goal.", tostring(b.split)) }
		end
	end

	if sp and ns.Ledger.ActiveTakeAll(state) then
		frame.savingsRow.pct:SetText("|cff505050" .. tostring(ns.Ledger.DepositSplit(state)) .. "%|r")
	else
		frame.savingsRow.pct:SetText(pctText(ns.Ledger.DepositSplit(state)))
	end
	frame.savingsRow.label:SetText("Savings")
	frame.savingsRow.value:SetText(Compat.FormatMoney(Tracker.GetDeposit()))
	frame.savingsRow.gpct:SetText(""); frame.savingsRow.gval:SetText("")
	frame.savingsRow.tip = { "Savings", "Takes whatever share of the tax your boxes don't, and any overflow.\nUse the brush next to it to share Savings out (hover the brush for what each click does)." }

	frame.goldRow.pct:SetText("")
	frame.goldRow.label:SetText("Total Gold")
	frame.goldRow.value:SetText(Compat.FormatMoney(Compat.GetMoney()))
	frame.goldRow.gpct:SetText(""); frame.goldRow.gval:SetText("")
	frame.goldRow.tip = { "Total Gold", "Your real gold: Purse + Deposit Box." }

	-- Keep choices valid if boxes were deleted.
	if not valid(places(true, true), fromChoice) then fromChoice = "deposit" end
	if not valid(places(false, true), toChoice) then toChoice = "purse" end
	if fromChoice == "split" then toChoice = "purse" end
	-- Short label so it fits the button (0.8.3); the tooltip explains it.
	frame.fromBtn:SetText(fromChoice == "split" and "All by %" or Tracker.SourceName(fromChoice))
	frame.toBtn:SetText(Tracker.SourceName(toChoice))

	-- Borrow / loans (0.9.3)
	local asLoan = Data.GetSetting("asLoan") and true or false
	frame.asLoan:SetChecked(asLoan)
	frame.goBtn:SetText(asLoan and "|cffffd100Loan|r" or "Transfer")
	local loans = Tracker.GetLoans()
	local repay = Data.GetSetting("loanRepay") or 20
	for i, l in ipairs(loans) do
		local row = loanRows[i]
		if row then
			row.loan = l
			local paid = l.amount > 0 and (l.amount - l.owed) / l.amount or 0
			row.pct:SetText("")
			row.label:SetText(Tracker.SourceName(l.borrower) .. " |cffbbbbbbowes|r " .. Tracker.SourceName(l.lender))
			row.value:SetText(Compat.FormatMoney(l.owed))
			row.gpct:SetText(goalColour(paid) .. string.format("(%d%%)", math.floor(paid * 100)) .. "|r")
			row.gval:SetText(GREY .. "[" .. short(l.amount) .. "]|r")
			local modeText = ({ split = "shared by the lenders' %", order = "one loan at a time, in box order", even = "shared evenly" })[Data.GetSetting("loanRepayMode") or "split"] or ""
			local first = ""
			if type(l.lender) == "number" then
				local lb = ns.Ledger.FindBox(Data.char.ledger, l.lender)
				if lb and lb.repayFirst then first = "\n|cff40ff40" .. lb.name .. " is set to be repaid first.|r" end
			end
			row.tip = { "Loan", string.format("%s borrowed %s from %s; %s paid back so far.\nRepaid from %d%% of every income's tax, %s (Options > Loans).%s",
				Tracker.SourceName(l.borrower), Compat.FormatMoneyPlain(l.amount), Tracker.SourceName(l.lender),
				Compat.FormatMoneyPlain(l.amount - l.owed), repay, modeText, first) }
		end
	end

	local debtList = places(false, false)
	if not valid(debtList, debtTo) then debtTo = debtList[1] end
	frame.debtBtn:SetText(Tracker.SourceName(debtTo))

	local pay = Tracker.GetPayFrom()
	frame.payBtn:SetText(pay and ("|cff40ff40" .. Tracker.SourceName(pay)
		.. (Data.GetSetting("asLoan") and " |cffffd100(loan)|r" or "") .. "|r") or "Purse")

	local today = Data.SumStats(1)
	frame.footer:SetText(string.format("Today: taxed %s  |  blocked %d",
		Compat.FormatMoneyPlain(today.taxed or 0), today.blockedCount or 0))
end

function UI.Toggle()
	if not Data.Ready() then
		Compat.Print("Not ready yet - try again in a moment.")
		return
	end
	if not frame then build() end
	if frame:IsShown() then frame:Hide() else frame:Show() end
end

function DepositBoxRemastered_Toggle()
	UI.Toggle()
end

BINDING_HEADER_DEPOSITBOXREMASTERED = "DepositBox Remastered"
BINDING_NAME_DEPOSITBOXREMASTERED_TOGGLE = "Open / close Deposit Box"
