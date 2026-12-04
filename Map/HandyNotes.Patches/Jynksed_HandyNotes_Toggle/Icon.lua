-- HandyNotes Toggle - isJynksed : minimap button
--   Left-click        plugin list (click a row = /hn <name>); closes once the mouse is away a moment
--   Right-click       all plugins off, remembering which were on; again: those back on
--   Shift+right-click lock / unlock the button's place on the minimap
--   Shift+left-click  button size (50-150%)
--   Alt+right-click   pick the direction the list opens (down, up, left, right)

local _, ns = ...

local NAME = "Jynksed_HandyNotes_Toggle"
local ICON = "Interface\\Icons\\INV_Misc_Map_01"
local CLOSE_DELAY = 0.6        -- seconds off the list and the button before it closes
local ROW_H, PAD, WIDTH = 20, 8, 210

local LDB = LibStub("LibDataBroker-1.1")
local LDBIcon = LibStub("LibDBIcon-1.0")

local db                       -- JynksedHNT_DB, set at login
local button                   -- LibDBIcon's button
local list, dirMenu, sizeMenu  -- the pop-out frames

---------------------------------------------------------------------------
-- Hide all / restore

local function AnyOff()
	for _, n in ipairs(ns.Plugins()) do if not ns.IsOn(n) then return true end end
	return false
end

local function HideAll()
	local saved, off = {}, {}
	for _, n in ipairs(ns.Plugins()) do
		saved[n] = ns.IsOn(n)
		off[n] = false
	end
	db.saved = saved
	ns.SetMany(off)
	ns.Print("all plugins |cffff4040off|r - right-click again to put them back.")
end

local function Restore()
	local saved = db.saved
	db.saved = nil
	ns.SetMany(saved)
	ns.Print("plugins put back as they were.")
end

---------------------------------------------------------------------------
-- The button's look: dimmed when anything is off, red slash while hidden-all

local slash
local function UpdateLook()
	if not button or not button.icon then return end
	if not ns.Ready() then return end
	button.icon:SetDesaturated(AnyOff())
	if not slash then
		slash = button:CreateTexture(nil, "OVERLAY")
		slash:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
		slash:SetPoint("TOPLEFT", button.icon, "TOPLEFT", 2, -2)
		slash:SetPoint("BOTTOMRIGHT", button.icon, "BOTTOMRIGHT", -2, 2)
	end
	slash:SetShown(db.saved ~= nil)
end

---------------------------------------------------------------------------
-- Pop-out frames: shared look, auto-close and placement

local function MakePopup(globalName)
	local f = CreateFrame("Frame", globalName, UIParent, "BackdropTemplate")
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	f:SetBackdropColor(0, 0, 0, 0.9)
	f:EnableMouse(true)
	f:Hide()
	f.away = 0
	f:SetScript("OnShow", function(self) self.away = 0 end)
	f:SetScript("OnUpdate", function(self, elapsed)
		if self:IsMouseOver() or (button and button:IsMouseOver()) then
			self.away = 0
		else
			self.away = self.away + elapsed
			if self.away >= CLOSE_DELAY then self:Hide() end
		end
	end)
	tinsert(UISpecialFrames, globalName)   -- Esc closes it
	return f
end

local OPPOSITE = { DOWN = "UP", UP = "DOWN", LEFT = "RIGHT", RIGHT = "LEFT" }

local function Anchor(f, dir)
	f:ClearAllPoints()
	if dir == "UP" then f:SetPoint("BOTTOM", button, "TOP", 0, 2)
	elseif dir == "LEFT" then f:SetPoint("RIGHT", button, "LEFT", -2, 0)
	elseif dir == "RIGHT" then f:SetPoint("LEFT", button, "RIGHT", 2, 0)
	else f:SetPoint("TOP", button, "BOTTOM", 0, -2) end
end

