-- Patch - Recipe Vendors Known is Jynksed
-- Recolours the recipe lines in HandyNotes: Recipe Vendors' pin tooltip, for the character you're on:
--   green = already learned (the recipe item's own "Already known" tooltip line)
--   red   = your skill in that profession is below what the recipe needs
--   white = learnable now (the plugin's own colour, left as it is)
-- Recipe Vendors itself isn't changed: its OnEnter is hooked and the finished tooltip recoloured.

local PLUGIN = "RecipeVendors"
local GREEN = { 0.25, 1, 0.25 }
local RED   = { 1, 0.25, 0.25 }

-- profession skill lines -> Recipe Vendors' profession keys (as in its Core.lua)
local SKILL_LINES = {
	[171] = "ALCHEMY", [164] = "BLACKSMITHING", [333] = "ENCHANTING", [202] = "ENGINEERING", [182] = "HERBALISM",
	[165] = "LEATHERWORKING", [186] = "MINING", [393] = "SKINNING", [197] = "TAILORING", [185] = "COOKING",
	[129] = "FIRSTAID", [356] = "FISHING",
	[2937] = "ALCHEMY", [2938] = "BLACKSMITHING", [2940] = "ENCHANTING", [2941] = "ENGINEERING", [2944] = "HERBALISM",
	[2945] = "LEATHERWORKING", [2946] = "MINING", [2947] = "SKINNING", [2948] = "TAILORING", [2939] = "COOKING",
	[2942] = "FIRSTAID", [2943] = "FISHING",
}

---------------------------------------------------------------------------
-- The character's skill in each profession

local skill = {}
local function UpdateSkills()
	wipe(skill)
	if not (GetProfessions and GetProfessionInfo) then return end
	for _, index in pairs({ GetProfessions() }) do
		if index then
			local _, _, rank, _, _, _, line = GetProfessionInfo(index)
			local prof = line and SKILL_LINES[line]
			if prof and rank then skill[prof] = math.max(skill[prof] or 0, rank) end
		end
	end
end

---------------------------------------------------------------------------
-- Is a recipe item already learned? Read from its own tooltip ("Already known").
-- nil = its data isn't loaded yet (asked for; the tooltip is redone when it arrives)

local scan = CreateFrame("GameTooltip", "JynksedRVKScan", nil, "GameTooltipTemplate")
local knownCache = {}          -- item -> true (learned stays learned; cleared when you learn something)
local waiting = {}             -- item -> true: its data asked for

local function IsKnown(item)
	if knownCache[item] then return true end
	if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(item) then
		waiting[item] = true
		if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(item) end
		return nil
	end
	scan:SetOwner(WorldFrame, "ANCHOR_NONE")
	scan:SetItemByID(item)
	local lines = scan:NumLines()
	if lines == 0 then
		waiting[item] = true
		return nil
	end
	for i = 2, lines do
		local fs = _G["JynksedRVKScanTextLeft" .. i]
		local text = fs and fs:GetText()
		if text == ITEM_SPELL_KNOWN then
			knownCache[item] = true
			scan:Hide()
			return true
		end
	end
	scan:Hide()
	return false
end

---------------------------------------------------------------------------
-- Recolour the open tooltip

local current                  -- { pin, uiMapID, coord } of the tooltip on show

local function ItemName(handler, item)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
	return name or (handler.recipes[item] and handler.recipes[item].name)
end

local function Recolour(handler, uiMapID, coord)
	if not (handler.FindNode and handler.recipes) then return end
	local node = handler.FindNode(uiMapID, coord)
	if not (node and node.recipes) then return end

	-- recipe names on this vendor -> colour
	local colour = {}
	for _, item in ipairs(node.recipes) do
		local recipe = handler.recipes[item]
		local name = recipe and ItemName(handler, item)
		if name then
			if IsKnown(item) then
				colour[name] = GREEN
			elseif recipe.skill and recipe.prof and skill[recipe.prof] and skill[recipe.prof] < recipe.skill then
				colour[name] = RED
			end
		end
	end
	if not next(colour) then return end

	for i = 1, GameTooltip:NumLines() do
		local fs = _G["GameTooltipTextLeft" .. i]
		local c = fs and colour[fs:GetText()]
		if c then fs:SetTextColor(c[1], c[2], c[3]) end
	end
end

local hooked
local function Hook()
	if hooked then return end
	local hn = _G.HandyNotes
	local handler = hn and hn.plugins and hn.plugins[PLUGIN]
	if not (handler and handler.OnEnter) then return end
	hooked = true
	hooksecurefunc(handler, "OnEnter", function(pin, uiMapID, coord)
		if not GameTooltip:IsShown() then return end
		current = { pin, uiMapID, coord }
		Recolour(handler, uiMapID, coord)
	end)
	hooksecurefunc(handler, "OnLeave", function() current = nil end)
end

---------------------------------------------------------------------------
-- Events

local f = CreateFrame("Frame")
-- (registered one by one, safely: an event this client doesn't have is skipped)
for _, event in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB",
		"NEW_RECIPE_LEARNED", "GET_ITEM_INFO_RECEIVED" }) do
	pcall(f.RegisterEvent, f, event)
end
f:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		UpdateSkills()
		Hook()
		-- (the plugin registers with HandyNotes as HandyNotes enables it: catch it if that's later)
		if not hooked and _G.HandyNotes then
			hooksecurefunc(_G.HandyNotes, "RegisterPluginDB", function(_, name)
				if name == PLUGIN then Hook() end
			end)
		end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if arg1 and waiting[arg1] then
			waiting[arg1] = nil
			-- the tooltip still up: redo it now the item is loaded
			if current and GameTooltip:IsShown() and GameTooltip:GetOwner() == current[1] then
				local hn = _G.HandyNotes
				local handler = hn and hn.plugins and hn.plugins[PLUGIN]
				if handler then Recolour(handler, current[2], current[3]) end
			end
		end
	else
		UpdateSkills()
		if event ~= "SKILL_LINES_CHANGED" then wipe(knownCache) end
	end
end)
