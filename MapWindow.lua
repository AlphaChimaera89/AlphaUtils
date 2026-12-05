-- AlphaUtils V2: MapWindow.lua
-- The map window that a double-click on the minimap opens.
--
--   * Size:  drag a corner to change it.
--   * Place: drag the bronze border to move it. Until it has been moved, it opens over the
--            minimap's corner.
--   * Both are remembered. The padlock locks both.
--   * View:  drag inside to look around (it comes back to you when you move), mouse wheel
--            to zoom. Double-click again to get the normal minimap back.
--   * Follow: the button with the centre mark, next to the padlock. On (the default), the map
--            stays centred on you. Off (the mark has a red "no" sign), the map stays where you
--            leave it: it doesn't move as you walk or come back after a drag. Remembered.
--
-- The name of the zone you are in shows at the top. Below the window, next to the game's own
-- coordinates (when they are turned on), are the coordinates of the spot under the mouse, the
-- same numbers the world map uses; with the zone's name when it isn't the zone you are in.
-- The window can fade while you move or fight (off unless you turn it on), but never while the
-- mouse is on it.
--
-- The ground is drawn by MapGround.lua where that is possible. The minimap's live icons come
-- from the real minimap, which LiveIcons.lua places inside the window. Where no ground can
-- be drawn (caves, dungeons, battlegrounds) the window shows the real minimap, ground and all.
--
-- Nothing runs while the window is closed. While it is open, one OnUpdate redraws the view
-- 20 times a second and the group's dots 5 times a second.

local _, ns = ...

local Module = {}
ns.MapWindow = Module

local DRAW_INTERVAL = 0.05       -- seconds between redraws (20 per second)
local DOTS_INTERVAL = 0.2        -- seconds between group-dot updates (5 per second)
local CHECK_INTERVAL = 0.5       -- seconds between indoor/zone checks (events come first)
local TWEEN_DURATION = 0.25      -- seconds to grow or shrink
local ZOOM_STEP = 1.25           -- one mouse-wheel step
local MIN_SCALE, MAX_SCALE = 0.02, 2 -- pixels per yard
local MINIMAP_SCALE = 0.42       -- the minimap's scale, when the game doesn't report its range
local DRAG_START = 5             -- pixels the mouse must move before a press becomes a drag
local RETURN_AFTER_YARDS = 1.5   -- walk this far and a moved view comes back to you
local SCREEN_MARGIN = 10         -- room kept for the border at the screen's edges
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 2, 1.5 -- times the minimap's size, until you resize it
local MIN_SIZE = 150             -- pixels: the smallest the window can be, each way
local SCALE_LABEL_SECONDS = 1.5
local FADE_SPEED = 4             -- how fast the window fades: 4 = fully in a quarter of a second
local ZONE_NAME_MARGIN = 62      -- pixels kept free on both sides of the zone's name (the buttons)
local CURSOR_GAP = 16            -- pixels between the game's coordinates and the mouse's

-- Frame levels above the drawing area. LiveIcons.lua puts the minimap at 10, and other
-- addons' map pins sit a little above the minimap.
local LEVEL_OWN_ICONS = 5
local LEVEL_PINS = 100
local LEVEL_BORDER = 140
local LEVEL_GRIPS = 145          -- corners go one higher
local LEVEL_LOCK = 150

local TEXTURES = "Interface\\AddOns\\AlphaUtilsV2\\Textures\\"
local ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"
local RESIZE_TEXTURE = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local DOT_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local CORPSE_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"

local container, viewport, ownIcons, pinLayer, lockButton, followButton, resizeMark
local grips = {}
local arrow, corpse, scaleLabel, zoneLabel, zoneShade, cursorLabel
local dots = {}

