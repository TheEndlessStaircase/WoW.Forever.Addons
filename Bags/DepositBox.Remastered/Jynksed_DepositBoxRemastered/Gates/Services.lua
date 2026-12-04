--[[
	DepositBox Remastered - Gates/Services.lua

	Smaller gold sinks, each checked against Forever 1.60.1 UI code:
		C_GossipInfo.SelectOption(id, text, confirmed)  NPC options that cost
		    gold: the server sends GOSSIP_CONFIRM(id, text, cost) first, and
		    the popup then calls SelectOption(id, "", true).
		ConfirmTalentWipe()          cost from CONFIRM_TALENT_WIPE(cost, type)
		GetQuestReward(choice)       quests that require gold: GetQuestMoneyToGet()
		PurchaseSlot()               bank bag slot: GetBankSlotCost(GetNumBankSlots())
		C_StableInfo.BuyStableSlot() cost C_StableInfo.GetNextStableSlotCost()
		C_BarberShop.ApplyCustomizationChoices()  cost C_BarberShop.GetCurrentCost()
	Anything missing on this client is skipped and listed in /dbox status.

	0.2.1: NOT wrapped - C_Bank.PurchaseBankTab. It is Blizzard-UI-only, and
	Blizzard's bank window calls it automatically on open to unlock the free
	first tab; with our wrapper in the path the game blocked it
	("DepositBoxRemastered has been blocked from an action only available to
	the Blizzard UI"). Paid bank tabs are therefore listed as not guarded.
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "services"

local gossipCosts = {}   -- [optionID] = cost, from GOSSIP_CONFIRM
local talentWipeCost

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a1, a2, a3)
	if event == "GOSSIP_CONFIRM" then
		if a1 then gossipCosts[a1] = tonumber(a3) or 0 end
	elseif event == "GOSSIP_CLOSED" then
		wipe(gossipCosts)
	elseif event == "CONFIRM_TALENT_WIPE" then
		talentWipeCost = tonumber(a1)
	end
end)

Gates.Register({
	name = NAME,
	label = "NPC services (gossip costs, respec, gold quests, bank bag/stable slots, barber)",
	install = function()
		for _, e in ipairs({ "GOSSIP_CONFIRM", "GOSSIP_CLOSED", "CONFIRM_TALENT_WIPE" }) do
			pcall(events.RegisterEvent, events, e)
		end
		-- Only wrap a spend function when its cost can actually be read on
		-- this client; otherwise it would block every time.
		local specs = {}
		local function add(cond, spec) if cond then table.insert(specs, spec) end end

		add(C_GossipInfo, { C_GossipInfo, "SelectOption", function(optionID, _, confirmed)
			if not confirmed then return 0 end
			return gossipCosts[optionID] or 0
		end })
		add(true, { _G, "ConfirmTalentWipe", function()
			return talentWipeCost -- nil if the cost was never announced: blocks
		end })
		add(type(GetQuestMoneyToGet) == "function", { _G, "GetQuestReward", function()
			return GetQuestMoneyToGet() or 0
		end })
		add(type(GetBankSlotCost) == "function" and type(GetNumBankSlots) == "function",
			{ _G, "PurchaseSlot", function() return GetBankSlotCost(GetNumBankSlots()) end })
		add(C_StableInfo and C_StableInfo.GetNextStableSlotCost, { C_StableInfo, "BuyStableSlot", function()
			return C_StableInfo.GetNextStableSlotCost()
		end })
		add(C_BarberShop and C_BarberShop.GetCurrentCost, { C_BarberShop, "ApplyCustomizationChoices", function()
			return C_BarberShop.GetCurrentCost()
		end })

		return Gates.WrapMany(NAME, specs)
	end,
})
