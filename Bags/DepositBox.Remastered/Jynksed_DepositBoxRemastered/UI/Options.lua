--[[
	DepositBox Remastered - UI/Options.lua

	Options panel in Esc > Options > AddOns > DepositBox Remastered
	(also: right-click the minimap icon, /dbox options, or the window's
	Options button). Settings are per character.

		Tax on income
		Tax exclusions (both off by default: normally ALL income is taxed)
		Boxes: name, split %, order, delete, add
		Minimap icon
		Emergency gate switches
]]

local addonName, ns = ...

local Options = {}
ns.Options = Options

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger
local Tracker = ns.Tracker

local panel, category
local boxRows = {}
local gateChecks = {}
local MAX_BOX_ROWS = 12

-- This character's ledger, or nil before the character has loaded. The
-- options panel is built at addon load (before login), and Blizzard's
-- dropdowns ask their getters straight away, so every getter/setter must
-- cope with "not loaded yet".
local function ledger()
	return Data.char and Data.char.ledger or nil
end

local function changed()
	if Tracker.AfterChange then Tracker.AfterChange() end
end

local function header(parent, text, y)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	fs:SetPoint("TOPLEFT", 16, y)
	fs:SetText(text)
	return fs
end

--[[
	Section panel: a dark inset with a thin gold border and a title band,
	drawn as textures on the scroll content (BACKGROUND/BORDER layers, so all
	widgets sit on top). place(top, bottom) sizes it to a y range.
]]
local boxes = {}
local function sectionBox(parent, red)
	local b = {}
	local r, g, bl = 1, 0.82, 0
	if red then r, g, bl = 0.9, 0.25, 0.2 end
	b.bg = parent:CreateTexture(nil, "BACKGROUND")
	b.bg:SetColorTexture(0, 0, 0, 0.35)
	b.band = parent:CreateTexture(nil, "BORDER")
	b.band:SetColorTexture(r, g, bl, red and 0.18 or 0.12)
	b.edges = {}
	for i = 1, 4 do
		local t = parent:CreateTexture(nil, "BORDER")
		t:SetColorTexture(r, g, bl, 0.45)
		b.edges[i] = t
	end
	function b:Place(top, bottom)
		local h = top - bottom
		self.bg:ClearAllPoints()
		self.bg:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, top)
		self.bg:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, top)
		self.bg:SetHeight(h)
		self.band:ClearAllPoints()
		self.band:SetPoint("TOPLEFT", self.bg, "TOPLEFT", 1, -1)
		self.band:SetPoint("TOPRIGHT", self.bg, "TOPRIGHT", -1, -1)
		self.band:SetHeight(26)
		local e = self.edges
		e[1]:ClearAllPoints(); e[1]:SetPoint("TOPLEFT", self.bg); e[1]:SetPoint("TOPRIGHT", self.bg); e[1]:SetHeight(1)
		e[2]:ClearAllPoints(); e[2]:SetPoint("BOTTOMLEFT", self.bg); e[2]:SetPoint("BOTTOMRIGHT", self.bg); e[2]:SetHeight(1)
		e[3]:ClearAllPoints(); e[3]:SetPoint("TOPLEFT", self.bg); e[3]:SetPoint("BOTTOMLEFT", self.bg); e[3]:SetWidth(1)
		e[4]:ClearAllPoints(); e[4]:SetPoint("TOPRIGHT", self.bg); e[4]:SetPoint("BOTTOMRIGHT", self.bg); e[4]:SetWidth(1)
	end
	table.insert(boxes, b)
	return b
end

local function note(parent, text, x, y, width)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetWidth(width or 560)
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	return fs
end

local function checkbox(parent, x, y, text, onClick)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	cb:SetPoint("TOPLEFT", x, y)
	local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
	label:SetText(text)
	cb.label = label
	cb:SetScript("OnClick", function(self)
		onClick(self:GetChecked() and true or false)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
	end)
	return cb
end

local function editBox(parent, width, maxLetters)
	local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	eb:SetSize(width, 20)
	eb:SetAutoFocus(false)
	if maxLetters then eb:SetMaxLetters(maxLetters) end
	eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); Options.Refresh() end)
	return eb
end

local function smallButton(parent, text, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width or 24, 20)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end


