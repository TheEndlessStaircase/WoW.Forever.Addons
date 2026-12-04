--[[
	DepositBox Remastered - UI/PayBar.lua  (0.9.12)

	A small "Pay from" dropdown shown on every gated shop/service window, so
	you can pick which box pays (and whether it's a loan) right where you buy.
	It is the same setting as the Pay from button and "as loan" tick in the
	DepositBox window. Closing the shop window goes back to the Purse.

	Placement (checked against Forever 1.60.1 UI source, branch forever):
		trainer   inside, between the gold box and the Train button
		          (ClassTrainerFrame.TrainButton, Blizzard_TrainerUI)
		merchant  inside the bottom-left inset when the vendor has no extra
		          currencies (MerchantExtraCurrencyInset hidden), else below
		barber    above the Accept button (BarberShopFrame.AcceptButton)
		others    a small panel under the window's bottom-left corner
		          (under the tab row on windows with bottom tabs, 0.9.13)
		          (MailFrame, TradeFrame, TaxiFrame / FlightMapFrame,
		          BankFrame, GuildBankFrame, AuctionHouseFrame, StableFrame,
		          GossipFrame on a paid option, QuestFrame on a gold quest)
		no window (a bag addon replaced it): a floating panel, drag to move.

	Open/close tracking: each kind is "open" between its show and close
	events; the bar sits on the most recent one. Closing a shop window puts
	Pay from back to the Purse (gossip/quest only when they showed the bar).
]]

local addonName, ns = ...

local PayBar = {}
ns.PayBar = PayBar

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local function G(name) return _G[name] end

-- kind -> definition. `soft` kinds (gossip/quest) only count once opened by
-- their own event; a close of a kind that never opened still ends Pay from
-- for the real shop windows (same as before 0.9.12).
local KINDS = {
	merchant  = { open = { "MERCHANT_SHOW" }, close = { "MERCHANT_CLOSED" }, tabs = true, place = "merchant",
		host = function() return G("MerchantFrame") end },
	trainer   = { open = { "TRAINER_SHOW" }, close = { "TRAINER_CLOSED" }, place = "trainer",
		host = function() return G("ClassTrainerFrame") end },
	taxi      = { open = { "TAXIMAP_OPENED" }, close = { "TAXIMAP_CLOSED" },
		host = function()
			local f = G("FlightMapFrame")
			if f and f:IsShown() then return f end
			return G("TaxiFrame")
		end },
	mail      = { open = { "MAIL_SHOW" }, close = { "MAIL_CLOSED" }, tabs = true, host = function() return G("MailFrame") end },
	trade     = { open = { "TRADE_SHOW" }, close = { "TRADE_CLOSED" }, host = function() return G("TradeFrame") end },
	bank      = { open = { "BANKFRAME_OPENED" }, close = { "BANKFRAME_CLOSED" }, tabs = true, mayFloat = true, host = function() return G("BankFrame") end },
	guildbank = { open = { "GUILDBANKFRAME_OPENED" }, close = { "GUILDBANKFRAME_CLOSED" }, tabs = true, mayFloat = true, host = function() return G("GuildBankFrame") end },
	auction   = { open = { "AUCTION_HOUSE_SHOW" }, close = { "AUCTION_HOUSE_CLOSED" }, tabs = true, host = function() return G("AuctionHouseFrame") end },
	barber    = { open = { "BARBER_SHOP_OPEN" }, close = { "BARBER_SHOP_CLOSE" }, place = "barber",
		host = function() return G("BarberShopFrame") end },
	stable    = { open = { "PET_STABLE_SHOW" }, close = { "PET_STABLE_CLOSED" }, host = function() return G("StableFrame") end },
	gossip    = { open = { "GOSSIP_CONFIRM", "CONFIRM_TALENT_WIPE" }, close = { "GOSSIP_CLOSED", "GOSSIP_CONFIRM_CANCEL" }, soft = true,
		host = function() return G("GossipFrame") end },
	quest     = { open = { "QUEST_PROGRESS" }, close = { "QUEST_FINISHED" }, soft = true,
		host = function() return G("QuestFrame") end,
		wants = function() return type(GetQuestMoneyToGet) == "function" and (GetQuestMoneyToGet() or 0) > 0 end },
}
PayBar.KINDS = KINDS

local active = {}   -- kind -> order opened
local order = 0
local bar

-- ---------------------------------------------------------------------------
-- Choices
-- ---------------------------------------------------------------------------
local function places()
	local list = { "purse" }
	if Data.Ready() then
		local st = Data.char.ledger
		for _, b in ipairs(st.boxes) do table.insert(list, b.id) end
		table.insert(list, "deposit")
	end
	return list
end

local function balance(where)
	if not Data.Ready() then return 0 end
	if where == "purse" then return Ledger.Spendable(Data.char.ledger, Compat.GetMoney()) end
	return Ledger.BalanceOf(Data.char.ledger, 0, where) or 0
end

local function current() return ns.Tracker.GetPayFrom() or "purse" end

local function label()
	local cur = current()
	local name = ns.Tracker.SourceName(cur)
	if cur == "purse" then return name end
	if Data.GetSetting("asLoan") then name = name .. " (loan)" end
	return "|cff40ff40" .. name .. "|r"
end
PayBar.Label = label

local function choose(where)
	ns.Tracker.SetPayFrom(where)
end

local function toggleLoan()
	Data.SetSetting("asLoan", not Data.GetSetting("asLoan"))
	ns.Tracker.AfterChange()
end

local function showTip(owner)
	if not Data.Ready() then return end
	local cur = current()
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText("Pay from")
	local purse = balance("purse")
	GameTooltip:AddDoubleLine("Purse", Compat.FormatMoney(purse), 1, 1, 1, 1, 1, 1)
	if cur ~= "purse" then
		local b = balance(cur)
		GameTooltip:AddDoubleLine(ns.Tracker.SourceName(cur), Compat.FormatMoney(b), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("You can spend", Compat.FormatMoney(purse + b), 0.25, 1, 0.25, 0.25, 1, 0.25)
		if Data.GetSetting("asLoan") then
			GameTooltip:AddLine("Recorded as a loan the Purse owes " .. ns.Tracker.SourceName(cur) .. ".", 0.8, 0.8, 0.8, true)
		end
	end
	GameTooltip:AddLine("Purchases come out of the chosen box first, then your purse. Goes back to Purse when you close this window.", 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------
local function makeDropdown(parent)
	local ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if ok and dd and dd.SetupMenu then
		dd:SetupMenu(function(_, root)
			for _, where in ipairs(places()) do
				local text = ns.Tracker.SourceName(where) .. "  |cffd0d0d0" .. Compat.FormatMoney(balance(where)) .. "|r"
				root:CreateRadio(text, function(x) return current() == x end, function(x) choose(x) end, where)
			end
			if root.CreateDivider then root:CreateDivider() end
			if root.CreateCheckbox then
				root:CreateCheckbox("as loan", function() return Data.GetSetting("asLoan") and true or false end, toggleLoan)
			end
		end)
		if dd.SetSelectionText then dd:SetSelectionText(function() return label() end) end
		function dd:RefreshChoice()
			if self.GenerateMenu then self:GenerateMenu() end
			if not self.SetSelectionText and self.SetText then self:SetText(label()) end
		end
		dd:HookScript("OnEnter", function(self) showTip(self) end)
		dd:HookScript("OnLeave", function() GameTooltip:Hide() end)
		return dd
	end
	-- Fallback: click = next, right-click = previous, shift+click = loan on/off.
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetHeight(22)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(_, button)
		if IsShiftKeyDown and IsShiftKeyDown() then toggleLoan() return end
		local list, cur, idx = places(), current(), 1
		for i, v in ipairs(list) do if v == cur then idx = i end end
		idx = idx + (button == "RightButton" and -1 or 1)
		if idx > #list then idx = 1 elseif idx < 1 then idx = #list end
		choose(list[idx])
	end)
	b:SetScript("OnEnter", function(self)
		showTip(self)
		GameTooltip:AddLine("Click: next  Right-click: previous  Shift+click: loan on/off", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	function b:RefreshChoice() self:SetText(label()) end
	return b
end

local function build()
	if bar then return bar end
	local ok, f = pcall(CreateFrame, "Frame", "DepositBoxPayBar", UIParent, "BackdropTemplate")
	if not ok or not f then f = CreateFrame("Frame", "DepositBoxPayBar", UIParent) end
	bar = f
	bar:Hide()
	bar:SetSize(200, 34)
	bar:EnableMouse(true)
	if bar.SetBackdrop then
		bar.backdropInfo = {
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
		}
	end
	bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	bar.label:SetPoint("LEFT", 10, 0)
	bar.label:SetText("Pay from")
	bar.dd = makeDropdown(bar)

	-- Floating panel can be dragged; its spot is remembered.
	bar:SetMovable(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function(self) if self.floating then self:StartMoving() end end)
	bar:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self.floating then
			local p, _, rp, x, y = self:GetPoint()
			Data.SetSetting("payBarPos", { p, rp, x, y })
		end
	end)
	return bar
end

-- inside = just the dropdown on the host; panel = backdrop + label.
local function style(panel, ddWidth)
	if bar.SetBackdrop then
		if panel then
			bar:SetBackdrop(bar.backdropInfo)
			bar:SetBackdropColor(0, 0, 0, 0.9)
			bar:SetBackdropBorderColor(0.8, 0.65, 0.2, 1)
		else
			bar:SetBackdrop(nil)
		end
	end
	bar.label:SetShown(panel)
	bar.dd:ClearAllPoints()
	bar.dd:SetWidth(ddWidth)
	if panel then
		bar.dd:SetPoint("LEFT", bar.label, "RIGHT", 8, 0)
		bar:SetSize((bar.label:GetStringWidth() or 60) + ddWidth + 28, 34)
	else
		bar.dd:SetPoint("CENTER")
		bar:SetSize(ddWidth, 26)
	end
end

local function attach(host)
	bar:SetParent(host)
	if host.GetFrameStrata then bar:SetFrameStrata(host:GetFrameStrata() or "HIGH") end
	bar:SetFrameLevel(((host.GetFrameLevel and host:GetFrameLevel()) or 1) + 20)
	bar:ClearAllPoints()
	bar.floating = false
end

local function placeOn(kind, host)
	local def = KINDS[kind]
	attach(host)
	local how = def.place
	if how == "trainer" and host.TrainButton then
		style(false, 100)
		bar:SetPoint("RIGHT", host.TrainButton, "LEFT", -6, 0)
		PayBar.placed = "trainer"
	elseif how == "merchant" and not (G("MerchantExtraCurrencyInset") and G("MerchantExtraCurrencyInset"):IsShown()) then
		style(false, 156)
		bar:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 9, 4)
		PayBar.placed = "merchant"
	elseif how == "barber" and host.AcceptButton then
		style(true, 150)
		bar:SetPoint("BOTTOMRIGHT", host.AcceptButton, "TOPRIGHT", 0, 8)
		PayBar.placed = "barber"
	else
		style(true, 150)
		-- Windows with tabs along the bottom (AH, mail, bank, guild bank,
		-- vendor): go under the tab row so the tabs stay clickable (0.9.13).
		local below = def.tabs and -34 or -2
		bar:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, below)
		PayBar.placed = def.tabs and "under tabs" or "below"
	end
end

local function placeFloating()
	bar:SetParent(UIParent)
	bar:SetFrameStrata("DIALOG")
	bar:ClearAllPoints()
	style(true, 150)
	local pos = Data.GetSetting("payBarPos")
	if type(pos) == "table" and pos[1] then
		bar:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0)
	else
		bar:SetPoint("TOP", UIParent, "TOP", 0, -140)
	end
	bar.floating = true
	PayBar.placed = "floating"
