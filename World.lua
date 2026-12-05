-- AlphaUtils V2: World.lua
-- Where things are in the game world. Shared by the map window, the points of interest
-- and the direction arrow.
--
-- A place is stored as three numbers:
--   * world - which game map it is on (0 = Eastern Kingdoms, 1 = Kalimdor, and so on)
--   * x     - yards north
--   * y     - yards west
-- Only C_Map functions are used, so this works wherever the game's own world map shows
-- your position. It gives nothing inside dungeons, where the game hides positions.

local _, ns = ...

local World = {}
ns.World = World

local UIMAP_CONTINENT = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
local UIMAP_ZONE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

local boxCache = {}  -- [uiMapID] = box, or false when the map has none
local rootCache = {} -- [uiMapID] = { rootID, zoneID, drawable }, or false

-- Where a map lies in the world, in yards:
--   { id = world, north, west (its top-left corner), spanX (north-south size),
--     spanY (east-west size) }
-- Returns nil if the game doesn't say.
function World.GetBox(mapID)
	local cached = boxCache[mapID]
	if cached ~= nil then
		return cached or nil
	end
	local worldID, topLeft = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
	local _, bottomRight = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 1))
	if not (worldID and topLeft and bottomRight) then
		boxCache[mapID] = false
		return nil
	end
	local north, west = topLeft:GetXY()
	local south, east = bottomRight:GetXY()
	if ns.IsSecret(worldID) or ns.IsSecret(north) or ns.IsSecret(south) or ns.IsSecret(west) or ns.IsSecret(east) then
		return nil -- hidden for now; not remembered, so it is asked again later
	end
	-- The game gives (north-south, east-west). If it ever gives them the other way round,
	-- the map's shape shows it.
	local width, height = C_Map.GetMapWorldSize(mapID)
	if width and height and math.abs((north - south) - width) + math.abs((west - east) - height)
		< math.abs((north - south) - height) + math.abs((west - east) - width) then
		north, west, south, east = west, north, east, south
	end
	local box = { id = worldID, north = north, west = west, spanX = north - south, spanY = west - east }
	if box.spanX <= 0 or box.spanY <= 0 then
		boxCache[mapID] = false
		return nil
	end
	boxCache[mapID] = box
	return box
end

-- The game's number for a zone map (maps above it have smaller numbers, maps inside it bigger).
World.ZONE_TYPE = UIMAP_ZONE

-- The world place of a point on a map (0 to 1 across and down).
function World.MapToWorld(mapID, fractionX, fractionY)
	local box = World.GetBox(mapID)
	if not box then
		return nil
	end
	return box.id, box.north - fractionY * box.spanX, box.west - fractionX * box.spanY
end

-- Where a world place is on a map (0 to 1 across and down), or nil if it isn't on that map.
function World.WorldToMap(mapID, world, x, y)
	local box = mapID and World.GetBox(mapID)
	if not box or box.id ~= world then
		return nil
	end
	local fractionX, fractionY = (box.west - y) / box.spanY, (box.north - x) / box.spanX
	if fractionX < 0 or fractionX > 1 or fractionY < 0 or fractionY > 1 then
		return nil
	end
	return fractionX, fractionY
end

-- The top map to measure positions on, for any map the player can be on.
-- Returns rootID, zoneID, drawable:
--   rootID   - the continent, or the zone itself when it is on no continent
--   zoneID   - the zone just below it (may be nil)
--   drawable - true if the map window can draw ground there
function World.Resolve(mapID)
	local cached = rootCache[mapID]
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
				zoneID = id -- ends as the outermost zone below the continent
			end
			id = info.parentMapID
			guard = guard + 1
		end
		if continentID then
			cached = { continentID, zoneID, true }
		elseif zoneID then
			-- A zone on no continent: Zephras Isle (which has minimap pictures, so it can
			-- be drawn) or a battleground (which can't).
			local box = World.GetBox(zoneID)
			local drawable = box and ns.MinimapTiles and ns.MinimapTiles[box.id] and true or false
			cached = { zoneID, zoneID, drawable }
		else
			cached = false
		end
		rootCache[mapID] = cached
	end
	if cached then
		return cached[1], cached[2], cached[3]
	end
end

-- The top map where the player is now: rootID, zoneID, drawable, or nil.
function World.GetPlayerRoot()
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID or ns.IsSecret(mapID) then
		return nil
	end
	return World.Resolve(mapID)
end

-- Where a unit is on a map (0 to 1), or nil when the game hides it.
function World.GetUnitOnMap(unit, mapID)
	local position = C_Map.GetPlayerMapPosition(mapID, unit)
	if not position then
		return nil
	end
	local x, y = position:GetXY()
	if ns.IsSecret(x) or ns.IsSecret(y) or not (x and y) then
		return nil
	end
	return x, y
end

-- Where the player is: world, x, y, or nil.
function World.GetPlayer()
	local rootID = World.GetPlayerRoot()
	if not rootID then
		return nil
	end
	local fractionX, fractionY = World.GetUnitOnMap("player", rootID)
	if not fractionX then
		return nil
	end
	return World.MapToWorld(rootID, fractionX, fractionY)
end

-- The way the player faces, in radians from north, turning left. Nil when hidden.
function World.GetFacing()
	local facing = GetPlayerFacing()
	if not facing or ns.IsSecret(facing) then
		return nil
	end
	return facing
end
