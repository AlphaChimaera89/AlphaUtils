-- AlphaUtils V2: Minimap.lua
-- The game's minimap: clicks, double-click, and the optional square shape.
--
-- ---------------------------------------------------------------------------
-- HOW THE PING IS SUPPRESSED (so it can be checked in game)
-- ---------------------------------------------------------------------------
-- The minimap ping comes from Blizzard's Lua code, not from the game engine. In the
-- WoW: Forever client (Blizzard_Minimap, Mainline/Minimap.xml and Minimap.lua,
-- build 1.60.1) the Minimap frame declares
--     <OnMouseUp method="OnClick"/>
-- and MinimapMixin:OnClick() calls Minimap:PingLocation(x, y) for every mouse button.
--
-- This file replaces the Minimap's "OnMouseUp" script with a thin wrapper, using
-- Minimap:GetScript("OnMouseUp") and Minimap:SetScript("OnMouseUp", ...).
--   * Left button:   the original handler is NOT called, so nothing pings. The release
--                    is used for clicking icons and for the double-click.
--   * Other buttons: passed unchanged to the original handler, so right-click works
--                    exactly as it does without this addon.
-- Minimap:PingLocation itself is not changed, so pings from your group still work.
--
-- To check in game, print every ping call (a /reload removes this):
--     /run hooksecurefunc(Minimap, "PingLocation", function() print("ping") end)
-- A left-click or double-click should print nothing; a right-click prints "ping".
-- ---------------------------------------------------------------------------
--
-- WHAT A LEFT-CLICK DOES
--   * Double-click: opens the map window (MapWindow.lua), or closes it again. Not while
--     Gathering Assist's radar has the minimap (GatheringRadar.lua): the minimap goes from
--     normal to the map window, or from normal to the radar, never straight between the two.
--   * Single click on an icon: points the direction arrow (DirectionArrow.lua) at it.
--     The game can say WHAT is under the mouse but not WHERE it is, so the place is
--     worked out from where the mouse is. A single click waits a moment first, in case
--     it turns out to be half of a double-click.
--   * While the radar has the minimap, every click goes to the radar instead (it only takes
--     clicks while Alt is held: Alt-click takes a node off the gathering route).

local _, ns = ...

local Module = {}
ns.Minimap = Module

local DOUBLE_CLICK_WINDOW = 0.4  -- most seconds between the two left-button releases

local originalOnMouseUp          -- Blizzard's handler (MinimapMixin:OnClick)
local originalOnMouseWheel
local handlersInstalled = false
local lastLeftUpTime             -- GetTime() of the previous left release on the map
local pendingClick               -- timer: a single click waiting to see if it is a double

-- Changing the minimap is only blocked if it is a protected frame (for example because
-- another addon attached a secure button to it) while you are in combat.
function Module.CanModify()
	return not (InCombatLockdown() and Minimap:IsProtected())
end

-- The minimap's place and size on screen, in UIParent units: left, bottom, width, height.
function Module:GetScreenRect()
	local left, bottom, width, height = Minimap:GetRect()
	if not left then
		return nil
	end
	local ratio = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
	return left * ratio, bottom * ratio, width * ratio, height * ratio
end

-- Opening and closing the map window --------------------------------------------------

local isExpanded = false -- what the user asked for; starts closed every session

function Module:SetExpanded(expanded, instant)
	if expanded and ns.GatheringRadar:IsActive() then
		return -- turn the radar off first
	end
	isExpanded = expanded and true or false
	ns.MapWindow:SetOpen(isExpanded, instant)
	ns.MinimapButton:Update()
end

function Module:Toggle()
	self:SetExpanded(not isExpanded)
end

function Module:IsExpanded()
	return isExpanded
end

-- The map window had to close by itself.
function Module:OnWindowClosed()
	isExpanded = false
	ns.MinimapButton:Update()
end

