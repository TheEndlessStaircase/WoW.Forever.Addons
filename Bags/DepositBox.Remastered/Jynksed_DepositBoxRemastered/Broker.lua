--[[
	DepositBox Remastered - Broker.lua

	The "DepositBox Remastered" Databroker feed, plus the icon. Per character
	(saved in char.ui):
		icon.mode     "minimap" | "floating" | "hidden"
		minimap       LibDBIcon's table { minimapPos, hide }
		float         { x, y (CENTER of the button, from screen bottom-left,
		                in the button's own scale), scale, locked }
		tooltipAnchor "AUTO" | "TOP" | "TOPRIGHT" | "RIGHT" | "BOTTOMRIGHT" |
		              "BOTTOM" | "BOTTOMLEFT" | "LEFT" | "TOPLEFT"

	LibDBIcon can only sit on the minimap edge, so "floating" hides it and
	shows our own button (same icon, clicks and tooltip).

	Left-click: Deposit Box window   Right-click: options   Hover: Purse
	The feed text (Bagnon footer, info bars) shows Total Savings.
]]

local addonName, ns = ...

local Broker = {}
ns.Broker = Broker

local Compat = ns.Compat
local Data = ns.Data
local Tracker = ns.Tracker

local FEED_NAME = "DepositBox Remastered"
local ICON = "Interface\\Icons\\INV_Misc_Coin_01"

Broker.installed = false
Broker.minimapInstalled = false
Broker.reason = nil

Broker.MODES = { "minimap", "floating", "hidden" }
Broker.MODE_NAMES = { minimap = "Minimap", floating = "Floating", hidden = "Hidden" }
Broker.ANCHORS = { "AUTO", "TOP", "TOPRIGHT", "RIGHT", "BOTTOMRIGHT", "BOTTOM", "BOTTOMLEFT", "LEFT", "TOPLEFT" }
Broker.ANCHOR_NAMES = {
	AUTO = "Automatic", TOP = "Top", TOPRIGHT = "Top-right", RIGHT = "Right", BOTTOMRIGHT = "Bottom-right",
	BOTTOM = "Bottom", BOTTOMLEFT = "Bottom-left", LEFT = "Left", TOPLEFT = "Top-left",
}

-- tooltip point, owner point for each direction
local ANCHOR_POINTS = {
	TOP = { "BOTTOM", "TOP" },
	TOPRIGHT = { "BOTTOMLEFT", "TOPRIGHT" },
	RIGHT = { "LEFT", "RIGHT" },
	BOTTOMRIGHT = { "TOPLEFT", "BOTTOMRIGHT" },
	BOTTOM = { "TOP", "BOTTOM" },
	BOTTOMLEFT = { "TOPRIGHT", "BOTTOMLEFT" },
	LEFT = { "RIGHT", "LEFT" },
	TOPLEFT = { "BOTTOMRIGHT", "TOPLEFT" },
}

local LDB, DBIcon, feed, floatBtn, purseBox
local lastOwner -- frame whose tooltip we last showed (for live Ctrl updates)

-- ---------------------------------------------------------------------------
-- Per-character settings
-- ---------------------------------------------------------------------------
local function ui()
	return Data.Ready() and Data.char.ui or nil
end

-- Fill in this character's icon settings (first time: start from the old
-- account-wide minimap position / hidden state).
local function ensureSettings()
	local u = ui()
	if not u then return nil end
	if type(u.minimap) ~= "table" then
		local acct = Data.db.minimap or {}
		u.minimap = { minimapPos = acct.minimapPos, hide = false }
		if u.iconMode == nil then
			u.iconMode = acct.hide and "hidden" or "minimap"
		end
	end
	if u.iconMode ~= "minimap" and u.iconMode ~= "floating" and u.iconMode ~= "hidden" then
		u.iconMode = "minimap"
	end
	if type(u.float) ~= "table" then u.float = {} end
	u.float.scale = tonumber(u.float.scale) or 1
	if u.float.scale < 0.5 then u.float.scale = 0.5 elseif u.float.scale > 2 then u.float.scale = 2 end
	u.float.locked = u.float.locked and true or false
	if u.float.style ~= "box" then u.float.style = "icon" end
	if not ANCHOR_POINTS[u.tooltipAnchor or ""] then u.tooltipAnchor = "AUTO" end
	return u
end

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------
local function placeTooltip(tt, owner)
	local u = ui()
	local dir = u and u.tooltipAnchor or "AUTO"
	tt:SetOwner(owner, "ANCHOR_NONE")
	tt:ClearAllPoints()
	local pts = ANCHOR_POINTS[dir]
	if not pts then
		-- Automatic: open toward the middle of the screen.
		local x, y = owner:GetCenter()
		local sx, sy = UIParent:GetCenter()
		local s = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
		x, y = (x or 0) * s, (y or 0) * s
		local v = (y > sy) and "TOP" or "BOTTOM"
		local h = (x > sx) and "RIGHT" or "LEFT"
		local vOther = (v == "TOP") and "BOTTOM" or "TOP"
		pts = { v .. h, vOther .. h }
	end
	tt:SetPoint(pts[1], owner, pts[2])
end

-- expanded = also show the Deposit Box total (Ctrl held, or the purse box).
local function fillTooltip(tt, expanded)
	if not Data.Ready() then
		tt:AddLine("Purse", 1, 0.82, 0)
		tt:AddLine("Not ready yet", 0.7, 0.7, 0.7)
		return
	end
	tt:AddDoubleLine("Purse", Compat.FormatMoney(Tracker.GetPurse()), 1, 0.82, 0, 1, 1, 1)
	if expanded then
		tt:AddDoubleLine("Deposit Box", Compat.FormatMoney(Tracker.GetTotalSavings()), 1, 0.82, 0, 1, 1, 1)
		-- The boxes inside it (names and values only), Savings last.
		local boxes = Tracker.GetBoxes()
		if #boxes > 0 then
			for _, b in ipairs(boxes) do
				tt:AddDoubleLine("    " .. b.name, Compat.FormatMoney(b.balance), 0.9, 0.77, 0.42, 1, 1, 1)
			end
			tt:AddDoubleLine("    Savings", Compat.FormatMoney(Tracker.GetDeposit()), 0.9, 0.77, 0.42, 1, 1, 1)
		end
		-- Loans (0.9.8): lender » borrower, amount still owed.
		local loans = Tracker.GetLoans()
		if #loans > 0 then
			tt:AddLine("Loans", 1, 0.82, 0)
			for _, l in ipairs(loans) do
				tt:AddDoubleLine("    " .. Tracker.SourceName(l.lender) .. " |cff9d9d9d\194\187|r " .. Tracker.SourceName(l.borrower),
					Compat.FormatMoney(l.owed), 0.9, 0.77, 0.42, 1, 1, 1)
			end
		end
	end
	local src = Tracker.GetPayFrom()
	if src then
		tt:AddLine("Paying from: " .. Tracker.SourceName(src), 0.4, 1, 0.4)
	end
end

local function onEnter(owner)
	local tt = GameTooltip
	lastOwner = owner
	placeTooltip(tt, owner)
	local expanded = (purseBox ~= nil and owner == purseBox) or (IsControlKeyDown and IsControlKeyDown())
	fillTooltip(tt, expanded)
	tt:Show()
end

local function onLeave()
	lastOwner = nil
	GameTooltip:Hide()
end

-- Pressing / releasing Ctrl while hovering: redraw the tooltip straight away.
local modFrame = CreateFrame("Frame")
pcall(modFrame.RegisterEvent, modFrame, "MODIFIER_STATE_CHANGED")
modFrame:SetScript("OnEvent", function()
	if lastOwner and GameTooltip:IsShown() and GameTooltip:GetOwner() == lastOwner then
		Compat.Try("tooltip ctrl", onEnter, lastOwner)
	end
end)

local function onClick(_, button)
	if button == "LeftButton" and IsAltKeyDown() and ns.Junk then
		-- Alt + Left-click (DepositBox Junk loaded): destroy the cheapest item.
		Compat.Try("junk delete", ns.Junk.Run)
		return
	end
	if button == "RightButton" then
		if ns.Options and ns.Options.Open then ns.Options.Open() end
	else
		if ns.UI then ns.UI.Toggle() end
	end
end

Broker.FillTooltip = fillTooltip -- for tests

-- ---------------------------------------------------------------------------
-- Floating button
-- ---------------------------------------------------------------------------
-- The floating thing currently in use: the coin icon or the purse box
-- (both share one position, size and lock).
local function activeFloat()
	local u = ui()
	if u and u.float.style == "box" then return purseBox end
	return floatBtn
end

local function saveFloat(frame)
	local u = ui()
	frame = frame or activeFloat()
	if not (u and frame) then return end
	local x, y = frame:GetCenter()
	u.float.x, u.float.y = x, y
end

local function placeFloat(frame)
	local u = ui()
	frame = frame or activeFloat()
	if not (u and frame) then return end
	frame:SetScale(u.float.scale)
	frame:ClearAllPoints()
	if u.float.x and u.float.y then
		frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", u.float.x, u.float.y)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

local function dragStart(self)
	local u = ui()
	if u and not u.float.locked then
		GameTooltip:Hide()
		self:StartMoving()
	end
end

local function dragStop(self)
	self:StopMovingOrSizing()
	saveFloat(self)
	placeFloat(self)
end

local function buildFloat()
	if floatBtn then return floatBtn end
	local b = CreateFrame("Button", "DepositBoxRemasteredFloatButton", UIParent)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetClampedToScreen(true)
	b:SetMovable(true)
	b:EnableMouse(true)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture(136477) -- Interface\Minimap\UI-Minimap-ZoomButton-Highlight

	local overlay = b:CreateTexture(nil, "OVERLAY")
	overlay:SetSize(53, 53)
	overlay:SetTexture(136430) -- Interface\Minimap\MiniMap-TrackingBorder
	overlay:SetPoint("TOPLEFT")
	local background = b:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture(136467) -- Interface\Minimap\UI-Minimap-Background
	background:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	icon:SetPoint("TOPLEFT", 7, -6)

	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", onEnter)
	b:SetScript("OnLeave", onLeave)
	b:SetScript("OnDragStart", dragStart)
	b:SetScript("OnDragStop", dragStop)
	b:Hide()
	floatBtn = b
	return b
end

-- ---------------------------------------------------------------------------
-- Floating purse box: a small tooltip-style box showing the Purse (0.7.6)
-- ---------------------------------------------------------------------------
local function updatePurseBox()
	if not (purseBox and Data.Ready()) then return end
	local src = Tracker.GetPayFrom()
	local text = "|cffffd100Purse|r  " .. Compat.FormatMoney(Tracker.GetPurse())
	if src then
		text = text .. "  |cff40ff40(paying from " .. Tracker.SourceName(src) .. ")|r"
	end
	purseBox.text:SetText(text)
	local w = purseBox.text:GetStringWidth() or 100
	purseBox:SetSize(math.max(60, w + 20), 24)
end

local function buildPurseBox()
	if purseBox then return purseBox end
	local b = CreateFrame("Button", "DepositBoxRemasteredPurseBox", UIParent)
	b:SetSize(120, 24)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetClampedToScreen(true)
	b:SetMovable(true)
	b:EnableMouse(true)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	-- tooltip-style look: dark background, thin grey border
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.03, 0.03, 0.06, 0.85)
	local edges = {}
	for i = 1, 4 do
		edges[i] = b:CreateTexture(nil, "BORDER")
		edges[i]:SetColorTexture(0.55, 0.55, 0.6, 0.9)
	end
	edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("CENTER")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", onEnter)
	b:SetScript("OnLeave", onLeave)
	b:SetScript("OnDragStart", dragStart)
	b:SetScript("OnDragStop", dragStop)
	b:Hide()
	purseBox = b
	return b
