-- AlphaUtils: Minimap.lua
-- Feature 1: double-click the minimap to expand it; double-click again to restore.
-- Feature 2: suppress the minimap ping on LEFT-click only.
--
-- ---------------------------------------------------------------------------
-- HOW THE PING IS SUPPRESSED (so it can be checked in game)
-- ---------------------------------------------------------------------------
-- The minimap ping is triggered from Blizzard Lua, not inside the engine. In the
-- WoW: Forever client (Blizzard_Minimap, Mainline/Minimap.xml and Minimap.lua,
-- build 1.60.1) the Minimap frame declares
--     <OnMouseUp method="OnClick"/>
-- and MinimapMixin:OnClick() turns the cursor position into map offsets and calls
--     Minimap:PingLocation(x, y)
-- for every mouse button. That function has no button check, and nothing else in
-- Blizzard_Minimap calls PingLocation.
--
-- AlphaUtils replaces the Minimap's "OnMouseUp" script with a thin wrapper, using
-- Minimap:GetScript("OnMouseUp") and Minimap:SetScript("OnMouseUp", ...). See
-- InstallClickHandler() below.
--   * LeftButton:    the original handler is NOT called, so PingLocation never
--                    runs. The release is only used to detect a double-click.
--   * Other buttons: passed unchanged to the original handler, so right-click
--                    (and middle or extra buttons) behave exactly as default.
-- A double-click is two LeftButton releases, so neither one can ping.
-- Minimap:PingLocation itself is not modified, so pings from party members or
-- other addons are not affected.
--
-- To check in game, print every ping call (a /reload removes the hook):
--     /run hooksecurefunc(Minimap, "PingLocation", function() print("ping") end)
-- A left-click or double-click should print nothing; a right-click prints "ping".
-- ---------------------------------------------------------------------------
--
-- EXPANSION has two forms:
--   * "wide"    (outdoors): WideMap.lua opens a bigger window anchored at the
--                minimap's outer corner and draws the world from the game's map art,
--                so more ground is visible. The game's minimap can't do this itself:
--                its range is fixed by its zoom level, whatever its size.
--   * "magnify" (indoors, caves, dungeons - anywhere without usable map art): the
--                game's minimap is enlarged with Minimap:SetScale(), as in earlier
--                versions. Width and height grow by exactly the same factor. While it
--                is not at its default size it is pinned by the corner that faces the
--                nearest screen corner, and its anchors and scale are put back after.
-- The form switches automatically while expanded (e.g. walking into a cave).
--
-- Feature 4: optional square minimap (see "Square minimap" below). It only changes
-- the mask texture and the border art, so scaling, clicks, zoom and tracking are
-- unaffected.

local _, ns = ...

local Module = {}
ns.Minimap = Module

local TWEEN_DURATION = 0.25      -- seconds
local DOUBLE_CLICK_WINDOW = 0.4  -- max seconds between the two left-button releases

local originalOnMouseUp          -- Blizzard's handler (MinimapMixin:OnClick)
local clickHandlerInstalled = false
local lastLeftUpTime             -- GetTime() of the previous left release on the map

local isExpanded = false         -- the state the user asked for (not persisted)
local mode                       -- "wide" or "magnify" while not at rest, else nil
local savedLayout                -- { scale, points } while the minimap is not at default
local cornerAnchor               -- 1x1 helper frame pinned at the minimap's corner
local nativeHidden = false       -- the game's minimap is faded out under the wide map
local wantNativeHidden = false   -- what was last asked for (a change can wait for combat to end)

local tween = { from = 1, to = 1, elapsed = 0 }
local tweenDriver = CreateFrame("Frame") -- only carries an OnUpdate while animating

-- Helpers --------------------------------------------------------------------

-- SetScale/SetPoint on Minimap are only blocked if the frame is protected (for
-- example because another addon anchored a secure frame to it) during combat.
local function CanModifyMinimap()
	return not (InCombatLockdown() and Minimap:IsProtected())
end

local function GetExpansionFactor()
	return 1 + ns.NormalizeExpansion(ns.db and ns.db.minimapExpansion) / 100
end