-- Square minimap ----------------------------------------------------------------------
-- In the Forever client the round look comes from two things, both set by
-- MinimapClusterMixin:UpdateMinimapConfig() (Blizzard_Minimap/Camelot/Minimap.lua):
--   * Minimap:SetMaskTexture("ui-hud-minimap-frame-generic-mask")  - the round cut-out
--   * MinimapCompassTexture (+ MinimapCompassTextureUnderlay when rotating) - the ring
-- Square mode swaps the mask for a solid square texture, hides the ring, and draws a
-- square frame in the same style. Blizzard runs UpdateMinimapConfig again when the
-- "Rotate Minimap" option changes, so a post-hook puts square mode back afterwards.
-- While the minimap sits in the map window (LiveIcons.lua) it always uses the square mask, and
-- in Gathering Assist's radar always the round one.

local SQUARE_MASK = "Interface\\Buttons\\WHITE8X8"
local ROUND_MASK = "ui-hud-minimap-frame-generic-mask" -- what Blizzard sets

-- The square frame copies Forever's round frame (atlas "UI-HUD-Minimap-Frame", drawn
-- from its "-c60" Forever art): a bevelled bronze band with a dark outline, a soft
-- shadow on both sides, segment seams, and the small triangle marker at the top.
-- The band is rebuilt as nested one-pixel rings whose colours were sampled from that
-- texture across the ring (inner shadow -> outline -> bevel -> outline -> outer
-- shadow). Each side uses the colours sampled at the matching point of the ring
-- (top, bottom, left, right), so the light falls the same way, and nesting the rings
-- gives mitred corners. Values are { r, g, b, a } in 0-255.
local BORDER_FIRST_OFFSET = -6 -- first ring starts 6 px inside the map edge, like the original
local BORDER_PROFILE = {
	top = {
		{ 0, 0, 0, 38 }, { 0, 0, 0, 101 }, { 22, 12, 7, 204 }, { 69, 38, 21, 255 }, { 70, 40, 22, 255 },
		{ 68, 38, 22, 255 }, { 170, 130, 89, 255 }, { 194, 163, 122, 255 }, { 169, 141, 105, 255 },
		{ 150, 120, 84, 255 }, { 123, 92, 61, 255 }, { 48, 31, 19, 219 }, { 0, 0, 0, 117 }, { 0, 0, 0, 44 },
		{ 0, 0, 0, 10 },
	},
	bottom = {
		{ 0, 0, 0, 24 }, { 0, 0, 0, 76 }, { 7, 3, 2, 167 }, { 77, 52, 31, 248 }, { 142, 110, 71, 255 },
		{ 146, 115, 74, 255 }, { 168, 140, 95, 255 }, { 148, 127, 92, 255 }, { 38, 22, 12, 255 },
		{ 48, 32, 16, 255 }, { 49, 28, 11, 255 }, { 29, 14, 4, 238 }, { 2, 1, 0, 145 }, { 0, 0, 0, 66 },
		{ 0, 0, 0, 19 },
	},
	left = {
		{ 0, 0, 0, 46 }, { 0, 0, 0, 116 }, { 33, 19, 11, 224 }, { 63, 35, 20, 255 }, { 65, 38, 23, 255 },
		{ 65, 38, 22, 255 }, { 163, 119, 71, 255 }, { 142, 107, 65, 255 }, { 101, 75, 47, 255 },
		{ 103, 78, 50, 255 }, { 99, 76, 47, 255 }, { 26, 18, 11, 198 }, { 0, 0, 0, 102 }, { 0, 0, 0, 39 },
		{ 0, 0, 0, 6 },
	},
	right = {
		{ 0, 0, 0, 24 }, { 0, 0, 0, 75 }, { 16, 12, 9, 170 }, { 87, 63, 40, 250 }, { 111, 83, 53, 255 },
		{ 101, 75, 47, 255 }, { 132, 106, 77, 255 }, { 161, 136, 104, 255 }, { 98, 74, 49, 255 },
		{ 92, 69, 44, 255 }, { 91, 67, 43, 255 }, { 61, 43, 28, 240 }, { 4, 3, 2, 146 }, { 0, 0, 0, 66 },
		{ 0, 0, 0, 19 },
	},
}
-- Segment seams like the ones on the ring: a dark line with a light edge across the band.
local SEAM_POSITIONS = { 0.25, 0.75 }           -- along each side
local SEAM_INNER, SEAM_OUTER = -3, 5             -- band extent, relative to the map edge
local SEAM_DARK = { 40, 22, 10, 242 }
local SEAM_LIGHT = { 214, 176, 124, 190 }
-- Blizzard's own top marker: this atlas holds only the triangle, drawn for a frame
-- centred on Blizzard's 198 px minimap, so its top sits (atlas height - 198) / 2
-- above the map's top edge. Anchoring it that way puts it on the top band of any size.
local TOP_MARKER_ATLAS = "UI-HUD-Minimap-Frame-Pointer"
local NATIVE_MAP_SIZE = 198

