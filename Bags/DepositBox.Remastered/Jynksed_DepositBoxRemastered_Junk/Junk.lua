--[[
	DepositBox Remastered - Junk.lua

	Alt + Left-click the DepositBox icon: delete your cheapest JUNK stack.
	  - Junk = grey (poor quality) items only. Nothing white or better is
	    ever touched, so Blizzard's own "type DELETE" confirmation for good
	    items never comes into it.
	  - Cheapest = lowest TOTAL vendor value of the stack (sell price x count),
	    so a 2g single goes before a 20 x 1g stack.
	  - One deletion per click. The deletion itself always happens inside
	    your click (the alt-click, or the Delete button of our own confirm
	    box) - nothing is automated or scheduled.
	Loot swap (0.7.1): while looting with FULL bags, the same click deletes
	your cheapest junk stack and loots the most valuable item that didn't fit
	- but only if the junk is worth less. One swap per click; both steps
	happen inside the click. Also offered by a button on the loot window.
	Written from scratch; Delete Cheapest (Kfaa) and LootTriage (Krelock)
	used only as references.
	APIs checked against Forever 1.60.1: C_Container.GetContainerItemInfo
	(quality, hasNoValue, isLocked, stackCount, hyperlink, itemID),
	C_Item.GetItemInfo (11th return = sellPrice), C_Container.PickupContainerItem,
	CursorHasItem, DeleteCursorItem.
]]

-- Part of DepositBox Remastered: uses its internal namespace.
local ns = _G.DepositBoxRemastered and _G.DepositBoxRemastered.ns
if not ns then return end

local Junk = {}
ns.Junk = Junk

local Compat = ns.Compat
local Data = ns.Data

-- Default "never delete" items (shared list). Hearthstone, Skinning Knife,
-- Flint and Tinder, Mining Pick, Fishing Pole, Blacksmith Hammer,
-- Runed Copper Rod (0.8.2).
Junk.DEFAULT_IGNORE = { 6948, 7005, 4471, 2901, 6256, 5956, 6218 }

local POOR = (Enum and Enum.ItemQuality and Enum.ItemQuality.Poor) or 0

--[[
	"Never destroy these types" (0.8.0). Item class / subclass IDs from
	Forever's own item data (Enum.ItemClass, ItemConsumableSubclass; trade
	goods subclasses are checked at runtime with GetItemSubClassInfo so only
	categories that exist in this client are offered).
		key = { label group, classID, subclassID or nil (= whole class) }
]]
Junk.CATEGORIES = {
	{ key = "recipe",      group = "Recipes",     class = 9 },
	{ key = "cloth",       group = "Trade goods", class = 7, sub = 5 },
	{ key = "leather",     group = "Trade goods", class = 7, sub = 6 },
	{ key = "metal",       group = "Trade goods", class = 7, sub = 7 },
	{ key = "herb",        group = "Trade goods", class = 7, sub = 9 },
	{ key = "cooking",     group = "Trade goods", class = 7, sub = 8 },
	{ key = "elemental",   group = "Trade goods", class = 7, sub = 10 },
	{ key = "enchanting",  group = "Trade goods", class = 7, sub = 12 },
	{ key = "parts",       group = "Trade goods", class = 7, sub = 1 },
	{ key = "jewel",       group = "Trade goods", class = 7, sub = 4 },
	{ key = "food",        group = "Consumables", class = 0, sub = 5 },
	{ key = "potion",      group = "Consumables", class = 0, sub = 1 },
	{ key = "elixir",      group = "Consumables", class = 0, sub = 2 },
	{ key = "flask",       group = "Consumables", class = 0, sub = 3 },
	{ key = "bandage",     group = "Consumables", class = 0, sub = 7 },
	{ key = "scroll",      group = "Consumables", class = 0, sub = 4 },
	{ key = "reagent",     group = "Other",       class = 5 },
	{ key = "key",         group = "Other",       class = 13 },
	{ key = "bag",         group = "Other",       class = 1 },
	{ key = "ammo",        group = "Other",       class = 6 },
	{ key = "gem",         group = "Other",       class = 3 },
}
-- Each default is added ONCE to the shared lists - new defaults reach
-- existing installs, and anything the player removed stays removed.
local function seedDefaults()
	local db = Data.db
	if not db then return end
	if type(db.junkIgnore) ~= "table" then db.junkIgnore = {} end
	if type(db.junkProtect) ~= "table" then db.junkProtect = {} end
	if type(db.junkIgnoreDefaultsAdded) ~= "table" then
		db.junkIgnoreDefaultsAdded = {}
		if db.junkIgnoreSeeded then
			-- 0.7.2-0.8.1 already added these six; don't re-add any removed.
			for _, id in ipairs({ 6948, 7005, 4471, 2901, 6256, 5956 }) do db.junkIgnoreDefaultsAdded[id] = true end
		end
	end
	for _, id in ipairs(Junk.DEFAULT_IGNORE) do
		if not db.junkIgnoreDefaultsAdded[id] then
			db.junkIgnore[id] = true
			db.junkIgnoreDefaultsAdded[id] = true
		end
	end
	db.junkIgnoreSeeded = true
	if not db.junkProtectSeeded then
		for k in pairs(Junk.DEFAULT_PROTECT) do db.junkProtect[k] = true end
		db.junkProtectSeeded = true
	end
