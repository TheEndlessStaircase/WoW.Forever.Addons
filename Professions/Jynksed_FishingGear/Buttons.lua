-- Fishing Gear — Buttons
-- The main button and the split skull button: secure click handling,
-- action-button look, move mode, snapping to action bar slots, tooltips.

local ADDON, ns = ...
local FG = ns.FG

local B = {}
ns.Buttons = B

local BASE = 45 -- same size as a standard action button
B.ready = false

---------------------------------------------------------------------------
-- Secure snippets (run inside your click / the combat state change)
---------------------------------------------------------------------------
local PRE_MAIN = [[
	if button ~= "LeftButton" or self:GetAttribute("fg-move") then return false end
	if self:GetAttribute("fg-active") then
		-- In fishing gear: a click casts (Shift+click swaps back), unless
		-- "Clicking the icon casts" is off. In combat it's always the skull.
		if not PlayerInCombat() and self:GetAttribute("fg-iconcast") and not IsShiftKeyDown() then
			local cast = self:GetAttribute("fg-castmacro")
			if cast and cast ~= "" then
				self:SetAttribute("type", "macro")
				self:SetAttribute("macrotext", cast)
				return nil, "cast"
			end
		end
		local text = self:GetAttribute("fg-restore")
		if text and text ~= "" then
			self:SetAttribute("type", "macro")
			self:SetAttribute("macrotext", text)
		else
			self:SetAttribute("type", nil)
		end
		return nil, "restore"
	end
	local equip = self:GetAttribute("fg-equipmacro")
	if PlayerInCombat() or not equip or equip == "" then return false end
	self:SetAttribute("type", "macro")
	self:SetAttribute("macrotext", equip)
	return nil, "equip"
]]

local POST_MAIN = [[
	if message == "restore" then
		self:SetAttribute("fg-active", nil)
		local skull = owner:GetFrameRef("skull")
		if skull then skull:Hide() end
	elseif message == "equip" then
		self:SetAttribute("fg-active", 1)
	end
]]

local PRE_SKULL = [[
	if button ~= "LeftButton" or self:GetAttribute("fg-move") then return false end
	local main = owner:GetFrameRef("main")
	local text = main and main:GetAttribute("fg-restore")
	if text and text ~= "" then
		self:SetAttribute("type", "macro")
		self:SetAttribute("macrotext", text)
	else
		self:SetAttribute("type", nil)
	end
	return nil, "restore"
]]

local POST_SKULL = [[
	self:Hide()
	local main = owner:GetFrameRef("main")
	if main then main:SetAttribute("fg-active", nil) end
]]

-- The fishing key (a hidden button you bind a key to): puts your fishing gear
-- on, then casts. While your line is out the key is re-bound to "Interact With
-- Target" (Fishing.lua), so the next press hooks. In combat in fishing gear it
-- does what the skull does.
local PRE_KEY = [[
	if button ~= "LeftButton" then return false end
	local main = owner:GetFrameRef("main")
	if main:GetAttribute("fg-move") then return false end
	if main:GetAttribute("fg-active") then
		if PlayerInCombat() then
			local text = main:GetAttribute("fg-restore")
			if text and text ~= "" then
				self:SetAttribute("type", "macro")
				self:SetAttribute("macrotext", text)
			else
				self:SetAttribute("type", nil)
			end
			return nil, "restore"
		end
		local cast = main:GetAttribute("fg-castmacro")
		if not cast or cast == "" then return false end
		self:SetAttribute("type", "macro")
		self:SetAttribute("macrotext", cast)
		return nil, "cast"
	end
	local equip = main:GetAttribute("fg-equipmacro")
	if PlayerInCombat() or not equip or equip == "" then return false end
	self:SetAttribute("type", "macro")
	self:SetAttribute("macrotext", equip)
	return nil, "equip"
]]

local POST_KEY = [[
	local main = owner:GetFrameRef("main")
	if message == "restore" then
		main:SetAttribute("fg-active", nil)
		local skull = owner:GetFrameRef("skull")
		if skull then skull:Hide() end
	elseif message == "equip" then
		main:SetAttribute("fg-active", 1)
	end
]]

