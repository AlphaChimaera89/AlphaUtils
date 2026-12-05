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
--   * Each node as a badge: a leaf for herbs, a rock for ore, in the game's difficulty colour.
--     It covers the minimap's own yellow dot. Point at one to see what it is, the skill it
--     needs and how far away it is. When the game hides a node's name from addons (see
--     GatheringScan.lua) the badge is light grey: its difficulty can't be known.
--   * A thin dotted line that crawls along the shortest walk through the nodes, starting at
--     you and ending at the last node. It is worked out again whenever a node appears or
--     disappears, and when a clearly shorter walk turns up as you move. Nodes your skill is too
--     low for (red) are left out.
--
-- HOW (the same way as the map window)
--   * The real minimap is moved into the radar (LiveIcons.lua), so its icons update live. The
--     game's "Rotate Minimap" setting is switched on while the radar is open and put back
--     afterwards. The minimap ignores the mouse here, so clicks and the camera work through
--     the radar; only the node badges answer the mouse, for their tooltip, and even they let
--     clicks through.
--   * Outdoors, the ground is drawn from the game's own minimap pictures (MinimapTiles.lua), so
--     it reaches as far as the outer circle. Each picture's four corners are put exactly where
--     its corners are in the world, turned with you (SetVertexOffset), so neighbours share
--     their edges and the ground is seamless. In caves and anywhere those pictures can't be
--     used, the minimap's own ground shows instead.
--     (OpenMap's stitched pictures are only for maps zoomed far out, which the radar never is.)
--   * Where the nodes are is found by GatheringScan.lua; the walk by GatheringRoute.lua.
--
-- The radar ignores the mouse, so it can't be double-clicked into the map window. While the map
-- window is open the radar can't be turned on.
--
-- Nothing runs while the radar is off. While it is on, one OnUpdate draws it every frame.

local _, ns = ...

local Radar = {}
ns.GatheringRadar = Radar

local DETECTION_YARDS = 100      -- how far away the minimap shows nodes: the inner ring
local RING_RADIUS = 125          -- pixels: the inner ring's radius on the screen (never changes)
local EDGE_ROOM = 1.1            -- at 100% the outer circle is this much wider than needed
local LOOK_REACH = 1.3           -- nodes are looked for up to this many times the ring
local PIXELS_PER_YARD = RING_RADIUS / DETECTION_YARDS
local TILE_YARDS = 1600 / 3      -- ground covered by one minimap picture
-- Yards the minimap reaches at each zoom outdoors (as in LiveIcons.lua).
local OUTDOOR_REACH = { 700 / 3, 200, 500 / 3, 400 / 3, 100, 200 / 3 }
-- Underground cities: the minimap pictures there show the ground above the city.
local NO_DETAIL_ZONES = { [1455] = true, [1458] = true } -- Ironforge, Undercity
local CHECK_INTERVAL = 0.5       -- seconds between checks of where you are (indoors and so on)
local REROUTE_INTERVAL = 1       -- seconds between looks for a shorter walk
local SHORTER_ENOUGH = 0.95      -- a new walk must be this much shorter to replace the old one
local TURN_PAUSE = 1.5           -- radians per second: turning faster pauses the search
-- The circles are drawn in short pieces of a band picture, bent round. Pixels the band
-- reaches outside and inside each circle (its pictures are made for exactly these sizes):
local OUTER_OUT, OUTER_IN, OUTER_PIECES = 5, 7, 128
local RING_OUT, RING_IN, RING_PIECES = 4, 4, 96
local STUD_SIZE, LEAD_STUD_SIZE = 12, 15
local DOT_SPACING = 10           -- pixels between the route's dots
local DOT_SPEED = 16             -- pixels per second the dots crawl
local DOT_SIZE = 4
local MAX_DOTS = 200
local ICON_SIZE = 22             -- a node's badge, which is also the area that shows its tooltip
local NODE_GAP = 13              -- pixels kept free of dots around each node's badge
local PLAYER_GAP = 7             -- ... and around you
local TOOLTIP_REFRESH = 0.25     -- seconds between tooltip updates (the distance changes)

local TEXTURES = "Interface\\AddOns\\AlphaUtilsV2\\Textures\\"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local BADGES = { herb = TEXTURES .. "NodeHerb", ore = TEXTURES .. "NodeOre", any = TEXTURES .. "NodeAny" }

-- A texture's corners, for SetVertexOffset (the game's UPPER_LEFT_VERTEX and so on).
local UPPER_LEFT, LOWER_LEFT, UPPER_RIGHT, LOWER_RIGHT = 1, 2, 3, 4

