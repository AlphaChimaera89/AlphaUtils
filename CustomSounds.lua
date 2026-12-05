-- AlphaUtils V2: CustomSounds.lua
-- Your own sound files as Buff Reminder alerts, plus the "Custom Sounds" settings page.
--
-- How it works and why:
--   * Files live in Interface\AddOns\AlphaUtilsV2\Sounds\ (.ogg or .mp3). Addons can
--     only play files from the AddOns folder, and WoW gives addons no way to list a
--     folder's contents or open it in Windows. So the page shows the folder path to
--     copy, and you type each file's name to add it.
--   * PlaySoundFile(path, "Master") plays a file. It returns nothing useful when the
--     file can't be found, which is how Add checks the name (it plays the file once).
--     A new file has to be in the folder before you log in or /reload.
--   * There is no volume setting for addon sound files, so custom sounds play at your
--     Master volume; the Alert volume slider only affects the game's built-in sounds.
--   * The list of added files is account-wide (AlphaUtilsV2SharedDB), because the files
--     are shared by all characters. Which sound each character uses stays per character.

local _, ns = ...

local Module = {}
ns.CustomSounds = Module

local FOLDER = "Interface\\AddOns\\AlphaUtilsV2\\Sounds\\"
local KEY_PREFIX = "file:"
local MAX_SOUNDS = 8 -- what fits on the settings page
local VALID_EXTENSIONS = { ogg = true, mp3 = true }

-- Sound list -----------------------------------------------------------------------

function Module:GetList()
	return (ns.sharedDB and ns.sharedDB.customSounds) or {}
end

function Module:KeyFor(name)
	return KEY_PREFIX .. name
end

