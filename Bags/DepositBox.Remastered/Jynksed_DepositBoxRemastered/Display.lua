--[[
	DepositBox Remastered - Display.lua

	Makes Blizzard's player money displays (bags, merchant window, etc.)
	show only the Purse (gold that isn't in your savings).

	Blizzard draws every money frame through MoneyFrame_Update(frame, money)
	(Blizzard_MoneyFrame/Mainline/MoneyFrame.lua, Forever 1.60.1). We post-hook
	it and, for "PLAYER" frames showing the player's own gold, rewrite only
	the coin TEXT and widths.

	0.1.1: we no longer call MoneyFrame_Update ourselves. Running Blizzard's
	money code from addon code writes addon-tainted values into Blizzard's
	frame tables (BagBrother's author warns about exactly this). Calling
	widget methods (SetText/SetWidth/Show/Hide) doesn't write Lua fields, and
	everything we remember about a frame lives in our own table.

	GetMoney() itself is never overridden, so other addons and Blizzard code
	still see the real total.
]]

local addonName, ns = ...

local Display = {}
ns.Display = Display

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local floor = math.floor

Display.installed = false
Display.reason = nil

-- frame -> what Blizzard last drew there (kept OUT of the frame's own table)
local state = setmetatable({}, { __mode = "k" })

local function getFrame(frameOrName)
	if type(frameOrName) == "table" then return frameOrName end
	if type(frameOrName) == "string" then return _G[frameOrName] end
	return nil
end

local function visibleWidth(b)
	return b:IsShown() and b:GetWidth() or 0
end

-- Snapshot Blizzard's layout right after it drew the real amount.
local function capture(frame, money)
	local gb, sb, cb = frame.GoldButton, frame.SilverButton, frame.CopperButton
	local st = {
		money = money,
		frameWidth = frame:GetWidth(),
		buttonsWidth = visibleWidth(gb) + visibleWidth(sb) + visibleWidth(cb),
		goldShown = gb:IsShown(),
		silverShown = sb:IsShown(),
		goldExtra = math.max(0, gb:GetWidth() - gb:GetTextWidth()),
		silverExtra = math.max(0, sb:GetWidth() - sb:GetTextWidth()),
		copperExtra = math.max(0, cb:GetWidth() - cb:GetTextWidth()),
	}
	state[frame] = st
	return st
end

local function setButton(button, text, extra)
	button:SetText(text)
	button:SetWidth(button:GetTextWidth() + extra)
end

-- Redraw a frame's coins for `shown` copper, using Blizzard's last layout.
local function rewrite(frame, st, shown)
	local gb, sb, cb = frame.GoldButton, frame.SilverButton, frame.CopperButton
	if shown < 0 then shown = 0 end

	local g = floor(shown / 10000)
	local s = floor((shown % 10000) / 100)
	local c = shown % 100

	-- Colour-blind mode draws the symbols as text instead of icons.
	local gs, ss, cs = "", "", ""
	if frame.colorblind then
		gs, ss, cs = GOLD_AMOUNT_SYMBOL or "g", SILVER_AMOUNT_SYMBOL or "s", COPPER_AMOUNT_SYMBOL or "c"
	end

	local goldText = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)) .. gs
	setButton(gb, goldText, st.goldExtra)
	setButton(sb, s .. ss, st.silverExtra)
	setButton(cb, c .. cs, st.copperExtra)

	-- Never show a coin Blizzard chose to hide (e.g. no room); hide the
	-- ones the smaller amount no longer needs.
	gb:SetShown(st.goldShown and g > 0)
	sb:SetShown(st.silverShown and (g > 0 or s > 0))

	local newButtons = visibleWidth(gb) + visibleWidth(sb) + visibleWidth(cb)
	frame:SetWidth(math.max(1, st.frameWidth - st.buttonsWidth + newButtons))
end

-- The Purse, plus the box chosen in Pay from (0.9.12): what you can spend.
local function shownAmount(realMoney)
	local state = Data.char.ledger
	local shown = realMoney - Ledger.TotalSavings(state)
	if shown < 0 then shown = 0 end
	local src = ns.Tracker and ns.Tracker.GetPayFrom and ns.Tracker.GetPayFrom()
	if src then shown = shown + (Ledger.BalanceOf(state, 0, src) or 0) end
	if shown > realMoney then shown = realMoney end
	return shown
end
Display.ShownAmount = shownAmount -- for tests

local function onMoneyFrameUpdate(frameOrName, money)
	if not Data.Ready() then return end

	local frame = getFrame(frameOrName)
	if not frame or frame.moneyType ~= "PLAYER" then return end
	if not (frame.GoldButton and frame.SilverButton and frame.CopperButton) then return end

	-- Only touch it if it's really showing the player's own gold.
	money = money or 0
	if money ~= Compat.GetDisplayedPlayerMoney() then return end

	local st = capture(frame, money)
	if Ledger.TotalSavings(Data.char.ledger) > 0 then
		rewrite(frame, st, shownAmount(money))
	end
end

-- ---------------------------------------------------------------------------
-- Auction House window (0.9.3). Forever 1.60.1 Blizzard_AuctionHouseUI:
-- AuctionHouseFrameMixin:UpdateMoneyFrame() does
--     self.MoneyFrameBorder.MoneyFrame:SetAmount(GetMoney())
-- (a MoneyDisplayFrame, not a player MoneyFrame), so it showed total gold.
-- We post-hook it and redraw the Purse. Display only; buying is untouched.
-- ---------------------------------------------------------------------------
local function ahMoneyFrame()
	local ah = _G.AuctionHouseFrame
	local border = ah and ah.MoneyFrameBorder
	return border and border.MoneyFrame
end

local function updateAH()
	if not Data.Ready() then return end
	local mf = ahMoneyFrame()
	if mf and mf.SetAmount then mf:SetAmount(shownAmount(Compat.GetMoney())) end
end

local function hookAH()
	if Display.ahHooked then return true end
	local ah = _G.AuctionHouseFrame
	if not (ah and type(ah.UpdateMoneyFrame) == "function") then return false end
	hooksecurefunc(ah, "UpdateMoneyFrame", function() Compat.Try("ah money", updateAH) end)
	Display.ahHooked = true
	if ah:IsShown() then Compat.Try("ah money", updateAH) end
	return true
end

local ahWatch = CreateFrame("Frame")
ahWatch:RegisterEvent("ADDON_LOADED")
ahWatch:SetScript("OnEvent", function(self, _, name)
	if name == "Blizzard_AuctionHouseUI" or (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI")) then
		if Compat.Try("ah hook", hookAH) and Display.ahHooked then self:UnregisterEvent("ADDON_LOADED") end
	end
end)

function Display.Install()
	local ok, err = Compat.HookSecure("MoneyFrame_Update", function(...)
		Compat.Try("display hook", onMoneyFrameUpdate, ...)
	end)
	if not ok then
		Display.reason = err
		return false
	end
	Display.installed = true
	return true
end

-- After a transfer or tax: redraw every player money frame we know about,
-- from our own snapshot (no Blizzard code runs).
function Display.Refresh()
	if not Data.Ready() then return end
	-- Auction House gold (its own display, see above)
	local ah = _G.AuctionHouseFrame
	if Display.ahHooked and ah and ah:IsShown() then Compat.Try("ah money", updateAH) end
	if not Display.installed then return end
	for frame, st in pairs(state) do
		if frame:IsVisible() then
			Compat.Try("display refresh", rewrite, frame, st, shownAmount(st.money))
		end
	end
end