end
Junk.SeedDefaults = seedDefaults

Junk.DEFAULT_PROTECT = { recipe = true, cloth = true, leather = true, metal = true, herb = true, cooking = true,
	elemental = true, enchanting = true, food = true, potion = true, elixir = true, flask = true, bandage = true }

-- The game's own name for a category (nil if this client doesn't have it).
function Junk.CategoryName(cat)
	local name
	if cat.sub then
		if C_Item and C_Item.GetItemSubClassInfo then name = C_Item.GetItemSubClassInfo(cat.class, cat.sub)
		elseif _G.GetItemSubClassInfo then name = GetItemSubClassInfo(cat.class, cat.sub) end
	else
		if C_Item and C_Item.GetItemClassInfo then name = C_Item.GetItemClassInfo(cat.class)
		elseif _G.GetItemClassInfo then name = GetItemClassInfo(cat.class) end
	end
	if type(name) ~= "string" or name == "" then return nil end
	return name
end

local function isProtectedType(itemID)
	local getInstant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if not getInstant then return false end
	local _, _, _, _, _, classID, subClassID = getInstant(itemID)
	if not classID then return false end
	for _, cat in ipairs(Junk.CATEGORIES) do
		if Data.IsTypeProtected(cat.key) and classID == cat.class and (cat.sub == nil or subClassID == cat.sub) then
			return true
		end
	end
	return false
end

-- Highest quality allowed to be destroyed: 0 grey, 1 white, 2 green.
local function maxQuality()
	local q = tonumber(Data.GetSetting("destroyQuality")) or POOR
	if q < 0 then q = 0 elseif q > 2 then q = 2 end
	return q
end

-- May this bag item be destroyed? (quality limit + safety rules)
local function destroyable(info, bag, slot)
	if not info or info.isLocked then return false end
	if (info.quality or 99) > maxQuality() then return false end
	if Data.IsJunkIgnored(info.itemID) then return false end
	if isProtectedType(info.itemID) then return false end
	if info.quality and info.quality > POOR then
		-- white / green: never items without vendor value, never quest items
		if info.hasNoValue then return false end
		if C_Container.GetContainerItemQuestInfo then
			local q = C_Container.GetContainerItemQuestInfo(bag, slot)
			if q and (q.isQuestItem or q.questID) then return false end
		end
	end
	return true
end
Junk.Destroyable = destroyable

local function sellPriceOf(itemID, link)
	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if not getInfo then return nil end
	local price = select(11, getInfo(link or itemID))
	return price
end

-- Every item allowed to be destroyed, cheapest (total stack value) first.
-- Each: { bag, slot, itemID, link, count, value }
function Junk.Candidates()
	local list = {}
	if not (C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerNumSlots) then
		return list, "bag API not found"
	end
	local lastBag = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
	for bag = 0, lastBag do
		for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if destroyable(info, bag, slot) then
				local count = info.stackCount or 1
				local value
				if info.hasNoValue then
					value = 0
				else
					local price = sellPriceOf(info.itemID, info.hyperlink)
					value = price and price * count or nil
				end
				if value then
					table.insert(list, { bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink, count = count, value = value })
				end
			end
		end
	end
	table.sort(list, function(a, b)
		if a.value ~= b.value then return a.value < b.value end
		if a.bag ~= b.bag then return a.bag < b.bag end
		return a.slot < b.slot
	end)
	return list
end

