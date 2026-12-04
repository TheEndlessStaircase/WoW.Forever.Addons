--[[
	DepositBox Remastered - Compat.lua

	The ONE place that touches the WoW API (apart from frame/UI code).
	When Blizzard renames or moves something, fix it here.

	Verified against Blizzard UI source, Forever branch 1.60.1 (70755).
]]

local addonName, ns = ...

local Compat = {}
ns.Compat = Compat

local _G = _G
local floor = math.floor

-- ---------------------------------------------------------------------------
-- Error capture: anything that goes wrong inside our hooks is caught and
-- logged here instead of breaking Blizzard's UI. Shown by /dbox diag.
-- ---------------------------------------------------------------------------
Compat.errors = {}
local MAX_ERRORS = 20

function Compat.LogError(where, err)
	local entry = string.format("[%s] %s: %s", date and date("%H:%M:%S") or "?", tostring(where), tostring(err))
	table.insert(Compat.errors, entry)
	if #Compat.errors > MAX_ERRORS then
		table.remove(Compat.errors, 1)
	end
end

-- Run fn safely. Returns ok, result...
function Compat.Try(where, fn, ...)
	local results = { pcall(fn, ...) }
	if not results[1] then
		Compat.LogError(where, results[2])
	end
	return unpack(results)
end

-- ---------------------------------------------------------------------------
-- Game / addon info
-- ---------------------------------------------------------------------------
function Compat.GetBuildInfo()
	local version, build, buildDate, interface = GetBuildInfo()
	return version, build, buildDate, interface
end

function Compat.GetAddonVersion()
	local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
	if getMeta then
		local ok, v = pcall(getMeta, addonName, "Version")
		if ok and v then return v end
	end
	return "?"
end

-- ---------------------------------------------------------------------------
-- Character identity
--
-- Forever has no realms in the usual sense: characters have a first name and
-- a SURNAME, and belong to a RULESET (PvE / PvP / RP / Hardcore). There,
-- UnitName("player") returns name, surname (verified in Syndicator and
-- BagBrother, which both handle Forever). Key on Forever:
--     "<Name> <Surname>-<Ruleset>"   e.g. "Jynks Ashvale-PvE"
-- Everywhere else (regular realms):
--     "<Name>-<NormalizedRealm>"
-- ---------------------------------------------------------------------------
function Compat.RegionalUniqueNames()
	if type(_G.RegionalUniqueNamesEnabled) ~= "function" then return false end
	local ok, enabled = pcall(_G.RegionalUniqueNamesEnabled)
	return ok and enabled and true or false
end

-- Same checks, same order, as Syndicator's GetRegionalRulesetName.
function Compat.GetRulesetName()
	local ok, name = pcall(function()
		if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
			local G = Enum.GameRule
			if G.PvPRuleset and C_GameRules.IsGameRuleActive(G.PvPRuleset) then return "PvP" end
			if G.RPRuleset and C_GameRules.IsGameRuleActive(G.RPRuleset) then return "RP" end
			if G.HardcoreRuleset and C_GameRules.IsGameRuleActive(G.HardcoreRuleset) then return "HC" end
		end
		return "PvE"
	end)
	return ok and name or "PvE"
end

--[[
	Returns a table describing the current character, or nil if the game
	hasn't provided the name yet:
		key, name, surname, displayName, ruleset, realm, style ("forever" | "realm")
]]
function Compat.GetCharacterIdentity()
	local name, second = UnitName("player")
	if not name or name == "" or name == UNKNOWNOBJECT then return nil end

	if Compat.RegionalUniqueNames() then
		local surname = second
		if (not surname or surname == "") and UnitFullName then
			local _, s = UnitFullName("player")
			surname = s
		end
		local display = (surname and surname ~= "") and (name .. " " .. surname) or name
		local ruleset = Compat.GetRulesetName()
		return {
			key = display .. "-" .. ruleset,
			name = name, surname = surname, displayName = display,
			ruleset = ruleset, style = "forever",
		}
	end

	local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName()
	if not realm or realm == "" then return nil end
	return {
		key = name .. "-" .. realm,
		name = name, displayName = name, realm = realm, style = "realm",
	}
end

-- The key 0.1.0 used, so its saved data can be found and moved.
function Compat.GetLegacyCharacterKey()
	local name = UnitName("player")
	local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName()
	if not name or name == "" or not realm or realm == "" then
		return nil
	end
	return name .. "-" .. realm
end

function Compat.GetTime()
	return GetTime()
end

-- ---------------------------------------------------------------------------
-- Money
-- ---------------------------------------------------------------------------
function Compat.GetMoney()
	return GetMoney() or 0
end

-- What Blizzard's "PLAYER" money frames display (Shared/MoneyFrame.lua,
-- MoneyFrame_UpdateTrialErrorButton): money minus cursor and trade money.
function Compat.GetDisplayedPlayerMoney()
	local m = GetMoney() or 0
	if GetCursorMoney then m = m - (GetCursorMoney() or 0) end
	if GetPlayerTradeMoney then m = m - (GetPlayerTradeMoney() or 0) end
	return m
