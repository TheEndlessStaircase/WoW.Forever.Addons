--[[
	DepositBox Remastered - Main.lua

	Startup and event wiring. Loads last.
]]

local addonName, ns = ...

local Compat = ns.Compat
local Data = ns.Data
local Gates = ns.Gates
local Tracker = ns.Tracker
local Display = ns.Display
local Broker = ns.Broker

local events = CreateFrame("Frame")

local function onAddonLoaded()
	Data.InitDB()
	Gates.InstallAll()
	Display.Install()
	Compat.Try("broker install", Broker.Install)
	Compat.Try("income install", ns.Income.Install)
	Compat.Try("mail loans install", ns.MailLoans.Install)
	Compat.Try("income chat install", ns.IncomeChat.Install)
end

local function onLogin()
	-- Options are built here, after every addon (incl. DepositBox Junk) has loaded.
	if not ns.Options.installed then
		ns.Options.installed = true
		Compat.Try("options install", ns.Options.Install)
	end
	local char, isNew, migrated = Data.InitCharacter()
	if not char then
		Compat.LogError("login", "could not read character name/realm")
		return
	end
	if migrated then
		Compat.Print("Updated your saved data to the new character format (" .. tostring(Data.charKey) .. "). Nothing was lost.")
	end
	Compat.Try("icon setup", Broker.SetupCharacter)
	if isNew then
		Compat.Print(string.format(
			"Ready. %s%% of your income now goes into your Deposit Box. Type /dbox to open it, /dbox help for commands.",
			tostring(Data.GetTaxPercent())))
	end
end

local handlers = {
	ADDON_LOADED = function(name)
		if name == addonName then
			events:UnregisterEvent("ADDON_LOADED")
			onAddonLoaded()
		end
	end,
	PLAYER_LOGIN = function()
		onLogin()
	end,
	PLAYER_ENTERING_WORLD = function(isInitialLogin, isReloadingUi)
		if isInitialLogin and Data.Ready() then Data.StartSession() end
		if not Tracker.baselined then
			-- Give the client a moment to settle its gold value before the
			-- baseline is taken. Any PLAYER_MONEY before then becomes the
			-- baseline instead (see Tracker.OnPlayerMoney).
			C_Timer.After(1, function()
				if not Tracker.baselined then Tracker.Baseline() end
			end)
		end
	end,
	PLAYER_MONEY = function()
		Tracker.OnPlayerMoney()
	end,
	MERCHANT_SHOW = function()
		Tracker.merchantOpen = true
	end,
	MERCHANT_CLOSED = function()
		Tracker.merchantOpen = false
	end,
}

-- Closing shop/service windows ends "pay from a box": UI/PayBar.lua (0.9.12).

for event in pairs(handlers) do
	-- pcall: an event this client doesn't have must not stop the rest.
	local ok = pcall(events.RegisterEvent, events, event)
	if not ok then Compat.LogError("register event", event) end
end

events:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then
		Compat.Try(event, fn, ...)
	end
end)