local ON_COMBAT_STATE = [[
	local main  = self:GetFrameRef("main")
	local skull = self:GetFrameRef("skull")
	if newstate == "combat" then
		main:SetAttribute("fg-move", nil)
		skull:SetAttribute("fg-move", nil)
		if self:GetAttribute("fg-split") and main:GetAttribute("fg-active") then
			skull:Show()
		else
			skull:Hide()
		end
	else
		skull:Hide()
	end
]]

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
-- The buttons are built from the game's own action button template (the one
-- Forever's bars are built from), so they match the bars exactly: frame, square
-- icon crop and keybind text. The look comes FIRST and the secure template
-- LAST, the same order Blizzard's bar buttons use: when templates stack, the
-- later one's scripts win, and the secure template's OnClick is what performs
-- the action. If the template is missing, or the click action didn't survive,
-- a plain square secure button is used instead.
local function HasClickAction(b)
	return b and b.GetScript and b:GetScript("OnClick") ~= nil
end

local function CreateActionButton(name, label)
	local ok, b = pcall(CreateFrame, "CheckButton", name, UIParent,
		"ActionButtonTemplate, SecureActionButtonTemplate")
	if ok and b and b.icon and HasClickAction(b) then
		-- If stacking dropped the look template's OnLoad, run it once so the
		-- button gets Forever's bar art.
		if not b:GetScript("OnLoad") and b.BaseActionButtonMixin_OnLoad then
			pcall(b.BaseActionButtonMixin_OnLoad, b)
		end
		b:SetSize(BASE, BASE)
		b.hotkey = b.HotKey
		if b.Name then b.Name:SetText("") b.Name:Hide() end
		if b.Count then b.Count:SetText("") end
		if b.cooldown then b.cooldown:Hide() end
	else
		if ok and b then
			-- Built, but unusable: park it and make the plain version under the same name.
			b:Hide()
			b:SetParent(nil)
		end
		b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
		b.fgFallback = true
		b:SetSize(BASE, BASE)
		local icon = b:CreateTexture(nil, "BACKGROUND")
		icon:SetAllPoints()
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		b.icon = icon
		b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
		local hk = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
		hk:SetPoint("TOPRIGHT", -2, -3)
		hk:SetJustifyH("RIGHT")
		b.hotkey = hk
	end

	-- Move mode tint and label, drawn above the button art.
	local ov = CreateFrame("Frame", nil, b)
	ov:SetAllPoints()
	ov:SetFrameLevel(b:GetFrameLevel() + 5)
	ov:Hide()
	local tint = ov:CreateTexture(nil, "OVERLAY", nil, 7)
	tint:SetAllPoints()
	tint:SetColorTexture(0.1, 0.8, 0.25, 0.35)
	local text = ov:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
	text:SetPoint("BOTTOM", ov, "TOP", 0, 2)
	text:SetText(label)
	b.overlay = ov
	return b
end

local header = CreateFrame("Frame", "FishingGearHeader", UIParent, "SecureHandlerStateTemplate")
local main   = CreateActionButton("FishingGearButton", "Fishing Gear")
local skull  = CreateActionButton("FishingGearSkullButton", "Combat skull")
main.kind  = "main"
skull.kind = "skull"
B.main, B.skull, B.header = main, skull, header
skull:Hide()

-- The fishing key's button: never shown, only clicked through its key binding
-- (and by double right-click).
local keyb = CreateFrame("Button", "FishingGearKeyButton", nil, "SecureActionButtonTemplate")
keyb:SetSize(1, 1)
B.key = keyb

-- A check button lights up when clicked; these never stay "on".
local function Uncheck(b)
	if b.SetChecked then b:SetChecked(false) end
end

