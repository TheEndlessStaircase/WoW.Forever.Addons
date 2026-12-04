--[[
	DepositBox Remastered - Baganator plugin (optional)

	Makes Baganator's gold show your Purse instead of the real total.
	Checked against Baganator 840 / Syndicator 289 on Forever 16001:

	- Every Baganator bag/bank view has a CurrencyWidget (template
	  BaganatorCurrencyWidgetTemplate, mixin BaganatorCurrencyWidgetMixin).
	  Its UpdateCurrencies(character) writes the gold into widget.Money from
	  Syndicator.API.GetCharacter(character).money, then the other currencies.
	- Baganator creates its views when it loads (before this plugin), and a
	  mixin's methods are COPIED into each frame, so we hook each existing
	  widget, plus the mixin for any created later (e.g. a skin change).

	Current character -> real gold minus Total Savings.
	Alts -> Syndicator's stored gold minus that alt's Total Savings, when
	DepositBox knows the character.

	Tooltip (0.4.3): Baganator's gold tooltip (ItemViewCommon/MoneyDisplay.lua,
	ShowGoldSummaryRealm / ShowGoldSummaryAccount) is rebuilt by Baganator
	every time it shows. We post-hook GameTooltip:Show and, when the owner is
	one of Baganator's gold displays, rewrite the numbers in place:
	  - realm view: each character line -> that character's Purse; the
	    "Realm-wide gold" total minus everything we subtracted
	  - shift / account view: each realm (ruleset) line and the account total
	    minus the savings of that realm's characters
	Guild and warband bank lines are never touched.
]]

local NAME = "baganator"
local LABEL = "Baganator gold display"
local MIN_API = 2

local core = _G.DepositBoxRemastered
local API = core and core.API

if not API or (API.version or 0) < MIN_API then
	DEFAULT_CHAT_FRAME:AddMessage("|cffe0b040DepositBox|r: the Baganator plugin needs a newer DepositBox Remastered. Update both together.")
	return
end

local hooked = setmetatable({}, { __mode = "k" }) -- widgets we hooked
local moneyOwners = setmetatable({}, { __mode = "k" }) -- widget.Money -> widget
local tooltipOK, tooltipReason = false, nil
local seen = setmetatable({}, { __mode = "k" })   -- widgets we've adjusted

-- Same formatting Baganator uses (Utilities.GetMoneyString).
local function moneyText(amount)
	local s = GetMoneyString(amount, true)
	return (s:gsub("0:0:2:0", "12"):gsub("|T", " |T"))
end