-- Returns the corner of `frame` that faces the nearest screen corner, plus that
-- corner's position in UIParent coordinates.
local function GetCornerInUIParentSpace(frame)
	local left, bottom, width, height = frame:GetRect()
	if not left then
		return nil
	end
	local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	left, bottom, width, height = left * ratio, bottom * ratio, width * ratio, height * ratio

	local uiWidth, uiHeight = UIParent:GetSize()
	local vertical = (bottom + height / 2 >= uiHeight / 2) and "TOP" or "BOTTOM"
	local horizontal = (left + width / 2 >= uiWidth / 2) and "RIGHT" or "LEFT"
	local x = (horizontal == "RIGHT") and (left + width) or left
	local y = (vertical == "TOP") and (bottom + height) or bottom
	return vertical .. horizontal, x, y
end

-- Remember the default layout, then pin the minimap by its corner so that
-- SetScale grows it away from that corner. The corner offset is 0, so it does not
-- move while the scale changes.
local function SaveLayoutAndPinCorner()
	local points = {}
	for i = 1, Minimap:GetNumPoints() do
		local point, relativeTo, relativePoint, x, y = Minimap:GetPoint(i)
		points[i] = { point, relativeTo, relativePoint, x, y }
	end
	savedLayout = { scale = Minimap:GetScale(), points = points }

	local corner, x, y = GetCornerInUIParentSpace(Minimap)
	if not corner then
		return -- not laid out yet; scale from the existing anchors instead
	end
	if not cornerAnchor then
		cornerAnchor = CreateFrame("Frame", nil, UIParent)
		cornerAnchor:SetSize(1, 1)
	end
	cornerAnchor:ClearAllPoints()
	cornerAnchor:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)

	Minimap:ClearAllPoints()
	Minimap:SetPoint(corner, cornerAnchor, "BOTTOMLEFT", 0, 0)
end

local function RestoreLayout()
	if not savedLayout then
		return
	end
	Minimap:SetScale(savedLayout.scale)
	Minimap:ClearAllPoints()
	for _, p in ipairs(savedLayout.points) do
		Minimap:SetPoint(p[1], p[2] or Minimap:GetParent(), p[3], p[4], p[5])
	end
	savedLayout = nil
end

local function FinishTransition()
	if not isExpanded then
		RestoreLayout()
		mode = nil
	end
end

-- Tween ----------------------------------------------------------------------

local function StopTween()
	tweenDriver:SetScript("OnUpdate", nil)
end

local function DeferApply()
	StopTween()
	ns:RunAfterCombat("minimap", function()
		Module:Apply()
	end)
end

local function OnTweenUpdate(_, elapsed)
	if not CanModifyMinimap() then
		DeferApply()
		return
	end
	tween.elapsed = tween.elapsed + elapsed
	local progress = math.min(tween.elapsed / TWEEN_DURATION, 1)
	local eased = progress * progress * (3 - 2 * progress) -- smoothstep; 1 at the end
	Minimap:SetScale(tween.from + (tween.to - tween.from) * eased)
	if progress >= 1 then
		StopTween()
		FinishTransition()
	end
end

local function StartTween(target, instant)
	local current = Minimap:GetScale()
	if instant or math.abs(current - target) < 0.0001 then
		StopTween()
		Minimap:SetScale(target)
		FinishTransition()
		return
	end
	tween.from, tween.to, tween.elapsed = current, target, 0
	tweenDriver:SetScript("OnUpdate", OnTweenUpdate)
end

-- Public API -----------------------------------------------------------------

-- Put a magnified minimap straight back to its default size and anchors.
local function ResetMagnify()
	StopTween()
	if savedLayout then
		Minimap:SetScale(savedLayout.scale)
		RestoreLayout()
	end
end