-- Short keybind text, the way action bar buttons (and Dominos) show it:
-- A/C/S for Alt/Ctrl/Shift, WD/WU for the wheel, B3-B5 for mouse buttons,
-- N for the number pad.
local SHORT_KEYS = {
	{ "ALT%-", "A" }, { "CTRL%-", "C" }, { "SHIFT%-", "S" }, { "META%-", "M" },
	{ "MOUSEWHEELDOWN", "WD" }, { "MOUSEWHEELUP", "WU" },
	{ "NUMPADPLUS", "N+" }, { "NUMPADMINUS", "N-" }, { "NUMPADMULTIPLY", "N*" }, { "NUMPADDIVIDE", "N/" },
	{ "NUMPADDECIMAL", "N." }, { "NUMPAD", "N" },
	{ "BUTTON(%d+)", "B%1" },
	{ "BACKSPACE", "BS" }, { "CAPSLOCK", "Cp" }, { "DELETE", "Del" }, { "INSERT", "Ins" },
	{ "HOME", "HM" }, { "END", "En" }, { "PAGEDOWN", "PD" }, { "PAGEUP", "PU" },
	{ "SPACEBAR", "Sp" }, { "SPACE", "Sp" }, { "TAB", "Tb" }, { "NUMLOCK", "NL" }, { "SCROLLLOCK", "SL" },
	{ "DOWN", "Dn" }, { "LEFT", "Lf" }, { "RIGHT", "Rt" }, { "UP", "Up" },
}

local function ShortKey(key)
	if type(key) ~= "string" or key == "" then return "" end
	key = key:upper()
	for _, pair in ipairs(SHORT_KEYS) do
		key = key:gsub(pair[1], pair[2])
	end
	return key
end

---------------------------------------------------------------------------
-- Attribute access (call out of combat only, except the Is* readers)
---------------------------------------------------------------------------
function B.IsActiveAttr()
	return main:GetAttribute("fg-active") and true or false
end

-- The swap runs the same /equipset command you'd type yourself.
function B.SetEquipSet(name)
	main:SetAttribute("fg-equipmacro", name and ("/equipset " .. name) or nil)
end

function B.SetActiveAttr(on)
	main:SetAttribute("fg-active", on and 1 or nil)
end

function B.SetRestoreMacro(text)
	main:SetAttribute("fg-restore", text or "")
end

function B.SetSplitAttr(on)
	header:SetAttribute("fg-split", on and 1 or nil)
	if FG.moveMode then
		if on then skull:Show() else skull:Hide() end
	end
end

function B.SetIconCast(on)
	main:SetAttribute("fg-iconcast", on and 1 or nil)
end

function B.ApplyAttributes()
	local db = FG.db
	main:SetAttribute("type", "macro")
	main:SetAttribute("fg-castmacro", "/cast " .. FG.FishingName())
	B.SetIconCast(db.iconCast)
	B.SetEquipSet(db.setName ~= "" and db.setName or nil)
	main:SetAttribute("fg-active", db.active and 1 or nil)
	main:SetAttribute("fg-restore", FG.BuildRestoreMacro(db.restore))
	header:SetAttribute("fg-split", db.split and 1 or nil)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
local function Saved(b)
	return b.kind == "main" and FG.db.main or FG.db.skull
end

local function PlaceFree(b)
	local s = Saved(b)
	b:ClearAllPoints()
	b:SetScale(s.scale or 1)
	b:SetFrameStrata("MEDIUM")
	if s.x and s.y then
		b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", s.x, s.y)
	elseif b.kind == "main" then
		b:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
	else
		b:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	end
end

local function SaveFree(b)
	local x, y = b:GetCenter()
	if not x then return end
	local s = Saved(b)
	b:ClearAllPoints()
	b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
	b:SetFrameStrata("MEDIUM")
	if b.SetUserPlaced then b:SetUserPlaced(false) end
	s.x, s.y, s.scale = x, y, b:GetScale()
	if b.kind == "main" then s.snapTo = nil end
end

function B.SnapTo(b, target)
	local w = target:GetWidth()
	if not w or w <= 0 then return false end
	local scale = (w * target:GetEffectiveScale()) / (BASE * UIParent:GetEffectiveScale())
	b:ClearAllPoints()
	b:SetScale(scale)
	b:SetPoint("CENTER", target, "CENTER", 0, 0)
	b:SetFrameStrata(target:GetFrameStrata())
	b:SetFrameLevel(math.min(target:GetFrameLevel() + 10, 9000))
	if b.SetUserPlaced then b:SetUserPlaced(false) end
	local s = FG.db.main
	s.snapTo, s.scale = target:GetName(), scale
	return true