-- Returns { bag, slot, itemID, link, count, value } for the cheapest junk stack.
function Junk.FindCheapest()
	if not (C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerNumSlots) then
		return nil, "bag API not found"
	end
	local best
	local lastBag = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4
	for bag = 0, lastBag do
		for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if destroyable(info, bag, slot) then
				local count = info.stackCount or 1
				local value
				if info.hasNoValue then
					value = 0
				else
					local price = sellPriceOf(info.itemID, info.hyperlink)
					value = price and price * count or nil
				end
				if value and (not best or value < best.value) then
					best = { bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink, count = count, value = value }
				end
			end
		end
	end
	return best
end

-- The slot must still hold the same item we picked.
local function stillThere(target)
	local info = C_Container.GetContainerItemInfo(target.bag, target.slot)
	return info and info.itemID == target.itemID and destroyable(info, target.bag, target.slot)
end

local function describe(t)
	return string.format("%s%s (worth %s)", t.link or "?", t.count > 1 and (" x" .. t.count) or "",
		Compat.FormatMoneyPlain(t.value))
end

-- Small trace of the last delete attempts, shown in /dbox diag (0.7.9).
Junk.trace = {}
local function trace(msg)
	table.insert(Junk.trace, (date and date("%H:%M:%S") or "?") .. " " .. msg)
	while #Junk.trace > 12 do table.remove(Junk.trace, 1) end
end

-- Is the item on the cursor still `target`? (GetCursorInfo: "item", itemID)
local function cursorHolds(target)
	if not CursorHasItem() then return false end
	if GetCursorInfo then
		local kind, id = GetCursorInfo()
		return kind == "item" and id == target.itemID
	end
	return true
end

--[[
	Must run inside a click (hardware event). Picks the junk up and asks the
	game to destroy it. The server confirms a moment later, so we DON'T check
	the cursor straight away (0.7.10 - checking at once cancelled destroys
	that were going through). About a second later: if the item is still
	on the cursor, it's put back and you're told. onDone(ok) is called then.
	Returns true if the destroy was requested.
]]
local VERIFY_DELAY = 1.0
local blizzConfirmAt = 0
local delFrame = CreateFrame("Frame")
pcall(delFrame.RegisterEvent, delFrame, "DELETE_ITEM_CONFIRM")
delFrame:SetScript("OnEvent", function() blizzConfirmAt = GetTime() end)

local function deleteNow(target, onDone)
	if CursorHasItem() then
		Compat.Print("Put down the item on your cursor first.")
		trace("skip: cursor busy")
		return false
	end
	if not stillThere(target) then
		Compat.Print("That junk moved or changed - nothing deleted.")
		trace("skip: item moved")
		return false
	end
	C_Container.PickupContainerItem(target.bag, target.slot)
	if not CursorHasItem() then
		trace("pickup failed")
		Compat.Print("Couldn't pick up " .. describe(target) .. " - nothing deleted.")
		return false
	end
	DeleteCursorItem()
	trace("destroy requested " .. tostring(target.link))
	C_Timer.After(VERIFY_DELAY, function()
		if cursorHolds(target) and (GetTime() - blizzConfirmAt) < (VERIFY_DELAY + 0.5) then
			-- The game is asking you to confirm (white/green items): leave it.
			trace("waiting for the game's own confirm box")
			Compat.Print("Confirm the game's own box to destroy " .. describe(target) .. ".")
			if onDone then onDone(false) end
			return
		end
		if cursorHolds(target) then
			-- Genuinely not destroyed: put it back, never leave it held.
			ClearCursor()
			trace("not destroyed after " .. VERIFY_DELAY .. "s - item put back")
			Compat.Print("Couldn't destroy " .. describe(target) .. " - it's back in your bags.")
			if onDone then onDone(false) end
			return
		end
		trace("destroyed " .. tostring(target.link))
		Compat.Print("Deleted " .. describe(target) .. ".")
		Data.AddStat("junkDeleted", 1)
		if onDone then onDone(true) end
	end)
	return true
end

-- 0.8.0: no confirmation popup. Holding Alt (or the "left-click works"
-- option) is the confirmation; the action runs in the click itself.
local function confirmThen(info, action)
	action()
end

-- ---------------------------------------------------------------------------
-- Loot swap
-- ---------------------------------------------------------------------------
local LOOT_ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
local lootOpen = false

