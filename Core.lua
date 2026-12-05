-- AlphaUtils: Core.lua
-- Shared namespace, saved variables, module bootstrap and the combat-deferral helper.
--
-- Everything lives in the private addon namespace table `ns`. The only globals this
-- addon creates are:
--   * AlphaUtilsDB       - SavedVariablesPerCharacter (settings), declared in the TOC
--   * AlphaUtilsSharedDB - SavedVariables, account-wide (the custom sound list)
--   * SLASH_ALPHAUTILS1 / SlashCmdList.ALPHAUTILS - in Settings.lua; WoW requires
--     slash commands to be registered through these globals.
--
-- (Minimap.lua also defines the conventional GetMinimapShape() global, and only if
-- no other addon has defined it.)
--
-- Adding a feature later: create a new file, build a module table with optional
-- OnInitialize(db) / OnPostInitialize() / OnEnable() methods, call
-- ns:RegisterModule(module), and list the file in AlphaUtils.toc.
--   OnInitialize     - ADDON_LOADED, saved variables ready (create settings here)
--   OnPostInitialize - right after every module's OnInitialize
--   OnEnable         - PLAYER_LOGIN, the UI is fully loaded

local addonName, ns = ...

ns.defaults = {
	minimapExpansion = 50, -- percent, 0 to 100 in steps of 10
	squareMinimap = false,
	buffReminder = {
		enabled = true,
		tracked = {},          -- [buffKey] = true; nothing is tracked by default
		expiryWarning = 0,     -- seconds before expiry to warn (0 = off)
		hideInCombat = false,
		hideWhenResting = false,
		showIcons = true,
		scale = 100,           -- percent
		sound = "NONE",        -- SOUNDKIT key, or "NONE"
		volume = 80,           -- percent
		-- position = { x = n, y = n } is created when the reminder is moved
	},
	wideMapDetail = true,      -- draw the wide map from the game's minimap pictures
	wideMapZoomSteps = 0,      -- mouse-wheel steps from the minimap's own scale (0 = same scale)
}

-- Account-wide data, shared by all characters.
ns.sharedDefaults = {
	customSounds = {}, -- file names in Interface\AddOns\AlphaUtils\Sounds, in the order added
}

ns.modules = {}

-- True if `value` is one of the "secret" values the game hands addons while an addon
-- restriction is active (see BuffReminder.lua). Such values can't be compared.
function ns.IsSecret(value)
	if issecretvalue and issecretvalue(value) then
		return true
	end
	return issecrettable ~= nil and type(value) == "table" and issecrettable(value)
end

-- True if `unit` is you. In dungeons the game can hide the answer; that counts as no.
function ns.IsPlayerUnit(unit)
	local same = UnitIsUnit(unit, "player")
	if ns.IsSecret(same) then
		return false
	end
	return same and true or false
end

function ns:RegisterModule(module)
	self.modules[#self.modules + 1] = module
end

-- Clamp to 0..100 and snap to the nearest step of 10.
function ns.NormalizeExpansion(value)
	value = tonumber(value) or ns.defaults.minimapExpansion
	value = math.floor(value / 10 + 0.5) * 10
	return math.max(0, math.min(100, value))
end

local eventFrame = CreateFrame("Frame")

-- Combat deferral ------------------------------------------------------------
-- Changes that could be blocked by combat lockdown are queued here and run once
-- PLAYER_REGEN_ENABLED fires. The event is only registered while something is
-- queued. Queuing the same key again replaces the earlier entry.
local deferred = {}

function ns:RunAfterCombat(key, func)
	deferred[key] = func
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

local function FlushDeferred()
	eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
	local pending = deferred
	deferred = {}
	for _, func in pairs(pending) do
		func()
	end
end

-- Bootstrap ------------------------------------------------------------------
-- Fill in missing keys from the defaults. Nested tables are copied, never shared.
local function ApplyDefaults(target, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			ApplyDefaults(target[key], value)
		elseif target[key] == nil then
			target[key] = value
		end
	end
end

local function InitializeDB()
	if type(AlphaUtilsDB) ~= "table" then
		AlphaUtilsDB = {}
	end
	local db = AlphaUtilsDB
	ApplyDefaults(db, ns.defaults)
	db.minimapExpansion = ns.NormalizeExpansion(db.minimapExpansion)
	db.wideMapScale = nil -- version 1.3's zoom, chosen for the painted map; no longer used
	ns.db = db

	if type(AlphaUtilsSharedDB) ~= "table" then
		AlphaUtilsSharedDB = {}
	end
	ApplyDefaults(AlphaUtilsSharedDB, ns.sharedDefaults)
	ns.sharedDB = AlphaUtilsSharedDB
end

local function CallModules(method, ...)
	for _, module in ipairs(ns.modules) do
		if module[method] then
			module[method](module, ...)
		end
	end
end

eventFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == addonName then
			self:UnregisterEvent("ADDON_LOADED")
			InitializeDB()
			CallModules("OnInitialize", ns.db)
			CallModules("OnPostInitialize")
		end
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		CallModules("OnEnable")
	elseif event == "PLAYER_REGEN_ENABLED" then
		FlushDeferred()
	end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