end

function B.ApplyLayout()
	if not B.ready or InCombatLockdown() then return end
	local s = FG.db.main
	local target = s.snapTo and _G[s.snapTo]
	if not (target and B.SnapTo(main, target)) then
		s.snapTo = nil
		PlaceFree(main)
	end
	PlaceFree(skull)
end

function B.ResetPositions()
	if InCombatLockdown() then
		FG.Print("Can't move buttons in combat.")
		return
	end
	FG.db.main  = { scale = 1 }
	FG.db.skull = { scale = 1.5 }
	B.ApplyLayout()
	FG.Print("Button positions reset.")
end

-- Action bar buttons we can snap onto (Blizzard bars, plus common bar addons).
local BLIZZARD_BARS = {
	"ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
	"MultiBarLeftButton", "MultiBarRightButton",
	"MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
}

local function ForEachSlot(fn)
	local names = (ActionButtonUtil and ActionButtonUtil.ActionBarButtonNames) or BLIZZARD_BARS
	for _, n in ipairs(names) do
		for i = 1, 12 do
			local f = _G[n .. i]
			if f then fn(f) end
		end
	end
	for i = 1, 180 do
		local f = _G["BT4Button" .. i]
		if f then fn(f) end
		f = _G["DominosActionButton" .. i]
		if f then fn(f) end
	end
	for bar = 1, 15 do
		for i = 1, 12 do
			local f = _G["ElvUI_Bar" .. bar .. "Button" .. i]
			if f then fn(f) end
		end
	end
end

local function FindSnapTarget(b)
	local bx, by = b:GetCenter()
	if not bx then return nil end
	local bs = b:GetEffectiveScale()
	bx, by = bx * bs, by * bs

	local best, bestDist
	ForEachSlot(function(f)
		if f == b or not f.GetName or not f:GetName() then return end
		local parent = f:GetParent()
		if not (f:IsVisible() or (parent and parent:IsVisible())) then return end
		local fx, fy = f:GetCenter()
		if not fx then return end
		local fs = f:GetEffectiveScale()
		fx, fy = fx * fs, fy * fs
		local dx, dy = fx - bx, fy - by
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist <= f:GetWidth() * fs * 0.6 and (not bestDist or dist < bestDist) then
			best, bestDist = f, dist
		end
	end)
	return best
end

---------------------------------------------------------------------------
-- Move mode
---------------------------------------------------------------------------
local function FinishMoveOff()
	for _, b in ipairs({ main, skull }) do
		b:SetAttribute("fg-move", nil)
		b:RegisterForDrag()
		b:EnableMouseWheel(false)
		b.overlay:Hide()
	end
	skull:Hide()
end

function B.SetMoveMode(on)
	on = on and true or false
	if on and InCombatLockdown() then
		FG.Print("Can't move buttons in combat.")
		return
	end
	FG.moveMode = on
	GameTooltip:Hide()

	if InCombatLockdown() then
		-- Combat started while moving: the secure combat handler has already
		-- cleared the move flags; tidy the rest when combat ends.
		main.overlay:Hide()
		skull.overlay:Hide()
		FG.RunOOC("moveoff", FinishMoveOff)
	elseif on then
		for _, b in ipairs({ main, skull }) do
			b:SetAttribute("fg-move", 1)
			b:RegisterForDrag("LeftButton")
			b:EnableMouseWheel(true)
			b.overlay:SetFrameLevel(b:GetFrameLevel() + 5)
			b.overlay:Show()
		end
		if FG.db.split then skull:Show() end
		FG.Print("Move mode: drag to move, Ctrl+Mouse wheel to resize. Right-click a button when you're done.")
	else
		FinishMoveOff()
	end

	if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
end

local function OnDragStart(self)
	if not FG.moveMode or InCombatLockdown() then return end
	if self.kind == "main" and FG.db.main.snapTo then
		SaveFree(self) -- unsnap where it sits, then drag
	end
	self:StartMoving()
end

