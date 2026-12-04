-- Fishing Gear — Options panel
-- Esc > Options > AddOns > Fishing Gear (or /fg, or right-click the button).
-- Sections: Gear, Fishing, Sound, Extras. The page scrolls.

local ADDON, ns = ...
local FG = ns.FG

local O = {}
ns.Options = O

local WIDTH = 600

local panel = CreateFrame("Frame")
panel:Hide()

local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 4, -4)
scroll:SetPoint("BOTTOMRIGHT", -28, 4)

local content = CreateFrame("Frame", nil, scroll)
content:SetSize(WIDTH, 1000)
scroll:SetScrollChild(content)

local refreshers = {} -- functions run by O.Refresh

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------
local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 12, -12)

local sub = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetWidth(WIDTH - 24)
sub:SetJustifyH("LEFT")
sub:SetText("Swaps you into your fishing gear and back, with one key to put it on, cast and hook.")
sub.indent = 0

-- Every element remembers how far it sits in from the left margin (indent),
-- so the next one can line up with the margin again.
local function Header(anchor, text)
	local h = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -(anchor.indent or 0), -26)
	h:SetText(text)
	local line = content:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 0.82, 0, 0.35)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -4)
	line:SetWidth(WIDTH - 30)
	line.indent = 0
	return line
end

local function Note(anchor, text, x, y)
	local d = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	d:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -6)
	d.indent = (anchor.indent or 0) + (x or 0)
	d:SetWidth(WIDTH - 60)
	d:SetJustifyH("LEFT")
	d:SetTextColor(0.75, 0.75, 0.75)
	d:SetText(text)
	return d
end

local function Check(anchor, yOff, label, desc, key, onChange)
	local c = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
	c:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -(anchor.indent or 0), yOff)
	c.indent = 0
	c.Text:SetFontObject("GameFontHighlight")
	c.Text:SetText(label)
	c:SetScript("OnClick", function(self)
		local on = self:GetChecked() and true or false
		FG.db[key] = on
		if onChange then onChange(on) end
	end)
	c.desc = Note(c, desc, 28, 2)
	refreshers[#refreshers + 1] = function() c:SetChecked(FG.db[key]) end
	return c
end

-- A slider beside a checkbox's label (Blizzard's own settings slider).
local function Slider(check, minV, maxV, steps, key, fmt)
	local ok, s = pcall(CreateFrame, "Frame", nil, content, "MinimalSliderWithSteppersTemplate")
	if not ok or not s then return end
	s:SetWidth(200)
	s:SetHeight(26)
	s:SetPoint("LEFT", check.Text, "RIGHT", 16, 0)
	local formatters = {}
	if MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label and CreateMinimalSliderFormatter then
		local right = MinimalSliderWithSteppersMixin.Label.Right
		formatters[right] = CreateMinimalSliderFormatter(right, fmt)
	end
	s:Init(FG.db and FG.db[key] or minV, minV, maxV, steps, formatters)
	s:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		FG.db[key] = value
	end, s)
	refreshers[#refreshers + 1] = function()
		if s.SetValue then s:SetValue(FG.db[key]) end
	end
	return s
end

local function PanelButton(text, w)
	local b = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	b:SetSize(w or 150, 24)
	b:SetText(text)
	return b
end

---------------------------------------------------------------------------
-- Gear
---------------------------------------------------------------------------
local gearLine = Header(sub, "Gear")

local setLabel = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
setLabel:SetPoint("TOPLEFT", gearLine, "BOTTOMLEFT", 0, -12)
setLabel:SetText("Equipment set name")

local edit = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
edit:SetSize(200, 22)
edit:SetPoint("TOPLEFT", setLabel, "BOTTOMLEFT", 6, -6)
edit:SetAutoFocus(false)
edit:SetMaxLetters(16)

local status = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
status:SetPoint("LEFT", edit, "RIGHT", 12, 0)

local setsText = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
setsText:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -6, -8)
setsText:SetWidth(WIDTH - 30)
setsText:SetJustifyH("LEFT")
setsText.indent = 0

local function UpdateStatus(text)
	local name = (text or ""):match("^%s*(.-)%s*$")
	if name == "" then
		status:SetText("|cff999999Type the name of an Equipment Manager set.|r")
	elseif FG.ResolveSetName(name) then
		status:SetText("|cff55ff55Found.|r")
	else
		status:SetText("|cffff5555No set with that name.|r")
	end
end

local function Commit()
	if not FG.db then return end
	local name = FG.SetSetName(edit:GetText())
	edit:SetText(name)
	UpdateStatus(name)
end

