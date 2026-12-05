-- AlphaUtils V2: StitchedTiles.lua
-- Where the addon OpenMap keeps its stitched world map, and which piece goes where.
--
-- The pictures are NOT part of AlphaUtils. They are shown from OpenMap's own folder when OpenMap
-- is installed. Without it, MapGround.lua draws a simpler map. Most of that art is Blizzard's, and
-- some was painted by Santiago Reyes for OpenMap.
-- The list of pieces comes from OpenMap (MIT licence, see Licenses\OpenMap.txt).

local _, ns = ...

local FOLDER = "Interface\\AddOns\\OpenMap\\Media\\Textures\\Forever\\"

ns.StitchedTiles = {
	worldMap = 947,                -- the game's map of Azeroth, which the pieces are measured on
	zones = FOLDER .. "MapZones\\", -- the zones: one picture per piece, named column_row
	land = FOLDER .. "MapArt\\",    -- the two continents' maps without lettering on the sea
	languages = { deDE = true, ptBR = true, ruRU = true }, -- sets with other place names
	inset = 1 / 512,               -- each piece has a border of one of its 512 pixels
	units = 510 / 16,              -- what a piece covers, in pixels of the Azeroth map
	-- The columns of each continent. (On the Azeroth map the continents' edges overlap.)
	columns = { [1414] = { 0, 15 }, [1415] = { 16, 31 } },
	-- column * 256 + row
	pieces = {
		525, 526, 770, 771, 772, 776, 778, 779, 780, 781, 782, 783, 784, 785, 1026, 1027,
		1028, 1029, 1030, 1031, 1032, 1033, 1034, 1035, 1036, 1037, 1038, 1039, 1040, 1041, 1042, 1282,
		1283, 1284, 1285, 1286, 1287, 1288, 1289, 1290, 1291, 1292, 1293, 1294, 1295, 1296, 1297, 1298,
		1538, 1539, 1540, 1541, 1542, 1543, 1544, 1545, 1546, 1547, 1548, 1549, 1550, 1551, 1552, 1553,
		1796, 1797, 1798, 1799, 1800, 1801, 1802, 1803, 1804, 1805, 1806, 1807, 1808, 1809, 2052, 2053,
		2054, 2055, 2056, 2057, 2058, 2059, 2060, 2061, 2062, 2063, 2064, 2065, 2308, 2309, 2310, 2311,
		2312, 2313, 2314, 2315, 2316, 2317, 2318, 2319, 2320, 2321, 2564, 2565, 2566, 2567, 2568, 2569,
		2570, 2571, 2572, 2573, 2574, 2575, 2576, 2822, 2823, 2824, 5124, 5125, 5126, 5127, 5128, 5380,
		5381, 5382, 5383, 5384, 5385, 5386, 5387, 5388, 5389, 5390, 5391, 5392, 5393, 5636, 5637, 5638,
		5639, 5640, 5641, 5642, 5643, 5644, 5645, 5646, 5647, 5648, 5649, 5892, 5893, 5894, 5895, 5896,
		5897, 5898, 5899, 5900, 5901, 5902, 5903, 5904, 5905, 6147, 6148, 6149, 6150, 6151, 6152, 6153,
		6154, 6155, 6156, 6157, 6158, 6159, 6160, 6402, 6403, 6404, 6405, 6406, 6407, 6408, 6409, 6410,
		6411, 6412, 6413, 6414, 6415, 6416, 6658, 6659, 6660, 6661, 6662, 6663, 6664, 6665, 6666, 6667,
		6668, 6669, 6670, 6671, 6914, 6915, 6916, 6917, 6918, 6923, 6924, 6925, 7170, 7171, 7172,
	},
}
