-- AlphaUtils V2: GatheringData.lua
-- Which minimap icons are herbs and ore, the skill each one needs, and how hard it is for you.
-- Used by Gathering Assist (GatheringScan.lua and GatheringRadar.lua).
--
-- The names are the ones the minimap's tooltip shows (English game client). The skill levels
-- are the game's own rules for these nodes. If Forever adds a herb or ore that is missing
-- here, add one line to the list below.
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

local HERBS = {
	["Peacebloom"] = 1, ["Silverleaf"] = 1, ["Earthroot"] = 15, ["Mageroyal"] = 50,
	["Briarthorn"] = 70, ["Stranglekelp"] = 85, ["Bruiseweed"] = 100, ["Wild Steelbloom"] = 115,
	["Grave Moss"] = 120, ["Kingsblood"] = 125, ["Liferoot"] = 150, ["Fadeleaf"] = 160,
	["Goldthorn"] = 170, ["Khadgar's Whisker"] = 185, ["Wintersbite"] = 195, ["Firebloom"] = 205,
	["Purple Lotus"] = 210, ["Arthas' Tears"] = 220, ["Sungrass"] = 230, ["Blindweed"] = 235,
	["Ghost Mushroom"] = 245, ["Gromsblood"] = 250, ["Golden Sansam"] = 260, ["Dreamfoil"] = 270,
	["Mountain Silversage"] = 280, ["Plaguebloom"] = 285, ["Icecap"] = 290, ["Black Lotus"] = 300,
	["Bloodvine"] = 300,
}

local ORES = {
	["Copper Vein"] = 1, ["Tin Vein"] = 65, ["Incendicite Mineral Vein"] = 65, ["Silver Vein"] = 75,
	["Ooze Covered Silver Vein"] = 75, ["Lesser Bloodstone Deposit"] = 75, ["Iron Deposit"] = 125,
	["Indurium Mineral Vein"] = 150, ["Gold Vein"] = 155, ["Ooze Covered Gold Vein"] = 155,
	["Mithril Deposit"] = 175, ["Ooze Covered Mithril Deposit"] = 175, ["Truesilver Deposit"] = 230,
	["Ooze Covered Truesilver Deposit"] = 230, ["Dark Iron Deposit"] = 230, ["Small Thorium Vein"] = 245,
	["Ooze Covered Thorium Vein"] = 245, ["Rich Thorium Vein"] = 275, ["Ooze Covered Rich Thorium Vein"] = 275,
	["Hakkari Thorium Vein"] = 275, ["Small Obsidian Chunk"] = 305, ["Large Obsidian Chunk"] = 305,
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

-- What the radar calls a node whose name the game keeps from addons (see GatheringScan.lua).
-- "any": both kinds of tracking are on, so it could be either.
Data.KIND_NAMES = { herb = "Herb", ore = "Ore", any = "Herb or ore" }

local nodes = {} -- [name] = { name, kind, skill = skill number, profession = English name, needs = level }
for name, needs in pairs(HERBS) do
	nodes[name] = { name = name, kind = "herb", skill = HERBALISM, profession = "Herbalism", needs = needs }
end
for name, needs in pairs(ORES) do
	nodes[name] = { name = name, kind = "ore", skill = MINING, profession = "Mining", needs = needs }
end

-- The node with this minimap name, or nil if it isn't a herb or ore.
function Data.Find(name)
	return nodes[name]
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

-- "red", "orange", "yellow", "green" or "grey", or "unknown" when your skill can't be read.
function Data.GetDifficulty(node)
	local rank = Data.GetSkill(node.skill)
	if not rank then
		return "unknown"
	end
	local needs = node.needs
	if rank < needs then
		return "red"
	elseif rank < needs + 25 then
		return "orange"
	elseif rank < needs + 50 then
		return "yellow"
	elseif rank < needs + 100 then
		return "green"
	end
	return "grey"
end
