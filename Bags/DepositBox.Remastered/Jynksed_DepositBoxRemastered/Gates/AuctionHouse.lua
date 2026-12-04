--[[
	DepositBox Remastered - Gates/AuctionHouse.lua

	Blizzard_AuctionHouseUI (loads on demand; the C_AuctionHouse API exists
	from login), Forever 1.60.1:
		C_AuctionHouse.PlaceBid(auctionID, amount)          bids AND buyouts
		C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, qty)
		    price arrives first in COMMODITY_PRICE_UPDATED(unit, total)
		C_AuctionHouse.PostItem(item, duration, qty, bid, buyout)   deposit:
		    C_AuctionHouse.CalculateItemDeposit(item, duration, qty)
		C_AuctionHouse.PostCommodity(item, duration, qty, unitPrice) deposit:
		    C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, qty)
	Posting returns true/false to Blizzard's UI; a blocked post returns false
	so the sell frame resets cleanly.
]]

local addonName, ns = ...
local Gates = ns.Gates
local Compat = ns.Compat

local NAME = "auction"

local lastCommodityTotal, lastCommodityTime

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unitPrice, totalPrice)
	if event == "COMMODITY_PRICE_UPDATED" then
		lastCommodityTotal = tonumber(totalPrice)
		lastCommodityTime = GetTime()
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" or event == "AUCTION_HOUSE_CLOSED" then
		lastCommodityTotal, lastCommodityTime = nil, nil
	end
end)

local function commodityCost()
	if lastCommodityTotal and lastCommodityTime and (GetTime() - lastCommodityTime) < 120 then
		return lastCommodityTotal
	end
	return nil -- price unknown: blocks
end

Gates.Register({
	name = NAME,
	label = "Auction House (bids, buyouts, commodities, deposits)",
	install = function()
		local AH = _G.C_AuctionHouse
		if type(AH) ~= "table" then return false, "C_AuctionHouse not found" end
		for _, e in ipairs({ "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "AUCTION_HOUSE_CLOSED" }) do
			pcall(events.RegisterEvent, events, e)
		end
		return Gates.WrapMany(NAME, {
			{ AH, "PlaceBid", function(_, amount) return tonumber(amount) end },
			{ AH, "ConfirmCommoditiesPurchase", function() return commodityCost() end },
			{ AH, "PostItem", function(item, duration, quantity)
				if type(AH.CalculateItemDeposit) ~= "function" then return nil end
				Gates.postingFee = true
				return AH.CalculateItemDeposit(item, duration, quantity)
			end, false },
			{ AH, "PostCommodity", function(item, duration, quantity)
				if type(AH.CalculateCommodityDeposit) ~= "function" then return nil end
				local itemID = C_Item and C_Item.GetItemID and C_Item.GetItemID(item)
				if not itemID then return nil end
				Gates.postingFee = true
				return AH.CalculateCommodityDeposit(itemID, duration, quantity)
			end, false },
		})
	end,
})
