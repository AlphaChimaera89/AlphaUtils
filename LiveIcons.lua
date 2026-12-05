-- AlphaUtils V2: LiveIcons.lua
-- Puts the game's own minimap inside the map window, so its live icons (herbs, ore,
-- treasure, tracked creatures, innkeepers and so on) show on the bigger map. Gathering Assist
-- (GatheringRadar.lua) uses it the same way for its radar, which turns with you and is round.
--
-- WHY THE REAL MINIMAP IS MOVED
-- The game doesn't tell addons where gathering nodes are. Only the minimap itself can draw
-- them. So while the map window is open, the real minimap is placed inside it:
--   * On a drawn map:  the minimap's ground is made see-through (alpha 0), which leaves its
--                      icons showing. It is sized so that its icons land on the right spots
--                      of the drawn map.
--   * Anywhere else (caves, dungeons): its ground shows too, and it is as big as fits in the
--                      window, so the window is simply a bigger minimap.
--
-- WHY IT NEVER REACHES PAST THE WINDOW'S EDGE
-- The game cuts off ordinary pictures at the window's edge, but not what the minimap draws.
-- So the minimap itself must always fit inside the window. On a drawn map its widest zoom
-- that fits is used. Dragged so far that none fits, the minimap is hidden.
-- Its icons blink when its zoom changes, so it changes as seldom as possible.
--
-- Which icons appear is still the game's choice: it follows what you are tracking and your
-- professions, and only reaches as far as the normal minimap does.
--
-- When the window closes, everything is put back exactly as it was: parent, position,
-- size, zoom, transparency and the buttons around it.

local _, ns = ...

local Module = {}
ns.LiveIcons = Module

local LEVEL_IN_WINDOW = 10      -- frame levels above the window's drawing area
local WIDEST_RADIUS = 700 / 3   -- yards the minimap reaches at its widest, if the game won't say
local ICON_MARGIN = 6           -- pixels kept free at the window's edge, as icons stick out a little
local WIDEN_ROOM = 1.1          -- zoom out again only when there is this much room (1.1 = 10% spare)
local WIDEN_DELAY = 0.4         -- and not sooner than this many seconds after the last change
local REPORT_DELAY = 0.5        -- seconds the game may take to report a new zoom's reach
-- Yards the minimap reaches at each zoom, widest first: outdoors, and inside caves and the like.
local RADII = {
	outside = { 700 / 3, 200, 500 / 3, 400 / 3, 100, 200 / 3 },
	inside = { 150, 120, 90, 60, 40, 25 },
}

local saved                     -- how the minimap was before it was moved; nil = not moved
local host                      -- the window's drawing area while the minimap is in it
local iconScale = 1             -- keeps icons the size they are on the normal minimap
local placed = {}               -- { size, x, y } last applied
local groundShown               -- true, false, or nil before the first choice
local hidden = false            -- the minimap is hidden because it doesn't fit in the window
local fresh = true              -- not placed on the drawn map yet
local lastChange = 0            -- when the zoom was last changed, or the minimap hidden
local expected                  -- the reach of a zoom just set: { zoom, radius, expires }
local ownZoom = {}              -- [slot] = your own zoom, waiting to be put back (see "Zoom")
local hiddenChildren = {}       -- [frame] = true: hidden here, to be shown again
local raisedPins = {}           -- [frame] = true: kept visible while the minimap is see-through
local savedCoordinates          -- anchors of the game's "player coordinates" text
local enterHookInstalled = false
local round = false             -- the host is round (the radar), not square (the map window)
local settledAt = 0             -- when the minimap last changed its zoom, size or ground

function Module:IsEmbedded()
	return saved ~= nil
end

-- True while the minimap is in the round radar.
function Module:IsRound()
	return saved ~= nil and round
end

-- True once the minimap has had a moment to draw its icons again after its last change.
function Module:IsSettled()
	return GetTime() - settledAt >= REPORT_DELAY
end

