-- AlphaUtils: WideMap.lua
-- The expanded "wide map": a bigger window that shows more ground around you.
--
-- WHY IT DRAWS ITS OWN MAP
-- The game's minimap always covers a fixed distance set by its zoom level; making
-- the minimap frame bigger only stretches the same area. So this module draws the
-- ground itself, on AlphaUtils' own frames. It never opens, hooks or changes the
-- World Map window, so world-map addons are not affected.
--
-- WHAT IT DRAWS (north is always up)
--   * Close up: the game's own minimap pictures (MinimapTiles.lua lists them), so it
--     looks like a bigger minimap. Drawing these by file number is how the addon
--     OpenMap gets its close-up detail.
--   * Zoomed far out: the painted zone maps, with your explored areas, and the
--     continent map behind them. Minimap pictures come in one size only, so shrunk
--     that far they would flicker as you move.
--   * Between the two, one fades into the other.
--   * Your arrow, party/raid members as class-coloured dots, and your corpse.
--   It does NOT show the minimap's own markers (herbs, ore, tracking, quest areas)
--   or other addons' minimap icons; double-click to go back to the normal minimap.
--
-- SCALE
-- It opens at the same ground scale as the minimap, so the land stays the same size
-- and you just see more of it. The mouse wheel zooms from there, in steps that are
-- remembered per character (AlphaUtilsDB.wideMapZoomSteps). Where the minimap
-- pictures can't be used, it opens no closer than the painted map is sharp.
--
-- WHERE IT WORKS
-- Outdoors on Kalimdor, the Eastern Kingdoms and Zephras Isle. Indoors, in caves and in
-- dungeons Minimap.lua magnifies the game's minimap instead (and switches back by
-- itself when you walk outside). In Ironforge and the Undercity the painted city map is
-- used, because the minimap pictures there show the ground above the city.
--
-- COST
-- Nothing runs while it is closed. While open, an OnUpdate moves one frame 20 times a
-- second and updates group dots 5 times a second. Pictures are loaded as they come
-- near the view and dropped when they leave it.

local _, ns = ...

local Module = {}
ns.WideMap = Module

local UIMAP_CONTINENT = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
local UIMAP_ZONE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

local POSITION_INTERVAL = 0.05   -- seconds between map moves while open (20 per second)
local DOTS_INTERVAL = 0.2        -- seconds between group-dot updates (5 per second)
local CHECK_INTERVAL = 0.5       -- seconds between indoor/zone safety checks while open
local TWEEN_DURATION = 0.25
local DOUBLE_CLICK_WINDOW = 0.4
local EDGE_TRIM = 12             -- art pixels trimmed from each edge of a map picture
local ZOOM_STEP = 1.25           -- one mouse-wheel step
local MIN_SCALE, MAX_SCALE = 0.02, 2 -- pixels per yard
local FALLBACK_SCALE = 0.2       -- painted map, when its own detail can't be read
local MINIMAP_SCALE = 0.42       -- minimap, when the game doesn't report its range
local TILE_YARDS = 1600 / 3      -- ground covered by one minimap picture
local DETAIL_FADE_LOW = 0.17     -- pixels per yard: only the painted map at or below this
local DETAIL_FADE_HIGH = 0.24    -- ... and only the minimap pictures at or above this
local PRELOAD_YARDS = 200        -- load pictures this far outside the view
local MAX_DETAIL_TILES = 200     -- never draw more than this many (huge windows)
-- Underground cities: the minimap pictures there show the ground above the city.
local NO_DETAIL_ZONES = { [1455] = true, [1458] = true } -- Ironforge, Undercity
local NATIVE_MAP_SIZE = 198      -- the game's minimap size its ring art is drawn for
local SCALE_LABEL_SECONDS = 1.5

local RING_ATLAS = "UI-HUD-Minimap-Frame"
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local SQUARE_MASK = "Interface\\Buttons\\WHITE8X8"
local ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"
local DOT_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local CORPSE_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local BACKGROUND_COLOR = { 0.10, 0.12, 0.14 }
local SEA_COLOR = { 0.03, 0.03, 0.03 } -- the open sea in the minimap pictures

local IsSecret = function(value)
	return ns.IsSecret(value)
end

-- State ----------------------------------------------------------------------------

local container  -- the window: placement, size, mouse
local viewport   -- clips the map to the window
local canvas     -- holds every map piece; moved so the player stays in the middle
local overlay    -- arrow, dots and corpse, above the map
local mask       -- round or square mask applied to every painted map texture
local detailLayer -- the minimap pictures, above the painted map
local detailMask -- the same mask, for detailLayer's textures
local ring       -- round frame art (round shape)
local squareFrame -- bronze square frame (square shape)
local arrow, corpse, scaleLabel
local dots = {}