-- Free slots in ordinary bags (special bags like soul bags don't count).
local function freeGeneralSlots()
	local free = 0
	local lastBag = _G.NUM_BAG_SLOTS or 4
	for bag = 0, lastBag do
		local n, family = C_Container.GetContainerNumFreeSlots(bag)
		if (family or 0) == 0 then free = free + (n or 0) end
	end
	return free
end

-- The loot item worth most that is still waiting in the loot window.
local function bestLoot()
	if not (GetNumLootItems and GetLootSlotInfo and GetLootSlotLink) then return nil end
	local best
	for slot = 1, (GetNumLootItems() or 0) do
		if not GetLootSlotType or GetLootSlotType(slot) == LOOT_ITEM then
			local texture, name, quantity, _, quality, locked, isQuestItem = GetLootSlotInfo(slot)
			local link = GetLootSlotLink(slot)
			if link and not locked then
				local price = sellPriceOf(nil, link) or 0
				local value = price * (quantity or 1)
				-- quest items first, then the most valuable
				local rank = isQuestItem and math.huge or value
				if not best or rank > best.rank then
					best = { slot = slot, link = link, name = name, quantity = quantity or 1, value = value,
						rank = rank, quest = isQuestItem, quality = quality or 1, texture = texture }
				end
			end
		end
	end
	return best
end

--[[
	What a swap would do right now, or nil + reason:
		"not looting" | "room" (bags not full) | "no loot" | "no junk" | "worth more"
]]
--[[
	0.8.4 - the swap has one of four states, each with its own look:
		"cheaper"  green  : the item to destroy is worth less than the loot
		"quest"    gold   : quest loot, nothing cheaper - always make room
		"forced"   red    : green+ loot, nothing cheaper - destroy anyway?
		"low"      dimmed : grey/white loot, nothing cheaper - destroy anyway?
	Ctrl+click steps to the next item in line (selection); state follows it.
]]
local selection, selectionLoot = 1, nil

function Junk.SwapPlan()
	if not lootOpen then return nil, "not looting" end
	if freeGeneralSlots() > 0 then return nil, "room" end
	local loot = bestLoot()
	if not loot then return nil, "no loot" end
	local list = Junk.Candidates()
	if #list == 0 then return nil, "no junk" end
	if selectionLoot ~= loot.link then selection, selectionLoot = 1, loot.link end
	if selection > #list then selection = 1 end
	local junk = list[selection]
	local state
	if junk.value < loot.value then state = "cheaper"
	elseif loot.quest then state = "quest"
	elseif (loot.quality or 1) >= 2 then state = "forced"
	else state = "low" end
	return { junk = junk, loot = loot, state = state, index = selection, count = #list,
		cheaperExists = list[1].value < loot.value }
end

function Junk.NextChoice()
	selection = selection + 1
	if Junk.UpdateButton then Junk.UpdateButton() end
end

local function lootText(l)
	local v = Compat.FormatMoneyPlain(l.value) .. (l.quest and ", quest item" or "")
	return string.format("%s%s (%s)", l.link or l.name or "?", l.quantity > 1 and (" x" .. l.quantity) or "", v)
end

-- Is the junk's bag slot empty now (destroy processed)?
local function slotFreed(target)
	return C_Container.GetContainerItemInfo(target.bag, target.slot) == nil
end

local function doSwap(plan)
	if not deleteNow(plan.junk) then return end
	-- Loot as soon as the junk's slot is actually empty (checked every
	-- 0.1s for up to 2s); then the item has somewhere to go.
	local tries = 0
	local function tryLoot()
		tries = tries + 1
		if not lootOpen or GetLootSlotLink(plan.loot.slot) ~= plan.loot.link then return end
		if slotFreed(plan.junk) then
			LootSlot(plan.loot.slot)
			trace("loot requested")
			return
		end
		if tries < 20 then
			C_Timer.After(0.1, tryLoot)
		else
			trace("slot not freed - loot left for you")
			Compat.Print("Room not made yet - click " .. (plan.loot.link or "the loot") .. " to take it when it is.")
		end
	end
	tryLoot()
end

function Junk.RunSwap()
	local plan, why = Junk.SwapPlan()
	if not plan then
		if why == "no junk" then
			Compat.Print("No junk to make room with.")
		elseif why == "room" then
			Compat.Print("You still have room in your bags.")
		else
			Compat.Print("Nothing to make room for.")
		end
		return
	end
	confirmThen({ junk = plan.junk, loot = plan.loot }, function() doSwap(plan) end)
end

