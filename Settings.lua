-- AlphaUtils: Settings.lua
-- The "AlphaUtils" category in the game's Settings panel (minimap options), plus the
-- /alphautils slash command. Other modules add their own subcategories to it (see
-- BuffReminderSettings.lua).
-- Uses only the current Settings API (Blizzard_Settings_Shared in the Forever client):
--   Settings.RegisterVerticalLayoutCategory, Settings.RegisterAddOnSetting,
--   Settings.CreateSliderOptions, Settings.CreateSlider, Settings.CreateCheckbox,
--   CreateSettingsListSectionHeaderInitializer, Settings.RegisterAddOnCategory,
--   Settings.OpenToCategory.

local _, ns = ...

local Module = {}
ns.Settings = Module

local CATEGORY_NAME = "AlphaUtils"

local function FormatPercent(value)
	return string.format("%d%%", ns.NormalizeExpansion(value))
end

-- Settings.RegisterVertical* return (category, layout); fall back to the panel's
-- lookup if a client version only returns the category.
function Module.GetLayout(category, layout)
	return layout or SettingsPanel:GetLayout(category)
end

-- Called from Core.lua on ADDON_LOADED, after AlphaUtilsDB is available.
function Module:OnInitialize(db)
	local category, layout = Settings.RegisterVerticalLayoutCategory(CATEGORY_NAME)
	layout = Module.GetLayout(category, layout)
	self.category, self.layout = category, layout

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Minimap"))

	-- Minimap expansion (reads and writes db.minimapExpansion, saved per character).
	local expansion = Settings.RegisterAddOnSetting(category, "AlphaUtils_MinimapExpansion", "minimapExpansion", db,
		Settings.VarType.Number, "Minimap expansion", ns.defaults.minimapExpansion)
	expansion:SetValueChangedCallback(function()
		ns.Minimap:OnExpansionChanged()
	end)
	local options = Settings.CreateSliderOptions(0, 100, 10)
	options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, FormatPercent)
	Settings.CreateSlider(category, expansion, options,
		"How much bigger the map window gets when you double-click the minimap. 100% doubles its width and height.\n\nOutdoors it opens a wide map that shows more ground (scroll to zoom it). Indoors, in caves and in dungeons it enlarges the normal minimap instead.")

	-- Detailed wide map.
	local detail = Settings.RegisterAddOnSetting(category, "AlphaUtils_WideMapDetail", "wideMapDetail", db,
		Settings.VarType.Boolean, "Detailed wide map", ns.defaults.wideMapDetail)
	detail:SetValueChangedCallback(function()
		ns.WideMap:OnDetailChanged()
	end)
	Settings.CreateCheckbox(category, detail,
		"Draw the wide map from the same detailed pictures the minimap uses, so it looks like a bigger minimap. Zoomed far out, it changes to the painted zone maps.\n\nOff: painted zone maps at every zoom.")

	-- Square minimap.
	local square = Settings.RegisterAddOnSetting(category, "AlphaUtils_SquareMinimap", "squareMinimap", db,
		Settings.VarType.Boolean, "Square minimap", ns.defaults.squareMinimap)
	square:SetValueChangedCallback(function()
		ns.Minimap:ApplyShape()
	end)
	Settings.CreateCheckbox(category, square,
		"Show the minimap as a square with a thin border instead of the round frame. Double-click expansion, zoom and right-click work the same in both shapes.")
end

-- Register the category once every module has added its subcategories.
function Module:OnPostInitialize()
	Settings.RegisterAddOnCategory(self.category)
end

function Module:Open(category)
	category = category or self.category
	if category then
		Settings.OpenToCategory(category:GetID())
	end
end

ns:RegisterModule(Module)

-- Slash commands have to be registered through these globals.
--   /alphautils         open the settings
--   /alphautils buffs   open the tracked-buffs list
--   /alphautils sounds  open the custom sounds page
--   /alphautils move    unlock/lock the buff reminder so it can be dragged
SLASH_ALPHAUTILS1 = "/alphautils"
SlashCmdList.ALPHAUTILS = function(msg)
	local command = (msg or ""):match("^%s*(%S*)"):lower()
	if command == "move" and ns.BuffReminder then
		ns.BuffReminder:ToggleMoveMode()
	elseif command == "buffs" and ns.BuffReminderSettings then
		ns.BuffReminderSettings:OpenTrackedBuffs()
	elseif command == "sounds" and ns.CustomSounds then
		ns.CustomSounds:OpenPage()
	else
		Module:Open()
	end
end
