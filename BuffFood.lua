-- AlphaUtils V2: BuffFood.lua
-- The food picker: clicking "Well Fed" on the buff reminder opens a small window that lists
-- the food in your bags. Click one to eat it.
--
--     Pick a food                     [x]
--     Gives Well Fed
--     [icon] Smoked Desert Dumplings   x5
--     Other food and drink
--     [icon] Conjured Water           x20
--
-- Food that gives Well Fed comes first. It is found by reading each food's tooltip for the
-- words "Well Fed" (the buff's name in your game language). Any other food and drink is
-- listed underneath, in case the tooltip check misses something.
--
-- The rows use the game's InsecureActionButtonTemplate (Blizzard_FrameXML SecureTemplates.xml):
-- a button that can use an item when you click it, only outside combat. It is not a protected
-- frame, so this window can open, close and move at any time without upsetting the game. It
-- closes when combat starts, and after you pick a food.

local _, ns = ...

local Food = {}
ns.BuffFood = Food

local WELL_FED_SPELL = 19705
local WIDTH = 240
local ROW_HEIGHT = 22
local ICON_SIZE = 18
local MAX_ROWS = 16
local TOP_SPACE = 34       -- room for the title
local SECTION_HEIGHT = 18
local BOTTOM_SPACE = 12
local CONSUMABLE = (Enum and Enum.ItemClass and Enum.ItemClass.Consumable) or 0
local FOOD_AND_DRINK = (Enum and Enum.ItemConsumableSubclass and Enum.ItemConsumableSubclass.Fooddrink) or 5

local window
local rows = {}
local sections = {}
local wellFedItems = {} -- [itemID] = true once a food's tooltip showed it gives Well Fed

local IsSecret = ns.IsSecret

local function WellFedName()
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(WELL_FED_SPELL)
	if IsSecret(name) or type(name) ~= "string" or name == "" then
		return "Well Fed"
	end
	return name
end

-- True if the item in this bag slot says it makes you Well Fed. Only a yes is remembered: a
-- tooltip read before the item's details arrive could miss the words.
local function GivesWellFed(bag, slot, itemID)
	if wellFedItems[itemID] then
		return true
	end
	if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then
		return false
	end
	local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
	if not ok or IsSecret(data) or type(data) ~= "table" then
		return false
	end
	local lines = data.lines
	if IsSecret(lines) or type(lines) ~= "table" then
		return false
	end
	local needle = WellFedName():lower()
	for _, line in ipairs(lines) do
		local text = type(line) == "table" and not IsSecret(line) and line.leftText
		if text and not IsSecret(text) and type(text) == "string" and text:lower():find(needle, 1, true) then
			wellFedItems[itemID] = true
			return true
		end
	end
	return false
end

-- Every food and drink in your bags, one entry per kind:
-- { itemID, name, icon, count, wellFed }. Well Fed food first, then by name.
function Food.ScanBags()
	local byID, list = {}, {}
	if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
		return list
	end
	local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
	for bag = 0, lastBag do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		if IsSecret(slots) then
			slots = 0
		end
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local itemID = info and not IsSecret(info) and info.itemID
			if itemID and not IsSecret(itemID) then
				local classID, subclassID = select(6, C_Item.GetItemInfoInstant(itemID))
				if classID == CONSUMABLE and subclassID == FOOD_AND_DRINK then
					local food = byID[itemID]
					if not food then
						local name = info.itemName
						if IsSecret(name) or not name then
							name = C_Item.GetItemNameByID(itemID) or ("Item " .. itemID)
						end
						food = { itemID = itemID, name = name, icon = info.iconFileID, count = 0, wellFed = false }
						byID[itemID] = food
						list[#list + 1] = food
					end
					local count = info.stackCount
					food.count = food.count + ((not IsSecret(count) and count) or 1)
					if not food.wellFed and GivesWellFed(bag, slot, itemID) then
						food.wellFed = true
					end
				end
			end
		end
	end
	table.sort(list, function(a, b)
		if a.wellFed ~= b.wellFed then
			return a.wellFed
		end
		return a.name < b.name
	end)
	return list
end

-- Window ---------------------------------------------------------------------------------

local function ShowFoodTooltip(row)
	if not row.itemID then
		return
	end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.itemID)
	if InCombatLockdown() then
		GameTooltip:AddLine("You can't eat in combat.", 1, 0.3, 0.3)
	end
	GameTooltip:Show()
end

local function HideTooltip(row)
	if GameTooltip:IsOwned(row) then
		GameTooltip:Hide()
	end
end

local function CreateRow()
	local row = CreateFrame("Button", nil, window, "InsecureActionButtonTemplate")
	row:SetSize(WIDTH - 24, ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp")
	row:SetAttribute("useOnKeyDown", false) -- act when the mouse button comes back up
	row:SetAttribute("type", "item")

	local glow = row:CreateTexture(nil, "HIGHLIGHT")
	glow:SetAllPoints()
	glow:SetColorTexture(1, 1, 1, 0.12)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.count:SetPoint("RIGHT", -4, 0)

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.text:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)

	row:SetScript("OnEnter", ShowFoodTooltip)
	row:SetScript("OnLeave", HideTooltip)
	-- After the click has used the item (the template's own OnClick runs first).
	row:SetScript("PostClick", function()
		if not InCombatLockdown() then
			Food:Hide()
		end
	end)
	return row
end

local function GetSection(index, text, r, g, b)
	local label = sections[index]
	if not label then
		label = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		label:SetJustifyH("LEFT")
		sections[index] = label
	end
	label:SetText(text)
	label:SetTextColor(r, g, b)
	return label
end

local function Fill()
	local foods = Food.ScanBags()
	local y = -TOP_SPACE
	local shown = 0
	local section = 0
	local lastWellFed

	for _, label in ipairs(sections) do
		label:Hide()
	end
	for _, food in ipairs(foods) do
		if shown >= MAX_ROWS then
			break
		end
		if food.wellFed ~= lastWellFed then
			lastWellFed = food.wellFed
			section = section + 1
			local label = food.wellFed and GetSection(section, "Gives " .. WellFedName(), 0.3, 0.9, 0.3)
				or GetSection(section, "Other food and drink", 0.7, 0.7, 0.7)
			label:ClearAllPoints()
			label:SetPoint("TOPLEFT", window, "TOPLEFT", 14, y - 2)
			label:Show()
			y = y - SECTION_HEIGHT
		end
		shown = shown + 1
		local row = rows[shown] or CreateRow()
		rows[shown] = row
		row.itemID = food.itemID
		row:SetAttribute("item", "item:" .. food.itemID)
		row.icon:SetTexture(food.icon)
		row.text:SetText(food.name)
		row.count:SetText(food.count > 1 and ("x" .. food.count) or "")
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", window, "TOPLEFT", 12, y)
		row:Show()
		y = y - ROW_HEIGHT
	end
	for i = shown + 1, #rows do
		rows[i].itemID = nil
		rows[i]:Hide()
	end
	if shown == 0 then
		window.empty:Show()
		y = y - ROW_HEIGHT
	else
		window.empty:Hide()
	end
	window:SetHeight(-y + BOTTOM_SPACE)
end

local function CreateWindow()
	window = CreateFrame("Frame", nil, UIParent)
	window:SetSize(WIDTH, 100)
	window:SetFrameStrata("DIALOG")
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:Hide()

	local border = CreateFrame("Frame", nil, window, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	local title = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	title:SetPoint("TOPLEFT", 14, -13)
	title:SetText("Pick a food")

	local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT")
	close:SetScript("OnClick", function()
		Food:Hide()
	end)

	window.empty = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	window.empty:SetPoint("TOPLEFT", 14, -TOP_SPACE - 4)
	window.empty:SetText("No food in your bags.")

	-- Only listened to while the window is open.
	window:SetScript("OnEvent", function(_, event)
		if event == "BAG_UPDATE_DELAYED" then
			Fill()
		elseif event == "PLAYER_REGEN_DISABLED" then
			Food:Hide()
		end
	end)
	window:SetScript("OnShow", function(self)
		self:RegisterEvent("BAG_UPDATE_DELAYED")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
	end)
	window:SetScript("OnHide", function(self)
		self:UnregisterAllEvents()
	end)
end

-- Open the picker beside `anchor` (the reminder's Well Fed row), or close it if it is open.
function Food:Toggle(anchor)
	if window and window:IsShown() then
		self:Hide()
		return
	end
	if InCombatLockdown() then
		return
	end
	if not window then
		CreateWindow()
	end
	window:ClearAllPoints()
	if anchor then
		window:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 16, 10)
	else
		window:SetPoint("CENTER")
	end
	Fill()
	window:Show()
end

function Food:Hide()
	if window then
		window:Hide()
	end
end

function Food:IsShown()
	return window ~= nil and window:IsShown()
end