-- True if another addon has taken the minimap out of the window.
function Module:WasTaken()
	return saved ~= nil and Minimap:GetParent() ~= host
end

local function SavePoints(frame)
	local points = {}
	for i = 1, frame:GetNumPoints() do
		local point, relativeTo, relativePoint, x, y = frame:GetPoint(i)
		points[i] = { point, relativeTo, relativePoint, x, y }
	end
	return points
end

local function RestorePoints(frame, points, parent)
	frame:ClearAllPoints()
	for _, p in ipairs(points) do
		frame:SetPoint(p[1], p[2] or parent, p[3], p[4], p[5])
	end
end

local function GetZoom()
	local zoom = Minimap:GetZoom()
	if not zoom or ns.IsSecret(zoom) then
		return nil
	end
	return zoom
end

-- The yards from the middle of the minimap to its edge, right now.
function Module:GetRadius()
	local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
	if radius and not ns.IsSecret(radius) and radius > 0 then
		if expected and (GetTime() > expected.expires or GetZoom() ~= expected.zoom) then
			expected = nil
		end
		return expected and expected.radius or radius
	end
	local zoom = GetZoom()
	if not zoom then
		return WIDEST_RADIUS
	end
	return RADII[IsIndoors() and "inside" or "outside"][zoom + 1] or WIDEST_RADIUS
end

-- How far live icons show around you, in yards. 0 while the minimap is hidden.
function Module:GetReach()
	return hidden and 0 or self:GetRadius()
end

-- After a size change the minimap redraws its icons only when its zoom changes, so change
-- the zoom one step and straight back.
local function Redraw()
	local zoom = GetZoom()
	if not zoom then
		return
	end
	settledAt = GetTime()
	Minimap:SetZoom(zoom > 0 and zoom - 1 or 1)
	Minimap:SetZoom(zoom)
end

