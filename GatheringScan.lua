-- AlphaUtils V2: GatheringScan.lua
-- Finds where the herb and ore icons are on the minimap, for Gathering Assist.
--
-- WHY THIS IS NEEDED
-- The game draws gathering nodes on the minimap but never tells addons where they are. It can
-- only say which icon is at a given spot of the minimap. Blizzard made this for the gamepad's
-- on-screen cursor:
--     Minimap:SetUsingSoftCursor(true)        the minimap listens to a given spot, not the mouse
--     Minimap:UpdateMouseoverAtPoint(x, y)   the spot, in screen pixels
--     C_TooltipInfo.GetMinimapMouseover()    the minimap tooltip's text for that spot
-- All official functions with no combat limits. The real mouse is never moved, and the minimap
-- is given back to the mouse (SetUsingSoftCursor(false)) within the same frame. Nothing is
-- asked while a gamepad's on-screen cursor is in use, so it is never disturbed.
--
-- NAMES THE GAME HIDES
-- In Forever the game may hide a node's name from addons: the tooltip text then comes as a
-- "secret" value that can be shown but not read. Such a spot still counts as a node: a herb
-- if only Find Herbs is on, ore if only Find Minerals is on, "any" if both are. Your group's
-- dots on the minimap have hidden names too, so hidden answers next to a group member are
-- left out (and all of them while a nearby member's place can't be read).
--
-- HOW
--   * A grid of spots over the radar's detection area is asked about, a few dozen spots each
--     frame, so one full pass takes about a second.
--   * A spot that names a herb or ore becomes a hit at a place in the world, worked out from
--     where you stand and which way the radar faces. The middle of a node's hits is where its
--     icon is.
--   * Every frame each node already found is asked about again at its own spot. After three
--     misses in a row (gathered, or gone from the minimap) it is dropped.
--   * Nothing is remembered: a node only exists while the minimap shows it.
-- The radar (GatheringRadar.lua) stops asking while you turn quickly, as the minimap's icons
-- may lag a frame behind, and while the minimap is changing its zoom.
--
-- "/alphautils gather check" prints what the minimap has answered (see GetStats).

local _, ns = ...

local Scan = {}
ns.GatheringScan = Scan

local STEP = 6               -- minimap pixels between the spots asked about
local MIN_PER_FRAME = 30     -- spots asked each frame...
local MAX_PER_FRAME = 90
local PASS_FRAMES = 60       -- ...enough for one full pass in about this many frames
local NODE_SIZE = 18         -- minimap pixels: hits this close to a node belong to it
local MAX_MISSES = 3         -- checks in a row a node may fail before it is dropped
local MAX_CHECKS = 20        -- nodes checked again each frame (taking turns beyond that)
local MAX_NODES = 40
local AWAY = -10000          -- the asked spot is put back here afterwards, far off the screen
local GROUP_GAP = 13         -- minimap pixels: a hidden name this close to a group member is their dot
local CENTRE_GAP = 10        -- ... and this close to the middle, your own arrow
local MAX_EXAMPLES = 3       -- names kept for the check

local grid = {}              -- the spots of one pass: x1, y1, x2, y2, ... in minimap pixels from its middle
local gridRadius             -- what the grid was made for
local position = 1           -- the next spot of the pass (an odd index into grid)
local pass = 1               -- number of the pass under way
local nodes = {}             -- nodes found, oldest first
local changed = false        -- a node was found or dropped during this update
local checkTurn = 0          -- where checking starts when there are many nodes
local tracked = {}           -- herb, ore: which gathering tracking is on (read each frame)
local groupSpots = {}        -- where group members are: x1, y1, ... in minimap pixels
local groupUnknown = false   -- a nearby member's place can't be read

-- What the minimap answered since the radar opened, for "/alphautils gather check".
local stats = {}