end

-- ---------------------------------------------------------------------------
-- Mode / settings
-- ---------------------------------------------------------------------------
function Broker.Apply()
	local u = ensureSettings()
	if not u then return end
	local mode = u.iconMode

	if Broker.minimapInstalled then
		u.minimap.hide = (mode ~= "minimap")
		if mode == "minimap" then DBIcon:Show(FEED_NAME) else DBIcon:Hide(FEED_NAME) end
	end

	buildFloat()
	buildPurseBox()
	floatBtn:Hide()
	purseBox:Hide()
	if mode == "floating" then
		local f = activeFloat()
		placeFloat(f)
		if f == purseBox then updatePurseBox() end
		f:Show()
	end
end

function Broker.GetFloatStyle()
	local u = ensureSettings()
	return u and u.float.style or "icon"
end

function Broker.SetFloatStyle(style)
	local u = ensureSettings()
	if not u or (style ~= "icon" and style ~= "box") then return false end
	u.float.style = style
	Broker.Apply()
	return true
end

Broker.FLOAT_STYLES = { "icon", "box" }
Broker.FLOAT_STYLE_NAMES = { icon = "Icon", box = "Purse box" }

function Broker.GetMode()
	local u = ensureSettings()
	return u and u.iconMode or "minimap"
end

function Broker.SetMode(mode)
	local u = ensureSettings()
	if not u or not Broker.MODE_NAMES[mode] then return false end
	u.iconMode = mode
	Broker.Apply()
	return true
