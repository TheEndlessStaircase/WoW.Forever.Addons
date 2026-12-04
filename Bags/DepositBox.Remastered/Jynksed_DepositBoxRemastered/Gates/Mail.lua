--[[
	DepositBox Remastered - Gates/Mail.lua

	Sending mail: SendMail(...) costs postage (GetSendMailPrice) plus any
	gold attached (GetSendMailMoney - set by the Send button just before).
	Gold dragged from the bag display onto the mail ends up here too.

	Paying C.O.D.: TakeInboxItem / AutoLootMailItem on a C.O.D. letter costs
	its C.O.D. amount (6th value of GetInboxHeaderInfo).
	Taking gold OUT of mail is income and is never gated.
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "mail"

local function codFor(mailIndex)
	if not mailIndex then return 0 end
	local _, _, _, _, _, cod = GetInboxHeaderInfo(mailIndex)
	return cod or 0
end

Gates.Register({
	name = NAME,
	label = "Mail (postage, sending gold, paying C.O.D.)",
	install = function()
		for _, fn in ipairs({ "GetSendMailPrice", "GetSendMailMoney", "GetInboxHeaderInfo" }) do
			if type(_G[fn]) ~= "function" then return false, fn .. " not found" end
		end
		return Gates.WrapMany(NAME, {
			{ _G, "SendMail", function()
				return (GetSendMailPrice() or 0) + (GetSendMailMoney() or 0)
			end },
			{ _G, "TakeInboxItem", function(mailIndex) return codFor(mailIndex) end },
			{ _G, "AutoLootMailItem", function(mailIndex) return codFor(mailIndex) end },
		})
	end,
})