edit:SetScript("OnEnterPressed", function(self) Commit() self:ClearFocus() end)
edit:SetScript("OnEditFocusLost", Commit)
edit:SetScript("OnEscapePressed", function(self)
	self:SetText(FG.db and FG.db.setName or "")
	self:ClearFocus()
end)
edit:SetScript("OnTextChanged", function(self, userInput)
	if userInput then UpdateStatus(self:GetText()) end
end)

local iconCheck = Check(setsText, -14, "Clicking the icon casts",
	"In fishing gear, clicking the button casts your line and Shift+click puts your normal gear back. Untick to make a plain click swap back instead.",
	"iconCast", function(on) FG.RunOOC("iconcast", function() ns.Buttons.SetIconCast(on) end) end)

local moveBackCheck = Check(iconCheck.desc, -10, "Swap back when I move",
	"Once you've cast your line, walking away, jumping or being knocked about puts your normal gear back on. Turning on the spot doesn't count. Nothing happens before your first cast, or in combat.",
	"moveBack")

local splitCheck = Check(moveBackCheck.desc, -10, "Split skull",
	"Give the combat skull its own button you can place anywhere. It shows up only when combat starts while you're in fishing gear, and goes away once you click it.",
	"split", function(on) FG.SetSplit(on) end)

local snapCheck = Check(splitCheck.desc, -10, "Snap to action bar slots",
	"Drop the main button on an action bar slot and it takes that slot's place and size. Hold Shift while dropping to skip snapping.",
	"snap")

local moveBtn = PanelButton("Move buttons")
moveBtn:SetPoint("TOPLEFT", snapCheck.desc, "BOTTOMLEFT", -28, -14)
moveBtn.indent = 0
moveBtn:SetScript("OnClick", function()
	if FG.moveMode then
		ns.Buttons.SetMoveMode(false)
		return
	end
	if InCombatLockdown() then
		FG.Print("Can't move buttons in combat.")
		return
	end
	O.Close() -- get the options window out of the way while moving
	ns.Buttons.SetMoveMode(true)
end)

local resetBtn = PanelButton("Reset positions")
resetBtn:SetPoint("LEFT", moveBtn, "RIGHT", 10, 0)
resetBtn:SetScript("OnClick", function() ns.Buttons.ResetPositions() end)

local moveNote = Note(moveBtn, "Move buttons closes this window. Right-click either button when you're done to come back here.", 0, -8)

---------------------------------------------------------------------------
-- Fishing
---------------------------------------------------------------------------
local fishLine = Header(moveNote, "Fishing")

local keyLabel = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
keyLabel:SetPoint("TOPLEFT", fishLine, "BOTTOMLEFT", 0, -12)
keyLabel:SetText("Fishing key")
keyLabel.indent = 0

local keyBtn = PanelButton("", 200)
keyBtn:SetPoint("LEFT", keyLabel, "RIGHT", 12, 0)
keyBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

local keyNote = Note(keyLabel,
	"One key for everything: the first press puts your fishing gear on, the next casts, and while your line is out it hooks the fish, without aiming at the bobber. " ..
	"In combat in fishing gear it acts as the skull. Click the box and press a key, mouse button (middle or side) or wheel; right-click it to clear.", 0, -10)

-- Key capture: a full-screen catcher that takes the next key, mouse button or wheel.
local capture = CreateFrame("Button", nil, UIParent)
capture:SetAllPoints(UIParent)
capture:SetFrameStrata("FULLSCREEN_DIALOG")
capture:EnableKeyboard(true)
capture:EnableMouseWheel(true)
capture:RegisterForClicks("AnyUp")
capture:Hide()
local captureText = capture:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
captureText:SetPoint("CENTER", 0, 120)
captureText:SetText("Press a key for fishing\n|cffbbbbbb(Esc or left-click to cancel)|r")
local captureBg = capture:CreateTexture(nil, "BACKGROUND")
captureBg:SetAllPoints()
captureBg:SetColorTexture(0, 0, 0, 0.4)

local IGNORE = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, UNKNOWN = 1, LMETA = 1, RMETA = 1 }
local MOUSE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function Mods(key)
	local m = ""
	if IsAltKeyDown() then m = m .. "ALT-" end
	if IsControlKeyDown() then m = m .. "CTRL-" end
	if IsShiftKeyDown() then m = m .. "SHIFT-" end
	return m .. key
end

local function FinishCapture(key)
	capture:Hide()
	if key then
		if ns.Fishing.SetKey(key) then
			FG.Print("Fishing key: %s.", GetBindingText(key))
		end
	end
	O.Refresh()
end