local function OnDragStop(self)
	self:StopMovingOrSizing()
	if InCombatLockdown() then return end
	if self.kind == "main" and FG.db.snap and not IsShiftKeyDown() then
		local target = FindSnapTarget(self)
		if target and B.SnapTo(self, target) then
			self.overlay:SetFrameLevel(self:GetFrameLevel() + 5)
			if GameTooltip:IsOwned(self) then B.ShowTooltip(self) end
			return
		end
	end
	SaveFree(self)
	if GameTooltip:IsOwned(self) then B.ShowTooltip(self) end
end

local function OnMouseWheel(self, delta)
	if not FG.moveMode or InCombatLockdown() or not IsControlKeyDown() then return end
	if self.kind == "main" and FG.db.main.snapTo then SaveFree(self) end
	local old = self:GetScale()
	local new = math.max(0.4, math.min(3, old + delta * 0.02))
	if new == old then return end
	local x, y = self:GetCenter()
	x, y = x * old / new, y * old / new
	self:SetScale(new)
	self:ClearAllPoints()
	self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
	local s = Saved(self)
	s.x, s.y, s.scale = x, y, new
	if GameTooltip:IsOwned(self) then B.ShowTooltip(self) end
end

---------------------------------------------------------------------------
-- Tooltip, icons, hotkeys
---------------------------------------------------------------------------
local GREY, WHITE = { 0.8, 0.8, 0.8 }, { 1, 1, 1 }

local function Line(text, c)
	c = c or GREY
	GameTooltip:AddLine(text, c[1], c[2], c[3], true)
end

function B.ShowTooltip(self)
	local db = FG.db
	if not db then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Fishing Gear")

	if FG.moveMode then
		Line(self.kind == "main" and "Main button" or "Combat skull", WHITE)
		Line("Drag to move.")
		Line(("Ctrl+Mouse wheel to resize (%d%%)."):format(self:GetScale() * 100 + 0.5))
		if self.kind == "main" then
			if db.main.snapTo then
				Line("Snapped to " .. db.main.snapTo .. ". Dragging or resizing unsnaps it.")
			elseif db.snap then
				Line("Drop it on an action bar slot to snap to it. Hold Shift while dropping to skip snapping.")
			end
		end
		Line("Right-click: done, back to options.")
	elseif self.kind == "skull" then
		Line("Click: weapons back on now, the rest when combat ends.", WHITE)
	else
		local set = db.setName ~= "" and db.setName or nil
		if db.pendingAfterCombat then
			Line("Putting the rest of your gear back when combat ends.", WHITE)
		elseif db.active and FG.inCombat then
			Line("In combat. Click: weapons back on now, the rest when combat ends.", WHITE)
		elseif db.active then
			local n = 0
			for _ in pairs(db.restore) do n = n + 1 end
			if db.iconCast then
				Line("Click: cast your line.", WHITE)
				Line("Shift+click: put your normal gear back.", WHITE)
			else
				Line("Click: put your normal gear back.", WHITE)
			end
			Line(("%d slot%s to swap back."):format(n, n == 1 and "" or "s"))
		elseif set then
			Line(("Click: put on '%s'."):format(set), WHITE)
			if not FG.GetSetID() then
				Line("There's no equipment set with that name.", { 1, 0.35, 0.35 })
			end
		else
			Line("No equipment set chosen.", { 1, 0.35, 0.35 })
		end
		Line("Right-click: options.")
	end
	GameTooltip:Show()
end

function B.UpdateIcons()
	local db = FG.db
	if not db then return end
	local state
	if db.active then
		state = FG.inCombat and "skull" or "pole"
	else
		state = "fish"
	end
	main.icon:SetTexture(FG.icons[state])
	main.icon:SetDesaturated((db.pendingAfterCombat or (state == "fish" and db.setName == "")) and true or false)
	skull.icon:SetTexture(FG.icons.skull)
	if GameTooltip:IsOwned(main) then B.ShowTooltip(main) end
end

function B.UpdateHotkeys()
	for _, b in ipairs({ main, skull }) do
		local key = GetBindingKey("CLICK " .. b:GetName() .. ":LeftButton")
		-- The main button shows the fishing key when it has no key of its own.
		if not key and b == main then key = GetBindingKey("CLICK FishingGearKeyButton:LeftButton") end
		b.hotkey:SetText(key and ShortKey(key) or "")
		b.hotkey:SetShown(key and true or false)
	end
