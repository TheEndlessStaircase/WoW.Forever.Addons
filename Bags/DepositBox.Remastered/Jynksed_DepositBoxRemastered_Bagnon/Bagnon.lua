--[[
	DepositBox Remastered - Bagnon plugin (optional)

	Makes Bagnon's bag gold show spendable gold instead of the real total.

	Bagnon's gold display is BagBrother's "PlayerMoney" class (Poncho-2.0
	metatables; checked against Bagnon 12.1.7 on Forever 16001).

	0.1.2: the BagBrother folder loads no code itself - Bagnon includes
	BagBrother's code files into ITS OWN namespace (Bagnon/src/main.xml), so
	in-game the classes live on the global "Bagnon" (Bagnonium likewise on
	"Bagnonium"). We look there first. Every window's money display is an
	instance whose metatable IS that class, so hooking the class's Update once
	covers all windows, including ones opened later.

	Subclasses reuse Update (warband bank, guild bank, vault transfer button);
	those are skipped by checking the instance's exact class.

	Current character -> real gold minus Total Savings.
	Alts (Bagnon can browse them) -> their stored gold minus THEIR savings,
	when DepositBox knows that character.

	Tooltip (0.4.3): Bagnon's money tooltip (PlayerMoney:OnEnter) lists up to
	10 characters, an "Others" line, the warband bank, and a Total. We post-hook
	GameTooltip:Show and, when the owner is a PlayerMoney widget, recompute it
	the same way Bagnon does but with each character's Purse:
	character lines -> Purse, "Others" -> sum of the rest, Total -> purses +
	warband bank (the warband bank line itself is untouched).
]]

local NAME = "bagnon"
local LABEL = "Bagnon gold display"
local MIN_API = 2

local core = _G.DepositBoxRemastered
local API = core and core.API

if not API or (API.version or 0) < MIN_API then
	DEFAULT_CHAT_FRAME:AddMessage("|cffe0b040DepositBox|r: the Bagnon plugin needs a newer DepositBox Remastered. Update both together.")
	return
end

local BB       -- the addon table that owns the PlayerMoney class
local BB_NAME  -- which global it was found on

-- Where BagBrother's classes can live, in order of preference.
local CANDIDATES = { "Bagnon", "Bagnonium", "BagBrother" }

local function findHost()
	for _, name in ipairs(CANDIDATES) do
		local t = _G[name]
		if type(t) == "table" and type(t.PlayerMoney) == "table"
			and type(t.PlayerMoney.Update) == "function" then
			return t, name
		end
	end
	return nil
end
local seen = setmetatable({}, { __mode = "k" }) -- money widgets we've adjusted

local function isPlayerMoneyWidget(widget)
	return BB and getmetatable(widget) == BB.PlayerMoney
end

-- Purse for any Bagnon owner (character), or nil if DepositBox doesn't know it.
local function purseOf(owner)
	if not owner or owner.isguild then return nil end
	local real = owner.GetMoney and owner:GetMoney() or 0
	if not owner.offline then return API.GetSpendable(real) end
	local savings = API.GetDepositByDisplayName(owner.name, owner.realm)
	if not savings then return nil end
	return math.max(0, real - savings)
end

local function adjustedAmount(widget)
	local owner = widget.GetOwner and widget:GetOwner()
	if not owner or owner.isguild then return nil end

	local real = owner.GetMoney and owner:GetMoney() or 0

	if not owner.offline then
		-- The character you're playing.
		return API.GetSpendable(real)
	end

	-- An alt: subtract that character's Deposit Box if we know it.
	local deposit = API.GetDepositByDisplayName(owner.name, owner.realm)
	if not deposit then return nil end
	local shown = real - deposit
	if shown < 0 then shown = 0 end
	return shown
end

local function onUpdate(widget)
	if not isPlayerMoneyWidget(widget) then return end
	if not API.IsReady() then return end
	seen[widget] = true

	local amount = adjustedAmount(widget)
	if not amount then return end

	-- Same formatting Bagnon uses: GetMoneyString(money, true), width + 8.
	widget:SetText(GetMoneyString(amount, true))
	widget:SetWidth(widget:GetTextWidth() + 8)