-- Syndicator "Name<sep>Surname" -> DepositBox display name "Name Surname".
local function displayNameOf(syndicatorName)
	if type(syndicatorName) ~= "string" then return nil end
	local sep = Constants and Constants.CharacterNameSeparatorConsts
		and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
	if sep and sep ~= "" and sep ~= " " then
		local i = string.find(syndicatorName, sep, 1, true)
		if i then
			return syndicatorName:sub(1, i - 1) .. " " .. syndicatorName:sub(i + #sep)
		end
	end
	return syndicatorName
end

local function adjustedAmount(character)
	local current = Syndicator.API.GetCurrentCharacter and Syndicator.API.GetCurrentCharacter()
	if character == current then
		return API.GetSpendable() -- the character you're playing: live gold
	end
	local data = Syndicator.API.GetCharacter(character)
	if not (data and data.details) then return nil end
	local savings = API.GetDepositByDisplayName(displayNameOf(data.details.character), data.details.realmNormalized)
	if not savings then return nil end
	local shown = (tonumber(data.money) or 0) - savings
	if shown < 0 then shown = 0 end
	return shown
end

local function afterUpdate(widget, character)
	if not API.IsReady() then return end
	if not (widget.Money and widget:IsVisible()) then return end
	character = character or widget.lastCharacter
	if not character then return end
	seen[widget] = true
	moneyOwners[widget.Money] = widget
	local amount = adjustedAmount(character)
	if amount then
		widget.Money:SetText(moneyText(amount))
	end
end

local function safeAfter(widget, character)
	local ok, err = pcall(afterUpdate, widget, character)
	if not ok then API.LogError("baganator money", err) end
end

local function hookWidget(widget)
	if type(widget) ~= "table" or hooked[widget] then return end
	if type(widget.UpdateCurrencies) ~= "function" or not widget.Money then return end
	hooked[widget] = true
	moneyOwners[widget.Money] = widget
	hooksecurefunc(widget, "UpdateCurrencies", safeAfter)
end

-- Find CurrencyWidgets on Baganator's named view frames (and their child views).
local function scan()
	local found = 0
	for name, obj in pairs(_G) do
		if type(name) == "string" and name:find("^Baganator_") and type(obj) == "table" then
			for _, holder in ipairs({ obj, obj.Character, obj.Warband }) do
				if type(holder) == "table" and type(holder.CurrencyWidget) == "table" then
					if not hooked[holder.CurrencyWidget] then found = found + 1 end
					hookWidget(holder.CurrencyWidget)
				end
			end
		end
	end
	return found
end


-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------

-- Remove textures, atlases and colour codes; trim.
local function clean(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return strtrim(text)
end

-- Read copper back out of a money string (coin textures or colour-blind
-- symbols). Returns nil if it can't be read; the total is then left alone.
local function parseMoney(text)
	if type(text) ~= "string" then return nil end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local total, found = 0, false
	for num, path in text:gmatch("([%d%.,%s\194\160]+)%s*|T([^|]*)|t") do
		local digits = num:gsub("%D", "")
		local p = path:lower()
		local mult = p:find("gold") and 10000 or p:find("silver") and 100 or p:find("copper") and 1 or nil
		if mult and digits ~= "" then
			total = total + tonumber(digits) * mult
			found = true
		end
	end
	if not found then
		local g = _G.GOLD_AMOUNT_SYMBOL or "g"
		local sv = _G.SILVER_AMOUNT_SYMBOL or "s"
		local c = _G.COPPER_AMOUNT_SYMBOL or "c"
		for num, sym in text:gmatch("([%d%.,]+)%s*(%a+)") do
			local digits = num:gsub("%D", "")
			local mult = (sym == g and 10000) or (sym == sv and 100) or (sym == c and 1) or nil
			if mult and digits ~= "" then
				total = total + tonumber(digits) * mult
				found = true
			end
		end
	end
	return found and total or nil
end

local function showState(data)
	if data.details.show then return data.details.show.gold end
	return data.details.hidden ~= true
end

-- How much of a character's gold is savings (what we take off their line).
local function savingsOf(fullName)
	local data = Syndicator.API.GetCharacter(fullName)
	if not (data and data.details) then return 0 end
	local money = tonumber(data.money) or 0
	local savings
	if fullName == Syndicator.API.GetCurrentCharacter() then
		savings = API.GetTotalSavings()
	else
		savings = API.GetDepositByDisplayName(displayNameOf(data.details.character), data.details.realmNormalized)
	end
	if not savings or savings <= 0 then return 0 end
	return math.min(savings, money)
end

local fixing = false

local function fixTooltip(tt)
	local lines = tt:NumLines()
	if lines < 2 then return end

	-- name shown in the tooltip -> Syndicator full name
	local byName = {}
	for _, full in ipairs(Syndicator.API.GetAllCharacters()) do
		local data = Syndicator.API.GetCharacter(full)
		if data and data.details and data.details.character then
			local n = clean(data.details.character)
			byName[n] = full
			byName[n .. "-" .. tostring(data.details.realmNormalized)] = full
		end
	end

	local subtracted = 0
	local charLines = 0
	for i = 2, lines do
		local left = _G["GameTooltipTextLeft" .. i]
		local right = _G["GameTooltipTextRight" .. i]
		local full = left and byName[clean(left:GetText())]
		if full and right then
			charLines = charLines + 1
			local cut = savingsOf(full)
			if cut > 0 then
				local data = Syndicator.API.GetCharacter(full)
				right:SetText(moneyText((tonumber(data.money) or 0) - cut))
				subtracted = subtracted + cut
			end
		end
	end

	if charLines == 0 then
		-- Shift / account view: realm (ruleset) lines.
		local byRealm = {}
		for _, full in ipairs(Syndicator.API.GetAllCharacters()) do
			local data = Syndicator.API.GetCharacter(full)
			if data and data.details and showState(data) then
				local r = tostring(data.details.realm)
				byRealm[r] = (byRealm[r] or 0) + savingsOf(full)
			end
		end
		for i = 2, lines do
			local left = _G["GameTooltipTextLeft" .. i]
			local right = _G["GameTooltipTextRight" .. i]
			local l = left and clean(left:GetText()) or ""
			for realm, cut in pairs(byRealm) do
				if cut > 0 and right and (l == realm or l:sub(1, #realm + 1) == realm .. " ") then
					local old = parseMoney(right:GetText())
					if old then
						right:SetText(moneyText(math.max(0, old - cut)))
						subtracted = subtracted + cut
					end
				end
			end
		end
	end

	-- Header total (line 1).
	if subtracted > 0 then
		local headerRight = _G.GameTooltipTextRight1
		local old = headerRight and parseMoney(headerRight:GetText())
		if old then
			headerRight:SetText("|cffffffff" .. moneyText(math.max(0, old - subtracted)) .. "|r")
		end
	end

	fixing = true
	tt:Show() -- re-layout for the new widths
	fixing = false
end

local function onTooltipShow(tt)
	if fixing or not API.IsReady() then return end
	local owner = tt:GetOwner()
	if not (owner and moneyOwners[owner]) then return end
	local ok, err = pcall(fixTooltip, tt)
	if not ok then API.LogError("baganator tooltip", err) end
end

-- DepositBox changed (transfer, tax...): redraw visible widgets.
local function refreshAll()
	for widget in pairs(seen) do
		if widget:IsVisible() and widget.lastCharacter then
			widget:UpdateCurrencies(widget.lastCharacter)
		end
	end
end

local function install()
	local mixin = _G.BaganatorCurrencyWidgetMixin
	if type(mixin) ~= "table" or type(mixin.UpdateCurrencies) ~= "function" then
		return false, "BaganatorCurrencyWidgetMixin:UpdateCurrencies not found (Baganator changed?)"
	end
	if not (Syndicator and Syndicator.API and Syndicator.API.GetCharacter and Syndicator.API.GetCurrentCharacter) then
		return false, "Syndicator API not found"
	end

	-- Widgets created from now on get the hook through the mixin.
	hooksecurefunc(mixin, "UpdateCurrencies", safeAfter)

	-- Widgets that already exist (Baganator builds its views on load).
	scan()

	-- And once more after login, in case views appear late.
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_ENTERING_WORLD")
	f:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		C_Timer.After(1, function()
			local ok, err = pcall(scan)
			if not ok then API.LogError("baganator scan", err) end
		end)
	end)

	API.OnChange(refreshAll)

	-- Tooltip part: optional; if it can't install, the gold number still works.
	if GameTooltip and Syndicator.API.GetAllCharacters then
		hooksecurefunc(GameTooltip, "Show", onTooltipShow)
		tooltipOK = true
	else
		tooltipReason = "tooltip: Syndicator.API.GetAllCharacters not found"
	end
	return true, tooltipReason
end

local ok, installed, reason = pcall(install)
if ok and installed and tooltipOK then LABEL = LABEL .. " + tooltip" end
if not ok then
	API.LogError("baganator install", installed)
	API.RegisterIntegration(NAME, LABEL, false, "install error: " .. tostring(installed))
else
	API.RegisterIntegration(NAME, LABEL, installed, reason)
end