local continent        -- { id, width, height, zones = { [mapID] = zone }, pieces = {} }
local currentZoneID
local playerX, playerY -- player position on the continent map (0-1)
local scale = FALLBACK_SCALE -- pixels per yard
local baseScale = FALLBACK_SCALE -- scale at zero wheel steps
local zoomSteps = 0    -- mouse-wheel steps from baseScale
local layoutScale      -- scale the pieces were last placed at

local isOpen = false
local available = false
local watching = false
local baseWidth, baseHeight = 0, 0 -- the minimap's size; the window starts and ends here
local wantWidth, wantHeight = 0, 0 -- the size the window is growing to

local mapCache = {} -- [uiMapID] = { continentID, zoneID } (false when not on a continent)
local freeTextures = {}
local detailTiles = {} -- [column * 64 + row] = { tex, col, row }
local freeDetail = {}
local detailRange = {} -- { c0, c1, r0, r1, scale } the pictures were last placed for

-- Map pieces -----------------------------------------------------------------------

local function AcquireTexture()
	local tex = table.remove(freeTextures)
	if not tex then
		tex = canvas:CreateTexture(nil, "BORDER")
		tex:AddMaskTexture(mask)
		if tex.SetSnapToPixelGrid then
			tex:SetSnapToPixelGrid(false) -- avoids hairline gaps between tiles
			tex:SetTexelSnappingBias(0)
		end
	end
	tex:Show()
	return tex
end

