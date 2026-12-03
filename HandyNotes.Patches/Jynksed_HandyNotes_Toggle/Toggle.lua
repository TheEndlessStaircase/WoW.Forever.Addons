-- HandyNotes Toggle - isJynksed
-- /hn <plugin> [on|off] switches a HandyNotes plugin exactly as its tick box in
-- /handynotes > Plugins > "Show the following plugins on the map" does:
--   db.enabledPlugins[name] = v ; HandyNotes:UpdatePluginMap(nil, name)
-- Shared with Icon.lua through the addon namespace (ns).

local _, ns = ...
local PREFIX = "|cff33ff99HN Toggle:|r "

-- short names -> one or more plugin names (as HandyNotes registered them)
local ALIASES = {
	class    = { "ClassTrainers" },
	prof     = { "ProfessionTrainers" },
	trainers = { "ClassTrainers", "ProfessionTrainers" },
	flights  = { "FlightMasters" },
	recipes  = { "RecipeVendors" },
	dungeons = { "DungeonLocations_Classic" },
	notes    = { "HandyNotes" },
}
local SHORT = {}   -- plugin name -> its short name
for short, list in pairs(ALIASES) do
	if #list == 1 then SHORT[list[1]] = short end
end
ns.ALIASES, ns.SHORT = ALIASES, SHORT

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end
ns.Print = Print

local function HN() return _G.HandyNotes end
local function DB()
	local hn = HN()
	return hn and hn.db and hn.db.profile
end
ns.Ready = function() return DB() ~= nil end

local function Plugins()
	local hn, out = HN(), {}
	if hn and hn.plugins then
		for name in pairs(hn.plugins) do out[#out + 1] = name end
	end
	table.sort(out)
	return out
end
ns.Plugins = Plugins

local function IsOn(name) return DB().enabledPlugins[name] and true or false end
ns.IsOn = IsOn

-- "ClassTrainers" -> "Class Trainers", "DungeonLocations_Classic" -> "Dungeon Locations"
function ns.Pretty(name)
	if name == "HandyNotes" then return "Your Notes" end
	local s = name:gsub("_Classic$", ""):gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
	return s
end

local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local function Notify()
	local reg = LibStub and LibStub("AceConfigRegistry-3.0", true)
	if reg then reg:NotifyChange("HandyNotes") end
	if ns.OnChanged then ns.OnChanged() end
end

local function Set(name, v)
	DB().enabledPlugins[name] = v
	HN():UpdatePluginMap(nil, name)
end

-- sets several at once: { [name] = bool }
function ns.SetMany(states)
	if not DB() then return end
	for name, v in pairs(states) do
		if HN().plugins[name] then Set(name, v) end
	end
	Notify()
end

-- word -> list of loaded plugin names (alias, exact name, or unique start of a name)
local function Resolve(word)
	local loaded = {}
	for _, n in ipairs(Plugins()) do loaded[n] = true end
	local lw = word:lower()
	local list = ALIASES[lw]
	if list then
		local found = {}
		for _, n in ipairs(list) do if loaded[n] then found[#found + 1] = n end end
		return found
	end
	local starts = {}
	for n in pairs(loaded) do
		local ln = n:lower()
		if ln == lw then return { n } end
		if ln:sub(1, #lw) == lw then starts[#starts + 1] = n end
	end
	if #starts == 1 then return starts end
	table.sort(starts)
	return {}, starts
end
ns.Resolve = Resolve

local function List()
	Print("plugins (/hn <name> [on|off], /hn all on|off, /hn icon):")
	for _, n in ipairs(Plugins()) do
		local s = SHORT[n]
		DEFAULT_CHAT_FRAME:AddMessage(("   %s%s  %s"):format(n, s and (" |cff999999(" .. s .. ")|r") or "", OnOff(IsOn(n))))
	end
end

-- any on -> all off, else all on
local function ToggleValue(names)
	for _, n in ipairs(names) do if IsOn(n) then return false end end
	return true
end

-- word: "all", alias, name or unique start; mode: "on", "off" or nil (toggle); quiet: no chat line
local function Run(word, mode, quiet)
	if not DB() then Print("HandyNotes isn't loaded.") return end
	local names, maybe
	if word == "all" then names = Plugins() else names, maybe = Resolve(word) end
	if #names == 0 then
		if maybe and #maybe > 1 then
			Print(("'%s' matches several: %s"):format(word, table.concat(maybe, ", ")))
		else
			Print(("no plugin '%s' loaded. /hn lists them."):format(word))
		end
		return
	end
	local v
	if mode == "on" then v = true elseif mode == "off" then v = false else v = ToggleValue(names) end
	for _, n in ipairs(names) do Set(n, v) end
	Notify()
	if not quiet then
		Print((word == "all" and "all plugins" or table.concat(names, ", ")) .. " " .. OnOff(v))
	end
end
ns.Run = Run

SLASH_JYNKSEDHNT1 = "/hn"
SlashCmdList.JYNKSEDHNT = function(msg)
	local word, mode = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
	if word == "" then
		if not DB() then Print("HandyNotes isn't loaded.") return end
		List()
		return
	end
	if word == "icon" then
		if ns.ToggleIcon then ns.ToggleIcon() end
		return
	end
	if mode ~= "" and mode ~= "on" and mode ~= "off" then
		Print("use on, off, or nothing to toggle.")
		return
	end
	Run(word, mode ~= "" and mode or nil)
end

-- key bindings (Bindings.xml)
function JynksedHNT_Bind(word) Run(word) end

BINDING_HEADER_JYNKSED_HNT = "HandyNotes Toggle - isJynksed"
BINDING_NAME_JYNKSED_HNT_ALL      = "Toggle all plugins"
BINDING_NAME_JYNKSED_HNT_TRAINERS = "Toggle trainers (class + profession)"
BINDING_NAME_JYNKSED_HNT_CLASS    = "Toggle Class Trainers"
BINDING_NAME_JYNKSED_HNT_PROF     = "Toggle Profession Trainers"
BINDING_NAME_JYNKSED_HNT_FLIGHTS  = "Toggle Flight Masters"
BINDING_NAME_JYNKSED_HNT_RECIPES  = "Toggle Recipe Vendors"
BINDING_NAME_JYNKSED_HNT_DUNGEONS = "Toggle Dungeon Locations"
BINDING_NAME_JYNKSED_HNT_NOTES    = "Toggle your own notes"
