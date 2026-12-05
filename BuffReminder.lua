-- AlphaUtils V2: BuffReminder.lua
-- Feature 5: a small on-screen list of tracked buffs that are missing (or about to
-- expire), with an optional alert sound.
--
-- How it stays light:
--   * Nothing is tracked by default. Until at least one buff is ticked in
--     Settings > AlphaUtils V2 > Tracked Buffs, no events are registered at all.
--   * Player auras are re-read only on UNIT_AURA for "player", batched to at most
--     once per frame. Weapon enchants are re-read on WEAPON_ENCHANT_CHANGED,
--     UNIT_INVENTORY_CHANGED and PLAYER_EQUIPMENT_CHANGED.
--   * There is no OnUpdate loop. A single C_Timer is scheduled for the next moment
--     something changes on its own (a buff entering the warning window, or a weapon
--     enchant running out). It ticks once a second only while a countdown is visible.
--
-- APIs used (all present in the Forever 1.60.1 UI source):
--   C_UnitAuras.GetAuraDataByIndex, C_Item.GetWeaponEnchantInfo + Enum.WeaponSlot,
--   C_Spell.GetSpellName / GetSpellTexture, PlaySound(id, channel, ..., volume),
--   EventRegistry "EditMode.Enter" / "EditMode.Exit" for moving the reminder.

local _, ns = ...

local Module = {}
ns.BuffReminder = Module

local DEFAULT_LEFT_OFFSET = -100     -- default: left edge 100 px left of screen centre
local DEFAULT_TOP_OFFSET = 180       -- default: top edge 180 px above screen centre
local PADDING_LEFT = 12              -- text inset from the left edge of the reminder
local FADE_WIDTH = 40                -- background fades out over this width on the right
local SOUND_COOLDOWN = 3             -- seconds between alert sounds
local PREVIEW_COOLDOWN = 0.3         -- seconds between previews while dragging sliders
local ICON_FORMAT = "|T%s:0:0:0:0:64:64:5:59:5:59|t "
local PREVIEW_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local INVSLOT_MAIN = INVSLOT_MAINHAND or 16
local INVSLOT_OFF = INVSLOT_OFFHAND or 17
local ENCHANT_PERMANENT = (Enum and Enum.ItemEnchantType and Enum.ItemEnchantType.Permanent) or 1
local ITEM_CLASS_WEAPON = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2

local db -- AlphaUtilsV2DB.buffReminder

-- API wrappers: prefer the current namespaced API, fall back to older globals.
local function GetSpellName(spellID)
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(spellID)
	end
	return GetSpellInfo and (GetSpellInfo(spellID))
end

local function GetSpellIcon(spellID)
	if C_Spell and C_Spell.GetSpellTexture then
		return (C_Spell.GetSpellTexture(spellID))
	end
	return GetSpellTexture and GetSpellTexture(spellID)
end

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- Catalog ----------------------------------------------------------------------
-- BuffData.lua is resolved once into entries for this character: class filter
-- applied, localized names and icons looked up, unknown spells dropped.

local entries = {}     -- in catalog order
local entryByKey = {}
local catalogResolved = false
local playerClass

local function ToSet(list)
	local set = {}
	for _, value in ipairs(list) do
		set[value] = true
	end
	return set
end

