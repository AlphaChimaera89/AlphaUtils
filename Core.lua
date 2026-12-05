-- AlphaUtils V2: Core.lua
-- Shared namespace, saved settings, module start-up and the "wait for combat to end" helper.
--
-- Everything lives in the private addon table `ns`. The only globals this addon creates:
--   * AlphaUtilsV2DB       - settings per character (declared in the TOC)
--   * AlphaUtilsV2SharedDB - settings for the whole account (the custom sound list)
--   * SLASH_ALPHAUTILSV21, SLASH_ALPHAUTILSV22, SlashCmdList.ALPHAUTILSV2 - the chat
--     command, in Settings.lua. WoW requires chat commands to be made this way.
--   * GetMinimapShape - a function other addons look for, in Minimap.lua. Only made if no
--     other addon has made it already.
--
-- If the first AlphaUtils is turned on, this version stays off, because both would try to
-- change the same minimap.
--
-- Adding a feature later: make a new file, build a module table with any of
-- OnInitialize(db), OnPostInitialize() and OnEnable(), call ns:RegisterModule(module), and
-- list the file in AlphaUtilsV2.toc.
--   OnInitialize     - saved settings are ready (make settings pages here)
--   OnPostInitialize - right after every module's OnInitialize
--   OnEnable         - the player is logging in and the whole UI is loaded

local addonName, ns = ...

ns.defaults = {

	mapDetail = true,      -- draw the map from the game's minimap pictures
	mapZoomSteps = 0,      -- mouse-wheel steps from the minimap's own scale (0 = same scale)
	mapLocked = false,     -- true = the window can't be moved or resized
	mapFollow = true,      -- false = the map window stays where you leave it instead of on you
	mapFade = {
		moving = false,      -- fade the window while you move
		combat = false,      -- and while you fight
		strength = 50,       -- percent still visible when faded
	},
	-- mapPosition = { x = left, y = top } is made when the window is moved or resized
	-- mapSize = { width = n, height = n } is made when the window is resized
	squareMinimap = false,
	poi = {
		useQuestie = true,   -- show places from Questie when it is installed
		quests = true,       -- and quest icons
		-- One entry per kind of place. Used only where the game's own minimap tracking
		-- doesn't have a switch for it (see PointsOfInterest.lua).
		kinds = { vendor = false, spiritHealer = false },
	},
	arrow = {
		enabled = true,
		scale = 100,         -- percent
		-- position = { x = n, y = n } is made when the arrow is moved
	},
	gathering = {
		scale = 100,               -- radar size in percent (100 to 200)
		terrainTransparency = 50,  -- percent: 0 = solid ground, 100 = no ground
		-- restoreRotate = "0" or "1" is kept only while the radar has switched "Rotate Minimap"
		-- on, so it can be put back at the next login if the game closed meanwhile.
		-- restoreMarkers = { filters = { [filter number] = true }, questPOI = "1" } likewise
		-- while it has switched quest and town markers off (GatheringMarkers.lua).
	},
	minimapButton = {
		angle = 225,         -- degrees around the minimap (0 = right, 90 = top)
	},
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
		partySync = true,      -- share buffs with group members who also use this addon (BuffParty.lua)
		-- position = { x = n, y = n } is created when the reminder is moved
	},
}

-- Account-wide data, shared by all characters.
ns.sharedDefaults = {
	customSounds = {}, -- file names in Interface\AddOns\AlphaUtilsV2\Sounds, in the order added
}

ns.modules = {}

-- True if `value` is one of the "secret" values the game gives addons while a restriction
-- is active (see BuffReminder.lua). Such values can't be compared or used in sums.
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


local eventFrame = CreateFrame("Frame")

-- Waiting for combat to end -----------------------------------------------------------
-- Changes the game could block during combat are stored here and run when combat ends.
-- The event is only listened to while something is waiting. Using the same key again
-- replaces the earlier change.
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

-- Start-up ---------------------------------------------------------------------------
-- Fill in missing settings from the defaults. Nested tables are copied, never shared.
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
	if type(AlphaUtilsV2DB) ~= "table" then
		AlphaUtilsV2DB = {}
	end
	local db = AlphaUtilsV2DB
	ApplyDefaults(db, ns.defaults)
	if type(db.mapSize) ~= "table" or not (tonumber(db.mapSize.width) and tonumber(db.mapSize.height)) then
		db.mapSize = nil
	end
	ns.db = db

	if type(AlphaUtilsV2SharedDB) ~= "table" then
		AlphaUtilsV2SharedDB = {}
	end
	ApplyDefaults(AlphaUtilsV2SharedDB, ns.sharedDefaults)
	ns.sharedDB = AlphaUtilsV2SharedDB
end

local function CallModules(method, ...)
	for _, module in ipairs(ns.modules) do
		if module[method] then
			module[method](module, ...)
		end
	end
end

-- The first AlphaUtils loads before this one (addons load in name order).
local function IsFirstVersionOn()
	local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
	return isLoaded and isLoaded("AlphaUtils") and true or false
end

eventFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == addonName then
			self:UnregisterEvent("ADDON_LOADED")
			if IsFirstVersionOn() then
				ns.disabled = true
				return
			end
			InitializeDB()
			CallModules("OnInitialize", ns.db)
			CallModules("OnPostInitialize")
		end
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		if ns.disabled then
			print("AlphaUtils V2 is off because the first AlphaUtils is also on. Turn one of them off in the AddOns list, then type /reload.")
			return
		end
		CallModules("OnEnable")
	elseif event == "PLAYER_REGEN_ENABLED" then
		FlushDeferred()
	end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
