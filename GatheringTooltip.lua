-- AlphaUtils V2: GatheringTooltip.lua
-- Skill lines under the tooltip of a herb or ore in the world (the one that shows when you point
-- at it in 3D, not on the minimap):
--
--     Peacebloom
--     Herbalism 1 (you: 140)              <- in the colour of how hard it is for you
--     [red|orange|yellow|green   |grey]   <- a bar of the colours, with a white mark at your skill
--     1   26   51   101                    <- the skill where orange, yellow, green and grey start
--
-- Red means your skill is too low to gather it; grey means it gives no more skill points. The
-- skill levels come from GatheringData.lua.
--
-- HOW THE NODE IS RECOGNISED
-- The game hands tooltips to addons through TooltipDataProcessor (the official way). The node is
-- looked up by the object number in the tooltip's data or in its "GameObject-..." identity
-- (which works in every language), or else by its English name. On Forever the game may keep
-- these from addons, as it does for the minimap's tooltip; then nothing is added.
-- The bar is made of small coloured pictures inside the text (|T...|t), so it is part of the
-- tooltip itself and needs no extra frames.

local _, ns = ...

local Tip = {}
ns.GatheringTooltip = Tip

local Data = ns.GatheringData

local BAR_WIDTH = 150        -- pixels
local BAR_HEIGHT = 8
local MARK_WIDTH, MARK_HEIGHT = 2, 14
local SHOWN_BELOW = 25       -- skill points shown before the node's level (red)
local SHOWN_ABOVE = 125      -- skill points shown from it (grey starts at +100)
local WHITE = "Interface\\Buttons\\WHITE8X8"

local done = {}              -- [tooltip] = true once the lines are added to what it shows now