end


-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------
local fixing = false
local tooltipOK = false

local function clean(text)
	if type(text) ~= "string" then return "" end
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return strtrim(text)
end

local function fixTooltip(tt, widget)
	-- Same list Bagnon builds: non-guild owners with gold, richest first.
	local liquid = {}
	for _, owner in BB.Owners:Iterate() do
		local money = not owner.isguild and owner:GetMoney()
		if money and money > 0 then
			table.insert(liquid, { owner = owner, money = money })
		end
	end
	table.sort(liquid, function(a, b) return (a.money or 0) > (b.money or 0) end)

	local shownByName = {}
	local total, overflow, changed = 0, 0, false
	for i, e in ipairs(liquid) do
		local purse = purseOf(e.owner)
		local amount = purse or e.money
		if purse and purse ~= e.money then changed = true end
		if i <= 10 or e.owner.favorite then
			shownByName[e.owner.name] = amount
		else
			overflow = overflow + amount
		end
		total = total + amount
	end
	if not changed then return end

	local account = 0
	if C_Bank and C_Bank.FetchDepositedMoney then
		account = C_Bank.FetchDepositedMoney(2) or 0
	end

	local n = tt:NumLines()
	for i = 2, n do
		local left = _G["GameTooltipTextLeft" .. i]
		local right = _G["GameTooltipTextRight" .. i]
		if left and right then
			local raw = left:GetText() or ""
			local l = clean(raw)
			if shownByName[l] then
				right:SetText(GetMoneyString(shownByName[l], true, true))
			elseif raw:find("INV_Misc_QuestionMark", 1, true) and overflow > 0 then
				-- Bagnon's "Others" line (marked with the question-mark icon)
				right:SetText(GetMoneyString(overflow, true, true))
			elseif i == n then
				-- Bagnon's last line is the Total.
				local gray = widget.Gray or "%s"
				right:SetText(gray:format(GetMoneyString(total + account, true)))
			end
		end
	end

	fixing = true
	tt:Show()
	fixing = false
end

local function onTooltipShow(tt)
	if fixing or not API.IsReady() then return end
	local owner = tt:GetOwner()
	if not isPlayerMoneyWidget(owner) then return end
	local ok, err = pcall(fixTooltip, tt, owner)
	if not ok then API.LogError("bagnon tooltip", err) end
end

-- Deposit Box changed without a PLAYER_MONEY event (transfer): redraw.
local function refreshAll()
	for widget in pairs(seen) do
		if widget:IsVisible() and widget.Update then
			widget:Update() -- Bagnon redraws, then our hook adjusts it
		end
	end
end

local function install()
	BB, BB_NAME = findHost()
	if not BB then
		return false, "Bagnon's money display class not found (looked in: "
			.. table.concat(CANDIDATES, ", ") .. ")"
	end

	hooksecurefunc(BB.PlayerMoney, "Update", function(widget)
		local ok, err = pcall(onUpdate, widget)
		if not ok then API.LogError("bagnon money", err) end
	end)

	API.OnChange(refreshAll)

	-- Tooltip part: optional; if it can't install, the gold number still works.
	if GameTooltip and BB.Owners and BB.Owners.Iterate then
		hooksecurefunc(GameTooltip, "Show", onTooltipShow)
		tooltipOK = true
		return true
	end
	return true, "tooltip: Bagnon owner list not found"
end

local ok, installed, reason = pcall(install)
if not ok then
	API.LogError("bagnon install", installed)
	API.RegisterIntegration(NAME, LABEL, false, "install error: " .. tostring(installed))
else
	local label = installed and (LABEL .. (tooltipOK and " + tooltip" or "") .. " (via " .. tostring(BB_NAME) .. ")") or LABEL
	API.RegisterIntegration(NAME, label, installed, reason)
end