function Module:IsCustomKey(key)
	return type(key) == "string" and key:sub(1, #KEY_PREFIX) == KEY_PREFIX
end

local function NameFromKey(key)
	return key:sub(#KEY_PREFIX + 1)
end

local function IndexOf(name)
	for i, existing in ipairs(Module:GetList()) do
		if existing:lower() == name:lower() then
			return i
		end
	end
end

-- Returns true if the game accepted the file (it plays it).
function Module:Play(name)
	if not PlaySoundFile then
		return false
	end
	local willPlay = PlaySoundFile(FOLDER .. name, "Master")
	return willPlay and true or false
end

-- Play the sound for a "file:Name.ogg" key, if that file is still in the list.
function Module:PlayKey(key)
	local name = NameFromKey(key)
	if IndexOf(name) then
		self:Play(name)
	end
end

-- Add a file by name. Returns ok, message.
function Module:Add(rawName)
	local name = (rawName or ""):match("^%s*(.-)%s*$")
	if name == "" then
		return false, "Type the name of a sound file, for example MyAlert.ogg."
	end
	if name:find("[\\/]") or name:find("%.%.") then
		return false, "Type only the file name, without a folder."
	end
	local extension = name:match("%.(%w+)$")
	if not extension or not VALID_EXTENSIONS[extension:lower()] then
		return false, "The file must end in .ogg or .mp3, for example MyAlert.ogg."
	end
	if IndexOf(name) then
		return false, name .. " is already in your list."
	end
	local list = self:GetList()
	if #list >= MAX_SOUNDS then
		return false, string.format("You can add up to %d sounds. Remove one first.", MAX_SOUNDS)
	end
	if not self:Play(name) then
		return false, "Couldn't play " .. name .. ". Check the spelling (including .ogg or .mp3), that the file is in the Sounds folder, and that you typed /reload after adding it. The game sound must also be turned on."
	end
	list[#list + 1] = name
	return true, "Added " .. name .. ". You can now pick it as the Alert sound on the Buff Reminder page."
end

function Module:Remove(name)
	local index = IndexOf(name)
	if not index then
		return
	end
	table.remove(self:GetList(), index)
	-- If this character was using it, go back to no sound.
	if ns.db and ns.db.buffReminder and ns.db.buffReminder.sound == self:KeyFor(name) then
		local setting = ns.BuffReminderSettings and ns.BuffReminderSettings:GetSetting("sound")
		if setting then
			setting:SetValue("NONE")
		else
			ns.db.buffReminder.sound = "NONE"
		end
	end
end

-- Settings page ----------------------------------------------------------------------

local page
local rows = {}

local function SetStatus(ok, message)
	page.status:SetText(message or "")
	if ok then
		page.status:SetTextColor(0.4, 1, 0.4)
	else
		page.status:SetTextColor(1, 0.4, 0.4)
	end
end

local function RefreshList()
	local list = Module:GetList()
	for i = 1, MAX_SOUNDS do
		local row = rows[i]
		local name = list[i]
		if name then
			row.name = name
			row.label:SetText(name)
			row:Show()
		else
			row.name = nil
			row:Hide()
		end
	end
	page.emptyText:SetShown(#list == 0)
end

local function AddFromBox()
	local ok, message = Module:Add(page.input:GetText())
	SetStatus(ok, message)
	if ok then
		page.input:SetText("")
		RefreshList()
	end
end

local function CreateText(parent, template, width)
	local text = parent:CreateFontString(nil, "ARTWORK", template)
	text:SetJustifyH("LEFT")
	text:SetJustifyV("TOP")
	if width then
		text:SetWidth(width)
	end
	return text
end

local function BuildPage()
	page = CreateFrame("Frame")
	page:Hide()
	local WIDTH = 560

	local title = CreateText(page, "GameFontHighlightHuge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Custom Sounds")

	local intro = CreateText(page, "GameFontHighlight", WIDTH)
	intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	intro:SetText("Use your own sound files as Buff Reminder alerts.")

	local step1 = CreateText(page, "GameFontNormal", WIDTH)
	step1:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -14)
	step1:SetText("1. Put your .ogg or .mp3 files in this folder, inside your WoW: Forever game folder:")

	-- Read-only box with the folder path, so it can be selected and copied.
	local pathBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	pathBox:SetSize(WIDTH - 10, 22)
	pathBox:SetPoint("TOPLEFT", step1, "BOTTOMLEFT", 6, -6)
	pathBox:SetAutoFocus(false)
	pathBox:SetText(FOLDER)
	pathBox:SetCursorPosition(0)
	pathBox:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(FOLDER)
			self:HighlightText()
		end
	end)
	pathBox:SetScript("OnEditFocusGained", function(self)
		self:HighlightText()
	end)
	pathBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)

	local pathHint = CreateText(page, "GameFontDisableSmall", WIDTH)
	pathHint:SetPoint("TOPLEFT", pathBox, "BOTTOMLEFT", -6, -4)
	pathHint:SetText("Click the box and press Ctrl+C to copy the path. WoW can't open folders on your computer for you. To find your game folder, open the Battle.net app, select WoW: Forever, click the gear next to Play and choose Show in Explorer.")

	local step2 = CreateText(page, "GameFontNormal", WIDTH)
	step2:SetPoint("TOPLEFT", pathHint, "BOTTOMLEFT", 0, -12)
	step2:SetText("2. Type /reload in game (or restart the game) so it can see the new files.")

	local step3 = CreateText(page, "GameFontNormal", WIDTH)
	step3:SetPoint("TOPLEFT", step2, "BOTTOMLEFT", 0, -10)
	step3:SetText("3. Type the file name below, for example MyAlert.ogg, and click Add. It plays once to check it works.")

	local input = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
	input:SetSize(260, 22)
	input:SetPoint("TOPLEFT", step3, "BOTTOMLEFT", 6, -8)
	input:SetAutoFocus(false)
	input:SetMaxLetters(100)
	input:SetScript("OnEnterPressed", AddFromBox)
	input:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	page.input = input

	local addButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	addButton:SetSize(90, 22)
	addButton:SetPoint("LEFT", input, "RIGHT", 10, 0)
	addButton:SetText("Add")
	addButton:SetScript("OnClick", AddFromBox)

	page.status = CreateText(page, "GameFontHighlightSmall", WIDTH)
	page.status:SetPoint("TOPLEFT", input, "BOTTOMLEFT", -6, -6)

	local step4 = CreateText(page, "GameFontNormal", WIDTH)
	step4:SetPoint("TOPLEFT", page.status, "BOTTOMLEFT", 0, -14)
	step4:SetText("4. Choose it as the Alert sound on the Buff Reminder page.")

	local volumeNote = CreateText(page, "GameFontDisableSmall", WIDTH)
	volumeNote:SetPoint("TOPLEFT", step4, "BOTTOMLEFT", 0, -6)
	volumeNote:SetText("Custom files play on the Master channel at your Master volume. The Alert volume slider only changes the game's built-in sounds, because the game has no volume setting for addon sound files.")

	local listTitle = CreateText(page, "GameFontHighlightMedium")
	listTitle:SetPoint("TOPLEFT", volumeNote, "BOTTOMLEFT", 0, -16)
	listTitle:SetText(string.format("Your sounds (up to %d, shared by all your characters)", MAX_SOUNDS))

	page.emptyText = CreateText(page, "GameFontDisable")
	page.emptyText:SetPoint("TOPLEFT", listTitle, "BOTTOMLEFT", 0, -8)
	page.emptyText:SetText("No sounds added yet.")

	for i = 1, MAX_SOUNDS do
		local row = CreateFrame("Frame", nil, page)
		row:SetSize(WIDTH, 24)
		row:SetPoint("TOPLEFT", listTitle, "BOTTOMLEFT", 0, -6 - (i - 1) * 26)
		row.label = CreateText(row, "GameFontHighlight")
		row.label:SetPoint("LEFT", 4, 0)
		row.label:SetJustifyV("MIDDLE")

		local remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		remove:SetSize(80, 22)
		remove:SetPoint("RIGHT", row, "RIGHT", -20, 0)
		remove:SetText("Remove")
		remove:SetScript("OnClick", function()
			if row.name then
				local name = row.name
				Module:Remove(name)
				SetStatus(true, "Removed " .. name .. ".")
				RefreshList()
			end
		end)

		local play = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		play:SetSize(80, 22)
		play:SetPoint("RIGHT", remove, "LEFT", -6, 0)
		play:SetText("Play")
		play:SetScript("OnClick", function()
			if row.name and not Module:Play(row.name) then
				SetStatus(false, "Couldn't play " .. row.name .. ". Is it still in the Sounds folder, and is the game sound on?")
			end
		end)

		row:Hide()
		rows[i] = row
	end

	-- Called by the Settings panel each time the page is shown.
	page.OnRefresh = function()
		RefreshList()
	end
	page:SetScript("OnShow", RefreshList)
end

function Module:OnInitialize()
	BuildPage()
	self.category = Settings.RegisterCanvasLayoutSubcategory(ns.Settings.category, page, "Custom Sounds")
end

function Module:OpenPage()
	ns.Settings:Open(self.category)
end

ns:RegisterModule(Module)