-- Bring the map to the state that matches isExpanded, the expansion percentage and
-- whether the wide map can be drawn where the player is. Changes to the game's
-- minimap are deferred until after combat if they could be blocked.
function Module:Apply(instant)
	local wideMap = ns.WideMap
	if isExpanded and wideMap and wideMap:IsAvailable() then
		if savedLayout then
			if not CanModifyMinimap() then
				DeferApply()
				return
			end
			ResetMagnify() -- leaving "magnify" (e.g. walked out of a cave)
		end
		if wideMap:Open(GetExpansionFactor(), instant) then
			mode = "wide"
			return
		end
	end

	if mode == "wide" then
		-- Collapsing, or the wide map stopped being available (switch instantly).
		wideMap:Close(instant or isExpanded)
		mode = nil
		if not isExpanded then
			return
		end
	end

	if not CanModifyMinimap() then
		DeferApply()
		return
	end

	local target
	if isExpanded then
		if not savedLayout then
			SaveLayoutAndPinCorner()
		end
		mode = "magnify"
		target = savedLayout.scale * GetExpansionFactor()
	elseif savedLayout then
		target = savedLayout.scale
	else
		StopTween()
		mode = nil
		return -- already at default size and layout
	end
	StartTween(target, instant)
end

function Module:SetExpanded(expanded, instant)
	isExpanded = expanded and true or false
	if ns.WideMap then
		-- While expanded, the wide map watches zone/indoor changes and reports back
		-- through OnWideMapAvailabilityChanged so the form can switch.
		ns.WideMap:SetWatching(isExpanded)
	end
	self:Apply(instant)
end

-- Called by WideMap.lua when the wide map becomes possible or impossible while
-- expanded (zone change, going indoors or outdoors, entering a dungeon).
function Module:OnWideMapAvailabilityChanged()
	if isExpanded then
		self:Apply(true)
	end
end

-- The minimap's outer corner (the one facing the nearest screen corner), its
-- position, and the minimap's size, all in UIParent units. Used to place the wide map.
function Module:GetScreenRect()
	local corner, x, y = GetCornerInUIParentSpace(Minimap)
	if not corner then
		return nil
	end
	local ratio = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
	return corner, x, y, Minimap:GetWidth() * ratio, Minimap:GetHeight() * ratio
end

-- Fade the game's minimap (and the frame and buttons attached to it) out while the
-- wide map covers it, so no part of the round frame shows around the wide map.
function Module:SetNativeHidden(hidden)
	wantNativeHidden = hidden and true or false
	if wantNativeHidden == nativeHidden then
		return -- a change still waiting for combat to end re-reads wantNativeHidden
	end
	if not CanModifyMinimap() then
		ns:RunAfterCombat("minimapAlpha", function()
			Module:SetNativeHidden(wantNativeHidden)
		end)
		return
	end
	nativeHidden = wantNativeHidden
	Minimap:SetAlpha(nativeHidden and 0 or 1)
end

function Module:Toggle()
	self:SetExpanded(not isExpanded)
end

function Module:IsExpanded()
	return isExpanded
end

-- Called by the settings slider. Only resizes if the minimap is expanded.
function Module:OnExpansionChanged()
	if isExpanded then
		self:Apply()
	end
end

-- Square minimap -------------------------------------------------------------
-- In the Forever client the round look comes from two things, both set by
-- MinimapClusterMixin:UpdateMinimapConfig() (Blizzard_Minimap/Camelot/Minimap.lua):
--   * Minimap:SetMaskTexture("ui-hud-minimap-frame-generic-mask")  - the round cut-out
--   * MinimapCompassTexture (+ MinimapCompassTextureUnderlay when rotating) - the ring
-- Square mode swaps the mask for a solid square texture, hides the ring, and draws a
-- square frame in the same style. Blizzard re-runs UpdateMinimapConfig when the
-- "Rotate Minimap" option changes, so a hooksecurefunc post-hook re-applies square
-- mode afterwards. Switching back to round calls Blizzard's own UpdateMinimapConfig
-- to restore the original mask and ring exactly.
-- (The retail-only HybridMinimap used in a few special zones keeps its own round
-- mask; Forever does not appear to use it.)

local SQUARE_MASK = "Interface\\Buttons\\WHITE8X8"
local ROUND_MASK_FALLBACK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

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

-- Shape changes touch Minimap and MinimapCluster children.
local function CanModifyShape()
	if not InCombatLockdown() then
		return true
	end
	return not (Minimap:IsProtected() or (MinimapCluster and MinimapCluster:IsProtected()))
