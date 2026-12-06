-- AlphaUtils V2: GatheringRadar.lua
-- Gathering Assist: a round radar in the middle of the screen that turns with you.
-- Turned on and off with the AlphaUtils button on the minimap (MinimapButton.lua).
--
-- WHAT IT SHOWS
--   * A dot in the middle: you. Straight up is the way you face.
--   * The outer circle: a bronze band with four studs (the top one, a little bigger, is ahead).
--   * The inner ring: how far away the minimap shows nodes (DETECTION_YARDS). It is always the
--     same size on the screen. The "Radar size" setting only makes the outer circle bigger,
--     which shows more land around the ring at the same scale; nothing is zoomed. Both lines
--     keep their thickness at every size.
--   * The ground, see-through as set in the settings ("Terrain transparency").
--   * The minimap's own yellow dots for herbs and ore.
--   * A thin dotted line that crawls along the shortest walk through the nodes on the route,
--     starting at you and ending at the last node.
--
-- THE ROUTE
-- WoW: Forever doesn't tell addons where nodes are, so you show the radar: point at a dot inside
-- the inner ring and the game shows its own tooltip with the node's name, and the dot joins the
-- route (GatheringNodes.lua). While Alt is held (to aim an Alt-click), no new dot joins; letting
-- go of Alt carries on. The walk is worked out again whenever a node joins or leaves, and when
-- a clearly shorter walk turns up as you move. A node leaves the route when:
--   * you gather it (your Herb Gathering or Mining finishes right next to it),
--   * you point at its spot and nothing is there any more,
--   * you move so far away that it leaves the inner ring, or
--   * you Alt-click its dot (Alt-click the spot again to put it back).
-- The game doesn't say when someone else takes a node or it disappears; it stays on the route
-- until you point at its empty spot or Alt-click it.
-- Nodes the game names to addons and your skill is too low for (red) are left out of the walk;
-- when it hides the names (as it normally does on Forever) their difficulty can't be known.
-- While the radar is open, quest and town markers are switched off (GatheringMarkers.lua), so
-- pointing at them can't add them by mistake. Your group's dots and your own arrow are left out.
--
-- HOW (the same way as the map window)
--   * The real minimap is moved into the radar (LiveIcons.lua), so its icons update live. The
--     game's "Rotate Minimap" setting is switched on while the radar is open and put back
--     afterwards.
--   * The mouse: the minimap notices it (for the tooltip) but lets clicks and the camera through.
--     While Alt is held it takes left clicks too, for Alt-click. The mouse wheel is left to the
--     camera. While the mouse is over the radar's minimap, the game world under it doesn't react
--     to the mouse (no gather cursor or world tooltip there).
--   * Outdoors, the ground is drawn from the game's own minimap pictures (MinimapTiles.lua), so
--     it reaches as far as the outer circle. Each picture's four corners are put exactly where
--     its corners are in the world, turned with you (SetVertexOffset), so neighbours share
--     their edges and the ground is seamless. In caves and anywhere those pictures can't be
--     used, the minimap's own ground shows instead.
--     (OpenMap's stitched pictures are only for maps zoomed far out, which the radar never is.)
--   * The walk is worked out by GatheringRoute.lua.
--
-- The radar can't be double-clicked into the map window. While the map window is open the radar
-- can't be turned on.
--
-- Nothing runs while the radar is off. While it is on, one OnUpdate draws it every frame.

local _, ns = ...

local Radar = {}
ns.GatheringRadar = Radar

local Nodes = ns.GatheringNodes

local DETECTION_YARDS = 100      -- how far away the minimap shows nodes: the inner ring
local RING_RADIUS = 125          -- pixels: the inner ring's radius on the screen (never changes)
local EDGE_ROOM = 1.1            -- at 100% the outer circle is this much wider than needed
local PIXELS_PER_YARD = RING_RADIUS / DETECTION_YARDS
local TILE_YARDS = 1600 / 3      -- ground covered by one minimap picture
-- Yards the minimap reaches at each zoom outdoors (as in LiveIcons.lua).
local OUTDOOR_REACH = { 700 / 3, 200, 500 / 3, 400 / 3, 100, 200 / 3 }
-- Underground cities: the minimap pictures there show the ground above the city.
local NO_DETAIL_ZONES = { [1455] = true, [1458] = true } -- Ironforge, Undercity
local CHECK_INTERVAL = 0.5       -- seconds between checks of where you are (indoors and so on)
local REROUTE_INTERVAL = 1       -- seconds between looks for a shorter walk
local SHORTER_ENOUGH = 0.95      -- a new walk must be this much shorter to replace the old one
local TURN_PAUSE = 1.5           -- radians per second: turning faster pauses reading the mouse
-- The circles are drawn in short pieces of a band picture, bent round. Pixels the band
-- reaches outside and inside each circle (its pictures are made for exactly these sizes):
local OUTER_OUT, OUTER_IN, OUTER_PIECES = 5, 7, 128
local RING_OUT, RING_IN, RING_PIECES = 4, 4, 96
local STUD_SIZE, LEAD_STUD_SIZE = 12, 15
local DOT_SPACING = 10           -- pixels between the route's dots
local DOT_SPEED = 16             -- pixels per second the dots crawl
local DOT_SIZE = 4
local MAX_DOTS = 200
local NODE_GAP = 9               -- pixels kept free of dots around each node (its minimap dot)
local PLAYER_GAP = 7             -- ... and around you

-- Pointing at the minimap's dots.
local HOVER_INTERVAL = 0.05      -- seconds between looks at what the mouse is on
local SAME_NODE_PIXELS = 10      -- a dot pointed at this close to a node is that node
local EMPTY_PIXELS = 4           -- resting this close to a node with nothing under the mouse...
local EMPTY_SECONDS = 0.4        -- ...for this long means the node is gone
local CENTRE_GAP = 10            -- pixels: a hidden name this close to the middle is your arrow
local GROUP_GAP = 13             -- ... and this close to a group member, their dot
local GROUP_INTERVAL = 0.2       -- seconds between reads of where your group is
local GATHER_REACH = 10          -- yards: a gather this close to a node took that node
local FORGET_MARGIN = 1.05       -- nodes beyond the inner ring by more than this are dropped
local KEEP_YARDS = DETECTION_YARDS * FORGET_MARGIN -- ... so dots farther away can't be added
-- Herb Gathering and Mining, the spells cast when you gather (other ranks share the name).
local GATHER_SPELLS = { 2366, 2575 }

local TEXTURES = "Interface\\AddOns\\AlphaUtilsV2\\Textures\\"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- A texture's corners, for SetVertexOffset (the game's UPPER_LEFT_VERTEX and so on).
local UPPER_LEFT, LOWER_LEFT, UPPER_RIGHT, LOWER_RIGHT = 1, 2, 3, 4