end

function Broker.GetTooltipAnchor()
	local u = ensureSettings()
	return u and u.tooltipAnchor or "AUTO"
end

function Broker.SetTooltipAnchor(dir)
	local u = ensureSettings()
	if not u or not Broker.ANCHOR_NAMES[dir] then return false end
	u.tooltipAnchor = dir
	return true
end

function Broker.GetScale()
	local u = ensureSettings()
	return u and u.float.scale or 1
end

-- Change scale but keep the button's centre where it is on screen.
function Broker.SetScale(scale)
	local u = ensureSettings()
	if not u then return end
	scale = tonumber(scale) or 1
	if scale < 0.5 then scale = 0.5 elseif scale > 2 then scale = 2 end
	local old = u.float.scale
	if u.float.x and u.float.y and old and old > 0 then
		u.float.x = u.float.x * old / scale
		u.float.y = u.float.y * old / scale
	end
	u.float.scale = scale
	local f = activeFloat()
	if f and f:IsShown() then placeFloat(f) end
end

function Broker.IsLocked()
	local u = ensureSettings()
	return u and u.float.locked or false
end

function Broker.SetLocked(locked)
	local u = ensureSettings()
	if u then u.float.locked = locked and true or false end
end

function Broker.ResetFloat()
	local u = ensureSettings()
	if not u then return end
	u.float.x, u.float.y = nil, nil
	if activeFloat() then placeFloat() end
