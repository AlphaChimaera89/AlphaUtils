-- AlphaUtils V2: DirectionArrow.lua
-- An on-screen arrow that points at the icon you clicked on the minimap or the map window.
--
--   * It turns green when you face the right way and shows the distance.
--   * It goes away when you are within about 10 yards, or when you right-click it.
--   * Move it in Edit Mode. Turn it on or off in the settings or with /alphautils arrow.
--   * It hides where the game gives no position (dungeons) and while you are on a different
--     continent, and comes back by itself afterwards.
--
-- Nothing runs while there is no target. With a target, one OnUpdate turns the arrow and
-- reads your position 10 times a second.

local _, ns = ...

local Module = {}
ns.DirectionArrow = Module

local ARRIVE_YARDS = 10
local TURN_INTERVAL = 0.03       -- seconds between turning the arrow
local POSITION_INTERVAL = 0.1    -- seconds between reading your position
local ARROW_SIZE = 56
local DEFAULT_Y = 200            -- default place: this far above the screen's middle
local ARROW_TEXTURE = "Interface\\AddOns\\AlphaUtilsV2\\Textures\\Arrow"

local db                         -- AlphaUtilsV2DB.arrow
local display, icon, nameText, distanceText, mover
local target                     -- { world, x, y, name } or nil
local moveMode = false
local bearing                    -- direction to the target, in radians from north, turning left

-- Math ---------------------------------------------------------------------------------

-- The angle of (north, west), in radians from north, turning left. Same as atan2(west, north).
local function AngleOf(north, west)
	if north == 0 and west == 0 then
		return 0
	end
	local angle = math.acos(math.max(-1, math.min(1, north / math.sqrt(north * north + west * west))))
	return west >= 0 and angle or -angle
end

-- Bring an angle into -pi..pi.
local function Normalize(angle)
	local full = 2 * math.pi
	angle = angle % full
	return angle > math.pi and angle - full or angle
end

-- Green straight ahead, through yellow, to red behind you.
local function ColorFor(angle)
	local off = math.abs(angle) / math.pi
	if off < 0.5 then
		return off * 2, 1, 0.15
	end
	return 1, 1 - (off - 0.5) * 2, 0.15
end

-- Display -------------------------------------------------------------------------------

local function ApplyScaleAndPosition()
	local scale = (db.scale or 100) / 100
	display:SetScale(scale)
	display:ClearAllPoints()
	local position = db.position
	if position and position.x and position.y then
		display:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x / scale, position.y / scale)
	else
		display:SetPoint("CENTER", UIParent, "CENTER", 0, DEFAULT_Y / scale)
	end
end

local function SavePosition()
	local x, y = display:GetCenter()
	if x and y then
		local scale = display:GetScale()
		db.position = { x = x * scale, y = y * scale }
	end
	ApplyScaleAndPosition()
end

local function SetTexts(name, distance)
	nameText:SetText(name or "")
	distanceText:SetText(distance and string.format("%d yards", math.floor(distance + 0.5)) or "")
end

-- Hide the arrow's parts but keep checking, for example while in a dungeon.
local function SetContentShown(shown)
	icon:SetShown(shown)
	nameText:SetShown(shown)
	distanceText:SetShown(shown)
	display:EnableMouse(shown and not moveMode)
end

local function Turn()
	local facing = bearing and ns.World.GetFacing()
	if not facing then
		return false
	end
	local angle = Normalize(bearing - facing)
	icon:SetRotation(angle)
	icon:SetVertexColor(ColorFor(angle))
	return true
end

local function UpdatePosition()
	local world, x, y = ns.World.GetPlayer()
	if not world or world ~= target.world then
		bearing = nil
		SetContentShown(false)
		return
	end
	local north, west = target.x - x, target.y - y
	local distance = math.sqrt(north * north + west * west)
	if distance <= ARRIVE_YARDS then
		Module:ClearTarget()
		return
	end
	bearing = AngleOf(north, west)
	SetTexts(target.name, distance)
	SetContentShown(Turn())
end

local turnTimer, positionTimer = 0, 0
local function OnUpdate(_, elapsed)
	if moveMode or not target then
		return
	end
	turnTimer, positionTimer = turnTimer + elapsed, positionTimer + elapsed
	if positionTimer >= POSITION_INTERVAL then
		positionTimer, turnTimer = 0, 0
		UpdatePosition()
	elseif turnTimer >= TURN_INTERVAL then
		turnTimer = 0
		if bearing and not Turn() then
			SetContentShown(false)
		end
	end
end