end

-- Build the square bronze frame around `target` (the minimap here, and the wide map
-- in WideMap.lua). The frame's textures belong to a new frame parented to `parent`.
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

local function GetSquareBorder()
	if not squareBorder then
		squareBorder = CreateBronzeSquareFrame(Minimap, Minimap, false)
	end
	return squareBorder
end

-- Ask LibDBIcon (used by many addons for their minimap buttons) to re-place its
-- buttons for the new shape. Does nothing if no addon has loaded LibDBIcon.
local function RefreshMinimapButtons()
	local libDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
	if libDBIcon and libDBIcon.GetButtonList and libDBIcon.Refresh then
		for _, name in ipairs(libDBIcon:GetButtonList()) do
			libDBIcon:Refresh(name)
		end
	end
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
		MinimapCluster:UpdateMinimapConfig() -- Blizzard restores mask, ring and underlay
	else
		Minimap:SetMaskTexture(ROUND_MASK_FALLBACK)
	end
end

local function InstallShapeHook()
	if shapeHookInstalled or not (MinimapCluster and MinimapCluster.UpdateMinimapConfig) then
		return
	end
	hooksecurefunc(MinimapCluster, "UpdateMinimapConfig", function()
		if squareApplied then
			if CanModifyShape() then
				ApplySquareVisuals()
			else
				ns:RunAfterCombat("minimapShape", function()
					Module:ApplyShape()
				end)
			end
		end
	end)
	shapeHookInstalled = true
end

-- Apply the shape chosen in the settings. Until square mode is turned on for the
-- first time this does nothing, so the default minimap is left completely untouched.
function Module:ApplyShape()
	if not CanModifyShape() then
		ns:RunAfterCombat("minimapShape", function()
			Module:ApplyShape()
		end)
		return
	end
	InstallShapeHook()
	if IsSquareWanted() then
		squareApplied = true
		ApplySquareVisuals()
		RefreshMinimapButtons()
	elseif squareApplied then
		squareApplied = false
		ApplyRoundVisuals()
		RefreshMinimapButtons()
	end
	if ns.WideMap then
		ns.WideMap:UpdateShape() -- the wide map follows the same shape
	end
end

function Module:IsSquare()
	return squareApplied
end

-- GetMinimapShape() is the long-standing convention minimap-button addons (e.g.
-- LibDBIcon) use to place their buttons. It is defined only if no other addon has
-- defined it already.
if not GetMinimapShape then
	function GetMinimapShape()
		return squareApplied and "SQUARE" or "ROUND"
	end
end

-- Click handling (ping suppression + double-click) ---------------------------

-- Same "is the click on the map" test Blizzard's OnClick uses (a circle), or the
-- whole square when square mode is on.
local function IsCursorOverMap(frame)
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
	if button ~= "LeftButton" then
		-- Right-click and every other button: unchanged default behaviour.
		if originalOnMouseUp then
			return originalOnMouseUp(self, button, ...)
		end
		return
	end

	-- LeftButton: the original handler (which calls Minimap:PingLocation) is
	-- deliberately not called. This is the ping suppression.
	if not IsCursorOverMap(self) then
		lastLeftUpTime = nil
		return
	end
	local now = GetTime()
	if lastLeftUpTime and (now - lastLeftUpTime) <= DOUBLE_CLICK_WINDOW then
		lastLeftUpTime = nil -- a third click starts a new pair
		Module:Toggle()
	else
		lastLeftUpTime = now
	end
end

local function InstallClickHandler()
	if clickHandlerInstalled then
		return
	end
	if not CanModifyMinimap() then
		ns:RunAfterCombat("minimapClickHandler", InstallClickHandler)
		return
	end
	originalOnMouseUp = Minimap:GetScript("OnMouseUp")
	Minimap:SetScript("OnMouseUp", OnMinimapMouseUp)
	clickHandlerInstalled = true
end

function Module:OnEnable()
	if not Minimap then
		return
	end
	InstallClickHandler()
	self:ApplyShape()
end

ns:RegisterModule(Module)
