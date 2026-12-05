-- AlphaUtils V2: PointsOfInterest.lua
-- Innkeepers, repair vendors, bankers, trainers and other useful places on the map window.
--
-- TWO SOURCES
--   1. The game's own minimap tracking. It draws these icons by itself, close to you, on
--      the small minimap and in the map window. The switches on the settings page are the
--      same switches as in the minimap's tracking menu.
--   2. Questie, if it is installed: the places that are further away. Its tables are only
--      read while the game runs. Nothing of Questie is copied into this addon. Without
--      Questie, only flight masters show far away (the game itself lists those).
--
-- Places from Questie are drawn as small buttons, also close to you. The game doesn't say
-- which icons it is drawing, and it doesn't draw all of them as far as the minimap reaches, so
-- leaving ours out there made places disappear. Close to you, ours covers the game's own.
-- Clicking one points the direction arrow at it.

local _, ns = ...

local Module = {}
ns.PointsOfInterest = Module

local PIN_SIZE = 18
local MAX_PINS = 250              -- never draw more than this many at once
local MIN_SCALE = 0.06            -- pixels per yard: further out than this, only flight masters
local SAME_PLACE_YARDS = 60       -- spots of one character closer than this count as one
local IDS_PER_STEP = 40           -- how many Questie entries to read per frame
local RETRY_SECONDS, MAX_RETRIES = 5, 36 -- while Questie is still loading its data

local TRACKING = "Interface\\Minimap\\Tracking\\"
local Filter = (Enum and Enum.MinimapTrackingFilter) or {}

-- Every kind of place. `filter` is the game's own minimap tracking switch, if it has one.
-- `far` says where Questie keeps that kind (see ListIDs below).
local KINDS = {
	{ key = "innkeeper", label = "Innkeepers", one = "Innkeeper", icon = TRACKING .. "Innkeeper", filter = Filter.Innkeeper, far = "Innkeeper" },
	{ key = "repair", label = "Repair vendors", one = "Repair vendor", icon = TRACKING .. "Repair", filter = Filter.Repair, far = "Repair" },
	{ key = "banker", label = "Bankers", one = "Banker", icon = TRACKING .. "Banker", filter = Filter.Banker, far = "Banker" },
	{ key = "auctioneer", label = "Auctioneers", one = "Auctioneer", icon = TRACKING .. "Auctioneer", filter = Filter.Auctioneer, far = "Auctioneer" },
	{ key = "classTrainer", label = "Class trainers", one = "Class trainer", icon = TRACKING .. "Class", filter = Filter.TrainerClass, far = "class" },
	{ key = "professionTrainer", label = "Profession trainers", one = "Profession trainer", icon = TRACKING .. "Profession", filter = Filter.TrainerProfession, far = "profession" },
	{ key = "flightMaster", label = "Flight masters", one = "Flight master", icon = TRACKING .. "FlightMaster", filter = Filter.TaxiNode, far = "Flight Master", always = true },
	{ key = "stableMaster", label = "Stable masters", one = "Stable master", icon = TRACKING .. "StableMaster", filter = Filter.Stablemaster, far = "stable" },
	{ key = "mailbox", label = "Mailboxes", one = "Mailbox", icon = TRACKING .. "Mailbox", filter = Filter.Mailbox, far = "mailbox", objects = true },
	{ key = "battlemaster", label = "Battlemasters", one = "Battlemaster", icon = TRACKING .. "BattleMaster", filter = Filter.Battlemaster, far = "Battlemaster" },
	{ key = "vendor", label = "Other vendors", one = "Vendor", icon = "Interface\\GossipFrame\\VendorGossipIcon", far = "vendor" },
	{ key = "spiritHealer", label = "Spirit healers", one = "Spirit healer", icon = "Interface\\Icons\\Spell_Holy_GuardianSpirit", far = "spirit", anySide = true },
}

function Module:GetKinds()
	return KINDS
end

-- On or off ---------------------------------------------------------------------------

