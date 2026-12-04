--[[
	DepositBox Remastered - Data.lua

	Saved data, versioning/migrations, per-character records and stats.

	DepositBoxRemasteredDB (account-wide, so later stages can show other
	characters and a Combined view):
	{
		schema = <number>,
		minimap = { hide, minimapPos },   -- LibDBIcon settings (account-wide)
		chars = {
			["Name Surname-Ruleset"] = {      -- Forever  (see Compat.GetCharacterIdentity)
			["Name-Realm"] = {                -- regular realms
				ledger   = { deposit, lastSeen },
				settings = { taxPercent },
				gates    = { merchant = true, repair = true },   -- per-gate on/off
				stats    = { days = { ["YYYY-MM-DD"] = { counters } }, log = { entries } },
				meta     = { lastUpdate, name, surname, displayName, ruleset, realm },
				ui       = { point, relPoint, x, y },
			},
		},
	}
]]

local addonName, ns = ...

local Data = {}
ns.Data = Data

local Ledger = ns.Ledger

-- Bump this and add a migration whenever the saved layout changes.
-- 2 (0.1.1): character keys changed to the Forever-aware format. The move
--            itself happens at login (it needs the character's identity);
--            see Data.InitCharacter.
-- 3 (0.3.0): named boxes (ledger.boxes) and tax-exclusion settings; filled
--            in by sanitizeChar, nothing to move.
-- 4 (0.4.0): box goals / overflow types / overflow end point (filled in by
--            Ledger.Sanitize) and chat/sound settings (sanitizeChar).
Data.SCHEMA = 4
Data.DEFAULT_TAX = 10
Data.MAX_LOG = 300

-- Items never deleted by the junk tools, added to the shared ignore list the
-- first time 0.7.2+ runs (they're white, so already safe; this is a second
-- layer of protection). Hearthstone, Skinning Knife, Flint and Tinder,
-- Mining Pick, Fishing Pole, Blacksmith Hammer.
Data.DEFAULT_JUNK_IGNORE = { 6948, 7005, 4471, 2901, 6256, 5956 }

function Data.IsTypeProtected(key)
	return Data.db and Data.db.junkProtect and Data.db.junkProtect[key] and true or false
end

function Data.SetTypeProtected(key, on)
	if Data.db and Data.db.junkProtect then Data.db.junkProtect[key] = on and true or nil end
end

function Data.IsJunkIgnored(itemID)
	return itemID and Data.db and Data.db.junkIgnore and Data.db.junkIgnore[itemID] and true or false
end

function Data.SetJunkIgnored(itemID, ignored)
	if not (itemID and Data.db) then return end
	Data.db.junkIgnore[itemID] = ignored and true or nil
end

-- migrations[n] upgrades a DB from schema n-1 to schema n.
local migrations = {
	[4] = function(db)
		-- New fields are filled in per character by sanitizeChar / Ledger.Sanitize.
	end,
	[3] = function(db)
		-- Boxes and new settings are added per character by sanitizeChar.
	end,
	[2] = function(db)
		-- Nothing to restructure at load: each character's key move needs
		-- that character's identity, so it happens in Data.InitCharacter.
	end,
}

local function newChar()
	return {
		ledger = Ledger.NewState(),
		settings = { taxPercent = Data.DEFAULT_TAX, excludeOwnMail = false, excludeAHRefunds = false },
		gates = {},
		stats = { days = {}, log = {} },
		meta = {},
		ui = {},
	}
end

-- Fill any missing fields (also repairs damaged data).
local function sanitizeChar(c)
	if type(c.ledger) ~= "table" then c.ledger = Ledger.NewState() end
	Ledger.Sanitize(c.ledger)
	if type(c.settings) ~= "table" then c.settings = {} end
	if type(c.settings.taxPercent) ~= "number" then c.settings.taxPercent = Data.DEFAULT_TAX end
	if c.settings.excludeOwnMail == nil then c.settings.excludeOwnMail = false end
	if c.settings.excludeAHRefunds == nil then c.settings.excludeAHRefunds = false end
	if c.settings.chatStyle ~= "banner" and c.settings.chatStyle ~= "line" and c.settings.chatStyle ~= "off" then
		c.settings.chatStyle = "banner"
	end
	if type(c.settings.blockSound) ~= "string" then c.settings.blockSound = "coin_cancel" end
	-- Start of week as Lua date wday: 1 = Sunday, 2 = Monday (default) ... 7 = Saturday
	if type(c.settings.weekStart) ~= "number" or c.settings.weekStart < 1 or c.settings.weekStart > 7 then
		c.settings.weekStart = 2
	end
	if type(c.stats.session) ~= "table" then c.stats.session = {} end
	-- Income messages (0.6.0)
	local st = c.settings.incomeStyle
	if st ~= "off" and st ~= "compact" and st ~= "normal" and st ~= "verbose" then c.settings.incomeStyle = "normal" end
	if type(c.settings.incomeMin) ~= "number" then c.settings.incomeMin = 1000 end
	if c.settings.incomeGroup == nil then c.settings.incomeGroup = true end
	if c.settings.hideLootLine == nil then c.settings.hideLootLine = false end
	-- Junk delete (0.6.0)
	if c.settings.junkNoConfirm == nil then c.settings.junkNoConfirm = false end
	if c.settings.showPercentages == nil then c.settings.showPercentages = true end
	if type(c.settings.destroyQuality) ~= "number" then c.settings.destroyQuality = 0 end
	if type(c.settings.loanRepay) ~= "number" then c.settings.loanRepay = 20 end
	if type(c.settings.mailLoanPct) ~= "number" then c.settings.mailLoanPct = 20 end -- 0.9.14
	if c.settings.asLoan == nil then c.settings.asLoan = false end
	if type(c.settings.shortfallLenders) ~= "table" then c.settings.shortfallLenders = {} end
	if c.settings.shortfallOn == nil then c.settings.shortfallOn = true end
	local lm = c.settings.loanRepayMode
	if lm ~= "split" and lm ~= "order" and lm ~= "even" then c.settings.loanRepayMode = "split" end
	local af = c.settings.ahFeeFrom
	if af ~= "purse" and af ~= "split" and af ~= "reverse" then c.settings.ahFeeFrom = "purse" end
	if type(c.gates) ~= "table" then c.gates = {} end
	if type(c.stats) ~= "table" then c.stats = {} end
	if type(c.stats.days) ~= "table" then c.stats.days = {} end
	if type(c.stats.log) ~= "table" then c.stats.log = {} end
	if type(c.meta) ~= "table" then c.meta = {} end
	if type(c.ui) ~= "table" then c.ui = {} end
	return c
end

-- Called at ADDON_LOADED.
function Data.InitDB()
	local db = _G.DepositBoxRemasteredDB
	if type(db) ~= "table" then
		db = {}
		_G.DepositBoxRemasteredDB = db
	end
	if type(db.chars) ~= "table" then db.chars = {} end
	if type(db.minimap) ~= "table" then db.minimap = {} end
	-- Junk ignore list (0.7.2): shared by all characters, [itemID] = true.
	if type(db.junkIgnore) ~= "table" then db.junkIgnore = {} end
	-- "Never destroy these types" (0.8.0): shared, seeded with defaults once.
	if type(db.junkProtect) ~= "table" then db.junkProtect = {} end
	-- (defaults for the ignore list / protected types are added by DepositBox Junk)

	local from = tonumber(db.schema) or Data.SCHEMA
	for v = from + 1, Data.SCHEMA do
		if migrations[v] then
			local ok, err = pcall(migrations[v], db)
			if not ok then ns.Compat.LogError("migration " .. v, err) end
		end
	end
	db.schema = Data.SCHEMA

	Data.db = db
end

-- Called at PLAYER_LOGIN. Returns the current character's record, isNew.
function Data.InitCharacter()
	local id = ns.Compat.GetCharacterIdentity()
	if not id then return nil end
	local chars = Data.db.chars

	-- 0.1.0 -> 0.1.1: move this character's data from the old key.
	local migrated = false
	if not chars[id.key] then
		local legacy = ns.Compat.GetLegacyCharacterKey()
		if legacy and legacy ~= id.key and type(chars[legacy]) == "table" then
			chars[id.key] = chars[legacy]
			chars[legacy] = nil
			migrated = true
		end
	end

	local isNew = chars[id.key] == nil
	if isNew then
		chars[id.key] = newChar()
	end

	Data.charKey = id.key
	Data.identity = id
	Data.char = sanitizeChar(chars[id.key])

	local meta = Data.char.meta
	meta.name, meta.surname, meta.displayName = id.name, id.surname, id.displayName
	meta.ruleset, meta.realm = id.ruleset, id.realm

	return Data.char, isNew, migrated
end

--[[
	Find another character's record by its display name ("Name Surname" on
	Forever, "Name" elsewhere), optionally narrowed by realm/ruleset.
	Returns nil if unknown or ambiguous (same name in several rulesets).
]]
function Data.FindCharByDisplayName(displayName, realmOrRuleset)
	if not Data.db or not displayName then return nil end
	local wanted = displayName:lower()
	local found
	for _, c in pairs(Data.db.chars) do
		local m = c.meta
		if type(m) == "table" and m.displayName and m.displayName:lower() == wanted then
			if not realmOrRuleset or m.realm == realmOrRuleset or m.ruleset == realmOrRuleset
				or (m.realm == nil and m.ruleset ~= nil) then
				if found then return nil end -- ambiguous
				found = c
			end
		end
	end
	return found
end

function Data.Ready()
	return Data.char ~= nil
end

function Data.Touch()
	if Data.char then Data.char.meta.lastUpdate = time() end
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
function Data.GetTaxPercent()
	return Data.char and Data.char.settings.taxPercent or Data.DEFAULT_TAX
end

function Data.SetTaxPercent(p)
	p = tonumber(p)
	if not p then return false end
	if p < 0 then p = 0 end
	if p > 100 then p = 100 end
	Data.char.settings.taxPercent = p
	return true, p
end

function Data.GetSetting(key)
	return Data.char and Data.char.settings[key]
end

function Data.SetSetting(key, value)
	if Data.char then Data.char.settings[key] = value end
end

--[[
	Is `sender` (a mail sender name) one of your own characters that
	DepositBox knows? Accepts "Name", "Name Surname" or "Name-Realm".
]]
function Data.IsOwnCharacterName(sender)
	return Data.FindOwnCharacter(sender) ~= nil
end

--[[ (0.9.14) The key and record of your own character with this name
     (mail sender / recipient), or nil. ]]
function Data.FindOwnCharacter(sender)
	if not Data.db or type(sender) ~= "string" or sender == "" then return nil end
	-- Forever writes "Name<separator>Surname"; turn the game's separator into a
	-- space so it matches our "Name Surname".
	local s = sender
	local sep = Constants and Constants.CharacterNameSeparatorConsts
		and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
	if sep and sep ~= "" and sep ~= " " then
		local i = string.find(s, sep, 1, true)
		if i then s = s:sub(1, i - 1) .. " " .. s:sub(i + #sep) end
	end
	s = s:lower()
	local short = s:match("^([^%-]+)%-") or s
	for key, c in pairs(Data.db.chars) do
		local m = c.meta
		if type(m) == "table" then
			local name = m.name and m.name:lower()
			local disp = m.displayName and m.displayName:lower()
			if s == name or s == disp or short == name or short == disp then
				return key, c
			end
		end
	end
	return nil
end

-- Postage another of your characters paid to mail this one (0.9.14), kept
-- account-wide until the recipient takes that mail.
--   db.mailPostage[recipientKey] = { { from, fromName, amount, subject, t }, ... }
function Data.MailPostage(key)
	if not Data.db then return {} end
	Data.db.mailPostage = type(Data.db.mailPostage) == "table" and Data.db.mailPostage or {}
	local list = Data.db.mailPostage[key]
	if type(list) ~= "table" then list = {}; Data.db.mailPostage[key] = list end
	-- forget anything over 31 days old (the mail would have expired)
	local now = time()
	for i = #list, 1, -1 do
		if type(list[i]) ~= "table" or (now - (tonumber(list[i].t) or 0)) > 31 * 86400 then table.remove(list, i) end
	end
	return list
end

-- Gates default to ON. Only an explicit false turns one off.
function Data.IsGateEnabled(name)
	if not Data.char then return true end
	return Data.char.gates[name] ~= false
end

function Data.SetGateEnabled(name, enabled)
	Data.char.gates[name] = enabled and true or false
end

-- ---------------------------------------------------------------------------
-- Stats
-- Daily counters are kept forever (tiny). The entry log is capped.
-- ---------------------------------------------------------------------------
local function todayKey()
	return date("%Y-%m-%d")
end

-- A new play session (real login, not /reload).
function Data.StartSession()
	if not Data.char then return end
	Data.char.stats.session = {}
	Data.char.stats.sessionStart = time()
end

function Data.ResetStats()
	if not Data.char then return end
	Data.char.stats.days = {}
	Data.char.stats.log = {}
	Data.char.stats.session = {}
	Data.char.stats.sessionStart = time()
end

function Data.AddStat(counter, amount)
	if not Data.char then return end
	local sess = Data.char.stats.session
	sess[counter] = (sess[counter] or 0) + (amount or 1)
	local days = Data.char.stats.days
	local key = todayKey()
	local day = days[key]
	if not day then
		day = {}
		days[key] = day
	end
	day[counter] = (day[counter] or 0) + (amount or 1)
end

-- kind: income | spend | tax | deposit | withdraw | blocked | breach | offline
function Data.Log(kind, amount, category)
	if not Data.char then return end
	local log = Data.char.stats.log
	table.insert(log, { t = time(), k = kind, a = amount, c = category })
	while #log > Data.MAX_LOG do
		table.remove(log, 1)
	end
end

--[[
	Period sums for the stats window.
		"session" | "today" | "week" | "month" | "total"
]]
function Data.PeriodStart(period)
	local now = time()
	if period == "today" then return date("%Y-%m-%d", now) end
	if period == "month" then return date("%Y-%m-01", now) end
	if period == "week" then
		local wday = tonumber(date("%w", now)) + 1 -- 1 = Sunday
		local back = (wday - (Data.GetSetting("weekStart") or 2)) % 7
		return date("%Y-%m-%d", now - back * 86400)
	end
	return nil
end

function Data.SumPeriod(period)
	if not Data.char then return {} end
	if period == "session" then
		local out = {}
		for k, v in pairs(Data.char.stats.session or {}) do out[k] = v end
		return out
	end
	local from = Data.PeriodStart(period)
	local out = {}
	for key, day in pairs(Data.char.stats.days) do
		if not from or key >= from then
			for counter, v in pairs(day) do
				out[counter] = (out[counter] or 0) + v
			end
		end
	end
	return out
end

-- Sum counters over the last `numDays` days (1 = today). nil = all time.
function Data.SumStats(numDays)
	local out = {}
	if not Data.char then return out end
	local cutoff
	if numDays then
		cutoff = date("%Y-%m-%d", time() - (numDays - 1) * 86400)
	end
	for key, day in pairs(Data.char.stats.days) do
		if not cutoff or key >= cutoff then
			for counter, v in pairs(day) do
				out[counter] = (out[counter] or 0) + v
			end
		end
	end
	return out
end