end

-- Kept for older callers (/dbox minimap).
function Broker.IsMinimapShown()
	return Broker.GetMode() == "minimap"
end

function Broker.SetMinimapShown(show)
	return Broker.SetMode(show and "minimap" or "hidden")
end

-- ---------------------------------------------------------------------------
-- Install (feed at load) + per-character setup (at login)
-- ---------------------------------------------------------------------------
function Broker.Install()
	if not LibStub then
		Broker.reason = "LibStub missing"
		return false
	end
	LDB = LibStub("LibDataBroker-1.1", true)
	if not LDB then
		Broker.reason = "LibDataBroker-1.1 missing"
		return false
	end
	feed = LDB:NewDataObject(FEED_NAME, {
		type = "data source",
		label = "Deposit Box",
		text = "-",
		icon = ICON,
		OnClick = onClick,
		OnEnter = onEnter,
		OnLeave = onLeave,
	})
	if not feed then
		Broker.reason = "feed name already taken"
		return false
	end
	Broker.installed = true
	DBIcon = LibStub("LibDBIcon-1.0", true)
	if not DBIcon then
		Broker.reason = "LibDBIcon-1.0 missing (no minimap icon)"
	end
	return true
end

-- Called at login, once the character is known.
function Broker.SetupCharacter()
	local u = ensureSettings()
	if not u or not feed then return end
	if DBIcon then
		local ok, err = pcall(function()
			if DBIcon:IsRegistered(FEED_NAME) then
				DBIcon:Refresh(FEED_NAME, u.minimap)
			else
				DBIcon:Register(FEED_NAME, feed, u.minimap)
			end
		end)
		if ok then
			Broker.minimapInstalled = true
		else
			Compat.LogError("minimap icon", err)
			Broker.reason = "minimap icon failed: " .. tostring(err)
		end
	end
	Broker.Apply()
	Broker.Refresh()
end

function Broker.Refresh()
	Compat.Try("purse box", updatePurseBox)
	if not feed then return end
	if Data.Ready() then
		feed.text = Compat.FormatMoney(Tracker.GetTotalSavings())
	else
		feed.text = "-"
	end
end
