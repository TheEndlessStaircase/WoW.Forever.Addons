-- Fishing Gear — Fishing
-- The fishing key's hook step, double right-click to cast / hook, enhanced
-- sounds and the extras (auto-loot, hide NPC names, hide bobber icon).
--
-- The fishing-key and double-click approach comes from Better Fishing by
-- Yuyuli: while your line is out, the key is temporarily bound to the game's
-- own "Interact With Target" with a wide soft-target reach, so one press hooks
-- the bobber without aiming at it. Every action is still one press = one action.

local ADDON, ns = ...
local FG = ns.FG

local F = {}
ns.Fishing = F

local KEY_COMMAND = "CLICK FishingGearKeyButton:LeftButton"

-- Owners for temporary (override) bindings, so each can be cleared on its own.
local hookOwner = CreateFrame("Frame")
local dblOwner  = CreateFrame("Frame")

F.fishing = false -- a Fishing channel is running and we set things up for it

---------------------------------------------------------------------------
-- CVar save / restore
-- Every CVar we change is saved first (in the character's saved data, so a
-- crash or /reload mid-cast still puts it back at the next login).
---------------------------------------------------------------------------
local function GetC(name)
	local ok, v = pcall(GetCVar, name)
	if ok then return v end
end

local function SetC(name, value)
	pcall(SetCVar, name, value)
end

local function Change(name, value)
	local db = FG.db
	local cur = GetC(name)
	if cur == nil then return end -- this client doesn't have it
	if db.cvarBackup[name] == nil then db.cvarBackup[name] = cur end
	SetC(name, value)
end

function F.RestoreCVars()
	local db = FG.db
	if not db or not db.cvarBackup then return end
	for name, value in pairs(db.cvarBackup) do
		SetC(name, value)
	end
	db.cvarBackup = {}
end

local INTERACT = {
	SoftTargetInteract      = 3,  -- any
	SoftTargetInteractArc   = 2,  -- wide
	SoftTargetInteractRange = 60, -- yards
}

