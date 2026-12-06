-- AlphaUtils V2: GatheringNodes.lua
-- The nodes on Gathering Assist's route, as you point at them on the radar.
--
-- WHY POINTING
-- WoW: Forever doesn't let addons find gathering nodes by themselves: the minimap only answers
-- for the spot under the real mouse, and even then it keeps the node's name from addons. So the
-- radar (GatheringRadar.lua) lets the mouse onto the minimap, and each time you point at one of
-- its dots the game shows its own tooltip (with the name) and the radar tells this list where
-- that dot is. Nothing is remembered once the radar closes.
--
-- WHAT IS KEPT
--   * The nodes on the route: where each one is (yards north and west), herb or ore, and its
--     name when the game shows it to addons.
--   * Spots you took off the route with Alt-click: pointing at them again doesn't put them back
--     (another Alt-click does). Also, for a few seconds, the spot of a node you just gathered,
--     as its dot can linger on the minimap for a moment.
--
-- This file is plain bookkeeping: it doesn't touch the game, so it can be tested by itself.

local _, ns = ...

local Nodes = {}
ns.GatheringNodes = Nodes

local MAX_NODES = 40
local GATHERED_SECONDS = 5 -- how long the spot of a node you gathered can't be added again

local list = {}      -- { x, y, kind, name, info, sumX, sumY, hits }, oldest first
local skipped = {}   -- { x, y, expires } (expires = nil: until Alt-clicked again)
local changed = false

local function DistanceSquared(a, x, y)
	local dx, dy = a.x - x, a.y - y
	return dx * dx + dy * dy
end

-- The entry of `entries` nearest to (x, y) within `reach` yards, and its index.
local function Nearest(entries, x, y, reach)
	local best, bestIndex, bestDistance
	for i, entry in ipairs(entries) do
		local distance = DistanceSquared(entry, x, y)
		if distance <= reach * reach and (not bestDistance or distance < bestDistance) then
			best, bestIndex, bestDistance = entry, i, distance
		end
	end
	return best, bestIndex
end

-- The nodes on the route, oldest first. Don't change the list.
function Nodes:GetNodes()
	return list
end

-- The node nearest to (x, y) within `reach` yards, or nil.
function Nodes:Find(x, y, reach)
	return (Nearest(list, x, y, reach))
end

-- True if (x, y) is within `reach` yards of a spot taken off the route.
function Nodes:IsSkipped(x, y, reach)
	return Nearest(skipped, x, y, reach) ~= nil
end

-- The mouse is on a node's dot at (x, y). `kind` is "herb", "ore" or "any"; `name` and `info`
-- (from GatheringData) are nil when the game hides the name. Returns what happened:
-- "added", "seen" (it was on the route already), "skipped" or "full".
function Nodes:Learn(x, y, reach, kind, name, info)
	if Nearest(skipped, x, y, reach) then
		return "skipped"
	end
	local node = Nearest(list, x, y, reach)
	if node then
		-- The middle of every spot the dot was seen at is closest to where it really is.
		node.sumX, node.sumY, node.hits = node.sumX + x, node.sumY + y, node.hits + 1
		node.x, node.y = node.sumX / node.hits, node.sumY / node.hits
		if node.kind == "any" and kind ~= "any" then
			node.kind = kind
		end
		if info and not node.info then
			node.name, node.info, node.kind = name, info, info.kind
			changed = true -- its difficulty is known now, which can change the route
		end
		return "seen"
	end
	if #list >= MAX_NODES then
		return "full"
	end
	list[#list + 1] = { x = x, y = y, kind = kind, name = name, info = info, sumX = x, sumY = y, hits = 1 }
	changed = true
	return "added"
end

-- Take a node off the route.
function Nodes:Remove(node)
	for i, entry in ipairs(list) do
		if entry == node then
			table.remove(list, i)
			changed = true
			return true
		end
	end
	return false
end

-- Alt-click at (x, y): take the nearest node within `reach` off the route and keep it off, or,
-- where no node on the route is that close but a spot taken off before is, put it back. (A node
-- on the route comes first, as the radar's tooltip promises.) Returns "removed", "restored" or nil.
function Nodes:Toggle(x, y, reach)
	local node = Nearest(list, x, y, reach)
	if node then
		self:Remove(node)
		skipped[#skipped + 1] = { x = node.x, y = node.y, kind = node.kind, name = node.name, info = node.info }
		return "removed"
	end
	local _, index = Nearest(skipped, x, y, reach)
	if index then
		local spot = table.remove(skipped, index)
		-- Back on the route right away; the next look at its dot puts it in the right place.
		if not Nearest(list, spot.x, spot.y, reach) and #list < MAX_NODES then
			list[#list + 1] = { x = spot.x, y = spot.y, kind = spot.kind or "any", name = spot.name, info = spot.info,
				sumX = spot.x, sumY = spot.y, hits = 1 }
		end
		changed = true
		return "restored"
	end
	return nil
end

-- You gathered something standing at (x, y): the nearest node within `reach` is gone.
function Nodes:Gathered(x, y, reach, now)
	local node = Nearest(list, x, y, reach)
	if node then
		self:Remove(node)
		skipped[#skipped + 1] = { x = node.x, y = node.y, expires = now + GATHERED_SECONDS }
	end
	return node ~= nil
end

-- Forget nodes and spots farther than `yards` from (x, y), where the minimap no longer shows
-- them, and spots of gathered nodes whose time is up.
function Nodes:DropBeyond(x, y, yards, now)
	for i = #list, 1, -1 do
		if DistanceSquared(list[i], x, y) > yards * yards then
			table.remove(list, i)
			changed = true
		end
	end
	for i = #skipped, 1, -1 do
		local spot = skipped[i]
		if DistanceSquared(spot, x, y) > yards * yards or (spot.expires and now >= spot.expires) then
			table.remove(skipped, i)
		end
	end
end

-- Number of spots taken off the route with Alt-click.
function Nodes:CountSkipped()
	local count = 0
	for _, spot in ipairs(skipped) do
		if not spot.expires then
			count = count + 1
		end
	end
	return count
end

-- True once if the route's nodes changed since the last call.
function Nodes:TakeChanged()
	local was = changed
	changed = false
	return was
end

-- Forget everything (the radar closed or opened).
function Nodes:Reset()
	wipe(list)
	wipe(skipped)
	changed = true
end