-- The game's tracking switch for a kind: its number in the tracking list, or nil.
local function FindTracking(kind)
	if not (kind.filter and C_Minimap and C_Minimap.GetNumTrackingTypes) then
		return nil
	end
	local rules = C_GameRules and C_GameRules.IsGameRuleActive
	if rules and Enum.GameRule and Enum.GameRule.IngameTrackingDisabled and rules(Enum.GameRule.IngameTrackingDisabled) then
		return nil
	end
	for index = 1, C_Minimap.GetNumTrackingTypes() do
		local filter = C_Minimap.GetTrackingFilter(index)
		if filter and filter.filterID == kind.filter then
			return index
		end
	end
	return nil
end

-- Returns isOn, usesGameSwitch.
function Module:GetKindState(kind)
	local index = FindTracking(kind)
	if index then
		local info = C_Minimap.GetTrackingInfo(index)
		return info ~= nil and info.active and true or false, true
	end
	return ns.db.poi.kinds[kind.key] and true or false, false
end

function Module:SetKind(kind, on)
	local index = FindTracking(kind)
	if index then
		C_Minimap.SetTracking(index, on and true or false)
	else
		ns.db.poi.kinds[kind.key] = on and true or false
	end
	self:OnKindsChanged()
end

local kindOn = {} -- remembered, so the tracking list isn't read on every draw
local kindsKnown = false

local function RefreshKinds()
	kindsKnown = true
	for _, kind in ipairs(KINDS) do
		kindOn[kind.key] = Module:GetKindState(kind)
	end
end

function Module:OnKindsChanged()
	kindsKnown = false
	ns.MapWindow:OnPinsChanged()
end

-- Places --------------------------------------------------------------------------------

local places = {} -- [kind key][world] = list of { x, y, name, detail }

local function AddPlace(kind, world, x, y, name, detail)
	local byWorld = places[kind.key]
	if not byWorld then
		byWorld = {}
		places[kind.key] = byWorld
	end
	byWorld[world] = byWorld[world] or {}
	table.insert(byWorld[world], { x = x, y = y, name = name, detail = detail })
end

-- Reading Questie ---------------------------------------------------------------------------

local questie                  -- { DB, Zone, Townsfolk } once found
local loadState = "none"       -- "none", "waiting", "reading", "done" or "unavailable"
local queue, queuePosition = {}, 0
local retries = 0
local playerSide               -- "A" or "H"
local vendorTaken = {}         -- [npcID] = true: already shown as another kind

local function FindQuestie()
	if not (QuestieLoader and QuestieLoader.ImportModule) then
		return nil
	end
	local ok, found = pcall(function()
		return {
			DB = QuestieLoader:ImportModule("QuestieDB"),
			Zone = QuestieLoader:ImportModule("ZoneDB"),
			Townsfolk = QuestieLoader:ImportModule("Townsfolk"),
		}
	end)
	if ok and found.DB and found.Zone and found.Townsfolk then
		return found
	end
	return nil
end

function Module:HasQuestie()
	return QuestieLoader ~= nil
end

-- Questie fills this list in when its data is ready.
local function IsQuestieReady()
	local townsfolk = questie.Townsfolk.townsfolk
	return type(townsfolk) == "table" and next(townsfolk) ~= nil and type(questie.DB.QueryNPCSingle) == "function"
end

