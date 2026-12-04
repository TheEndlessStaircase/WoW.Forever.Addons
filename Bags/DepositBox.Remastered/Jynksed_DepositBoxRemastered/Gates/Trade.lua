--[[
	DepositBox Remastered - Gates/Trade.lua

	The trade window. Trade money functions (C_TradeInfo.*) and AcceptTrade
	are restricted, so we don't wrap them. Instead, whenever the gold you've
	put into a trade is more than your bag can cover, the Trade button is
	disabled (Blizzard does the same thing when you offer more than you own).

	Hooks: TradeFrameTradeButton_Enable (Blizzard re-enables the button on
	trade updates) + trade/money events.
]]

local addonName, ns = ...
local Gates = ns.Gates
local Compat = ns.Compat
local Data = ns.Data

local NAME = "trade"

local lastBlockedAmount = 0

local function check()
	if not Data.Ready() or not Gates.IsInstalled(NAME) or not Data.IsGateEnabled(NAME) then return end
	local button = _G.TradeFrameTradeButton
	if not button or not (TradeFrame and TradeFrame:IsShown()) then
		lastBlockedAmount = 0
		return
	end
	local offered = (GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
	local spendable = Gates.GetSpendingPower() or 0
	if offered > 0 and offered > spendable then
		button:Disable()
		if offered ~= lastBlockedAmount then
			lastBlockedAmount = offered
			Gates.Block(NAME, offered)
		end
	else
		lastBlockedAmount = 0
	end
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
	Compat.Try("trade check", check)
end)

Gates.Register({
	name = NAME,
	label = "Trade window gold",
	install = function()
		if not _G.TradeFrameTradeButton then return false, "TradeFrameTradeButton not found" end
		if type(_G.GetPlayerTradeMoney) ~= "function" then return false, "GetPlayerTradeMoney not found" end
		local ok, err = Compat.HookSecure("TradeFrameTradeButton_Enable", function()
			Compat.Try("trade check", check)
		end)
		if not ok then return false, err end
		for _, e in ipairs({ "TRADE_SHOW", "TRADE_UPDATE", "PLAYER_TRADE_MONEY", "TRADE_MONEY_CHANGED", "TRADE_ACCEPT_UPDATE" }) do
			pcall(events.RegisterEvent, events, e)
		end
		return true
	end,
	onMoneyChanged = check,
})

-- Re-check right away when the Deposit Box changes (transfer in the window).
ns.TradeGateCheck = check
