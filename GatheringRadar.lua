-- AlphaUtils V2: GatheringRadar.lua
-- Gathering Assist: a round radar in the middle of the screen that turns with you.
-- Turned on and off with the AlphaUtils button on the minimap (MinimapButton.lua).
--
-- WHAT IT SHOWS
--   * A dot in the middle: you. Straight up is the way you face.
--   * The inner ring: how far away the minimap shows nodes (DETECTION_YARDS). It is always the
--     same size on the screen. The "Radar size" setting only makes the outer circle bigger,
--     which shows more land around the ring at the same scale; nothing is zoomed.
--   * The ground, see-through as set in the settings ("Terrain transparency").
--   * Nodes with their usual icons, each with a ring in the game's difficulty colour. Point at
--     one to see what it is, the skill it needs and how far away it is.
--   * A thin dotted line that crawls along the shortest walk through the nodes, starting at
--     you and ending at the last node. It is worked out again whenever a node appears or
--     disappears, and when a clearly shorter walk turns up as you move. Nodes your skill is too
--     low for (red) are left out.
--
-- HOW (the same way as the map window)
--   * The real minimap is moved into the radar (LiveIcons.lua), so its icons look exactly like
--     on the minimap and update live. The game's "Rotate Minimap" setting is switched on while
--     the radar is open and put back afterwards. The minimap ignores the mouse here, so clicks
--     and the camera work through the radar; only the node icons answer the mouse, for their
--     tooltip, and even they let clicks through.
--   * Outdoors, the ground is drawn from the game's own minimap pictures (MinimapTiles.lua),
--     turned to match, so it reaches as far as the outer circle. In caves and anywhere those
--     pictures can't be used, the minimap's own ground shows instead.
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
-- Turned pictures fade out over their outermost dot, which would leave faint lines between
-- them; each is drawn this much bigger so that its neighbours cover the fade.
local TILE_OVERLAP = 1.005
local ROOT2 = math.sqrt(2)
-- Yards the minimap reaches at each zoom outdoors (as in LiveIcons.lua).
local OUTDOOR_REACH = { 700 / 3, 200, 500 / 3, 400 / 3, 100, 200 / 3 }
-- Underground cities: the minimap pictures there show the ground above the city.
local NO_DETAIL_ZONES = { [1455] = true, [1458] = true } -- Ironforge, Undercity
local CHECK_INTERVAL = 0.5       -- seconds between checks of where you are (indoors and so on)
local REROUTE_INTERVAL = 1       -- seconds between looks for a shorter walk
local SHORTER_ENOUGH = 0.95      -- a new walk must be this much shorter to replace the old one
local TURN_PAUSE = 1.5           -- radians per second: turning faster pauses the search
local CIRCLE_SEGMENTS = 72
local DOT_SPACING = 10           -- pixels between the route's dots
local DOT_SPEED = 16             -- pixels per second the dots crawl
local DOT_SIZE = 4
local MAX_DOTS = 200
local NODE_GAP = 9               -- pixels kept free of dots around each node's icon
local PLAYER_GAP = 7             -- ... and around you
local HALO_SIZE = 24             -- the coloured ring around a node's icon
local PIN_SIZE = 18              -- the area that shows a node's tooltip
local TOOLTIP_REFRESH = 0.25     -- seconds between tooltip updates (the distance changes)

local TEXTURES = "Interface\\AddOns\\AlphaUtilsV2\\Textures\\"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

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
local circles = {}                -- the outer circle and the ring, each a list of line pieces
local tiles, freeTiles = {}, {}   -- [column * 64 + row] = ground picture
local tilesWorld                  -- the game map the pictures are for
local halos, dots = {}, {}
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

-- Circles ------------------------------------------------------------------------------

