-- AlphaUtils V2: MapGround.lua
-- Draws the ground in the map window, using the game's own map pictures. It never opens,
-- hooks or changes the World Map window, so world-map addons are not affected.
--
-- WHAT IT DRAWS (north is always up)
--   * Close up: the game's own minimap pictures (MinimapTiles.lua lists them), so it looks
--     like a bigger minimap. Drawing these by file number is how the addon OpenMap gets its
--     close-up detail.
--   * Zoomed far out: one painted world map. Minimap pictures come in one size only, so shrunk
--     that far they would flicker as you move.
--       - With the addon OpenMap installed: its stitched pictures, shown from OpenMap's own
--         folder (StitchedTiles.lua). Nothing of them is copied into this addon.
--       - Without it: the continent's map, with the areas you have explored drawn over it.
--         Only the areas themselves are drawn, not the zones' paper, so zones don't overlap.
--   * Between the two, one fades into the other.
--
-- WHERE IT WORKS
-- Outdoors on Kalimdor, the Eastern Kingdoms and Zephras Isle. In Ironforge and the
-- Undercity the painted city map is used, because the minimap pictures there show the
-- ground above the city.
--
-- Pictures are loaded as they come near the view and dropped when they leave it.

local _, ns = ...

local Ground = {}
ns.MapGround = Ground

local UIMAP_ZONE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

local EDGE_TRIM = 12             -- art pixels trimmed from each edge of a map picture
local FALLBACK_SCALE = 0.2       -- painted map, when its own detail can't be read
local TILE_YARDS = 1600 / 3      -- ground covered by one minimap picture
local DETAIL_FADE_LOW = 0.17     -- pixels per yard: only the painted map at or below this
local DETAIL_FADE_HIGH = 0.24    -- ... and only the minimap pictures at or above this
local PRELOAD_YARDS = 200        -- load pictures this far outside the view
local MAX_DETAIL_TILES = 200     -- never draw more than this many (huge windows)
-- Underground cities: the minimap pictures there show the ground above the city.
local NO_DETAIL_ZONES = { [1455] = true, [1458] = true } -- Ironforge, Undercity
local PAINTED_FADE_LOW = 0.030   -- pixels per yard: only the continent's map at or below this
local PAINTED_FADE_HIGH = 0.046  -- ... and the zones fully drawn at or above this
local MAX_MISSING = 3            -- OpenMap pictures that may be missing before doing without them
local BACKGROUND_COLOR = { 0.10, 0.12, 0.14 } -- around a map that is not a continent
local OCEAN_COLOR = { 0.50, 0.43, 0.29 }      -- the sea in the continents' maps
local EDGE_FADE_X, EDGE_FADE_Y = 0.07, 0.09   -- how much of a continent's map fades into the sea
local SEA_COLOR = { 0.03, 0.03, 0.03 } -- the open sea in the minimap pictures

local viewport    -- clips everything to the window
local canvas      -- holds every painted map piece; moved so the view is in the middle
local zoneLayer   -- the zones, above the continent's map
local background
local edgeFades = {} -- soften the edges of a continent's map
local detailLayer -- the minimap pictures, above the painted map

local continent   -- { id, width, height, world = box, zones = { [mapID] = zone }, pieces = {} }
local currentZoneID
local scale = FALLBACK_SCALE -- pixels per yard
local layoutScale            -- scale the painted pieces were last placed at

local stitchedBroken = false -- too many of OpenMap's pictures were missing
local freeTextures = {}      -- [parent frame] = unused textures
local detailTiles = {} -- [column * 64 + row] = { tex, col, row }
local freeDetail = {}
local detailRange = {} -- { c0, c1, r0, r1, scale } the pictures were last placed for

-- Painted map pieces ---------------------------------------------------------------

local function SmoothTexture(tex)
	if tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false) -- avoids hairline gaps between pictures
		tex:SetTexelSnappingBias(0)
	end
end

local function AcquireTexture(parent)
	local free = freeTextures[parent]
	local tex = free and table.remove(free)
	if not tex then
		tex = parent:CreateTexture(nil, "BORDER")
		SmoothTexture(tex)
	end
	tex:Show()
	return tex
end

local function ReleaseTexture(tex)
	local parent = tex:GetParent()
	tex:Hide()
	tex:ClearAllPoints()
	freeTextures[parent] = freeTextures[parent] or {}
	table.insert(freeTextures[parent], tex)
end

local function ReleasePieces(pieces)
	for _, piece in ipairs(pieces or {}) do
		ReleaseTexture(piece.tex)
	end
	if pieces then
		wipe(pieces)
	end
end

