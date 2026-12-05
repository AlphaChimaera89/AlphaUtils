-- AlphaUtils V2: QuestIcons.lua
-- Quest givers, turn-ins and objectives on the map window, if the addon Questie is installed.
--
-- Questie decides which quest icons exist and what they look like. This file only reads its
-- list while the game runs, and draws the same icons on the map window, near and far. Nothing
-- of Questie is copied into this addon. Pointing at an icon asks Questie to write its own
-- tooltip, so it says the same as on the zone map.
--
-- Questie also puts icons on the minimap. They would show twice in the map window, and come
-- and go with the minimap's reach. So while these icons show, Questie's are moved to a hidden
-- frame, with the function Questie's map library has for that.

local _, ns = ...

local Module = {}
ns.QuestIcons = Module

local MAX_PINS = 400               -- never draw more than this many at once
local MIN_SCALE = 0.06             -- pixels per yard: further out than this, none show
local REFRESH_SECONDS = 0.5        -- how often Questie's list is read while the window is open
local MIN_SIZE, MAX_SIZE = 10, 28  -- pixels
local GLOW_SIZE = 1.13             -- times the icon's size
local CLOSE_TOGETHER = 4           -- pixels: icons that overlap this much share a tooltip

-- What is drawn over what. The later ones are also kept first when there are too many.
local MANUAL, OBJECTIVE, AVAILABLE, COMPLETE = 1, 2, 3, 4

local questie                      -- { Map, Pins, Tooltip, Frame } once found

local function FindQuestie()
	if questie or not (QuestieLoader and QuestieLoader.ImportModule) then
		return questie
	end
	local ok, found = pcall(function()
		return {
			Map = QuestieLoader:ImportModule("QuestieMap"),
			Pins = QuestieLoader:ImportModule("HBDPins"),
			Tooltip = QuestieLoader:ImportModule("MapIconTooltip"),
			Frame = QuestieLoader:ImportModule("QuestieFrame"),
		}
	end)
	if ok and found.Map and type(found.Map.questIdFrames) == "table" then
		questie = found
	end
	return questie
end

function Module:IsOn()
	return ns.db.poi.quests and FindQuestie() ~= nil
end

-- Questie's icons on the minimap -------------------------------------------------------

local parking   -- the hidden frame
local isParked = false
local canPark = true -- false once Questie's library has refused

-- The icons Questie has put on the minimap: [frame] = anything. Nil without Questie.
function Module:GetMinimapPins()
	local found = FindQuestie()
	local pins = found and found.Pins and found.Pins.minimapPins
	return type(pins) == "table" and pins or nil
end

local function GetParking()
	if not parking then
		parking = CreateFrame("Frame")
		parking:SetSize(200, 200)
		parking:Hide()
		-- Questie's map library asks these of a minimap.
		function parking:GetZoom()
			return Minimap:GetZoom()
		end
		function parking:SetZoom() end
	end
	return parking
end

function Module:SetMinimapIconsParked(parked)
	local pins = questie and questie.Pins
	if not (pins and type(pins.SetMinimapObject) == "function") or isParked == parked then
		return
	end
	if parked then
		if not canPark or pins.Minimap ~= Minimap then
			return -- or another addon has already moved them
		end
		isParked = true
		if not pcall(pins.SetMinimapObject, pins, GetParking()) then
			canPark = false
			self:SetMinimapIconsParked(false)
		end
	else
		isParked = false
		if pins.Minimap == parking then
			pcall(pins.SetMinimapObject, pins, nil)
		end
	end
end

-- Reading Questie's list ------------------------------------------------------------------
-- An entry is one icon of Questie's world map: { icon, data, world, x, y, rank, spot }.
-- Questie uses its icon frames again for other things, so an entry only counts while the
-- frame still holds the same data.

local entries = {}                 -- [rank] = list of entries in the player's world
local known = {}                   -- [icon] = its entry
local listWorld                    -- the world the list is for
local nextRefresh = 0

-- One number for a place, so two icons on the same place can be told. Rounded to a yard.
function Module.GetSpot(x, y)
	return math.floor(x + 0.5) * 1000000 + math.floor(y + 0.5)
end