local function Refresh()
	if not display then
		return
	end
	if moveMode then
		icon:SetRotation(0)
		icon:SetVertexColor(ColorFor(0))
		SetTexts("Direction arrow", 100)
		SetContentShown(true)
		display:Show()
	elseif target and db.enabled then
		display:Show()
		UpdatePosition()
	else
		display:Hide()
	end
end

-- Target -----------------------------------------------------------------------------------

-- Point the arrow at a place: { world, x (yards north), y (yards west), name }.
function Module:SetTarget(newTarget)
	target = newTarget
	if target and not target.name then
		target.name = "Marked place"
	end
	Refresh()
end

function Module:GetTarget()
	return target
end

function Module:ClearTarget()
	target, bearing = nil, nil
	Refresh()
end

-- Edit Mode ----------------------------------------------------------------------------------
-- Same look as Blizzard's own Edit Mode boxes (see BuffReminder.lua).

local SELECTION_LAYOUT = {
	["TopRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
	["TopLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
	["BottomLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
	["BottomRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
	["TopEdge"] = { atlas = "_%s-NineSlice-EdgeTop" },
	["BottomEdge"] = { atlas = "_%s-NineSlice-EdgeBottom" },
	["LeftEdge"] = { atlas = "!%s-NineSlice-EdgeLeft" },
	["RightEdge"] = { atlas = "!%s-NineSlice-EdgeRight" },
	["Center"] = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
local HIGHLIGHT_KIT = "editmode-actionbar-highlight"

local function CreateMover()
	local useNineSlice = NineSliceUtil and NineSliceUtil.ApplyLayout and C_Texture and C_Texture.GetAtlasInfo
		and C_Texture.GetAtlasInfo(HIGHLIGHT_KIT .. "-NineSlice-Corner") and true or false
	mover = CreateFrame("Frame", nil, display, useNineSlice and "NineSliceCodeTemplate" or nil)
	mover:SetAllPoints(display)
	mover:SetFrameLevel(display:GetFrameLevel() + 10)
	mover:EnableMouse(true)
	mover:RegisterForDrag("LeftButton")
	if useNineSlice then
		NineSliceUtil.ApplyLayout(mover, SELECTION_LAYOUT, HIGHLIGHT_KIT)
	else
		local fill = mover:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints()
		fill:SetColorTexture(0.35, 0.7, 1, 0.22)
	end
	mover:SetScript("OnDragStart", function()
		display:StartMoving()
	end)
	mover:SetScript("OnDragStop", function()
		display:StopMovingOrSizing()
		SavePosition()
	end)
	mover:Hide()
end

local function SetMoveMode(enabled)
	if not display then
		return
	end
	moveMode = enabled and true or false
	if moveMode and not mover then
		CreateMover()
	end
	if mover then
		mover:SetShown(moveMode)
	end
	Refresh()
end

function Module:ResetPosition()
	db.position = nil
	if display then
		ApplyScaleAndPosition()
	end
end

-- The settings changed.
function Module:OnSettingsChanged()
	if display then
		ApplyScaleAndPosition()
		Refresh()
	end
end

-- Lifecycle --------------------------------------------------------------------------------------

local function CreateDisplay()
	display = CreateFrame("Frame", nil, UIParent)
	display:SetSize(110, 92)
	display:SetFrameStrata("MEDIUM")
	display:SetClampedToScreen(true)
	display:SetMovable(true)
	display:Hide()
	-- Only the arrow picture catches the mouse, not the empty space around it.
	display:SetHitRectInsets((110 - ARROW_SIZE) / 2, (110 - ARROW_SIZE) / 2, 0, 92 - ARROW_SIZE)

	icon = display:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ARROW_TEXTURE)
	icon:SetSize(ARROW_SIZE, ARROW_SIZE)
	icon:SetPoint("TOP", display, "TOP")
	nameText = display:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	nameText:SetPoint("TOP", icon, "BOTTOM", 0, -2)
	distanceText = display:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	distanceText:SetPoint("TOP", nameText, "BOTTOM", 0, -2)

	display:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then
			GameTooltip:Hide()
			Module:ClearTarget()
		end
	end)
	display:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Right-click to remove the arrow.", 1, 1, 1)
		GameTooltip:Show()
	end)
	display:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	display:SetScript("OnUpdate", OnUpdate)
	ApplyScaleAndPosition()
end

function Module:OnInitialize(addonDB)
	db = addonDB.arrow
end

function Module:OnEnable()
	CreateDisplay()
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Enter", function()
			if db.enabled then
				SetMoveMode(true)
			end
		end, Module)
		EventRegistry:RegisterCallback("EditMode.Exit", function()
			SetMoveMode(false)
		end, Module)
	end
end

ns:RegisterModule(Module)