local squareApplied = false
local shapeHookInstalled = false
local squareBorder

local function IsSquareWanted()
	return ns.db and ns.db.squareMinimap and true or false
end

-- Shape changes touch Minimap and MinimapCluster's children.
local function CanModifyShape()
	if not InCombatLockdown() then
		return true
	end
	return not (Minimap:IsProtected() or (MinimapCluster and MinimapCluster:IsProtected()))
end

-- Build the square bronze frame around `target` (the minimap here, and the map window
-- in MapWindow.lua). The frame's textures belong to a new frame parented to `parent`.
-- With resizable = true the seams are re-placed whenever the target changes size.
local function CreateBronzeSquareFrame(target, parent, resizable)
	local holder = CreateFrame("Frame", nil, parent or target)
	holder:SetAllPoints(target)
	holder:EnableMouse(false)

	local function AddRect(subLevel, color)
		local tex = holder:CreateTexture(nil, "OVERLAY", nil, subLevel)
		tex:SetColorTexture(color[1] / 255, color[2] / 255, color[3] / 255, color[4] / 255)
		return tex
	end
	-- Anchored to the target's corners, so the frame follows its size and scale.
	local function Place(tex, point1, x1, y1, point2, x2, y2)
		tex:ClearAllPoints()
		tex:SetPoint("TOPLEFT", target, point1, x1, y1)
		tex:SetPoint("BOTTOMRIGHT", target, point2, x2, y2)
	end

	-- Nested rings. Ring i covers distance [o, o + 1] outside the map edge
	-- (negative = inside). Top and bottom span the corners; the sides fit between.
	for i = 1, #BORDER_PROFILE.top do
		local o = BORDER_FIRST_OFFSET + i - 1
		Place(AddRect(0, BORDER_PROFILE.top[i]), "TOPLEFT", -(o + 1), o + 1, "TOPRIGHT", o + 1, o)
		Place(AddRect(0, BORDER_PROFILE.bottom[i]), "BOTTOMLEFT", -(o + 1), -o, "BOTTOMRIGHT", o + 1, -(o + 1))
		Place(AddRect(0, BORDER_PROFILE.left[i]), "TOPLEFT", -(o + 1), o, "BOTTOMLEFT", -o, -o)
		Place(AddRect(0, BORDER_PROFILE.right[i]), "TOPRIGHT", o, o, "BOTTOMRIGHT", o + 1, -o)
	end

	-- Seams across the band on every side (positions depend on the target's size).
	local seams = {}
	for _, fraction in ipairs(SEAM_POSITIONS) do
		for line, color in ipairs({ SEAM_DARK, SEAM_LIGHT }) do
			seams[#seams + 1] = {
				fraction = fraction, d = line - 1, -- the light line sits next to the dark one
				top = AddRect(1, color), bottom = AddRect(1, color),
				left = AddRect(1, color), right = AddRect(1, color),
			}
		end
	end
	local function LayoutSeams()
		local width, height = target:GetSize()
		for _, s in ipairs(seams) do
			local x = math.floor(width * s.fraction + 0.5) + s.d
			local y = -math.floor(height * s.fraction + 0.5) - s.d
			Place(s.top, "TOPLEFT", x, SEAM_OUTER, "TOPLEFT", x + 1, SEAM_INNER)
			Place(s.bottom, "BOTTOMLEFT", x, -SEAM_INNER, "BOTTOMLEFT", x + 1, -SEAM_OUTER)
			Place(s.left, "TOPLEFT", -SEAM_OUTER, y, "TOPLEFT", -SEAM_INNER, y - 1)
			Place(s.right, "TOPRIGHT", SEAM_INNER, y, "TOPRIGHT", SEAM_OUTER, y - 1)
		end
	end
	LayoutSeams()
	if resizable then
		target:HookScript("OnSizeChanged", LayoutSeams)
	end

	-- The triangle marker at the top (north in the fixed view, facing when rotating).
	local atlasInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(TOP_MARKER_ATLAS)
	if atlasInfo then
		local marker = holder:CreateTexture(nil, "OVERLAY", nil, 2)
		marker:SetAtlas(TOP_MARKER_ATLAS, true)
		marker:SetPoint("TOP", target, "TOP", 0, ((atlasInfo.height or NATIVE_MAP_SIZE) - NATIVE_MAP_SIZE) / 2)
	end
	return holder
end
Module.CreateBronzeSquareFrame = CreateBronzeSquareFrame

-- The cut-out the minimap needs while it is away from its own place.
local function EmbeddedMask()
	return ns.LiveIcons:IsRound() and ROUND_MASK or SQUARE_MASK
end

local function GetSquareBorder()
	if not squareBorder then
		squareBorder = CreateBronzeSquareFrame(Minimap, Minimap, false)
	end
	return squareBorder
end

-- Ask LibDBIcon (used by many addons for their minimap buttons) to place its buttons
-- again for the new shape. Does nothing if no addon has loaded LibDBIcon.
local function RefreshMinimapButtons()
	local libDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
	if libDBIcon and libDBIcon.GetButtonList and libDBIcon.Refresh then
		for _, name in ipairs(libDBIcon:GetButtonList()) do
			libDBIcon:Refresh(name)
		end
	end
end

-- GetMinimapShape() is how minimap-button addons ask for the shape. It is made here only
-- if no other addon has made it already.
local ownShapeFunction
if not GetMinimapShape then
	ownShapeFunction = function()
		local square = squareApplied
		if ns.LiveIcons and ns.LiveIcons:IsEmbedded() then
			square = not ns.LiveIcons:IsRound()
		end
		return square and "SQUARE" or "ROUND"
	end
	GetMinimapShape = ownShapeFunction
end

local function ApplySquareVisuals()
	Minimap:SetMaskTexture(SQUARE_MASK)
	if MinimapCompassTexture then
		MinimapCompassTexture:Hide()
	end
	if MinimapCompassTextureUnderlay then
		MinimapCompassTextureUnderlay:Hide()
	end
	GetSquareBorder():Show()
end

local function ApplyRoundVisuals()
	if squareBorder then
		squareBorder:Hide()
	end
	if MinimapCompassTexture then
		MinimapCompassTexture:Show()
	end
	if MinimapCluster and MinimapCluster.UpdateMinimapConfig then
		MinimapCluster:UpdateMinimapConfig() -- Blizzard puts back the mask, ring and underlay
	else
		Minimap:SetMaskTexture(ROUND_MASK)
	end
end

local function InstallShapeHook()
	if shapeHookInstalled or not (MinimapCluster and MinimapCluster.UpdateMinimapConfig) then
		return
	end
	shapeHookInstalled = true
	hooksecurefunc(MinimapCluster, "UpdateMinimapConfig", function()
		if not (squareApplied or ns.LiveIcons:IsEmbedded()) then
			return
		end
		if not CanModifyShape() then
			ns:RunAfterCombat("minimapShape", function()
				Module:ApplyShape()
			end)
		elseif ns.LiveIcons:IsEmbedded() then
			Minimap:SetMaskTexture(EmbeddedMask())
		else
			ApplySquareVisuals()
		end
	end)
end

-- Apply the shape chosen in the settings. Until square mode is turned on for the first
-- time this changes nothing, so the normal minimap is left alone.
function Module:ApplyShape()
	if not CanModifyShape() then
		ns:RunAfterCombat("minimapShape", function()
			Module:ApplyShape()
		end)
		return
	end
	InstallShapeHook()
	if ns.LiveIcons:IsEmbedded() then
		return -- OnLiveIconsRestored applies it when the map window or radar closes
	end
	if IsSquareWanted() then
		squareApplied = true
		ApplySquareVisuals()
		RefreshMinimapButtons()
	elseif squareApplied then
		squareApplied = false
		ApplyRoundVisuals()
		RefreshMinimapButtons()
	end
	ns.MinimapButton:Update()
end

function Module:IsSquare()
	return squareApplied
end

-- The minimap has just been put into the map window or the radar.
function Module:OnLiveIconsEmbedded()
	InstallShapeHook()
	Minimap:SetMaskTexture(EmbeddedMask())
	ns.MinimapButton:Update()
end

-- The minimap is back in its own place: give it back its shape.
function Module:OnLiveIconsRestored()
	ns.MinimapButton:Update()
	if IsSquareWanted() or squareApplied then
		self:ApplyShape()
		return
	end
	-- Another addon may be drawing a square minimap of its own.
	local shape = GetMinimapShape and GetMinimapShape ~= ownShapeFunction and GetMinimapShape()
	Minimap:SetMaskTexture(shape == "SQUARE" and SQUARE_MASK or ROUND_MASK)
end

-- Which icon is under the mouse -------------------------------------------------------

-- Keep the first line of an icon's name, without colour codes and pictures.
local function CleanName(text)
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
	text = text:match("^%s*([^\n]-)%s*$") or text:match("^%s*([^\n]*)") or ""
	if text == "" then
		return nil
	end
	return text
end

-- Returns true and the icon's name if the mouse is on one of the minimap's icons. This is
-- the same question the game asks to fill in the minimap's tooltip. The name is nil when
-- the game hides it.
local function ReadIconUnderMouse()
	if not (C_TooltipInfo and C_TooltipInfo.GetMinimapMouseover) then
		return false
	end
	local ok, data = pcall(C_TooltipInfo.GetMinimapMouseover)
	if not ok or not data then
		return false
	end
	if ns.IsSecret(data) then
		return true
	end
	local lines = data.lines
	if not lines then
		return false
	end
	if ns.IsSecret(lines) then
		return true
	end
	local first = lines[1]
	if not first then
		return false
	end
	if ns.IsSecret(first) then
		return true
	end
	local text = first.leftText
	if not text then
		return false
	end
	if ns.IsSecret(text) then
		return true
	end
	if text == "" then
		return false
	end
	return true, CleanName(text)
end

local function IsRotating()
	if C_Minimap and C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored() then
		return false
	end
	return GetCVar and GetCVar("rotateMinimap") == "1"
end

-- The world place under the mouse on the normal, small minimap.
local function MouseToWorld()
	local world, x, y = ns.World.GetPlayer()
	local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
	if not world or not radius or ns.IsSecret(radius) or radius <= 0 then
		return nil
	end
	local centerX, centerY = Minimap:GetCenter()
	if not centerX then
		return nil
	end
	local scale = Minimap:GetEffectiveScale()
	local cursorX, cursorY = GetCursorPosition()
	local yardsPerPixel = radius / (Minimap:GetWidth() / 2)
	local right = (cursorX / scale - centerX) * yardsPerPixel
	local up = (cursorY / scale - centerY) * yardsPerPixel
	if IsRotating() then
		local facing = ns.World.GetFacing()
		if not facing then
			return nil
		end
		local sin, cos = math.sin(facing), math.cos(facing)
		return world, x + up * cos + right * sin, y + up * sin - right * cos
	end
	return world, x + up, y - right
end

-- What the arrow should point at if the mouse is on a minimap icon, or nil.
local function FindIconTarget()
	local found, name = ReadIconUnderMouse()
	if not found then
		return nil
	end
	local world, x, y
	if ns.LiveIcons:IsEmbedded() then
		world, x, y = ns.MapWindow:MouseToWorld()
	else
		world, x, y = MouseToWorld()
	end
	if not world then
		return nil
	end
	return { world = world, x = x, y = y, name = name }
end

-- Clicks ------------------------------------------------------------------------------

local function CancelPendingClick()
	if pendingClick then
		pendingClick:Cancel()
		pendingClick = nil
	end
end

-- A left click anywhere on the minimap or the map window. `target` is what the arrow
-- should point at, or nil if no icon was clicked.
function Module:HandleLeftClick(target)
	CancelPendingClick()
	local now = GetTime()
	if lastLeftUpTime and now - lastLeftUpTime <= DOUBLE_CLICK_WINDOW then
		lastLeftUpTime = nil -- a third click starts a new pair
		self:Toggle()
		return
	end
	lastLeftUpTime = now
	if target then
		pendingClick = C_Timer.NewTimer(DOUBLE_CLICK_WINDOW, function()
			pendingClick = nil
			ns.DirectionArrow:SetTarget(target)
		end)
	end
end

-- The mouse was used for something else (dragging), so this is not part of a double-click.
function Module:ForgetClick()
	lastLeftUpTime = nil
	CancelPendingClick()
end

-- Same "is the click on the map" test Blizzard's OnClick uses (a circle), or the whole
-- square when square mode is on.
local function IsMouseOverMap(frame)
	local centerX, centerY = frame:GetCenter()
	if not centerX then
		return false
	end
	local cursorX, cursorY = GetCursorPosition()
	local scale = frame:GetEffectiveScale()
	local dx, dy = cursorX / scale - centerX, cursorY / scale - centerY
	local halfWidth = frame:GetWidth() / 2
	if squareApplied then
		return math.abs(dx) <= halfWidth and math.abs(dy) <= frame:GetHeight() / 2
	end
	return dx * dx + dy * dy < halfWidth * halfWidth
end

local function OnMinimapMouseUp(self, button, ...)
	if ns.GatheringRadar:IsActive() then
		-- The radar has the minimap. It only takes clicks while Alt is held (Alt-click takes a
		-- node off the route); nothing pings and nothing opens.
		ns.GatheringRadar:OnMinimapClick(button)
		return
	end
	if button ~= "LeftButton" then
		-- Right-click and every other button: exactly as without this addon.
		if originalOnMouseUp then
			return originalOnMouseUp(self, button, ...)
		end
		return
	end

	-- Left button: the original handler (which calls Minimap:PingLocation) is deliberately
	-- not called. This is the ping suppression.
	if ns.LiveIcons:IsEmbedded() then
		if ns.MapWindow:EndDrag() then
			Module:ForgetClick()
			return
		end
	elseif not IsMouseOverMap(self) then
		Module:ForgetClick()
		return
	end
	Module:HandleLeftClick(FindIconTarget())
end

local function OnMinimapMouseDown(_, button)
	if button == "LeftButton" and ns.LiveIcons:IsEmbedded() and not ns.GatheringRadar:IsActive() then
		ns.MapWindow:BeginDrag()
	end
end

local function OnMinimapMouseWheel(self, delta, ...)
	if ns.GatheringRadar:IsActive() then
		return -- the radar leaves the wheel to the camera (and turns the minimap's wheel off)
	elseif ns.LiveIcons:IsEmbedded() then
		ns.MapWindow:OnWheel(delta)
	elseif originalOnMouseWheel then
		return originalOnMouseWheel(self, delta, ...)
	end
end

local function InstallHandlers()
	if handlersInstalled then
		return
	end
	if not Module.CanModify() then
		ns:RunAfterCombat("minimapHandlers", InstallHandlers)
		return
	end
	handlersInstalled = true
	originalOnMouseUp = Minimap:GetScript("OnMouseUp")
	Minimap:SetScript("OnMouseUp", OnMinimapMouseUp)
	originalOnMouseWheel = Minimap:GetScript("OnMouseWheel")
	Minimap:SetScript("OnMouseWheel", OnMinimapMouseWheel)
	Minimap:HookScript("OnMouseDown", OnMinimapMouseDown)
end

function Module:OnEnable()
	if not Minimap then
		return
	end
	InstallHandlers()
	self:ApplyShape()
	-- The minimap has to be in its own place while Edit Mode is open.
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Enter", function()
			if isExpanded then
				Module:SetExpanded(false, true)
			end
			ns.GatheringRadar:SetActive(false)
		end, Module)
	end
end

ns:RegisterModule(Module)