-- Things attached to the minimap ------------------------------------------------------
-- Buttons and borders around the minimap are hidden while it is in the window. (With the
-- ground see-through they couldn't be seen, but could still be clicked by accident.)
-- Other addons' map pins made with the HereBeDragons library stay visible. Questie has a copy
-- of that library to itself, which isn't in the list of shared libraries.

local pinSets = {}

local function CollectPinSets()
	wipe(pinSets)
	pinSets[1] = ns.QuestIcons:GetMinimapPins()
	if not (LibStub and LibStub.IterateLibraries) then
		return
	end
	for name, lib in LibStub:IterateLibraries() do
		if type(name) == "string" and name:find("^HereBeDragons") and type(lib) == "table" then
			local pins = rawget(lib, "minimapPins")
			if type(pins) == "table" then
				pinSets[#pinSets + 1] = pins
			end
		end
	end
end

local function IsMapPin(frame)
	for _, pins in ipairs(pinSets) do
		if pins[frame] then
			return true
		end
	end
	return false
end

local function CanTouch(frame)
	if frame:IsForbidden() then
		return false
	end
	return not (InCombatLockdown() and frame:IsProtected())
end

-- Blizzard shows these two whenever the mouse is over the minimap.
local function HideZoomButtons()
	if Minimap.ZoomIn then
		Minimap.ZoomIn:Hide()
	end
	if Minimap.ZoomOut then
		Minimap.ZoomOut:Hide()
	end
end

-- Hide what is attached to the minimap. Runs when the minimap is moved into the window and
-- now and then while it is there, because addons add things later.
function Module:SweepChildren()
	if not saved then
		return
	end
	CollectPinSets()
	HideZoomButtons()
	-- Addons use their pins again elsewhere, such as on the world map.
	for pin in pairs(raisedPins) do
		if pin:GetParent() ~= Minimap and CanTouch(pin) then
			raisedPins[pin] = nil
			pin:SetIgnoreParentAlpha(false)
		end
	end
	for _, child in ipairs({ Minimap:GetChildren() }) do
		if not ns.IsSecret(child) and CanTouch(child) then
			if IsMapPin(child) then
				if not raisedPins[child] and not child:IsIgnoringParentAlpha() then
					raisedPins[child] = true
					child:SetIgnoreParentAlpha(true)
				end
			elseif child ~= Minimap.ZoomIn and child ~= Minimap.ZoomOut and child:IsShown() then
				hiddenChildren[child] = true
				child:Hide()
			end
		end
	end
end

local function RestoreChildren()
	for child in pairs(hiddenChildren) do
		if CanTouch(child) then
			child:Show()
		end
	end
	wipe(hiddenChildren)
	for pin in pairs(raisedPins) do
		if CanTouch(pin) then
			pin:SetIgnoreParentAlpha(false)
		end
	end
	wipe(raisedPins)
end

-- The game's optional coordinates text hangs below the minimap; hang it below the window.
local function GetCoordinates()
	local minimapContainer = MinimapCluster and MinimapCluster.MinimapContainer
	return minimapContainer and minimapContainer.PlayerCoords
end

local function MoveCoordinates(window)
	local coordinates = GetCoordinates()
	if coordinates and CanTouch(coordinates) then
		savedCoordinates = SavePoints(coordinates)
		coordinates:ClearAllPoints()
		coordinates:SetPoint("BOTTOM", window, "BOTTOM", 0, -24)
	end
end

local function RestoreCoordinates()
	local coordinates = GetCoordinates()
	if savedCoordinates and coordinates and CanTouch(coordinates) then
		RestorePoints(coordinates, savedCoordinates, coordinates:GetParent())
	end
	savedCoordinates = nil
end

-- Zoom ---------------------------------------------------------------------------------
-- The game keeps two zooms, one for outdoors ("outside") and one for caves and the like
-- ("inside"), and changes between them by itself. Both are put back when the window closes.
-- A zoom can only be set while its slot is in use, so the other one waits until it is.

local zoomFrame = CreateFrame("Frame")
local ZOOM_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "MINIMAP_UPDATE_ZOOM" }

-- Which of the two zooms is in use: the one whose reach matches what the game reports.
local function GetSlot(zoom)
	local radius = Module:GetRadius()
	for slot, radii in pairs(RADII) do
		local expected = radii[zoom + 1]
		if expected and math.abs(expected - radius) < 2 then
			return slot
		end
	end
	return IsIndoors() and "inside" or "outside"
end

-- Change the zoom, remembering your own one.
local function SetZoom(zoom)
	local current = GetZoom()
	if not current or current == zoom then
		return
	end
	local slot = GetSlot(current)
	if not ownZoom[slot] then
		ownZoom[slot] = current
	end
	lastChange = GetTime()
	settledAt = lastChange
	local radius = Module:GetRadius()
	Minimap:SetZoom(zoom)
	local from, to = RADII[slot][current + 1], RADII[slot][zoom + 1]
	expected = nil
	if from and to then
		expected = { zoom = zoom, radius = radius * to / from, expires = lastChange + REPORT_DELAY }
	end
end

-- Put back the zoom of the slot in use.
local function RestoreSlot()
	local current = GetZoom()
	local slot = current and GetSlot(current)
	local zoom = slot and ownZoom[slot]
	if zoom then
		ownZoom[slot] = nil
		if zoom ~= current then
			Minimap:SetZoom(zoom)
		end
	end
end

local function RestoreZoom()
	RestoreSlot()
	for _, event in ipairs(ZOOM_EVENTS) do
		if next(ownZoom) then
			zoomFrame:RegisterEvent(event)
		else
			zoomFrame:UnregisterEvent(event)
		end
	end
end

local function StopWaitingForZoom()
	for _, event in ipairs(ZOOM_EVENTS) do
		zoomFrame:UnregisterEvent(event)
	end
end

zoomFrame:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGOUT" then
		RestoreSlot() -- the game remembers the zoom between sessions
	elseif not saved and ns.Minimap.CanModify() then
		RestoreZoom()
	end
end)