-- A value that can be used: not hidden (checked first: a hidden value can't be compared) and not nil.
local function Known(value)
	return not ns.IsSecret(value) and value ~= nil
end

local function FromText(text)
	if not Known(text) or type(text) ~= "string" then
		return nil
	end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
	return Data.Find(text:match("^%s*(.-)%s*$"))
end

-- "GameObject-0-server-instance-zone-OBJECT-spawn": the fifth number is the object.
local function FromGUID(guid)
	if not Known(guid) or type(guid) ~= "string" then
		return nil
	end
	local id = guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
	return id and Data.FindByObject(tonumber(id)) or nil
end

-- The herb or ore a tooltip is for, or nil.
local function Identify(tooltip, data)
	if Known(data) and type(data) == "table" then
		local id = data.id
		if Known(id) and type(id) == "number" and Data.FindByObject(id) then
			return Data.FindByObject(id)
		end
		local node = FromGUID(data.guid)
		if node then
			return node
		end
		local lines = data.lines
		if Known(lines) and type(lines) == "table" then
			local first = lines[1]
			if Known(first) and type(first) == "table" then
				node = FromText(first.leftText)
				if node then
					return node
				end
			end
		end
	end
	local name = tooltip.GetName and tooltip:GetName()
	local left = name and _G[name .. "TextLeft1"]
	if left then
		local ok, text = pcall(left.GetText, left)
		if ok then
			return FromText(text)
		end
	end
	return nil
end

local function Hex(color)
	return string.format("%02x%02x%02x", color[1] * 255 + 0.5, color[2] * 255 + 0.5, color[3] * 255 + 0.5)
end

-- A solid block of colour inside a line of text.
local function Block(width, height, color)
	return string.format("|T%s:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t", WHITE, height, width,
		color[1] * 255 + 0.5, color[2] * 255 + 0.5, color[3] * 255 + 0.5)
end

-- The bar: the colours from a little below the node's level to past where it turns grey, with a
-- white mark at `rank` (your skill, or nil).
function Tip.BuildBar(needs, rank)
	local colors = Data.COLORS
	local steps = Data.STEPS
	local first = math.max(0, needs - SHOWN_BELOW)
	local last = needs + SHOWN_ABOVE
	-- Where each colour starts and stops, as skill levels.
	local bands = {
		{ first, needs, colors.red },
		{ needs + steps.orange, needs + steps.yellow, colors.orange },
		{ needs + steps.yellow, needs + steps.green, colors.yellow },
		{ needs + steps.green, needs + steps.grey, colors.green },
		{ needs + steps.grey, last, colors.grey },
	}
	local perPoint = BAR_WIDTH / (last - first)
	local function Pixel(level)
		return math.floor((level - first) * perPoint + 0.5)
	end
	local markAt = rank and math.max(first, math.min(last, rank)) or nil
	local parts = {}
	for _, band in ipairs(bands) do
		local from, to, color = band[1], band[2], band[3]
		if to > from then
			if markAt and markAt >= from and (markAt < to or (to == last and markAt == last)) then
				-- The mark goes inside this colour: the part before it, the mark, the part after.
				local before = Pixel(markAt) - Pixel(from)
				local after = Pixel(to) - Pixel(markAt)
				if before > 0 then
					parts[#parts + 1] = Block(before, BAR_HEIGHT, color)
				end
				parts[#parts + 1] = Block(MARK_WIDTH, MARK_HEIGHT, { 1, 1, 1 })
				if after > 0 then
					parts[#parts + 1] = Block(after, BAR_HEIGHT, color)
				end
				markAt = nil
			else
				local width = Pixel(to) - Pixel(from)
				if width > 0 then
					parts[#parts + 1] = Block(width, BAR_HEIGHT, color)
				end
			end
		end
	end
	return table.concat(parts)
end

-- The skill where each colour starts, each number in its colour.
function Tip.BuildSteps(needs)
	local colors, steps = Data.COLORS, Data.STEPS
	return string.format("|cff%s%d|r   |cff%s%d|r   |cff%s%d|r   |cff%s%d|r",
		Hex(colors.orange), needs + steps.orange, Hex(colors.yellow), needs + steps.yellow,
		Hex(colors.green), needs + steps.green, Hex(colors.grey), needs + steps.grey)
end

local function AddLines(tooltip, node)
	if done[tooltip] then
		return false
	end
	done[tooltip] = true
	local rank, skillName = Data.GetSkill(node.skill)
	local skill = skillName or node.profession
	if rank then
		local color = Data.COLORS[Data.DifficultyAt(rank, node.needs)]
		tooltip:AddLine(string.format("%s %d (you: %d)", skill, node.needs, rank), color[1], color[2], color[3])
	else
		tooltip:AddLine(string.format("%s %d (you don't have %s)", skill, node.needs, skill), 1, 0.1, 0.1)
	end
	tooltip:AddLine(Tip.BuildBar(node.needs, rank))
	tooltip:AddLine(Tip.BuildSteps(node.needs))
	return true
end

-- For tests and the post-call: add the lines if the tooltip is for a herb or ore.
function Tip.OnObjectTooltip(tooltip, data)
	local node = Identify(tooltip, data)
	if node then
		return AddLines(tooltip, node)
	end
	return false
end

local function Forget(tooltip)
	done[tooltip] = nil
end

function Tip:OnEnable()
	local types = Enum and Enum.TooltipDataType
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and types and types.Object then
		TooltipDataProcessor.AddTooltipPostCall(types.Object, function(tooltip, data)
			Tip.OnObjectTooltip(tooltip, data)
		end)
	end
	GameTooltip:HookScript("OnTooltipCleared", Forget)
	GameTooltip:HookScript("OnHide", Forget)
	-- Some world objects show a tooltip without tooltip data; catch those when it appears. Only
	-- tooltips that follow the world cursor (owned by UIParent) and carry no data, so an item
	-- called "Peacebloom" in your bags is never mistaken for the herb.
	GameTooltip:HookScript("OnShow", function(self)
		if done[self] or not self:IsOwned(UIParent) then
			return
		end
		if self.GetPrimaryTooltipData then
			local ok, data = pcall(self.GetPrimaryTooltipData, self)
			if not ok or ns.IsSecret(data) or data ~= nil then
				return
			end
		end
		if Tip.OnObjectTooltip(self, nil) then
			self:Show()
		end
	end)
	-- Your skills changed: GatheringData forgets them, so the next tooltip reads them again.
	local eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
	eventFrame:SetScript("OnEvent", function()
		Data.ForgetSkills()
	end)
end

ns:RegisterModule(Tip)