end

-- Show the bar on the most recently opened window.
function PayBar.Update()
	if not Data.Ready() then return end
	build()
	-- Forget windows that aren't showing (a missed close event). Bank and
	-- guild bank may be replaced by a bag addon, so those stay (floating).
	for kind in pairs(active) do
		if not KINDS[kind].mayFloat then
			local h = KINDS[kind].host()
			if not (h and h.IsShown and h:IsShown()) then active[kind] = nil end
		end
	end
	local best, bestOrder
	for kind, o in pairs(active) do
		if not bestOrder or o > bestOrder then best, bestOrder = kind, o end
	end
	if not best then
		bar:Hide()
		PayBar.kind = nil
		return
	end
	PayBar.kind = best
	local host = KINDS[best].host()
	if host and host:IsShown() then
		placeOn(best, host)
	else
		placeFloating()
	end
	bar.dd:RefreshChoice()
	bar:Show()
end

function PayBar.Refresh()
	if bar and bar:IsShown() then bar.dd:RefreshChoice() end
end

function PayBar.IsOpen(kind)
	if kind then return active[kind] ~= nil end
	return next(active) ~= nil
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local function onOpen(kind)
	local def = KINDS[kind]
	if def.wants and not def.wants() then return end
	order = order + 1
	active[kind] = order
	-- Let Blizzard show/lay out its window first.
	C_Timer.After(0, function() Compat.Try("pay bar", PayBar.Update) end)