-- "Require Alt to destroy (safety)" = the old confirmation setting turned on.
function Junk.RequireAlt()
	return not Data.GetSetting("junkNoConfirm")
end

-- ---------------------------------------------------------------------------
-- Ignore list helpers (shared by all characters)
-- ---------------------------------------------------------------------------
-- Item ID from a link, an ID, or a (cached) item name.
function Junk.ResolveItem(text)
	if type(text) == "number" then return text end
	if type(text) ~= "string" then return nil end
	local id = text:match("item:(%d+)")
	if id then return tonumber(id) end
	id = tonumber(strtrim(text))
	if id then return id end
	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if getInfo then
		local _, link = getInfo(strtrim(text))
		id = link and link:match("item:(%d+)")
		if id then return tonumber(id) end
	end
	return nil
end

function Junk.ItemLabel(itemID)
	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	local name, link = nil, nil
	if getInfo then name, link = getInfo(itemID) end
	return link or name or ("item #" .. tostring(itemID))
end

function Junk.ItemIcon(itemID)
	if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(itemID) end
	if _G.GetItemIcon then return GetItemIcon(itemID) end
	return 134400 -- question mark
end

function Junk.Ignore(itemID, quiet)
	if not itemID then return false end
	Data.SetJunkIgnored(itemID, true)
	if not quiet then Compat.Print(Junk.ItemLabel(itemID) .. " will never be deleted.") end
	if Junk.UpdateButton then Junk.UpdateButton() end
	-- At the loot window: moved on to the next cheapest - or nothing left.
	if lootOpen and not quiet and not Junk.SwapPlan() then
		local _, why = Junk.SwapPlan()
		if why == "no junk" then Compat.Print("No more junk to destroy.") end
	end
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
	return true
end

function Junk.Unignore(itemID, quiet)
	if not itemID then return false end
	Data.SetJunkIgnored(itemID, false)
	if not quiet then Compat.Print(Junk.ItemLabel(itemID) .. " removed from the ignore list.") end
	if Junk.UpdateButton then Junk.UpdateButton() end
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
	return true
end

function Junk.IgnoredList()
	local out = {}
	for id in pairs(Data.db and Data.db.junkIgnore or {}) do table.insert(out, id) end
	table.sort(out)
	return out
end

-- ---------------------------------------------------------------------------
-- Button on the loot window: [junk icon] > [loot icon]
-- ---------------------------------------------------------------------------
local swapBtn
local currentPlan

local LOOK = {
	--          tint r,g,b,a                 mark  mark colour   headline
	cheaper = { 0.10, 0.75, 0.10, 0.35, ">", "|cff40ff40", "|cff40ff40Swap: worth less|r" },
	quest   = { 0.95, 0.75, 0.10, 0.40, "!", "|cffffd100", "|cffffd100Quest item: making room|r" },
	forced  = { 0.95, 0.10, 0.10, 0.45, "!", "|cffff4040", "|cffff4040Nothing cheaper: destroy your cheapest anyway?|r" },
	low     = { 0.35, 0.35, 0.35, 0.35, "!", "|cffb0b0b0", "|cffb0b0b0Nothing cheaper: this loot is worth less than anything you'd destroy|r" },
}

