--[[
	DepositBox Remastered - Gates/Bank.lua

	Bank gold (warband / account bank). Forever 1.60.1,
	Blizzard_UIPanels_Game/Mainline/BankFrameTemplates.lua:
	the "Deposit" popup calls C_Bank.DepositMoney(bankType, amount).
	Depositing may only come from your Purse, so the deposit is gated.
	(Withdrawing is handled in Income.lua: it goes to the Purse untaxed.)

	If a "blocked action" popup ever appears when depositing, this wrap is
	the cause - switch it off with /dbox gate bank off and report it.
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "bank"

Gates.Register({
	name = NAME,
	label = "Bank gold deposits",
	install = function()
		if not (C_Bank and type(C_Bank.DepositMoney) == "function") then
			return false, "C_Bank.DepositMoney not found"
		end
		return Gates.WrapMany(NAME, {
			{ C_Bank, "DepositMoney", function(_, amount) return tonumber(amount) end },
		})
	end,
})
