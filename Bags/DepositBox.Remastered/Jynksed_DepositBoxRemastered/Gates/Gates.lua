--[[
	DepositBox Remastered - Gates/Gates.lua

	Registry and shared decision logic for spending gates.

	Each gate lives in its own file, registers itself here, and checks on
	install that everything it hooks still exists. If a game patch breaks a
	gate, only that gate switches off (and /dbox status says so) - the rest
	of the addon keeps working.
]]

local addonName, ns = ...

local Gates = {}
ns.Gates = Gates

local Compat = ns.Compat
local Data = ns.Data
local Ledger = ns.Ledger

Gates.list = {}      -- ordered gate definitions
Gates.byName = {}
Gates.status = {}    -- [name] = { installed = bool, reason = string|nil }

-- Spend points not gated yet in this build (shown by /dbox status).
-- Only GOLD is ever gated. Other currencies (honor, tokens, badges...)
-- are never read, counted or blocked.
Gates.uncovered = {
	"Transmogrification costs",
	"Buying bank tabs (Blizzard-only action; wrapping it breaks the free first tab)",
	"Anything Blizzard adds later that isn't listed in /dbox status",
}

-- Most recent allowed spend, so the tracker can label the money change.
Gates.lastAllowed = nil

--[[
	def = {
		name    = "merchant",          -- id used in saved settings / commands
		label   = "Merchant purchases",
		install = function() return ok, reason end,
		onMoneyChanged = function() end, -- optional
	}
]]
function Gates.Register(def)
	table.insert(Gates.list, def)
	Gates.byName[def.name] = def
end