local function showTooltip(self)
	local plan = currentPlan
	if not plan then return end
	local look = LOOK[plan.state]
	local diff = plan.junk.value - plan.loot.value
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(look[7], 1, 1, 1, true)
	GameTooltip:AddDoubleLine("Destroy:", describe(plan.junk), 1, 0.5, 0.5, 1, 1, 1)
	GameTooltip:AddDoubleLine("Loot:", lootText(plan.loot), 0.5, 1, 0.5, 1, 1, 1)
	if plan.state == "cheaper" then
		GameTooltip:AddLine("Worth " .. Compat.FormatMoneyPlain(-diff) .. " less than the loot.", 0.6, 1, 0.6, true)
	elseif plan.state == "quest" then
		GameTooltip:AddLine("Quest item - always made room for. (Your item is worth "
			.. Compat.FormatMoneyPlain(diff) .. " more at a vendor.)", 1, 0.85, 0.3, true)
	else
		local what = plan.cheaperExists and "This choice" or "Your cheapest item"
		GameTooltip:AddLine(what .. " is worth " .. Compat.FormatMoneyPlain(diff) .. " MORE than the loot"
			.. (plan.cheaperExists and "." or " - nothing in your bags is cheaper."), 1, 0.4, 0.4, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(string.format("Choice %d of %d", plan.index, plan.count), 0.7, 0.7, 0.7)
	local click = Junk.RequireAlt() and "Alt+click" or "Click"
	GameTooltip:AddLine("|cff00ff00" .. click .. "|r: destroy + loot   |cff00ff00Ctrl+click|r: next item", 0.8, 0.8, 0.8)
	GameTooltip:AddLine("|cff00ff00Shift+click|r: never destroy this item", 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

local function updateButton()
	if not swapBtn then return end
	local plan = lootOpen and Data.Ready() and Junk.SwapPlan()
	currentPlan = plan or nil
	if plan then
		local look = LOOK[plan.state]
		swapBtn.junkIcon:SetTexture(Junk.ItemIcon(plan.junk.itemID))
		swapBtn.lootIcon:SetTexture(plan.loot.texture or 134400)
		swapBtn.tint:SetColorTexture(look[1], look[2], look[3], look[4])
		swapBtn.arrow:SetText(look[6] .. look[5] .. "|r")
		swapBtn:SetAlpha(plan.state == "low" and 0.6 or 1)
		swapBtn.state = plan.state
		swapBtn:Show()
		if GameTooltip:GetOwner() == swapBtn then showTooltip(swapBtn) end
	else
		swapBtn:Hide()
	end
end
Junk.UpdateButton = updateButton

local function buildButton()
	if swapBtn or not _G.LootFrame then return end
	local b = CreateFrame("Button", "DepositBoxRemasteredLootSwap", _G.LootFrame, "UIPanelButtonTemplate")
	b:SetSize(74, 26)
	b:SetPoint("TOP", _G.LootFrame, "BOTTOM", 0, -2)
	b:SetText("")
	-- State colour (green / gold / red / dimmed grey)
	b.tint = b:CreateTexture(nil, "ARTWORK")
	b.tint:SetPoint("TOPLEFT", 3, -3)
	b.tint:SetPoint("BOTTOMRIGHT", -3, 3)
	b.redTint = b.tint -- older name
	b.junkIcon = b:CreateTexture(nil, "OVERLAY")
	b.junkIcon:SetSize(18, 18)
	b.junkIcon:SetPoint("LEFT", 8, 0)
	b.arrow = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	b.arrow:SetPoint("CENTER", 0, 0)
	b.arrow:SetText(">")
	b.lootIcon = b:CreateTexture(nil, "OVERLAY")
	b.lootIcon:SetSize(18, 18)
	b.lootIcon:SetPoint("RIGHT", -8, 0)
	b:SetScript("OnEnter", showTooltip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function()
		if IsShiftKeyDown() then
			if currentPlan then Junk.Ignore(currentPlan.junk.itemID) end
			return
		end
		if IsControlKeyDown() then
			Junk.NextChoice() -- just pick the next item; nothing destroyed
			return
		end
		if IsAltKeyDown() or not Junk.RequireAlt() then
			Compat.Try("loot swap", Junk.RunSwap)
		else
			Compat.ShowError("Hold Alt and click to destroy the item and loot.")
		end
	end)
	b:Hide()
	swapBtn = b
end

local lootEvents = CreateFrame("Frame")
for _, e in ipairs({ "LOOT_OPENED", "LOOT_READY", "LOOT_CLOSED", "LOOT_SLOT_CLEARED", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do
	pcall(lootEvents.RegisterEvent, lootEvents, e)
end
lootEvents:SetScript("OnEvent", function(_, event)
	if event == "LOOT_OPENED" or event == "LOOT_READY" then
		lootOpen = true
		buildButton()
	elseif event == "LOOT_CLOSED" then
		lootOpen = false
		selection, selectionLoot = 1, nil
	end
	-- Item info (prices) can arrive a moment later; refresh shortly after.
	Compat.Try("loot swap button", updateButton)
	C_Timer.After(0.2, function() Compat.Try("loot swap button", updateButton) end)
end)

-- ---------------------------------------------------------------------------
-- Alt + Left-click entry point
-- ---------------------------------------------------------------------------
function Junk.Run()
	if not Data.Ready() then return end
	local target, err = Junk.FindCheapest()
	if not target then
		Compat.Print(err and ("Can't look for junk: " .. err) or "No junk to delete.")
		return
	end
	confirmThen({ junk = target }, function() deleteNow(target) end)
end

-- DepositBox's saved data is ready by the time this module loads.
Compat.Try("junk defaults", seedDefaults)