local function ResolveCatalog()
	if catalogResolved then
		return
	end
	catalogResolved = true
	playerClass = select(2, UnitClass("player"))

	for _, def in ipairs(ns.BuffCatalog) do
		if not def.classes or def.classes[playerClass] then
			local entry = {
				key = def.key, group = def.group, kind = def.kind or "aura",
				label = def.label, icon = def.icon, note = def.note,
				known = def.known, castBy = def.castBy, subgroup = def.subgroup, spellID = def.spell,
			}
			if entry.kind == "aura" then
				entry.ids, entry.names, entry.displayNames = {}, {}, {}
				for _, spellID in ipairs(def.spells) do
					local name = GetSpellName(spellID)
					if name then
						entry.ids[spellID] = true
						if not entry.names[name] then
							entry.names[name] = true
							entry.displayNames[#entry.displayNames + 1] = name
						end
						entry.label = entry.label or name
						entry.icon = entry.icon or GetSpellIcon(spellID)
					end
				end
				if def.exactId then
					entry.names = nil -- match by spell ID only
				end
				entry.available = next(entry.ids) ~= nil
			else
				entry.slot = def.slot
				entry.enchantIDs = def.enchantIDs and ToSet(def.enchantIDs)
				if def.spell then
					entry.label = entry.label or GetSpellName(def.spell)
					entry.icon = entry.icon or GetSpellIcon(def.spell)
				end
				entry.available = entry.label ~= nil
			end
			if entry.available then
				entries[#entries + 1] = entry
				entryByKey[entry.key] = entry
			end
		end
	end
end

function Module:GetEntries()
	ResolveCatalog()
	return entries
end

local function IsTracked(entry)
	return db.tracked[entry.key] == true
end

local function HasTracked()
	for _, entry in ipairs(entries) do
		if IsTracked(entry) then
			return true
		end
	end
	return false
end

local function TracksWeapons()
	for _, entry in ipairs(entries) do
		if entry.kind == "weapon" and IsTracked(entry) then
			return true
		end
	end
	return false
end

-- Availability ---------------------------------------------------------------------
-- A ticked buff is only tracked while someone can give it (see BuffData.lua):
--   known  - you know one of its spells (your spellbook, so level and talents count)
--   castBy - you can cast it, or an online group member of that class and level is in
--            your party/raid (in your own subgroup for subgroup buffs)
-- Both are cached and rebuilt only when the group or your spells change.

local knownCache = {}     -- [entry key] = true/false
local knownDirty = true
local groupClasses = {}   -- [class token] = { any = best level, sub = best level in my subgroup }
local rosterDirty = true
local rosterUnknown = false -- group details were hidden by an addon restriction

local function KnowsSpell(spellID)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		return C_SpellBook.IsSpellKnown(spellID)
	end
	if IsPlayerSpell then
		return IsPlayerSpell(spellID)
	end
	return true
end

local function KnowsEntrySpell(entry)
	if knownDirty then
		wipe(knownCache)
		knownDirty = false
	end
	local known = knownCache[entry.key]
	if known == nil then
		known = false
		if entry.ids then
			for spellID in pairs(entry.ids) do
				if KnowsSpell(spellID) then
					known = true
					break
				end
			end
		elseif entry.spellID then
			known = KnowsSpell(entry.spellID)
		end
		knownCache[entry.key] = known and true or false
	end
	return known
end

local function RebuildRoster()
	rosterDirty = false
	rosterUnknown = false
	wipe(groupClasses)

	local function Add(unit, inMySubgroup)
		if not UnitExists(unit) or ns.IsPlayerUnit(unit) or not UnitIsConnected(unit) then
			return
		end
		local _, class = UnitClass(unit)
		local level = UnitLevel(unit)
		if ns.IsSecret(class) or ns.IsSecret(level) or not class then
			rosterUnknown = true
			return
		end
		if not level or level <= 0 then
			level = 999 -- level hidden ("??"): far above you, so high enough for anything
		end
		local info = groupClasses[class]
		if not info then
			info = { any = 0, sub = 0 }
			groupClasses[class] = info
		end
		info.any = math.max(info.any, level)
		if inMySubgroup then
			info.sub = math.max(info.sub, level)
		end
	end

	if IsInRaid() then
		local count = GetNumGroupMembers()
		local mySubgroup
		for i = 1, count do
			if ns.IsPlayerUnit("raid" .. i) then
				mySubgroup = select(3, GetRaidRosterInfo(i))
				break
			end
		end
		if not mySubgroup then
			rosterUnknown = true -- the game is hiding which raid member is you
		end
		for i = 1, count do
			local subgroup = select(3, GetRaidRosterInfo(i))
			Add("raid" .. i, subgroup ~= nil and subgroup == mySubgroup)
		end
	elseif IsInGroup() then
		for i = 1, GetNumSubgroupMembers() do
			Add("party" .. i, true)
		end
	end
end

local function IsEntryAvailable(entry)
	if entry.known then
		return KnowsEntrySpell(entry)
	end
	if not entry.castBy then
		return true -- food, flasks, sleeping bag, weapon enchants, world buffs
	end
	if entry.castBy[playerClass] and KnowsEntrySpell(entry) then
		return true -- you can cast it yourself
	end
	if rosterDirty then
		RebuildRoster()
	end
	if rosterUnknown then
		return true -- can't see the group right now: don't hide reminders
	end
	for class, minLevel in pairs(entry.castBy) do
		local info = groupClasses[class]
		if info and (entry.subgroup and info.sub or info.any) >= minLevel then
			return true
		end
	end
	return false
end

-- Text for the Tracked Buffs menu tooltips.
function Module:GetAvailabilityText(entry)
	if entry.known then
		return "Tracked once you know this spell."
	end
	if not entry.castBy then
		return nil
	end
	local names = {}
	for class in pairs(entry.castBy) do
		names[#names + 1] = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
	end
	local who = table.concat(names, " or ")
	if entry.subgroup then
		return string.format("Only tracked while a %s is in your party (your own group in a raid), or if you can cast it yourself.", who)
	end
	return string.format("Only tracked while a %s is in your party or raid, or if you can cast it yourself.", who)
end

-- Reading buff state -------------------------------------------------------------
-- Expiration times use GetTime(); 0 means "does not expire".

local auraExpirationById, auraExpirationByName = {}, {}
local weaponEnchants = { MAIN = {}, OFF = {} } -- [enchantID] = expiration

-- Of two expiration times, the one that lasts longer (nil = absent).
local function Longer(a, b)
	if not a then
		return b
	end
	if a == 0 or b == 0 then
		return 0
	end
	return math.max(a, b)
end

local function RecordAura(spellId, name, expirationTime)
	expirationTime = expirationTime or 0
	if spellId then
		auraExpirationById[spellId] = Longer(auraExpirationById[spellId], expirationTime)
	end
	if name then
		auraExpirationByName[name] = Longer(auraExpirationByName[name], expirationTime)
	end
end

-- In combat (and boss fights and PvP matches) the game does not let addons read
-- buffs. Depending on the call it either hands back "secret" values, which may not be
-- compared, or raises a Lua error: C_UnitAuras.GetAuraDataByIndex is marked
-- RequiresUnitAuraAccess, whose failure mode is "Error". So ask first, and guard the
-- call as well. While buffs can't be read, the reminder keeps showing its last state.
local IsSecret = ns.IsSecret

local function AreAurasHidden()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		return C_Secrets.ShouldAurasBeSecret()
	end
	return false
end

-- Returns false if buffs can't be read right now.
local function ScanAuras()
	if AreAurasHidden() then
		return false
	end
	wipe(auraExpirationById)
	wipe(auraExpirationByName)
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 255 do
			local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
			if not ok or IsSecret(aura) then
				return false
			end
			if not aura then
				break
			end
			if IsSecret(aura.spellId) or IsSecret(aura.name) or IsSecret(aura.expirationTime) then
				return false
			end
			RecordAura(aura.spellId, aura.name, aura.expirationTime)
		end
	elseif UnitBuff then
		for i = 1, 255 do
			local name, _, _, _, _, expirationTime, _, _, _, spellId = UnitBuff("player", i)
			if not name then
				break
			end
			RecordAura(spellId, name, expirationTime)
		end
	end
	return true
end

local function AddWeaponEnchant(slotKey, enchantID, timeLeftMs, now)
	local expiration = (timeLeftMs and timeLeftMs > 0) and (now + timeLeftMs / 1000) or 0
	enchantID = enchantID or 0
	weaponEnchants[slotKey][enchantID] = Longer(weaponEnchants[slotKey][enchantID], expiration)
end

local function ScanWeaponSlot(slotKey, weaponSlot, now)
	local enchants = C_Item.GetWeaponEnchantInfo(weaponSlot)
	if type(enchants) ~= "table" then
		return
	end
	for _, enchant in pairs(enchants) do
		if enchant.hasEnchant and enchant.enchantType ~= ENCHANT_PERMANENT then
			AddWeaponEnchant(slotKey, enchant.enchantID, enchant.timeLeft, now) -- timeLeft is in ms
		end
	end
end

local function ScanWeapons()
	wipe(weaponEnchants.MAIN)
	wipe(weaponEnchants.OFF)
	local now = GetTime()
	if C_Item and C_Item.GetWeaponEnchantInfo and Enum and Enum.WeaponSlot then
		ScanWeaponSlot("MAIN", Enum.WeaponSlot.MainHand, now)
		ScanWeaponSlot("OFF", Enum.WeaponSlot.OffHand, now)
	elseif GetWeaponEnchantInfo then
		local hasMain, mainMs, _, mainID, hasOff, offMs, _, offID = GetWeaponEnchantInfo()
		if hasMain then
			AddWeaponEnchant("MAIN", mainID, mainMs, now)
		end
		if hasOff then
			AddWeaponEnchant("OFF", offID, offMs, now)
		end
	end
end

-- True if the slot holds an actual weapon (not empty, a shield or an off-hand item).
local function HasWeapon(invSlot)
	local itemID = GetInventoryItemID("player", invSlot)
	if not itemID then
		return false
	end
	if not GetItemInfoInstant then
		return true
	end
	local classID = select(6, GetItemInfoInstant(itemID))
	return classID == ITEM_CLASS_WEAPON
end

-- Returns applies, expiration. applies = false means "not relevant right now" (for
-- example no off-hand weapon). expiration = nil means the buff is missing.
local function EvaluateEntry(entry)
	if entry.kind == "aura" then
		local best
		for spellID in pairs(entry.ids) do
			local expiration = auraExpirationById[spellID]
			if expiration then
				best = Longer(best, expiration)
			end
		end
		if entry.names then
			for name in pairs(entry.names) do
				local expiration = auraExpirationByName[name]
				if expiration then
					best = Longer(best, expiration)
				end
			end
		end
		return true, best
	end

	if entry.slot == "OFF" then
		if not HasWeapon(INVSLOT_OFF) then
			return false
		end
	elseif not HasWeapon(INVSLOT_MAIN) then
		return false
	end
	local best
	for slotKey, enchantsInSlot in pairs(weaponEnchants) do
		if entry.slot == "ANY" or entry.slot == slotKey then
			for enchantID, expiration in pairs(enchantsInSlot) do
				if not entry.enchantIDs or entry.enchantIDs[enchantID] then
					best = Longer(best, expiration)
				end
			end
		end
	end
	return true, best
end

local function GetEntryIcon(entry)
	if entry.kind == "weapon" and not entry.enchantIDs then
		local invSlot = entry.slot == "OFF" and INVSLOT_OFF or INVSLOT_MAIN
		return GetInventoryItemTexture("player", invSlot) or entry.icon
	end
	return entry.icon
end

-- Display --------------------------------------------------------------------------

local display, mover
local fadeIn, fadeOut, pulse
local moveMode = false
local shownStates = {}    -- [key] = "missing" / "expiring", as last shown on screen
local lastSoundTime, lastPreviewTime = 0, 0

-- The saved position is the reminder's top-left corner in UIParent units. The text
-- is left-aligned, so anchoring that corner keeps the icons in the same place when
-- the list gets longer or shorter, and when the size changes.
local function ApplyScaleAndPosition()
	local scale = (db.scale or 100) / 100
	display:SetScale(scale)
	display:ClearAllPoints()
	local pos = db.position
	if pos and pos.x and pos.y and pos.anchor ~= "TOPLEFT" then
		-- Position saved by version 1.1 (top-centre point): convert it once.
		pos = { anchor = "TOPLEFT", x = pos.x - display:GetWidth() * scale / 2, y = pos.y }
		db.position = pos
	end
	if pos and pos.x and pos.y then
		display:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x / scale, pos.y / scale)
	else
		display:SetPoint("TOPLEFT", UIParent, "CENTER", DEFAULT_LEFT_OFFSET / scale, DEFAULT_TOP_OFFSET / scale)
	end
end

local function SavePosition()
	local scale = display:GetScale()
	local left, top = display:GetLeft(), display:GetTop()
	if left and top then
		db.position = { anchor = "TOPLEFT", x = left * scale, y = top * scale }
	end
	ApplyScaleAndPosition()
end

local function CreateEdge(parent, layer, r, g, b, a, point1, x1, y1, point2, x2, y2)
	local tex = parent:CreateTexture(nil, layer)
	tex:SetColorTexture(r, g, b, a)
	tex:SetPoint("TOPLEFT", parent, point1, x1, y1)
	tex:SetPoint("BOTTOMRIGHT", parent, point2, x2, y2)
	return tex
end

local function CreateDisplay()
	display = CreateFrame("Frame", nil, UIParent)
	display:SetSize(160, 40)
	display:SetFrameStrata("MEDIUM")
	display:SetClampedToScreen(true)
	display:SetMovable(true)
	display:EnableMouse(false) -- never blocks clicks; only the Edit Mode overlay does
	display:Hide()

	-- Soft background: a short fade-in on the left, solid behind the text, and a
	-- longer fade-out on the right.
	local BG_ALPHA = 0.5
	local fadeLeft = display:CreateTexture(nil, "BACKGROUND")
	fadeLeft:SetPoint("TOPLEFT")
	fadeLeft:SetPoint("BOTTOMLEFT")
	fadeLeft:SetWidth(PADDING_LEFT / 2)
	fadeLeft:SetColorTexture(1, 1, 1, 1)
	fadeLeft:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, BG_ALPHA))
	local fadeRight = display:CreateTexture(nil, "BACKGROUND")
	fadeRight:SetPoint("TOPRIGHT")
	fadeRight:SetPoint("BOTTOMRIGHT")
	fadeRight:SetWidth(FADE_WIDTH)
	fadeRight:SetColorTexture(1, 1, 1, 1)
	fadeRight:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, BG_ALPHA), CreateColor(0, 0, 0, 0))
	local solid = display:CreateTexture(nil, "BACKGROUND")
	solid:SetPoint("TOPLEFT", fadeLeft, "TOPRIGHT")
	solid:SetPoint("BOTTOMRIGHT", fadeRight, "BOTTOMLEFT")
	solid:SetColorTexture(0, 0, 0, BG_ALPHA)

	-- Left-aligned header and list, so every icon starts at the same x position.
	display.header = display:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	display.header:SetPoint("TOPLEFT", PADDING_LEFT, -7)
	display.header:SetJustifyH("LEFT")

	display.text = display:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	display.text:SetPoint("TOPLEFT", display.header, "BOTTOMLEFT", 0, -5)
	display.text:SetJustifyH("LEFT")
	display.text:SetSpacing(4)

	fadeIn = display:CreateAnimationGroup()
	local fadeInAlpha = fadeIn:CreateAnimation("Alpha")
	fadeInAlpha:SetFromAlpha(0)
	fadeInAlpha:SetToAlpha(1)
	fadeInAlpha:SetDuration(0.25)
	fadeIn:SetToFinalAlpha(true)

	fadeOut = display:CreateAnimationGroup()
	local fadeOutAlpha = fadeOut:CreateAnimation("Alpha")
	fadeOutAlpha:SetFromAlpha(1)
	fadeOutAlpha:SetToAlpha(0)
	fadeOutAlpha:SetDuration(0.4)
	fadeOut:SetToFinalAlpha(true)
	fadeOut:SetScript("OnFinished", function()
		display:Hide()
		display:SetAlpha(1)
	end)

	-- Two gentle blinks when something new needs attention.
	pulse = display.text:CreateAnimationGroup()
	for i = 1, 4 do
		local blink = pulse:CreateAnimation("Alpha")
		blink:SetOrder(i)
		blink:SetDuration(0.18)
		blink:SetFromAlpha(i % 2 == 1 and 1 or 0.3)
		blink:SetToAlpha(i % 2 == 1 and 0.3 or 1)
	end

	ApplyScaleAndPosition()
