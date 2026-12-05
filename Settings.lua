-- AlphaUtils V2: Settings.lua
-- The "AlphaUtils V2" page in the game's Settings (map window, minimap, Gathering Assist and
-- arrow), plus the chat command. Other files add their own pages below it.
-- Uses only the current Settings API (Blizzard_Settings_Shared in the Forever client).

local _, ns = ...

local Module = {}
ns.Settings = Module

local CATEGORY_NAME = "AlphaUtils V2"

local function FormatSize(value)
	return string.format("%d%%", math.floor(value + 0.5))
end

-- Settings.RegisterVertical* return (category, layout); fall back to the panel's lookup if a
-- client version only returns the category.
function Module.GetLayout(category, layout)
	return layout or SettingsPanel:GetLayout(category)
end

local function AddHeader(layout, text)
	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
end

local function AddButton(layout, name, buttonText, onClick, tooltip)
	layout:AddInitializer(CreateSettingsButtonInitializer(name, buttonText, onClick, tooltip, true))
end

local function AddSlider(category, variable, key, tbl, label, default, min, max, step, tooltip, onChanged)
	local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl, Settings.VarType.Number, label, default)
	setting:SetValueChangedCallback(onChanged)
	local options = Settings.CreateSliderOptions(min, max, step)
	options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, FormatSize)
	Settings.CreateSlider(category, setting, options, tooltip)
	return setting
end

local function AddCheckbox(category, variable, key, tbl, label, default, tooltip, onChanged)
	local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl, Settings.VarType.Boolean, label, default)
	setting:SetValueChangedCallback(onChanged)
	Settings.CreateCheckbox(category, setting, tooltip)
	return setting
end

function Module:OnInitialize(db)
	local category, layout = Settings.RegisterVerticalLayoutCategory(CATEGORY_NAME)
	layout = Module.GetLayout(category, layout)
	self.category, self.layout = category, layout

	AddHeader(layout, "Map window")
	AddCheckbox(category, "AlphaUtilsV2_MapDetail", "mapDetail", db, "Detailed map", ns.defaults.mapDetail,
		"Draw the map from the same pictures the minimap uses. Zoomed far out, it changes to the painted world map.\n\nOff: the painted world map at every zoom.",
		function()
			ns.MapWindow:OnDetailChanged()
		end)
	AddButton(layout, "Size and position", "Reset", function()
		ns.MapWindow:ResetWindow()
	end, "Give the map window its first size and place again.\n\nTo open it, double-click the minimap. Drag a corner to resize it and the border to move it. The padlock on the map locks both.")
	AddButton(layout, "Icons", "Points of interest", function()
		ns.PointsOfInterestSettings:Open()
	end, "Choose which places and quest icons show on the map.")
	-- The window checks these settings by itself.
	local function OnFadeChanged() end
	AddCheckbox(category, "AlphaUtilsV2_FadeMoving", "moving", db.mapFade, "Fade while moving", ns.defaults.mapFade.moving,
		"Make the map window see-through while you move. Point at it to see it fully.", OnFadeChanged)
	AddCheckbox(category, "AlphaUtilsV2_FadeCombat", "combat", db.mapFade, "Fade in combat", ns.defaults.mapFade.combat,
		"Make the map window see-through while you fight. Point at it to see it fully.", OnFadeChanged)
	AddSlider(category, "AlphaUtilsV2_FadeStrength", "strength", db.mapFade, "Visibility when faded", ns.defaults.mapFade.strength, 10, 90, 10,
		"How much of the map window you still see when it has faded. Lower is more see-through.", OnFadeChanged)

	AddHeader(layout, "Minimap")
	AddCheckbox(category, "AlphaUtilsV2_SquareMinimap", "squareMinimap", db, "Square minimap", ns.defaults.squareMinimap,
		"Show the normal minimap as a square with a bronze border instead of a circle.",
		function()
			ns.Minimap:ApplyShape()
		end)

	AddHeader(layout, "Gathering Assist")
	local function OnGatheringChanged()
		ns.GatheringRadar:OnSettingsChanged()
	end
	AddSlider(category, "AlphaUtilsV2_RadarScale", "scale", db.gathering, "Radar size", ns.defaults.gathering.scale, 100, 200, 10,
		"Size of the radar's outer circle. A bigger radar shows more land around you at the same scale; nothing is zoomed. The inner ring (how far away nodes show up) stays the same size.\n\nTo turn the radar on or off, left-click the AlphaUtils button on the edge of the minimap.",
		OnGatheringChanged)
	AddSlider(category, "AlphaUtilsV2_RadarTerrain", "terrainTransparency", db.gathering, "Terrain transparency", ns.defaults.gathering.terrainTransparency, 0, 100, 5,
		"How see-through the land drawn on the radar is. 0% is solid; 100% shows no land at all, only the rings, nodes and route.",
		OnGatheringChanged)

	AddHeader(layout, "Direction arrow")
	local function OnArrowChanged()
		ns.DirectionArrow:OnSettingsChanged()
	end
	self.arrowSetting = AddCheckbox(category, "AlphaUtilsV2_ArrowEnabled", "enabled", db.arrow, "Show the direction arrow", ns.defaults.arrow.enabled,
		"Click an icon on the minimap or the map window, and an arrow points the way there. It goes away when you arrive, or when you right-click it.",
		OnArrowChanged)
	AddSlider(category, "AlphaUtilsV2_ArrowScale", "scale", db.arrow, "Arrow size", ns.defaults.arrow.scale, 50, 200, 10,
		"Size of the arrow and its text.", OnArrowChanged)
	AddButton(layout, "Position", "Reset position", function()
		ns.DirectionArrow:ResetPosition()
	end, "Put the arrow back in its default place. To move it, open Edit Mode from the Game Menu and drag it.")