local function GetRank(icon)
	local kind = icon.data.Type
	if kind == "complete" then
		return COMPLETE
	elseif kind == "available" then
		return AVAILABLE
	elseif kind == "manual" then
		return MANUAL
	end
	return OBJECTIVE
end

local function Consider(icon, world, stillKnown)
	if type(icon) ~= "table" or icon.miniMapIcon ~= false or not icon.data or icon._needsUnload then
		return
	end
	local mapID, px, py = icon.UiMapID, icon.x, icon.y
	if type(mapID) ~= "number" or type(px) ~= "number" or type(py) ~= "number" or px <= 0 or py <= 0 then
		return
	end
	local entry = known[icon]
	if not (entry and entry.data == icon.data and entry.mapID == mapID and entry.px == px and entry.py == py) then
		local entryWorld, x, y = ns.World.MapToWorld(mapID, px / 100, py / 100)
		if not entryWorld then
			return
		end
		entry = {
			icon = icon, data = icon.data, mapID = mapID, px = px, py = py,
			world = entryWorld, x = x, y = y, spot = Module.GetSpot(x, y),
		}
	end
	stillKnown[icon] = entry
	if entry.world == world then
		table.insert(entries[GetRank(icon)], entry)
	end
end

local function ReadList(world)
	listWorld = world
	local stillKnown = {}
	for rank = MANUAL, COMPLETE do
		entries[rank] = {}
	end
	for _, names in pairs(questie.Map.questIdFrames) do
		for _, name in pairs(names) do
			Consider(_G[name], world, stillKnown)
		end
	end
	-- Notes and townsfolk that were switched on in Questie itself.
	for _, byID in pairs(questie.Map.manualFrames or {}) do
		for _, names in pairs(byID) do
			for _, name in pairs(names) do
				Consider(_G[name], world, stillKnown)
			end
		end
	end
	known = stillKnown
end

-- Drawing ---------------------------------------------------------------------------------

local pool

-- Questie's settings can hide an icon on the world map or on the minimap. It shows here
-- unless both are hidden.
local function GetTwin(entry)
	local twin = entry.icon.minimapTwin
	return twin and twin.data == entry.data and twin or nil
end

local function IsShownByQuestie(entry)
	local icon = entry.icon
	if icon.data ~= entry.data then
		return false
	end
	local twin = GetTwin(entry)
	return not icon.hidden or (twin ~= nil and not twin.hidden)
end

local function GetSize(entry)
	local source = GetTwin(entry) or entry.icon
	return math.max(MIN_SIZE, math.min(MAX_SIZE, source:GetWidth() or MIN_SIZE))
end

local function UpdateGlow(pin, entry, size)
	local objective = entry.data.ObjectiveData
	local color = objective and entry.rank == OBJECTIVE and objective.Color
	local profile = Questie and Questie.db and Questie.db.profile
	local file = Questie and Questie.icons and Questie.icons.glow
	if color and file and profile and profile.alwaysGlowMap then
		pin.glow:SetTexture(file)
		pin.glow:SetVertexColor(color[1], color[2], color[3])
		pin.glow:SetSize(size * GLOW_SIZE, size * GLOW_SIZE)
		pin.glow:Show()
	else
		pin.glow:Hide()
	end
end

