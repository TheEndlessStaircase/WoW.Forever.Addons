--[[
	DepositBox Remastered - Gates/Travel.lua

	Flight paths. Both the classic taxi map (TaxiFrame) and the flight map
	(Blizzard_FlightMap) call TakeTaxiNode(index); TaxiNodeCost(index) is
	the gold price.
]]

local addonName, ns = ...
local Gates = ns.Gates

local NAME = "travel"

Gates.Register({
	name = NAME,
	label = "Flight paths",
	install = function()
		if type(_G.TaxiNodeCost) ~= "function" then
			return false, "TaxiNodeCost not found"
		end
		return Gates.WrapMany(NAME, {
			{ _G, "TakeTaxiNode", function(index) return TaxiNodeCost(index) end },
		})
	end,
})