-- would it run off the screen that way?
local function OffScreen(f, dir)
	local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local w, h = f:GetWidth() * s, f:GetHeight() * s
	local bl, bb, br, bt = button:GetLeft(), button:GetBottom(), button:GetRight(), button:GetTop()
	if not bl then return false end
	local bs = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
	bl, bb, br, bt = bl * bs, bb * bs, br * bs, bt * bs
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	if dir == "DOWN" then return bb - h < 0
	elseif dir == "UP" then return bt + h > sh
	elseif dir == "LEFT" then return bl - w < 0
	else return br + w > sw end
end

local function Place(f)
	local dir = db.dir or "DOWN"
	if OffScreen(f, dir) and not OffScreen(f, OPPOSITE[dir]) then dir = OPPOSITE[dir] end
	Anchor(f, dir)
end

---------------------------------------------------------------------------
-- The plugin list

local rows = {}

local function Row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, list)
	r:SetHeight(ROW_H)
	r:SetPoint("TOPLEFT", list, "TOPLEFT", PAD, -PAD - (i - 1) * ROW_H)
	r:SetPoint("RIGHT", list, "RIGHT", -PAD, 0)
	r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	r.check = r:CreateTexture(nil, "ARTWORK")
	r.check:SetSize(16, 16)
	r.check:SetPoint("LEFT", 2, 0)
	r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	r.text:SetPoint("LEFT", r.check, "RIGHT", 6, 0)
	r.text:SetPoint("RIGHT", -2, 0)
	r.text:SetJustifyH("LEFT")
	r.line = r:CreateTexture(nil, "ARTWORK")
	r.line:SetColorTexture(1, 1, 1, 0.25)
	r.line:SetHeight(1)
	r.line:SetPoint("LEFT", 4, 0)
	r.line:SetPoint("RIGHT", -4, 0)
	r:RegisterForClicks("AnyUp")
	r:SetScript("OnClick", function(self)
		if not self.word then return end
		ns.Run(self.word, nil, true)
	end)
	rows[i] = r
	return r
end

-- checked: true, false, or "some" (a group partly on)
local function SetCheck(r, state)
	if state == "some" then
		r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
	elseif state then
		r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	else
		r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
	end
end

local function GroupState(names)
	local on, total = 0, 0
	for _, n in ipairs(names) do
		total = total + 1
		if ns.IsOn(n) then on = on + 1 end
	end
	if total == 0 then return nil end
	if on == total then return true elseif on == 0 then return false end
	return "some"
end

local function FillList()
	local i = 0
	local function Add(word, label, state)
		i = i + 1
		local r = Row(i)
		r.word = word
		r.line:Hide()
		r.check:Show()
		r.text:SetText(label)
		SetCheck(r, state)
		r:Show()
	end
	local function Divider()
		i = i + 1
		local r = Row(i)
		r.word = nil
		r.check:Hide()
		r.text:SetText("")
		r.line:Show()
		r:Show()
	end

	local names = ns.Plugins()
	for _, n in ipairs(names) do
		local s = ns.SHORT[n]
		Add(n:lower(), ns.Pretty(n) .. (s and (" |cff999999(" .. s .. ")|r") or ""), ns.IsOn(n))
	end
	Divider()
	local trainers = ns.Resolve("trainers")
	if #trainers > 0 then Add("trainers", "Trainers (both)", GroupState(trainers)) end
	Add("all", "All", GroupState(names))

	for j = i + 1, #rows do rows[j]:Hide() end
	list:SetSize(WIDTH, i * ROW_H + PAD * 2)
end

local function OpenList()
	if not ns.Ready() then ns.Print("HandyNotes isn't loaded.") return end
	if dirMenu then dirMenu:Hide() end
	if sizeMenu then sizeMenu:Hide() end
	if not list then list = MakePopup("JynksedHNT_List") end
	if list:IsShown() then list:Hide() return end
	FillList()
	Place(list)
	list:Show()