-- Make our icon look like Questie's.
local function UpdateLook(pin, entry)
	local icon = entry.icon
	local texture, badge = icon.texture, icon.overlayTexture
	local file = texture:GetTexture()
	local size = GetSize(entry)
	if pin.file ~= file then
		pin.file = file
		pin.icon:SetTexture(file)
	end
	if pin.size ~= size then
		pin.size = size
		pin:SetSize(size, size)
	end
	pin.icon:SetVertexColor(texture.r or 1, texture.g or 1, texture.b or 1)
	local alpha = texture.a or 1
	pin:SetAlpha((alpha > 0 and alpha or 1) * icon:GetAlpha())

	local badgeFile = badge and badge:IsShown() and badge:GetTexture() or nil
	if pin.badgeFile ~= badgeFile then
		pin.badgeFile = badgeFile
		if badgeFile then
			-- Outside its picture the badge is clear, as on Questie's icon.
			pin.badge:SetTexture(badgeFile, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			pin.badge:SetTexCoord(badge:GetTexCoord())
		end
		pin.badge:SetShown(badgeFile ~= nil)
	end
	UpdateGlow(pin, entry, size)
end

local function SetUpPin(pin)
	pin.glow = pin:CreateTexture(nil, "ARTWORK", nil, 1)
	pin.glow:SetPoint("CENTER")
	pin.glow:Hide()
	pin.icon = pin:CreateTexture(nil, "ARTWORK", nil, 2)
	pin.icon:SetAllPoints()
	pin.badge = pin:CreateTexture(nil, "ARTWORK", nil, 3)
	pin.badge:SetAllPoints()
	pin.badge:Hide()
end

local function GetTarget(pin)
	local entry = pin.place
	return { world = entry.world, x = entry.x, y = entry.y, name = entry.data.Name }
end

-- The Questie icons under the mouse: this one, and those that overlap it.
local function ListTogether(pin)
	local list = { pin.place.icon }
	for entry, other in pairs(pool.active) do
		if other ~= pin and entry.icon.data == entry.data then
			local reach = (pin.size + other.size) / 2 - CLOSE_TOGETHER
			if math.abs(pin.right - other.right) < reach and math.abs(pin.up - other.up) < reach then
				list[#list + 1] = entry.icon
			end
		end
	end
	return list
end

-- If Questie can't write its tooltip: just the name.
local function ShowPlainTooltip(pin)
	local data = pin.place.data
	local manual = data.ManualTooltipData
	GameTooltip:SetOwner(pin, "ANCHOR_CURSOR")
	GameTooltip:AddLine(data.Name or (manual and manual.Title) or "Quest")
	GameTooltip:AddLine("Click to point the arrow here.", 0.6, 0.8, 1)
	GameTooltip:Show()
end

local function OnEnter(pin)
	local entry = pin.place
	if entry.icon.data ~= entry.data then
		return
	end
	local show = questie.Tooltip and questie.Tooltip.ShowOnTooltip
	local ok = type(show) == "function" and pcall(show, entry.icon, GameTooltip, pin, ListTogether(pin))
	if not (ok and GameTooltip:IsOwned(pin) and GameTooltip:IsShown()) then
		ShowPlainTooltip(pin)
	end
end

local function OnLeave(pin)
	local entry = pin.place
	-- Questie redraws its tooltip when Shift is pressed; tell it this one is gone.
	GameTooltip._Rebuild = nil
	GameTooltip.ShownAsMapIcon = false
	GameTooltip:Hide()
	-- Questie colours all the icons of the quest under the mouse. Put the colours back.
	local reset = questie.Frame and questie.Frame.ResetHoverHighlights
	if type(reset) == "function" and entry.icon.data == entry.data then
		pcall(reset, entry.icon)
	end
end

function Module:SetLayer(layer)
	pool = ns.MapPins.NewPool(layer, SetUpPin, GetTarget, OnEnter, OnLeave)
end

-- Draw the quest icons in view (see DrawPins in MapWindow.lua for what `view` holds), or none
-- if view is nil. `taken` holds the spots where an icon already shows.
function Module:Draw(view, taken)
	if not pool then
		return
	end
	if not view or view.scale < MIN_SCALE or not self:IsOn() then
		pool:Clear()
		return
	end
	local now = GetTime()
	if now >= nextRefresh or listWorld ~= view.world then
		nextRefresh = now + REFRESH_SECONDS
		ReadList(view.world)
	end
	pool:Begin()
	local baseLevel = pool.layer:GetFrameLevel() + 1
	for rank = COMPLETE, MANUAL, -1 do
		for _, entry in ipairs(entries[rank]) do
			local right, up = (view.west - entry.y) * view.scale, (entry.x - view.north) * view.scale
			if math.abs(right) <= view.halfWidth - MIN_SIZE / 2 and math.abs(up) <= view.halfHeight - MIN_SIZE / 2
				and pool.count < MAX_PINS and IsShownByQuestie(entry)
				and not (rank == MANUAL and taken and taken[entry.spot]) then
				entry.rank = rank
				local pin = pool:Place(entry, right, up)
				if pin.level ~= baseLevel + rank then
					pin.level = baseLevel + rank
					pin:SetFrameLevel(pin.level)
				end
				UpdateLook(pin, entry)
			end
		end
	end
	pool:Finish()
end

-- The setting was changed.
function Module:OnSettingChanged()
	ns.MapWindow:OnPinsChanged()
end
