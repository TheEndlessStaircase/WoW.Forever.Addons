--[[
	DepositBox Remastered - Profiles.lua  (0.8.1)

	Named profiles of settings, shared by all characters:
	  DepositBoxRemasteredDB.profiles[name] = {
	      settings = { ...per-character settings... },
	      boxes    = { { name, split, goal, overflow }, ... },   -- order kept
	      overflowEnd,
	      ui       = { iconMode, floatStyle, floatScale, tooltipAnchor },
	  }
	Never stored: gold (balances), icon position, and the shared ignore list /
	"never destroy these types" (already shared by everyone).

	Loading a profile onto a character:
	  - boxes with the same name keep their gold and take the profile's
	    split / goal / overflow type
	  - boxes the profile doesn't have are removed (their gold -> Savings)
	  - new boxes from the profile are created empty
	Nothing loads automatically.
]]

local addonName, ns = ...

local Profiles = {}
ns.Profiles = Profiles

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

local SETTING_KEYS = {
	"taxPercent", "excludeOwnMail", "excludeAHRefunds",
	"chatStyle", "blockSound",
	"incomeStyle", "incomeMin", "incomeGroup", "hideLootLine",
	"junkNoConfirm", "destroyQuality", "ahFeeFrom", "loanRepay", "loanRepayMode", "mailLoanPct", "shortfallOn",
	"showPercentages", "weekStart",
}

local function db()
	local d = Data.db
	if type(d.profiles) ~= "table" then d.profiles = {} end
	return d.profiles
end

local function copy(t)
	if type(t) ~= "table" then return t end
	local o = {}
	for k, v in pairs(t) do o[k] = copy(v) end
	return o
end

-- Snapshot of a character's settings (no gold, no icon position).
function Profiles.Capture(char)
	local p = { settings = {}, boxes = {}, ui = {} }
	for _, k in ipairs(SETTING_KEYS) do p.settings[k] = copy(char.settings[k]) end
	for _, b in ipairs(char.ledger.boxes or {}) do
		-- "Owed to" boxes (0.9.14) belong to this character's debts: not saved.
		if not b.owedTo then table.insert(p.boxes, { name = b.name, split = b.split, goal = b.goal, overflow = b.overflow, takeAll = b.takeAll, repayFirst = b.repayFirst }) end
	end
	p.overflowEnd = char.ledger.overflowEnd
	-- Purse-shortfall lenders by name (ids differ between characters).
	p.lenders = {}
	for _, w in ipairs(char.settings.shortfallLenders or {}) do
		if w == "deposit" then table.insert(p.lenders, "__savings")
		else
			for _, b in ipairs(char.ledger.boxes) do if b.id == w then table.insert(p.lenders, b.name) end end
		end
	end
	local u = char.ui or {}
	p.ui.iconMode = u.iconMode
	p.ui.tooltipAnchor = u.tooltipAnchor
	if type(u.float) == "table" then
		p.ui.floatStyle = u.float.style
		p.ui.floatScale = u.float.scale
	end
	return p
end

