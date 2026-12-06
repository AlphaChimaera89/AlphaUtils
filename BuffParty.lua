-- AlphaUtils V2: BuffParty.lua
-- Party buffs: group members who also use AlphaUtils V2 tell each other, with hidden addon
-- messages (never shown in chat), two short lists:
--   * the party buffs they can cast ("provides")
--   * the tracked party buffs they are missing and can't cast themselves ("missing")
-- With that, the buff reminder (BuffReminder.lua) shows a "Party buffs" section with each buff
-- a group member needs from you ("Arcane Intellect - Sam"; click to cast it on them), and
-- clicking one of your own missing buffs can "nudge" whoever provides it: their row flashes
-- with a soft sound. For group members without the addon, clicking asks in group chat instead:
-- "Can I get Arcane Intellect buff please?"
--
-- MESSAGES (prefix "AlphaUtilsV2", sent to the group's PARTY / RAID / INSTANCE_CHAT channel)
--   S1;<provides>;<missing>[;R]   your state; codes from BuffData.lua joined by commas.
--                                 R = "I just joined: please send me yours".
--   N1;<code>                     a nudge: "I'm missing this buff and you can cast it".
-- A state is only sent when it changes, when someone joins the group, or when asked, and
-- never more than once every 2 seconds. Nothing is sent while the game locks chat for
-- addons (C_ChatInfo.InChatMessagingLockdown, during boss fights); it is sent afterwards.
-- Messages from anyone outside your group are ignored. Senders are matched to group members
-- by name, written the way WoW: Forever writes them ("First Surname"; see Names below).

local _, ns = ...

local Party = {}
ns.BuffParty = Party

local PREFIX = "AlphaUtilsV2"
local SEND_GAP = 2          -- seconds between state messages at most
local FIRST_DELAY = 0.5     -- wait a moment so changes in the same instant go out as one
local REPLY_GAP = 10        -- seconds between answers to "please send me yours"
local LOCKED_RETRY = 10     -- seconds to wait while chat is locked or the message was refused
local NUDGE_GAP = 10        -- seconds between nudges for the same buff
local ASK_GAP = 60          -- seconds between chat requests for the same buff
local ASK_TEXT = "Can I get %s buff please?"

local IsSecret = ns.IsSecret

local MAX_STRANGERS = 5     -- names kept for /alphautils party of senders that matched nobody

local enabled = false
local myNames = {}          -- [each way your own name can be written] = true
local members = {}          -- [name key] = { provides = { [code] = true }, missing = { [code] = true } }
local roster = {}           -- [name key] = true for every other group member last time we looked
local spellings = {}        -- [each way a group member's name can be written] = their name key
local strangers = {}        -- senders whose name matched nobody in the group (for /alphautils party)
local sentCount, lastSentAt, lastProblem = 0, nil, nil
local wasInGroup = false
local myProvides, myMissing = {}, {}
local lastSent              -- the state last sent (without the R flag)
local lastSendTime, lastReplyTime = -math.huge, -math.huge
local pendingSend, pendingForce, pendingRequest = false, false, false
local sendTimer
local nudgeTimes, askTimes = {}, {}

local eventFrame = CreateFrame("Frame")

-- Names ----------------------------------------------------------------------------------
-- On WoW: Forever characters have a surname, and names carry no realm (each name is unique in
-- the region). UnitName(unit) gives the first name and the surname, and the game writes the
-- whole name as "First Surname", with its surname separator (a space) between the two. That is
-- also how an addon message says who sent it. (Blizzard_FrameXMLUtil/Camelot/NameUtil.lua in
-- the Forever client builds names the same way.) A character without a surname is just "First".
-- A sender with "-YourRealm" on the end has it taken off, in case one ever arrives like that.
-- The "Name-Realm" shape of other WoW versions (UnitName's second value is then a realm) is
-- recognised too.

local function RealmName()
	local realm = GetNormalizedRealmName and GetNormalizedRealmName()
	if IsSecret(realm) or type(realm) ~= "string" or realm == "" then
		return nil
	end
	return realm
end

local function SurnameSeparator()
	local consts = Constants and Constants.CharacterNameSeparatorConsts
	local separator = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR
	if not IsSecret(separator) and type(separator) == "string" and separator ~= "" then
		return separator
	end
	return " "
end

-- A string that can be used: not hidden, not empty.
local function Text(value)
	if IsSecret(value) or type(value) ~= "string" or value == "" then
		return nil
	end
	return value
end

-- The ways a unit's name can be written: first its key ("First Surname"), then the other
-- spelling a message might use. Nil while the game hides the name.
local function UnitNames(unit)
	local first, second = UnitName(unit)
	if IsSecret(first) or IsSecret(second) then
		return nil
	end
	first, second = Text(first), Text(second)
	if not first or first == UNKNOWNOBJECT then
		return nil
	end
	if second then
		return { first .. SurnameSeparator() .. second, first .. "-" .. second }
	end
	return { first }
end

-- A unit's name key, or nil while the game hides it.
local function UnitKey(unit)
	local names = UnitNames(unit)
	return names and names[1]
end

-- Who an addon message came from, without a "-YourRealm" ending. Nil if it can't be read.
local function SenderName(sender)
	sender = Text(sender)
	if not sender then
		return nil
	end
	local realm = RealmName()
	if realm then
		local ending = "-" .. realm
		if #sender > #ending and sender:sub(-#ending) == ending then
			sender = sender:sub(1, -#ending - 1)
		end
	end
	return sender
end

-- The name shown on the reminder: the first name ("Sam" for "Sam Brightwood").
function Party.ShortName(key)
	local cut = key:find(SurnameSeparator(), 1, true) or key:find("-", 1, true)
	return cut and key:sub(1, cut - 1) or key
end

-- The group ------------------------------------------------------------------------------

-- Calls fn(unit, inMySubgroup) for every other group member.
local function EachMember(fn)
	if IsInRaid() then
		local count = GetNumGroupMembers()
		local mySubgroup
		for i = 1, count do
			if ns.IsPlayerUnit("raid" .. i) then
				mySubgroup = select(3, GetRaidRosterInfo(i))
				break
			end
		end
		if IsSecret(mySubgroup) then
			mySubgroup = nil
		end
		for i = 1, count do
			local unit = "raid" .. i
			if UnitExists(unit) and not ns.IsPlayerUnit(unit) then
				local subgroup = select(3, GetRaidRosterInfo(i))
				fn(unit, mySubgroup ~= nil and not IsSecret(subgroup) and subgroup == mySubgroup)
			end
		end
	elseif IsInGroup() then
		for i = 1, GetNumSubgroupMembers() do
			local unit = "party" .. i
			if UnitExists(unit) then
				fn(unit, true)
			end
		end
	end
end

-- A yes/no about a unit; a hidden answer counts as `default`.
local function Check(value, default)
	if IsSecret(value) then
		return default
	end
	return value and true or false
end

local function IsUsable(unit)
	return Check(UnitIsConnected(unit), true) and not Check(UnitIsDeadOrGhost(unit), false)
end

-- Where to send: the group's channel, or nil when you are not in a group.
local function GroupChannel()
	if LE_PARTY_CATEGORY_INSTANCE and LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
		and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
		return "INSTANCE_CHAT"
	end
	if IsInRaid() then
		return "RAID"
	end
	if IsInGroup() then
		return "PARTY"
	end
	return nil
end

local function ChatLocked()
	return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() and true or false
end

-- Sending --------------------------------------------------------------------------------

local function CodeList(set)
	local list = {}
	for code in pairs(set) do
		list[#list + 1] = code
	end
	table.sort(list)
	return table.concat(list, ",")
end

local function ParseCodes(text)
	local set = {}
	if type(text) == "string" then
		for code in text:gmatch("[%w_]+") do
			if #code <= 8 then
				set[code] = true
			end
		end
	end
	return set
end

function Party.StateText(provides, missing, request)
	return "S1;" .. CodeList(provides) .. ";" .. CodeList(missing) .. (request and ";R" or "")
end

-- The name of a SendAddonMessage result code ("AddOnMessageLockdown"), for /alphautils party.
local function ResultName(result)
	local results = Enum and Enum.SendAddonMessageResult
	if type(results) == "table" then
		for name, value in pairs(results) do
			if value == result then
				return name
			end
		end
	end
	return tostring(result)
end

-- Returns true if the game took the message.
local function Send(text)
	local channel = GroupChannel()
	if not channel then
		return false
	end
	if ChatLocked() then
		lastProblem = "the game was blocking addon messages (it does during some fights)"
		return false
	end
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then
		lastProblem = "this game version can't send addon messages"
		return false
	end
	local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, channel)
	local accepted
	if not ok then
		accepted = false
		lastProblem = "sending failed: " .. tostring(result)
	else
		local results = Enum and Enum.SendAddonMessageResult
		if type(result) == "number" and results and results.Success ~= nil then
			accepted = result == results.Success
		else
			accepted = result ~= false
		end
		if not accepted then
			lastProblem = "the game refused a message (" .. ResultName(result) .. ")"
		end
	end
	if accepted then
		sentCount, lastSentAt, lastProblem = sentCount + 1, GetTime(), nil
	end
	return accepted
end

local FlushSend

local function ScheduleFlush(delay)
	if sendTimer then
		sendTimer:Cancel()
	end
	sendTimer = C_Timer.NewTimer(math.max(delay, FIRST_DELAY), function()
		sendTimer = nil
		FlushSend()
	end)
end

FlushSend = function()
	if not (enabled and pendingSend) or not GroupChannel() then
		pendingSend, pendingForce, pendingRequest = false, false, false
		return
	end
	local wait = lastSendTime + SEND_GAP - GetTime()
	if wait > 0 then
		ScheduleFlush(wait)
		return
	end
	local state = Party.StateText(myProvides, myMissing, false)
	if state == lastSent and not pendingForce and not pendingRequest then
		pendingSend = false
		return
	end
	if Send(Party.StateText(myProvides, myMissing, pendingRequest)) then
		lastSent = state
		lastSendTime = GetTime()
		pendingSend, pendingForce, pendingRequest = false, false, false
	else
		ScheduleFlush(LOCKED_RETRY)
	end
end

-- force = send even if nothing changed; request = ask everyone to answer with theirs.
local function QueueSend(force, request)
	if not enabled or not GroupChannel() then
		return
	end
	pendingSend = true
	pendingForce = pendingForce or force or false
	pendingRequest = pendingRequest or request or false
	if not sendTimer then
		ScheduleFlush(lastSendTime + SEND_GAP - GetTime())
	end
end

-- Called by the reminder after each check: what you can cast, and what you need.
function Party:SetLocalState(provides, missing)
	myProvides, myMissing = provides, missing
	if enabled and Party.StateText(provides, missing, false) ~= lastSent then
		QueueSend(false, false)
	end
end

-- Group changes ----------------------------------------------------------------------------

local function Notify(silent)
	if ns.BuffReminder then
		ns.BuffReminder:Refresh(silent)
	end
end

local function UpdateRoster()
	local mine = UnitNames("player")
	if mine then
		myNames = {}
		for _, name in ipairs(mine) do
			myNames[name] = true
		end
	end
	local now, written, gained = {}, {}, false
	EachMember(function(unit)
		local names = UnitNames(unit)
		if names then
			local key = names[1]
			now[key] = true
			for _, name in ipairs(names) do
				written[name] = key
			end
			if not roster[key] then
				gained = true
			end
		end
	end)
	for key in pairs(members) do
		if not now[key] then
			members[key] = nil -- left the group
		end
	end
	roster, spellings = now, written
	local inGroup = GroupChannel() ~= nil
	if inGroup and not wasInGroup then
		QueueSend(true, true) -- just joined (or logged in while in a group): ask for theirs
	elseif inGroup and gained then
		QueueSend(true, false) -- someone joined: tell them yours
	elseif not inGroup then
		lastSent = nil
		wipe(members)
		wipe(strangers)
	end
	wasInGroup = inGroup
end

-- Receiving --------------------------------------------------------------------------------

local function OnAddonMessage(prefix, text, sender)
	if IsSecret(prefix) or prefix ~= PREFIX then
		return
	end
	if IsSecret(text) or IsSecret(sender) or type(text) ~= "string" then
		return
	end
	local name = SenderName(sender)
	if not name or myNames[name] then
		return -- our own message coming back
	end
	if not spellings[name] then
		UpdateRoster() -- the roster may not have caught up yet
	end
	sender = spellings[name]
	if not sender then
		-- Nobody in the group by that name: kept for /alphautils party, then ignored.
		for _, known in ipairs(strangers) do
			if known == name then
				return
			end
		end
		if #strangers < MAX_STRANGERS then
			strangers[#strangers + 1] = name
		end
		return
	end
	local kind, first, second, third = strsplit(";", text)
	if kind == "S1" then
		members[sender] = { provides = ParseCodes(first), missing = ParseCodes(second) }
		if third == "R" and GetTime() - lastReplyTime >= REPLY_GAP then
			lastReplyTime = GetTime()
			QueueSend(true, false)
		end
		Notify(false) -- a new need from someone can alert, like your own
	elseif kind == "N1" and type(first) == "string" and myProvides[first] then
		if ns.BuffReminder and ns.BuffReminder.OnNudge then
			ns.BuffReminder:OnNudge(first, sender)
		end
	end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	if event == "CHAT_MSG_ADDON" then
		local prefix, text, _, sender = ...
		OnAddonMessage(prefix, text, sender)
	elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
		UpdateRoster()
		Notify(true)
	end
end)

-- What the reminder asks -------------------------------------------------------------------

function Party:IsEnabled()
	return enabled
end

-- Each buff a group member with the addon is missing that you can cast:
-- { code, unit, full, name, inMySubgroup }, sorted by name.
function Party:GetNeeds()
	local list = {}
	if not enabled then
		return list
	end
	EachMember(function(unit, inMySubgroup)
		local full = UnitKey(unit)
		local info = full and members[full]
		if info and IsUsable(unit) then
			for code in pairs(info.missing) do
				if myProvides[code] then
					list[#list + 1] = { code = code, unit = unit, full = full, name = Party.ShortName(full), inMySubgroup = inMySubgroup }
				end
			end
		end
	end)
	table.sort(list, function(a, b)
		if a.name ~= b.name then
			return a.name < b.name
		elseif a.full ~= b.full then
			return a.full < b.full -- two people with the same first name
		end
		return a.code < b.code
	end)
	return list
end

-- Short names of group members with the addon who can cast this buff for you.
function Party:GetProviders(code, subgroupOnly)
	local names = {}
	if not enabled then
		return names
	end
	EachMember(function(unit, inMySubgroup)
		local full = UnitKey(unit)
		local info = full and members[full]
		if info and info.provides[code] and IsUsable(unit) and (inMySubgroup or not subgroupOnly) then
			names[#names + 1] = Party.ShortName(full)
		end
	end)
	table.sort(names)
	return names
end

-- True if someone in the group without the addon looks able to cast the buff: the right class
-- at a high enough level (castBy, see BuffData.lua), online, and in your subgroup if needed.
-- Group members with the addon already said what they can cast, so they are not counted.
function Party:CanAsk(castBy, subgroupOnly)
	if not castBy or not GroupChannel() then
		return false
	end
	local found = false
	EachMember(function(unit, inMySubgroup)
		if found or (subgroupOnly and not inMySubgroup) then
			return
		end
		local full = UnitKey(unit)
		if full and members[full] then
			return
		end
		if not Check(UnitIsConnected(unit), true) then
			return
		end
		local _, class = UnitClass(unit)
		local level = UnitLevel(unit)
		if IsSecret(class) or not class or not castBy[class] then
			return
		end
		if IsSecret(level) or not level or level <= 0 then
			level = 999 -- hidden ("??"): far above you
		end
		if level >= castBy[class] then
			found = true
		end
	end)
	return found
end

function Party.RequestText(buffName)
	return string.format(ASK_TEXT, buffName)
end

-- Seconds left before this can be done again (0 = now).
local function Wait(times, key, gap)
	local last = times[key]
	if not last then
		return 0
	end
	return math.max(0, last + gap - GetTime())
end

function Party:GetAskWait(key)
	return Wait(askTimes, key, ASK_GAP)
end

-- Nudge whoever provides this buff. Returns true, or false and why not.
function Party:Nudge(code)
	if not enabled then
		return false, "Party buffs are turned off."
	end
	local wait = Wait(nudgeTimes, code, NUDGE_GAP)
	if wait > 0 then
		return false, string.format("You nudged them a moment ago. Try again in %d seconds.", math.ceil(wait))
	end
	if ChatLocked() then
		return false, "The game isn't letting addons send messages right now."
	end
	if not Send("N1;" .. code) then
		return false, "The message couldn't be sent. Try again in a moment."
	end
	nudgeTimes[code] = GetTime()
	return true
end

-- Ask in group chat: "Can I get x buff please?". Returns true, or false and why not.
function Party:Ask(key, buffName)
	local channel = GroupChannel()
	if not channel then
		return false, "You are not in a group."
	end
	local wait = Wait(askTimes, key, ASK_GAP)
	if wait > 0 then
		return false, string.format("You asked less than a minute ago. You can ask again in %d seconds.", math.ceil(wait))
	end
	if ChatLocked() then
		return false, "The game isn't letting addons use chat right now."
	end
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	if not send then
		return false, "Chat isn't available."
	end
	local ok = pcall(send, Party.RequestText(buffName), channel)
	if not ok then
		return false, "The message couldn't be sent."
	end
	askTimes[key] = GetTime()
	return true
end

-- Turned on and off by the reminder (its "Share with your group" setting, and whether it is on).
function Party:SetEnabled(on)
	on = on and true or false
	if on == enabled then
		return
	end
	enabled = on
	if on then
		if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
			C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
		end
		eventFrame:RegisterEvent("CHAT_MSG_ADDON")
		eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
		eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
		wasInGroup = false
		lastSent = nil
		UpdateRoster()
	else
		eventFrame:UnregisterAllEvents()
		if sendTimer then
			sendTimer:Cancel()
			sendTimer = nil
		end
		pendingSend, pendingForce, pendingRequest = false, false, false
		wipe(members)
		wipe(roster)
		wipe(spellings)
		wipe(strangers)
		lastSent = nil
		wasInGroup = false
	end
end

-- /alphautils party, for finding problems: whether messages go out, each group member and what
-- they shared, and any message from a name that matched nobody in the group.
function Party:PrintCheck()
	local function Codes(set)
		local text = CodeList(set)
		return text ~= "" and text or "nothing"
	end
	if not enabled then
		print("AlphaUtils: Party buffs are off (Settings > AlphaUtils V2 > Buff Reminder).")
		return
	end
	print(string.format("AlphaUtils: Party buffs on. In a group: %s. Chat locked: %s. You can cast: %s. You need: %s.",
		GroupChannel() and "yes" or "no", ChatLocked() and "yes" or "no", Codes(myProvides), Codes(myMissing)))
	local listening = C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered and C_ChatInfo.IsAddonMessagePrefixRegistered(PREFIX)
	local sent = sentCount == 0 and "none yet"
		or string.format("%d, the last %d seconds ago", sentCount, math.floor(GetTime() - lastSentAt + 0.5))
	print(string.format("  Listening for messages: %s. Messages you sent: %s.%s",
		(not IsSecret(listening) and listening == false) and "no" or "yes", sent,
		lastProblem and (" Last problem: " .. lastProblem .. ".") or ""))
	local lines, hidden = {}, 0
	EachMember(function(unit)
		local key = UnitKey(unit)
		local info = key and members[key]
		if not key then
			hidden = hidden + 1
		elseif info then
			lines[#lines + 1] = string.format("  %s - uses AlphaUtils V2. Can cast: %s; needs: %s", key, Codes(info.provides), Codes(info.missing))
		else
			lines[#lines + 1] = string.format("  %s - no message from them yet", key)
		end
	end)
	table.sort(lines)
	if hidden > 0 then
		lines[#lines + 1] = string.format("  Group members whose names the game is hiding right now: %d", hidden)
	end
	for _, name in ipairs(strangers) do
		lines[#lines + 1] = string.format("  Heard from \"%s\", but that name matches nobody in your group.", name)
	end
	for _, line in ipairs(lines) do
		print(line)
	end
end