-- Hover help on any widget (title + wrapped text).
local function addTip(widget, title, text)
	if not widget or not widget.HookScript then return end
	widget:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(title)
		GameTooltip:AddLine(text, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
Options.AddTip = addTip

-- Dropdown (Blizzard's modern menu) with a click-to-cycle fallback.
-- tips (optional): { [value] = "explanation" } shown when hovering a choice.
local function choiceWidget(parent, width, values, names, get, set, tips)
	local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if ok and dd and dd.SetupMenu then
		dd:SetWidth(width)
		dd:SetupMenu(function(_, root)
			local vals = type(values) == "function" and values() or values
			for _, v in ipairs(vals) do
				local r = root:CreateRadio(names[v], function(x) return get() == x end, function(x) set(x) end, v)
				local tip = tips and tips[v]
				if tip and r then
					if r.SetTooltip then
						r:SetTooltip(function(tooltip)
							GameTooltip_SetTitle(tooltip, names[v])
							GameTooltip_AddNormalLine(tooltip, tip, true)
						end)
					end
				end
			end
		end)
		function dd:RefreshChoice() if self.GenerateMenu then self:GenerateMenu() end end
		return dd
	end
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(_, button)
		local vals = type(values) == "function" and values() or values
		if #vals == 0 then return end
		local cur, idx = get(), 1
		for i, v in ipairs(vals) do if v == cur then idx = i end end
		idx = idx + (button == "RightButton" and -1 or 1)
		if idx > #vals then idx = 1 elseif idx < 1 then idx = #vals end
		set(vals[idx])
	end)
	if tips then
		b:SetScript("OnEnter", function(self)
			local v = get()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(names[v] or "?")
			if tips[v] then GameTooltip:AddLine(tips[v], 1, 1, 1, true) end
			GameTooltip:AddLine("Click: next  Right-click: previous", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	function b:RefreshChoice() self:SetText(names[get()] or "?") end
	return b
end

-- Hover texts for dropdown choices.
local TIPS = {
	overflow = {
		deposit = "When the box reaches its goal it stops there, and its share of the tax goes to Savings instead. Spend from it and it fills up again.",
		shared = "When the box is full, its share is spread over the boxes that aren't full (and Savings), in proportion to their %.",
		cascade = "When the box is full, its share goes to the next box down the list that isn't full, ending in Savings.",
		keep = "The box keeps filling past its goal. The goal is only a progress marker.",
		purse = "When the box is full, its share goes back to your purse as spendable gold.",
	},
	ending = {
		deposit = "Overflow that no box can take goes into Savings.",
		purse = "Overflow that no box can take goes back to your purse as spendable gold.",
	},
	income = {
		off = "No DepositBox messages. You only see the game's own money lines.",
		compact = "Two lines: the income, then how much went to your purse and how much was saved.",
		normal = "The income, your purse share, the Deposit Box total and each box's share.",
		verbose = "Like Normal, plus the tax rate, each box's % and how full its goal is.",
	},
	icon = {
		minimap = "A button on the edge of the minimap.",
		floating = "A button you can drag anywhere on screen, resize and lock.",
		hidden = "No button. Use /dbox, the keybinding or a broker display (e.g. Bagnon's footer).",
	},
	floatStyle = {
		icon = "The round coin button.",
		box = "A small box showing your purse, so you can see it at a glance.",
	},
}

-- Scale slider (50%-200%) with a -/+ fallback.
local function scaleWidget(parent, get, set)
	local ok, sl = pcall(CreateFrame, "Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
	if ok and sl and sl.Init and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Event then
		sl:SetWidth(220)
		local formatters = {}
		if MinimalSliderWithSteppersMixin.Label then
			formatters[MinimalSliderWithSteppersMixin.Label.Right] = function(v)
				return tostring(math.floor(v * 100 + 0.5)) .. "%"
			end
		end
		sl:Init(get(), 0.5, 2.0, 30, formatters)
		sl:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, v) set(v) end, sl)
		function sl:RefreshValue() self:SetValue(get()) end
		return sl
	end
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(160, 22)
	local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:SetPoint("CENTER")
	local minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	minus:SetSize(24, 20); minus:SetPoint("LEFT"); minus:SetText("-")
	local plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	plus:SetSize(24, 20); plus:SetPoint("RIGHT"); plus:SetText("+")
	minus:SetScript("OnClick", function() set(math.max(0.5, get() - 0.1)); f:RefreshValue() end)
	plus:SetScript("OnClick", function() set(math.min(2.0, get() + 0.1)); f:RefreshValue() end)
	function f:RefreshValue() text:SetText(tostring(math.floor(get() * 100 + 0.5)) .. "%") end
	function f:SetEnabled(on) minus:SetEnabled(on); plus:SetEnabled(on) end
	return f
end

local ERRORS = {
	split_over = "Box splits can't add up to more than 100%.",
	bad_split = "Enter a split from 0 to 100.",
	no_box = "That box no longer exists.",
}

-- ---------------------------------------------------------------------------
-- Box rows
-- ---------------------------------------------------------------------------
local OVERFLOW_ORDER = { "deposit", "shared", "cascade", "keep", "purse" }
local OVERFLOW_NAMES = {
	keep = "Overflowing", shared = "Overflow Shared", cascade = "Overflow Cascade",
	deposit = "Overflow Savings", purse = "Overflow Purse",
}
Options.OVERFLOW_NAMES = OVERFLOW_NAMES

-- "50" -> 50g, "12.5" -> 12g 50s, "" / "0" -> no goal
--[[
	Money text <-> copper (0.8.5). Accepts "5g 20s 10c", "1g50s", "50s",
	"75c", or a plain number = gold ("12" or "12.5"). Blank = 0 (no goal).
	Returns nil for anything it can't read.
]]
local function parseGold(text)
	text = strtrim((text or ""):lower())
	if text == "" then return 0 end
	local n = tonumber(text)
	if n then
		if n < 0 then return nil end
		return math.floor(n * 10000 + 0.5)
	end
	local total, found = 0, false
	local rest = text:gsub("(%d+%.?%d*)%s*([gsc])", function(num, unit)
		found = true
		local v = tonumber(num) or 0
		if unit == "g" then total = total + v * 10000
		elseif unit == "s" then total = total + v * 100
		else total = total + v end
		return ""
	end)
	if not found or strtrim(rest) ~= "" then return nil end
	return math.floor(total + 0.5)
end
Options.ParseMoney = parseGold -- for tests

local function goldText(copper)
	if not copper or copper <= 0 then return "" end
	local g = math.floor(copper / 10000)
	local sv = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local parts = {}
	if g > 0 then table.insert(parts, g .. "g") end
	if sv > 0 then table.insert(parts, sv .. "s") end
	if c > 0 then table.insert(parts, c .. "c") end
	return table.concat(parts, " ")
end
Options.MoneyText = goldText -- for tests

local function makeBoxRow(i, y)
	local row = {}
	-- "All" tick box (0.8.9): this box takes ALL the tax, in list order.
	row.all = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	row.all:SetSize(24, 24)
	row.all:SetPoint("TOPLEFT", 18, y + 2)
	row.all:SetScript("OnClick", function(self)
		if row.id and ledger() then Ledger.SetBoxTakeAll(ledger(), row.id, self:GetChecked()) end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
		changed()
	end)
	addTip(row.all, "All", "Ticked: this box takes ALL of the tax, ignoring every %. If several are ticked, the highest in the list goes first; when it reaches its goal the next ticked box takes over, and when all are full the normal % splits apply again.\n|cffff6060Give it a goal - without one it never fills, so it takes everything forever.|r")
	-- "1st" tick (0.9.10): loans owed to this box are repaid first.
	row.first = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	row.first:SetSize(24, 24)
	row.first:SetPoint("TOPLEFT", 42, y + 2)
	row.first:SetScript("OnClick", function(self)
		if row.id and ledger() then Ledger.SetBoxRepayFirst(ledger(), row.id, self:GetChecked()) end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION)
		changed()
	end)
	addTip(row.first, "Repay first", "Ticked: loans owed to this box are paid back before any other loans, whatever \"Repay loans\" is set to (Options > Loans). Several ticked: the highest in the list first.")
	row.name = editBox(panel, 76, 24)
	row.name:SetPoint("TOPLEFT", 72, y)
	row.split = editBox(panel, 34, 5)
	row.split:SetPoint("TOPLEFT", 144, y)
	row.split:SetJustifyH("RIGHT")
	row.pct = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.pct:SetPoint("LEFT", row.split, "RIGHT", 3, 0)
	row.pct:SetText("%")
	-- Goal: gold / silver / copper entry, like the income minimum (0.8.6).
	row.goal = CreateFrame("Frame", "DepositBoxRemasteredBoxGoal" .. i, panel, "MoneyInputFrameTemplate")
	row.goal:SetPoint("TOPLEFT", 204, y)
	row.g = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.g:SetPoint("LEFT", row.goal, "RIGHT", 3, 0)
	row.g:SetText("") -- units are typed in the box now (0.8.5)
	row.overflow = choiceWidget(panel, 130, OVERFLOW_ORDER, OVERFLOW_NAMES,
		function()
			local b = row.id and ledger() and Ledger.FindBox(ledger(), row.id)
			return b and b.overflow or "deposit"
		end,
		function(v)
			if row.id and ledger() then Ledger.SetBoxOverflow(ledger(), row.id, v) end
			changed()
		end, TIPS.overflow)
	addTip(row.split, "Split", "This box's share of the tax, in %. Savings gets whatever the boxes don't.")
	for _, key in ipairs({ "gold", "silver", "copper" }) do
		if type(row.goal[key]) == "table" then addTip(row.goal[key], "Goal", "Target amount for this box. All zeros = no goal. What happens when it's reached is set on the right.") end
	end
	row.overflow:SetPoint("TOPLEFT", 396, y + 1)
	row.up = smallButton(panel, "^", 24, function() if ledger() and row.id then Ledger.MoveBox(ledger(), row.id, -1); changed() end end)
	row.up:SetPoint("TOPLEFT", 530, y)
	row.down = smallButton(panel, "v", 24, function() if ledger() and row.id then Ledger.MoveBox(ledger(), row.id, 1); changed() end end)
	row.down:SetPoint("LEFT", row.up, "RIGHT", 2, 0)
	row.del = smallButton(panel, "|cffff4040X|r", 24, function()
		local box = ledger() and row.id and Ledger.FindBox(ledger(), row.id)
		if not box then return end
		local bal = box.balance
		Ledger.RemoveBox(ledger(), row.id)
		Compat.Print(string.format("Box '%s' deleted; its %s moved to %s.", box.name, Compat.FormatMoneyPlain(bal),
			#Data.char.ledger.boxes > 0 and "Savings" or "the Deposit Box"))
		changed()
	end)
	row.del:SetPoint("LEFT", row.down, "RIGHT", 4, 0)
	addTip(row.del, "Delete box", "Removes this box. Its gold moves to Savings (or the Deposit Box if it was the last box).")

	local function applyName(self)
		local box = row.id and ledger() and Ledger.FindBox(ledger(), row.id)
		local text = strtrim(self:GetText() or "")
		if box and text ~= "" then box.name = text end
		self:ClearFocus()
		changed()
	end
	row.name:SetScript("OnEnterPressed", applyName)
	row.name:SetScript("OnEditFocusLost", applyName)

	local function applySplit(self)
		if not row.id or not ledger() then return end
		local ok, err = Ledger.SetBoxSplit(ledger(), row.id, tonumber(self:GetText()))
		if not ok then Compat.ShowError(ERRORS[err] or tostring(err)) end
		self:ClearFocus()
		changed()
	end
	row.split:SetScript("OnEnterPressed", applySplit)
	row.split:SetScript("OnEditFocusLost", applySplit)

	row.goalSilent = false
	MoneyInputFrame_SetOnValueChangedFunc(row.goal, function()
		if row.goalSilent or not (row.id and ledger()) then return end
		local b = Ledger.FindBox(ledger(), row.id)
		if b then
			b.goal = MoneyInputFrame_GetCopper(row.goal) or 0
			changed()
		end
	end)

	function row:SetShown(show)
		for _, w in ipairs({ self.all, self.first, self.name, self.split, self.pct, self.goal, self.g, self.overflow, self.up, self.down, self.del }) do
			w:SetShown(show)
		end
	end
	return row
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------
local outer -- the frame registered with Blizzard's Settings (scrolls `panel`)

local function build()
	outer = CreateFrame("Frame")
	outer:Hide()
	local scroll = CreateFrame("ScrollFrame", "DepositBoxRemasteredOptionsScroll", outer, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 0, -4)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	panel = CreateFrame("Frame", nil, scroll)
	panel:SetSize(660, 1200)
	scroll:SetScrollChild(panel)
	outer:SetScript("OnShow", function() Options.Refresh() end)
	outer:SetScript("OnSizeChanged", function(self, w) panel:SetWidth(math.max(620, (w or 660) - 30)) end)

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("DepositBox Remastered")
	panel.version = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.version:SetPoint("LEFT", title, "RIGHT", 10, -2)

	local y = -56
	-- Tax
	panel.taxBox = sectionBox(panel)
	panel.taxTop = y + 6
	header(panel, "Tax", y); y = y - 32
	local taxLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	taxLabel:SetPoint("TOPLEFT", 24, y - 3)
	taxLabel:SetText("Tax on all income")
	panel.tax = editBox(panel, 44, 5)
	panel.tax:SetPoint("LEFT", taxLabel, "RIGHT", 14, 0)
	panel.tax:SetJustifyH("RIGHT")
	local pct = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pct:SetPoint("LEFT", panel.tax, "RIGHT", 4, 0)
	pct:SetText("%")
	local function applyTax(self)
		local ok = Data.SetTaxPercent(self:GetText())
		if not ok then Compat.ShowError("Enter a number from 0 to 100.") end
		self:ClearFocus()
		changed()
	end
	panel.tax:SetScript("OnEnterPressed", applyTax)
	addTip(panel.tax, "Tax on all income", "This share of every copper you receive goes into your Deposit Box. The rest stays in your purse to spend.")
	panel.tax:SetScript("OnEditFocusLost", applyTax)

	y = y - 30

	panel.exMail = checkbox(panel, 20, y, "Don't tax mail from my own characters", function(v)
		Data.SetSetting("excludeOwnMail", v)
	end); y = y - 26
	panel.exAH = checkbox(panel, 20, y, "Don't tax Auction House refunds (outbid)", function(v)
		Data.SetSetting("excludeAHRefunds", v)
	end); y = y - 26
	addTip(panel.exMail, "Mail from your own characters", "Gold you mail between your own characters arrives untaxed.")
	addTip(panel.exAH, "Auction House refunds", "Your bid coming back when you're outbid arrives untaxed. Auction House sales are always taxed.")

	-- Auction House posting fees (0.8.7)
	panel.ahFeeLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.ahFeeLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.ahFeeLabel:SetText("AH posting fees paid from")
	panel.ahFeeChoice = choiceWidget(panel, 190, { "purse", "split", "reverse" },
		{ purse = "Purse", split = "Everything, by %", reverse = "Everything, by reverse %" },
		function() return Data.GetSetting("ahFeeFrom") or "purse" end,
		function(v) Data.SetSetting("ahFeeFrom", v); Options.Refresh() end,
		{ purse = "The fee comes out of your purse, like any other spend.",
		  split = "The fee is shared between your purse and the Deposit Box the way income is taxed (e.g. 40% / 60%), and the Deposit Box part between the boxes by their %. A pot that can't pay passes the rest on.",
		  reverse = "Like 'by %' but every percentage flipped (80 becomes 20, 10 becomes 90), so pots that normally get the least pay the most." })
	panel.ahFeeChoice:SetPoint("TOPLEFT", 220, y)
	y = y - 34
	note(panel, "Both off = every copper you receive is taxed. Auction House sales are always taxed.", 24, y)
	panel.taxBox:Place(panel.taxTop, y - 18)
	y = y - 40

	-- Boxes
	panel.boxesBox = sectionBox(panel)
	panel.boxesTop = y + 6
	header(panel, "Boxes", y); y = y - 32
	note(panel, "Each box takes its % of the tax. Savings (always last) takes whatever is left. Deleting a box moves its gold to Savings.", 24, y)
	y = y - 30
	for _, h in ipairs({ { "All", 20 }, { "1st", 44 }, { "Name", 76 }, { "Split", 144 }, { "Goal", 208 }, { "When the goal is reached", 400 } }) do
		local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("TOPLEFT", h[2], y)
		fs:SetText(h[1])
	end
	y = y - 16
	panel.boxTop = y
	for i = 1, MAX_BOX_ROWS do
		boxRows[i] = makeBoxRow(i, y - (i - 1) * 26)
	end
	panel.depositLine = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")

	panel.addName = editBox(panel, 160, 24)
	panel.addSplit = editBox(panel, 44, 5)
	panel.addSplit:SetJustifyH("RIGHT")
	panel.addPct = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.addPct:SetText("%")
	panel.addBtn = smallButton(panel, "Add box", 90, function()
		local name = strtrim(panel.addName:GetText() or "")
		if name == "" then Compat.ShowError("Give the box a name.") return end
		if not ledger() then return end
		local box, err = Ledger.AddBox(ledger(), name, tonumber(panel.addSplit:GetText()) or 0)
		if not box then Compat.ShowError(ERRORS[err] or tostring(err)) return end
		panel.addName:SetText(""); panel.addSplit:SetText("")
		panel.addName:ClearFocus(); panel.addSplit:ClearFocus()
		changed()
	end)
	panel.addName:SetScript("OnEnterPressed", function() panel.addBtn:Click() end)
	addTip(panel.addBtn, "Add box", "Type a name and its share of the tax (%), then Add. Savings stays last and takes whatever the boxes don't.")
	panel.addSplit:SetScript("OnEnterPressed", function() panel.addBtn:Click() end)

	panel.endLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.endLabel:SetText("When nothing else can take overflow, it goes to")
	panel.endChoice = choiceWidget(panel, 130, { "deposit", "purse" }, { deposit = "Savings", purse = "Purse" },
		function() local l = ledger(); return l and l.overflowEnd or "deposit" end,
		function(v) if ledger() then Ledger.SetOverflowEnd(ledger(), v); changed() end end, TIPS.ending)
	panel.goalNote = note(panel, "Goal in gold / silver / copper (all zeros = no goal). A box without a goal never overflows; one spent below its goal fills up again.", 24, 0)

	-- Purse shortfalls (0.9.9): lenders in priority order
	panel.sfBox = sectionBox(panel)
	panel.sfHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.sfHeader:SetText("Loans")
	-- Repayments
	panel.repLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.repLabel:SetText("Loan repayments")
	panel.loanRepay = editBox(panel, 44, 5)
	panel.loanRepay:SetJustifyH("RIGHT")
	panel.repPct = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.repPct:SetText("% of the tax")
	local function applyRepay(self)
		local n = tonumber(self:GetText())
		if not n or n < 0 or n > 100 then
			Compat.ShowError("Enter a number from 0 to 100.")
		else
			Data.SetSetting("loanRepay", math.floor(n + 0.5))
		end
		self:ClearFocus()
		changed()
	end
	panel.loanRepay:SetScript("OnEnterPressed", applyRepay)
	panel.loanRepay:SetScript("OnEditFocusLost", applyRepay)
	addTip(panel.loanRepay, "Loan repayments", "While you have loans, this share of every income's tax goes to paying them back (to the lenders). The rest of the tax goes to your boxes as normal. With no loans, all of it goes to the boxes.")
	panel.modeLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.modeLabel:SetText("Repay loans")
	panel.modeChoice = choiceWidget(panel, 170, { "split", "order", "even" },
		{ split = "By box %", order = "In box order", even = "Evenly" },
		function() return Data.GetSetting("loanRepayMode") or "split" end,
		function(v) Data.SetSetting("loanRepayMode", v); changed() end,
		{ split = "Like incoming tax: each loan gets a share weighted by its lender's % (a loan owed to an 80% box gets 8x one owed to a 10% box). Loans owed to Savings use Savings' %, loans owed to the Purse use your keep %.",
		  order = "One loan at a time, in the order the lenders appear in your box list (Purse first, Savings last). The top one gets everything until it's paid off.",
		  even = "Equal shares for every active loan." })
	-- Mail loans (0.9.14)
	panel.mailLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.mailLabel:SetText("Mail loans")
	panel.mailPct = editBox(panel, 44, 5)
	panel.mailPct:SetJustifyH("RIGHT")
	panel.mailPctText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.mailPctText:SetText("% of the loan repayments")
	local function applyMail(self)
		local n = tonumber(self:GetText())
		if not n or n < 0 or n > 100 then
			Compat.ShowError("Enter a number from 0 to 100.")
		else
			Data.SetSetting("mailLoanPct", math.floor(n + 0.5))
		end
		self:ClearFocus()
		changed()
	end
	panel.mailPct:SetScript("OnEnterPressed", applyMail)
	panel.mailPct:SetScript("OnEditFocusLost", applyMail)
	addTip(panel.mailPct, "Mail loans", "This share of the loan repayments goes first to what you owe your other characters (the \"Owed to <name>\" boxes, from gold taken with \"Take as loans\" at the mailbox), shared evenly between them. Anything they don't need goes to your other loans. If they're the only loans left, they get all the loan repayments.")
	panel.repFirstNote = note(panel, "Loans owed to boxes ticked \"1st\" in the Boxes list are always repaid before anything else.", 24, 0)
	panel.sfSub = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.sfSub:SetText("Purse shortfalls")
	panel.sfNote = note(panel, "When your purse can't pay for something, borrow the difference from these, in order (each gives what it can). Each lender gets a loan, repaid as above. Empty list = blocked as usual.", 24, 0)
	panel.sfOn = checkbox(panel, 20, 0, "Borrow when my purse can't pay", function(v)
		Data.SetSetting("shortfallOn", v)
		changed()
	end)
	addTip(panel.sfOn, "Purse shortfalls", "Unticked: never borrow - a purchase your purse can't cover is blocked as usual. Your list below is kept, so ticking this again brings it straight back.")
	local sfPick = nil
	local function lenderName(w)
		if w == "deposit" then return "Savings" end
		local b = ledger() and Ledger.FindBox(ledger(), w)
		return b and b.name or "?"
	end
	local function lenderOptions()
		local on = {}
		for _, w in ipairs(ns.Tracker.GetLenders()) do on[w] = true end
		local list = {}
		for _, b in ipairs(ledger() and ledger().boxes or {}) do if not on[b.id] then table.insert(list, b.id) end end
		if not on.deposit then table.insert(list, "deposit") end
		return list
	end
	local sfNames = setmetatable({}, { __index = function(_, k) return lenderName(k) end })
	panel.sfChoice = choiceWidget(panel, 170, lenderOptions, sfNames,
		function()
			local opts = lenderOptions()
			local ok = false
			for _, w in ipairs(opts) do if w == sfPick then ok = true end end
			if not ok then sfPick = opts[1] end
			return sfPick
		end,
		function(v) sfPick = v; Options.Refresh() end)
	panel.sfAdd = smallButton(panel, "Add", 60, function()
		if not sfPick then return end
		local list = ns.Tracker.GetLenders()
		table.insert(list, sfPick)
		Data.SetSetting("shortfallLenders", list)
		sfPick = nil
		changed()
	end)
	addTip(panel.sfAdd, "Add lender", "Puts the chosen box at the bottom of the list.")
	panel.sfEmpty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	panel.sfEmpty:SetText("No lenders - purchases your purse can't cover are blocked.")
	panel.sfRows = {}
	local function moveLender(i, d)
		local list = ns.Tracker.GetLenders()
		local j = i + d
		if j < 1 or j > #list then return end
		list[i], list[j] = list[j], list[i]
		Data.SetSetting("shortfallLenders", list)
		changed()
	end
	for i = 1, 12 do
		local r = {}
		r.num = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		r.name = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.up = smallButton(panel, "^", 24, function() moveLender(i, -1) end)
		r.down = smallButton(panel, "v", 24, function() moveLender(i, 1) end)
		r.del = smallButton(panel, "|cffff4040X|r", 24, function()
			local list = ns.Tracker.GetLenders()
			table.remove(list, i)
			Data.SetSetting("shortfallLenders", list)
			changed()
		end)
		addTip(r.del, "Remove lender", "Takes this box off the list. Existing loans stay.")
		panel.sfRows[i] = r
	end

	-- Messages
	panel.msgBox = sectionBox(panel)
	panel.msgHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.msgHeader:SetText("When a purchase is blocked")
	local G = ns.Gates
	panel.chatLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.chatLabel:SetText("Chat message")
	panel.chatChoice = choiceWidget(panel, 140, G.CHAT_STYLES, G.CHAT_STYLE_NAMES,
		function() return Data.GetSetting("chatStyle") end,
		function(v) Data.SetSetting("chatStyle", v); Options.Refresh() end)
	panel.soundLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.soundLabel:SetText("Sound")
	panel.soundChoice = choiceWidget(panel, 140, G.SOUNDS, G.SOUND_NAMES,
		function() return Data.GetSetting("blockSound") end,
		function(v) Data.SetSetting("blockSound", v); G.PlayBlockSound(v); Options.Refresh() end)
	panel.preview = smallButton(panel, "Preview", 80, function() G.PlayBlockSound(Data.GetSetting("blockSound")) end)

	-- Income messages
	panel.incBox = sectionBox(panel)
	panel.incHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.incHeader:SetText("Income messages")
	local IC = ns.IncomeChat
	panel.incLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.incLabel:SetText("Style")
	panel.incChoice = choiceWidget(panel, 140, IC.STYLES, IC.STYLE_NAMES,
		function() return Data.GetSetting("incomeStyle") or "normal" end,
		function(v) Data.SetSetting("incomeStyle", v); Options.Refresh() end, TIPS.income)
	panel.incMinLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.incMinLabel:SetText("Only for income of at least")
	-- Gold / silver / copper entry (Blizzard's money input).
	panel.incMin = CreateFrame("Frame", "DepositBoxRemasteredOptionsIncomeMin", panel, "MoneyInputFrameTemplate")
	MoneyInputFrame_SetOnValueChangedFunc(panel.incMin, function()
		if Data.Ready() then Data.SetSetting("incomeMin", MoneyInputFrame_GetCopper(panel.incMin) or 0) end
	end)
	panel.incGroup = checkbox(panel, 20, 0, "Group income that arrives within a few seconds", function(v)
		Data.SetSetting("incomeGroup", v)
	end)
	panel.incHide = checkbox(panel, 20, 0, "Hide the game's own \"You loot ...\" money line", function(v)
		Data.SetSetting("hideLootLine", v)
	end)

	-- Junk
	if ns.Junk then -- DepositBox Junk loaded
	panel.junkBox = sectionBox(panel)
	panel.junkHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.junkHeader:SetText("Junk")
	panel.junkNote = note(panel, "Alt+click the DepositBox icon destroys your cheapest item (lowest total vendor value) allowed below. While looting with full bags, the small button under the loot window destroys it and loots the best item. One per click.", 24, 0)
	panel.junkNoConfirm = checkbox(panel, 20, 0, "Require Alt to destroy (safety)", function(v)
		Data.SetSetting("junkNoConfirm", not v)
	end)
	addTip(panel.junkNoConfirm, "Require Alt to destroy", "On: the loot-window button needs Alt+click to destroy and loot. Off: a plain click does it. Shift+click always adds the item to the ignore list.")

	-- Highest quality allowed to be destroyed
	panel.qualLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.qualLabel:SetText("Destroy items up to")
	panel.qualChoice = choiceWidget(panel, 170, { 0, 1, 2 },
		{ [0] = "|cff9d9d9dPoor (grey)|r", [1] = "|cffffffffCommon (white)|r", [2] = "|cff1eff00Uncommon (green)|r" },
		function() return Data.GetSetting("destroyQuality") or 0 end,
		function(v) Data.SetSetting("destroyQuality", v); changed(); if ns.Junk.UpdateButton then ns.Junk.UpdateButton() end end,
		{ [0] = "Only junk (grey items).", [1] = "Grey and white items. Items with no vendor value, quest items, protected types and the ignore list are never touched. The game may ask you to confirm white items itself.",
		  [2] = "Grey, white and green items, with the same safety rules. The game may ask you to confirm these itself." })

	-- Never destroy these types (shared)
	panel.typeLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.typeLabel:SetText("Never destroy these types (all characters):")
	panel.typeChecks = {}
	for _, cat in ipairs(ns.Junk.CATEGORIES) do
		local name = ns.Junk.CategoryName(cat)
		if name then
			local cb = checkbox(panel, 20, 0, name, function(v)
				Data.SetTypeProtected(cat.key, v)
				if ns.Junk.UpdateButton then ns.Junk.UpdateButton() end
			end)
			cb.key = cat.key
			cb.label:SetFontObject("GameFontHighlightSmall")
			table.insert(panel.typeChecks, cb)
		end
	end

	-- Ignore list (shared by all characters)
	panel.ignLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.ignLabel:SetText("Never delete (all characters):")
	panel.ignInput = editBox(panel, 220, 255)
	panel.ignAdd = smallButton(panel, "Add", 60, nil)
	local function addFromInput()
		local id = ns.Junk.ResolveItem(panel.ignInput:GetText())
		if not id then
			Compat.ShowError("Drop an item here, shift-click one in, or type its exact name.")
			return
		end
		ns.Junk.Ignore(id)
		panel.ignInput:SetText("")
		panel.ignInput:ClearFocus()
	end
	panel.ignAdd:SetScript("OnClick", addFromInput)
	addTip(panel.ignInput, "Never delete", "Drag an item from your bags onto this box, shift-click an item into it, or type its exact name, then Add. Listed items are never deleted by the junk tools.")
	panel.ignInput:SetScript("OnEnterPressed", addFromInput)
	-- Drag an item from your bags onto the box.
	local function receiveDrag()
		local kind, itemID = GetCursorInfo()
		if kind == "item" and itemID then
			ClearCursor()
			ns.Junk.Ignore(itemID)
		end
	end
	panel.ignInput:SetScript("OnReceiveDrag", receiveDrag)
	panel.ignInput:SetScript("OnMouseDown", function() if CursorHasItem() then receiveDrag() end end)
	-- Shift-click an item while the box has focus: its link goes in the box.
	if type(ChatEdit_InsertLink) == "function" then
		hooksecurefunc("ChatEdit_InsertLink", function(link)
			if panel.ignInput:HasFocus() and type(link) == "string" and link:find("item:") then
				panel.ignInput:SetText(link)
			end
		end)
	end
	panel.ignNote = note(panel, "Drop an item on the box, shift-click one in, or type its name. Alt+click on the loot-window button adds its junk here too.", 24, 0)
	-- Fixed 6-row list; scrolls when longer (Blizzard's FauxScrollFrame).
	local IGN_ROWS, IGN_H = 6, 22
	panel.ignScroll = CreateFrame("ScrollFrame", "DepositBoxRemasteredIgnoreScroll", panel, "FauxScrollFrameTemplate")
	panel.ignScroll:SetSize(380, IGN_ROWS * IGN_H)
	panel.ignScroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, IGN_H, Options.UpdateIgnoreList)
	end)
	panel.ignBg = panel:CreateTexture(nil, "BORDER")
	panel.ignBg:SetColorTexture(0, 0, 0, 0.3)
	panel.ignRows = {}
	for i = 1, IGN_ROWS do
		local row = {}
		row.icon = panel:CreateTexture(nil, "OVERLAY")
		row.icon:SetSize(16, 16)
		row.name = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.name:SetWidth(260)
		row.name:SetJustifyH("LEFT")
		row.remove = smallButton(panel, "Remove", 70, nil)
		row.remove:SetScript("OnClick", function() if row.id then ns.Junk.Unignore(row.id) end end)
		panel.ignRows[i] = row
	end
	panel.ignEmpty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	panel.ignEmpty:SetText("Nothing on the list.")
	end

	-- Stats
	panel.statsBox = sectionBox(panel)
	panel.statsHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.statsHeader:SetText("Stats")
	panel.weekLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.weekLabel:SetText("Start of week")
	local DAYS = { 2, 3, 4, 5, 6, 7, 1 }
	local DAY_NAMES = { [1] = "Sunday", [2] = "Monday", [3] = "Tuesday", [4] = "Wednesday", [5] = "Thursday", [6] = "Friday", [7] = "Saturday" }
	panel.weekChoice = choiceWidget(panel, 140, DAYS, DAY_NAMES,
		function() return Data.GetSetting("weekStart") or 2 end,
		function(v) Data.SetSetting("weekStart", v); changed() end)
	panel.resetStats = smallButton(panel, "Reset stats", 150, nil)
	local armedUntil = 0
	panel.resetStats:SetScript("OnClick", function(self)
		if not Data.Ready() then return end
		if GetTime() < armedUntil then
			armedUntil = 0
			Data.ResetStats()
			self:SetText("Reset stats")
			Compat.Print("Stats for this character were reset. Balances and boxes are unchanged.")
			changed()
		else
			armedUntil = GetTime() + 5
			self:SetText("|cffff6060Click again to confirm|r")
			C_Timer.After(5, function()
				if GetTime() >= armedUntil then self:SetText("Reset stats") end
			end)
		end
	end)
	panel.statsNote = note(panel, "Reset clears this character's statistics only. Your Deposit Box, boxes and settings are not touched.", 24, 0)

	-- Display
	panel.iconBox = sectionBox(panel)
	panel.displayHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.displayHeader:SetText("Icon")
	local B = ns.Broker
	panel.iconLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.iconLabel:SetText("Icon")
	panel.iconChoice = choiceWidget(panel, 160, B.MODES, B.MODE_NAMES,
		function() return B.GetMode() end,
		function(v) B.SetMode(v); Options.Refresh() end, TIPS.icon)
	panel.tipLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.tipLabel:SetText("Tooltip direction")
	panel.tipChoice = choiceWidget(panel, 160, B.ANCHORS, B.ANCHOR_NAMES,
		function() return B.GetTooltipAnchor() end,
		function(v) B.SetTooltipAnchor(v); Options.Refresh() end)
	panel.styleLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.styleLabel:SetText("Floating style")
	panel.styleChoice = choiceWidget(panel, 160, B.FLOAT_STYLES, B.FLOAT_STYLE_NAMES,
		function() return B.GetFloatStyle() end,
		function(v) B.SetFloatStyle(v); Options.Refresh() end, TIPS.floatStyle)
	panel.scaleLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.scaleLabel:SetText("Floating icon size")
	panel.scale = scaleWidget(panel,
		function() return B.GetScale() end,
		function(v) B.SetScale(v) end)
	panel.lock = checkbox(panel, 20, 0, "Lock floating icon", function(v) B.SetLocked(v) end)
	panel.resetPos = smallButton(panel, "Reset position", 120, function() B.ResetFloat() end)
	panel.showPct = checkbox(panel, 20, 0, "Show percentages in the Deposit Box window", function(v)
		Data.SetSetting("showPercentages", v)
		changed()
	end)
	panel.iconNote = note(panel, "Floating: drag the icon with the left mouse button (when unlocked). Hidden: use /dbox, the keybinding or Bagnon's footer.", 24, 0)

	-- Gates
	-- Profiles (0.8.1)
	panel.profBox = sectionBox(panel)
	panel.profHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.profHeader:SetText("Profiles")
	panel.profNote = note(panel, "Save this character's settings as a named profile, load one onto this character, or copy settings from another character. Gold and icon position are never copied.", 24, 0)
	local PR = ns.Profiles
	local selectedProfile, selectedChar
	local identity = setmetatable({}, { __index = function(_, k) return k end })
	-- Two clicks needed for anything that overwrites or deletes.
	local function twoClick(btn, label, needsConfirm, action)
		local armed = 0
		btn:SetScript("OnClick", function(self)
			if needsConfirm() and GetTime() > armed then
				armed = GetTime() + 5
				self:SetText("|cffff6060Click again|r")
				C_Timer.After(5, function() if GetTime() >= armed then self:SetText(label) end end)
				return
			end
			armed = 0
			self:SetText(label)
			action()
			Options.Refresh()
		end)
	end
	panel.profLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.profLabel:SetText("Profile")
	panel.profChoice = choiceWidget(panel, 170, function() return PR.List() end, identity,
		function() return selectedProfile end, function(v) selectedProfile = v; Options.Refresh() end)
	panel.profLoad = smallButton(panel, "Load", 70, nil)
	twoClick(panel.profLoad, "Load", function() return true end, function()
		if selectedProfile then PR.Load(selectedProfile) else Compat.ShowError("Pick a profile first.") end
	end)
	addTip(panel.profLoad, "Load", "Applies the chosen profile to this character (click twice). Boxes with the same name keep their gold; boxes not in the profile are removed and their gold goes to Savings.")
	panel.profDelete = smallButton(panel, "Delete", 70, nil)
	twoClick(panel.profDelete, "Delete", function() return true end, function()
		if selectedProfile and PR.Delete(selectedProfile) then selectedProfile = nil end
	end)
	panel.profSaveInput = editBox(panel, 170, 40)
	panel.profSave = smallButton(panel, "Save as", 80, nil)
	twoClick(panel.profSave, "Save as", function() return PR.Exists(strtrim(panel.profSaveInput:GetText() or "")) end, function()
		local name = strtrim(panel.profSaveInput:GetText() or "")
		if name == "" then Compat.ShowError("Type a name for the profile.") return end
		PR.Save(name); selectedProfile = name
		panel.profSaveInput:SetText(""); panel.profSaveInput:ClearFocus()
	end)
	addTip(panel.profSave, "Save as", "Saves this character's current settings under the name you typed. An existing name is overwritten (click twice).")
	panel.profCopyInput = editBox(panel, 170, 40)
	panel.profCopy = smallButton(panel, "Copy to", 80, nil)
	twoClick(panel.profCopy, "Copy to", function() return PR.Exists(strtrim(panel.profCopyInput:GetText() or "")) end, function()
		local to = strtrim(panel.profCopyInput:GetText() or "")
		if not selectedProfile then Compat.ShowError("Pick a profile to copy first.") return end
		if to == "" then Compat.ShowError("Type the name to copy it to.") return end
		PR.Copy(selectedProfile, to); selectedProfile = to
		panel.profCopyInput:SetText(""); panel.profCopyInput:ClearFocus()
	end)
	addTip(panel.profCopy, "Copy to", "Copies the chosen profile into a new (or existing) profile with the name you typed.")
	panel.charLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.charLabel:SetText("Copy from character")
	local charNames = setmetatable({}, { __index = function(_, k)
		for _, c in ipairs(PR.OtherCharacters()) do if c.key == k then return c.label end end
		return k
	end })
	panel.charChoice = choiceWidget(panel, 170, function()
		local keys = {}
		for _, c in ipairs(PR.OtherCharacters()) do table.insert(keys, c.key) end
		return keys
	end, charNames, function() return selectedChar end, function(v) selectedChar = v; Options.Refresh() end)
	panel.charCopy = smallButton(panel, "Copy here", 90, nil)
	twoClick(panel.charCopy, "Copy here", function() return true end, function()
		if selectedChar then PR.CopyFromCharacter(selectedChar) else Compat.ShowError("Pick a character first.") end
	end)
	addTip(panel.charCopy, "Copy from character", "Takes that character's current settings onto this one (click twice). Same box rules as loading a profile.")
	panel.profSelected = function() return selectedProfile, selectedChar end

	panel.gatesBox = sectionBox(panel, true)
	panel.gatesHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.gatesHeader:SetText("Spending gates")
	panel.gatesNote = note(panel, "|cffff6060Emergency use only.|r Untick a gate only if a game patch breaks it; while it's off, your Deposit Box can be spent there.", 24, 0)
	for i, def in ipairs(ns.Gates.list) do
		local SHORT = { merchant = "Merchant & buybacks", repair = "Repairs", trainer = "Trainers", travel = "Flight paths",
			mail = "Mail", trade = "Trade window", guildbank = "Guild bank", bank = "Bank deposits",
			auction = "Auction House", services = "NPC services" }
		gateChecks[i] = checkbox(panel, 20, 0, SHORT[def.name] or def.label, function(v)
			Data.SetGateEnabled(def.name, v)
		end)
		gateChecks[i].gate = def.name
		addTip(gateChecks[i], def.label, "Covers: " .. def.label .. ".\nA gate stops you spending more than your purse there. Only untick one if a game patch breaks it - while it's off, your Deposit Box can be spent there.")
	end

	if Settings and Settings.RegisterCanvasLayoutCategory then
		category = Settings.RegisterCanvasLayoutCategory(outer, "DepositBox Remastered")
		Settings.RegisterAddOnCategory(category)
	end
end

-- Position the parts below the box list (it grows with the number of boxes).
local function layoutLower(numBoxes)
	local y = panel.boxTop - math.min(numBoxes, MAX_BOX_ROWS) * 26 - 4
	panel.depositLine:ClearAllPoints()
	panel.depositLine:SetPoint("TOPLEFT", 28, y); y = y - 28
	panel.addName:ClearAllPoints(); panel.addName:SetPoint("TOPLEFT", 24, y)
	panel.addSplit:ClearAllPoints(); panel.addSplit:SetPoint("LEFT", panel.addName, "RIGHT", 16, 0)
	panel.addPct:ClearAllPoints(); panel.addPct:SetPoint("LEFT", panel.addSplit, "RIGHT", 4, 0)
	panel.addBtn:ClearAllPoints(); panel.addBtn:SetPoint("LEFT", panel.addPct, "RIGHT", 12, 0)
	y = y - 34
	panel.endLabel:ClearAllPoints(); panel.endLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.endChoice:ClearAllPoints(); panel.endChoice:SetPoint("LEFT", panel.endLabel, "RIGHT", 12, 2); y = y - 28
	panel.goalNote:ClearAllPoints(); panel.goalNote:SetPoint("TOPLEFT", 24, y); y = y - 20
	panel.boxesBox:Place(panel.boxesTop, y); y = y - 22
	local top = y + 6
	-- Purse shortfalls section
	panel.sfHeader:ClearAllPoints(); panel.sfHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.repLabel:ClearAllPoints(); panel.repLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.loanRepay:ClearAllPoints(); panel.loanRepay:SetPoint("TOPLEFT", 170, y)
	panel.repPct:ClearAllPoints(); panel.repPct:SetPoint("LEFT", panel.loanRepay, "RIGHT", 4, 0); y = y - 30
	panel.modeLabel:ClearAllPoints(); panel.modeLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.modeChoice:ClearAllPoints(); panel.modeChoice:SetPoint("TOPLEFT", 166, y); y = y - 30
	panel.mailLabel:ClearAllPoints(); panel.mailLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.mailPct:ClearAllPoints(); panel.mailPct:SetPoint("TOPLEFT", 170, y)
	panel.mailPctText:ClearAllPoints(); panel.mailPctText:SetPoint("LEFT", panel.mailPct, "RIGHT", 4, 0); y = y - 30
	panel.repFirstNote:ClearAllPoints(); panel.repFirstNote:SetPoint("TOPLEFT", 24, y); y = y - 26
	panel.sfSub:ClearAllPoints(); panel.sfSub:SetPoint("TOPLEFT", 24, y); y = y - 20
	panel.sfNote:ClearAllPoints(); panel.sfNote:SetPoint("TOPLEFT", 24, y); y = y - 32
	panel.sfOn:ClearAllPoints(); panel.sfOn:SetPoint("TOPLEFT", 20, y); y = y - 28
	panel.sfChoice:ClearAllPoints(); panel.sfChoice:SetPoint("TOPLEFT", 24, y)
	panel.sfAdd:ClearAllPoints(); panel.sfAdd:SetPoint("LEFT", panel.sfChoice, "RIGHT", 10, 0); y = y - 30
	local lenders = (Data.Ready() and ns.Tracker.GetLenders()) or {}
	for i, r in ipairs(panel.sfRows) do
		local w = lenders[i]
		if w then
			local name = (w == "deposit") and "Savings" or "?"
			if w ~= "deposit" then
				local b = Ledger.FindBox(Data.char.ledger, w)
				name = b and b.name or "?"
			end
			r.num:SetText(i .. ".")
			r.name:SetText(name)
			r.num:ClearAllPoints(); r.num:SetPoint("TOPRIGHT", panel, "TOPLEFT", 48, y - 3)
			r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", 56, y - 3)
			r.up:ClearAllPoints(); r.up:SetPoint("TOPLEFT", 230, y)
			r.down:ClearAllPoints(); r.down:SetPoint("LEFT", r.up, "RIGHT", 2, 0)
			r.del:ClearAllPoints(); r.del:SetPoint("LEFT", r.down, "RIGHT", 4, 0)
			for _, wdg in ipairs({ r.num, r.name, r.up, r.down, r.del }) do wdg:Show() end
			y = y - 24
		else
			for _, wdg in ipairs({ r.num, r.name, r.up, r.down, r.del }) do wdg:Hide() end
		end
	end
	if #lenders == 0 then
		panel.sfEmpty:ClearAllPoints(); panel.sfEmpty:SetPoint("TOPLEFT", 30, y - 2); panel.sfEmpty:Show(); y = y - 22
	else
		panel.sfEmpty:Hide()
	end
	y = y - 6
	panel.sfBox:Place(top, y); y = y - 22
	top = y + 6
	panel.msgHeader:ClearAllPoints(); panel.msgHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.chatLabel:ClearAllPoints(); panel.chatLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.chatChoice:ClearAllPoints(); panel.chatChoice:SetPoint("TOPLEFT", 130, y)
	panel.soundLabel:ClearAllPoints(); panel.soundLabel:SetPoint("TOPLEFT", 300, y - 4)
	panel.soundChoice:ClearAllPoints(); panel.soundChoice:SetPoint("TOPLEFT", 350, y)
	panel.preview:ClearAllPoints(); panel.preview:SetPoint("LEFT", panel.soundChoice, "RIGHT", 8, 0); y = y - 36
	panel.msgBox:Place(top, y); y = y - 22
	top = y + 6
	panel.incHeader:ClearAllPoints(); panel.incHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.incLabel:ClearAllPoints(); panel.incLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.incChoice:ClearAllPoints(); panel.incChoice:SetPoint("TOPLEFT", 130, y)
	y = y - 32
	panel.incMinLabel:ClearAllPoints(); panel.incMinLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.incMin:ClearAllPoints(); panel.incMin:SetPoint("LEFT", panel.incMinLabel, "RIGHT", 14, 0); y = y - 30
	panel.incGroup:ClearAllPoints(); panel.incGroup:SetPoint("TOPLEFT", 20, y); y = y - 26
	panel.incHide:ClearAllPoints(); panel.incHide:SetPoint("TOPLEFT", 20, y); y = y - 32
	panel.incBox:Place(top, y); y = y - 22
	top = y + 6
	if panel.junkBox then
	panel.junkHeader:ClearAllPoints(); panel.junkHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.junkNote:ClearAllPoints(); panel.junkNote:SetPoint("TOPLEFT", 24, y); y = y - 30
	panel.junkNoConfirm:ClearAllPoints(); panel.junkNoConfirm:SetPoint("TOPLEFT", 20, y - 14); y = y - 46
	panel.qualLabel:ClearAllPoints(); panel.qualLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.qualChoice:ClearAllPoints(); panel.qualChoice:SetPoint("TOPLEFT", 170, y); y = y - 32
	panel.typeLabel:ClearAllPoints(); panel.typeLabel:SetPoint("TOPLEFT", 24, y); y = y - 20
	for i, cb in ipairs(panel.typeChecks) do
		local col = (i - 1) % 3
		local rowN = math.floor((i - 1) / 3)
		cb:ClearAllPoints()
		cb:SetPoint("TOPLEFT", 20 + col * 196, y - rowN * 22)
	end
	y = y - math.ceil(#panel.typeChecks / 3) * 22 - 10
	panel.ignLabel:ClearAllPoints(); panel.ignLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.ignInput:ClearAllPoints(); panel.ignInput:SetPoint("TOPLEFT", 250, y)
	panel.ignAdd:ClearAllPoints(); panel.ignAdd:SetPoint("LEFT", panel.ignInput, "RIGHT", 8, 0); y = y - 26
	panel.ignNote:ClearAllPoints(); panel.ignNote:SetPoint("TOPLEFT", 24, y); y = y - 22
	-- The fixed 6-row list area
	panel.ignScroll:ClearAllPoints(); panel.ignScroll:SetPoint("TOPLEFT", 28, y)
	panel.ignBg:ClearAllPoints()
	panel.ignBg:SetPoint("TOPLEFT", panel.ignScroll, "TOPLEFT", -4, 2)
	panel.ignBg:SetPoint("BOTTOMRIGHT", panel.ignScroll, "BOTTOMRIGHT", 26, -2)
	for i, row in ipairs(panel.ignRows) do
		local ry = y - (i - 1) * 22
		row.icon:ClearAllPoints(); row.icon:SetPoint("TOPLEFT", 32, ry - 3)
		row.name:ClearAllPoints(); row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.remove:ClearAllPoints(); row.remove:SetPoint("TOPLEFT", 330, ry)
	end
	panel.ignEmpty:ClearAllPoints(); panel.ignEmpty:SetPoint("TOPLEFT", 34, y - 4)
	Options.UpdateIgnoreList()
	y = y - #panel.ignRows * 22
	y = y - 8
	panel.junkBox:Place(top, y); y = y - 22
	top = y + 6
	end
	panel.statsHeader:ClearAllPoints(); panel.statsHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.weekLabel:ClearAllPoints(); panel.weekLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.weekChoice:ClearAllPoints(); panel.weekChoice:SetPoint("TOPLEFT", 130, y)
	panel.resetStats:ClearAllPoints(); panel.resetStats:SetPoint("TOPLEFT", 300, y); y = y - 30
	panel.statsNote:ClearAllPoints(); panel.statsNote:SetPoint("TOPLEFT", 24, y); y = y - 24
	panel.statsBox:Place(top, y); y = y - 22
	top = y + 6
	panel.displayHeader:ClearAllPoints(); panel.displayHeader:SetPoint("TOPLEFT", 16, y); y = y - 32
	panel.iconLabel:ClearAllPoints(); panel.iconLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.iconChoice:ClearAllPoints(); panel.iconChoice:SetPoint("TOPLEFT", 170, y)
	panel.tipLabel:ClearAllPoints(); panel.tipLabel:SetPoint("TOPLEFT", 350, y - 4)
	panel.tipChoice:ClearAllPoints(); panel.tipChoice:SetPoint("TOPLEFT", 470, y); y = y - 32
	panel.styleLabel:ClearAllPoints(); panel.styleLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.styleChoice:ClearAllPoints(); panel.styleChoice:SetPoint("TOPLEFT", 170, y); y = y - 32
	panel.scaleLabel:ClearAllPoints(); panel.scaleLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.scale:ClearAllPoints(); panel.scale:SetPoint("TOPLEFT", 170, y); y = y - 30
	panel.lock:ClearAllPoints(); panel.lock:SetPoint("TOPLEFT", 20, y)
	panel.resetPos:ClearAllPoints(); panel.resetPos:SetPoint("TOPLEFT", 250, y - 3); y = y - 30
	panel.iconNote:ClearAllPoints(); panel.iconNote:SetPoint("TOPLEFT", 24, y); y = y - 24
	panel.showPct:ClearAllPoints(); panel.showPct:SetPoint("TOPLEFT", 20, y); y = y - 30
	panel.iconBox:Place(top, y); y = y - 22
	top = y + 6
	panel.profHeader:ClearAllPoints(); panel.profHeader:SetPoint("TOPLEFT", 16, y); y = y - 30
	panel.profNote:ClearAllPoints(); panel.profNote:SetPoint("TOPLEFT", 24, y); y = y - 30
	panel.profLabel:ClearAllPoints(); panel.profLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.profChoice:ClearAllPoints(); panel.profChoice:SetPoint("TOPLEFT", 170, y)
	panel.profLoad:ClearAllPoints(); panel.profLoad:SetPoint("TOPLEFT", 350, y)
	panel.profDelete:ClearAllPoints(); panel.profDelete:SetPoint("LEFT", panel.profLoad, "RIGHT", 6, 0); y = y - 30
	panel.profSaveInput:ClearAllPoints(); panel.profSaveInput:SetPoint("TOPLEFT", 174, y)
	panel.profSave:ClearAllPoints(); panel.profSave:SetPoint("TOPLEFT", 350, y); y = y - 26
	panel.profCopyInput:ClearAllPoints(); panel.profCopyInput:SetPoint("TOPLEFT", 174, y)
	panel.profCopy:ClearAllPoints(); panel.profCopy:SetPoint("TOPLEFT", 350, y); y = y - 30
	panel.charLabel:ClearAllPoints(); panel.charLabel:SetPoint("TOPLEFT", 24, y - 4)
	panel.charChoice:ClearAllPoints(); panel.charChoice:SetPoint("TOPLEFT", 170, y)
	panel.charCopy:ClearAllPoints(); panel.charCopy:SetPoint("TOPLEFT", 350, y); y = y - 30
	panel.profBox:Place(top, y); y = y - 22
	top = y + 6
	panel.gatesHeader:ClearAllPoints(); panel.gatesHeader:SetPoint("TOPLEFT", 16, y); y = y - 30
	panel.gatesNote:ClearAllPoints(); panel.gatesNote:SetPoint("TOPLEFT", 24, y); y = y - 30
	for i, cb in ipairs(gateChecks) do
		local col = (i - 1) % 2
		local rowN = math.floor((i - 1) / 2)
		cb:ClearAllPoints()
		cb:SetPoint("TOPLEFT", 20 + col * 300, y - rowN * 26)
	end
	y = y - math.ceil(#gateChecks / 2) * 26 - 6
	panel.gatesBox:Place(top, y); y = y - 20
	panel:SetHeight(-y)
end

local function plainName(id)
	local label = ns.Junk.ItemLabel(id)
	return (label:match("%[(.-)%]") or label):lower()
end

-- Fill the 6 visible ignore-list rows from the current scroll position.
function Options.UpdateIgnoreList()
	if not (panel and panel.ignRows and ns.Junk) then return end
	local list = ns.Junk.IgnoredList()
	table.sort(list, function(a, b) return plainName(a) < plainName(b) end)
	local rows = #panel.ignRows
	local offset = 0
	if FauxScrollFrame_Update and FauxScrollFrame_GetOffset then
		FauxScrollFrame_Update(panel.ignScroll, #list, rows, 22)
		offset = FauxScrollFrame_GetOffset(panel.ignScroll) or 0
	end
	for i, row in ipairs(panel.ignRows) do
		local id = list[i + offset]
		row.id = id
		if id then
			row.icon:SetTexture(ns.Junk.ItemIcon(id))
			row.name:SetText(ns.Junk.ItemLabel(id))
			row.icon:Show(); row.name:Show(); row.remove:Show()
		else
			row.icon:Hide(); row.name:Hide(); row.remove:Hide()
		end
	end
	panel.ignEmpty:SetShown(#list == 0)
end

function Options.Refresh()
	if not panel or not panel:IsVisible() or not Data.Ready() then return end
	panel.version:SetText("v" .. Compat.GetAddonVersion() .. "  |  " .. tostring(Data.charKey))

	if not panel.tax:HasFocus() then panel.tax:SetText(tostring(Data.GetTaxPercent())) end
	panel.exMail:SetChecked(Data.GetSetting("excludeOwnMail") and true or false)
	panel.exAH:SetChecked(Data.GetSetting("excludeAHRefunds") and true or false)
	if not panel.loanRepay:HasFocus() then panel.loanRepay:SetText(tostring(Data.GetSetting("loanRepay") or 20)) end
	if not panel.mailPct:HasFocus() then panel.mailPct:SetText(tostring(Data.GetSetting("mailLoanPct") or 20)) end

	local state = Data.char.ledger
	local boxes = state.boxes
	for i, row in ipairs(boxRows) do
		local b = boxes[i]
		if b then
			row.id = b.id
			row.all:SetChecked(b.takeAll and true or false)
			row.first:SetChecked(b.repayFirst and true or false)
			if not row.name:HasFocus() then row.name:SetText(b.name) end
			if not row.split:HasFocus() then row.split:SetText(tostring(b.split)) end
			local typing = false
			for _, key in ipairs({ "gold", "silver", "copper" }) do
				local eb = row.goal[key]
				if type(eb) == "table" and eb.HasFocus and eb:HasFocus() then typing = true end
			end
			if not typing then
				row.goalSilent = true
				MoneyInputFrame_SetCopper(row.goal, b.goal or 0)
				row.goalSilent = false
				for _, key in ipairs({ "gold", "silver", "copper" }) do
					local eb = row.goal[key]
					if type(eb) == "table" and eb.GetText and eb:GetText() == "" then eb:SetText("0") end
				end
			end
			row.overflow:RefreshChoice()
			row:SetShown(true)
		else
			row.id = nil
			row:SetShown(false)
		end
	end
	panel.depositLine:SetText(string.format("Savings (always last) takes the rest: |cffffd000%s%%|r of the tax", tostring(Ledger.DepositSplit(state))))
	local full = #boxes >= MAX_BOX_ROWS
	panel.addBtn:SetEnabled(not full)
	layoutLower(#boxes)

	panel.endChoice:RefreshChoice()
	panel.sfChoice:RefreshChoice()
	-- Off: keep the list, grey it out
	local sfOn = Data.GetSetting("shortfallOn") ~= false
	panel.sfOn:SetChecked(sfOn)
	if panel.sfChoice.SetEnabled then panel.sfChoice:SetEnabled(sfOn) end
	panel.sfAdd:SetEnabled(sfOn)
	for _, r in ipairs(panel.sfRows) do
		r.up:SetEnabled(sfOn); r.down:SetEnabled(sfOn); r.del:SetEnabled(sfOn)
		r.name:SetAlpha(sfOn and 1 or 0.4); r.num:SetAlpha(sfOn and 1 or 0.4)
	end
	panel.modeChoice:RefreshChoice()
	panel.weekChoice:RefreshChoice()
	panel.ahFeeChoice:RefreshChoice()
	panel.profChoice:RefreshChoice()
	panel.charChoice:RefreshChoice()
	panel.incChoice:RefreshChoice()
	MoneyInputFrame_SetCopper(panel.incMin, Data.GetSetting("incomeMin") or 0)
	-- Show 0 rather than empty fields for a zero amount.
	for _, key in ipairs({ "gold", "silver", "copper" }) do
		local eb = panel.incMin[key]
		if type(eb) == "table" and eb.GetText and eb:GetText() == "" and not eb:HasFocus() then eb:SetText("0") end
	end
	panel.incGroup:SetChecked(Data.GetSetting("incomeGroup") ~= false)
	panel.incHide:SetChecked(Data.GetSetting("hideLootLine") and true or false)
	if panel.junkBox then
		panel.junkNoConfirm:SetChecked(not Data.GetSetting("junkNoConfirm"))
		panel.qualChoice:RefreshChoice()
		for _, cb in ipairs(panel.typeChecks) do cb:SetChecked(Data.IsTypeProtected(cb.key)) end
	end
	panel.chatChoice:RefreshChoice()
	panel.soundChoice:RefreshChoice()

	local B = ns.Broker
	panel.iconChoice:RefreshChoice()
	panel.tipChoice:RefreshChoice()
	if panel.scale.RefreshValue then panel.scale:RefreshValue() end
	local floating = B.GetMode() == "floating"
	if panel.scale.SetEnabled then panel.scale:SetEnabled(floating) end
	panel.lock:SetChecked(B.IsLocked())
	panel.showPct:SetChecked(Data.GetSetting("showPercentages") ~= false)
	panel.lock:SetEnabled(floating)
	panel.resetPos:SetEnabled(floating)
	panel.styleChoice:RefreshChoice()
	if panel.styleChoice.SetEnabled then panel.styleChoice:SetEnabled(floating) end
	for _, cb in ipairs(gateChecks) do
		cb:SetChecked(Data.IsGateEnabled(cb.gate))
	end
end

function Options.Install()
	local ok, err = pcall(build)
	if not ok then
		Compat.LogError("options panel", err)
		Options.reason = tostring(err)
		return false
	end
	Options.installed = category ~= nil
	if not Options.installed then Options.reason = "Settings API not found" end
	return Options.installed
end

function Options.Open()
	if InCombatLockdown and InCombatLockdown() then
		Compat.Print("Options can't open during combat.")
		return
	end
	if category and Settings and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	else
		Compat.Print("The options panel isn't available. See /dbox status.")
	end
end