local function ResetStats()
	stats.probes, stats.empty, stats.named, stats.hidden, stats.hiddenLeftOut = 0, 0, 0, 0, 0
	stats.other, stats.unreadable, stats.paused = 0, 0, nil
	stats.names, stats.otherNames = {}, {}
end
ResetStats()

local function Remember(list, name)
	if #list >= MAX_EXAMPLES then
		return
	end
	for _, known in ipairs(list) do
		if known == name then
			return
		end
	end
	list[#list + 1] = name
end

local function BuildGrid(radius)
	wipe(grid)
	local steps = math.floor(radius / STEP)
	for row = -steps, steps do
		for col = -steps, steps do
			local x, y = col * STEP, row * STEP
			if x * x + y * y <= radius * radius then
				grid[#grid + 1] = x
				grid[#grid + 1] = y
			end
		end
	end
	gridRadius = radius
	position = 1
end

-- A name from a tooltip line, without colour codes and pictures.
local function Clean(text)
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
	return text:match("^%s*(.-)%s*$")
end

-- The world place `right` and `up` yards from you on the radar.
local function ToWorld(view, right, up)
	return view.x + up * view.cos + right * view.sin, view.y + up * view.sin - right * view.cos
end

-- Where a world place is on the minimap: pixels right and up from its middle.
local function ToMinimap(view, x, y)
	local north, west = x - view.x, y - view.y
	local up = north * view.cos + west * view.sin
	local right = north * view.sin - west * view.cos
	return right * view.unitsPerYard, up * view.unitsPerYard
end

-- Group members ---------------------------------------------------------------------------

-- A value that can be used: not hidden (checked first, as a hidden value can't be compared) and not nil.
local function Known(value)
	return not ns.IsSecret(value) and value ~= nil
end

local function ReadGroup(view)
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
				local right, up = ToMinimap(view, x, y)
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

-- Could a hidden name at this spot (minimap pixels from the middle) be a node?
local function HiddenCouldBeNode(px, py)
	if groupUnknown or px * px + py * py < CENTRE_GAP * CENTRE_GAP then
		return false
	end
	for i = 1, #groupSpots, 2 do
		local dx, dy = groupSpots[i] - px, groupSpots[i + 1] - py
		if dx * dx + dy * dy <= GROUP_GAP * GROUP_GAP then
			return false
		end
	end
	return true
end

-- Asking the minimap -------------------------------------------------------------------------

-- What Read found at a spot: kind ("herb", "ore" or "any"), name (nil when hidden), the hidden
-- text (shown in the tooltip; it can't be read) and the node's facts from GatheringData.
local foundKind, foundName, foundHidden, foundInfo = {}, {}, {}, {}

local function AddFound(count, kind, name, hidden, info)
	count = count + 1
	foundKind[count], foundName[count], foundHidden[count], foundInfo[count] = kind, name, hidden, info
	return count
end

-- The herbs and ore at a spot of the minimap (pixels from its middle). Returns how many.
local function Read(view, px, py)
	Minimap:UpdateMouseoverAtPoint((view.cx + px) * view.scale, (view.cy + py) * view.scale)
	stats.probes = stats.probes + 1
	local ok, data = pcall(C_TooltipInfo.GetMinimapMouseover)
	-- A hidden value can't even be compared, so that is checked first.
	if not ok or ns.IsSecret(data) then
		stats.unreadable = stats.unreadable + 1
		return 0
	end
	if data == nil then
		stats.empty = stats.empty + 1
		return 0
	end
	if type(data) ~= "table" or ns.IsSecret(data.lines) then
		stats.unreadable = stats.unreadable + 1
		return 0
	end
	local lines = data.lines
	if type(lines) ~= "table" or #lines == 0 then
		stats.empty = stats.empty + 1
		return 0
	end
	local count, hidden, hiddenText = 0, false, nil
	for i = 1, #lines do
		local line = lines[i]
		if ns.IsSecret(line) then
			hidden = true
		elseif type(line) == "table" then
			local text = line.leftText
			if ns.IsSecret(text) then
				hidden = true
				hiddenText = hiddenText or text
			elseif type(text) == "string" then
				-- Icons on top of each other share one line, one name per row.
				for part in text:gmatch("[^\n]+") do
					local name = Clean(part)
					local info = ns.GatheringData.Find(name)
					if info then
						count = AddFound(count, info.kind, name, nil, info)
						Remember(stats.names, name)
					elseif name ~= "" then
						stats.other = stats.other + 1
						Remember(stats.otherNames, name:sub(1, 40))
					end
				end
			end
		end
	end
	if count > 0 then
		stats.named = stats.named + 1
	elseif hidden then
		stats.hidden = stats.hidden + 1
		local kind = (tracked.herb and tracked.ore) and "any" or (tracked.herb and "herb") or (tracked.ore and "ore") or nil
		if kind and HiddenCouldBeNode(px, py) then
			count = AddFound(count, kind, nil, hiddenText, nil)
		else
			stats.hiddenLeftOut = stats.hiddenLeftOut + 1
		end
	end
	return count
end

-- Nodes -----------------------------------------------------------------------------------------

-- Could a hit of this kind and name be this node? A hidden name fits any node of its kind.
local function Fits(node, kind, name)
	if node.kind ~= kind and node.kind ~= "any" and kind ~= "any" then
		return false
	end
	return node.name == nil or name == nil or node.name == name
end

local function AddHit(view, kind, name, hidden, info, x, y)
	local limit = NODE_SIZE / view.unitsPerYard
	for _, node in ipairs(nodes) do
		if Fits(node, kind, name) then
			local dx, dy = node.x - x, node.y - y
			if dx * dx + dy * dy <= limit * limit then
				if node.pass ~= pass then
					node.pass, node.sumX, node.sumY, node.hits = pass, 0, 0, 0
				end
				node.sumX, node.sumY, node.hits = node.sumX + x, node.sumY + y, node.hits + 1
				node.misses = 0
				if node.kind == "any" and kind ~= "any" then
					node.kind = kind -- only one kind is tracked now, so that's what it is
				end
				if name and not node.name then
					-- The game showed the name this time: the node is known now.
					node.name, node.info, node.kind, node.hidden = name, info, info.kind, nil
					changed = true
				end
				return
			end
		end
	end
	if #nodes < MAX_NODES then
		nodes[#nodes + 1] = {
			name = name, kind = kind, hidden = hidden, info = info, x = x, y = y,
			pass = pass, sumX = x, sumY = y, hits = 1, misses = 0,
		}
		changed = true
	end
end

-- Where to check a node again: the middle of its hits so far.
local function CheckPlace(node)
	if node.pass == pass and node.hits > 0 then
		return node.sumX / node.hits, node.sumY / node.hits
	end
	return node.x, node.y
end

local function Drop(index)
	table.remove(nodes, index)
	changed = true
end

-- Ask about a node again at its own spot. Returns true if it should be dropped.
local function Check(view, node)
	local right, up = ToMinimap(view, CheckPlace(node))
	local seen = false
	if right * right + up * up <= view.reachUnits * view.reachUnits then
		for i = 1, Read(view, right, up) do
			if Fits(node, foundKind[i], foundName[i]) then
				seen = true
				break
			end
		end
	end
	if seen then
		node.misses = 0
		return false
	end
	node.misses = node.misses + 1
	return node.misses >= MAX_MISSES
end

-- A full pass is done: each node goes to the middle of its hits. A node that no spot of the
-- last two passes found is dropped (the checks usually drop it sooner).
local function FinishPass()
	for i = #nodes, 1, -1 do
		local node = nodes[i]
		if node.pass == pass and node.hits > 0 then
			node.x, node.y = node.sumX / node.hits, node.sumY / node.hits
		elseif pass - node.pass >= 2 then
			Drop(i)
		end
	end
	pass = pass + 1
	position = 1
end

-- One frame's questions. Runs between SetUsingSoftCursor(true) and (false).
local function Ask(view)
	local total = #nodes
	local checks = math.min(total, MAX_CHECKS)
	for i = 1, checks do
		local node = nodes[(checkTurn + i - 1) % total + 1]
		node.gone = Check(view, node)
	end
	checkTurn = total > 0 and (checkTurn + checks) % total or 0
	for i = #nodes, 1, -1 do
		if nodes[i].gone then
			Drop(i)
		end
	end

	local budget = math.max(MIN_PER_FRAME, math.min(MAX_PER_FRAME, math.ceil(#grid / 2 / PASS_FRAMES)))
	for _ = 1, budget do
		if position > #grid then
			FinishPass()
			break
		end
		local x, y = grid[position], grid[position + 1]
		position = position + 2
		local count = Read(view, x, y)
		if count > 0 then
			local worldX, worldY = ToWorld(view, x / view.unitsPerYard, y / view.unitsPerYard)
			for i = 1, count do
				AddHit(view, foundKind[i], foundName[i], foundHidden[i], foundInfo[i], worldX, worldY)
			end
		end
	end
end

-- Is a gamepad's on-screen cursor in use? Then the minimap is left to it.
local function GamepadCursorInUse()
	local cursor = SoftCursor
	if type(cursor) == "table" and cursor.IsShown then
		local shown = cursor:IsShown()
		return not Known(shown) or shown
	end
	return false
end

-- Ask the minimap about the next spots. `view` describes the minimap right now:
--   x, y          where you are (yards north, yards west)
--   cos, sin      of the way the radar faces (cos = 1, sin = 0 when it doesn't turn)
--   cx, cy, scale the minimap's middle in its own pixels, and its scale on the screen
--   unitsPerYard  minimap pixels per yard
--   reachUnits    the minimap's radius in its pixels
--   probeUnits    how far from the middle to look, in its pixels
-- Returns true if a node was found or dropped.
function Scan:Update(view)
	changed = false
	if not (Minimap.SetUsingSoftCursor and Minimap.UpdateMouseoverAtPoint and C_TooltipInfo and C_TooltipInfo.GetMinimapMouseover) then
		stats.paused = "missing"
		return false
	end
	if GamepadCursorInUse() then
		stats.paused = "gamepad"
		return false
	end
	stats.paused = nil
	if not gridRadius or math.abs(view.probeUnits - gridRadius) > STEP then
		BuildGrid(view.probeUnits)
	end
	tracked.herb, tracked.ore = ns.GatheringData.GetTrackedKinds()
	ReadGroup(view)

	-- The radar turns the minimap's mouse off so clicks go through; it may need it on to answer.
	-- Both switches happen within this frame, so no click can reach the minimap meanwhile.
	local mouse = Minimap:IsMouseEnabled()
	if not mouse then
		Minimap:EnableMouse(true)
	end
	Minimap:SetUsingSoftCursor(true)
	local ok, err = pcall(Ask, view)
	pcall(Minimap.UpdateMouseoverAtPoint, Minimap, AWAY, AWAY)
	Minimap:SetUsingSoftCursor(false)
	if not mouse then
		Minimap:EnableMouse(false)
	end
	if not ok then
		error(err, 0)
	end
	return changed
end

-- The nodes found: a list of { name, kind, hidden, info (from GatheringData), x, y }.
-- name and info are nil when the game hides the name. Don't change it.
function Scan:GetNodes()
	return nodes
end

-- What the minimap answered since the radar opened (counts and a few names).
function Scan:GetStats()
	return stats
end

-- Forget everything (the radar closed).
function Scan:Reset()
	wipe(nodes)
	pass, position, checkTurn, gridRadius = 1, 1, 0, nil
	changed = true
	ResetStats()
end