-- The numbers of every character (or mailbox) of one kind.
local function ListIDs(kind)
	local town = questie.Townsfolk
	local far = kind.far
	if far == "class" then
		local _, class = UnitClass("player")
		local mine = town.classSpecificTownsfolk and town.classSpecificTownsfolk[class]
		return mine and mine["Class Trainer"]
	elseif far == "stable" then
		local hunter = town.classSpecificTownsfolk and town.classSpecificTownsfolk.HUNTER
		return hunter and hunter["Stable Master"] or (town.townsfolk and town.townsfolk["Stable Master"])
	elseif far == "profession" then
		local all = {}
		for _, list in pairs(town.professionTrainers or {}) do
			for _, id in pairs(list) do
				all[#all + 1] = id
			end
		end
		return all
	elseif far == "mailbox" or far == "spirit" then
		local sides = town.factionSpecificTownsfolk
		local mine = sides and sides[playerSide == "H" and "Horde" or "Alliance"]
		return mine and mine[far == "mailbox" and "Mailbox" or "Spirit Healer"]
	elseif far == "vendor" then
		local all = {}
		local lists = Questie and Questie.db and Questie.db.char and Questie.db.char.vendorList
		for _, list in pairs(lists or {}) do
			for _, id in pairs(list) do
				all[#all + 1] = id
			end
		end
		return all
	end
	return town.townsfolk[far]
end

-- Add every spot of one character or mailbox.
local function ReadOne(kind, id)
	local query = kind.objects and questie.DB.QueryObjectSingle or questie.DB.QueryNPCSingle
	if not kind.objects and not kind.anySide then
		local side = query(id, "friendlyToFaction")
		if type(side) ~= "string" or not side:find(playerSide, 1, true) then
			return
		end
	end
	local spawns = query(id, "spawns")
	if type(spawns) ~= "table" then
		return
	end
	local name, detail = kind.one, nil
	if not kind.objects then
		name = query(id, "name") or kind.one
		detail = query(id, "subName")
	end
	local manySpots = kind.objects or kind.anySide -- one number stands for many places
	local found = {}
	for areaID, spots in pairs(spawns) do
		local mapID = questie.Zone:GetUiMapIdByAreaId(areaID)
		if mapID and type(spots) == "table" then
			for _, spot in pairs(spots) do
				local px, py = spot[1], spot[2]
				if type(px) == "number" and type(py) == "number" and px > 0 and py > 0 then
					local world, x, y = ns.World.MapToWorld(mapID, px / 100, py / 100)
					local known = not world
					if world and not manySpots then
						-- Wandering characters have many spots; keep one per area they walk.
						for _, other in ipairs(found) do
							if other.world == world and (other.x - x) ^ 2 + (other.y - y) ^ 2 < SAME_PLACE_YARDS ^ 2 then
								known = true
								break
							end
						end
					end
					if not known then
						found[#found + 1] = { world = world, x = x, y = y }
						AddPlace(kind, world, x, y, name, detail)
					end
				end
			end
		end
	end
end

local function BuildQueue()
	wipe(queue)
	wipe(vendorTaken)
	queuePosition = 0
	for _, kind in ipairs(KINDS) do
		places[kind.key] = nil
		local ok, ids = pcall(ListIDs, kind)
		local seen = {}
		for _, id in pairs(ok and type(ids) == "table" and ids or {}) do
			if type(id) == "number" and not seen[id] and not (kind.key == "vendor" and vendorTaken[id]) then
				seen[id] = true
				if not kind.objects then
					vendorTaken[id] = true
				end
				queue[#queue + 1] = { kind = kind, id = id }
			end
		end
	end
end

local ReadStep
function ReadStep()
	if loadState ~= "reading" then
		return
	end
	for _ = 1, IDS_PER_STEP do
		queuePosition = queuePosition + 1
		local entry = queue[queuePosition]
		if not entry then
			loadState = "done"
			wipe(queue)
			wipe(vendorTaken)
			ns.MapWindow:OnPinsChanged()
			return
		end
		pcall(ReadOne, entry.kind, entry.id)
	end
	C_Timer.After(0, ReadStep)
end

local function TryQuestie()
	if not ns.db.poi.useQuestie then
		loadState = "none"
		return
	end
	questie = questie or FindQuestie()
	if not questie then
		loadState = "unavailable"
		return
	end
	local ok, ready = pcall(IsQuestieReady)
	local side = UnitFactionGroup("player")
	if not (ok and ready) or ns.IsSecret(side) or not side then
		retries = retries + 1
		if retries <= MAX_RETRIES then
			loadState = "waiting"
			C_Timer.After(RETRY_SECONDS, TryQuestie)
		else
			loadState = "unavailable"
		end
		return
	end
	playerSide = side == "Horde" and "H" or "A"
	loadState = "reading"
	BuildQueue()
	ReadStep()
end

-- Start reading Questie's places the first time they are needed.
local function EnsureLoaded()
	if loadState == "none" and ns.db.poi.useQuestie then
		retries = 0
		loadState = "waiting"
		TryQuestie()
	end
end

function Module:OnQuestieSettingChanged()
	if not ns.db.poi.useQuestie then
		loadState = "none"
		wipe(places)
		wipe(queue)
	end
	ns.MapWindow:OnPinsChanged()
end

-- Flight masters from the game ----------------------------------------------------------------
-- Used only while there are no places from Questie.

local taxi = {} -- [rootID] = list of { x, y, name }, for the world that map is on

local function GetTaxiPlaces(rootID)
	if taxi[rootID] then
		return taxi[rootID]
	end
	local list = {}
	taxi[rootID] = list
	if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then
		return list
	end
	local factions = Enum and Enum.FlightPathFaction
	local side = UnitFactionGroup("player")
	local enemy = factions and (side == "Horde" and factions.Alliance or factions.Horde)
	local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, rootID)
	for _, node in ipairs(ok and type(nodes) == "table" and nodes or {}) do
		if node.position and not (enemy and node.faction == enemy) then
			local px, py = node.position:GetXY()
			if px and not ns.IsSecret(px) and not ns.IsSecret(py) then
				local world, x, y = ns.World.MapToWorld(rootID, px, py)
				if world then
					list[#list + 1] = { x = x, y = y, name = node.name }
				end
			end
		end
	end
	return list
end

-- Drawing --------------------------------------------------------------------------------------

local pool
local taken = {} -- [spot] = true: a place is drawn there (see QuestIcons.lua)

local function SetUpPin(pin)
	pin:SetSize(PIN_SIZE, PIN_SIZE)
	pin.icon = pin:CreateTexture(nil, "ARTWORK")
	pin.icon:SetPoint("CENTER")
	pin.icon:SetSize(PIN_SIZE, PIN_SIZE)
end

local function GetTarget(pin)
	local place = pin.place
	return { world = pin.world, x = place.x, y = place.y, name = place.name }
end

local function OnEnter(pin)
	pin.icon:SetSize(PIN_SIZE + 4, PIN_SIZE + 4)
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:AddLine(pin.place.name or pin.kind.one)
	local detail = pin.place.detail
	if detail and detail ~= "" then
		GameTooltip:AddLine(detail, 1, 1, 1)
	elseif pin.place.name ~= pin.kind.one then
		GameTooltip:AddLine(pin.kind.one, 1, 1, 1)
	end
	GameTooltip:AddLine("Click to point the arrow here.", 0.6, 0.8, 1)
	GameTooltip:Show()
end

local function OnLeave(pin)
	pin.icon:SetSize(PIN_SIZE, PIN_SIZE)
	GameTooltip:Hide()
end

function Module:SetLayer(layer)
	pool = ns.MapPins.NewPool(layer, SetUpPin, GetTarget, OnEnter, OnLeave)
end

local function DrawList(kind, list, view)
	local maxX, maxY = view.halfWidth - PIN_SIZE / 2, view.halfHeight - PIN_SIZE / 2
	for _, place in ipairs(list) do
		local right, up = (view.west - place.y) * view.scale, (place.x - view.north) * view.scale
		if right >= -maxX and right <= maxX and up >= -maxY and up <= maxY and pool.count < MAX_PINS then
			local pin = pool:Place(place, right, up)
			pin.kind, pin.world = kind, view.world
			if pin.shownIcon ~= kind.icon then
				pin.shownIcon = kind.icon
				pin.icon:SetTexture(kind.icon)
			end
			place.spot = place.spot or ns.QuestIcons.GetSpot(place.x, place.y)
			taken[place.spot] = true
		end
	end
end

-- Draw the places in view (see DrawPins in MapWindow.lua for what `view` holds), or none
-- if view is nil. Returns the spots where one is drawn.
function Module:Draw(view)
	wipe(taken)
	if not pool then
		return taken
	end
	pool:Begin()
	if view then
		EnsureLoaded()
		if not kindsKnown then
			RefreshKinds()
		end
		for _, kind in ipairs(KINDS) do
			if kindOn[kind.key] and (kind.always or view.scale >= MIN_SCALE) then
				local byWorld = ns.db.poi.useQuestie and places[kind.key]
				local list = byWorld and byWorld[view.world]
				if not list and kind.key == "flightMaster" then
					list = GetTaxiPlaces(view.rootID)
				end
				if list then
					DrawList(kind, list, view)
				end
			end
		end
	end
	pool:Finish()
	return taken
end
-- Lifecycle ------------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function()
	Module:OnKindsChanged()
end)

function Module:OnEnable()
	eventFrame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
end

ns:RegisterModule(Module)
