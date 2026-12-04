--[[
	DepositBox Remastered - Gates/Trainer.lua

	Class, profession and riding trainers.
	Blizzard_TrainerUI (Forever 1.60.1): the Train button and the profession
	confirmation popup both call BuyTrainerService(skillIndex).
	Gold cost: GetTrainerServiceCost(skillIndex) -> moneyCost (gold only).
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "trainer"

Gates.Register({
	name = NAME,
	label = "Trainers",
	install = function()
		if type(_G.GetTrainerServiceCost) ~= "function" then
			return false, "GetTrainerServiceCost not found"
		end
		return Gates.WrapMany(NAME, {
			{ _G, "BuyTrainerService", function(index)
				local moneyCost = GetTrainerServiceCost(index)
				return moneyCost
			end },
		})
	end,
})