end

-- Closing a shop window ends Pay from (as before 0.9.12). Gossip and quest
-- windows only do if they were showing the bar (a paid option / gold
-- quest), so talking to an NPC before their shop opens keeps your choice.
local function onClose(kind)
	local def = KINDS[kind]
	local was = active[kind] ~= nil
	active[kind] = nil
	if def.soft and not was then return end
	ns.Tracker.ClearPayFrom()
	C_Timer.After(0, function() Compat.Try("pay bar close", PayBar.Update) end)
end

local evMap = {}
local events = CreateFrame("Frame")
for kind, def in pairs(KINDS) do
	for _, e in ipairs(def.open) do evMap[e] = evMap[e] or {}; table.insert(evMap[e], { kind, onOpen }) end
	for _, e in ipairs(def.close) do evMap[e] = evMap[e] or {}; table.insert(evMap[e], { kind, onClose }) end
end
evMap.PLAYER_ENTERING_WORLD = { { nil, function()
	for k in pairs(active) do active[k] = nil end
	if bar then bar:Hide() end
end } }
for e in pairs(evMap) do
	-- pcall: an event this client doesn't have must not stop the rest.
	pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, e)
	for _, h in ipairs(evMap[e] or {}) do
		Compat.Try(e, h[2], h[1])
	end
end)
