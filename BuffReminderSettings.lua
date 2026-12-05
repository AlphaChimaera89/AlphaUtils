-- AlphaUtils V2: BuffReminderSettings.lua
-- Two subcategories under Settings > AddOns > AlphaUtils V2:
--   * "Buff Reminder" - on/off, expiry warning, visibility, size, position and sound
--   * "Tracked Buffs" - one checkbox per buff, grouped by section. All start unticked.
-- Built only with the current Settings API (Settings.RegisterVerticalLayoutSubcategory,
-- Settings.RegisterAddOnSetting, Settings.CreateCheckbox / CreateDropdown / CreateSlider,
-- CreateSettingsListSectionHeaderInitializer, CreateSettingsButtonInitializer).

local _, ns = ...

local Module = {}
ns.BuffReminderSettings = Module

local LABEL_WITH_ICON = "|T%s:16:16:0:0:64:64:5:59:5:59|t %s"

-- Setting objects of the Buff Reminder page by saved-variable key, so the Edit Mode
-- dialog can change a value through them and keep this page in sync.
local optionSettings = {}

function Module:GetSetting(key)
	return optionSettings[key]
end

local function OnReminderSettingChanged()
	ns.BuffReminder:OnSettingsChanged()
end

local function OnSoundSettingChanged()
	ns.BuffReminder:PreviewSound()
end

local function AddCheckbox(category, tbl, key, variable, label, tooltip, callback)
	local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl,
		Settings.VarType.Boolean, label, ns.defaults.buffReminder[key] or false)
	setting:SetValueChangedCallback(callback or OnReminderSettingChanged)
	Settings.CreateCheckbox(category, setting, tooltip)
	optionSettings[key] = setting
	return setting
end

local function AddButton(layout, name, buttonText, onClick, tooltip)
	layout:AddInitializer(CreateSettingsButtonInitializer(name, buttonText, onClick, tooltip, true))
end

local function AddHeader(layout, text)
	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
end

local function PercentFormatter(value)
	return string.format("%d%%", math.floor(value + 0.5))
end

local function BuildTooltip(entry)
	local text
	if entry.kind == "weapon" then
		text = entry.note or ("Reminds you when neither weapon has " .. entry.label .. " on it.")
	elseif #entry.displayNames > 1 then
		text = "Counts as active when any of these is on you: " .. table.concat(entry.displayNames, ", ") .. "."
		if entry.note then
			text = text .. "\n\n" .. entry.note
		end
	else
		text = "Reminds you when " .. entry.label .. " is missing."
		if entry.note then
			text = text .. "\n\n" .. entry.note
		end
	end
	local availability = ns.BuffReminder:GetAvailabilityText(entry)
	if availability then
		text = text .. "\n\n" .. availability
	end
	return text
end

-- "Buff Reminder" page ---------------------------------------------------------------