-- Frame levels above the radar. LiveIcons.lua puts the minimap 10 above the host.
local LEVEL_GROUND, LEVEL_HOST, LEVEL_OVERLAY = 1, 2, 40

-- At 100% the outer circle must hold the widest zoom that still reaches the ring, so that
-- the minimap (which can't be cut off) fits inside it.
local function SmallestReachOverRing()
	local fit
	for _, reach in ipairs(OUTDOOR_REACH) do
		if reach >= DETECTION_YARDS and (not fit or reach < fit) then
			fit = reach
		end
	end
	return fit or DETECTION_YARDS
end
local BASE_RADIUS = SmallestReachOverRing() * PIXELS_PER_YARD * EDGE_ROOM

local radar, ground, groundMask, host, overlay
local playerDot, playerOutline
local rings = {}                  -- [name] = the pieces of a circle
local studs = {}
local tiles, freeTiles = {}, {}   -- [column * 64 + row] = ground picture
local tilesWorld                  -- the game map the pictures are for
local dots = {}

local wanted = false              -- should the radar be on?
local active = false              -- is it on?
local mode                        -- "map" (drawn ground) or "live" (the minimap's own ground)
local savedRotate                 -- "Rotate Minimap" before the radar changed it, or nil
local savedMouse, savedWheel      -- the minimap's mouse and mouse wheel before the radar
local canPoint = false            -- the minimap can notice the mouse without taking clicks
local clickable = false           -- the minimap takes left clicks (while Alt is held)
local route = {}                  -- the nodes in walking order
local routeDirty = true
local lastFacing
local checkTimer, rerouteTimer, hoverTimer, groupTimer = 0, 0, 0, 0
local view = {}                   -- where you are and which way the radar faces; see ReadView

local function Clamp(value, low, high)
	return math.max(low, math.min(high, tonumber(value) or low))
end

-- A value that can be used: not hidden (checked first: a hidden value can't be compared) and not nil.
local function Known(value)
	return not ns.IsSecret(value) and value ~= nil
end

-- The outer circle's radius in pixels.
local function OuterRadius()
	return BASE_RADIUS * Clamp(ns.db.gathering.scale, 100, 200) / 100
end

local function TerrainAlpha()
	return 1 - Clamp(ns.db.gathering.terrainTransparency, 0, 100) / 100
end

local function IsRotating()
	if C_Minimap and C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored() then
		return false
	end
	return GetCVar("rotateMinimap") == "1"
end

-- Where you are: view.world, view.x (yards north), view.y (yards west), and the way the radar
-- faces: view.facing with its cos and sin. Nil where the game hides your position.
local function ReadView()
	local world, x, y = ns.World.GetPlayer()
	if not world then
		view.x = nil
		return nil
	end
	local facing = 0
	if IsRotating() then
		facing = ns.World.GetFacing()
		if not facing then
			view.x = nil
			return nil
		end
	end
	view.world, view.x, view.y, view.facing = world, x, y, facing
	view.cos, view.sin = math.cos(facing), math.sin(facing)
	return view
end

-- Where a world place is on the radar: pixels right and up from the middle.
local function ToRadar(x, y)
	local north, west = x - view.x, y - view.y
	return (north * view.sin - west * view.cos) * PIXELS_PER_YARD, (north * view.cos + west * view.sin) * PIXELS_PER_YARD
end

-- The world place `right` and `up` pixels from the radar's middle (the other way round).
local function ToWorld(right, up)
	local north = (right * view.sin + up * view.cos) / PIXELS_PER_YARD
	local west = (up * view.sin - right * view.cos) / PIXELS_PER_YARD
	return view.x + north, view.y + west
end

-- Pictures with their corners placed one by one ------------------------------------------------

local function NewQuad(parent, layer, subLevel)
	local tex = parent:CreateTexture(nil, layer, nil, subLevel)
	if tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false)
		tex:SetTexelSnappingBias(0)
	end
	return tex
end

-- Give a picture a box of this size; PlaceQuad then moves the box's corners.
local function SizeQuad(tex, width, height)
	tex.halfW, tex.halfH = width / 2, height / 2
	tex:SetSize(width, height)
end

-- Put a picture's corners at four points, in pixels from the radar's middle: its upper left,
-- lower left, upper right and lower right corner. Neighbours given the same corner points meet
-- exactly, with no gap and no overlap.
local function PlaceQuad(tex, ulx, uly, llx, lly, urx, ury, lrx, lry)
	local cx, cy = (ulx + llx + urx + lrx) / 4, (uly + lly + ury + lry) / 4
	local hw, hh = tex.halfW, tex.halfH
	tex:SetPoint("CENTER", radar, "CENTER", cx, cy)
	tex:SetVertexOffset(UPPER_LEFT, ulx - cx + hw, uly - cy - hh)
	tex:SetVertexOffset(LOWER_LEFT, llx - cx + hw, lly - cy + hh)
	tex:SetVertexOffset(UPPER_RIGHT, urx - cx - hw, ury - cy - hh)
	tex:SetVertexOffset(LOWER_RIGHT, lrx - cx - hw, lry - cy + hh)
end

-- Circles ------------------------------------------------------------------------------

-- A circle made of `count` pieces of a band picture: the picture's top edge goes round the
-- outside (radius + outside), its bottom edge round the inside (radius - inside).
local function DrawRing(name, file, radius, outside, inside, count, subLevel)
	local pieces = rings[name]
	if not pieces then
		pieces = {}
		rings[name] = pieces
	end
	local rOut, rIn = radius + outside, radius - inside
	local step = 2 * math.pi / count
	for i = 1, count do
		local tex = pieces[i]
		if not tex then
			tex = NewQuad(overlay, "OVERLAY", subLevel)
			tex:SetTexture(file, "CLAMP", "CLAMP", "LINEAR")
			pieces[i] = tex
		end
		local c0, s0 = math.cos((i - 1) * step), math.sin((i - 1) * step)
		local c1, s1 = math.cos(i * step), math.sin(i * step)
		SizeQuad(tex, rOut * step, outside + inside)
		PlaceQuad(tex, rOut * c0, rOut * s0, rIn * c0, rIn * s0, rOut * c1, rOut * s1, rIn * c1, rIn * s1)
		tex:Show()
	end
end

local function Layout()
	local outer = OuterRadius()
	radar:SetSize(2 * outer, 2 * outer)
	DrawRing("ring", TEXTURES .. "RingInner", RING_RADIUS, RING_OUT, RING_IN, RING_PIECES, 0)
	DrawRing("outer", TEXTURES .. "RingOuter", outer, OUTER_OUT, OUTER_IN, OUTER_PIECES, 1)
	-- Studs on top, right, bottom and left; the one on top marks the way you face.
	for i = 1, 4 do
		local stud = studs[i]
		if not stud then
			stud = overlay:CreateTexture(nil, "OVERLAY", nil, 2)
			stud:SetTexture(TEXTURES .. "RingStud")
			studs[i] = stud
		end
		local angle = math.pi / 2 * i -- i = 1 is the top one
		local size = i == 1 and LEAD_STUD_SIZE or STUD_SIZE
		stud:SetSize(size, size)
		stud:SetPoint("CENTER", radar, "CENTER", math.floor(math.cos(angle) * outer * 1000 + 0.5) / 1000, math.floor(math.sin(angle) * outer * 1000 + 0.5) / 1000)
		stud:Show()
	end
end

-- Ground ---------------------------------------------------------------------------------

local function HideTiles()
	for key, tex in pairs(tiles) do
		tex:Hide()
		freeTiles[#freeTiles + 1] = tex
		tiles[key] = nil
	end
end

local function NewTile()
	local tex = NewQuad(ground, "ARTWORK")
	local size = TILE_YARDS * PIXELS_PER_YARD
	SizeQuad(tex, size, size)
	tex:AddMaskTexture(groundMask)
	return tex
end

-- Where a corner of the picture grid is on the radar. Edge `row` runs along the top of picture
-- row `row`; edge `col` along the left of picture column `col`. Column 32 starts at world Y 0
-- and row 32 at world X 0; both count the other way. Whole numbers only, so two pictures that
-- share a corner get exactly the same point.
local function Corner(col, row)
	return ToRadar((32 - row) * TILE_YARDS, (32 - col) * TILE_YARDS)
end

local usedTiles = {}

-- Draw the minimap pictures under the radar, turned with it.
local function DrawTiles(outer)
	local list = ns.MinimapTiles and ns.MinimapTiles[view.world]
	if tilesWorld ~= view.world then
		HideTiles()
		tilesWorld = view.world
	end
	if not list then
		HideTiles()
		return
	end
	local reach = outer / PIXELS_PER_YARD + TILE_YARDS * 0.71 -- a picture this far off can still touch the circle
	local c0 = math.max(0, math.floor(32 - (view.y + reach) / TILE_YARDS))
	local c1 = math.min(63, math.floor(32 - (view.y - reach) / TILE_YARDS))
	local r0 = math.max(0, math.floor(32 - (view.x + reach) / TILE_YARDS))
	local r1 = math.min(63, math.floor(32 - (view.x - reach) / TILE_YARDS))
	wipe(usedTiles)
	for col = c0, c1 do
		for row = r0, r1 do
			local key = col * 64 + row
			local file = list[key]
			local north = (32 - row - 0.5) * TILE_YARDS
			local west = (32 - col - 0.5) * TILE_YARDS
			local dn, dw = north - view.x, west - view.y
			if file and dn * dn + dw * dw <= reach * reach then
				local tex = tiles[key]
				if not tex then
					tex = table.remove(freeTiles) or NewTile()
					-- CLAMP: the picture's edge dots run right up to its edge, no fading out.
					tex:SetTexture(file, "CLAMP", "CLAMP", "LINEAR")
					tex:Show()
					tiles[key] = tex
				end
				-- The picture's top left is its north-west corner.
				local ulx, uly = Corner(col, row)
				local llx, lly = Corner(col, row + 1)
				local urx, ury = Corner(col + 1, row)
				local lrx, lry = Corner(col + 1, row + 1)
				PlaceQuad(tex, ulx, uly, llx, lly, urx, ury, lrx, lry)
				usedTiles[key] = true
			end
		end
	end
	for key, tex in pairs(tiles) do
		if not usedTiles[key] then
			tex:Hide()
			freeTiles[#freeTiles + 1] = tex
			tiles[key] = nil
		end
	end
end

-- Drawn ground or the minimap's own, with the transparency from the settings.
local function ApplyGround()
	local alpha = TerrainAlpha()
	if mode == "map" then
		ground:SetAlpha(alpha)
		ground:Show()
		ns.LiveIcons:SetGroundAlpha(0)
	else
		HideTiles()
		ground:Hide()
		ns.LiveIcons:SetGroundAlpha(alpha)
	end
end

local function WantedMode()
	if IsIndoors() then
		return "live"
	end
	local world = ns.World.GetPlayer()
	if not (world and ns.MinimapTiles and ns.MinimapTiles[world]) then
		return "live"
	end
	local _, zoneID = ns.World.GetPlayerRoot()
	if zoneID and NO_DETAIL_ZONES[zoneID] then
		return "live"
	end
	return "map"
end

local function RefreshMode()
	mode = WantedMode()
	ApplyGround() -- every time, in case combat blocked it before
end

-- The route ----------------------------------------------------------------------------------

local function NewDot(index)
	local dot = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
	dot:SetTexture(CIRCLE)
	dot:SetSize(DOT_SIZE, DOT_SIZE)
	dot:SetVertexColor(1, 0.92, 0.6, 0.9)
	dots[index] = dot
	return dot
end

local function WalkLength(nodes)
	local total, x, y = 0, view.x, view.y
	for _, node in ipairs(nodes) do
		total = total + math.sqrt((node.x - x) ^ 2 + (node.y - y) ^ 2)
		x, y = node.x, node.y
	end
	return total
end

-- Is this node too hard for you? Only known when the game names it to addons.
local function IsRed(node)
	return node.info ~= nil and ns.GatheringData.GetDifficulty(node.info) == "red"
end

-- Work out the walk. `force`: the nodes changed, so take the new walk whatever it is.
-- Otherwise keep the current walk unless the new one is clearly shorter (no flip-flopping).
local function UpdateRoute(force)
	local points = {}
	for _, node in ipairs(Nodes:GetNodes()) do
		if not IsRed(node) then
			points[#points + 1] = node
		end
	end
	local better = {}
	for i, index in ipairs(ns.GatheringRoute.Order({ x = view.x, y = view.y }, points)) do
		better[i] = points[index]
	end
	if force or #better ~= #route or WalkLength(better) < WalkLength(route) * SHORTER_ENOUGH then
		route = better
	end
	routeDirty = false
end

-- The dots, from you through each node of the walk. They crawl forward along it.
local function DrawRoute(outer)
	local count = 0
	local phase = (GetTime() * DOT_SPEED) % DOT_SPACING
	local fromX, fromY, travelled = 0, 0, 0
	local limit = (outer - 2) * (outer - 2)
	for i, node in ipairs(route) do
		local toX, toY = ToRadar(node.x, node.y)
		local dx, dy = toX - fromX, toY - fromY
		local length = math.sqrt(dx * dx + dy * dy)
		if length > 0 then
			local startGap = i == 1 and PLAYER_GAP or NODE_GAP
			local s = (phase - travelled) % DOT_SPACING
			while s < length and count < MAX_DOTS do
				if s >= startGap and length - s >= NODE_GAP then
					local x, y = fromX + dx * s / length, fromY + dy * s / length
					if x * x + y * y <= limit then
						count = count + 1
						local dot = dots[count] or NewDot(count)
						dot:SetPoint("CENTER", radar, "CENTER", x, y)
						dot:Show()
					end
				end
				s = s + DOT_SPACING
			end
		end
		travelled = travelled + length
		fromX, fromY = toX, toY
	end
	for i = count + 1, #dots do
		dots[i]:Hide()
	end
end

local function HideRoute()
	for _, dot in ipairs(dots) do
		dot:Hide()
	end
end

-- Pointing at the minimap's dots ------------------------------------------------------------

-- What happened since the radar opened, for "/alphautils gather check".
local stats = {}
local function ResetStats()
	stats.hidden, stats.named, stats.leftOut, stats.other = 0, 0, 0, 0
	stats.added, stats.gone, stats.gathered, stats.unreadable = 0, 0, 0, 0
end
ResetStats()

-- node: the node the mouse rests on with nothing there; since: from when.
-- last: what was under the mouse the last time (counts only go up when it changes).
local hover = {}

-- Where your group members are on the radar: x1, y1, x2, y2, ... in pixels.
local groupSpots = {}
local groupUnknown = false        -- a nearby member's place can't be read

local function ReadGroup()
	wipe(groupSpots)
	groupUnknown = false
	local inGroup = IsInGroup()
	if not Known(inGroup) or not inGroup then
		groupUnknown = not Known(inGroup)
		return
	end
	local raid = IsInRaid()
	if not Known(raid) then
		groupUnknown = true
		return
	end
	local count = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
	if not Known(count) or type(count) ~= "number" then
		groupUnknown = true
		return
	end
	local root = ns.World.GetPlayerRoot()
	for i = 1, math.min(count, raid and 40 or 4) do
		local unit = (raid and "raid" or "party") .. i
		if not ns.IsPlayerUnit(unit) then
			local x, y
			if root then
				local fx, fy = ns.World.GetUnitOnMap(unit, root)
				if fx then
					local _, wx, wy = ns.World.MapToWorld(root, fx, fy)
					x, y = wx, wy
				end
			end
			if x then
				local right, up = ToRadar(x, y)
				groupSpots[#groupSpots + 1] = right
				groupSpots[#groupSpots + 1] = up
			else
				-- Members far away aren't on the minimap; one close by that can't be placed is.
				local visible = UnitIsVisible(unit)
				if not Known(visible) or visible then
					groupUnknown = true
				end
			end
		end
	end
end

-- Could a hidden name at this spot (pixels from the radar's middle) be a node, rather than
-- your own arrow or a group member's dot?
local function CouldBeNode(right, up)
	if groupUnknown or right * right + up * up < CENTRE_GAP * CENTRE_GAP then
		return false
	end
	for i = 1, #groupSpots, 2 do
		local dx, dy = groupSpots[i] - right, groupSpots[i + 1] - up
		if dx * dx + dy * dy <= GROUP_GAP * GROUP_GAP then
			return false
		end
	end
	return true
end

-- The mouse, in pixels right and up from the radar's middle.
local function MouseOnRadar()
	local cx, cy = radar:GetCenter()
	if not cx then
		return nil
	end
	local x, y = GetCursorPosition()
	local scale = radar:GetEffectiveScale()
	return x / scale - cx, y / scale - cy
end

-- Is the mouse on the minimap itself (not on a window in front of it)?
local function MouseOnMinimap()
	if not Minimap:IsVisible() then
		return false
	end
	if Minimap.IsMouseMotionFocus then
		local ok, focus = pcall(Minimap.IsMouseMotionFocus, Minimap)
		if ok and Known(focus) then
			return focus and true or false
		end
	end
	return Minimap:IsMouseOver()
end

-- A name from a tooltip line, without colour codes and pictures.
local function Clean(text)
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
	return text:match("^%s*(.-)%s*$")
end

-- What the minimap's tooltip has for the spot under the mouse:
--   "named", info   a herb or ore whose name the game shows to addons
--   "hidden"        something whose name the game keeps from addons
--   "other"         something that isn't a herb or ore
--   "empty"         nothing
--   "unreadable"    the game wouldn't answer
local function ReadMouseover()
	local ok, data = pcall(C_TooltipInfo.GetMinimapMouseover)
	if not ok then
		return "unreadable"
	end
	-- A hidden value can't even be compared, so that is checked first every time.
	if ns.IsSecret(data) then
		return "hidden"
	end
	if data == nil then
		return "empty"
	end
	if type(data) ~= "table" then
		return "unreadable"
	end
	local lines = data.lines
	if ns.IsSecret(lines) then
		return "hidden"
	end
	if type(lines) ~= "table" then
		return "empty"
	end
	local hidden, other = false, false
	for i = 1, #lines do
		local line = lines[i]
		if ns.IsSecret(line) then
			hidden = true
		elseif type(line) == "table" then
			local text = line.leftText
			if ns.IsSecret(text) then
				hidden = true
			elseif type(text) == "string" then
				-- Icons on top of each other share one line, one name per row.
				for part in text:gmatch("[^\n]+") do
					local name = Clean(part)
					local info = ns.GatheringData.Find(name)
					if info then
						return "named", info
					elseif name ~= "" then
						other = true
					end
				end
			end
		end
	end
	if hidden then
		return "hidden"
	end
	return other and "other" or "empty"
end

local function ForgetEmpty()
	hover.node, hover.since = nil, nil
end

-- Nothing is under the mouse at (x, y). Resting on a node's spot for a moment means it is gone.
local function CheckEmpty(x, y, now)
	local node = Nodes:Find(x, y, EMPTY_PIXELS / PIXELS_PER_YARD)
	if not node then
		ForgetEmpty()
	elseif hover.node ~= node then
		hover.node, hover.since = node, now
	elseif now - hover.since >= EMPTY_SECONDS then
		Nodes:Remove(node)
		stats.gone = stats.gone + 1
		ForgetEmpty()
	end
end

local function Learn(x, y, kind, name, info)
	local reach = SAME_NODE_PIXELS / PIXELS_PER_YARD
	if IsAltKeyDown() and not Nodes:Find(x, y, reach) then
		-- Alt is held to aim an Alt-click: dots the mouse passes over don't join the route until
		-- Alt is let go. Nodes already on it are still followed.
		return
	end
	if Nodes:Learn(x, y, reach, kind, name, info) == "added" then
		stats.added = stats.added + 1
	end
end

-- Look at what the mouse is on. `steady`: the radar isn't turning quickly and the minimap has
-- settled (its dots can lag behind while it turns or changes zoom).
local function ReadHover(now, steady)
	if not (canPoint and steady and MouseOnMinimap()) then
		ForgetEmpty()
		hover.last = nil
		return
	end
	local right, up = MouseOnRadar()
	-- Only dots inside the inner ring: one beyond it would be dropped again at once, and so would
	-- the spot of one taken off there with Alt-click, which would then come straight back.
	local reach = math.min(ns.LiveIcons:GetReach(), KEEP_YARDS) * PIXELS_PER_YARD
	if not right or right * right + up * up > reach * reach then
		ForgetEmpty()
		hover.last = nil
		return
	end
	local found, info = ReadMouseover()
	local fresh = found ~= hover.last -- the mouse has just come onto something new
	hover.last = found
	local x, y = ToWorld(right, up)
	if found == "empty" then
		CheckEmpty(x, y, now)
		return
	end
	ForgetEmpty()
	if found == "named" then
		stats.named = stats.named + (fresh and 1 or 0)
		Learn(x, y, info.kind, info.name, info)
	elseif found == "hidden" then
		stats.hidden = stats.hidden + (fresh and 1 or 0)
		local kind = ns.GatheringData.GetTrackedKind()
		if kind and CouldBeNode(right, up) then
			Learn(x, y, kind)
		elseif fresh then
			stats.leftOut = stats.leftOut + 1
		end
	elseif found == "other" then
		stats.other = stats.other + (fresh and 1 or 0)
	else
		stats.unreadable = stats.unreadable + (fresh and 1 or 0)
	end
end

-- The smallest turn from one facing to another, in radians.
local function TurnBetween(a, b)
	return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
end

-- The minimap's mouse -----------------------------------------------------------------------

-- Let the minimap take left clicks (while Alt is held) or not.
local function SetClickable(on)
	on = (on and canPoint) and true or false
	if clickable == on or not ns.Minimap.CanModify() then
		return
	end
	clickable = on
	Minimap:SetMouseClickEnabled(on)
end

local function TakeMouse()
	savedMouse, savedWheel = Minimap:IsMouseEnabled(), Minimap:IsMouseWheelEnabled()
	Minimap:EnableMouseWheel(false) -- the wheel zooms the camera, not the minimap
	canPoint = Minimap.SetMouseMotionEnabled ~= nil and Minimap.SetMouseClickEnabled ~= nil
	clickable = false
	if canPoint then
		Minimap:SetMouseMotionEnabled(true)  -- pointing shows the game's tooltip
		Minimap:SetMouseClickEnabled(false)  -- clicks and the camera go through
		SetClickable(IsAltKeyDown())
	else
		Minimap:EnableMouse(false)
	end
end

local function GiveMouseBack()
	if savedMouse ~= nil then
		Minimap:EnableMouse(savedMouse)
	end
	if savedWheel ~= nil then
		Minimap:EnableMouseWheel(savedWheel)
	end
	savedMouse, savedWheel, canPoint, clickable = nil, nil, false, false
end

-- Every frame ----------------------------------------------------------------------------------

local function OnUpdate(_, elapsed)
	checkTimer, rerouteTimer = checkTimer + elapsed, rerouteTimer + elapsed
	hoverTimer, groupTimer = hoverTimer + elapsed, groupTimer + elapsed
	if checkTimer >= CHECK_INTERVAL then
		checkTimer = 0
		if ns.LiveIcons:WasTaken() then
			-- Another addon took the minimap; leave it alone and turn off.
			Radar:SetActive(false)
			return
		end
		RefreshMode()
		ns.LiveIcons:SweepChildren()
		if view.x then
			Nodes:DropBeyond(view.x, view.y, KEEP_YARDS, GetTime())
		end
	end
	if not ns.Minimap.CanModify() then
		return -- the game has locked the minimap (another addon made it protected); wait
	end
	local outer = OuterRadius()
	ns.LiveIcons:PlaceOnMap(PIXELS_PER_YARD, 0, 0, outer, outer)
	if not ReadView() then
		HideTiles()
		HideRoute()
		ForgetEmpty()
		return
	end
	if mode == "map" then
		DrawTiles(outer)
	end
	local turning = lastFacing ~= nil and TurnBetween(view.facing, lastFacing) > TURN_PAUSE * math.max(elapsed, 0.001)
	lastFacing = view.facing
	if groupTimer >= GROUP_INTERVAL then
		groupTimer = 0
		ReadGroup()
	end
	if hoverTimer >= HOVER_INTERVAL then
		hoverTimer = 0
		ReadHover(GetTime(), not turning and ns.LiveIcons:IsSettled())
	end
	if Nodes:TakeChanged() then
		routeDirty = true
	end
	if routeDirty then
		UpdateRoute(true)
	elseif rerouteTimer >= REROUTE_INTERVAL then
		rerouteTimer = 0
		UpdateRoute(false)
	end
	DrawRoute(outer)
end

local function CreateFrames()
	radar = CreateFrame("Frame", nil, UIParent)
	radar:SetFrameStrata("LOW")
	radar:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	radar:EnableMouse(false)
	radar:Hide()

	ground = CreateFrame("Frame", nil, radar)
	ground:SetAllPoints(radar)
	ground:SetFrameLevel(radar:GetFrameLevel() + LEVEL_GROUND)
	groundMask = ground:CreateMaskTexture()
	groundMask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	groundMask:SetAllPoints(radar)

	host = CreateFrame("Frame", nil, radar)
	host:SetAllPoints(radar)
	host:SetFrameLevel(radar:GetFrameLevel() + LEVEL_HOST)

	overlay = CreateFrame("Frame", nil, radar)
	overlay:SetAllPoints(radar)
	overlay:SetFrameLevel(radar:GetFrameLevel() + LEVEL_OVERLAY)

	playerOutline = overlay:CreateTexture(nil, "OVERLAY", nil, 6)
	playerOutline:SetTexture(CIRCLE)
	playerOutline:SetVertexColor(0, 0, 0, 0.9)
	playerOutline:SetSize(11, 11)
	playerOutline:SetPoint("CENTER", radar, "CENTER", 0, 0)
	playerDot = overlay:CreateTexture(nil, "OVERLAY", nil, 7)
	playerDot:SetTexture(CIRCLE)
	playerDot:SetSize(7, 7)
	playerDot:SetPoint("CENTER", radar, "CENTER", 0, 0)

	radar:SetScript("OnUpdate", OnUpdate)
end

-- "Rotate Minimap" ----------------------------------------------------------------------------
-- Switched on while the radar is open. The old value is also kept in the saved settings, so
-- it can be put back at the next login if the game closed while the radar was open.

local function SwitchRotationOn()
	local before = GetCVar("rotateMinimap")
	if before == "1" then
		return true
	end
	if pcall(SetCVar, "rotateMinimap", "1") and GetCVar("rotateMinimap") == "1" then
		savedRotate = before or "0"
		ns.db.gathering.restoreRotate = savedRotate
		return true
	end
	return false
end

local function PutRotationBack()
	local value = savedRotate or ns.db.gathering.restoreRotate
	if value == nil or active then
		return -- nothing to put back, or the radar was opened again meanwhile (it puts it back when it closes)
	end
	if pcall(SetCVar, "rotateMinimap", value) and GetCVar("rotateMinimap") == value then
		savedRotate, ns.db.gathering.restoreRotate = nil, nil
	else
		ns:RunAfterCombat("gatheringRotation", PutRotationBack)
	end
end

-- Quest and town markers (GatheringMarkers.lua) --------------------------------------------------

local function HideMarkers()
	if active and not ns.GatheringMarkers:Hide() then
		ns:RunAfterCombat("gatheringMarkers", HideMarkers)
	end
end

local function PutMarkersBack()
	if not active and not ns.GatheringMarkers:Restore() then
		ns:RunAfterCombat("gatheringMarkers", PutMarkersBack)
	end
end

-- Turning on and off -----------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local WATCH_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "MODIFIER_STATE_CHANGED" }

local function Open()
	if ns.LiveIcons:IsEmbedded() or ns.Minimap:IsExpanded() then
		return false -- the map window has the minimap
	end
	if not radar then
		CreateFrames()
	end
	ns.MinimapButton:RememberHome()
	Layout()
	radar:Show()
	if not ns.LiveIcons:Embed(host, nil, { rotate = true, round = true }) then
		radar:Hide()
		return false
	end
	active = true
	TakeMouse()
	if not SwitchRotationOn() then
		ns:RunAfterCombat("gatheringRotation", function()
			if active then
				SwitchRotationOn()
			end
		end)
	end
	HideMarkers()
	ns.QuestIcons:SetMinimapIconsParked(true) -- Questie's minimap icons would catch clicks
	Nodes:Reset()
	ns.GatheringData.ForgetSkills()
	ResetStats()
	ForgetEmpty()
	hover.last = nil
	route, routeDirty, lastFacing = {}, true, nil
	checkTimer, rerouteTimer, hoverTimer, groupTimer = 0, 0, 0, GROUP_INTERVAL
	RefreshMode()
	for _, event in ipairs(WATCH_EVENTS) do
		eventFrame:RegisterEvent(event)
	end
	eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	return true
end

local function Close()
	for _, event in ipairs(WATCH_EVENTS) do
		eventFrame:UnregisterEvent(event)
	end
	eventFrame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	active = false
	HideRoute()
	HideTiles()
	Nodes:Reset()
	route = {}
	ns.QuestIcons:SetMinimapIconsParked(false)
	GiveMouseBack()
	ns.LiveIcons:Restore()
	PutRotationBack()
	PutMarkersBack()
	radar:Hide()
end

-- Bring the radar to the state that was asked for, waiting for combat to end if the game has
-- locked the minimap.
local function Sync()
	if wanted == active then
		return
	end
	if not ns.Minimap.CanModify() then
		ns:RunAfterCombat("gatheringRadar", Sync)
		return
	end
	if wanted then
		if not Open() then
			wanted = false
		end
	else
		Close()
	end
	ns.MinimapButton:Update()
end

function Radar:SetActive(on)
	wanted = on and true or false
	Sync()
end

function Radar:Toggle()
	self:SetActive(not wanted)
end

function Radar:IsActive()
	return active
end

-- A Gathering Assist setting changed.
function Radar:OnSettingsChanged()
	if active then
		Layout()
		ApplyGround()
	end
end

-- A click on the minimap while the radar has it (Minimap.lua sends these here; the minimap only
-- takes clicks while Alt is held). Alt-click takes a node off the route, or puts it back.
function Radar:OnMinimapClick(button)
	if not (active and view.x and button == "LeftButton" and IsAltKeyDown()) then
		return
	end
	local right, up = MouseOnRadar()
	if not right then
		return
	end
	local x, y = ToWorld(right, up)
	local result = Nodes:Toggle(x, y, SAME_NODE_PIXELS / PIXELS_PER_YARD)
	if result and SOUNDKIT then
		PlaySound(result == "removed" and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

-- The extra line for the minimap's tooltip on the radar, or nil.
function Radar:GetHoverHint()
	if not (active and view.x and canPoint) then
		return nil
	end
	local right, up = MouseOnRadar()
	if not right then
		return nil
	end
	local x, y = ToWorld(right, up)
	local reach = SAME_NODE_PIXELS / PIXELS_PER_YARD
	if Nodes:Find(x, y, reach) then
		return "Alt-click: take it off the route"
	elseif Nodes:IsSkipped(x, y, reach) then
		return "Alt-click: put it back on the route"
	end
	return nil
end

-- "/alphautils gather check": what Gathering Assist has seen since the radar opened, so that a
-- problem in game can be told apart (no dots pointed at, all left out, and so on).
function Radar:PrintCheck()
	local say = "|cff33ff99AlphaUtils:|r "
	if not active then
		print(say .. "Gathering Assist is off. Turn it on, point at a few herb or ore dots on the radar, then type /alphautils gather check again.")
		return
	end
	local kind = ns.GatheringData.GetTrackedKind()
	local tracking = (kind == "any" and "Find Herbs and Find Minerals") or (kind == "herb" and "Find Herbs") or (kind == "ore" and "Find Minerals") or "no gathering tracking"
	print(say .. string.format("Tracking: %s. Nodes on the route: %d. Taken off with Alt-click: %d. Markers switched off: %d. Mode: %s.",
		tracking, #Nodes:GetNodes(), Nodes:CountSkipped(), ns.GatheringMarkers:CountHidden(), mode == "map" and "drawn ground" or "minimap ground"))
	print(say .. string.format("Dots pointed at: %d with hidden names, %d named (%d added to the route), %d left out (your arrow or group), %d not herbs or ore, %d unreadable. Gone when pointed at again: %d. Gathered: %d.",
		stats.hidden, stats.named, stats.added, stats.leftOut, stats.other, stats.unreadable, stats.gone, stats.gathered))
	if not canPoint then
		print(say .. "This game version can't let the radar notice the mouse, so dots can't be pointed at.")
	end
end

-- Is this one of the spells cast when you gather a herb or ore?
local gatherNames
local function IsGatherSpell(spellID)
	if not Known(spellID) or type(spellID) ~= "number" then
		return false
	end
	for _, id in ipairs(GATHER_SPELLS) do
		if spellID == id then
			return true
		end
	end
	local getName = C_Spell and C_Spell.GetSpellName
	if not getName then
		return false
	end
	if not gatherNames then
		gatherNames = {}
		for _, id in ipairs(GATHER_SPELLS) do
			local ok, name = pcall(getName, id)
			if ok and Known(name) and type(name) == "string" and name ~= "" then
				gatherNames[name] = true
			end
		end
	end
	local ok, name = pcall(getName, spellID)
	return ok and Known(name) and type(name) == "string" and gatherNames[name] == true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LOGOUT" then
		-- The game saves these settings when you log out; give them back their old values first.
		if savedRotate then
			pcall(SetCVar, "rotateMinimap", savedRotate)
			ns.db.gathering.restoreRotate = nil
		end
		if active then
			ns.GatheringMarkers:Restore()
		end
	elseif event == "SKILL_LINES_CHANGED" then
		ns.GatheringData.ForgetSkills()
		routeDirty = true
	elseif event == "MODIFIER_STATE_CHANGED" then
		SetClickable(IsAltKeyDown())
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local _, _, spellID = ...
		if active and view.x and IsGatherSpell(spellID) then
			if Nodes:Gathered(view.x, view.y, GATHER_REACH, GetTime()) then
				stats.gathered = stats.gathered + 1
			end
		end
	elseif active then
		RefreshMode()
	end
end)

function Radar:OnEnable()
	eventFrame:RegisterEvent("PLAYER_LOGOUT")
	-- The game closed while the radar was open last time: put back what it changed.
	PutRotationBack()
	PutMarkersBack()
	-- The hint under the minimap's own tooltip while the radar has the minimap.
	local types = Enum and Enum.TooltipDataType
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and types and types.MinimapMouseover then
		TooltipDataProcessor.AddTooltipPostCall(types.MinimapMouseover, function(tooltip)
			if tooltip ~= GameTooltip or not active then
				return
			end
			local hint = Radar:GetHoverHint()
			if hint then
				tooltip:AddLine(hint, 0.5, 0.8, 1)
				tooltip:Show()
			end
		end)
	end
end

ns:RegisterModule(Radar)
