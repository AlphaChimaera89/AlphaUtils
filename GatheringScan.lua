-- AlphaUtils V2: GatheringScan.lua
-- Finds where the herb and ore icons are on the minimap, for Gathering Assist.
--
-- WHY THIS IS NEEDED
-- The game draws gathering nodes on the minimap but never tells addons where they are. It can
-- only say which icon is at a given spot of the minimap:
--     Minimap:UpdateMouseoverAtPoint(x, y)   (Blizzard made it for the gamepad's on-screen cursor)
--     C_TooltipInfo.GetMinimapMouseover()    (the minimap tooltip's text for that spot)
-- Both are official functions with no combat limits. The real mouse is never moved.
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

local grid = {}              -- the spots of one pass: x1, y1, x2, y2, ... in minimap pixels from its middle
local gridRadius             -- what the grid was made for
local position = 1           -- the next spot of the pass (an odd index into grid)
local pass = 1               -- number of the pass under way
local nodes = {}             -- nodes found, oldest first
local changed = false        -- a node was found or dropped during this update
local checkTurn = 0          -- where checking starts when there are many nodes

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

local names = {} -- reused by NamesAt

-- The herb and ore names at a point of the screen (in screen pixels), and how many.
local function NamesAt(x, y)
	Minimap:UpdateMouseoverAtPoint(x, y)
	local ok, data = pcall(C_TooltipInfo.GetMinimapMouseover)
	if not ok or ns.IsSecret(data) or type(data) ~= "table" then
		return names, 0
	end
	local lines = data.lines
	if ns.IsSecret(lines) or type(lines) ~= "table" then
		return names, 0
	end
	local count = 0
	for i = 1, #lines do
		local line = lines[i]
		if not ns.IsSecret(line) and type(line) == "table" then
			local text = line.leftText
			if not ns.IsSecret(text) and type(text) == "string" then
				-- Icons on top of each other share one line, one name per row.
				for part in text:gmatch("[^\n]+") do
					local name = Clean(part)
					if ns.GatheringData.Find(name) then
						count = count + 1
						names[count] = name
					end
				end
			end
		end
	end
	return names, count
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

local function AddHit(view, name, x, y)
	local limit = NODE_SIZE / view.unitsPerYard
	for _, node in ipairs(nodes) do
		if node.name == name then
			local dx, dy = node.x - x, node.y - y
			if dx * dx + dy * dy <= limit * limit then
				if node.pass ~= pass then
					node.pass, node.sumX, node.sumY, node.hits = pass, 0, 0, 0
				end
				node.sumX, node.sumY, node.hits = node.sumX + x, node.sumY + y, node.hits + 1
				node.misses = 0
				return
			end
		end
	end
	if #nodes < MAX_NODES then
		nodes[#nodes + 1] = {
			name = name, info = ns.GatheringData.Find(name), x = x, y = y,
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
		local found, count = NamesAt((view.cx + right) * view.scale, (view.cy + up) * view.scale)
		for i = 1, count do
			if found[i] == node.name then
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
	if not gridRadius or math.abs(view.probeUnits - gridRadius) > STEP then
		BuildGrid(view.probeUnits)
	end
	-- The minimap ignores the mouse while it is in the radar, so that clicks reach the world.
	-- It is allowed the mouse only while it is being asked, in case the game requires that.
	local mouse = Minimap:IsMouseEnabled()
	if not mouse then
		Minimap:EnableMouse(true)
	end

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
		local found, count = NamesAt((view.cx + x) * view.scale, (view.cy + y) * view.scale)
		if count > 0 then
			local worldX, worldY = ToWorld(view, x / view.unitsPerYard, y / view.unitsPerYard)
			for i = 1, count do
				AddHit(view, found[i], worldX, worldY)
			end
		end
	end

	Minimap:UpdateMouseoverAtPoint(AWAY, AWAY)
	if not mouse then
		Minimap:EnableMouse(false)
	end
	return changed
end

-- The nodes found: a list of { name, info (from GatheringData), x, y }. Don't change it.
function Scan:GetNodes()
	return nodes
end

-- Forget everything (the radar closed).
function Scan:Reset()
	wipe(nodes)
	pass, position, checkTurn, gridRadius = 1, 1, 0, nil
	changed = true
end
