-- Fishing Gear — Core
-- Saved data, gear snapshot / restore logic, events and slash commands.
-- WoW: Forever (Interface 16001, Lua 5.1)

local ADDON, ns = ...

local FG = {}
ns.FG = FG

---------------------------------------------------------------------------
-- Keybinding labels (Bindings.xml)
---------------------------------------------------------------------------
BINDING_HEADER_FISHINGGEAR = "Fishing Gear"
_G["BINDING_NAME_CLICK FishingGearButton:LeftButton"] = "Fishing gear button"
_G["BINDING_NAME_CLICK FishingGearSkullButton:LeftButton"] = "Split skull button (combat)"
_G["BINDING_NAME_CLICK FishingGearKeyButton:LeftButton"] = "Fishing key (gear on, cast, hook)"

---------------------------------------------------------------------------
-- Constants
---------------------------------------------------------------------------
local FIRST_SLOT   = INVSLOT_FIRST_EQUIPPED or 1
local LAST_SLOT    = INVSLOT_LAST_EQUIPPED or 19
local WEAPON_SLOTS = { 16, 17, 18 } -- main hand, off hand, ranged: the only slots that swap in combat

local ICONS = {
	fish  = "Interface\\Icons\\inv_cavefish_blue",
	pole  = "Interface\\Icons\\inv_fishingpole_02",
	skull = "Interface\\Icons\\inv_offhand_1h_artifactskulloferedar_d_05",
}
local FALLBACK_ICONS = {
	fish  = "Interface\\Icons\\INV_Misc_Fish_02",
	pole  = "Interface\\Icons\\INV_Fishingpole_01",
	skull = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
}
FG.icons = {}
for k, v in pairs(ICONS) do FG.icons[k] = v end

local DEFAULTS = {
	setName            = "",
	split              = false,
	snap               = true,
	main               = { scale = 1 },
	skull              = { scale = 1.5 },
	active             = false, -- wearing the fishing set (as far as we know)
	restore            = {},    -- [slot] = item link to put back, or false = slot was empty
	fishLinks          = {},    -- [slot] = what the fishing swap put in that slot (false = emptied)
	pendingAfterCombat = false, -- skull was clicked in combat; armor goes back when combat ends
	debug              = false,
	moveBack           = true,  -- swap back when you move, once you've cast your line
	iconCast           = true,  -- in fishing gear, clicking the icon casts (Shift+click swaps back)
	doubleClick        = false, -- double right-click to cast / hook
	doubleClickSpeed   = 0.2,
	sounds             = false, -- enhanced sounds while your line is out
	soundScale         = 1,
	autoLoot           = false,
	hideNames          = false,
	hideBobberIcon     = false,
	cvarBackup         = {},    -- settings changed while fishing, to put back
}

FG.inCombat = false
FG.moveMode = false
FG.busy     = false
FG.pending  = nil  -- in-flight fishing swap: { snapshot = {...} }

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function FG.Print(msg, ...)
	if select("#", ...) > 0 then msg = msg:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7Fishing Gear:|r " .. msg)
end

-- /fg debug: step-by-step trace in chat.
function FG.Debug(msg, ...)
	if not (FG.db and FG.db.debug) then return end
	if select("#", ...) > 0 then msg = msg:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7FG debug:|r |cffbbbbbb" .. msg .. "|r")
end