-- Moving the minimap in and out ----------------------------------------------------------

-- Put the minimap inside `newHost` (the window's drawing area). Returns false if the game
-- doesn't allow it right now. The game's coordinates text moves below `window`, if given.
-- options (may be nil):
--   rotate - the minimap may turn with you (if the "Rotate Minimap" setting is on)
--   round  - the host is round
function Module:Embed(newHost, window, options)
	if saved then
		return true
	end
	if not ns.Minimap.CanModify() then
		return false
	end
	saved = {
		parent = Minimap:GetParent(), points = SavePoints(Minimap),
		width = Minimap:GetWidth(), height = Minimap:GetHeight(),
		scale = Minimap:GetScale(), alpha = Minimap:GetAlpha(),
		level = Minimap:GetFrameLevel(), strata = Minimap:GetFrameStrata(),
		rotationIgnored = C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored() or false,
	}
	host = newHost
	round = options and options.round or false
	wipe(placed)
	groundShown = nil
	hidden, expected = false, nil
	StopWaitingForZoom()

	local oldScale = Minimap:GetEffectiveScale()
	Minimap:SetParent(host)
	iconScale = oldScale / host:GetEffectiveScale()
	Minimap:SetScale(iconScale)
	if Minimap:GetFrameStrata() ~= host:GetFrameStrata() then
		saved.strataChanged = true
		Minimap:SetFrameStrata(host:GetFrameStrata())
	end
	Minimap:SetFrameLevel(host:GetFrameLevel() + LEVEL_IN_WINDOW)
	Minimap:ClearAllPoints()
	Minimap:SetPoint("CENTER", host, "CENTER", 0, 0)
	if C_Minimap.SetIgnoreRotateMinimap then
		-- The window is always north-up; the radar turns with you.
		C_Minimap.SetIgnoreRotateMinimap(not (options and options.rotate))
	end
	ns.Minimap:OnLiveIconsEmbedded()
	self:SweepChildren()
	if window then
		MoveCoordinates(window)
	end

	if not enterHookInstalled then
		enterHookInstalled = true
		Minimap:HookScript("OnEnter", function()
			if saved then
				HideZoomButtons()
			end
		end)
	end
	return true
end

-- Put the minimap back exactly as it was. Returns false if the game doesn't allow it yet.
function Module:Restore()
	if not saved then
		return true
	end
	if not ns.Minimap.CanModify() then
		return false
	end
	local taken = self:WasTaken()
	local s = saved
	saved = nil
	if not taken then
		Minimap:SetParent(s.parent)
		if s.strataChanged then
			Minimap:SetFrameStrata(s.strata)
		end
		Minimap:SetFrameLevel(s.level)
		Minimap:SetScale(s.scale)
		Minimap:SetSize(s.width, s.height)
		RestorePoints(Minimap, s.points, s.parent)
	end
	Minimap:SetAlpha(s.alpha)
	expected = nil
	if hidden then
		hidden = false
		Minimap:Show()
	end
	if C_Minimap.SetIgnoreRotateMinimap then
		C_Minimap.SetIgnoreRotateMinimap(s.rotationIgnored)
	end
	RestoreChildren()
	RestoreCoordinates()
	Redraw()
	RestoreZoom()
	ns.Minimap:OnLiveIconsRestored()
	host = nil
	return true
end

-- shown = false: icons only (on a drawn map).
-- shown = true:  the whole minimap, ground included.
function Module:SetGroundShown(shown)
	if not saved or groundShown == shown or not ns.Minimap.CanModify() then
		return
	end
	groundShown = shown
	wipe(placed)
	fresh, expected = true, nil
	Minimap:SetAlpha(shown and 1 or 0)
	if shown then
		RestoreSlot() -- the zoom is yours again here
	end
end

-- For the radar: how strongly the minimap's own ground shows, 0 (icons only) to 1. Unlike
-- SetGroundShown, the zoom stays where PlaceOnMap put it.
function Module:SetGroundAlpha(alpha)
	if not saved or not ns.Minimap.CanModify() then
		return
	end
	local shown = alpha > 0
	if groundShown ~= shown then
		groundShown = shown
		wipe(placed)
		fresh, expected = true, nil
		settledAt = GetTime()
	end
	if Minimap:GetAlpha() ~= alpha then
		Minimap:SetAlpha(alpha)
	end
end

local function SetHidden(hide)
	if hidden ~= hide then
		hidden = hide
		lastChange = GetTime()
		settledAt = lastChange
		wipe(placed)
		Minimap:SetShown(not hide)
	end
end

-- Size and place the minimap in the window, in the window's own pixels, and set its zoom if one
-- is given. x and y are how far its middle is from the window's middle.
local function ApplyPlace(size, x, y, zoom)
	SetHidden(false)
	local resized = not placed.size or math.abs(size - placed.size) > 0.5
	if resized then
		placed.size = size
		Minimap:SetSize(size / iconScale, size / iconScale)
	end
	if resized or placed.x ~= x or placed.y ~= y then
		placed.x, placed.y = x, y
		Minimap:ClearAllPoints()
		Minimap:SetPoint("CENTER", host, "CENTER", x / iconScale, y / iconScale)
	end
	-- A change of zoom draws the icons again by itself.
	if zoom and zoom ~= GetZoom() then
		SetZoom(zoom)
	elseif resized then
		Redraw()
	end
end

-- The widest zoom whose reach fits in `room` yards, and that reach. Nil if none fits. Uses the
-- game's own report for the zoom in use and works out the others from it.
local function FindZoom(room)
	local current = GetZoom()
	if not current then
		return nil
	end
	local radii = RADII[GetSlot(current)]
	local radius = Module:GetRadius()
	local mayWiden = GetTime() - lastChange >= WIDEN_DELAY
	for zoom = 0, Minimap:GetZoomLevels() - 1 do
		if radii[zoom + 1] and radii[current + 1] then
			local reach = radius * radii[zoom + 1] / radii[current + 1]
			local widens = not fresh and (hidden or zoom < current)
			if reach * (widens and WIDEN_ROOM or 1) <= room and (mayWiden or not widens) then
				return zoom, reach
			end
		end
	end
	return nil
end

-- On a drawn map: match its scale, with the minimap's middle on the player, at (x, y) from the
-- window's middle. The window is twice halfWidth by twice halfHeight.
function Module:PlaceOnMap(pixelsPerYard, x, y, halfWidth, halfHeight)
	if not saved or not ns.Minimap.CanModify() then
		return
	end
	local room = math.min(halfWidth - math.abs(x), halfHeight - math.abs(y)) - ICON_MARGIN
	local zoom, reach
	if room > 0 then
		zoom, reach = FindZoom(room / pixelsPerYard)
	end
	if zoom then
		ApplyPlace(2 * reach * pixelsPerYard, x, y, zoom)
	else
		SetHidden(true)
	end
	fresh = false
end
-- Anywhere else: as big as fits in the window.
function Module:FillWindow()
	if saved and host and ns.Minimap.CanModify() then
		ApplyPlace(math.min(host:GetWidth(), host:GetHeight()), 0, 0)
	end
end

-- Pixels per yard of the minimap's own ground while it fills the window.
function Module:GetFilledScale()
	return (placed.size or 0) / 2 / self:GetRadius()
end

-- One mouse-wheel step of the minimap's own zoom.
function Module:StepZoom(delta)
	local zoom = GetZoom()
	if not zoom then
		return
	end
	zoom = zoom + (delta > 0 and 1 or -1)
	if zoom >= 0 and zoom < Minimap:GetZoomLevels() then
		Minimap:SetZoom(zoom)
	end
end

function Module:OnEnable()
	zoomFrame:RegisterEvent("PLAYER_LOGOUT")
end

ns:RegisterModule(Module)
