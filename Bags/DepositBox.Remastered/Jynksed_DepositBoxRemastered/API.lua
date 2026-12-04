--[[
	DepositBox Remastered - API.lua

	Small public API for optional plugins (e.g. Jynksed_DepositBoxRemastered_Bagnon).
	Global: DepositBoxRemastered.API

	Plugins should check API.version before using anything newer than they
	expect, and register themselves so /dbox status can report on them.
]]

local addonName, ns = ...

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local API = {}
ns.API = API

-- Bump when the API gains something plugins may depend on.
-- 2 (0.3.0): GetTotalSavings; GetDepositByDisplayName returns that
--            character's Total Savings (Deposit Box + boxes).
API.version = 2

-- ---------------------------------------------------------------------------
-- Change notifications
-- ---------------------------------------------------------------------------
local listeners = {}

-- fn() is called whenever the Deposit Box, tax or real gold changes.
function API.OnChange(fn)
	if type(fn) == "function" then table.insert(listeners, fn) end
end

function API.FireChanged()
	for _, fn in ipairs(listeners) do
		Compat.Try("plugin listener", fn)
	end
end

-- ---------------------------------------------------------------------------
-- Integrations (plugins) report their health here for /dbox status
-- ---------------------------------------------------------------------------
API.integrations = {} -- ordered: { name, label, installed, reason }

function API.RegisterIntegration(name, label, installed, reason)
	for _, it in ipairs(API.integrations) do
		if it.name == name then
			it.label, it.installed, it.reason = label, installed and true or false, reason
			return
		end
	end
	table.insert(API.integrations, { name = name, label = label, installed = installed and true or false, reason = reason })
end

function API.LogError(where, err)
	Compat.LogError(where, err)
end

-- ---------------------------------------------------------------------------
-- Read-only data
-- ---------------------------------------------------------------------------
function API.IsReady()
	return Data.Ready()
end

function API.GetDeposit()
	return Data.Ready() and Data.char.ledger.deposit or 0
end

function API.GetTotalSavings()
	return Data.Ready() and Ledger.TotalSavings(Data.char.ledger) or 0
end

-- Spendable bag gold for the current character, given a real amount
-- (defaults to GetMoney()).
function API.GetSpendable(realMoney)
	if not Data.Ready() then return realMoney or Compat.GetMoney() end
	return Ledger.Spendable(Data.char.ledger, realMoney or Compat.GetMoney())
end

-- Deposit Box of another (or the current) character by display name
-- ("Name Surname" on Forever). nil if unknown or ambiguous.
function API.GetDepositByDisplayName(displayName, realmOrRuleset)
	local c = Data.FindCharByDisplayName(displayName, realmOrRuleset)
	if not (c and type(c.ledger) == "table") then return nil end
	local total = tonumber(c.ledger.deposit) or 0
	if type(c.ledger.boxes) == "table" then
		for _, b in ipairs(c.ledger.boxes) do
			total = total + (tonumber(type(b) == "table" and b.balance) or 0)
		end
	end
	return total
end

function API.GetCurrentDisplayName()
	return Data.identity and Data.identity.displayName
end

function API.FormatMoney(copper)
	return Compat.FormatMoney(copper)
end

-- Global handle for plugins
_G.DepositBoxRemastered = _G.DepositBoxRemastered or {}
_G.DepositBoxRemastered.API = API
-- Internal namespace for DepositBox's own optional modules (DepositBox Junk).
_G.DepositBoxRemastered.ns = ns