local function SlotList(t)
	local list = {}
	for slot in pairs(t) do list[#list + 1] = slot end
	table.sort(list)
	return #list > 0 and table.concat(list, ", ") or "none"
end
FG.SlotList = SlotList

function FG.VersionText()
	local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	local v = get and get(ADDON, "Version")
	return "Fishing Gear " .. (v or "?")
end

local function CopyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			CopyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

local function Trim(s)
	return (s or ""):match("^%s*(.-)%s*$")
end

local function ItemString(link)
	return link and link:match("|H(item:[^|]+)|h") or nil
end
FG.ItemString = ItemString

local function ItemID(link)
	return link and tonumber(link:match("item:(%-?%d+)")) or nil
end

-- false = empty slot. Compares item strings so link colour/name formatting can't matter.
local function SameItem(a, b)
	if not a or not b then return (not a) and (not b) end
	return ItemString(a) == ItemString(b)
end

local function EquippedLink(slot)
	return GetInventoryItemLink("player", slot) or false
end

-- Out-of-combat queue: anything that touches secure attributes or frame layout.
local oocQueue = {}
function FG.RunOOC(key, fn)
	if InCombatLockdown() then
		oocQueue[key] = fn
	else
		oocQueue[key] = nil
		fn()
	end
end

local function RunOOCQueue()
	if oocQueue.setup then
		local fn = oocQueue.setup
		oocQueue.setup = nil
		fn()
	end
	for key, fn in pairs(oocQueue) do
		oocQueue[key] = nil
		fn()
	end
end

local busyToken = 0
function FG.SetBusy(on)
	FG.busy = on and true or false
	busyToken = busyToken + 1
	if on then
		local token = busyToken
		C_Timer.After(8, function()
			if busyToken == token then FG.busy = false end
		end)
	end
end

---------------------------------------------------------------------------
-- Equipment sets
---------------------------------------------------------------------------
function FG.SetNames()
	local names = {}
	local ids = C_EquipmentSet.GetEquipmentSetIDs() or {}
	for _, id in ipairs(ids) do
		local name = C_EquipmentSet.GetEquipmentSetInfo(id)
		if name then names[#names + 1] = name end
	end
	table.sort(names, function(a, b) return a:lower() < b:lower() end)
	return names
end

-- Exact match first, then a case-insensitive match (returns the set's real name).
function FG.ResolveSetName(name)
	name = Trim(name)
	if name == "" then return nil end
	local id = C_EquipmentSet.GetEquipmentSetID(name)
	if id then
		return (C_EquipmentSet.GetEquipmentSetInfo(id)) or name
	end
	local lower = name:lower()
	for _, n in ipairs(FG.SetNames()) do
		if n:lower() == lower then return n end
	end
	return nil
end

function FG.GetSetID()
	local name = FG.db and FG.db.setName
	if not name or name == "" then return nil end
	return C_EquipmentSet.GetEquipmentSetID(name)
end

function FG.SetSetName(name)
	name = Trim(name)
	name = FG.ResolveSetName(name) or name
	FG.db.setName = name
	FG.RunOOC("setname", function()
		ns.Buttons.SetEquipSet(name ~= "" and name or nil)
	end)
	ns.Buttons.UpdateIcons()
	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
	return name
end

function FG.SetSplit(on)
	FG.db.split = on and true or false
	FG.RunOOC("split", function()
		ns.Buttons.SetSplitAttr(FG.db.split)
	end)
end

-- Which slots will the set touch? Used to build the combat restore macro before
-- the swap; the real list is worked out from what actually changed afterwards.
local function PredictChanges(setID)
	local ids     = C_EquipmentSet.GetItemIDs(setID) or {}
	local ignored = C_EquipmentSet.GetIgnoredSlots(setID) or {}
	local changes = {}
	for slot = FIRST_SLOT, LAST_SLOT do
		if not ignored[slot] then
			local want = ids[slot]
			if want and want <= 0 then want = nil end
			local have = GetInventoryItemID("player", slot)
			if want ~= have then changes[slot] = true end
		end
	end
	-- A two-hander (a fishing pole) also empties the off hand.
	if changes[16] then changes[17] = true end
	return changes
end

---------------------------------------------------------------------------
-- Restore macro (weapons only — they are the only slots that swap in combat)
---------------------------------------------------------------------------
function FG.BuildRestoreMacro(restore)
	local lines = {}
	for _, slot in ipairs(WEAPON_SLOTS) do
		local str = ItemString(restore[slot] or nil)
		if str then
			lines[#lines + 1] = "/equipslot " .. slot .. " " .. str
		end
	end
	return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- Going fishing
---------------------------------------------------------------------------
-- Main button PreClick. Runs before the secure click; out of combat it may set attributes.
function FG.OnMainPreClick()
	FG.pathMain = nil
	if FG.moveMode then return end

	if ns.Buttons.IsActiveAttr() then
		FG.pathMain = "restore"
		return
	end

	FG.pathMain = "equip"

	if InCombatLockdown() then
		FG.Print("Can't change into fishing gear in combat.")
		return -- the secure snippet blocks the swap in combat
	end

	local cancel = function() ns.Buttons.SetEquipSet(nil) end

	if FG.busy or FG.pending or FG.db.pendingAfterCombat then
		FG.Print("Still swapping gear, one moment.")
		cancel()
		return
	end

	local setID = FG.GetSetID()
	if not setID then
		if FG.db.setName == "" then
			FG.Print("No equipment set chosen. Right-click the button or type /fg to pick one.")
		else
			FG.Print("There's no equipment set called '%s'.", FG.db.setName)
		end
		cancel()
		return
	end

	local realName = (C_EquipmentSet.GetEquipmentSetInfo(setID)) or FG.db.setName
	local changes = PredictChanges(setID)
	FG.Debug("Click: going fishing with '%s' (set ID %s). Expecting slots: %s.", realName, tostring(setID), SlotList(changes))
	if not next(changes) then
		FG.Print("You're already wearing everything in '%s'.", FG.db.setName)
		cancel()
		return
	end

	local snapshot = {}
	for slot = FIRST_SLOT, LAST_SLOT do snapshot[slot] = EquippedLink(slot) end

	local predicted = {}
	for slot in pairs(changes) do predicted[slot] = snapshot[slot] end

	ns.Buttons.SetEquipSet(realName)
	ns.Buttons.SetRestoreMacro(FG.BuildRestoreMacro(predicted))
	FG.Debug("Running: /equipset %s", realName)
	FG.pending = { snapshot = snapshot, name = realName }
	FG.SetBusy(true)
end

function FG.OnMainPostClick()
	if FG.moveMode then FG.pathMain = nil return end
	local path = FG.pathMain
	FG.pathMain = nil

	if path == "equip" then
		if FG.pending and ns.Buttons.IsActiveAttr() then
			FG.Debug("Secure click went through; waiting for the gear to change.")
			FG.db.active = true
			FG.StartPoll()
		else
			if FG.pending then FG.Debug("Secure click was blocked; nothing sent.") end
			FG.pending = nil
			FG.SetBusy(false)
		end
	elseif path == "restore" then
		if not ns.Buttons.IsActiveAttr() then
			FG.Debug("Click: swapping back.")
			FG.OnRestoreClicked()
		end
	end
	ns.Buttons.UpdateIcons()
end

-- Checks every quarter second until the swapped slots settle (no items in
-- transit, same result twice running), giving up after 5 seconds.
local POLL_STEP, POLL_LIMIT = 0.25, 5

local function DiffSignature(snapshot)
	local changed = {}
	for slot = FIRST_SLOT, LAST_SLOT do
		if not SameItem(EquippedLink(slot), snapshot[slot]) then changed[#changed + 1] = slot end
	end
	return table.concat(changed, ","), #changed
end

local function AnySlotLocked()
	for slot = FIRST_SLOT, LAST_SLOT do
		if IsInventoryItemLocked(slot) then return true end
	end
	return false
end

function FG.StartPoll()
	local p = FG.pending
	if not p then return end
	p.started = GetTime()
	p.lastSig = nil
	local function Step()
		if FG.pending ~= p then return end
		local sig, count = DiffSignature(p.snapshot)
		local locked = AnySlotLocked()
		local elapsed = GetTime() - p.started
		FG.Debug("Check at %.2fs: %d slot%s changed%s.", elapsed, count, count == 1 and "" or "s",
			locked and ", items still moving" or "")
		if count > 0 and not locked and sig == p.lastSig then
			FG.FinalizeEquip()
		elseif count == 0 and p.result == false and elapsed >= 1 then
			FG.FinalizeEquip()
		elseif elapsed >= POLL_LIMIT then
			FG.FinalizeEquip()
		else
			p.lastSig = (not locked) and sig or nil
			C_Timer.After(POLL_STEP, Step)
		end
	end
	C_Timer.After(POLL_STEP, Step)
end

-- Works out exactly which slots the swap changed and remembers what was there.
function FG.FinalizeEquip()
	local p = FG.pending
	if not p then return end
	FG.pending = nil

	local restore, fish = {}, {}
	for slot = FIRST_SLOT, LAST_SLOT do
		local now = EquippedLink(slot)
		if not SameItem(now, p.snapshot[slot]) then
			restore[slot] = p.snapshot[slot]
			fish[slot]    = now
		end
	end

	FG.SetBusy(false)

	if not next(restore) then
		FG.db.active    = false
		FG.db.restore   = {}
		FG.db.fishLinks = {}
		FG.RunOOC("active", function() ns.Buttons.SetActiveAttr(false) end)
		FG.RunOOC("macro",  function() ns.Buttons.SetRestoreMacro("") end)
		if p.result == false then
			FG.Print("The game wouldn't put on '%s'.", p.name or FG.db.setName)
		else
			FG.Print("Asked for '%s' but nothing changed. Type /fg debug and click again to see each step.", p.name or FG.db.setName)
		end
	else
		FG.Debug("In fishing gear. Will swap back: %s.", SlotList(restore))
		FG.moveArmed = false -- move swap waits for the first cast
		FG.StopMoveWatch()
		FG.db.active    = true
		FG.db.restore   = restore
		FG.db.fishLinks = fish
		FG.RunOOC("macro", function()
			ns.Buttons.SetRestoreMacro(FG.BuildRestoreMacro(restore))
		end)
	end
	ns.Buttons.UpdateIcons()
end

---------------------------------------------------------------------------
-- Swap back when you move (armed by your first Fishing cast)
---------------------------------------------------------------------------
FG.moveArmed = false

-- Fishing has a spell ID per rank; match on the spell's name instead.
local FISHING_IDS = { 7620, 7731, 7732, 18248, 33095, 51294, 88868, 131474 }
local fishingName

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, n = pcall(C_Spell.GetSpellName, id)
		if ok and n then return n end
	end
	if GetSpellInfo then
		local ok, n = pcall(GetSpellInfo, id)
		if ok and n then return n end
	end
end

local function IsFishingSpell(spellID)
	if not spellID then return false end
	for _, id in ipairs(FISHING_IDS) do
		if id == spellID then return true end
	end
	if not fishingName then fishingName = SpellName(7620) end
	return fishingName ~= nil and SpellName(spellID) == fishingName
end

-- Where you stood when you cast. Moving more than MOVE_DIST yards from it
-- counts as walking away; turning on the spot doesn't change it.
local MOVE_DIST, WATCH_STEP = 0.5, 0.2
local anchor, watcher

local function PlayerPos()
	local y, x = UnitPosition("player")
	if type(x) == "number" and type(y) == "number" then return x, y end
end

local function StopWatch()
	if watcher then watcher:Cancel() watcher = nil end
	anchor = nil
end
FG.StopMoveWatch = StopWatch

local function StartWatch()
	StopWatch()
	local x, y = PlayerPos()
	if x then
		anchor = { x = x, y = y }
		FG.Debug("Position noted (%.1f, %.1f). Watching for you to walk away.", x, y)
	else
		FG.Debug("Position isn't available here; using the game's 'started moving' event instead.")
	end
	watcher = C_Timer.NewTicker(WATCH_STEP, function()
		if not anchor then return end
		local nx, ny = PlayerPos()
		if not nx then return end
		local dx, dy = nx - anchor.x, ny - anchor.y
		if dx * dx + dy * dy > MOVE_DIST * MOVE_DIST then
			FG.OnPlayerStartedMoving("position")
		end
	end)
end

local lastSeenCast
FG.IsFishingSpell = IsFishingSpell

function FG.FishingName()
	return SpellName(7620) or SpellName(131474) or "Fishing"
end

function FG.OnPlayerCast(event, spellID)
	if FG.db and FG.db.debug and spellID and spellID ~= lastSeenCast then
		lastSeenCast = spellID
		FG.Debug("Cast seen (%s): %s [%s].", event, tostring(SpellName(spellID)), tostring(spellID))
	end
	if not (FG.db and FG.db.active) or FG.moveArmed then return end
	if IsFishingSpell(spellID) then
		FG.moveArmed = true
		if FG.db.moveBack then
			FG.Print("Line cast: walking away will swap your gear back.")
			StartWatch()
		else
			FG.Debug("Fishing cast seen, but 'Swap back when I move' is off.")
		end
	end
end

function FG.OnPlayerStartedMoving(source)
	local db = FG.db
	if not (db and db.moveBack and db.active and FG.moveArmed) then return end
	if InCombatLockdown() or FG.busy or FG.pending or db.pendingAfterCombat then return end
	-- With a position to watch, ignore the event: the watcher decides.
	if source ~= "position" and anchor then return end
	FG.moveArmed = false
	StopWatch()
	FG.Print("You moved: swapping back to your normal gear.")
	ns.Buttons.SetActiveAttr(false)
	FG.OnRestoreClicked()
end

---------------------------------------------------------------------------
-- Swapping back
---------------------------------------------------------------------------
-- Called after a main-button restore click or a skull click.
-- The secure macro has already swapped the weapons.
function FG.OnRestoreClicked()
	if FG.pending then FG.FinalizeEquip() end
	FG.db.active = false
	FG.moveArmed = false
	FG.StopMoveWatch()

	if InCombatLockdown() then
		FG.db.pendingAfterCombat = true
		local armorLeft = false
		for slot in pairs(FG.db.restore) do
			if slot ~= 16 and slot ~= 17 and slot ~= 18 then armorLeft = true break end
		end
		if armorLeft then
			FG.Print("Weapons back on. The rest goes back on when combat ends.")
		end
	else
		FG.SetBusy(true)
		C_Timer.After(0.3, function() FG.RestorePass(1) end)
	end
	ns.Buttons.UpdateIcons()
end

local function FindBagItem(link, claimed)
	local wantStr, wantID = ItemString(link), ItemID(link)
	local byID
	for bag = 0, NUM_BAG_SLOTS do
		for i = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local key = bag * 1000 + i
			if not claimed[key] then
				local l = C_Container.GetContainerItemLink(bag, i)
				if l then
					local info = C_Container.GetContainerItemInfo(bag, i)
					if not (info and info.isLocked) then
						if ItemString(l) == wantStr then
							return bag, i, key
						elseif not byID and ItemID(l) == wantID then
							byID = { bag, i, key }
						end
					end
				end
			end
		end
	end
	if byID then return byID[1], byID[2], byID[3] end
end

local function FindEmptyBagSlot(claimed)
	for bag = 0, NUM_BAG_SLOTS do
		local free, family = C_Container.GetContainerNumFreeSlots(bag)
		if free and free > 0 and (family == 0 or family == nil) then
			for i = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				local key = bag * 1000 + i
				if not claimed[key] and not C_Container.GetContainerItemID(bag, i) then
					return bag, i, key
				end
			end
		end
	end
end

-- Puts an item from your bags into a slot. Uses EquipItemByName, the same
-- call the game's own /equipslot uses; the cursor method is only a fallback.
local EquipByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName

local function EquipFromBags(slot, link, claimed)
	local bag, i, key = FindBagItem(link, claimed)
	if not bag then
		FG.Debug("Slot %d: %s isn't in your bags.", slot, link)
		return false
	end
	claimed[key] = true
	if EquipByName then
		local ok, err = pcall(EquipByName, ItemString(link) or link, slot)
		FG.Debug("Slot %d: equip %s%s.", slot, link, ok and "" or (" failed: " .. tostring(err)))
		if ok then return true end
	end
	ClearCursor()
	C_Container.PickupContainerItem(bag, i)
	EquipCursorItem(slot)
	if CursorHasItem() then ClearCursor() end
	return true
end

local function UnequipToBags(slot, claimed)
	local bag, i, key = FindEmptyBagSlot(claimed)
	if not bag then return false end
	claimed[key] = true
	ClearCursor()
	PickupInventoryItem(slot)
	C_Container.PickupContainerItem(bag, i)
	if CursorHasItem() then ClearCursor() end
	return true
end

-- Puts back every remembered slot that doesn't match yet. Retries twice
-- (items in transit are locked), then reports anything it couldn't do.
function FG.RestorePass(attempt)
	if InCombatLockdown() then
		FG.db.pendingAfterCombat = true
		FG.SetBusy(false)
		ns.Buttons.UpdateIcons()
		return
	end

	local restore = FG.db.restore
	local claimed = {}
	local left = 0
	for slot = FIRST_SLOT, LAST_SLOT do
		local want = restore[slot]
		if want ~= nil then
			if not SameItem(EquippedLink(slot), want) then
				left = left + 1
				if not IsInventoryItemLocked(slot) then
					if want then
						EquipFromBags(slot, want, claimed)
					else
						UnequipToBags(slot, claimed)
					end
				end
			end
		end
	end

	FG.Debug("Swap-back pass %d: %d slot%s still to go.", attempt, left, left == 1 and "" or "s")
	if left == 0 then
		FG.FinishRestore(false)
	elseif attempt < 3 then
		C_Timer.After(1, function() FG.RestorePass(attempt + 1) end)
	else
		FG.FinishRestore(true)
	end
end

function FG.FinishRestore(report)
	local missing, noRoom = {}, {}
	if report then
		for slot = FIRST_SLOT, LAST_SLOT do
			local want = FG.db.restore[slot]
			if want ~= nil and not SameItem(EquippedLink(slot), want) then
				if want then
					missing[#missing + 1] = want
				else
					noRoom[#noRoom + 1] = GetInventoryItemLink("player", slot) or ("slot " .. slot)
				end
			end
		end
	end

	FG.db.active             = false
	FG.db.restore            = {}
	FG.db.fishLinks          = {}
	FG.db.pendingAfterCombat = false
	FG.SetBusy(false)
	FG.RunOOC("active", function() ns.Buttons.SetActiveAttr(false) end)
	FG.RunOOC("macro",  function() ns.Buttons.SetRestoreMacro("") end)

	if #missing > 0 then
		FG.Print("Couldn't put back: %s (not in your bags?)", table.concat(missing, ", "))
	end
	if #noRoom > 0 then
		FG.Print("No bag space to take off: %s", table.concat(noRoom, ", "))
	end
	ns.Buttons.UpdateIcons()
end

---------------------------------------------------------------------------
-- Manual gear changes while in fishing gear
---------------------------------------------------------------------------
local function OnEquipmentChanged(slot)
	local db = FG.db
	if not db or not db.active or FG.busy or FG.pending then return end
	if db.restore[slot] == nil then return end
	if SameItem(EquippedLink(slot), db.fishLinks[slot]) then return end

	-- You changed this slot yourself: stop managing it.
	db.restore[slot]   = nil
	db.fishLinks[slot] = nil

	if not next(db.restore) then
		db.active = false
		FG.RunOOC("active", function() ns.Buttons.SetActiveAttr(false) end)
		FG.RunOOC("macro",  function() ns.Buttons.SetRestoreMacro("") end)
	else
		FG.RunOOC("macro", function()
			ns.Buttons.SetRestoreMacro(FG.BuildRestoreMacro(db.restore))
		end)
	end
	ns.Buttons.UpdateIcons()
end

---------------------------------------------------------------------------
-- Icons
---------------------------------------------------------------------------
local function FileExists(path)
	local success, id = pcall(GetFileIDFromPath, path)
	return success and id and id ~= 0
end

local function ResolveIcons()
	-- Only trust the lookup if it can find a stock icon.
	local canCheck = GetFileIDFromPath and FileExists("Interface\\Icons\\INV_Misc_QuestionMark")
	local bad = {}
	for key, path in pairs(ICONS) do
		local ok = true
		if canCheck then ok = FileExists(path) end
		if ok then
			FG.icons[key] = path
		else
			FG.icons[key] = FALLBACK_ICONS[key]
			bad[#bad + 1] = path:match("([^\\]+)$")
		end
	end
	if #bad > 0 then
		FG.Print("Icon not found in this client, using a stand-in: %s", table.concat(bad, ", "))
	end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("EQUIPMENT_SWAP_FINISHED")
ev:RegisterEvent("EQUIPMENT_SETS_CHANGED")
ev:RegisterEvent("UPDATE_BINDINGS")
pcall(ev.RegisterEvent, ev, "EDIT_MODE_LAYOUTS_UPDATED")
pcall(ev.RegisterEvent, ev, "CVAR_UPDATE")
pcall(ev.RegisterEvent, ev, "PLAYER_STARTED_MOVING")
for _, e in ipairs({ "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }) do
	pcall(ev.RegisterUnitEvent, ev, e, "player")
end

ev:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		FishingGearCharDB = FishingGearCharDB or {}
		CopyDefaults(FishingGearCharDB, DEFAULTS)
		FG.db = FishingGearCharDB
		self:UnregisterEvent("ADDON_LOADED")

	elseif event == "PLAYER_LOGIN" then
		FG.Print("%s loaded.", FG.VersionText())
		local db = FG.db
		FG.inCombat = InCombatLockdown() and true or false
		ResolveIcons()

		-- Tidy up anything left over from a previous session.
		if db.active and not next(db.restore) then db.active = false end
		if not db.active and not db.pendingAfterCombat then
			db.restore, db.fishLinks = {}, {}
		end

		FG.RunOOC("setup", ns.Buttons.Setup)
		ns.Buttons.UpdateIcons()
		ns.Buttons.UpdateHotkeys()

		if db.pendingAfterCombat and not InCombatLockdown() then
			FG.SetBusy(true)
			C_Timer.After(1, function() FG.RestorePass(1) end)
		end

	elseif event == "PLAYER_ENTERING_WORLD" or event == "EDIT_MODE_LAYOUTS_UPDATED" then
		FG.RunOOC("layout", ns.Buttons.ApplyLayout)

	elseif event == "PLAYER_REGEN_DISABLED" then
		FG.inCombat = true
		if FG.db.active then FG.Debug("Combat started in fishing gear: skull ready.") end
		if FG.moveMode then ns.Buttons.SetMoveMode(false) end
		ns.Buttons.UpdateIcons()

	elseif event == "PLAYER_REGEN_ENABLED" then
		FG.inCombat = false
		RunOOCQueue()
		if FG.db.pendingAfterCombat then
			FG.SetBusy(true)
			C_Timer.After(0.3, function() FG.RestorePass(1) end)
		end
		ns.Buttons.UpdateIcons()

	elseif event == "PLAYER_EQUIPMENT_CHANGED" then
		OnEquipmentChanged(arg1)

	elseif event == "EQUIPMENT_SWAP_FINISHED" then
		FG.Debug("Game says swap finished: %s (set ID %s).", arg1 and "accepted" or "refused", tostring(arg2))
		if FG.pending then FG.pending.result = arg1 and true or false end

	elseif event == "EQUIPMENT_SETS_CHANGED" then
		if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end

	elseif event == "CVAR_UPDATE" then
		if type(arg1) == "string" and arg1:lower() == "actionbuttonusekeydown" and ns.Buttons.ready then
			ns.Buttons.UpdateClickEdge()
		end

	elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_START"
		or event == "UNIT_SPELLCAST_SUCCEEDED" then
		if arg1 == "player" then FG.OnPlayerCast(event, arg3) end

	elseif event == "PLAYER_STARTED_MOVING" then
		FG.OnPlayerStartedMoving("event")

	elseif event == "UPDATE_BINDINGS" then
		ns.Buttons.UpdateHotkeys()
	end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_FISHINGGEAR1 = "/fg"
SLASH_FISHINGGEAR2 = "/fishinggear"
SlashCmdList.FISHINGGEAR = function(msg)
	local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()

	if cmd == "" or cmd == "options" or cmd == "config" then
		ns.Options.Open()
	elseif cmd == "move" then
		ns.Buttons.SetMoveMode(not FG.moveMode)
	elseif cmd == "set" then
		if rest == "" then
			if FG.db.setName == "" then
				FG.Print("No equipment set chosen. Use /fg set <name>.")
			else
				FG.Print("Equipment set: '%s'%s", FG.db.setName,
					FG.GetSetID() and "" or " |cffff5555(no set with that name)|r")
			end
		else
			local name = FG.SetSetName(rest)
			if FG.GetSetID() then
				FG.Print("Equipment set: '%s'.", name)
			else
				FG.Print("Saved '%s', but there's no equipment set with that name yet.", name)
			end
		end
	elseif cmd == "split" then
		FG.SetSplit(not FG.db.split)
		FG.Print("Split skull %s.", FG.db.split and "on" or "off")
		if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
	elseif cmd == "reset" then
		ns.Buttons.ResetPositions()
	elseif cmd == "debug" then
		FG.db.debug = not FG.db.debug
		FG.Print("Debug %s.", FG.db.debug and "on: each click is traced in chat" or "off")
	else
		FG.Print("%s", FG.VersionText())
		FG.Print("/fg — options")
		FG.Print("/fg set <name> — equipment set to swap to")
		FG.Print("/fg move — move and resize the buttons")
		FG.Print("/fg split — toggle the split skull button")
		FG.Print("/fg reset — reset button positions")
		FG.Print("/fg debug — trace each click in chat")
		FG.Print("Fishing key: set it in /fg options or Keybindings > AddOns > Fishing Gear")
	end
end