-- Put a profile onto a character (see the rules at the top).
function Profiles.Apply(char, p)
	for _, k in ipairs(SETTING_KEYS) do
		if p.settings[k] ~= nil then char.settings[k] = copy(p.settings[k]) end
	end
	local state = char.ledger
	local byName = {}
	for _, b in ipairs(state.boxes) do if not b.owedTo then byName[b.name:lower()] = b end end
	local newList, kept = {}, {}
	for _, pb in ipairs(p.boxes or {}) do
		local b = byName[pb.name:lower()]
		if b then
			kept[b] = true
		else
			b = { id = state.nextBoxId, name = pb.name, balance = 0 }
			state.nextBoxId = state.nextBoxId + 1
		end
		b.name = pb.name
		b.split = tonumber(pb.split) or 0
		b.goal = tonumber(pb.goal) or 0
		b.overflow = pb.overflow or "deposit"
		b.takeAll = pb.takeAll and true or nil
		b.repayFirst = pb.repayFirst and true or nil
		table.insert(newList, b)
	end
	-- Boxes the profile doesn't have: their gold goes to Savings.
	-- "Owed to" boxes always stay (0.9.14), at the end of the list.
	for _, b in ipairs(state.boxes) do
		if b.owedTo then table.insert(newList, b)
		elseif not kept[b] then state.deposit = state.deposit + (b.balance or 0) end
	end
	state.boxes = newList
	if p.overflowEnd then state.overflowEnd = p.overflowEnd end
	if type(p.lenders) == "table" then
		local ids = {}
		for _, n in ipairs(p.lenders) do
			if n == "__savings" then table.insert(ids, "deposit")
			else
				for _, b in ipairs(state.boxes) do if b.name:lower() == n:lower() then table.insert(ids, b.id) end end
			end
		end
		char.settings.shortfallLenders = ids
	end
	Ledger.Sanitize(state)
	-- Window / icon look (never the position)
	char.ui = char.ui or {}
	if p.ui then
		if p.ui.iconMode then char.ui.iconMode = p.ui.iconMode end
		if p.ui.tooltipAnchor then char.ui.tooltipAnchor = p.ui.tooltipAnchor end
		if type(char.ui.float) ~= "table" then char.ui.float = {} end
		if p.ui.floatStyle then char.ui.float.style = p.ui.floatStyle end
		if p.ui.floatScale then char.ui.float.scale = p.ui.floatScale end
	end
end

local function refreshAll()
	if ns.Broker and ns.Broker.Apply then Compat.Try("profile icon", ns.Broker.Apply) end
	if ns.Tracker and ns.Tracker.AfterChange then ns.Tracker.AfterChange() end
end

function Profiles.List()
	local out = {}
	for name in pairs(db()) do table.insert(out, name) end
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	return out
end

function Profiles.Exists(name) return name and db()[name] ~= nil end

function Profiles.Save(name)
	name = strtrim(name or "")
	if name == "" or not Data.Ready() then return false end
	db()[name] = Profiles.Capture(Data.char)
	Compat.Print("Saved your settings as profile \"" .. name .. "\".")
	return true
end

function Profiles.Load(name)
	local p = name and db()[name]
	if not p or not Data.Ready() then return false end
	Profiles.Apply(Data.char, p)
	refreshAll()
	Compat.Print("Loaded profile \"" .. name .. "\" onto this character.")
	return true
end

function Profiles.Copy(from, to)
	to = strtrim(to or "")
	local p = from and db()[from]
	if not p or to == "" then return false end
	db()[to] = copy(p)
	Compat.Print("Copied profile \"" .. from .. "\" to \"" .. to .. "\".")
	return true
end

function Profiles.Delete(name)
	if not (name and db()[name]) then return false end
	db()[name] = nil
	Compat.Print("Deleted profile \"" .. name .. "\".")
	return true
end

-- Other characters DepositBox knows (key, label).
function Profiles.OtherCharacters()
	local out = {}
	for key, c in pairs(Data.db.chars) do
		if key ~= Data.charKey and type(c) == "table" and type(c.settings) == "table" then
			local label = (type(c.meta) == "table" and c.meta.displayName) or key
			table.insert(out, { key = key, label = label })
		end
	end
	table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
	return out
end

function Profiles.CopyFromCharacter(key)
	local other = key and Data.db.chars[key]
	if not other or not Data.Ready() then return false end
	if type(other.ledger) ~= "table" then other.ledger = Ledger.NewState() end
	Ledger.Sanitize(other.ledger)
	Profiles.Apply(Data.char, Profiles.Capture(other))
	refreshAll()
	Compat.Print("Copied settings from " .. (other.meta and other.meta.displayName or key) .. " onto this character.")
	return true
end
