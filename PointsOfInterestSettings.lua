-- AlphaUtils V2: PointsOfInterestSettings.lua
-- The "Points of Interest" page under Settings > AddOns > AlphaUtils V2: one checkbox per
-- kind of place. Where the game has its own minimap tracking switch, the checkbox IS that
-- switch, so it always matches the minimap's tracking menu.

local _, ns = ...

local Module = {}
ns.PointsOfInterestSettings = Module

local LABEL_WITH_ICON = "|T%s:16:16|t %s"

local function AddKind(category, kind, tooltip)
	local points = ns.PointsOfInterest
	local default = false
	if kind.filter and C_Minimap and C_Minimap.GetDefaultTrackingValue then
		local ok, value = pcall(C_Minimap.GetDefaultTrackingValue, kind.filter)
		default = ok and value and true or false
	end
	local setting = Settings.RegisterProxySetting(category, "AlphaUtilsV2_POI_" .. kind.key,
		Settings.VarType.Boolean, LABEL_WITH_ICON:format(kind.icon, kind.label), default,
		function()
			return (points:GetKindState(kind))
		end,
		function(value)
			points:SetKind(kind, value)
		end)
	Settings.CreateCheckbox(category, setting, tooltip)
end

function Module:OnInitialize(db)
	local category, layout = Settings.RegisterVerticalLayoutSubcategory(ns.Settings.category, "Points of Interest")
	layout = ns.Settings.GetLayout(category, layout)
	self.category = category

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Show on the map"))
	local gameKinds, otherKinds = {}, {}
	for _, kind in ipairs(ns.PointsOfInterest:GetKinds()) do
		table.insert(kind.filter and gameKinds or otherKinds, kind)
	end
	for _, kind in ipairs(gameKinds) do
		AddKind(category, kind, kind.label
			.. " near you show on the minimap and in the map window. This is the same switch as in the minimap's tracking menu.\n\nPlaces further away show in the map window if Questie is installed"
			.. (kind.key == "flightMaster" and ", or as far as the game lists them." or "."))
	end

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("From Questie only"))
	for _, kind in ipairs(otherKinds) do
		AddKind(category, kind, kind.label .. " show in the map window. This needs the addon Questie.")
	end

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Quests"))
	local quests = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_POI_Quests", "quests", db.poi,
		Settings.VarType.Boolean, "Quest icons from Questie", ns.defaults.poi.quests)
	quests:SetValueChangedCallback(function()
		ns.QuestIcons:OnSettingChanged()
	end)
	Settings.CreateCheckbox(category, quests,
		"Show Questie's quest givers, turn-ins and objectives in the map window, also far away. Which ones show is set in Questie. This needs the addon Questie.")

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Places further away"))
	local useQuestie = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_POI_UseQuestie", "useQuestie", db.poi,
		Settings.VarType.Boolean, "Use places from Questie", ns.defaults.poi.useQuestie)
	useQuestie:SetValueChangedCallback(function()
		ns.PointsOfInterest:OnQuestieSettingChanged()
	end)
	Settings.CreateCheckbox(category, useQuestie,
		"The game only shows places near you. With this on, places further away come from the addon Questie, if you have it installed. Without Questie this does nothing.")
end

function Module:Open()
	ns.Settings:Open(self.category)
end

ns:RegisterModule(Module)
