--[[
	DepositBox Remastered - Gates/Repair.lua

	Gates repairs (Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua/.xml,
	Blizzard_StaticPopup_Game/GameDialogDefs.lua, Forever 1.60.1):

	Repair All:  RepairAllItems()      -> gated by GetRepairAllCost()
	             RepairAllItems(true)  -> guild bank pays: never gated

	Single-item repair (the hammer cursor): the repair happens when an item
	is clicked, deep in secure bag/character code we must not touch. So this
	gate works on the cursor instead:
	  - entering repair mode (ShowRepairCursor) is only allowed if the bag
	    can cover the MOST expensive single repair you have;
	  - after every repair (money change) it re-checks, and closes repair
	    mode if the next repair could dip into the Deposit Box.
	If per-item costs can't be read, it falls back to the Repair All cost
	(strict, but never leaky).
]]

local addonName, ns = ...

local Gates = ns.Gates
local Compat = ns.Compat
local Data = ns.Data

local NAME = "repair"

local Repair = {}
ns.RepairGate = Repair
Repair.lastCostSource = "not checked yet"

-- Copper the bag must hold for single-item repair to be safe.
local function requiredForSingleRepair()
	local maxSingle, source = Compat.GetMaxSingleRepairCost()
	local repairAll = Compat.GetRepairAllCost() or 0
	if repairAll > 0 and (maxSingle or 0) <= 0 then
		-- Damaged gear exists but per-item costs weren't readable.
		Repair.lastCostSource = "fallback (Repair All cost)"
		return repairAll
	end
	Repair.lastCostSource = source or "?"
	return maxSingle or 0
end

local function safeRequired()
	local ok, cost = Compat.Try("repair cost", requiredForSingleRepair)
	if ok then return cost end
	return nil
end

local function install()
	for _, fn in ipairs({ "RepairAllItems", "GetRepairAllCost", "ShowRepairCursor", "HideRepairCursor", "InRepairMode" }) do
		if type(_G[fn]) ~= "function" then
			return false, fn .. " not found"
		end
	end

	local ok, err

	ok, err = Compat.WrapGlobal("RepairAllItems", function(original)
		return function(guildBankRepair, ...)
			if guildBankRepair then
				return original(guildBankRepair, ...)
			end
			local okCost, cost = Compat.Try("repair all cost", Compat.GetRepairAllCost)
			if not okCost then cost = nil end
			if Gates.Decide(NAME, cost) then
				return original(guildBankRepair, ...)
			end
		end
	end)
	if not ok then return false, err end

	ok, err = Compat.WrapGlobal("ShowRepairCursor", function(original)
		return function(...)
			if Gates.Decide(NAME, safeRequired()) then
				return original(...)
			end
		end
	end)
	if not ok then return false, err end

	return true
end

-- After each real money change: close repair mode if the next single
-- repair could now cost more than the bag holds.
local function onMoneyChanged()
	if not Data.IsGateEnabled(NAME) then return end
	if not Compat.InRepairMode() then return end
	local required = safeRequired()
	local spendable = Gates.GetSpendingPower() or 0
	if required == nil or required > spendable then
		Compat.HideRepairCursor()
		Compat.ShowError("Repair mode closed: the next repair could dip into your Deposit Box.")
	end
end

Gates.Register({
	name = NAME,
	label = "Repairs (Repair All + single-item)",
	install = install,
	onMoneyChanged = onMoneyChanged,
})
