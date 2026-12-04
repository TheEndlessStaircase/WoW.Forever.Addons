--[[
	DepositBox Remastered - Gates/Merchant.lua

	Gates merchant purchases and buybacks.

	Every Blizzard merchant purchase path ends in one of these globals
	(Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua + .xml, Forever 1.60.1):
		BuyMerchantItem(index [, quantity])  right-click, stack split, confirm popups
		PickupMerchantItem(index)            left-click / drag (buys on drop into a bag)
		                                     index 0 = selling the cursor item: never gated
		BuybackItem(index)                   buyback tab and the quick-buyback button
]]

local addonName, ns = ...

local Gates = ns.Gates
local Compat = ns.Compat

local NAME = "merchant"
local ceil = math.ceil

local function purchaseCost(index, quantity)
	local price, stackCount = Compat.GetMerchantItemPrice(index)
	if price == nil then return nil end
	if not quantity then return price end
	if not stackCount or stackCount < 1 then stackCount = 1 end
	return ceil(price * quantity / stackCount)
end

-- Work out the cost safely; any error becomes "unknown" (which blocks).
local function safeCost(fn, ...)
	local ok, cost = Compat.Try("merchant cost", fn, ...)
	if ok then return cost end
	return nil
end

local function install()
	-- Check first: if price reading isn't possible on this client, don't
	-- wrap anything (the gate reports itself disabled instead).
	if not ((C_MerchantFrame and C_MerchantFrame.GetItemInfo) or _G.GetMerchantItemInfo) then
		return false, "no merchant price API found"
	end
	if not _G.GetBuybackItemInfo then
		return false, "GetBuybackItemInfo not found"
	end
	for _, fn in ipairs({ "BuyMerchantItem", "PickupMerchantItem", "BuybackItem" }) do
		if type(_G[fn]) ~= "function" then
			return false, fn .. " not found"
		end
	end

	local ok, err

	ok, err = Compat.WrapGlobal("BuyMerchantItem", function(original)
		return function(index, quantity, ...)
			if Gates.Decide(NAME, safeCost(purchaseCost, index, quantity)) then
				return original(index, quantity, ...)
			end
		end
	end)
	if not ok then return false, err end

	ok, err = Compat.WrapGlobal("PickupMerchantItem", function(original)
		return function(index, ...)
			if not index or index == 0 then
				return original(index, ...)
			end
			if Gates.Decide(NAME, safeCost(purchaseCost, index, nil)) then
				return original(index, ...)
			end
		end
	end)
	if not ok then return false, err end

	ok, err = Compat.WrapGlobal("BuybackItem", function(original)
		return function(index, ...)
			if Gates.Decide(NAME, safeCost(Compat.GetBuybackPrice, index)) then
				return original(index, ...)
			end
		end
	end)
	if not ok then return false, err end

	return true
end

Gates.Register({
	name = NAME,
	label = "Merchant purchases & buybacks",
	install = install,
})