-- Add the art tiles of a map, trimmed by `trim` art pixels on every side. Piece
-- coordinates are stored as fractions (0-1) of the map's own rectangle. `folder`: pictures to
-- use instead of the game's, where they exist.
local function AddArtPieces(parent, pieces, mapID, trim, folder)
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
				local tex = AcquireTexture(parent)
				local index = row * cols + col + 1
				if not folder or tex:SetTexture(folder .. mapID .. "_" .. index, nil, nil, "TRILINEAR") == false then
					tex:SetTexture(fileID, nil, nil, "TRILINEAR")
				end
				tex:SetTexCoord((x0 - col * tw) / tw, (x1 - col * tw) / tw, (y0 - row * th) / th, (y1 - row * th) / th)
				pieces[#pieces + 1] = { tex = tex, x0 = x0 / w, y0 = y0 / h, x1 = x1 / w, y1 = y1 / h }
			end
		end
	end
	return layer
end

-- Add the explored-area overlays of a zone, the same way Blizzard's world map does
-- (MapExplorationPinMixin:RefreshOverlays in Blizzard_SharedMapDataProviders).
local function AddOverlayPieces(parent, pieces, mapID, layer)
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
						local tex = AcquireTexture(parent)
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

-- An underground city you are in is drawn whole. Of any other zone, only the explored areas.
local function IsWholeZone(zone)
	return zone.id == currentZoneID and NO_DETAIL_ZONES[zone.id] or false
end

local function BuildZone(zone)
	zone.pieces = {}
	zone.whole = IsWholeZone(zone)
	local layer
	if zone.whole then
		layer = AddArtPieces(zoneLayer, zone.pieces, zone.id, EDGE_TRIM)
	else
		local layers = C_Map.GetMapArtLayers(zone.id)
		layer = layers and layers[1]
	end
	AddOverlayPieces(zoneLayer, zone.pieces, zone.id, layer)
	for _, piece in ipairs(zone.pieces) do
		piece.tex:SetDrawLayer(zone.whole and "ARTWORK" or "BORDER", piece.overlay and 1 or 0)
		PlacePiece(piece, zone)
	end
	zone.visible = true
end

local function UnloadZone(zone)
	ReleasePieces(zone.pieces)
	zone.pieces, zone.visible = nil, nil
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

-- OpenMap's stitched map ------------------------------------------------------------------

local openMapThere -- is OpenMap installed? nil until first asked

local function HasOpenMap()
	if openMapThere == nil then
		openMapThere = C_AddOns ~= nil and C_AddOns.DoesAddOnExist ~= nil and C_AddOns.DoesAddOnExist("OpenMap") or false
	end
	return openMapThere and ns.StitchedTiles and not stitchedBroken
end

-- The folder of the zone pictures in your language, or nil if there is none.
local function StitchedFolder()
	local tiles = ns.StitchedTiles
	local language = GetLocale()
	if language:sub(1, 2) == "en" then
		return tiles.zones
	end
	return tiles.languages[language] and tiles.zones .. language .. "\\" or nil
end

-- List the pieces that lie on a continent, or return nil if they can't be used for it.
local function ListStitched(continentID)
	local folder = HasOpenMap() and StitchedFolder()
	if not folder then
		return nil
	end
	local tiles = ns.StitchedTiles
	local columns = tiles.columns[continentID]
	local layers = C_Map.GetMapArtLayers(tiles.worldMap)
	local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(continentID, tiles.worldMap)
	if not (columns and layers and layers[1] and minX and maxX > minX and maxY > minY) then
		return nil
	end
	local stepX, stepY = tiles.units / layers[1].layerWidth, tiles.units / layers[1].layerHeight
	local list = {}
	for _, key in ipairs(tiles.pieces) do
		local col, row = math.floor(key / 256), key % 256
		-- Where it is on the continent, 0 to 1.
		local x0, x1 = (col * stepX - minX) / (maxX - minX), ((col + 1) * stepX - minX) / (maxX - minX)
		local y0, y1 = (row * stepY - minY) / (maxY - minY), ((row + 1) * stepY - minY) / (maxY - minY)
		if col >= columns[1] and col <= columns[2] then
			list[#list + 1] = { file = folder .. col .. "_" .. row, x0 = x0, x1 = x1, y0 = y0, y1 = y1 }
		end
	end
	return #list > 0 and list or nil
end

local function ReleaseStitched(list)
	for _, piece in ipairs(list or {}) do
		if piece.tex then
			ReleaseTexture(piece.tex)
			piece.tex = nil
		end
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
		UnloadZone(zone)
	end
	ReleasePieces(continent.pieces)
	ReleaseStitched(continent.stitched)
	ClearDetail()
	continent = nil
	currentZoneID = nil
end

local function LoadContinent(continentID)
	UnloadContinent()
	local width, height = C_Map.GetMapWorldSize(continentID)
	if not (width and height and width > 0 and height > 0) then
		return
	end
	continent = { id = continentID, width = width, height = height, zones = {}, pieces = {},
		minX = 0, maxX = 1, minY = 0, maxY = 1, world = ns.World.GetBox(continentID) }
	for _, info in ipairs(C_Map.GetMapChildrenInfo(continentID, UIMAP_ZONE) or {}) do
		local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(info.mapID, continentID)
		if minX and maxX > minX and maxY > minY then
			continent.zones[info.mapID] = { id = info.mapID, minX = minX, maxX = maxX, minY = minY, maxY = maxY }
		end
	end
	local info = C_Map.GetMapInfo(continentID)
	continent.isZone = info ~= nil and info.mapType == UIMAP_ZONE -- on no continent (Zephras Isle)
	continent.stitched = not continent.isZone and ListStitched(continentID) or nil
	-- The continent's map underneath everything.
	local layer = AddArtPieces(canvas, continent.pieces, continentID, EDGE_TRIM,
		continent.stitched and ns.StitchedTiles.land)
	if continent.isZone then
		AddOverlayPieces(canvas, continent.pieces, continentID, layer)
	end
	for _, piece in ipairs(continent.pieces) do
		piece.tex:SetDrawLayer("BACKGROUND", piece.overlay and 2 or 1)
	end
	local color = continent.isZone and BACKGROUND_COLOR or OCEAN_COLOR
	background:SetColorTexture(color[1], color[2], color[3], 1)
	for _, fade in ipairs(edgeFades) do
		fade.tex:SetShown(not continent.isZone)
	end
	layoutScale = nil
end

-- Place every loaded piece again after a zoom change.
local function Layout()
	if not continent or layoutScale == scale then
		return
	end
	layoutScale = scale
	for _, piece in ipairs(continent.pieces) do
		PlacePiece(piece, continent)
	end
	for _, fade in ipairs(edgeFades) do
		PlacePiece(fade, continent)
	end
	for _, zone in pairs(continent.zones) do
		for _, piece in ipairs(zone.pieces or {}) do
			PlacePiece(piece, zone)
		end
	end
	for _, piece in ipairs(continent.stitched or {}) do
		if piece.tex then
			PlacePiece(piece, continent)
		end
	end
end

-- Show the zones in view (of the painted map). halfX and halfY are half the view, as a part
-- of the continent.
local function UpdateZones(centerX, centerY, halfX, halfY)
	local function InView(minX, maxX, minY, maxY)
		return maxX >= centerX - halfX and minX <= centerX + halfX and maxY >= centerY - halfY and minY <= centerY + halfY
	end
	local strength = math.max(0, math.min(1, (scale - PAINTED_FADE_LOW) / (PAINTED_FADE_HIGH - PAINTED_FADE_LOW)))
	zoneLayer:SetShown(strength > 0)
	if strength <= 0 then
		return
	end
	zoneLayer:SetAlpha(strength)

	local missing = 0
	for _, piece in ipairs(continent.stitched or {}) do
		local inView = InView(piece.x0, piece.x1, piece.y0, piece.y1)
		if inView and not piece.tex then
			local inset = ns.StitchedTiles.inset
			piece.tex = AcquireTexture(zoneLayer)
			piece.missing = piece.tex:SetTexture(piece.file, nil, nil, "TRILINEAR") == false
			piece.tex:SetTexCoord(inset, 1 - inset, inset, 1 - inset)
			piece.tex:SetDrawLayer("BORDER", 0)
			PlacePiece(piece, continent)
		end
		if piece.missing then
			missing = missing + 1
		end
		if piece.tex then
			piece.tex:SetShown(inView and not piece.missing)
		end
	end
	if missing >= MAX_MISSING then
		stitchedBroken = true -- a different version of OpenMap, perhaps
		ReleaseStitched(continent.stitched)
		continent.stitched = nil
	end

	for _, zone in pairs(continent.zones) do
		local whole = IsWholeZone(zone)
		if zone.pieces and zone.whole ~= whole then
			UnloadZone(zone)
		end
		local inView = (whole or not continent.stitched) and InView(zone.minX, zone.maxX, zone.minY, zone.maxY)
		if inView and not zone.pieces then
			BuildZone(zone)
		elseif zone.pieces then
			SetZoneVisible(zone, inView)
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
	if not (ns.db and ns.db.mapDetail and DetailList()) then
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
		SmoothTexture(tex)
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
local function UpdateDetail(centerX, centerY, halfWidth, halfHeight)
	local strength = DetailStrength()
	local c0, c1, r0, r1
	if strength > 0 then
		local world = continent.world
		local y = world.west - centerX * world.spanY
		local x = world.north - centerY * world.spanX
		local halfY = halfWidth / scale + PRELOAD_YARDS
		local halfX = halfHeight / scale + PRELOAD_YARDS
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

-- Public API -----------------------------------------------------------------------

function Ground:Create(parent)
	viewport = parent
	canvas = CreateFrame("Frame", nil, viewport)
	canvas:SetSize(1, 1)
	canvas:SetPoint("TOPLEFT", viewport, "CENTER")
	canvas:SetFrameLevel(viewport:GetFrameLevel() + 1)
	canvas:Hide()
	background = canvas:CreateTexture(nil, "BACKGROUND", nil, -8)
	background:SetAllPoints(viewport)

	-- The continent's map fades into the sea at its edges.
	local function AddFade(orientation, x0, y0, x1, y1, seaFirst)
		local tex = canvas:CreateTexture(nil, "BACKGROUND", nil, 3)
		tex:SetColorTexture(1, 1, 1, 1)
		local sea = CreateColor(OCEAN_COLOR[1], OCEAN_COLOR[2], OCEAN_COLOR[3], 1)
		local clear = CreateColor(OCEAN_COLOR[1], OCEAN_COLOR[2], OCEAN_COLOR[3], 0)
		tex:SetGradient(orientation, seaFirst and sea or clear, seaFirst and clear or sea)
		edgeFades[#edgeFades + 1] = { tex = tex, x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
	end
	AddFade("HORIZONTAL", 0, 0, EDGE_FADE_X, 1, true)      -- west (left first)
	AddFade("HORIZONTAL", 1 - EDGE_FADE_X, 0, 1, 1, false) -- east
	AddFade("VERTICAL", 0, 0, 1, EDGE_FADE_Y, false)       -- north (bottom first)
	AddFade("VERTICAL", 0, 1 - EDGE_FADE_Y, 1, 1, true)    -- south

	zoneLayer = CreateFrame("Frame", nil, canvas)
	zoneLayer:SetAllPoints(canvas)
	zoneLayer:SetFrameLevel(canvas:GetFrameLevel() + 1)

	-- The minimap pictures: above the painted map, moving with the same canvas.
	detailLayer = CreateFrame("Frame", nil, viewport)
	detailLayer:SetAllPoints(viewport)
	detailLayer:SetFrameLevel(canvas:GetFrameLevel() + 2)
	detailLayer:Hide()
	local sea = detailLayer:CreateTexture(nil, "BACKGROUND")
	sea:SetAllPoints(viewport)
	sea:SetColorTexture(SEA_COLOR[1], SEA_COLOR[2], SEA_COLOR[3], 1)
end

-- Choose which map to draw and which zone the player is in. Returns the continent table
-- (id, width and height in yards, world box), or nil if it can't be drawn.
function Ground:SetLocation(rootID, zoneID)
	if not continent or continent.id ~= rootID then
		LoadContinent(rootID)
	end
	if not continent then
		return nil
	end
	currentZoneID = zoneID
	return continent
end

-- Draw with the point (centerX, centerY) of the continent in the middle, at `newScale`
-- pixels per yard, for a view of twice halfWidth by twice halfHeight pixels.
function Ground:Draw(centerX, centerY, newScale, halfWidth, halfHeight)
	if not continent then
		return
	end
	scale = newScale
	Layout()
	local widthPx, heightPx = continent.width * scale, continent.height * scale
	canvas:ClearAllPoints()
	canvas:SetPoint("TOPLEFT", viewport, "CENTER", -centerX * widthPx, centerY * heightPx)

	-- The painted map is only needed (and loaded) while it shows.
	if UpdateDetail(centerX, centerY, halfWidth, halfHeight) < 1 then
		UpdateZones(centerX, centerY, halfWidth / widthPx, halfHeight / heightPx)
	end
end

function Ground:Hide()
	canvas:Hide()
	detailLayer:Hide()
	ClearDetail()
end

-- Can the close-up minimap pictures be used where the player is?
function Ground:CanShowDetail()
	return CanShowDetail()
end

-- The painted zone map's own scale: one art pixel per screen pixel (sharpest).
function Ground:NaturalScale()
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

-- You explored somewhere new: draw the painted maps again the next time they show.
function Ground:OnExplored()
	if continent and continent.isZone then
		UnloadContinent() -- loaded again by the next SetLocation
	elseif continent then
		for _, zone in pairs(continent.zones) do
			UnloadZone(zone)
		end
	end
end