end

function Compat.FormatMoney(copper)
	copper = floor(tonumber(copper) or 0)
	if GetMoneyString then
		local ok, s = pcall(GetMoneyString, copper, true)
		if ok and s then return s end
	end
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	return string.format("%dg %ds %dc", g, s, c)
end

-- Plain text version for chat/diagnostics (no coin icons).
function Compat.FormatMoneyPlain(copper)
	copper = floor(tonumber(copper) or 0)
	local neg = copper < 0
	if neg then copper = -copper end
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	local out
	if g > 0 then
		out = string.format("%dg %ds %dc", g, s, c)
	elseif s > 0 then
		out = string.format("%ds %dc", s, c)
	else
		out = string.format("%dc", c)
	end
	return (neg and "-" or "") .. out
end

-- ---------------------------------------------------------------------------
-- Merchant
-- ---------------------------------------------------------------------------

-- Returns price (copper for one "stack" as sold), stackCount, or nil if unknown.
function Compat.GetMerchantItemPrice(index)
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(index)
		if info then
			return info.price or 0, info.stackCount or 1
		end
		return nil
	end
	if _G.GetMerchantItemInfo then
		local _, _, price, stackCount = _G.GetMerchantItemInfo(index)
		if price then return price, stackCount or 1 end
	end
	return nil
end

function Compat.GetBuybackPrice(index)
	if GetBuybackItemInfo then
		local _, _, price = GetBuybackItemInfo(index)
		return price
	end
	return nil
end

function Compat.IsMerchantOpen()
	return MerchantFrame and MerchantFrame:IsShown() or false
end

-- ---------------------------------------------------------------------------
-- Repair
-- ---------------------------------------------------------------------------
function Compat.GetRepairAllCost()
	if GetRepairAllCost then
		local cost, canRepair = GetRepairAllCost()
		return cost or 0, canRepair
	end
	return nil
end

function Compat.InRepairMode()
	return InRepairMode and InRepairMode() or false
end

function Compat.HideRepairCursor()
	if HideRepairCursor then HideRepairCursor() end
end

local function tooltipRepairCost(data)
	if type(data) == "table" and type(data.repairCost) == "number" then
		return data.repairCost
	end
	return 0
end

--[[
	The most expensive single-item repair across equipped gear and bags.
	Returns cost, source  where source is "per-item" or "unavailable".
	Uses C_TooltipInfo ... .repairCost (used by Blizzard's TooltipDataRules).
]]
function Compat.GetMaxSingleRepairCost()
	if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then
		return 0, "unavailable"
	end
	local maxCost = 0

	local first = _G.INVSLOT_FIRST_EQUIPPED or 1
	local last = _G.INVSLOT_LAST_EQUIPPED or 19
	for slot = first, last do
		local data = C_TooltipInfo.GetInventoryItem("player", slot)
		local c = tooltipRepairCost(data)
		if c > maxCost then maxCost = c end
	end

	if C_TooltipInfo.GetBagItem and C_Container and C_Container.GetContainerNumSlots then
		local lastBag = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
		for bag = 0, lastBag do
			local slots = C_Container.GetContainerNumSlots(bag) or 0
			for slot = 1, slots do
				local data = C_TooltipInfo.GetBagItem(bag, slot)
				local c = tooltipRepairCost(data)
				if c > maxCost then maxCost = c end
			end
		end
	end

	return maxCost, "per-item"
end

-- ---------------------------------------------------------------------------
-- Messages
-- ---------------------------------------------------------------------------
local PREFIX = "|cffe0b040DepositBox|r: "

function Compat.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

-- Red error text in the middle of the screen (with the standard error sound).
function Compat.ShowError(msg)
	if UIErrorsFrame and UIErrorsFrame.AddExternalErrorMessage then
		UIErrorsFrame:AddExternalErrorMessage(msg)
	elseif UIErrorsFrame then
		UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1)
	end
end

-- ---------------------------------------------------------------------------
-- Hooking
-- ---------------------------------------------------------------------------

--[[
	Replace a global function with a wrapper so a gate can decide whether the
	call goes through. Only used on plain (non-protected) merchant/repair API.
	makeWrapper(original) must return the replacement function.
	Returns true on success, or false, reason.
]]
Compat.originals = {}

function Compat.WrapGlobal(name, makeWrapper)
	local original = _G[name]
	if type(original) ~= "function" then
		return false, name .. " not found"
	end
	if Compat.originals[name] then
		return true -- already wrapped
	end
	Compat.originals[name] = original
	_G[name] = makeWrapper(original)
	return true
end

function Compat.HookSecure(name, fn)
	if type(_G[name]) ~= "function" then
		return false, name .. " not found"
	end
	hooksecurefunc(name, fn)
	return true
end