end

-- Right-click: in move mode it finishes moving and goes back to the options;
-- otherwise (main button only) it just opens the options.
function B.RightClickOptions()
	if InCombatLockdown() then return end
	if FG.moveMode then B.SetMoveMode(false) end
	ns.Options.Open()
end

-- The secure button acts on key down or key up depending on the game's
-- "Cast on key down" setting (ActionButtonUseKeyDown). Listening on that same
-- edge only means every click lands where the action fires, exactly once.
function B.UpdateClickEdge()
	if InCombatLockdown() then
		FG.RunOOC("edge", B.UpdateClickEdge)
		return
	end
	local onDown = GetCVarBool("ActionButtonUseKeyDown") and true or false
	for _, b in ipairs({ main, skull, keyb }) do
		b:RegisterForClicks(onDown and "AnyDown" or "AnyUp")
	end
	B.clickEdge = onDown and "down" or "up"
	FG.Debug("Buttons listen on key %s.", B.clickEdge)
end

---------------------------------------------------------------------------
-- Setup (out of combat)
---------------------------------------------------------------------------
function B.Setup()
	if B.ready then return end

	for _, b in ipairs({ main, skull }) do
		b:SetAttribute("useOnKeyDown", nil) -- follow the game's "Cast on key down" setting
		b:SetMovable(true)
		b:SetClampedToScreen(true)
		b:SetScript("OnEnter", B.ShowTooltip)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:SetScript("OnDragStart", OnDragStart)
		b:SetScript("OnDragStop", OnDragStop)
		b:SetScript("OnMouseWheel", OnMouseWheel)
		b:EnableMouseWheel(false)
	end

	for _, b in ipairs({ main, skull }) do Uncheck(b) end

	main:SetScript("PreClick", function(self, button, down)
		if button == "LeftButton" then
			FG.Debug("Click fired on key %s.", down and "down" or "up")
			FG.OnMainPreClick()
		end
	end)
	main:SetScript("PostClick", function(self, button)
		Uncheck(self)
		if button == "LeftButton" then
			FG.OnMainPostClick()
		elseif button == "RightButton" then
			B.RightClickOptions()
		end
	end)
	skull:SetScript("PostClick", function(self, button)
		Uncheck(self)
		if button == "LeftButton" and not FG.moveMode then
			FG.OnRestoreClicked()
		elseif button == "RightButton" and FG.moveMode then
			B.RightClickOptions()
		end
	end)

	-- The fishing key uses the same bookkeeping as the main button's click.
	keyb:SetAttribute("useOnKeyDown", nil)
	keyb:SetScript("PreClick", function(self, button)
		if button == "LeftButton" then FG.OnMainPreClick() end
	end)
	keyb:SetScript("PostClick", function(self, button)
		if button == "LeftButton" then FG.OnMainPostClick() end
		ns.Fishing.ClearDouble()
	end)

	B.UpdateClickEdge()

	for _, b in ipairs({ main, skull }) do
		if b.fgFallback then
			FG.Print("%s is using the plain button look (the bar template wasn't usable here). Clicks work normally.",
				b.kind == "main" and "The button" or "The skull button")
		end
		FG.Debug("%s: click action %s.", b:GetName(), HasClickAction(b) and "in place" or "MISSING")
	end

	header:SetFrameRef("main", main)
	header:SetFrameRef("skull", skull)
	SecureHandlerWrapScript(main,  "OnClick", header, PRE_MAIN,  POST_MAIN)
	SecureHandlerWrapScript(skull, "OnClick", header, PRE_SKULL, POST_SKULL)
	SecureHandlerWrapScript(keyb,  "OnClick", header, PRE_KEY,   POST_KEY)
	header:SetAttribute("_onstate-fgcombat", ON_COMBAT_STATE)
	RegisterStateDriver(header, "fgcombat", "[combat] combat; nocombat")

	B.ApplyAttributes()
	B.ready = true
	B.ApplyLayout()
	main:Show()
	B.UpdateIcons()
	B.UpdateHotkeys()
end
