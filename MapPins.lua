-- AlphaUtils V2: MapPins.lua
-- The small clickable icons on the map window. Shared by PointsOfInterest.lua and
-- QuestIcons.lua.
--
-- Each place keeps the same icon for as long as it is in view. Icons are never passed around
-- between places while they show, so they don't blink and their tooltips stay right.

local _, ns = ...

local MapPins = {}
ns.MapPins = MapPins

-- An icon can also be grabbed to drag the map, so a drag must not count as a click.
local function OnMouseDown(self, button)
	if button == "LeftButton" then
		self.dragged = nil
		ns.MapWindow:BeginDrag()
	end
end

local function OnMouseUp(self, button)
	if button == "LeftButton" and ns.MapWindow:EndDrag() then
		self.dragged = true
		ns.Minimap:ForgetClick()
	end
end

local function OnClick(self)
	if self.dragged then
		self.dragged = nil
		return
	end
	local target = self.pool.getTarget(self)
	if target then
		ns.Minimap:HandleLeftClick(target)
	end
end

local Pool = {}
Pool.__index = Pool

-- A set of icons on `layer`.
--   setUp(pin)     - add textures to a new icon
--   getTarget(pin) - what the arrow should point at when it is clicked
--   onEnter(pin), onLeave(pin) - the mouse is on it, or no longer
function MapPins.NewPool(layer, setUp, getTarget, onEnter, onLeave)
	return setmetatable({
		layer = layer, setUp = setUp, getTarget = getTarget, onEnter = onEnter, onLeave = onLeave,
		active = {}, free = {}, round = 0, count = 0,
	}, Pool)
end

local function TakePin(pool)
	local pin = table.remove(pool.free)
	if pin then
		return pin
	end
	pin = CreateFrame("Button", nil, pool.layer)
	pin.pool = pool
	pin:RegisterForClicks("LeftButtonUp")
	pin:SetScript("OnMouseDown", OnMouseDown)
	pin:SetScript("OnMouseUp", OnMouseUp)
	pin:SetScript("OnClick", OnClick)
	pin:SetScript("OnEnter", function(self)
		self.hovered = true
		pool.onEnter(self)
	end)
	pin:SetScript("OnLeave", function(self)
		if self.hovered then
			self.hovered = nil
			pool.onLeave(self)
		end
	end)
	pool.setUp(pin)
	return pin
end

-- Start drawing: everything not placed again before Finish disappears.
function Pool:Begin()
	self.round = self.round + 1
	self.count = 0
end

-- Show the icon of `place`, `right` and `up` pixels from the middle of the window.
function Pool:Place(place, right, up)
	local pin = self.active[place]
	if not pin then
		pin = TakePin(self)
		pin.place = place
		self.active[place] = pin
		pin:Show()
	end
	pin.round = self.round
	self.count = self.count + 1
	if pin.right ~= right or pin.up ~= up then
		pin.right, pin.up = right, up
		pin:ClearAllPoints()
		pin:SetPoint("CENTER", self.layer, "CENTER", right, up)
	end
	return pin
end

function Pool:Finish()
	for place, pin in pairs(self.active) do
		if pin.round ~= self.round then
			self.active[place] = nil
			pin:GetScript("OnLeave")(pin)
			pin:Hide()
			self.free[#self.free + 1] = pin
		end
	end
end

function Pool:Clear()
	self:Begin()
	self:Finish()
end