end

---------------------------------------------------------------------------
-- The direction menu (Alt+right-click)

local DIRS = { { "DOWN", "Down" }, { "UP", "Up" }, { "LEFT", "Left" }, { "RIGHT", "Right" } }

local function OpenDirMenu()
	if list then list:Hide() end
	if sizeMenu then sizeMenu:Hide() end
	if not dirMenu then
		dirMenu = MakePopup("JynksedHNT_Dir")
		local title = dirMenu:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		title:SetPoint("TOPLEFT", PAD, -PAD)
		title:SetText("List opens:")
		dirMenu.rows = {}
		for i, d in ipairs(DIRS) do
			local r = CreateFrame("Button", nil, dirMenu)
			r:SetHeight(ROW_H)
			r:SetPoint("TOPLEFT", dirMenu, "TOPLEFT", PAD, -PAD - i * ROW_H)
			r:SetPoint("RIGHT", dirMenu, "RIGHT", -PAD, 0)
			r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			r.check = r:CreateTexture(nil, "ARTWORK")
			r.check:SetSize(16, 16)
			r.check:SetPoint("LEFT", 2, 0)
			r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
			r.text:SetPoint("LEFT", r.check, "RIGHT", 6, 0)
			r.text:SetText(d[2])
			r.dir = d[1]
			r:SetScript("OnClick", function(self)
				db.dir = self.dir
				dirMenu:Hide()
				ns.Print("list opens " .. self.text:GetText():lower() .. ".")
			end)
			dirMenu.rows[i] = r
		end
		dirMenu:SetSize(120, (#DIRS + 1) * ROW_H + PAD * 2)
	end
	if dirMenu:IsShown() then dirMenu:Hide() return end
	for _, r in ipairs(dirMenu.rows) do
		SetCheck(r, r.dir == (db.dir or "DOWN"))
	end
	Place(dirMenu)
	dirMenu:Show()
end

---------------------------------------------------------------------------
-- Button size: resize the button and its art (not SetScale, which would also
-- scale its position offset and slide it off the minimap edge)

local function ApplySize()
	if not button then return end
	local k = db.size or 1
	if not button.jhntOrig then
		local o = { w = button:GetWidth(), h = button:GetHeight(), regions = {} }
		for _, r in ipairs({ button:GetRegions() }) do
			if r.GetSize and r.GetPoint and r:GetNumPoints() == 1 then
				local p, rel, rp, x, y = r:GetPoint(1)
				o.regions[#o.regions + 1] = { r = r, w = r:GetWidth(), h = r:GetHeight(), p = p, rel = rel, rp = rp, x = x or 0, y = y or 0 }
			end
		end
		button.jhntOrig = o
	end
	local o = button.jhntOrig
	button:SetSize(o.w * k, o.h * k)
	for _, e in ipairs(o.regions) do
		e.r:SetSize(e.w * k, e.h * k)
		e.r:ClearAllPoints()
		e.r:SetPoint(e.p, e.rel, e.rp, e.x * k, e.y * k)
	end
end

local function SizeLabel(v) return ("Minimap icon size: %d%%"):format(v * 100 + 0.5) end

local function OpenSizeMenu()
	if list then list:Hide() end
	if dirMenu then dirMenu:Hide() end
	if not sizeMenu then
		sizeMenu = MakePopup("JynksedHNT_Size")
		local s = CreateFrame("Slider", nil, sizeMenu, "UISliderTemplateWithLabels")
		s:SetPoint("TOPLEFT", 16, -28)
		s:SetWidth(180)
		s:SetHeight(16)
		s:SetMinMaxValues(0.5, 1.5)
		s:SetValueStep(0.05)
		s:SetObeyStepOnDrag(true)
		s.Low:SetText("50%")
		s.High:SetText("150%")
		s:SetScript("OnValueChanged", function(self, v)
			v = math.floor(v / 0.05 + 0.5) * 0.05
			self.Text:SetText(SizeLabel(v))
			if self.updating then return end
			db.size = v
			ApplySize()
		end)
		sizeMenu.slider = s
		local reset = CreateFrame("Button", nil, sizeMenu, "UIPanelButtonTemplate")
		reset:SetSize(80, 22)
		reset:SetPoint("BOTTOM", 0, 10)
		reset:SetText("Reset")
		reset:SetScript("OnClick", function() s:SetValue(1) end)
		sizeMenu:SetSize(212, 100)
	end
	if sizeMenu:IsShown() then sizeMenu:Hide() return end
	local s = sizeMenu.slider
	s.updating = true
	s:SetValue(db.size or 1)
	s.Text:SetText(SizeLabel(db.size or 1))
	s.updating = false
	Place(sizeMenu)
	sizeMenu:Show()
end

---------------------------------------------------------------------------
-- Lock

local function ToggleLock()
	if db.minimap.lock then
		LDBIcon:Unlock(NAME)
		ns.Print("minimap button unlocked - drag to move.")
	else
		LDBIcon:Lock(NAME)
		ns.Print("minimap button locked.")
	end
end

---------------------------------------------------------------------------
-- Data object

local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local dataObject = LDB:NewDataObject(NAME, {
	type = "launcher",
	text = "HandyNotes Toggle",
	icon = ICON,
	OnClick = function(_, mouse)
		if mouse == "RightButton" then
			if IsAltKeyDown() then OpenDirMenu()
			elseif IsShiftKeyDown() then ToggleLock()
			elseif not ns.Ready() then ns.Print("HandyNotes isn't loaded.")
			elseif db.saved then Restore()
			else HideAll() end
		elseif IsShiftKeyDown() then
			OpenSizeMenu()
		else
			OpenList()
		end
	end,
	OnTooltipShow = function(tt)
		tt:AddLine("HandyNotes Toggle")
		if ns.Ready() then
			for _, n in ipairs(ns.Plugins()) do
				tt:AddDoubleLine(ns.Pretty(n), OnOff(ns.IsOn(n)))
			end
		end
		tt:AddLine(" ")
		if db and db.saved then tt:AddLine("|cffff4040All hidden|r - right-click to put them back") end
		if db and db.minimap.lock then tt:AddLine("|cffffd100Position locked|r") end
		tt:AddLine("|cff999999Left-click:|r plugin list", 1, 1, 1)
		tt:AddLine("|cff999999Shift+left-click:|r button size", 1, 1, 1)
		tt:AddLine("|cff999999Right-click:|r " .. ((db and db.saved) and "put plugins back" or "hide all"), 1, 1, 1)
		tt:AddLine("|cff999999Shift+right-click:|r " .. ((db and db.minimap.lock) and "unlock" or "lock") .. " position", 1, 1, 1)
		tt:AddLine("|cff999999Alt+right-click:|r list direction", 1, 1, 1)
	end,
})

-- Toggle.lua calls this after any change (slash command, binding, list click)
function ns.OnChanged()
	UpdateLook()
	if list and list:IsShown() then FillList() end
end

function ns.ToggleIcon()
	db.minimap.hide = not db.minimap.hide
	if db.minimap.hide then
		LDBIcon:Hide(NAME)
		ns.Print("minimap button hidden. /hn icon shows it again.")
	else
		LDBIcon:Show(NAME)
		ns.Print("minimap button shown.")
	end
end

---------------------------------------------------------------------------
-- Login

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	JynksedHNT_DB = JynksedHNT_DB or {}
	db = JynksedHNT_DB
	db.minimap = db.minimap or {}
	db.dir = db.dir or "DOWN"
	db.size = db.size or 1
	LDBIcon:Register(NAME, dataObject, db.minimap)
	button = LDBIcon:GetMinimapButton(NAME)
	ApplySize()
	UpdateLook()
end)
