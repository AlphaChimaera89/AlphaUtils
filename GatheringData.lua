-- AlphaUtils V2: GatheringData.lua
-- Every herb and ore node in WoW: Forever, the skill each one needs, and how hard it is for you.
-- Used by Gathering Assist (GatheringRadar.lua, GatheringNodes.lua) and by the skill lines on
-- the tooltip of herbs and ore in the world (GatheringTooltip.lua).
--
-- WHERE THE LIST COMES FROM
-- Wowhead's database for WoW: Forever (its "Herbs" and "Mining Nodes" object lists, checked
-- December 2026): each node's English name, the skill it needs and the game's object numbers
-- for it (one node can have several). The object number lets a node be recognised even in a
-- game client in another language. If Forever adds a node that is missing here, add one line.
--
-- HOW HARD A NODE IS (the game's colours)
--   red     your skill is below what the node needs: you can't gather it yet
--   orange  needs + 0 to 24:   a skill point every time
--   yellow  needs + 25 to 49:  a skill point most times
--   green   needs + 50 to 99:  a skill point now and then
--   grey    needs + 100 or more: no more skill points

local _, ns = ...

local Data = {}
ns.GatheringData = Data

local HERBALISM, MINING = 182, 186 -- the game's skill numbers

-- { name, skill needed, object numbers... }
local HERBS = {
	{ "Peacebloom", 1, 1618, 3724 },
	{ "Silverleaf", 1, 1617, 3725 },
	{ "Wilted Peacebloom", 1, 656160 },
	{ "Stunted Silverleaf", 1, 656161 },
	{ "Earthroot", 15, 1619, 3726 },
	{ "Mageroyal", 50, 1620, 3727 },
	{ "Briarthorn", 70, 1621, 3729 },
	{ "Stranglekelp", 85, 2045, 618987 },
	{ "Bruiseweed", 100, 1622, 3730 },
	{ "Wild Steelbloom", 115, 1623 },
	{ "Grave Moss", 120, 1628 },
	{ "Kingsblood", 125, 1624 },
	{ "Nightmare Moss", 125, 439557 },
	{ "Liferoot", 150, 2041 },
	{ "Fadeleaf", 160, 2042 },
	{ "Goldthorn", 170, 2046 },
	{ "Khadgar's Whisker", 185, 2043 },
	{ "Wintersbite", 195, 2044 },
	{ "Firebloom", 205, 2866 },
	{ "Dreamroot", 205, 439627 },
	{ "Purple Lotus", 210, 142140, 180165 },
	{ "Arthas' Tears", 220, 142141, 176642 },
	{ "Sungrass", 230, 142142, 176636, 180164 },
	{ "Blindweed", 235, 142143 },
	{ "Ghost Mushroom", 245, 142144 },
	{ "Gromsblood", 250, 142145, 176637 },
	{ "Moonroot", 250, 439810 },
	{ "Star Lotus", 250, 439762 },
	{ "Golden Sansam", 260, 176583, 176638, 180167 },
	{ "Dreamfoil", 270, 176584, 176639, 180168 },
	{ "Mountain Silversage", 280, 176586, 176640, 180166 },
	{ "Plaguebloom", 285, 176587, 176641 },
	{ "Icecap", 290, 176588 },
	{ "Black Lotus", 300, 176589 },
	{ "Demonsage", 300, 566786 },
	{ "Marefoil", 300, 566788 },
	-- Quest and event plants that Wowhead lists with the herbs (Herbalism 1).
	{ "Beached Sea Creature", 1, 175207 },
	{ "Doom Weed", 1, 176753 },
	{ "Gloom Weed", 1, 175566 },
	{ "Hyjal Silphium", 1, 654624 },
	{ "Incendia Agave", 1, 175928 },
	{ "Serpentbloom", 1, 13891 },
	{ "Skeletal Sea Turtle", 1, 176189 },
	{ "Tomb Weed", 1, 694732 },
	{ "Violet Tragan", 1, 141853 },
}

local ORES = {
	{ "Copper Vein", 1, 1731, 2055, 3763, 103713 },
	{ "Poor Copper Vein", 1, 562111 },
	{ "Chunk of Amber", 1, 656332 },
	{ "Large Chunk of Amber", 1, 656333 },
	{ "Tin Vein", 65, 1732, 2054, 3764, 103711 },
	{ "Incendicite Mineral Vein", 65, 1610, 1667 },
	{ "Silver Vein", 75, 1733, 105569 },
	{ "Ooze Covered Silver Vein", 75, 73940 },
	{ "Lesser Bloodstone Deposit", 75, 2653 },
	{ "Iron Deposit", 125, 1735 },
	{ "Cold Iron Deposit", 125, 439558 },
	{ "Indurium Mineral Vein", 150, 19903 },
	{ "Gold Vein", 155, 1734, 150080, 181109 },
	{ "Ooze Covered Gold Vein", 155, 73941 },
	{ "Mithril Deposit", 175, 2040, 150079, 176645 },
	{ "Ooze Covered Mithril Deposit", 175, 123310 },
	{ "Fool's Gold Vein", 175, 439628 },
	{ "Truesilver Deposit", 230, 2047, 150081, 181108 },
	{ "Ooze Covered Truesilver Deposit", 230, 123309 },
	{ "Dark Iron Deposit", 230, 165658 },
	{ "Small Thorium Vein", 245, 324, 150082, 176643 },
	{ "Ooze Covered Thorium Vein", 245, 123848 },
	{ "Greater Moonstone Formation", 245, 439815 },
	{ "Starsilver Vein", 245, 439778 },
	{ "Rich Thorium Vein", 275, 175404 },
	{ "Ooze Covered Rich Thorium Vein", 275, 177388 },
	{ "Hakkari Thorium Vein", 275, 180215 },
	{ "Heavy Thorium Vein", 300, 566779 },
	{ "Small Obsidian Chunk", 305, 181068 },
	{ "Large Obsidian Chunk", 305, 181069 },
}

-- The game's own difficulty colours (the same ones its tooltips use).
Data.COLORS = {
	red = { 1, 0.1, 0.1 },
	orange = { 1, 0.5, 0.25 },
	yellow = { 1, 1, 0 },
	green = { 0.25, 0.75, 0.25 },
	grey = { 0.5, 0.5, 0.5 },
	unknown = { 0.85, 0.85, 0.85 }, -- your skill couldn't be read
}

-- Skill points above what a node needs where each colour starts (see the top of this file).
Data.STEPS = { orange = 0, yellow = 25, green = 50, grey = 100 }

-- What a node is called when the game keeps its name from addons. "any": both kinds of
-- tracking are on, so it could be either.
Data.KIND_NAMES = { herb = "Herb", ore = "Ore", any = "Herb or ore" }

local byName = {}   -- [name] = { name, kind, skill = skill number, profession = English name, needs = level }
local byObject = {} -- [object number] = the same table

local function AddAll(list, kind, skill, profession)
	for _, entry in ipairs(list) do
		local node = { name = entry[1], kind = kind, skill = skill, profession = profession, needs = entry[2] }
		byName[node.name] = node
		for i = 3, #entry do
			byObject[entry[i]] = node
		end
	end
end
AddAll(HERBS, "herb", HERBALISM, "Herbalism")
AddAll(ORES, "ore", MINING, "Mining")

-- The node with this name, or nil if it isn't a herb or ore.
function Data.Find(name)
	return byName[name]
end

-- The node with this object number (from the game's "GameObject-..." identity), or nil.
function Data.FindByObject(id)
	return byObject[id]
end

-- Which gathering tracking is on: two booleans, Find Herbs and Find Minerals.
local FIND_HERBS, FIND_MINERALS = 2383, 2580 -- the game's spell numbers
function Data.GetTrackedKinds()
	local herb, ore = false, false
	local api = C_Minimap
	if not (api and api.GetNumTrackingTypes and api.GetTrackingInfo) then
		return herb, ore
	end
	local ok, count = pcall(api.GetNumTrackingTypes)
	if not ok or ns.IsSecret(count) or type(count) ~= "number" then
		return herb, ore
	end
	for i = 1, count do
		local got, info = pcall(api.GetTrackingInfo, i)
		if got and type(info) == "table" and not ns.IsSecret(info) then
			local active, spell = info.active, info.spellID
			if not ns.IsSecret(active) and active and not ns.IsSecret(spell) then
				if spell == FIND_HERBS then
					herb = true
				elseif spell == FIND_MINERALS then
					ore = true
				end
			end
		end
	end
	return herb, ore
end

-- "herb", "ore" or "any" for what the tracking that is on can show, or nil if none.
function Data.GetTrackedKind()
	local herb, ore = Data.GetTrackedKinds()
	if herb and ore then
		return "any"
	end
	return (herb and "herb") or (ore and "ore") or nil
end

-- Your skill --------------------------------------------------------------------------

local skills = {} -- [skill number] = { rank, name } or false; emptied when your skills change

-- Your level in a gathering skill (with bonuses from items and race), and the skill's name in
-- your language. Nil if you don't have it or the game won't say.
function Data.GetSkill(skill)
	local known = skills[skill]
	if known == nil then
		known = false
		local api = C_SkillInfo
		if api and api.GetSkillLineInfoByID then
			local ok, info = pcall(api.GetSkillLineInfoByID, skill)
			if ok and type(info) == "table" and not ns.IsSecret(info) then
				local rank, bonus = info.rank, info.modifier
				if type(rank) == "number" and not ns.IsSecret(rank) and rank > 0 then
					if type(bonus) ~= "number" or ns.IsSecret(bonus) then
						bonus = 0
					end
					local name = info.name
					if type(name) ~= "string" or ns.IsSecret(name) or name == "" then
						name = nil
					end
					known = { rank = rank + bonus, name = name }
				end
			end
		end
		skills[skill] = known
	end
	if known then
		return known.rank, known.name
	end
	return nil
end

-- Your skills changed (SKILL_LINES_CHANGED): read them again next time.
function Data.ForgetSkills()
	wipe(skills)
end

-- The colour name for skill `rank` on a node that needs `needs`.
function Data.DifficultyAt(rank, needs)
	if rank < needs then
		return "red"
	elseif rank < needs + Data.STEPS.yellow then
		return "orange"
	elseif rank < needs + Data.STEPS.green then
		return "yellow"
	elseif rank < needs + Data.STEPS.grey then
		return "green"
	end
	return "grey"
end

-- "red", "orange", "yellow", "green" or "grey", or "unknown" when your skill can't be read.
function Data.GetDifficulty(node)
	local rank = Data.GetSkill(node.skill)
	if not rank then
		return "unknown"
	end
	return Data.DifficultyAt(rank, node.needs)
end