local function ReleasePieces(pieces)
	if not pieces then
		return
	end
	for _, piece in ipairs(pieces) do
		piece.tex:Hide()
		piece.tex:ClearAllPoints()
		freeTextures[#freeTextures + 1] = piece.tex
	end
	wipe(pieces)
end

-- Add the art tiles of a map, trimmed by `trim` art pixels on every side. Piece
-- coordinates are stored as fractions (0-1) of the map's own rectangle.
local function AddArtPieces(pieces, mapID, trim)
	local layers = C_Map.GetMapArtLayers(mapID)
	local layer = layers and layers[1]
	local fileIDs = layer and C_Map.GetMapArtLayerTextures(mapID, 1)
	if not (layer and fileIDs) then
		return nil
	end
	local w, h = layer.layerWidth, layer.layerHeight
	local tw, th = layer.tileWidth, layer.tileHeight
	local cols, rows = math.ceil(w / tw), math.ceil(h / th)
	for row = 0, rows - 1 do
		for col = 0, cols - 1 do
			local fileID = fileIDs[row * cols + col + 1]
			local x0, y0 = math.max(col * tw, trim), math.max(row * th, trim)
			local x1, y1 = math.min((col + 1) * tw, w - trim), math.min((row + 1) * th, h - trim)
			if fileID and x1 > x0 and y1 > y0 then
				local tex = AcquireTexture()
				tex:SetTexture(fileID, nil, nil, "TRILINEAR")
				tex:SetTexCoord((x0 - col * tw) / tw, (x1 - col * tw) / tw, (y0 - row * th) / th, (y1 - row * th) / th)
				pieces[#pieces + 1] = { tex = tex, x0 = x0 / w, y0 = y0 / h, x1 = x1 / w, y1 = y1 / h }
			end
		end
	end
	return layer
end

-- Add the explored-area overlays of a zone, the same way Blizzard's world map does
-- (MapExplorationPinMixin:RefreshOverlays in Blizzard_SharedMapDataProviders).
local function AddOverlayPieces(pieces, mapID, layer)
	local explored = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures(mapID)
	if not (explored and layer) then
		return
	end
	local w, h = layer.layerWidth, layer.layerHeight
	local tw, th = layer.tileWidth, layer.tileHeight
	for _, info in ipairs(explored) do
		if not info.isShownByMouseOver then
			local wide = math.ceil(info.textureWidth / tw)
			local tall = math.ceil(info.textureHeight / th)
			for j = 1, tall do
				local pixelHeight, fileHeight = th, th
				if j == tall then
					pixelHeight = info.textureHeight % th
					if pixelHeight == 0 then
						pixelHeight = th
					end
					fileHeight = 16
					while fileHeight < pixelHeight do
						fileHeight = fileHeight * 2
					end
				end
				for k = 1, wide do
					local pixelWidth, fileWidth = tw, tw
					if k == wide then
						pixelWidth = info.textureWidth % tw
						if pixelWidth == 0 then
							pixelWidth = tw
						end
						fileWidth = 16
						while fileWidth < pixelWidth do
							fileWidth = fileWidth * 2
						end
					end
					local fileID = info.fileDataIDs[(j - 1) * wide + k]
					if fileID then
						local tex = AcquireTexture()
						tex:SetTexture(fileID, nil, nil, "TRILINEAR")
						tex:SetTexCoord(0, pixelWidth / fileWidth, 0, pixelHeight / fileHeight)
						local x0 = info.offsetX + tw * (k - 1)
						local y0 = info.offsetY + th * (j - 1)
						pieces[#pieces + 1] = {
							tex = tex, overlay = true,
							x0 = x0 / w, y0 = y0 / h, x1 = (x0 + pixelWidth) / w, y1 = (y0 + pixelHeight) / h,
						}
					end
				end
			end
		end
	end
end

-- Position one piece on the canvas. `rect` is the map's rectangle on the continent.
local function PlacePiece(piece, rect)
	local widthPx, heightPx = continent.width * scale, continent.height * scale
	local spanX, spanY = rect.maxX - rect.minX, rect.maxY - rect.minY
	local left = (rect.minX + piece.x0 * spanX) * widthPx
	local right = (rect.minX + piece.x1 * spanX) * widthPx
	local top = (rect.minY + piece.y0 * spanY) * heightPx
	local bottom = (rect.minY + piece.y1 * spanY) * heightPx
	piece.tex:ClearAllPoints()
	piece.tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", left, -top)
	piece.tex:SetSize(math.max(right - left, 0.01), math.max(bottom - top, 0.01))
end

-- The zone you're in is drawn above its neighbours; overlays above base art.
local function ApplyZoneDrawLayer(zone)
	local isCurrent = zone.id == currentZoneID
	for _, piece in ipairs(zone.pieces) do
		piece.tex:SetDrawLayer(isCurrent and "ARTWORK" or "BORDER", piece.overlay and 1 or 0)
	end
end

local function BuildZone(zone)
	zone.pieces = {}
	local layer = AddArtPieces(zone.pieces, zone.id, EDGE_TRIM)
	AddOverlayPieces(zone.pieces, zone.id, layer)
	for _, piece in ipairs(zone.pieces) do
		PlacePiece(piece, zone)
	end
	ApplyZoneDrawLayer(zone)
	zone.visible = true
end

local function SetZoneVisible(zone, visible)
	if zone.visible == visible then
		return
	end
	zone.visible = visible
	for _, piece in ipairs(zone.pieces) do
		piece.tex:SetShown(visible)
	end
end

local function ClearDetail()
	for key, tile in pairs(detailTiles) do
		tile.tex:Hide()
		freeDetail[#freeDetail + 1] = tile.tex
		detailTiles[key] = nil
	end
	wipe(detailRange)
end

local function UnloadContinent()
	if not continent then
		return
	end
	for _, zone in pairs(continent.zones) do
		ReleasePieces(zone.pieces)
	end
	ReleasePieces(continent.pieces)
	ClearDetail()
	continent = nil
	currentZoneID = nil
end

-- Where a map lies in the game world, in yards: { id = game map, north, west (its
-- top-left corner), spanX (north-south size), spanY (east-west size) }, or nil.
local function ReadWorldBox(mapID, width, height)
	local worldID, topLeft = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
	local _, bottomRight = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 1))
	if not (worldID and topLeft and bottomRight) then
		return nil
	end
	local north, west = topLeft:GetXY()
	local south, east = bottomRight:GetXY()
	if IsSecret(north) or IsSecret(south) or IsSecret(west) or IsSecret(east) then
		return nil
	end
	-- The game gives (north-south, east-west). Should a client give them the other way
	-- round, the map's shape shows it.
	if math.abs((north - south) - width) + math.abs((west - east) - height)
		< math.abs((north - south) - height) + math.abs((west - east) - width) then
		north, west, south, east = west, north, east, south
	end
	local spanX, spanY = north - south, west - east
	if spanX <= 0 or spanY <= 0 then
		return nil
	end
	return { id = worldID, north = north, west = west, spanX = spanX, spanY = spanY }
end

local function LoadContinent(continentID)
	UnloadContinent()
	local width, height = C_Map.GetMapWorldSize(continentID)
	if not (width and height and width > 0 and height > 0) then
		return
	end
	continent = { id = continentID, width = width, height = height, zones = {}, pieces = {},
		minX = 0, maxX = 1, minY = 0, maxY = 1, world = ReadWorldBox(continentID, width, height) }
	for _, info in ipairs(C_Map.GetMapChildrenInfo(continentID, UIMAP_ZONE) or {}) do
		local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(info.mapID, continentID)
		if minX and maxX > minX and maxY > minY then
			continent.zones[info.mapID] = { id = info.mapID, minX = minX, maxX = maxX, minY = minY, maxY = maxY }
		end
	end
	-- The continent map underneath everything (sea, gaps between zone pictures).
	local layer = AddArtPieces(continent.pieces, continentID, EDGE_TRIM)
	local info = C_Map.GetMapInfo(continentID)
	if info and info.mapType == UIMAP_ZONE then
		-- A zone with no continent (Zephras Isle): its explored areas belong to it.
		AddOverlayPieces(continent.pieces, continentID, layer)
	end
	for _, piece in ipairs(continent.pieces) do
		piece.tex:SetDrawLayer("BACKGROUND", piece.overlay and 2 or 1)
	end
	layoutScale = nil
end

-- Re-place every loaded piece after a scale change.
local function Layout()
	if not continent or layoutScale == scale then
		return
	end
	layoutScale = scale
	for _, piece in ipairs(continent.pieces) do
		PlacePiece(piece, continent)
	end
	for _, zone in pairs(continent.zones) do
		if zone.pieces then
			for _, piece in ipairs(zone.pieces) do
				PlacePiece(piece, zone)
			end
		end
	end
end

-- Minimap pictures -----------------------------------------------------------------

-- The picture list for the game map the view is on, or nil.
local function DetailList()
	local world = continent and continent.world
	return world and ns.MinimapTiles and ns.MinimapTiles[world.id]
end

local function CanShowDetail()
	if not (ns.db and ns.db.wideMapDetail and DetailList()) then
		return false
	end
	return not (currentZoneID and NO_DETAIL_ZONES[currentZoneID])
end

-- How strongly the pictures show at the current zoom: 0 (painted map only) to 1.
local function DetailStrength()
	if not CanShowDetail() then
		return 0
	end
	local t = (scale - DETAIL_FADE_LOW) / (DETAIL_FADE_HIGH - DETAIL_FADE_LOW)
	t = math.max(0, math.min(1, t))
	return t * t * (3 - 2 * t)
end

local function AcquireDetail()
	local tex = table.remove(freeDetail)
	if not tex then
		tex = detailLayer:CreateTexture(nil, "ARTWORK")
		tex:AddMaskTexture(detailMask)
		if tex.SetSnapToPixelGrid then
			tex:SetSnapToPixelGrid(false) -- avoids hairline gaps between pictures
			tex:SetTexelSnappingBias(0)
		end
	end
	tex:Show()
	return tex
end

local function PlaceDetail(tile)
	local world = continent.world
	local pxX = continent.width * scale / world.spanY  -- canvas pixels per yard, east-west
	local pxY = continent.height * scale / world.spanX -- ... and north-south
	-- Column 32 starts at world Y 0 and row 32 at world X 0; both count the other way.
	local left = (world.west - (32 - tile.col) * TILE_YARDS) * pxX
	local top = (world.north - (32 - tile.row) * TILE_YARDS) * pxY
	tile.tex:ClearAllPoints()
	tile.tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", left, -top)
	tile.tex:SetSize(TILE_YARDS * pxX, TILE_YARDS * pxY)
end

-- Show exactly the pictures in and just around the view. Returns how strongly they show.
local function UpdateDetail()
	local strength = DetailStrength()
	local c0, c1, r0, r1
	if strength > 0 then
		local world = continent.world
		local y = world.west - playerX * world.spanY
		local x = world.north - playerY * world.spanX
		local halfY = math.max(viewport:GetWidth(), wantWidth) / 2 / scale + PRELOAD_YARDS
		local halfX = math.max(viewport:GetHeight(), wantHeight) / 2 / scale + PRELOAD_YARDS
		c0 = math.max(0, math.floor(32 - (y + halfY) / TILE_YARDS))
		c1 = math.min(63, math.floor(32 - (y - halfY) / TILE_YARDS))
		r0 = math.max(0, math.floor(32 - (x + halfX) / TILE_YARDS))
		r1 = math.min(63, math.floor(32 - (x - halfX) / TILE_YARDS))
		if (c1 - c0 + 1) * (r1 - r0 + 1) > MAX_DETAIL_TILES then
			strength = 0
		end
	end
	canvas:SetShown(strength < 1)
	detailLayer:SetShown(strength > 0)
	if strength <= 0 then
		ClearDetail()
		return 0
	end
	detailLayer:SetAlpha(strength)

	local range = detailRange
	local rescaled = range.scale ~= scale
	if not rescaled and range.c0 == c0 and range.c1 == c1 and range.r0 == r0 and range.r1 == r1 then
		return strength
	end
	range.c0, range.c1, range.r0, range.r1, range.scale = c0, c1, r0, r1, scale
	for key, tile in pairs(detailTiles) do
		if tile.col < c0 or tile.col > c1 or tile.row < r0 or tile.row > r1 then
			tile.tex:Hide()
			freeDetail[#freeDetail + 1] = tile.tex
			detailTiles[key] = nil
		elseif rescaled then
			PlaceDetail(tile)
		end
	end
	local list = DetailList()
	for col = c0, c1 do
		for row = r0, r1 do
			local key = col * 64 + row
			if list[key] and not detailTiles[key] then
				local tile = { tex = AcquireDetail(), col = col, row = row }
				tile.tex:SetTexture(list[key], nil, nil, "LINEAR")
				PlaceDetail(tile)
				detailTiles[key] = tile
			end
		end
	end
	return strength
end

-- Location -------------------------------------------------------------------------

-- Continent and zone (direct child of the continent) for any map the player can be on.
local function ResolveMap(mapID)
	local cached = mapCache[mapID]
	if cached == nil then
		local continentID, zoneID
		local id, guard = mapID, 0
		while id and id ~= 0 and guard < 12 do
			local info = C_Map.GetMapInfo(id)
			if not info then
				break
			end
			if info.mapType == UIMAP_CONTINENT then
				continentID = id
				break
			elseif info.mapType == UIMAP_ZONE then
				zoneID = id -- keeps the outermost zone below the continent
			end
			id = info.parentMapID
			guard = guard + 1
		end
		if not continentID and zoneID then
			-- Zephras Isle is a zone of its own, on no continent. Only used where there
			-- are minimap pictures for it, so battlegrounds keep the game's minimap.
			local worldID = C_Map.GetWorldPosFromMapPos(zoneID, CreateVector2D(0.5, 0.5))
			if worldID and not IsSecret(worldID) and ns.MinimapTiles and ns.MinimapTiles[worldID] then
				continentID = zoneID
			end
		end
		cached = continentID and { continentID, zoneID } or false
		mapCache[mapID] = cached
	end
	if cached then
		return cached[1], cached[2]
	end
end

local function ReadPlayerPosition()
	local position = C_Map.GetPlayerMapPosition(continent.id, "player")
	if not position then
		return false
	end
	local x, y = position:GetXY()
	if IsSecret(x) or IsSecret(y) or not x then
		return false
	end
	playerX, playerY = x, y
	return true
end

local function SetCurrentZone(zoneID)
	if zoneID == currentZoneID then
		return
	end
	local previous = continent and currentZoneID and continent.zones[currentZoneID]
	currentZoneID = zoneID
	if previous and previous.pieces then
		ApplyZoneDrawLayer(previous)
	end
	local zone = continent and zoneID and continent.zones[zoneID]
	if zone and zone.pieces then
		ApplyZoneDrawLayer(zone)
	end
end

-- Work out where the player is and whether the wide map can be drawn there.
-- Returns true if it can. With notify, tells Minimap.lua when that changes.
local function RefreshLocation(notify)
	local wasAvailable = available
	available = false
	if canvas and not IsIndoors() then
		local mapID = C_Map.GetBestMapForUnit("player")
		if mapID and not IsSecret(mapID) then
			local continentID, zoneID = ResolveMap(mapID)
			if continentID then
				if not continent or continent.id ~= continentID then
					LoadContinent(continentID)
					Layout()
				end
				if continent and ReadPlayerPosition() then
					available = true
					SetCurrentZone(zoneID)
				end
			end
		end
	end
	if notify and watching and available ~= wasAvailable then
		ns.Minimap:OnWideMapAvailabilityChanged()
	end
	return available
end

-- Scale ----------------------------------------------------------------------------

local function Clamp(value)
	return math.max(MIN_SCALE, math.min(MAX_SCALE, value))
end

-- The zone art's own scale: one art pixel per screen unit (sharpest).
local function NaturalScale()
	local zone = continent and currentZoneID and (continent.zones[currentZoneID]
		or (currentZoneID == continent.id and continent))
	local layers = zone and C_Map.GetMapArtLayers(zone.id)
	local layer = layers and layers[1]
	local yardsWide = zone and (zone.maxX - zone.minX) * continent.width
	if layer and yardsWide and yardsWide > 0 then
		return layer.layerWidth / yardsWide
	end
	return FALLBACK_SCALE
end

-- The minimap's own scale right now: its size on screen over the ground it covers.
local function MinimapScale()
	local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
	if radius and not IsSecret(radius) and radius > 0 and baseWidth > 0 then
		return baseWidth / 2 / radius
	end
	return MINIMAP_SCALE
end

local function ScaleAt(steps)
	return baseScale * ZOOM_STEP ^ steps
end

-- Open at the minimap's scale, plus any zoom you last chose. Without the minimap
-- pictures, don't start closer than the painted map is sharp.
local function ChooseScale()
	baseScale = Clamp(MinimapScale())
	if not CanShowDetail() then
		baseScale = math.min(baseScale, Clamp(NaturalScale()))
	end
	zoomSteps = math.floor((ns.db and tonumber(ns.db.wideMapZoomSteps)) or 0)
	while zoomSteps > 0 and ScaleAt(zoomSteps) > MAX_SCALE do
		zoomSteps = zoomSteps - 1
	end
	while zoomSteps < 0 and ScaleAt(zoomSteps) < MIN_SCALE do
		zoomSteps = zoomSteps + 1
	end
	scale = ScaleAt(zoomSteps)
end

local function ShowScaleLabel()
	local yardsAcross = viewport:GetWidth() / scale
	scaleLabel:SetText(string.format("%d yards across", math.floor(yardsAcross / 10 + 0.5) * 10))
	scaleLabel:Show()
	local token = {}
	scaleLabel.token = token
	C_Timer.After(SCALE_LABEL_SECONDS, function()
		if scaleLabel.token == token then
			scaleLabel:Hide()
		end
	end)
end

-- Drawing --------------------------------------------------------------------------

local function IsInsideView(dx, dy, margin)
	local halfWidth = viewport:GetWidth() / 2 - margin
	local halfHeight = viewport:GetHeight() / 2 - margin
	if ns.Minimap:IsSquare() then
		return math.abs(dx) <= halfWidth and math.abs(dy) <= halfHeight
	end
	return (dx * dx) / (halfWidth * halfWidth) + (dy * dy) / (halfHeight * halfHeight) <= 1
end

-- Move the canvas so the player is in the middle, and show only zones in view.
local function UpdateMap()
	if not (continent and playerX) then
		return
	end
	local widthPx, heightPx = continent.width * scale, continent.height * scale
	canvas:ClearAllPoints()
	canvas:SetPoint("TOPLEFT", viewport, "CENTER", -playerX * widthPx, playerY * heightPx)

	-- The painted map is only needed (and loaded) while it shows.
	if UpdateDetail() < 1 then
		local halfX = (viewport:GetWidth() / 2) / widthPx
		local halfY = (viewport:GetHeight() / 2) / heightPx
		for _, zone in pairs(continent.zones) do
			local inView = zone.maxX >= playerX - halfX and zone.minX <= playerX + halfX
				and zone.maxY >= playerY - halfY and zone.minY <= playerY + halfY
			if inView and not zone.pieces then
				BuildZone(zone)
			elseif zone.pieces then
				SetZoneVisible(zone, inView)
			end
		end
	end

	local facing = GetPlayerFacing()
	if facing and not IsSecret(facing) then
		arrow:SetRotation(facing)
		arrow:Show()
	else
		arrow:Hide()
	end
end

local function GetDot(index)
	local dot = dots[index]
	if not dot then
		dot = {
			outline = overlay:CreateTexture(nil, "OVERLAY", nil, 1),
			fill = overlay:CreateTexture(nil, "OVERLAY", nil, 2),
		}
		dot.outline:SetTexture(DOT_TEXTURE)
		dot.outline:SetVertexColor(0, 0, 0, 0.9)
		dot.outline:SetSize(10, 10)
		dot.fill:SetTexture(DOT_TEXTURE)
		dot.fill:SetSize(7, 7)
		dots[index] = dot
	end
	return dot
end

local function UpdateDots()
	if not (continent and playerX) then
		return
	end
	local used = 0
	local inRaid = IsInRaid()
	local count = inRaid and GetNumGroupMembers() or GetNumSubgroupMembers()
	local prefix = inRaid and "raid" or "party"
	local widthPx, heightPx = continent.width * scale, continent.height * scale
	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and not ns.IsPlayerUnit(unit) and UnitIsConnected(unit) then
			local position = C_Map.GetPlayerMapPosition(continent.id, unit)
			local x, y
			if position then
				x, y = position:GetXY()
			end
			if x and not (IsSecret(x) or IsSecret(y)) then
				local dx, dy = (x - playerX) * widthPx, (y - playerY) * heightPx
				if IsInsideView(dx, dy, 5) then
					used = used + 1
					local dot = GetDot(used)
					local _, class = UnitClass(unit)
					local color = class and not IsSecret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
					dot.fill:SetVertexColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
					dot.outline:SetPoint("CENTER", viewport, "CENTER", dx, -dy)
					dot.fill:SetPoint("CENTER", viewport, "CENTER", dx, -dy)
					dot.outline:Show()
					dot.fill:Show()
				end
			end
		end
	end
	for i = used + 1, #dots do
		dots[i].outline:Hide()
		dots[i].fill:Hide()
	end

	-- Your corpse while you are dead.
	local corpsePosition = UnitIsDeadOrGhost("player") and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition(continent.id)
	local cx, cy
	if corpsePosition then
		cx, cy = corpsePosition:GetXY()
	end
	if cx and not (IsSecret(cx) or IsSecret(cy)) then
		local dx, dy = (cx - playerX) * widthPx, (cy - playerY) * heightPx
		if IsInsideView(dx, dy, 8) then
			corpse:SetPoint("CENTER", viewport, "CENTER", dx, -dy)
			corpse:Show()
			return
		end
	end
	corpse:Hide()
end

-- While open: move the map often, the dots less often, and re-check the location
-- now and then (events cover most changes; this is a safety net).
local positionTimer, dotsTimer, checkTimer = 0, 0, 0
local function OnUpdate(_, elapsed)
	positionTimer = positionTimer + elapsed
	dotsTimer = dotsTimer + elapsed
	checkTimer = checkTimer + elapsed
	if checkTimer >= CHECK_INTERVAL then
		checkTimer = 0
		if not RefreshLocation(true) then
			return -- Minimap.lua switches to the magnified minimap
		end
	end
	if positionTimer >= POSITION_INTERVAL then
		positionTimer = 0
		if not continent or not ReadPlayerPosition() then
			RefreshLocation(true)
			return
		end
		UpdateMap()
	end
	if dotsTimer >= DOTS_INTERVAL then
		dotsTimer = 0
		UpdateDots()
	end
end

-- Shape ----------------------------------------------------------------------------

local function UpdateRingSize()
	if ring and ring.ratio then
		ring:SetSize(container:GetWidth() * ring.ratio, container:GetHeight() * ring.ratio)
	end
end

function Module:UpdateShape()
	if not container then
		return
	end
	local square = ns.Minimap:IsSquare()
	for _, m in ipairs({ mask, detailMask }) do
		m:SetTexture(square and SQUARE_MASK or ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	end
	if square then
		if not squareFrame then
			squareFrame = ns.Minimap.CreateBronzeSquareFrame(viewport, container, true)
			squareFrame:SetFrameLevel(viewport:GetFrameLevel() + 10)
		end
		squareFrame:Show()
		if ring then
			ring:Hide()
		end
	else
		if squareFrame then
			squareFrame:Hide()
		end
		ring:Show()
	end
end

-- Frames ---------------------------------------------------------------------------

local lastLeftUpTime
local function OnMouseUp(_, button)
	if button ~= "LeftButton" then
		return
	end
	local now = GetTime()
	if lastLeftUpTime and now - lastLeftUpTime <= DOUBLE_CLICK_WINDOW then
		lastLeftUpTime = nil
		ns.Minimap:Toggle()
	else
		lastLeftUpTime = now
	end
end

local function OnMouseWheel(_, delta)
	local steps = zoomSteps + (delta > 0 and 1 or -1)
	local newScale = ScaleAt(steps)
	if newScale < MIN_SCALE or newScale > MAX_SCALE then
		return
	end
	zoomSteps, scale = steps, newScale
	if ns.db then
		ns.db.wideMapZoomSteps = steps
	end
	Layout()
	UpdateMap()
	UpdateDots()
	ShowScaleLabel()
end

local function CreateFrames()
	container = CreateFrame("Frame", nil, UIParent)
	container:SetFrameStrata("MEDIUM")
	container:SetFrameLevel(20)
	container:SetClampedToScreen(true)
	container:EnableMouse(true)
	container:EnableMouseWheel(true)
	container:Hide()
	container:SetScript("OnMouseUp", OnMouseUp)
	container:SetScript("OnMouseWheel", OnMouseWheel)
	container:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Wide map")
		GameTooltip:AddLine("Scroll to zoom. Double-click to return to the minimap.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	container:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	container:SetScript("OnSizeChanged", UpdateRingSize)

	viewport = CreateFrame("Frame", nil, container)
	viewport:SetAllPoints(container)
	viewport:SetClipsChildren(true)

	canvas = CreateFrame("Frame", nil, viewport)
	canvas:SetSize(1, 1)
	canvas:SetPoint("TOPLEFT", viewport, "CENTER")

	-- The mask lives on the canvas (with the textures it masks) but follows the window.
	mask = canvas:CreateMaskTexture()
	mask:SetAllPoints(viewport)
	mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")

	local background = canvas:CreateTexture(nil, "BACKGROUND", nil, -8)
	background:SetAllPoints(viewport)
	background:SetColorTexture(BACKGROUND_COLOR[1], BACKGROUND_COLOR[2], BACKGROUND_COLOR[3], 1)
	background:AddMaskTexture(mask)

	-- The minimap pictures: above the painted map, moving with the same canvas.
	detailLayer = CreateFrame("Frame", nil, viewport)
	detailLayer:SetAllPoints(viewport)
	detailLayer:SetFrameLevel(canvas:GetFrameLevel() + 1)
	detailLayer:Hide()
	detailMask = detailLayer:CreateMaskTexture()
	detailMask:SetAllPoints(viewport)
	detailMask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	local sea = detailLayer:CreateTexture(nil, "BACKGROUND")
	sea:SetAllPoints(viewport)
	sea:SetColorTexture(SEA_COLOR[1], SEA_COLOR[2], SEA_COLOR[3], 1)
	sea:AddMaskTexture(detailMask)

	overlay = CreateFrame("Frame", nil, viewport)
	overlay:SetAllPoints(viewport)
	overlay:SetFrameLevel(viewport:GetFrameLevel() + 5)

	arrow = overlay:CreateTexture(nil, "OVERLAY", nil, 4)
	arrow:SetTexture(ARROW_TEXTURE)
	arrow:SetSize(22, 22)
	arrow:SetPoint("CENTER", viewport, "CENTER")

	corpse = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
	corpse:SetTexture(CORPSE_TEXTURE)
	corpse:SetSize(14, 14)
	corpse:Hide()

	scaleLabel = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	scaleLabel:SetPoint("BOTTOM", viewport, "BOTTOM", 0, 14)
	scaleLabel:Hide()

	-- Round frame art: the minimap's own ring, scaled with the window.
	local decoration = CreateFrame("Frame", nil, container)
	decoration:SetAllPoints(container)
	decoration:SetFrameLevel(viewport:GetFrameLevel() + 10)
	ring = decoration:CreateTexture(nil, "OVERLAY")
	local ringInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(RING_ATLAS)
	if ringInfo then
		ring:SetAtlas(RING_ATLAS)
		ring.ratio = (ringInfo.width or NATIVE_MAP_SIZE) / NATIVE_MAP_SIZE
	else
		ring.ratio = nil
	end
	ring:SetPoint("CENTER", container, "CENTER")
	UpdateRingSize()

	container:SetScript("OnUpdate", OnUpdate)
end

-- Size animation ----------------------------------------------------------------------

local tween = { fromW = 0, fromH = 0, toW = 0, toH = 0, elapsed = 0 }
local tweenDriver = CreateFrame("Frame")

local function StopTween()
	tweenDriver:SetScript("OnUpdate", nil)
end

local function OnTweenUpdate(_, elapsed)
	tween.elapsed = tween.elapsed + elapsed
	local progress = math.min(tween.elapsed / TWEEN_DURATION, 1)
	local eased = progress * progress * (3 - 2 * progress)
	container:SetSize(tween.fromW + (tween.toW - tween.fromW) * eased, tween.fromH + (tween.toH - tween.fromH) * eased)
	if progress >= 1 then
		StopTween()
		if tween.onFinish then
			tween.onFinish()
		end
	end
end

local function ResizeTo(width, height, instant, onFinish)
	StopTween()
	tween.onFinish = onFinish
	if instant then
		container:SetSize(width, height)
		if onFinish then
			onFinish()
		end
		return
	end
	tween.fromW, tween.fromH = container:GetSize()
	tween.toW, tween.toH, tween.elapsed = width, height, 0
	tweenDriver:SetScript("OnUpdate", OnTweenUpdate)
end

local function FinishClose()
	container:Hide()
	ns.Minimap:SetNativeHidden(false)
end

-- Public API ---------------------------------------------------------------------------

-- Can the wide map be drawn where the player is right now?
function Module:IsAvailable()
	if not container then
		return false
	end
	return RefreshLocation(false)
end

-- Open (or resize, if already open) the wide map at `factor` times the minimap's
-- size, anchored at the minimap's outer corner. Returns false if it can't open.
function Module:Open(factor, instant)
	if not RefreshLocation(false) then
		return false
	end
	local wasShown = container:IsShown() and isOpen
	if not wasShown then
		local corner, x, y, width, height = ns.Minimap:GetScreenRect()
		if not corner then
			return false
		end
		baseWidth, baseHeight = width, height
		container:ClearAllPoints()
		container:SetPoint(corner, UIParent, "BOTTOMLEFT", x, y)
		if not container:IsShown() then
			container:SetSize(width, height)
		end
		ChooseScale()
		layoutScale = nil
		self:UpdateShape()
		container:Show()
		ns.Minimap:SetNativeHidden(true)
	end
	isOpen = true
	wantWidth, wantHeight = baseWidth * factor, baseHeight * factor
	Layout()
	UpdateMap()
	UpdateDots()
	ResizeTo(wantWidth, wantHeight, instant)
	return true
end

-- The "Detailed wide map" setting changed.
function Module:OnDetailChanged()
	if isOpen then
		ChooseScale()
		Layout()
		UpdateMap()
		UpdateDots()
	end
end

-- Close the wide map, shrinking it back over the minimap first unless instant.
function Module:Close(instant)
	isOpen = false
	if not (container and container:IsShown()) then
		return
	end
	ResizeTo(baseWidth, baseHeight, instant, FinishClose)
end

-- Watch zone and indoor/outdoor changes (only while the map is expanded) so the
-- expanded view can switch between the wide map and the magnified minimap.
-- MAP_EXPLORATION_UPDATED is always registered (it is rare): newly explored areas
-- are drawn the next time the wide map shows that zone.
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event)
	if event == "MAP_EXPLORATION_UPDATED" then
		if continent and continent.id == currentZoneID then
			UnloadContinent() -- Zephras Isle: rebuilt by the next RefreshLocation
		elseif continent then
			for _, zone in pairs(continent.zones) do
				if zone.pieces then
					ReleasePieces(zone.pieces)
					zone.pieces = nil
					zone.visible = nil
				end
			end
		end
		if not watching then
			return
		end
	end
	RefreshLocation(true)
end)

local WATCH_EVENTS = {
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
	"PLAYER_ENTERING_WORLD", "MINIMAP_UPDATE_ZOOM",
}

function Module:SetWatching(enabled)
	enabled = enabled and true or false
	if enabled == watching then
		return
	end
	watching = enabled
	for _, event in ipairs(WATCH_EVENTS) do
		if enabled then
			eventFrame:RegisterEvent(event)
		else
			eventFrame:UnregisterEvent(event)
		end
	end
end

function Module:OnEnable()
	CreateFrames()
	if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("MAP_EXPLORATION_UPDATED") then
		eventFrame:RegisterEvent("MAP_EXPLORATION_UPDATED")
	end
end

ns:RegisterModule(Module)