local SOUNDS_OFF = { "Sound_EnableAmbience", "Sound_EnablePetSounds" }
local NAMES = {
	nameplateShowEnemies = 0, nameplateShowFriendlyPlayers = 0,
	UnitNameNPC = 0, UnitNameNonCombatCreatureName = 0,
	UnitNameHostleNPC = 1, -- (the game's own spelling) hostile NPC names stay on
	UnitNameInteractiveNPC = 0, UnitNameFriendlySpecialNPCName = 0,
}

local function ApplyFishingCVars()
	local db = FG.db
	for name, value in pairs(INTERACT) do Change(name, value) end
	Change("SoftTargetIconGameObject", db.hideBobberIcon and 0 or 1)
	Change("SoftTargetIconInteract",   db.hideBobberIcon and 0 or 1)

	if db.sounds then
		local vol = tostring(db.soundScale or 1)
		for _, name in ipairs(SOUNDS_OFF) do Change(name, 0) end
		Change("Sound_MusicVolume", 0)
		Change("Sound_EnableAllSound", 1)
		Change("Sound_EnableSFX", 1)
		Change("Sound_EnableSoundWhenGameIsInBG", 1)
		Change("Sound_SFXVolume", vol)
		Change("Sound_MasterVolume", vol)
	end

	if db.hideNames then
		for name, value in pairs(NAMES) do Change(name, value) end
	end
end

---------------------------------------------------------------------------
-- Line out / line in
---------------------------------------------------------------------------
local function FishingKeys()
	return GetBindingKey(KEY_COMMAND)
end

local function StartSession()
	if F.fishing or InCombatLockdown() then return end
	F.fishing = true
	ApplyFishingCVars()
	-- The fishing key becomes "Interact With Target" until the line comes in.
	local keys = { FishingKeys() }
	for _, key in ipairs(keys) do
		SetOverrideBinding(hookOwner, true, key, "INTERACTTARGET")
	end
	FG.Debug("Line out: fishing key now hooks (%s).", #keys > 0 and table.concat(keys, ", ") or "no key bound")
end

local function EndSession()
	if not F.fishing then return end
	F.fishing = false
	F.RestoreCVars()
	FG.RunOOC("hookclear", function() ClearOverrideBindings(hookOwner) end)
	FG.Debug("Line in: fishing key back to cast.")
end

local function IsChanneling()
	local spellID = select(8, UnitChannelInfo("player"))
	return spellID and FG.IsFishingSpell(spellID) or false
end

---------------------------------------------------------------------------
-- Double right-click
---------------------------------------------------------------------------
local lastRight, lastCast = 0, 0
local dblInteract = false

local function CanCast()
	if not FG.db.active then return false end
	if IsPlayerMoving() or IsMounted() or IsFalling() or IsSwimming() or IsSubmerged() then return false end
	if IsFlying and IsFlying() then return false end
	if UnitHasVehicleUI and UnitHasVehicleUI("player") then return false end
	if HasFullControl and not HasFullControl() then return false end
	return true
end

local function OnRightDown()
	local db = FG.db
	if not (db and db.doubleClick) or InCombatLockdown() then return end
	if IsMouseButtonDown("LeftButton") or GetNumLootItems() ~= 0 then return end

	local now = GetTime()
	local gap = now - lastRight
	lastRight = now
	if now - lastCast < 0.5 then return end -- debounce
	if gap < 0.04 or gap > (db.doubleClickSpeed or 0.2) then return end
	lastRight = 0

	if IsChanneling() then
		-- Line out: this second click hooks.
		dblInteract = true
		SetOverrideBinding(dblOwner, true, "BUTTON2", "INTERACTTARGET")
	elseif CanCast() then
		-- In fishing gear: this second click casts (through the fishing key button).
		-- The binding is cleared once the button has been clicked.
		lastCast = now
		SetOverrideBindingClick(dblOwner, true, "BUTTON2", "FishingGearKeyButton", "LeftButton")
		C_Timer.After(1, F.ClearDouble) -- safety net
	end
end

function F.ClearDouble()
	if InCombatLockdown() then
		FG.RunOOC("dblclear", F.ClearDouble)
		return
	end
	dblInteract = false
	ClearOverrideBindings(dblOwner)
end

local function OnRightUp()
	if not dblInteract or InCombatLockdown() then return end
	dblInteract = false
	ClearOverrideBindings(dblOwner)
end

---------------------------------------------------------------------------
-- Auto-loot fishing catches
---------------------------------------------------------------------------
local function OnLootReady()
	if not FG.db.autoLoot or not IsFishingLoot() then return end
	for slot = GetNumLootItems(), 1, -1 do
		LootSlot(slot)
	end
end

---------------------------------------------------------------------------
-- Fishing key binding (set from the options page)
---------------------------------------------------------------------------
function F.GetKeyText()
	local k1, k2 = FishingKeys()
	if not k1 then return nil end
	local t = GetBindingText(k1)
	if k2 then t = t .. ", " .. GetBindingText(k2) end
	return t
end

function F.SetKey(key)
	if InCombatLockdown() then
		FG.Print("Can't change key bindings in combat.")
		return false
	end
	for _, old in ipairs({ FishingKeys() }) do SetBinding(old, nil) end
	if key then
		local prev = GetBindingAction(key)
		SetBinding(key, KEY_COMMAND)
		if prev and prev ~= "" and prev ~= KEY_COMMAND then
			FG.Print("%s was bound to %s; it's now your fishing key.", GetBindingText(key), GetBindingName and GetBindingName(prev) or prev)
		end
	end
	SaveBindings(GetCurrentBindingSet())
	return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(ev.RegisterEvent, ev, "LOOT_READY")
pcall(ev.RegisterEvent, ev, "GLOBAL_MOUSE_DOWN")
pcall(ev.RegisterEvent, ev, "GLOBAL_MOUSE_UP")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_CHANNEL_START", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_CHANNEL_STOP", "player")

ev:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
	if not FG.db then return end
	if event == "PLAYER_LOGIN" then
		-- Left over from a crash or reload mid-cast: put the settings back.
		if next(FG.db.cvarBackup) then F.RestoreCVars() end

	elseif event == "PLAYER_LOGOUT" then
		F.RestoreCVars()

	elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
		if arg1 == "player" and FG.IsFishingSpell(arg3) then StartSession() end

	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		if arg1 == "player" and F.fishing then EndSession() end

	elseif event == "PLAYER_REGEN_ENABLED" then
		-- A line that ended mid-combat may have left the key on "interact".
		if F.fishing and not IsChanneling() then EndSession() end

	elseif event == "LOOT_READY" then
		OnLootReady()

	elseif event == "GLOBAL_MOUSE_DOWN" then
		if arg1 == "RightButton" then OnRightDown() end

	elseif event == "GLOBAL_MOUSE_UP" then
		if arg1 == "RightButton" then OnRightUp() end
	end
end)