local function BuildOptionsPage(parent, db)
	local category, layout = Settings.RegisterVerticalLayoutSubcategory(parent, "Buff Reminder")
	layout = ns.Settings.GetLayout(category, layout)

	AddHeader(layout, "Reminder")
	AddCheckbox(category, db, "enabled", "AlphaUtilsV2_BR_Enabled", "Enable buff reminders",
		"Show a small on-screen list of tracked buffs that are missing. Choose which buffs to track on the Tracked Buffs page.\n\n"
		.. "Outside combat you can click a buff on the list: buffs you can cast are cast on you, Well-Rested uses your Cozy Sleeping Bag, and Well Fed lets you pick a food to eat. "
		.. "For a buff someone else must cast, clicking asks for it: \"Can I get x buff please?\" in group chat, or a silent nudge if they use AlphaUtils V2 too.")
	AddButton(layout, "Tracked buffs", "Choose buffs", function()
		Module:OpenTrackedBuffs()
	end, "Pick the buffs you want to be reminded about. Nothing is tracked until you choose.")

	local expiry = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_BR_ExpiryWarning", "expiryWarning", db,
		Settings.VarType.Number, "Warn before a buff expires", ns.defaults.buffReminder.expiryWarning)
	expiry:SetValueChangedCallback(OnReminderSettingChanged)
	Settings.CreateDropdown(category, expiry, function()
		local container = Settings.CreateControlTextContainer()
		container:Add(0, "Off")
		container:Add(30, "30 seconds")
		container:Add(60, "1 minute")
		container:Add(120, "2 minutes")
		container:Add(300, "5 minutes")
		return container:GetData()
	end, "Also list tracked buffs that are about to run out, with a countdown, so you can refresh them in time.")

	AddCheckbox(category, db, "hideInCombat", "AlphaUtilsV2_BR_HideInCombat", "Hide in combat",
		"Hide the reminder while you are in combat. Anything still missing shows again when combat ends.")
	AddCheckbox(category, db, "hideWhenResting", "AlphaUtilsV2_BR_HideWhenResting", "Hide while resting",
		"Hide the reminder in inns and cities.")

	AddHeader(layout, "Party buffs")
	AddCheckbox(category, db, "partySync", "AlphaUtilsV2_BR_PartySync", "Share buffs with your group",
		"Group members who also use AlphaUtils V2 tell each other, with hidden addon messages, which tracked buffs they are missing and which buffs they can cast.\n\n"
		.. "A \"Party buffs\" list then opens to the right of the reminder with each buff someone needs from you. Click a line to cast that buff on them.\n\n"
		.. "Clicking one of your own missing buffs makes the line flash on the screen of whoever can cast it. Nothing is said in chat. Messages are only sent when something changes.")

	AddHeader(layout, "Appearance")
	AddCheckbox(category, db, "showIcons", "AlphaUtilsV2_BR_ShowIcons", "Show buff icons",
		"Show each buff's icon next to its name.")

	local scale = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_BR_Scale", "scale", db,
		Settings.VarType.Number, "Reminder size", ns.defaults.buffReminder.scale)
	scale:SetValueChangedCallback(OnReminderSettingChanged)
	optionSettings.scale = scale
	local scaleOptions = Settings.CreateSliderOptions(50, 200, 10)
	scaleOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, PercentFormatter)
	Settings.CreateSlider(category, scale, scaleOptions,
		"Size of the reminder text and icons. You can also change it in Edit Mode by clicking the reminder.")

	AddButton(layout, "Position", "Reset position", function()
		ns.BuffReminder:ResetPosition()
	end, "Move the reminder back to its default place. To move it yourself, open Edit Mode from the Game Menu (or type /alphautils move) and drag the highlighted box. Click the box for size options.")

	AddHeader(layout, "Alert sound")
	local sound = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_BR_Sound", "sound", db,
		Settings.VarType.String, "Alert sound", ns.defaults.buffReminder.sound)
	sound:SetValueChangedCallback(OnSoundSettingChanged)
	optionSettings.sound = sound
	Settings.CreateDropdown(category, sound, function()
		local container = Settings.CreateControlTextContainer()
		for _, option in ipairs(ns.BuffSounds) do
			if option.key == "NONE" or (SOUNDKIT and SOUNDKIT[option.key]) then
				container:Add(option.key, option.label)
			end
		end
		-- Your own files, added on the Custom Sounds page.
		if ns.CustomSounds then
			for _, name in ipairs(ns.CustomSounds:GetList()) do
				container:Add(ns.CustomSounds:KeyFor(name), "Custom: " .. name)
			end
		end
		return container:GetData()
	end, "Sound played when a tracked buff drops off or starts to expire. At most one alert every few seconds.\n\nChoose from the game's own sounds, or add your own files on the Custom Sounds page (/alphautils sounds).")

	local volume = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_BR_Volume", "volume", db,
		Settings.VarType.Number, "Alert volume", ns.defaults.buffReminder.volume)
	volume:SetValueChangedCallback(OnSoundSettingChanged)
	local volumeOptions = Settings.CreateSliderOptions(0, 100, 5)
	volumeOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, PercentFormatter)
	Settings.CreateSlider(category, volume, volumeOptions,
		"Volume of the game's built-in alert sounds. They play on the Master channel, so they follow your master volume but not your sound-effects volume.\n\nCustom sound files always play at your Master volume: the game has no volume control for addon sound files.")

	AddButton(layout, "Test", "Play sound", function()
		ns.BuffReminder:PreviewSound()
	end, "Play the selected alert sound at the selected volume.")

	AddButton(layout, "Your own sounds", "Custom sounds", function()
		if ns.CustomSounds then
			ns.CustomSounds:OpenPage()
		end
	end, "Add your own .ogg or .mp3 files as alert sounds. The page explains where to put them.")

	return category
end

-- "Tracked Buffs" page -----------------------------------------------------------------

local function BuildTrackedPage(parent, db)
	local category, layout = Settings.RegisterVerticalLayoutSubcategory(parent, "Tracked Buffs")
	layout = ns.Settings.GetLayout(category, layout)

	local settings = {}
	local entries = ns.BuffReminder:GetEntries()
	local className = UnitClass("player")

	for _, group in ipairs(ns.BuffGroups) do
		local headerAdded = false
		for _, entry in ipairs(entries) do
			if entry.group == group.key then
				if not headerAdded then
					local title = group.label
					if group.key == "class" and className then
						title = className .. " buffs"
					end
					AddHeader(layout, title)
					headerAdded = true
				end
				local label = entry.icon and LABEL_WITH_ICON:format(entry.icon, entry.label) or entry.label
				local setting = Settings.RegisterAddOnSetting(category, "AlphaUtilsV2_Track_" .. entry.key, entry.key,
					db.tracked, Settings.VarType.Boolean, label, false)
				setting:SetValueChangedCallback(OnReminderSettingChanged)
				Settings.CreateCheckbox(category, setting, BuildTooltip(entry))
				settings[#settings + 1] = setting
			end
		end
	end

	AddHeader(layout, "Selection")
	AddButton(layout, "Clear selection", "Untrack all", function()
		for _, setting in ipairs(settings) do
			if setting:GetValue() then
				setting:SetValue(false)
			end
		end
	end, "Untick every buff on this page.")

	return category
end

-- Lifecycle ------------------------------------------------------------------------------

-- Called from Core.lua on ADDON_LOADED, after the main AlphaUtils V2 category exists and
-- before it is registered (Settings.lua registers it in OnPostInitialize).
function Module:OnInitialize(addonDB)
	local parent = ns.Settings.category
	local db = addonDB.buffReminder
	self.optionsCategory = BuildOptionsPage(parent, db)
	self.trackedCategory = BuildTrackedPage(parent, db)
end

function Module:OpenTrackedBuffs()
	ns.Settings:Open(self.trackedCategory)
end

function Module:OpenOptions()
	ns.Settings:Open(self.optionsCategory)
end

ns:RegisterModule(Module)
