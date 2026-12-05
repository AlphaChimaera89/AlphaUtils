-- AlphaUtils V2: GatheringRoute.lua
-- The shortest walk that starts where you stand, visits every node once and ends at the last
-- one (it does not come back). Used by Gathering Assist.
--
--   * Up to 8 nodes: the exact shortest walk. Every order is compared, using the usual
--     shortcut of remembering the best way to reach each group of nodes ("Held-Karp").
--   * More than 8: a quick good walk. Start with the nearest node each time, then keep
--     turning parts of the walk around while that makes it shorter ("2-opt").
--
-- Distances are straight lines in yards. Nothing here touches the game; it is plain maths.

local _, ns = ...

local Route = {}
ns.GatheringRoute = Route

local EXACT_LIMIT = 8       -- most nodes worked out exactly (2^8 groups x 8 ends: quick)
local IMPROVE_ROUNDS = 30   -- most passes of the 2-opt improvement

local function Distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

-- Length of the walk from `start` through points in `order` (a list of indexes into points).
function Route.Length(start, points, order)
	local total, last = 0, start
	for _, index in ipairs(order) do
		total = total + Distance(last, points[index])
		last = points[index]
	end
	return total
end

local function Exact(start, points)
	local n = #points
	local d = {}  -- d[i][j]: between points; d[0][j]: from the start
	for i = 0, n do
		d[i] = {}
		local a = i == 0 and start or points[i]
		for j = 1, n do
			d[i][j] = Distance(a, points[j])
		end
	end
	-- best[mask * n + j]: shortest walk from the start through the nodes in `mask`, ending at j.
	local best, from = {}, {}
	local full = 2 ^ n - 1
	for j = 1, n do
		local mask = 2 ^ (j - 1)
		best[mask * n + j] = d[0][j]
	end
	for mask = 1, full do
		for j = 1, n do
			local bitJ = 2 ^ (j - 1)
			local here = best[mask * n + j]
			if here and mask % (2 * bitJ) >= bitJ then
				for k = 1, n do
					local bitK = 2 ^ (k - 1)
					if mask % (2 * bitK) < bitK then
						local nextMask = mask + bitK
						local key = nextMask * n + k
						local length = here + d[j][k]
						if not best[key] or length < best[key] then
							best[key], from[key] = length, j
						end
					end
				end
			end
		end
	end
	-- The best last node, then walk back through `from`.
	local lastNode, shortest
	for j = 1, n do
		local length = best[full * n + j]
		if length and (not shortest or length < shortest) then
			lastNode, shortest = j, length
		end
	end
	local order, mask, j = {}, full, lastNode
	while j do
		table.insert(order, 1, j)
		local previous = from[mask * n + j]
		mask = mask - 2 ^ (j - 1)
		j = previous
	end
	return order
end

local function Quick(start, points)
	local n = #points
	local order, used, last = {}, {}, start
	for _ = 1, n do
		local nearest, nearestDistance
		for i = 1, n do
			if not used[i] then
				local distance = Distance(last, points[i])
				if not nearestDistance or distance < nearestDistance then
					nearest, nearestDistance = i, distance
				end
			end
		end
		used[nearest] = true
		order[#order + 1] = nearest
		last = points[nearest]
	end
	-- 2-opt: turn the stretch from i to j around if that is shorter. The walk has no end to
	-- come back to, so after the last node there is nothing to connect.
	local function At(position)
		return position == 0 and start or points[order[position]]
	end
	for _ = 1, IMPROVE_ROUNDS do
		local improved = false
		for i = 1, n - 1 do
			for j = i + 1, n do
				local before = Distance(At(i - 1), At(i)) + (j < n and Distance(At(j), At(j + 1)) or 0)
				local after = Distance(At(i - 1), At(j)) + (j < n and Distance(At(i), At(j + 1)) or 0)
				if after < before - 1e-6 then
					local a, b = i, j
					while a < b do
						order[a], order[b] = order[b], order[a]
						a, b = a + 1, b - 1
					end
					improved = true
				end
			end
		end
		if not improved then
			break
		end
	end
	return order
end

-- The order to visit `points` (a list of { x, y }) starting from `start` ({ x, y }). Returns a
-- list of indexes into points.
function Route.Order(start, points)
	local n = #points
	if n == 0 then
		return {}
	elseif n == 1 then
		return { 1 }
	elseif n <= EXACT_LIMIT then
		return Exact(start, points)
	end
	return Quick(start, points)
end