local function DrawCircle(key, radius, thickness, r, g, b, a, subLevel)
	local lines = circles[key]
	if not lines then
		lines = {}
		circles[key] = lines
	end
	for i = 1, CIRCLE_SEGMENTS do
		local line = lines[i]
		if not line then
			line = overlay:CreateLine(nil, "OVERLAY", nil, subLevel)
			lines[i] = line
		end
		local from, to = (i - 1) / CIRCLE_SEGMENTS * 2 * math.pi, i / CIRCLE_SEGMENTS * 2 * math.pi
		line:SetThickness(thickness)
		line:SetColorTexture(r, g, b, a)
		line:SetStartPoint("CENTER", radar, math.cos(from) * radius, math.sin(from) * radius)
		line:SetEndPoint("CENTER", radar, math.cos(to) * radius, math.sin(to) * radius)
	end
end

local function Layout()
	local outer = OuterRadius()
	radar:SetSize(2 * outer, 2 * outer)
	-- A dark line under each light one, so they show on bright and dark ground alike.
	DrawCircle("outerShadow", outer, 3, 0, 0, 0, 0.45, 0)
	DrawCircle("outer", outer, 1.25, 0.95, 0.93, 0.85, 0.85, 1)
	DrawCircle("ringShadow", RING_RADIUS, 3, 0, 0, 0, 0.35, 0)
	DrawCircle("ring", RING_RADIUS, 1.25, 1, 0.82, 0.35, 0.75, 1)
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
	local tex = ground:CreateTexture(nil, "ARTWORK")
	if tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false)
		tex:SetTexelSnappingBias(0)
	end
	tex:AddMaskTexture(groundMask)
	return tex
end

local usedTiles = {}

-- Draw the minimap pictures under the radar, turned with it. SetRotation turns the picture
-- inside its box and shrinks it to fit any angle, so each box is 1.41 times the picture's
-- size; outside the picture the box is see-through.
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
	local size = TILE_YARDS * PIXELS_PER_YARD * ROOT2 * TILE_OVERLAP
	wipe(usedTiles)
	for col = c0, c1 do
		for row = r0, r1 do
			local key = col * 64 + row
			local file = list[key]
			-- Column 32 starts at world Y 0 and row 32 at world X 0; both count the other way.
			local north = (32 - row - 0.5) * TILE_YARDS
			local west = (32 - col - 0.5) * TILE_YARDS
			local dn, dw = north - view.x, west - view.y
			if file and dn * dn + dw * dw <= reach * reach then
				local tex = tiles[key]
				if not tex then
					tex = table.remove(freeTiles) or NewTile()
					tex:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "LINEAR")
					tex:SetSize(size, size)
					tex:Show()
					tiles[key] = tex
				end
				local x, y = ToRadar(north, west)
				tex:SetPoint("CENTER", radar, "CENTER", x, y)
				tex:SetRotation(-view.facing)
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

local function Difficulty(node)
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
	local difficulty = Difficulty(node)
	local color = COLORS[difficulty]
	local rank, skillName = ns.GatheringData.GetSkill(info.skill)
	local skill = skillName or info.profession
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:AddLine(node.name, color[1], color[2], color[3])
	if difficulty == "red" then
		GameTooltip:AddLine(string.format("Needs %s %d (you have %d)", skill, info.needs, rank), 1, 0.1, 0.1)
		GameTooltip:AddLine("Left out of the route until you can gather it.", 0.8, 0.8, 0.8, true)
	else
		GameTooltip:AddLine(string.format("%s %d", skill, info.needs), 1, 1, 1)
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
		pin:SetSize(PIN_SIZE, PIN_SIZE)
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

local function NewHalo(index)
	local halo = overlay:CreateTexture(nil, "OVERLAY", nil, 2)
	halo:SetTexture(TEXTURES .. "NodeRing")
	halo:SetSize(HALO_SIZE, HALO_SIZE)
	halos[index] = halo
	return halo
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
			local halo = halos[count] or NewHalo(count)
			local color = COLORS[Difficulty(node)]
			halo:SetVertexColor(color[1], color[2], color[3], 0.95)
			halo:SetPoint("CENTER", radar, "CENTER", x, y)
			halo:Show()
			TakePin(node):SetPoint("CENTER", radar, "CENTER", x, y)
			seenNodes[node] = true
		end
	end
	for i = count + 1, #halos do
		halos[i]:Hide()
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
	for _, halo in ipairs(halos) do
		halo:Hide()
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