--[[
	Wrap one spend function so the gate decides whether it runs.
		gate        - gate name (for Decide / settings)
		tbl, key    - where the function lives (_G for globals, or C_Xxx)
		costFn(...) - gets the call's arguments, returns GOLD cost in copper
		              (0 = free, nil = couldn't read -> blocks)
		blocked     - value returned to the caller when blocked (e.g. false)
	Returns true, or false + reason.
]]
function Gates.Wrap(gate, tbl, key, costFn, blocked)
	if type(tbl) ~= "table" then return false, key .. ": API table missing" end
	local original = tbl[key]
	if type(original) ~= "function" then return false, key .. " not found" end

	local id = (tbl == _G) and key or (tostring(gate) .. ":" .. key)
	if Compat.originals[id] then return true end
	Compat.originals[id] = original

	tbl[key] = function(...)
		local ok, cost = Compat.Try(gate .. " cost (" .. key .. ")", costFn, ...)
		if not ok then cost = nil end
		if Gates.Decide(gate, cost) then
			return original(...)
		end
		return blocked
	end
	return true
end

--[[
	Install several wraps for one gate. specs = { {tbl, key, costFn, blocked}, ... }
	Some functions don't exist in every client; the gate counts as installed
	if at least one wrap worked, and reports the ones that were skipped.
]]
function Gates.WrapMany(gate, specs)
	local done, missing = 0, {}
	for _, sp in ipairs(specs) do
		local ok, err = Gates.Wrap(gate, sp[1], sp[2], sp[3], sp[4])
		if ok then
			done = done + 1
		else
			table.insert(missing, err)
		end
	end
	if done == 0 then
		return false, table.concat(missing, "; ")
	end
	if #missing > 0 then
		return true, "partial - skipped: " .. table.concat(missing, "; ")
	end
	return true
end

function Gates.InstallAll()
	for _, def in ipairs(Gates.list) do
		local ok, installed, reason = pcall(def.install)
		if not ok then
			Compat.LogError("install " .. def.name, installed)
			Gates.status[def.name] = { installed = false, reason = "install error: " .. tostring(installed) }
		else
			Gates.status[def.name] = { installed = installed and true or false, reason = reason }
		end
	end
end

function Gates.IsInstalled(name)
	local st = Gates.status[name]
	return st and st.installed or false
end

-- Called by the tracker after every real money change.
function Gates.OnMoneyChanged()
	for _, def in ipairs(Gates.list) do
		if def.onMoneyChanged and Gates.IsInstalled(def.name) then
			Compat.Try("onMoneyChanged " .. def.name, def.onMoneyChanged)
		end
	end
end

function Gates.GetSpendable()
	if not Data.Ready() then return nil end
	return Ledger.Spendable(Data.char.ledger, Compat.GetMoney())
end

-- What a gate may let you spend: the purse, plus the box you've chosen to
-- pay from (if any).
function Gates.GetSpendingPower()
	if not Data.Ready() then return nil end
	local power = Gates.GetSpendable() or 0
	local src = ns.Tracker and ns.Tracker.GetPayFrom and ns.Tracker.GetPayFrom()
	if src then
		power = power + (Ledger.BalanceOf(Data.char.ledger, 0, src) or 0)
	end
	return power
end

-- Block sounds (all used by Forever's own UI code). Values are SOUNDKIT keys.
Gates.SOUNDS = { "coin_cancel", "coin_jingle", "lock_clunk", "locked", "raid_warning", "none" }
Gates.SOUND_NAMES = {
	coin_cancel = "Coin cancel", coin_jingle = "Coin jingle", lock_clunk = "Lock clunk",
	locked = "Locked", raid_warning = "Raid warning", none = "None",
}
local SOUND_KITS = {
	coin_cancel = "IG_BACKPACK_COIN_CANCEL",
	coin_jingle = "LOOT_WINDOW_COIN_SOUND",
	lock_clunk = "TRADING_POST_UI_ITEM_LOCKING",
	locked = "UI_70_ARTIFACT_FORGE_APPEARANCE_LOCKED",
	raid_warning = "RAID_WARNING",
}

function Gates.PlayBlockSound(key)
	local kit = SOUND_KITS[key or ""]
	local id = kit and SOUNDKIT and SOUNDKIT[kit]
	if id then PlaySound(id, "Master") end
end

Gates.CHAT_STYLES = { "banner", "line", "off" }
Gates.CHAT_STYLE_NAMES = { banner = "Banner", line = "Single line", off = "Off" }

local COIN = "|TInterface\\Icons\\INV_Misc_Coin_01:14:14:0:0|t"
local RULE = "|cffff4040" .. string.rep("-", 44) .. "|r"

local function chatBlock(style, name, cost, purse, reasonText)
	local chat = DEFAULT_CHAT_FRAME
	local detail
	if cost then
		detail = string.format("Costs %s - your purse has %s", Compat.FormatMoneyPlain(cost), Compat.FormatMoneyPlain(purse))
	else
		detail = reasonText or "the price couldn't be read"
	end
	local head = COIN .. " |cffe0b040DepositBox:|r |cffff6060You can't afford this!|r"
	if style == "line" then
		chat:AddMessage(head .. "  |cffd0d0d0" .. detail .. "|r")
	else
		chat:AddMessage(RULE)
		chat:AddMessage(head)
		chat:AddMessage("      |cffd0d0d0" .. detail .. "|r  |cff808080(" .. name .. ")|r")
		chat:AddMessage(RULE)
	end
end

local lastChatTime, lastSoundTime = 0, 0

function Gates.Block(name, cost, reasonText)
	local spendable = Gates.GetSpendingPower() or 0
	Compat.ShowError(reasonText or "Not enough gold in your purse. Your Deposit Box holds the rest.")

	local now = Compat.GetTime()
	-- Sound: at most twice a second.
	if now - lastSoundTime > 0.5 then
		lastSoundTime = now
		Compat.Try("block sound", Gates.PlayBlockSound, Data.GetSetting("blockSound"))
	end
	-- Chat: throttled so spam-clicking doesn't flood chat.
	local style = Data.GetSetting("chatStyle") or "banner"
	if style ~= "off" and now - lastChatTime > 2 then
		lastChatTime = now
		Compat.Try("block chat", chatBlock, style, name, cost, spendable, reasonText)
	end

	Data.AddStat("blockedCount", 1)
	if cost and cost > 0 then
		Data.AddStat("blockedAmount", cost)
	end
	Data.Log("blocked", cost or 0, name)
	if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

--[[
	The core decision every gate makes.
	cost: copper the action would spend, or nil if it couldn't be read.
	Returns true if the action may go ahead.

	Unknown cost FAILS CLOSED (blocks) so a game patch that breaks price
	reading can never silently let box gold be spent. If that happens the
	gate can be switched off with /dbox gate <name> off until it's fixed.
]]
function Gates.Decide(name, cost)
	if not Data.Ready() then return true end
	if not Gates.IsInstalled(name) then return true end
	if not Data.IsGateEnabled(name) then return true end

	if cost == nil then
		Gates.Block(name, nil, "DepositBox couldn't read the price, so it blocked this. See /dbox status.")
		return false
	end

	if cost <= 0 then return true end

	local spendable = Gates.GetSpendingPower() or 0
	-- AH posting fee shared by % (0.8.7): any of your gold may pay it.
	local fee = Gates.postingFee
	Gates.postingFee = nil
	if fee and name == "auction" and (Data.GetSetting("ahFeeFrom") or "purse") ~= "purse" then
		if cost <= Compat.GetMoney() then
			Gates.lastAllowed = { name = name, time = Compat.GetTime() }
			if ns.Tracker and ns.Tracker.ExpectFee then ns.Tracker.ExpectFee(cost) end
			return true
		end
	end
	if cost <= spendable then
		Gates.lastAllowed = { name = name, time = Compat.GetTime() }
		return true
	end

	-- Purse shortfall (0.9.9): borrow the difference from the lender list.
	if ns.Tracker and ns.Tracker.CanCoverShortfall and ns.Tracker.CanCoverShortfall(cost - spendable)
		and cost <= Compat.GetMoney() then
		Gates.lastAllowed = { name = name, time = Compat.GetTime() }
		ns.Tracker.ExpectShortfall()
		return true
	end

	Gates.Block(name, cost)
	return false
end

-- Label for a spend that just happened, if a gate allowed it moments ago.
function Gates.RecentAllowedCategory()
	local la = Gates.lastAllowed
	if la and (Compat.GetTime() - la.time) < 5 then
		return la.name
	end
	return nil
end