local wanted = false             -- should the window be open?
local isOpen = false             -- is it open, or opening?
local isShowing = false          -- is it on screen at all (open, opening or closing)?
local mode                       -- "map" (drawn ground) or "live" (the minimap's own ground)
local home                       -- the minimap's normal place: { left, bottom, width, height }
local targetWidth, targetHeight = 0, 0
local changing                  -- the part being dragged to move or resize the window, or nil

local continent                  -- from MapGround while mode is "map"
local playerX, playerY           -- the player on the continent map (0 to 1)
local centerX, centerY           -- the middle of the view on the continent map (0 to 1)
local scale = MINIMAP_SCALE      -- pixels per yard
local baseScale                  -- scale at zero wheel steps; nil until chosen
local openScale                  -- the minimap's own scale when baseScale was chosen
local zoomSteps = 0

local panEast, panNorth = 0, 0   -- how far the view was dragged away from you, in yards
local panFromX, panFromY         -- where you stood when you did
local returning = false          -- the view is sliding back to you
local drag                       -- the mouse button is down in the view
local anchorX, anchorY           -- with "follow" off: the spot the view stays on (continent map)

-- True if the map stays centred on you (the follow button is on).
local function IsFollowing()
	return ns.db.mapFollow ~= false
end

local function CanChange()
	if not InCombatLockdown() then
		return true
	end
	return not (Minimap:IsProtected() or (container and container:IsProtected()))
end

-- Where the window goes -------------------------------------------------------------

local function GetTargetRect()
	local db = ns.db
	local uiWidth, uiHeight = UIParent:GetSize()
	local size = db.mapSize
	local width = size and size.width or home.width * DEFAULT_WIDTH
	local height = size and size.height or home.height * DEFAULT_HEIGHT
	width = math.max(MIN_SIZE, math.min(width, uiWidth - 2 * SCREEN_MARGIN))
	height = math.max(MIN_SIZE, math.min(height, uiHeight - 2 * SCREEN_MARGIN))
	local left, bottom
	if db.mapPosition then
		left, bottom = db.mapPosition.x, db.mapPosition.y - height
	else
		-- Grow away from the minimap corner that faces the nearest screen corner.
		local onRight = home.left + home.width / 2 >= uiWidth / 2
		local onTop = home.bottom + home.height / 2 >= uiHeight / 2
		left = onRight and home.left + home.width - width or home.left
		bottom = onTop and home.bottom + home.height - height or home.bottom
	end
	left = math.max(SCREEN_MARGIN, math.min(left, uiWidth - SCREEN_MARGIN - width))
	bottom = math.max(SCREEN_MARGIN, math.min(bottom, uiHeight - SCREEN_MARGIN - height))
	return left, bottom, width, height
end

local current = { left = 0, bottom = 0, width = 1, height = 1 }

local function SetRect(left, bottom, width, height)
	current.left, current.bottom, current.width, current.height = left, bottom, width, height
	container:ClearAllPoints()
	container:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
	container:SetSize(width, height)
end

local tween = { from = {}, to = {}, elapsed = 0 }
local tweenDriver = CreateFrame("Frame") -- only carries an OnUpdate while animating

local function StopTween()
	tweenDriver:SetScript("OnUpdate", nil)
end

local function OnTweenUpdate(_, elapsed)
	if not CanChange() then
		return -- carries on when combat ends
	end
	tween.elapsed = tween.elapsed + elapsed
	local progress = math.min(tween.elapsed / TWEEN_DURATION, 1)
	local eased = progress * progress * (3 - 2 * progress)
	local from, to = tween.from, tween.to
	SetRect(from.left + (to.left - from.left) * eased, from.bottom + (to.bottom - from.bottom) * eased,
		from.width + (to.width - from.width) * eased, from.height + (to.height - from.height) * eased)
	if progress >= 1 then
		StopTween()
		if tween.onFinish then
			tween.onFinish()
		end
	end
end

local function MoveTo(left, bottom, width, height, instant, onFinish)
	StopTween()
	tween.onFinish = onFinish
	if instant then
		SetRect(left, bottom, width, height)
		if onFinish then
			onFinish()
		end
		return
	end
	for key, value in pairs(current) do
		tween.from[key] = value
	end
	tween.to.left, tween.to.bottom, tween.to.width, tween.to.height = left, bottom, width, height
	tween.elapsed = 0
	tweenDriver:SetScript("OnUpdate", OnTweenUpdate)
end

-- Zoom ---------------------------------------------------------------------------------

local function Clamp(value)
	return math.max(MIN_SCALE, math.min(MAX_SCALE, value))
end

-- The minimap's own scale right now: its normal size on screen over the ground it covers.
local function MinimapScale()
	local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
	if radius and not ns.IsSecret(radius) and radius > 0 and home and home.width > 0 then
		return home.width / 2 / radius
	end
	return MINIMAP_SCALE
end

local function ScaleAt(steps)
	return baseScale * ZOOM_STEP ^ steps
end

-- Start at the minimap's scale, plus any zoom you last chose. Without the minimap pictures,
-- don't start closer than the painted map is sharp.
local function ChooseScale(minimapScale)
	openScale = minimapScale
	baseScale = Clamp(minimapScale)
	if not ns.MapGround:CanShowDetail() then
		baseScale = math.min(baseScale, Clamp(ns.MapGround:NaturalScale()))
	end
	zoomSteps = math.floor(tonumber(ns.db.mapZoomSteps) or 0)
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

-- The view -------------------------------------------------------------------------------

local function ReadPlayer()
	local x, y = ns.World.GetUnitOnMap("player", continent.id)
	if not x then
		return false
	end
	playerX, playerY = x, y
	return true
end

local function ResetPan()
	panEast, panNorth, returning, drag = 0, 0, false, nil
	panFromX, panFromY = nil, nil
	anchorX, anchorY = nil, nil -- with "follow" off, the view stays on where you are next
end

-- Slide the view back to the player once they walk away from where they dragged it. Not with
-- "follow" off: then the view stays where it was left.
local function UpdatePan()
	if drag or (panEast == 0 and panNorth == 0) or not IsFollowing() then
		return
	end
	if not returning then
		local east = (playerX - (panFromX or playerX)) * continent.width
		local north = (playerY - (panFromY or playerY)) * continent.height
		returning = east * east + north * north > RETURN_AFTER_YARDS * RETURN_AFTER_YARDS
	end
	if returning then
		panEast, panNorth = panEast * 0.7, panNorth * 0.7
		if panEast * panEast + panNorth * panNorth < 4 then
			panEast, panNorth, returning = 0, 0, false
		end
	end
end

-- Half the size to draw for: the window's size now, or the size it is growing to.
local function HalfSize()
	return math.max(viewport:GetWidth(), targetWidth) / 2, math.max(viewport:GetHeight(), targetHeight) / 2
end

-- Where a point of the continent map (0 to 1) is in the window: pixels right and up from
-- the middle.
local function ToPixels(x, y)
	return (x - centerX) * continent.width * scale, (centerY - y) * continent.height * scale
end

local function HidePins()
	ns.PointsOfInterest:Draw(nil)
	ns.QuestIcons:Draw(nil)
end

local function DrawPins()
	local box = continent and continent.world
	if mode ~= "map" or not box or not centerX then
		HidePins()
		return
	end
	local view = {
		rootID = continent.id, world = box.id,
		north = box.north - centerY * box.spanX, west = box.west - centerX * box.spanY,
		scale = scale, halfWidth = viewport:GetWidth() / 2, halfHeight = viewport:GetHeight() / 2,
	}
	local taken = ns.PointsOfInterest:Draw(view)
	ns.QuestIcons:Draw(view, taken)
end

local function DrawMap()
	UpdatePan()
	local baseX, baseY = playerX, playerY
	if not IsFollowing() then
		if not anchorX then
			anchorX, anchorY = playerX, playerY
		end
		baseX, baseY = anchorX, anchorY
	end
	centerX = math.max(0, math.min(1, baseX + panEast / continent.width))
	centerY = math.max(0, math.min(1, baseY - panNorth / continent.height))
	local halfWidth, halfHeight = HalfSize()
	ns.MapGround:Draw(centerX, centerY, scale, halfWidth, halfHeight)

	local x, y = ToPixels(playerX, playerY)
	ns.LiveIcons:PlaceOnMap(scale, x, y, halfWidth, halfHeight)
	local facing = ns.World.GetFacing()
	arrow:SetShown(facing ~= nil)
	if facing then
		arrow:SetPoint("CENTER", viewport, "CENTER", x, y)
		arrow:SetRotation(facing)
	end
	DrawPins()
end

local function IsInsideView(x, y, margin)
	return math.abs(x) <= viewport:GetWidth() / 2 - margin and math.abs(y) <= viewport:GetHeight() / 2 - margin
end

local function GetDot(index)
	local dot = dots[index]
	if not dot then
		dot = {
			outline = ownIcons:CreateTexture(nil, "OVERLAY", nil, 1),
			fill = ownIcons:CreateTexture(nil, "OVERLAY", nil, 2),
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

local function HideOwnIcons()
	arrow:Hide()
	corpse:Hide()
	for _, dot in ipairs(dots) do
		dot.outline:Hide()
		dot.fill:Hide()
	end
end

-- Group members and your corpse, but only beyond the minimap's reach: nearer than that the
-- minimap's own icons show them.
local function DrawDots()
	if mode ~= "map" or not (continent and centerX) then
		return
	end
	local reach = ns.LiveIcons:GetReach() * scale * 0.95
	local homeX, homeY = ToPixels(playerX, playerY)
	local function IsFar(x, y)
		return (x - homeX) ^ 2 + (y - homeY) ^ 2 > reach * reach
	end

	local used = 0
	local inRaid = IsInRaid()
	local count = inRaid and GetNumGroupMembers() or GetNumSubgroupMembers()
	local prefix = inRaid and "raid" or "party"
	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and not ns.IsPlayerUnit(unit) and UnitIsConnected(unit) then
			local mapX, mapY = ns.World.GetUnitOnMap(unit, continent.id)
			if mapX then
				local x, y = ToPixels(mapX, mapY)
				if IsFar(x, y) and IsInsideView(x, y, 5) then
					used = used + 1
					local dot = GetDot(used)
					local _, class = UnitClass(unit)
					local color = class and not ns.IsSecret(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
					dot.fill:SetVertexColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
					dot.outline:SetPoint("CENTER", viewport, "CENTER", x, y)
					dot.fill:SetPoint("CENTER", viewport, "CENTER", x, y)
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

	local position = UnitIsDeadOrGhost("player") and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition(continent.id)
	local corpseX, corpseY
	if position then
		corpseX, corpseY = position:GetXY()
	end
	if corpseX and not (ns.IsSecret(corpseX) or ns.IsSecret(corpseY)) then
		local x, y = ToPixels(corpseX, corpseY)
		if IsFar(x, y) and IsInsideView(x, y, 8) then
			corpse:SetPoint("CENTER", viewport, "CENTER", x, y)
			corpse:Show()
			return
		end
	end
	corpse:Hide()
end

-- Drawn ground or the minimap's own -----------------------------------------------------

local function SetMode(newMode)
	if mode == newMode then
		return
	end
	mode = newMode
	if mode == "map" then
		-- The game reports the minimap's range for the zoom it is on, so read it before
		-- LiveIcons zooms the minimap out.
		local minimapScale = MinimapScale()
		if not baseScale then
			ChooseScale(minimapScale)
		end
		ns.LiveIcons:SetGroundShown(false)
	else
		ResetPan()
		ns.MapGround:Hide()
		HideOwnIcons()
		ns.LiveIcons:SetGroundShown(true)
		ns.LiveIcons:FillWindow()
		DrawPins()
	end
end

-- The name of the zone you are in, at the top of the window.
local function UpdateZoneName()
	local name = GetZoneText()
	zoneLabel:SetText(name)
	zoneLabel:SetWidth(0)
	local room = math.max(MIN_SIZE, viewport:GetWidth()) - 2 * ZONE_NAME_MARGIN
	if zoneLabel:GetStringWidth() > room then
		zoneLabel:SetWidth(room)
	end
	zoneShade:SetShown(name ~= nil and name ~= "")
end

-- Work out where the player is, and so which way to draw.
local function RefreshLocation()
	local rootID, zoneID, drawable = ns.World.GetPlayerRoot()
	local canDraw = false
	if rootID and drawable and not IsIndoors() then
		local before = continent and continent.id
		continent = ns.MapGround:SetLocation(rootID, zoneID)
		if continent and before and continent.id ~= before then
			ResetPan() -- a different map: a dragged or held view means nothing on it
		end
		canDraw = continent ~= nil and ReadPlayer()
	end
	SetMode(canDraw and "map" or "live")
	ns.LiveIcons:SetGroundShown(mode == "live") -- again, in case combat blocked it earlier
	ns.QuestIcons:SetMinimapIconsParked(mode == "map" and ns.QuestIcons:IsOn())
	UpdateZoneName()
end

local function Draw()
	if mode == "map" then
		if not ReadPlayer() then
			RefreshLocation()
		end
	end
	if mode == "map" then
		DrawMap()
	else
		ns.LiveIcons:FillWindow()
	end
end

-- Dragging the view ----------------------------------------------------------------------

local function MouseInUnits()
	local x, y = GetCursorPosition()
	local effective = container:GetEffectiveScale()
	return x / effective, y / effective
end

function Module:BeginDrag()
	local x, y = MouseInUnits()
	drag = { x = x, y = y, east = panEast, north = panNorth, moved = false, idle = 0 }
end

local function UpdateDrag(elapsed)
	-- If the game never reports the button's release, let go after a moment.
	if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
		drag.idle = drag.idle + elapsed
		if drag.idle > 0.3 then
			Module:EndDrag()
			return
		end
	end
	local x, y = MouseInUnits()
	local dx, dy = x - drag.x, y - drag.y
	if not drag.moved and dx * dx + dy * dy > DRAG_START * DRAG_START then
		drag.moved = true
		returning = false
	end
	if drag.moved and mode == "map" then
		panEast, panNorth = drag.east - dx / scale, drag.north - dy / scale
		DrawMap()
	end
end

-- The button was released. Returns true if that ended a drag rather than a click.
function Module:EndDrag()
	local moved = drag ~= nil and drag.moved
	drag = nil
	if moved then
		panFromX, panFromY = playerX, playerY
	end
	return moved
end

function Module:OnWheel(delta)
	if not isShowing then
		return
	end
	if mode ~= "map" then
		ns.LiveIcons:StepZoom(delta)
		return
	end
	local steps = zoomSteps + (delta > 0 and 1 or -1)
	local newScale = ScaleAt(steps)
	if newScale < MIN_SCALE or newScale > MAX_SCALE then
		return
	end
	zoomSteps, scale = steps, newScale
	ns.db.mapZoomSteps = steps
	DrawMap()
	DrawDots()
	ShowScaleLabel()
end

-- The world place under the mouse: world, x, y, or nil.
function Module:MouseToWorld()
	local middleX, middleY = viewport:GetCenter()
	if not middleX then
		return nil
	end
	local mouseX, mouseY = MouseInUnits()
	local right, up = mouseX - middleX, mouseY - middleY
	if mode == "map" then
		return ns.World.MapToWorld(continent.id,
			centerX + right / (continent.width * scale), centerY - up / (continent.height * scale))
	end
	local world, x, y = ns.World.GetPlayer()
	local filled = ns.LiveIcons:GetFilledScale()
	if not world or filled <= 0 then
		return nil
	end
	return world, x + up / filled, y - right / filled
end

-- The mouse's coordinates --------------------------------------------------------------------

-- The zone map under the mouse: on a drawn map the zone at that spot of the continent, anywhere
-- else the map you are on. Nil over the sea or where the game hides your position.
local function ZoneUnderMouse()
	if mode == "map" then
		local middleX, middleY = viewport:GetCenter()
		local mouseX, mouseY = MouseInUnits()
		local fx = centerX + (mouseX - middleX) / (continent.width * scale)
		local fy = centerY - (mouseY - middleY) / (continent.height * scale)
		if fx < 0 or fx > 1 or fy < 0 or fy > 1 then
			return nil
		end
		local info = C_Map.GetMapInfoAtPosition(continent.id, fx, fy)
		-- Small maps (a cave, a building) count as the zone they are in, as on the world map.
		local guard = 0
		while info and info.mapType and info.mapType > ns.World.ZONE_TYPE and info.parentMapID and guard < 6 do
			info = C_Map.GetMapInfo(info.parentMapID)
			guard = guard + 1
		end
		if not info or info.mapID == continent.id or (info.mapType and info.mapType < ns.World.ZONE_TYPE) then
			return nil
		end
		return info.mapID, info.name
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID or ns.IsSecret(mapID) then
		return nil
	end
	local info = C_Map.GetMapInfo(mapID)
	return mapID, info and info.name
end

-- "Cursor: 45.2, 61.8" for the spot under the mouse, or nil.
function Module:GetCursorText()
	if not (isShowing and viewport:IsMouseOver()) then
		return nil
	end
	local world, x, y = self:MouseToWorld()
	if not world then
		return nil
	end
	local zoneID, zoneName = ZoneUnderMouse()
	local fx, fy = ns.World.WorldToMap(zoneID, world, x, y)
	if not fx then
		return nil
	end
	-- The zone's name too when it isn't where you are (a hidden map number counts as elsewhere).
	local _, playerZone = ns.World.GetPlayerRoot()
	local here = C_Map.GetBestMapForUnit("player")
	local name = ""
	if zoneName and zoneID ~= playerZone and (ns.IsSecret(here) or zoneID ~= here) then
		name = zoneName .. " "
	end
	return string.format("Cursor: %s%.1f, %.1f", name, fx * 100, fy * 100)
end

-- The game's own coordinates text (LiveIcons.lua hangs it below the window), or nil.
local function GamesCoordinates()
	local holder = MinimapCluster and MinimapCluster.MinimapContainer
	local coordinates = holder and holder.PlayerCoords
	if coordinates and not coordinates:IsForbidden() and coordinates:IsShown() then
		return coordinates
	end
	return nil
end

local function UpdateCursorLabel()
	local text = Module:GetCursorText()
	if not text then
		cursorLabel:Hide()
		return
	end
	cursorLabel:ClearAllPoints()
	local coordinates = GamesCoordinates()
	if coordinates then
		cursorLabel:SetPoint("LEFT", coordinates, "RIGHT", CURSOR_GAP, 0)
	else
		cursorLabel:SetPoint("BOTTOM", container, "BOTTOM", 0, -24)
	end
	cursorLabel:SetText(text)
	cursorLabel:Show()
end

-- Fading ---------------------------------------------------------------------------------

local shownAlpha = 1

local function GetWantedAlpha()
	local fade = ns.db.mapFade
	if changing or drag or not (fade.moving or fade.combat) or container:IsMouseOver() then
		return 1
	end
	local moving = fade.moving and IsPlayerMoving and IsPlayerMoving()
	if ns.IsSecret(moving) then
		moving = false
	end
	if moving or (fade.combat and InCombatLockdown()) then
		return math.max(0.1, math.min(1, (tonumber(fade.strength) or 50) / 100))
	end
	return 1
end

local function UpdateFade(elapsed)
	local wantedAlpha = GetWantedAlpha()
	if wantedAlpha == shownAlpha then
		return
	end
	local step = elapsed * FADE_SPEED
	if wantedAlpha > shownAlpha then
		shownAlpha = math.min(wantedAlpha, shownAlpha + step)
	else
		shownAlpha = math.max(wantedAlpha, shownAlpha - step)
	end
	container:SetAlpha(shownAlpha)
end

-- The mouse let go of the window; set further down.
local FinishChange

-- Opening and closing ----------------------------------------------------------------------

local WATCH_EVENTS = {
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "MINIMAP_UPDATE_ZOOM",
}
local eventFrame = CreateFrame("Frame")

local function SetWatching(watching)
	for _, event in ipairs(WATCH_EVENTS) do
		if watching then
			eventFrame:RegisterEvent(event)
		else
			eventFrame:UnregisterEvent(event)
		end
	end
end

local function FinishClose()
	if not CanChange() then
		ns:RunAfterCombat("mapWindow", function()
			Module:Sync(true)
		end)
		return
	end
	SetWatching(false)
	ns.LiveIcons:Restore()
	ns.QuestIcons:SetMinimapIconsParked(false)
	ns.MapGround:Hide()
	HideOwnIcons()
	cursorLabel:Hide()
	container:Hide()
	isShowing, isOpen, mode, baseScale, home = false, false, nil, nil, nil
	ResetPan()
	HidePins()
end

-- The size used to be set with two sliders. Keep what they were set to.
local function KeepSliderSize()
	local db = ns.db
	if not db.mapSize and (db.mapWidth or db.mapHeight) then
		db.mapSize = {
			width = home.width * (1 + (tonumber(db.mapWidth) or 100) / 100),
			height = home.height * (1 + (tonumber(db.mapHeight) or 50) / 100),
		}
	end
	db.mapWidth, db.mapHeight = nil, nil
end

local function Open(instant)
	if not isShowing then
		local left, bottom, width, height = ns.Minimap:GetScreenRect()
		if not left or width <= 0 or height <= 0 then
			return false
		end
		home = { left = left, bottom = bottom, width = width, height = height }
		KeepSliderSize()
		local minimapScale = MinimapScale()
		SetRect(left, bottom, width, height)
		if not ns.LiveIcons:Embed(viewport, container) then
			home = nil
			return false
		end
		shownAlpha = 1
		container:SetAlpha(1)
		container:Show()
		isShowing = true
		mode, baseScale = nil, nil
		ResetPan()
		if not IsIndoors() then
			-- Choose the map's scale from the minimap as it was a moment ago.
			local rootID, zoneID, drawable = ns.World.GetPlayerRoot()
			if rootID and drawable and ns.MapGround:SetLocation(rootID, zoneID) then
				ChooseScale(minimapScale)
			end
		end
		RefreshLocation()
		SetWatching(true)
	end
	isOpen = true
	local left, bottom, width, height = GetTargetRect()
	targetWidth, targetHeight = width, height
	MoveTo(left, bottom, width, height, instant, function()
		Draw()
		DrawDots()
	end)
	Draw()
	DrawDots()
	return true
end

-- Bring the window to the state that was asked for, waiting for combat to end if needed.
function Module:Sync(instant)
	if wanted == isOpen and (wanted or not isShowing) then
		return
	end
	if not CanChange() then
		ns:RunAfterCombat("mapWindow", function()
			Module:Sync(true)
		end)
		return
	end
	if wanted then
		if not Open(instant) then
			wanted = false
			ns.Minimap:OnWindowClosed()
		end
	else
		FinishChange()
		isOpen = false
		targetWidth, targetHeight = 0, 0
		if ns.LiveIcons:WasTaken() then
			instant = true
		end
		MoveTo(home.left, home.bottom, home.width, home.height, instant, FinishClose)
	end
end

function Module:SetOpen(open, instant)
	if not container then
		return
	end
	wanted = open and true or false
	self:Sync(instant)
end

function Module:IsOpen()
	return isOpen
end

-- Back to the size and place it had at first.
function Module:ResetWindow()
	ns.db.mapPosition, ns.db.mapSize = nil, nil
	if isOpen and not changing and CanChange() then
		local left, bottom, width, height = GetTargetRect()
		targetWidth, targetHeight = width, height
		MoveTo(left, bottom, width, height, false, Draw)
	end
end

-- The "Detailed map" setting changed.
function Module:OnDetailChanged()
	if isShowing and mode == "map" then
		ChooseScale(openScale)
		Draw()
		DrawDots()
	end
end

-- A point-of-interest setting changed.
function Module:OnPinsChanged()
	if isShowing then
		DrawPins()
	end
end

-- Moving, resizing and locking ---------------------------------------------------------------

-- The mouse let go of the window: remember where it is and how big.
function FinishChange()
	if not changing then
		return
	end
	if not CanChange() then
		ns:RunAfterCombat("mapWindowDrop", FinishChange)
		return
	end
	local resized = changing.resizes
	changing = nil
	container:StopMovingOrSizing()
	local left, bottom = container:GetLeft(), container:GetBottom()
	local width, height = container:GetSize()
	if left and bottom then
		if resized then
			ns.db.mapSize = { width = width, height = height }
		end
		ns.db.mapPosition = { x = left, y = bottom + height }
	end
	if home then
		local targetLeft, targetBottom, targetW, targetH = GetTargetRect()
		targetWidth, targetHeight = targetW, targetH
		SetRect(targetLeft, targetBottom, targetW, targetH)
		Draw()
		DrawDots()
	end
end

local function StartChange(grip)
	if not isOpen or changing or ns.db.mapLocked or not CanChange() then
		return
	end
	StopTween()
	changing = grip
	targetWidth, targetHeight = 0, 0 -- draw for the size it has right now
	if grip.resizes then
		local uiWidth, uiHeight = UIParent:GetSize()
		container:SetResizeBounds(MIN_SIZE, MIN_SIZE, uiWidth - 2 * SCREEN_MARGIN, uiHeight - 2 * SCREEN_MARGIN)
		container:StartSizing(grip.resizes)
	else
		container:StartMoving()
	end
end

local function UpdateLock()
	local locked = ns.db.mapLocked and true or false
	lockButton.icon:SetTexture(TEXTURES .. (locked and "LockClosed" or "LockOpen"))
	for _, grip in ipairs(grips) do
		grip:EnableMouse(not locked)
		grip.glow:Hide()
	end
	resizeMark:SetShown(not locked)
	if GameTooltip:IsOwned(lockButton) then
		lockButton:GetScript("OnEnter")(lockButton)
	end
end

function Module:SetLocked(locked)
	ns.db.mapLocked = locked and true or false
	UpdateLock()
end

-- A part of the border that can be dragged. Without `corner` it moves the window; with it
-- (such as "BOTTOMRIGHT"), it resizes the window from that corner.
local function CreateGrip(corner, point1, x1, y1, point2, x2, y2)
	local grip = CreateFrame("Frame", nil, container)
	grip.resizes = corner
	grip:SetPoint("TOPLEFT", container, point1, x1, y1)
	grip:SetPoint("BOTTOMRIGHT", container, point2, x2, y2)
	grip:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_GRIPS + (corner and 1 or 0))
	grip:RegisterForDrag("LeftButton")
	grip.glow = grip:CreateTexture(nil, "OVERLAY")
	grip.glow:SetAllPoints()
	grip.glow:SetColorTexture(1, 0.85, 0.4, corner and 0.5 or 0.25)
	grip.glow:Hide()
	-- All the sides glow together; a corner glows alone.
	local function Glow(shown)
		for _, other in ipairs(grips) do
			if other == grip or not (corner or other.resizes) then
				other.glow:SetShown(shown)
			end
		end
	end
	grip:SetScript("OnEnter", function()
		Glow(true)
		GameTooltip:SetOwner(grip, "ANCHOR_CURSOR")
		GameTooltip:AddLine(corner and "Drag to resize the map" or "Drag to move the map", 1, 1, 1)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function()
		Glow(false)
		GameTooltip:Hide()
	end)
	grip:SetScript("OnDragStart", function()
		GameTooltip:Hide()
		StartChange(grip)
	end)
	grip:SetScript("OnDragStop", FinishChange)
	grips[#grips + 1] = grip
end

local function CreateLockButton()
	lockButton = CreateFrame("Button", nil, container)
	lockButton:SetSize(22, 22)
	lockButton:SetPoint("TOPRIGHT", container, "TOPRIGHT", -8, -8)
	lockButton:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_LOCK)
	lockButton:SetAlpha(0.7)
	lockButton.icon = lockButton:CreateTexture(nil, "ARTWORK")
	lockButton.icon:SetAllPoints()
	lockButton:SetScript("OnClick", function()
		Module:SetLocked(not ns.db.mapLocked)
	end)
	lockButton:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		if ns.db.mapLocked then
			GameTooltip:AddLine("Map is locked")
			GameTooltip:AddLine("Click to unlock it, so you can move and resize it.", 1, 1, 1, true)
		else
			GameTooltip:AddLine("Map is unlocked")
			GameTooltip:AddLine("Drag the border to move it, or a corner to resize it. Click to lock it.", 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	lockButton:SetScript("OnLeave", function(self)
		self:SetAlpha(0.7)
		GameTooltip:Hide()
	end)
end

-- Following you ------------------------------------------------------------------------------

local function ShowFollowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	if IsFollowing() then
		GameTooltip:AddLine("Following you")
		GameTooltip:AddLine("The map stays centred on you. Click to stop: it then stays where you leave it.", 1, 1, 1, true)
	else
		GameTooltip:AddLine("Not following you")
		GameTooltip:AddLine("The map stays where you leave it; drag it to look around. Click to centre it on you again.", 1, 1, 1, true)
	end
	GameTooltip:AddLine("In caves and dungeons the map always shows where you are.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function UpdateFollowButton()
	followButton.icon:SetTexture(TEXTURES .. (IsFollowing() and "FollowOn" or "FollowOff"))
	if GameTooltip:IsOwned(followButton) then
		ShowFollowTooltip(followButton)
	end
end

-- Turn "follow" on or off. On: the view slides back to you. Off: it stays where it is now.
function Module:SetFollowing(on)
	on = on and true or false
	if IsFollowing() == on then
		return
	end
	local drawn = isShowing and mode == "map" and continent and centerX
	if drawn and on then
		panEast = (centerX - playerX) * continent.width
		panNorth = (playerY - centerY) * continent.height
		returning, drag = true, nil
	elseif drawn then
		anchorX, anchorY = centerX, centerY
		panEast, panNorth, returning = 0, 0, false
	else
		ResetPan()
	end
	if on then
		anchorX, anchorY = nil, nil
	end
	ns.db.mapFollow = on
	UpdateFollowButton()
	if drawn then
		DrawMap()
		DrawDots()
	end
end

function Module:IsFollowing()
	return IsFollowing()
end

local function CreateFollowButton()
	followButton = CreateFrame("Button", nil, container)
	followButton:SetSize(22, 22)
	followButton:SetPoint("TOPRIGHT", container, "TOPRIGHT", -34, -8)
	followButton:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_LOCK)
	followButton:SetAlpha(0.7)
	followButton.icon = followButton:CreateTexture(nil, "ARTWORK")
	followButton.icon:SetAllPoints()
	followButton:SetScript("OnClick", function()
		Module:SetFollowing(not IsFollowing())
	end)
	followButton:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		ShowFollowTooltip(self)
	end)
	followButton:SetScript("OnLeave", function(self)
		self:SetAlpha(0.7)
		GameTooltip:Hide()
	end)
	UpdateFollowButton()
end

-- Frames ---------------------------------------------------------------------------------------

local drawTimer, dotsTimer, checkTimer = 0, 0, 0
local function OnUpdate(_, elapsed)
	if drag then
		UpdateDrag(elapsed)
	end
	UpdateFade(elapsed)
	drawTimer, dotsTimer, checkTimer = drawTimer + elapsed, dotsTimer + elapsed, checkTimer + elapsed
	if checkTimer >= CHECK_INTERVAL then
		checkTimer = 0
		if ns.LiveIcons:WasTaken() then
			-- Another addon took the minimap; leave it alone and close.
			wanted = false
			ns.Minimap:OnWindowClosed()
			Module:Sync(true)
			return
		end
		RefreshLocation()
		ns.LiveIcons:SweepChildren()
	end
	if drawTimer >= DRAW_INTERVAL then
		drawTimer = 0
		Draw()
		UpdateCursorLabel()
	end
	if dotsTimer >= DOTS_INTERVAL then
		dotsTimer = 0
		DrawDots()
	end
end

local function CreateFrames()
	container = CreateFrame("Frame", nil, UIParent)
	container:SetFrameStrata("MEDIUM")
	container:SetFrameLevel(20)
	container:SetMovable(true)
	container:SetResizable(true)
	container:SetClampedToScreen(true)
	container:EnableMouse(true)
	container:EnableMouseWheel(true)
	container:Hide()
	container:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			Module:BeginDrag()
		end
	end)
	container:SetScript("OnMouseUp", function(_, button)
		if button == "LeftButton" then
			if Module:EndDrag() then
				ns.Minimap:ForgetClick()
			else
				ns.Minimap:HandleLeftClick(nil)
			end
		end
	end)
	container:SetScript("OnMouseWheel", function(_, delta)
		Module:OnWheel(delta)
	end)
	container:SetScript("OnHide", function()
		drag = nil
		FinishChange()
	end)

	viewport = CreateFrame("Frame", nil, container)
	viewport:SetAllPoints(container)
	viewport:SetFrameLevel(21)
	viewport:SetClipsChildren(true)
	local background = viewport:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0.03, 0.03, 0.03, 1)
	ns.MapGround:Create(viewport)

	-- Your arrow, far-off group members and your corpse: under the minimap's own icons.
	ownIcons = CreateFrame("Frame", nil, viewport)
	ownIcons:SetAllPoints(viewport)
	ownIcons:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_OWN_ICONS)
	arrow = ownIcons:CreateTexture(nil, "OVERLAY", nil, 4)
	arrow:SetTexture(ARROW_TEXTURE)
	arrow:SetSize(22, 22)
	arrow:SetPoint("CENTER", viewport, "CENTER")
	corpse = ownIcons:CreateTexture(nil, "OVERLAY", nil, 3)
	corpse:SetTexture(CORPSE_TEXTURE)
	corpse:SetSize(14, 14)
	corpse:Hide()

	-- Points of interest and quest icons: above the minimap, so they can be clicked.
	pinLayer = CreateFrame("Frame", nil, viewport)
	pinLayer:SetAllPoints(viewport)
	pinLayer:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_PINS)
	ns.PointsOfInterest:SetLayer(pinLayer)
	ns.QuestIcons:SetLayer(pinLayer)

	local border = ns.Minimap.CreateBronzeSquareFrame(viewport, container, true)
	border:SetFrameLevel(viewport:GetFrameLevel() + LEVEL_BORDER)
	scaleLabel = border:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	scaleLabel:SetPoint("BOTTOM", viewport, "BOTTOM", 0, 14)
	scaleLabel:Hide()
	zoneLabel = border:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	zoneLabel:SetPoint("TOP", viewport, "TOP", 0, -13)
	zoneLabel:SetWordWrap(false)
	zoneShade = border:CreateTexture(nil, "BACKGROUND")
	zoneShade:SetPoint("TOPLEFT", zoneLabel, "TOPLEFT", -7, 3)
	zoneShade:SetPoint("BOTTOMRIGHT", zoneLabel, "BOTTOMRIGHT", 7, -3)
	zoneShade:SetColorTexture(0, 0, 0, 0.45)

	-- The four sides move the window, the four corners resize it.
	CreateGrip(nil, "TOPLEFT", -12, 12, "TOPRIGHT", 12, -5)
	CreateGrip(nil, "BOTTOMLEFT", -12, 5, "BOTTOMRIGHT", 12, -12)
	CreateGrip(nil, "TOPLEFT", -12, -5, "BOTTOMLEFT", 5, 5)
	CreateGrip(nil, "TOPRIGHT", -5, -5, "BOTTOMRIGHT", 12, 5)
	CreateGrip("TOPLEFT", "TOPLEFT", -12, 12, "TOPLEFT", 8, -8)
	CreateGrip("TOPRIGHT", "TOPRIGHT", -8, 12, "TOPRIGHT", 12, -8)
	CreateGrip("BOTTOMLEFT", "BOTTOMLEFT", -12, 8, "BOTTOMLEFT", 8, -12)
	CreateGrip("BOTTOMRIGHT", "BOTTOMRIGHT", -8, 8, "BOTTOMRIGHT", 12, -12)
	resizeMark = border:CreateTexture(nil, "OVERLAY", nil, 3)
	resizeMark:SetTexture(RESIZE_TEXTURE)
	resizeMark:SetSize(16, 16)
	resizeMark:SetPoint("BOTTOMRIGHT", viewport, "BOTTOMRIGHT", -5, 5)
	CreateLockButton()
	UpdateLock()
	CreateFollowButton()
	cursorLabel = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cursorLabel:Hide()

	container:SetScript("OnUpdate", OnUpdate)
end

eventFrame:SetScript("OnEvent", function(_, event)
	if event == "MAP_EXPLORATION_UPDATED" then
		ns.MapGround:OnExplored()
	end
	if isShowing then
		RefreshLocation()
	end
end)

function Module:OnEnable()
	CreateFrames()
	if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("MAP_EXPLORATION_UPDATED") then
		eventFrame:RegisterEvent("MAP_EXPLORATION_UPDATED")
	end
end

ns:RegisterModule(Module)