end

-- Edit Mode selection box ------------------------------------------------------------
-- Same nine-slice layout and texture kits as Blizzard's own Edit Mode selection
-- frames (EditModeSystemSelectionLayout in Blizzard_EditMode/Shared/
-- EditModeSystemTemplates.lua): blue while Edit Mode is open, gold when selected.
local SELECTION_LAYOUT = {
	["TopRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
	["TopLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
	["BottomLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
	["BottomRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
	["TopEdge"] = { atlas = "_%s-NineSlice-EdgeTop" },
	["BottomEdge"] = { atlas = "_%s-NineSlice-EdgeBottom" },
	["LeftEdge"] = { atlas = "!%s-NineSlice-EdgeLeft" },
	["RightEdge"] = { atlas = "!%s-NineSlice-EdgeRight" },
	["Center"] = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
local HIGHLIGHT_KIT = "editmode-actionbar-highlight"
local SELECTED_KIT = "editmode-actionbar-selected"

local function SetMoverLook(selected)
	if mover.useNineSlice then
		NineSliceUtil.ApplyLayout(mover, SELECTION_LAYOUT, selected and SELECTED_KIT or HIGHLIGHT_KIT)
	else
		-- Plain fallback if the Edit Mode art is ever unavailable.
		local r, g, b = 0.35, 0.7, 1
		if selected then
			r, g, b = 1, 0.82, 0.25
		end
		mover.fill:SetColorTexture(r, g, b, 0.22)
		for _, edge in ipairs(mover.edges) do
			edge:SetColorTexture(r, g, b, 0.9)
		end
	end
end

local function CreateMover()
	local useNineSlice = NineSliceUtil and NineSliceUtil.ApplyLayout and C_Texture and C_Texture.GetAtlasInfo
		and C_Texture.GetAtlasInfo(HIGHLIGHT_KIT .. "-NineSlice-Corner") and true or false
	mover = CreateFrame("Frame", nil, display, useNineSlice and "NineSliceCodeTemplate" or nil)
	mover.useNineSlice = useNineSlice
	mover:SetAllPoints(display)
	mover:SetFrameLevel(display:GetFrameLevel() + 10)
	mover:EnableMouse(true)
	mover:RegisterForDrag("LeftButton")

	if not useNineSlice then
		mover.fill = mover:CreateTexture(nil, "BACKGROUND")
		mover.fill:SetAllPoints()
		mover.edges = {
			CreateEdge(mover, "BORDER", 1, 1, 1, 1, "TOPLEFT", 0, 0, "TOPRIGHT", 0, -1),
			CreateEdge(mover, "BORDER", 1, 1, 1, 1, "BOTTOMLEFT", 0, 1, "BOTTOMRIGHT", 0, 0),
			CreateEdge(mover, "BORDER", 1, 1, 1, 1, "TOPLEFT", 0, 0, "BOTTOMLEFT", 1, 0),
			CreateEdge(mover, "BORDER", 1, 1, 1, 1, "TOPRIGHT", -1, 0, "BOTTOMRIGHT", 0, 0),
		}
	end
	SetMoverLook(false)

	mover.label = mover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	mover.label:SetPoint("BOTTOM", mover, "TOP", 0, 10)

	-- Click (or start dragging) to select it and show its options, like Edit Mode.
	mover:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			Module:SelectForEditing()
		end
	end)
	mover:SetScript("OnDragStart", function()
		display:StartMoving()
	end)
	mover:SetScript("OnDragStop", function()
		display:StopMovingOrSizing()
		SavePosition()
	end)
	mover:Hide()
end

local function ResizeDisplay()
	local contentWidth = math.max(display.header:GetStringWidth(), display.text:GetStringWidth(), 100)
	local height = display.header:GetStringHeight() + display.text:GetStringHeight() + 19
	display:SetSize(PADDING_LEFT + contentWidth + FADE_WIDTH, height)
end

local function ShowDisplay(animate)
	if fadeOut:IsPlaying() then
		fadeOut:Stop()
	end
	if not display:IsShown() then
		display:SetAlpha(animate and 0 or 1)
		display:Show()
		if animate then
			fadeIn:Play()
		end
	elseif not fadeIn:IsPlaying() then
		display:SetAlpha(1)
	end
end

local function HideDisplay()
	if display:IsShown() and not fadeOut:IsPlaying() then
		fadeIn:Stop()
		fadeOut:Play()
	end
end

local function FormatRemaining(seconds)
	seconds = math.max(0, math.floor(seconds + 0.5))
	if seconds >= 60 then
		return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
	end
	return string.format("%ds", seconds)
end

local function Render(items, header)
	local lines = {}
	local anyMissing = false
	for i, item in ipairs(items) do
		local icon = ""
		local texture = db.showIcons and (item.icon or GetEntryIcon(item.entry))
		if texture then
			icon = ICON_FORMAT:format(texture)
		end
		if item.state == "expiring" then
			lines[i] = string.format("%s|cffffc266%s  %s|r", icon, item.label or item.entry.label, FormatRemaining(item.remaining))
		else
			anyMissing = true
			lines[i] = icon .. (item.label or item.entry.label)
		end
	end
	display.header:SetText(header or (anyMissing and "Missing buffs" or "Buffs expiring soon"))
	display.text:SetText(table.concat(lines, "\n"))
	ResizeDisplay()
end

-- While moving: show what's missing, or sample lines so there is something to drag.
local function RenderPreview(items)
	if #items == 0 then
		for _, entry in ipairs(entries) do
			if IsTracked(entry) then
				items[#items + 1] = { entry = entry, state = "missing" }
				if #items == 3 then
					break
				end
			end
		end
	end
	if #items == 0 then
		items[1] = { label = "Example buff", icon = PREVIEW_ICON, state = "missing" }
	end
	Render(items, "Missing buffs")
	ShowDisplay(false)
end

-- Sound ----------------------------------------------------------------------------

local function PlayAlertSound()
	local key = db.sound
	if ns.CustomSounds and ns.CustomSounds:IsCustomKey(key) then
		-- Your own file (Custom Sounds page): Master channel, no volume control.
		ns.CustomSounds:PlayKey(key)
		return
	end
	local soundKitID = key ~= "NONE" and SOUNDKIT and SOUNDKIT[key]
	if soundKitID then
		-- PlaySound(soundKitID, channel, forceNoDuplicates, runFinishCallback,
		--           overridePriority, volumeOverride). Volume is a 0-1 scalar.
		PlaySound(soundKitID, "Master", false, false, nil, (db.volume or 80) / 100)
	end
end

local function PlayAlert()
	local now = GetTime()
	if now - lastSoundTime >= SOUND_COOLDOWN then
		lastSoundTime = now
		PlayAlertSound()
	end
end

-- Used by the settings page when the sound or volume changes.
function Module:PreviewSound()
	local now = GetTime()
	if now - lastPreviewTime >= PREVIEW_COOLDOWN then
		lastPreviewTime = now
		PlayAlertSound()
	end
end

-- Evaluation -------------------------------------------------------------------

local QUIET_AFTER_LOADING = 5 -- seconds without alert sounds after login / zoning
local HIDDEN_RECHECK = 2      -- seconds between looks while buffs are hidden outside combat

local inCombat = false
local checkTimer
local refreshQueued, queuedSilent = false, true
local quietUntil = 0

local function ShouldShow()
	if UnitIsDeadOrGhost("player") then
		return false
	end
	if db.hideInCombat and inCombat then
		return false
	end
	if db.hideWhenResting and IsResting() then
		return false
	end
	return true
end

local function ScheduleCheck(delay)
	if checkTimer then
		checkTimer:Cancel()
		checkTimer = nil
	end
	if delay then
		checkTimer = C_Timer.NewTimer(math.max(delay, 0.1), function()
			checkTimer = nil
			Module:Refresh()
		end)
	end
end

local function Evaluate(silent)
	local missing, expiring = {}, {}
	local nextCheck

	if db.enabled and HasTracked() then
		if not ScanAuras() then
			-- Buffs can't be read right now: keep the current display. Leaving combat
			-- and ADDON_RESTRICTION_STATE_CHANGED both look again. Outside combat a
			-- timer does too, in case buffs open up later than those events.
			if InCombatLockdown() then
				ScheduleCheck(nil)
			else
				ScheduleCheck(HIDDEN_RECHECK)
			end
			return
		end
		if TracksWeapons() then
			ScanWeapons()
		end
		local now, warn = GetTime(), db.expiryWarning or 0
		for _, entry in ipairs(entries) do
			if IsTracked(entry) and IsEntryAvailable(entry) then
				local applies, expiration = EvaluateEntry(entry)
				if applies then
					if not expiration then
						missing[#missing + 1] = { entry = entry, state = "missing" }
					elseif expiration > 0 then
						local remaining = expiration - now
						if warn > 0 and remaining <= warn then
							expiring[#expiring + 1] = { entry = entry, state = "expiring", remaining = remaining }
							nextCheck = math.min(nextCheck or 1, 1) -- countdown tick
						elseif warn > 0 then
							nextCheck = math.min(nextCheck or math.huge, remaining - warn)
						end
						if entry.kind == "weapon" then
							-- enchant expiry is re-checked in case no event fires for it
							nextCheck = math.min(nextCheck or math.huge, remaining + 0.5)
						end
					end
				end
			end
		end
	end
	ScheduleCheck(nextCheck)

	-- Missing buffs first, then the ones about to expire.
	local items = missing
	for _, item in ipairs(expiring) do
		items[#items + 1] = item
	end

	if moveMode then
		RenderPreview(items)
		return
	end

	if #items == 0 then
		wipe(shownStates) -- all good: the next drop counts as new again
		HideDisplay()
		return
	end
	if not ShouldShow() then
		HideDisplay() -- keep shownStates, so whatever changed alerts once visible again
		return
	end

	local isNew = false
	local newStates = {}
	for _, item in ipairs(items) do
		newStates[item.entry.key] = item.state
		if shownStates[item.entry.key] ~= item.state then
			isNew = true
		end
	end
	shownStates = newStates

	Render(items)
	ShowDisplay(true)
	if isNew and not silent and GetTime() >= quietUntil then
		pulse:Restart()
		PlayAlert()
	end
end

-- Ask for a re-check. Several requests in the same frame are merged into one.
-- silent = true: don't play a sound for this update (login, zoning, settings).
function Module:Refresh(silent)
	if not display then
		return
	end
	queuedSilent = queuedSilent and (silent and true or false)
	if refreshQueued then
		return
	end
	refreshQueued = true
	C_Timer.After(0, function()
		refreshQueued = false
		local isSilent = queuedSilent
		queuedSilent = true
		Evaluate(isSilent)
	end)
end

-- Events ----------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")

local function IsEventValid(event)
	if C_EventUtils and C_EventUtils.IsEventValid then
		return C_EventUtils.IsEventValid(event)
	end
	return false
end

-- Only listen to what the current settings need.
local function UpdateEventRegistration()
	eventFrame:UnregisterAllEvents()
	if not (db.enabled and HasTracked()) then
		return
	end
	eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
	eventFrame:RegisterUnitEvent("UNIT_AURA", "player")
	eventFrame:RegisterEvent("PLAYER_DEAD")
	eventFrame:RegisterEvent("PLAYER_ALIVE")
	eventFrame:RegisterEvent("PLAYER_UNGHOST")
	eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	if IsEventValid("ADDON_RESTRICTION_STATE_CHANGED") then
		eventFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
	end
	if TracksWeapons() then
		eventFrame:RegisterEvent("WEAPON_ENCHANT_CHANGED")
		eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
		eventFrame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
	end
	if db.hideWhenResting then
		eventFrame:RegisterEvent("PLAYER_UPDATE_RESTING")
	end
	-- Availability: who is in the group, their levels, and your own spells.
	eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
	eventFrame:RegisterEvent("UNIT_CONNECTION")
	eventFrame:RegisterEvent("UNIT_LEVEL")
	eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
	eventFrame:RegisterEvent("SPELLS_CHANGED")
end

-- Events that only change who can give a buff refresh silently: the list updates,
-- but someone joining or leaving the group doesn't set off the alert sound.
local AVAILABILITY_EVENTS = {
	GROUP_ROSTER_UPDATE = "roster", UNIT_CONNECTION = "roster", UNIT_LEVEL = "roster",
	PLAYER_LEVEL_UP = "spells", SPELLS_CHANGED = "spells",
}

eventFrame:SetScript("OnEvent", function(_, event, unit)
	local availability = AVAILABILITY_EVENTS[event]
	if availability then
		if event == "UNIT_LEVEL" and not (type(unit) == "string" and (unit:find("^party") or unit:find("^raid"))) then
			return -- some other unit (target, nameplate) changed level
		end
		if availability == "spells" then
			knownDirty = true
		end
		rosterDirty = true
		Module:Refresh(true)
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		inCombat = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Auras are re-sent while loading; don't treat that as buffs dropping.
		quietUntil = GetTime() + QUIET_AFTER_LOADING
		rosterDirty = true
		knownDirty = true
	end
	Module:Refresh(event == "PLAYER_ENTERING_WORLD")
end)

-- Edit Mode options dialog -------------------------------------------------------------
-- Clicking the reminder while it is unlocked selects it and opens a small dialog in
-- the style of Blizzard's EditModeSystemSettingsDialog (same border template, title
-- font, close button and slider widget).

local dialog
local isSelected = false
local SIZE_MIN, SIZE_MAX, SIZE_STEP = 50, 200, 10

local function PercentLabel(value)
	return string.format("%d%%", math.floor(value + 0.5))
end

-- Change an option through its Settings object when there is one, so the Settings
-- panel shows the same value; otherwise write it directly.
local function SetOption(key, value)
	local setting = ns.BuffReminderSettings and ns.BuffReminderSettings:GetSetting(key)
	if setting then
		setting:SetValue(value) -- fires OnSettingsChanged through the setting's callback
	else
		db[key] = value
		Module:OnSettingsChanged()
	end
end

local function SyncDialog()
	if not (dialog and dialog:IsShown()) then
		return
	end
	dialog.updating = true
	dialog.sizeSlider:SetValue(db.scale or 100)
	dialog.iconsCheck:SetChecked(db.showIcons and true or false)
	dialog.updating = false
end

local function CreateDialog()
	dialog = CreateFrame("Frame", nil, UIParent)
	dialog:SetSize(330, 196)
	dialog:SetFrameStrata("DIALOG")
	dialog:SetFrameLevel(200)
	dialog:SetClampedToScreen(true)
	dialog:SetMovable(true)
	dialog:EnableMouse(true)
	dialog:RegisterForDrag("LeftButton")
	dialog:SetScript("OnDragStart", dialog.StartMoving)
	dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
	dialog:Hide()

	local border = CreateFrame("Frame", nil, dialog, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	local title = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", 0, -15)
	title:SetText("Buff Reminder")

	local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT")
	close:SetScript("OnClick", function()
		Module:ClearEditSelection()
	end)

	-- Size: label + slider with steppers, laid out like Edit Mode's setting sliders.
	local sizeRow = CreateFrame("Frame", nil, dialog)
	sizeRow:SetSize(300, 32)
	sizeRow:SetPoint("TOP", title, "BOTTOM", 0, -12)
	local sizeLabel = sizeRow:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	sizeLabel:SetSize(90, 32)
	sizeLabel:SetPoint("LEFT")
	sizeLabel:SetJustifyH("LEFT")
	sizeLabel:SetText("Size")
	local slider = CreateFrame("Frame", nil, sizeRow, "MinimalSliderWithSteppersTemplate")
	slider:SetSize(200, 32)
	slider:SetPoint("LEFT", sizeLabel, "RIGHT", 5, 0)
	slider:Init(db.scale or 100, SIZE_MIN, SIZE_MAX, (SIZE_MAX - SIZE_MIN) / SIZE_STEP,
		{ [MinimalSliderWithSteppersMixin.Label.Right] = PercentLabel })
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		if not dialog.updating then
			SetOption("scale", math.floor(value + 0.5))
		end
	end, dialog)
	dialog.sizeSlider = slider

	-- Show buff icons.
	local iconsCheck = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
	iconsCheck:SetPoint("TOPLEFT", sizeRow, "BOTTOMLEFT", -4, -2)
	iconsCheck.Text:SetFontObject("GameFontHighlightMedium")
	iconsCheck.Text:SetText("Show buff icons")
	iconsCheck:SetScript("OnClick", function(self)
		SetOption("showIcons", self:GetChecked() and true or false)
	end)
	dialog.iconsCheck = iconsCheck

	local hint = dialog:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", iconsCheck, "BOTTOMLEFT", 4, -4)
	hint:SetText("Drag the highlighted box to move the reminder.")

	local reset = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	reset:SetSize(140, 22)
	reset:SetPoint("BOTTOMLEFT", 20, 18)
	reset:SetText("Reset position")
	reset:SetScript("OnClick", function()
		Module:ResetPosition()
	end)

	local more = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	more:SetSize(140, 22)
	more:SetPoint("BOTTOMRIGHT", -20, 18)
	more:SetText("More options")
	more:SetScript("OnClick", function()
		if ns.BuffReminderSettings then
			ns.BuffReminderSettings:OpenOptions()
		end
	end)
end

-- Open the dialog beside the reminder (right side if there is room, else left). It
-- is placed once, so it doesn't move while the size slider changes the reminder.
local function PlaceDialog()
	local ratio = display:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local left, right, top = display:GetLeft(), display:GetRight(), display:GetTop()
	dialog:ClearAllPoints()
	if not (left and right and top) then
		dialog:SetPoint("CENTER", UIParent, "CENTER")
		return
	end
	left, right, top = left * ratio, right * ratio, top * ratio
	if right + 24 + dialog:GetWidth() <= UIParent:GetWidth() then
		dialog:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right + 24, top)
	else
		dialog:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - 24, top)
	end
end

function Module:SelectForEditing()
	if not mover then
		return
	end
	if not isSelected then
		isSelected = true
		SetMoverLook(true)
		-- Deselect whichever Blizzard Edit Mode frame was selected (and close its
		-- dialog), as clicking another frame in Edit Mode does. Blizzard routes this
		-- call through a secure delegate, so calling it from an addon is safe.
		if EditModeManagerFrame and EditModeManagerFrame:IsShown() and EditModeManagerFrame.ClearSelectedSystem then
			EditModeManagerFrame:ClearSelectedSystem()
		end
	end
	if not dialog then
		CreateDialog()
	end
	if not dialog:IsShown() then
		PlaceDialog()
		dialog:Show()
	end
	SyncDialog()
end

function Module:ClearEditSelection()
	isSelected = false
	if mover then
		SetMoverLook(false)
	end
	if dialog then
		dialog:Hide()
	end
end

-- Called by the settings page whenever a reminder option or tracked buff changes.
function Module:OnSettingsChanged()
	if not display then
		return
	end
	inCombat = InCombatLockdown() or UnitAffectingCombat("player") or false
	UpdateEventRegistration()
	ApplyScaleAndPosition()
	SyncDialog()
	self:Refresh(true)
end

-- Moving (Edit Mode and /alphautils move) ---------------------------------------------

function Module:SetMoveMode(enabled, fromEditMode)
	if not display then
		return
	end
	moveMode = enabled and true or false
	if moveMode then
		if not mover then
			CreateMover()
		end
		mover.label:SetText(fromEditMode and "Buff Reminder"
			or "Buff Reminder - click for options, drag to move, /alphautils move to lock")
		mover:Show()
	else
		self:ClearEditSelection()
		if mover then
			mover:Hide()
		end
	end
	self:Refresh(true)
end

function Module:ToggleMoveMode()
	self:SetMoveMode(not moveMode)
end

function Module:ResetPosition()
	db.position = nil
	if display then
		ApplyScaleAndPosition()
	end
end

-- Lifecycle -----------------------------------------------------------------------

function Module:OnInitialize(addonDB)
	db = addonDB.buffReminder
	ResolveCatalog()
end

function Module:OnEnable()
	CreateDisplay()
	inCombat = InCombatLockdown() or UnitAffectingCombat("player") or false
	quietUntil = GetTime() + QUIET_AFTER_LOADING

	-- Edit Mode: show a draggable overlay while Edit Mode is open. Blizzard fires
	-- these EventRegistry events from EditModeManagerFrameMixin:EnterEditMode/ExitEditMode.
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Enter", function()
			if db.enabled then
				Module:SetMoveMode(true, true)
			end
		end, Module)
		EventRegistry:RegisterCallback("EditMode.Exit", function()
			Module:SetMoveMode(false)
		end, Module)
	end
	-- Selecting one of Blizzard's Edit Mode frames deselects the reminder (post-hook
	-- only; Blizzard's function runs unchanged).
	if EditModeManagerFrame and EditModeManagerFrame.SelectSystem then
		hooksecurefunc(EditModeManagerFrame, "SelectSystem", function()
			if isSelected then
				Module:ClearEditSelection()
			end
		end)
	end

	UpdateEventRegistration()
	self:Refresh(true)
end

ns:RegisterModule(Module)