end

-- Register the category once every module has added its pages.
function Module:OnPostInitialize()
	Settings.RegisterAddOnCategory(self.category)

	-- Chat commands have to be made through these globals. Made here, so they don't exist
	-- while the first AlphaUtils is on.
	--   /alphautils         open the settings (also /alphautilsv2)
	--   /alphautils places  open the points-of-interest page
	--   /alphautils arrow   turn the direction arrow on or off
	--   /alphautils lock    lock or unlock the map window
	--   /alphautils gather  turn Gathering Assist on or off (like left-clicking the minimap button)
	--   /alphautils gather check  print what the minimap has told Gathering Assist (for finding problems)
	--   /alphautils buffs   open the tracked-buffs list
	--   /alphautils party   print which group members use this addon and what they shared
	--   /alphautils sounds  open the custom sounds page
	--   /alphautils move    unlock/lock the buff reminder so it can be dragged
	SLASH_ALPHAUTILSV21 = "/alphautils"
	SLASH_ALPHAUTILSV22 = "/alphautilsv2"
	SlashCmdList.ALPHAUTILSV2 = function(msg)
		local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
		command, rest = command:lower(), rest:lower()
		if command == "move" then
			ns.BuffReminder:ToggleMoveMode()
		elseif command == "buffs" then
			ns.BuffReminderSettings:OpenTrackedBuffs()
		elseif command == "party" then
			ns.BuffParty:PrintCheck()
		elseif command == "sounds" then
			ns.CustomSounds:OpenPage()
		elseif command == "places" then
			ns.PointsOfInterestSettings:Open()
		elseif command == "arrow" then
			self.arrowSetting:SetValue(not ns.db.arrow.enabled)
		elseif command == "lock" then
			ns.MapWindow:SetLocked(not ns.db.mapLocked)
		elseif command == "gather" and rest == "check" then
			ns.GatheringRadar:PrintCheck()
		elseif command == "gather" then
			ns.GatheringRadar:Toggle()
		else
			self:Open()
		end
	end
end

function Module:Open(category)
	category = category or self.category
	if category then
		Settings.OpenToCategory(category:GetID())
	end
end

ns:RegisterModule(Module)
