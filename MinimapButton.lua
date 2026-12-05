-- AlphaUtils V2: MinimapButton.lua
-- The round AlphaUtils button on the edge of the minimap, like other addons have.
--
--   * Left-click:  Gathering Assist on or off (GatheringRadar.lua)
--   * Right-click: the AlphaUtils V2 settings
--   * Drag:        move it around the minimap's edge (remembered)
--
-- The button is made by this addon itself (no button library). It is not attached to the
-- minimap, so it stays in the minimap's corner while the radar has the minimap. It hides while
-- the map window is open, because the radar can't be turned on from there: the minimap goes
-- from normal to the map window, or from normal to the radar.

local _, ns = ...

local Button = {}
ns.MinimapButton = Button

local SIZE = 31
local ROUND_GAP = 5    -- pixels from the edge of a round minimap to the button's middle
local SQUARE_GAP = 5   -- ... and of a square one
local ICON = "Interface\\Icons\\Trade_Herbalism"
local BORDER = "Interface\\Minimap\\MiniMap-TrackingBorder"
local BACKGROUND = "Interface\\Minimap\\UI-Minimap-Background"
local HIGHLIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"
local ACTIVE_COLOR = { 0.45, 1, 0.45 } -- the border's colour while the radar is on

local button
local home -- the minimap's own place while it is away: { x, y, halfWidth, halfHeight } in UIParent units

-- Where the minimap's middle is and how big it is, in UIParent units. While the minimap is away
-- (map window or radar) the place it had before is used.
local function GetHome()
	if not ns.LiveIcons:IsEmbedded() then
		local left, bottom, width, height = ns.Minimap:GetScreenRect()
		if left and width > 0 then
			home = { x = left + width / 2, y = bottom + height / 2, halfWidth = width / 2, halfHeight = height / 2 }
		end
	end
	return home
end

-- Remember the minimap's place before something moves it.
function Button:RememberHome()
	GetHome()
end

-- The button's offset from the minimap's middle, for an angle in degrees (0 = right, turning
-- left).
local function Offset(place)
	local angle = math.rad(tonumber(ns.db.minimapButton.angle) or 225)
	local x, y = math.cos(angle), math.sin(angle)
	if ns.Minimap:IsSquare() then
		-- Along the square's edge: stretch the direction until it meets the side.
		local stretch = 1 / math.max(math.abs(x), math.abs(y))
		return x * stretch * (place.halfWidth + SQUARE_GAP), y * stretch * (place.halfHeight + SQUARE_GAP)
	end
	return x * (place.halfWidth + ROUND_GAP), y * (place.halfHeight + ROUND_GAP)
end

local function Place()
	local place = GetHome()
	if not place then
		return
	end
	local x, y = Offset(place)
	button:ClearAllPoints()
	button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", place.x + x, place.y + y)
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine("AlphaUtils V2")
	if ns.GatheringRadar:IsActive() then
		GameTooltip:AddLine("Left-click: turn Gathering Assist off", 1, 1, 1)
	else
		GameTooltip:AddLine("Left-click: turn Gathering Assist on", 1, 1, 1)
	end
	GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
	GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
	GameTooltip:Show()
end

local function OnClick(self, mouseButton)
	if self.dragged then
		self.dragged = nil
		return
	end
	if mouseButton == "RightButton" then
		ns.Settings:Open()
		return
	end
	ns.GatheringRadar:Toggle()
	if GameTooltip:IsOwned(self) then
		ShowTooltip(self)
	end
end

-- Dragging: the button follows the mouse around the minimap's edge.
local function FollowMouse()
	local place = GetHome()
	if not place then
		return
	end
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	local angle = math.deg(math.atan2(y / scale - place.y, x / scale - place.x)) % 360
	ns.db.minimapButton.angle = math.floor(angle * 10 + 0.5) / 10
	Place()
end

local function CreateButton()
	button = CreateFrame("Button", nil, MinimapCluster or UIParent)
	button:SetSize(SIZE, SIZE)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture(HIGHLIGHT)

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture(BACKGROUND)
	background:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(ICON)
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -6)
	button.border = button:CreateTexture(nil, "OVERLAY")
	button.border:SetSize(53, 53)
	button.border:SetTexture(BORDER)
	button.border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

	button:SetScript("OnClick", OnClick)
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	button:SetScript("OnDragStart", function(self)
		self.dragged = true
		GameTooltip:Hide()
		self:SetScript("OnUpdate", FollowMouse)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		FollowMouse()
		-- A click may or may not follow the drag; ignore it only if it comes right away.
		C_Timer.After(0, function()
			self.dragged = nil
		end)
	end)
end

-- Show, place and colour the button for what the minimap is doing now.
function Button:Update()
	if not button then
		return
	end
	local radarOn = ns.GatheringRadar:IsActive()
	local windowOpen = ns.Minimap:IsExpanded() or (ns.LiveIcons:IsEmbedded() and not radarOn)
	button:SetShown(not windowOpen)
	if windowOpen then
		return
	end
	Place()
	local color = radarOn and ACTIVE_COLOR or { 1, 1, 1 }
	button.border:SetVertexColor(color[1], color[2], color[3])
end

function Button:OnEnable()
	if not Minimap then
		return
	end
	CreateButton()
	self:Update()
	-- The minimap can be moved in Edit Mode, and the screen's size or the UI scale can change.
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Exit", function()
			Button:Update()
		end, Button)
	end
	local events = CreateFrame("Frame")
	events:RegisterEvent("UI_SCALE_CHANGED")
	events:RegisterEvent("DISPLAY_SIZE_CHANGED")
	events:SetScript("OnEvent", function()
		Button:Update()
	end)
end

ns:RegisterModule(Button)
