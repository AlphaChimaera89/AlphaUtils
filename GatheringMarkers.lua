-- AlphaUtils V2: GatheringMarkers.lua
-- While Gathering Assist's radar is open, quest and town markers are switched off on the minimap,
-- so pointing at one can't put it on the gathering route by mistake. (The game hides marker
-- names from addons just like node names, so the radar couldn't tell them apart.)
--
-- WHAT IS SWITCHED OFF
--   * Every entry of the minimap's tracking menu that isn't a tracking spell: quest areas and
--     low-level quests, points of interest, your target and focus, and townsfolk (mailboxes,
--     flight masters, innkeepers, vendors, trainers, bankers and so on). Tracking spells such as
--     Find Herbs and Find Minerals are left alone.
--   * The game's quest arrow and quest objective markers (the "questPOI" setting).
-- Only what was on is switched off, and only that is switched back on when the radar closes.
--
-- What was changed is also kept in the saved settings, so it is put back at the next login if
-- the game closed while the radar was open. Changes wait until combat ends.
-- Your group's dots can't be hidden; the radar leaves them out instead.

local _, ns = ...

local Markers = {}
ns.GatheringMarkers = Markers

local UNFILTERED = Enum and Enum.MinimapTrackingFilter and Enum.MinimapTrackingFilter.Unfiltered or 0

-- A value that can be used: not hidden (checked first: a hidden value can't be compared) and not nil.
local function Known(value)
	return not ns.IsSecret(value) and value ~= nil
end

local function SafeCall(func, ...)
	if type(func) ~= "function" then
		return nil
	end
	local ok, result = pcall(func, ...)
	if ok and Known(result) then
		return result
	end
	return nil
end

local function GetRecord()
	return ns.db and ns.db.gathering and ns.db.gathering.restoreMarkers
end

-- The tracking menu's entries: a list of { index, filterID, active } for the non-spell ones.
local function ReadFilters()
	local found = {}
	local api = C_Minimap
	if not (api and api.GetNumTrackingTypes and api.GetTrackingFilter and api.GetTrackingInfo and api.SetTracking) then
		return found
	end
	local count = SafeCall(api.GetNumTrackingTypes)
	if type(count) ~= "number" then
		return found
	end
	for index = 1, math.min(count, 128) do
		local filter = SafeCall(api.GetTrackingFilter, index)
		local info = SafeCall(api.GetTrackingInfo, index)
		if type(filter) == "table" and type(info) == "table" then
			local filterID, spellID, active = filter.filterID, filter.spellID, info.active
			if Known(filterID) and type(filterID) == "number" and filterID ~= UNFILTERED
				and not (Known(spellID) and spellID ~= 0) and Known(active) and type(active) == "boolean" then
				found[#found + 1] = { index = index, filterID = filterID, active = active }
			end
		end
	end
	return found
end

local function SetFilter(index, on)
	pcall(C_Minimap.SetTracking, index, on)
	local info = SafeCall(C_Minimap.GetTrackingInfo, index)
	return type(info) == "table" and Known(info.active) and info.active == on
end

-- Switch the markers off. Returns false if it has to wait for combat to end.
function Markers:Hide()
	if InCombatLockdown() then
		return false
	end
	local gathering = ns.db.gathering
	local record = gathering.restoreMarkers or { filters = {} }
	gathering.restoreMarkers = record -- kept before anything is changed
	for _, entry in ipairs(ReadFilters()) do
		if entry.active and SetFilter(entry.index, false) then
			record.filters[entry.filterID] = true
		end
	end
	if GetCVar("questPOI") == "1" then
		if pcall(SetCVar, "questPOI", "0") and GetCVar("questPOI") == "0" then
			record.questPOI = "1"
		end
	end
	if not next(record.filters) and not record.questPOI then
		gathering.restoreMarkers = nil
	end
	return true
end

-- Switch back on what Hide switched off. Returns false if it has to wait for combat to end.
function Markers:Restore()
	local record = GetRecord()
	if not record then
		return true
	end
	if InCombatLockdown() then
		return false
	end
	if type(record.filters) == "table" then
		for _, entry in ipairs(ReadFilters()) do
			if record.filters[entry.filterID] then
				if entry.active or SetFilter(entry.index, true) then
					record.filters[entry.filterID] = nil
				end
			end
		end
	end
	if record.questPOI then
		if pcall(SetCVar, "questPOI", record.questPOI) and GetCVar("questPOI") == record.questPOI then
			record.questPOI = nil
		else
			-- The game wouldn't take it now: kept, to try again after combat or at the next login.
			record.filters = {}
			return false
		end
	end
	-- Entries the game no longer lists (a different character, a new client) are given up on.
	ns.db.gathering.restoreMarkers = nil
	return true
end

-- How many markers are switched off right now (for "/alphautils gather check").
function Markers:CountHidden()
	local record = GetRecord()
	if not record then
		return 0
	end
	local count = record.questPOI and 1 or 0
	for _ in pairs(record.filters or {}) do
		count = count + 1
	end
	return count
end