capture:SetScript("OnKeyDown", function(self, key)
	if key == "ESCAPE" then FinishCapture(nil) return end
	if IGNORE[key] then return end
	FinishCapture(Mods(key))
end)
capture:SetScript("OnMouseWheel", function(self, delta)
	FinishCapture(Mods(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
end)
capture:SetScript("OnMouseDown", function(self, button)
	if MOUSE[button] then FinishCapture(Mods(MOUSE[button])) end
end)
capture:SetScript("OnClick", function(self, button)
	if button == "LeftButton" or button == "RightButton" then FinishCapture(nil) end
end)

keyBtn:SetScript("OnClick", function(self, button)
	if InCombatLockdown() then
		FG.Print("Can't change key bindings in combat.")
		return
	end
	if button == "RightButton" then
		ns.Fishing.SetKey(nil)
		FG.Print("Fishing key cleared.")
		O.Refresh()
	else
		capture:Show()
	end
end)
refreshers[#refreshers + 1] = function()
	local t = ns.Fishing.GetKeyText()
	keyBtn:SetText(t or "|cff999999Not set — click to bind|r")
end

local dblCheck = Check(keyNote, -12, "Double right-click to cast",
	"In fishing gear, double right-click casts your line; double right-click while it's out hooks the fish.",
	"doubleClick")
Slider(dblCheck, 0.1, 0.8, 14, "doubleClickSpeed", function(v) return ("%.2fs"):format(v) end)

---------------------------------------------------------------------------
-- Sound
---------------------------------------------------------------------------
local soundLine = Header(dblCheck.desc, "Sound")

local soundCheck = Check(soundLine, -10, "Enhanced sounds",
	"While your line is out, music, ambience and pet sounds are muted and effects are turned up to the volume on the slider, so the splash stands out. Your settings come back when the line comes in.",
	"sounds")
Slider(soundCheck, 0, 1, 20, "soundScale", function(v) return ("%d%%"):format(v * 100 + 0.5) end)

---------------------------------------------------------------------------
-- Extras
---------------------------------------------------------------------------
local extraLine = Header(soundCheck.desc, "Extras")

local lootCheck = Check(extraLine, -10, "Auto-loot fishing catches",
	"Always loots fish straight to your bags, whatever your auto-loot setting is.",
	"autoLoot")

local namesCheck = Check(lootCheck.desc, -10, "Hide NPC names while fishing",
	"Hides NPC names and nameplates while your line is out (hostile NPCs stay visible).",
	"hideNames")

local iconHideCheck = Check(namesCheck.desc, -10, "Hide the icon above the bobber",
	"Turns off the interact icon the game shows over the bobber while your line is out.",
	"hideBobberIcon")

local help = Note(iconHideCheck.desc,
	"Slash commands: /fg (this page), /fg set <name>, /fg move, /fg split, /fg reset, /fg debug.\n\n" ..
	"In combat only weapons can be swapped, so the skull (or the fishing key) puts your weapons back right away " ..
	"and the rest of your gear goes back on by itself when combat ends.\n\n" ..
	"Fishing key and double-click are based on Better Fishing by Yuyuli. Turn Better Fishing off while using this.",
	-28, -24)

---------------------------------------------------------------------------
-- Refresh / open
---------------------------------------------------------------------------
function O.Refresh()
	local db = FG.db
	if not db then return end
	title:SetText(FG.VersionText())
	if not edit:HasFocus() then edit:SetText(db.setName or "") end
	UpdateStatus(edit:GetText())

	local names = FG.SetNames()
	if #names > 0 then
		setsText:SetText("Your sets: " .. table.concat(names, ", "))
	else
		setsText:SetText("You have no equipment sets yet. Make one in the Equipment Manager on the character panel.")
	end

	for _, fn in ipairs(refreshers) do fn() end
	moveBtn:SetText(FG.moveMode and "Done moving" or "Move buttons")

	-- Fit the scroll area to what's on the page.
	local top, bottom = content:GetTop(), help:GetBottom()
	if top and bottom then content:SetHeight(top - bottom + 24) end
end

panel:SetScript("OnShow", function()
	content:SetWidth(math.max(WIDTH, (scroll:GetWidth() or WIDTH)))
	O.Refresh()
end)

local category
if Settings and Settings.RegisterCanvasLayoutCategory then
	category = Settings.RegisterCanvasLayoutCategory(panel, "Fishing Gear")
	Settings.RegisterAddOnCategory(category)
elseif InterfaceOptions_AddCategory then
	panel.name = "Fishing Gear"
	InterfaceOptions_AddCategory(panel)
end

function O.Close()
	if edit:HasFocus() then edit:ClearFocus() end
	if SettingsPanel and SettingsPanel:IsShown() then
		if SettingsPanel.Close then
			SettingsPanel:Close(true)
		else
			HideUIPanel(SettingsPanel)
		end
	elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
		HideUIPanel(InterfaceOptionsFrame)
	end
end

function O.Open()
	if category and Settings and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	elseif InterfaceOptionsFrame_OpenToCategory then
		InterfaceOptionsFrame_OpenToCategory(panel)
	end
end