-- Frame levels above the radar. LiveIcons.lua puts the minimap 10 above the host.
local LEVEL_GROUND, LEVEL_HOST, LEVEL_OVERLAY, LEVEL_PINS = 1, 2, 40, 50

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

local radar, ground, groundMask, host, overlay, pinLayer
local playerDot, playerOutline
local rings = {}                  -- [name] = the pieces of a circle
local studs = {}
local tiles, freeTiles = {}, {}   -- [column * 64 + row] = ground picture
local tilesWorld                  -- the game map the pictures are for
local icons, dots = {}, {}
local pins, freePins = {}, {}     -- [node] = its tooltip area

local wanted = false              -- should the radar be on?
local active = false              -- is it on?
local mode                        -- "map" (drawn ground) or "live" (the minimap's own ground)
local savedRotate                 -- "Rotate Minimap" before the radar changed it, or nil
local savedMouse                  -- did the minimap take the mouse before?
local route = {}                  -- the nodes in walking order
local routeDirty = true
local lastFacing
local checkTimer, rerouteTimer, tooltipTimer = 0, 0, 0
local view = {}                   -- where you are and which way the radar faces; see ReadView

local function Clamp(value, low, high)
	return math.max(low, math.min(high, tonumber(value) or low))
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
		return nil
	end
	local facing = 0
	if IsRotating() then
		facing = ns.World.GetFacing()
		if not facing then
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

-- Nodes, tooltips and the route -------------------------------------------------------------

local COLORS = ns.GatheringData.COLORS

-- A node's difficulty colour name; "unknown" when the game hides its name.
local function Difficulty(node)
	if not node.info then
		return "unknown"
	end
	return ns.GatheringData.GetDifficulty(node.info)
end

local function Distance(node)
	local north, west = node.x - view.x, node.y - view.y
	return math.sqrt(north * north + west * west)
end

local function ShowTooltip(pin)
	local node = pin.node
	if not (node and view.x) then
		return
	end
	local info = node.info
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	if info then
		local difficulty = Difficulty(node)
		local color = COLORS[difficulty]
		local rank, skillName = ns.GatheringData.GetSkill(info.skill)
		local skill = skillName or info.profession
		GameTooltip:AddLine(node.name, color[1], color[2], color[3])
		if difficulty == "red" then
			GameTooltip:AddLine(string.format("Needs %s %d (you have %d)", skill, info.needs, rank), 1, 0.1, 0.1)
			GameTooltip:AddLine("Left out of the route until you can gather it.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:AddLine(string.format("%s %d", skill, info.needs), 1, 1, 1)
		end
	else
		-- The game hides the name from addons. It can still be shown, just not read; if even
		-- that fails, say what kind of node it is. (A hidden text can't be compared with nil,
		-- but "if hidden" is allowed: only nil counts as false.)
		local color = COLORS.unknown
		local shown = node.hidden and pcall(GameTooltip.AddLine, GameTooltip, node.hidden, color[1], color[2], color[3])
		if not shown then
			GameTooltip:AddLine(ns.GatheringData.KIND_NAMES[node.kind] or "Node", color[1], color[2], color[3])
		end
		GameTooltip:AddLine("The game hides this node's name from addons, so its difficulty can't be shown.", 0.8, 0.8, 0.8, true)
	end
	GameTooltip:AddLine(string.format("%d yards away", math.floor(Distance(node) + 0.5)), 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

local function HidePin(node, pin)
	pins[node] = nil
	pin.node = nil
	pin:Hide()
	if GameTooltip:IsOwned(pin) then
		GameTooltip:Hide()
	end
	freePins[#freePins + 1] = pin
end

-- A node's tooltip area. It answers the mouse for the tooltip only; clicks go through it.
local function TakePin(node)
	local pin = pins[node]
	if pin then
		return pin
	end
	pin = table.remove(freePins)
	if not pin then
		pin = CreateFrame("Frame", nil, pinLayer)
		pin:SetSize(ICON_SIZE, ICON_SIZE)
		pin:EnableMouseMotion(true)
		pin:SetScript("OnEnter", ShowTooltip)
		pin:SetScript("OnLeave", function(self)
			if GameTooltip:IsOwned(self) then
				GameTooltip:Hide()
			end
		end)
	end
	pin.node = node
	pin:Show()
	pins[node] = pin
	return pin
end

local function NewIcon(index)
	local icon = overlay:CreateTexture(nil, "OVERLAY", nil, 4)
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icons[index] = icon
	return icon
end

local function NewDot(index)
	local dot = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
	dot:SetTexture(CIRCLE)
	dot:SetSize(DOT_SIZE, DOT_SIZE)
	dot:SetVertexColor(1, 0.92, 0.6, 0.9)
	dots[index] = dot
	return dot
end

local seenNodes = {}

local function DrawNodes(outer)
	local count = 0
	wipe(seenNodes)
	for _, node in ipairs(ns.GatheringScan:GetNodes()) do
		local x, y = ToRadar(node.x, node.y)
		if x * x + y * y <= outer * outer then
			count = count + 1
			local icon = icons[count] or NewIcon(count)
			local file = BADGES[node.kind] or BADGES.any
			if icon.file ~= file then
				icon:SetTexture(file)
				icon.file = file
			end
			local color = COLORS[Difficulty(node)]
			icon:SetVertexColor(color[1], color[2], color[3], 1)
			icon:SetPoint("CENTER", radar, "CENTER", x, y)
			icon:Show()
			TakePin(node):SetPoint("CENTER", radar, "CENTER", x, y)
			seenNodes[node] = true
		end
	end
	for i = count + 1, #icons do
		icons[i]:Hide()
	end
	for node, pin in pairs(pins) do
		if not seenNodes[node] then
			HidePin(node, pin)
		end
	end
end

local function WalkLength(nodes)
	local total, x, y = 0, view.x, view.y
	for _, node in ipairs(nodes) do
		total = total + math.sqrt((node.x - x) ^ 2 + (node.y - y) ^ 2)
		x, y = node.x, node.y
	end
	return total
end

-- Work out the walk. `force`: the nodes changed, so take the new walk whatever it is.
-- Otherwise keep the current walk unless the new one is clearly shorter (no flip-flopping).
local function UpdateRoute(force)
	local points = {}
	for _, node in ipairs(ns.GatheringScan:GetNodes()) do
		if Difficulty(node) ~= "red" then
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

local function HideNodes()
	for _, icon in ipairs(icons) do
		icon:Hide()
	end
	for _, dot in ipairs(dots) do
		dot:Hide()
	end
	for node, pin in pairs(pins) do
		HidePin(node, pin)
	end
end

-- Asking the minimap where the nodes are --------------------------------------------------------

local probe = {}

local function ReadProbe()
	local reach = ns.LiveIcons:GetReach()
	local x, y = Minimap:GetCenter()
	local half = Minimap:GetWidth() / 2
	if not x or reach <= 0 or half <= 0 then
		return nil
	end
	probe.x, probe.y, probe.cos, probe.sin = view.x, view.y, view.cos, view.sin
	probe.cx, probe.cy, probe.scale = x, y, Minimap:GetEffectiveScale()
	probe.unitsPerYard = half / reach
	probe.reachUnits = half
	probe.probeUnits = math.min(reach, DETECTION_YARDS * LOOK_REACH) * probe.unitsPerYard
	return probe
end

-- The smallest turn from one facing to another, in radians.
local function TurnBetween(a, b)
	return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
end

local function Search(elapsed)
	local turning = lastFacing ~= nil and TurnBetween(view.facing, lastFacing) > TURN_PAUSE * math.max(elapsed, 0.001)
	lastFacing = view.facing
	if turning or not ns.LiveIcons:IsSettled() then
		return
	end
	local found = ReadProbe()
	if found and ns.GatheringScan:Update(found) then
		routeDirty = true
	end
end

-- Every frame ----------------------------------------------------------------------------------

local function OnUpdate(_, elapsed)
	checkTimer, rerouteTimer, tooltipTimer = checkTimer + elapsed, rerouteTimer + elapsed, tooltipTimer + elapsed
	if checkTimer >= CHECK_INTERVAL then
		checkTimer = 0
		if ns.LiveIcons:WasTaken() then
			-- Another addon took the minimap; leave it alone and turn off.
			Radar:SetActive(false)
			return
		end
		RefreshMode()
		ns.LiveIcons:SweepChildren()
	end
	if not ns.Minimap.CanModify() then
		return -- the game has locked the minimap (another addon made it protected); wait
	end
	local outer = OuterRadius()
	ns.LiveIcons:PlaceOnMap(PIXELS_PER_YARD, 0, 0, outer, outer)
	if not ReadView() then
		HideTiles()
		HideNodes()
		return
	end
	if mode == "map" then
		DrawTiles(outer)
	end
	Search(elapsed)
	if routeDirty then
		UpdateRoute(true)
	elseif rerouteTimer >= REROUTE_INTERVAL then
		rerouteTimer = 0
		UpdateRoute(false)
	end
	DrawNodes(outer)
	DrawRoute(outer)
	if tooltipTimer >= TOOLTIP_REFRESH then
		tooltipTimer = 0
		for _, pin in pairs(pins) do
			if GameTooltip:IsOwned(pin) then
				ShowTooltip(pin)
			end
		end
	end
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

	pinLayer = CreateFrame("Frame", nil, radar)
	pinLayer:SetAllPoints(radar)
	pinLayer:SetFrameLevel(radar:GetFrameLevel() + LEVEL_PINS)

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

-- Turning on and off -----------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local WATCH_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED" }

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
	savedMouse = Minimap:IsMouseEnabled()
	Minimap:EnableMouse(false)
	if not SwitchRotationOn() then
		ns:RunAfterCombat("gatheringRotation", function()
			if active then
				SwitchRotationOn()
			end
		end)
	end
	ns.QuestIcons:SetMinimapIconsParked(true) -- Questie's minimap icons would catch clicks
	ns.GatheringScan:Reset()
	ns.GatheringData.ForgetSkills()
	route, routeDirty, lastFacing = {}, true, nil
	checkTimer, rerouteTimer, tooltipTimer = 0, 0, 0
	RefreshMode()
	for _, event in ipairs(WATCH_EVENTS) do
		eventFrame:RegisterEvent(event)
	end
	return true
end

local function Close()
	for _, event in ipairs(WATCH_EVENTS) do
		eventFrame:UnregisterEvent(event)
	end
	active = false
	HideNodes()
	HideTiles()
	ns.GatheringScan:Reset()
	route = {}
	ns.QuestIcons:SetMinimapIconsParked(false)
	if savedMouse ~= nil then
		Minimap:EnableMouse(savedMouse)
		savedMouse = nil
	end
	ns.LiveIcons:Restore()
	PutRotationBack()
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

-- "/alphautils gather check": what the minimap has answered since the radar opened, so that a
-- problem in game can be told apart (no answers at all, hidden names, other names...).
function Radar:PrintCheck()
	local say = "|cff33ff99AlphaUtils:|r "
	if not active then
		print(say .. "Gathering Assist is off. Turn it on, stand near some herbs or ore for a few seconds, then type /alphautils gather check again.")
		return
	end
	local s = ns.GatheringScan:GetStats()
	print(say .. string.format("Spots asked: %d. Empty: %d. Node names: %d. Hidden names: %d (%d left out). Other names: %d. Unreadable: %d.",
		s.probes, s.empty, s.named, s.hidden, s.hiddenLeftOut, s.other, s.unreadable))
	local herb, ore = ns.GatheringData.GetTrackedKinds()
	local tracking = (herb and ore) and "Find Herbs and Find Minerals" or (herb and "Find Herbs") or (ore and "Find Minerals") or "no gathering tracking"
	local note = ""
	if s.paused == "gamepad" then
		note = " Paused while the gamepad cursor is shown."
	elseif s.paused == "missing" then
		note = " This game version lacks the functions needed to find nodes."
	end
	print(say .. string.format("Tracking: %s. Nodes on the radar: %d. Mode: %s.%s", tracking, #ns.GatheringScan:GetNodes(), mode == "map" and "drawn ground" or "minimap ground", note))
	if #s.names > 0 or #s.otherNames > 0 then
		local seen = #s.names > 0 and table.concat(s.names, ", ") or "no node names"
		if #s.otherNames > 0 then
			seen = seen .. "; not nodes: " .. table.concat(s.otherNames, ", ")
		end
		print(say .. "Seen: " .. seen)
	end
end

eventFrame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGOUT" then
		-- The game saves "Rotate Minimap" when you log out; give it back its old value first.
		if savedRotate then
			pcall(SetCVar, "rotateMinimap", savedRotate)
			ns.db.gathering.restoreRotate = nil
		end
	elseif event == "SKILL_LINES_CHANGED" then
		ns.GatheringData.ForgetSkills()
		routeDirty = true
	elseif active then
		RefreshMode()
	end
end)

function Radar:OnEnable()
	eventFrame:RegisterEvent("PLAYER_LOGOUT")
	-- The game closed while the radar was open last time: put "Rotate Minimap" back.
	PutRotationBack()
end

ns:RegisterModule(Radar)
