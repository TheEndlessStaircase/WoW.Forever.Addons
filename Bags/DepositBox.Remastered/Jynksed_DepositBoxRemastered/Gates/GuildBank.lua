--[[
	DepositBox Remastered - Gates/GuildBank.lua

	DepositGuildBankMoney(amount) - deposit popup and dropping cursor gold.
	BuyGuildBankTab()             - cost GetGuildBankTabCost().
	Withdrawing from the guild bank is income and is never gated.
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "guildbank"

Gates.Register({
	name = NAME,
	label = "Guild bank (deposits, buying tabs)",
	install = function()
		return Gates.WrapMany(NAME, {
			{ _G, "DepositGuildBankMoney", function(amount) return amount or 0 end },
			{ _G, "BuyGuildBankTab", function()
				if type(GetGuildBankTabCost) ~= "function" then return nil end
				return GetGuildBankTabCost()
			end },
		})
	end,
})
