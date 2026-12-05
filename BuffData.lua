-- AlphaUtils V2: BuffData.lua
-- The list of buffs the Buff Reminder can track, and the alert sounds it offers.
--
-- Spell IDs were checked against the WoW: Forever database on Wowhead (Nov 2026).
-- A few Paladin blessings were only listed in the Classic Era database; any spell the
-- client doesn't know is simply left out of the menu at runtime.
--
-- Aura entries (kind "aura", the default):
--   spells   - spell IDs. Any rank counts, because matching is done by the spell's
--              localized name as well as by ID. Listing several spells means "any of
--              these" (e.g. Arcane Intellect OR Arcane Brilliance).
--   exactId  - only the listed spell IDs count (no name matching). Used for
--              Well-Rested, whose name is shared with an unrelated Legacy perk.
-- Weapon entries (kind "weapon"):
--   slot       - "MAIN" or "OFF": any temporary enchant in that hand counts.
--                "ANY": the enchant may be in either hand.
--   enchantIDs - only these temporary enchants count (nil = any). For Shaman
--                imbues these are the enchant IDs of every rank.
--   spell      - spell used for the label and icon.
-- classes  - only offered to these classes (nil = every class).
-- label    - menu/reminder text; defaults to the first spell's localized name.
-- note     - extra tooltip text in the menu.
--
-- Availability (a ticked buff is only tracked while someone can actually give it):
--   known    - your own buff: tracked once you know one of its spells (level and
--              talents are taken into account by the spellbook).
--   castBy   - { CLASS = minimum level }: tracked while an online group member of that
--              class and level is in your party or raid, or you can cast it yourself.
--              Talent-only buffs from other players can't be checked, so any member
--              of the class at the talent's level counts.
--   subgroup - the buff only reaches the caster's own party, so in a raid the caster
--              must be in your subgroup.
--   (none)   - always tracked: food, flasks, the sleeping bag, weapon enchants and
--              world buffs.
--
-- Clicking a buff on the reminder (BuffReminder.lua):
--   cast     - spells to try, best first, when you click a buff you can cast yourself
--              (default: the spells list in order). The first one you know is cast by name,
--              so the game uses its highest rank.
--   item     - clicking uses this item (the Cozy Sleeping Bag for Well-Rested).
--   food     - clicking opens the food picker (BuffFood.lua).
--   code     - a short, fixed code for buffs other players can give, used in the hidden
--              messages between group members who have this addon (BuffParty.lua). Never
--              change an existing code: older copies of the addon would stop understanding it.
--   chatName - the buff's name in "Can I get x buff please?" (default: its spell name).

local _, ns = ...

-- Menu sections, in display order. "class" is renamed to the player's class.
ns.BuffGroups = {
	{ key = "class", label = "Class buffs" },
	{ key = "party", label = "Party and raid buffs" },
	{ key = "paladin", label = "Paladin blessings and auras" },
	{ key = "weapon", label = "Weapon enhancements" },
	{ key = "consumable", label = "Food, flasks and experience" },
	{ key = "world", label = "World buffs" },
}

ns.BuffCatalog = {
	-- Your own class buffs -----------------------------------------------------
	{ key = "omen_of_clarity", group = "class", classes = { DRUID = true }, known = true, spells = { 16864 } },
	{ key = "hunter_aspect", group = "class", classes = { HUNTER = true }, known = true, label = "Aspect (any)",
		spells = { 13165, 13163, 5118, 13159, 20043, 13161 } },
	{ key = "mage_armor", group = "class", classes = { MAGE = true }, known = true, label = "Frost / Ice / Mage Armor",
		spells = { 168, 7302, 6117 }, cast = { 6117, 7302, 168 } },
	{ key = "righteous_fury", group = "class", classes = { PALADIN = true }, known = true, spells = { 25780 } },
	{ key = "inner_fire", group = "class", classes = { PRIEST = true }, known = true, spells = { 588 } },
	{ key = "shadowform", group = "class", classes = { PRIEST = true }, known = true, spells = { 15473 } },
	{ key = "lightning_shield", group = "class", classes = { SHAMAN = true }, known = true, spells = { 324 } },
	{ key = "demon_armor", group = "class", classes = { WARLOCK = true }, known = true, label = "Demon Armor / Demon Skin",
		spells = { 706, 687 } },

	-- Party and raid buffs (cast by you or by others) ----------------------------
	-- The single-target spell is listed first, so clicking casts that one.
	{ key = "arcane_intellect", group = "party", code = "ai", castBy = { MAGE = 1 }, spells = { 1459, 23028 } },
	{ key = "fortitude", group = "party", code = "pf", castBy = { PRIEST = 1 }, spells = { 1243, 21562 } },
	{ key = "mark_of_the_wild", group = "party", code = "mw", castBy = { DRUID = 1 }, spells = { 1126, 21849 } },
	{ key = "divine_spirit", group = "party", code = "ds", castBy = { PRIEST = 30 }, spells = { 14752, 27681 } },
	{ key = "shadow_protection", group = "party", code = "sp", castBy = { PRIEST = 30 }, spells = { 976, 27683 } },
	{ key = "thorns", group = "party", code = "th", castBy = { DRUID = 6 }, spells = { 467 } },
	{ key = "battle_shout", group = "party", code = "bs", castBy = { WARRIOR = 1 }, subgroup = true, spells = { 6673 } },
	{ key = "trueshot_aura", group = "party", code = "ta", castBy = { HUNTER = 40 }, subgroup = true, spells = { 19506 } },

	-- Paladin blessings (the Greater version always counts too) -------------------
	{ key = "blessing_of_might", group = "paladin", code = "bm", castBy = { PALADIN = 4 }, spells = { 19740, 25782 } },
	{ key = "blessing_of_wisdom", group = "paladin", code = "bw", castBy = { PALADIN = 14 }, spells = { 19742, 25894 } },
	{ key = "blessing_of_kings", group = "paladin", code = "bk", castBy = { PALADIN = 20 }, spells = { 20217, 25898 } },
	{ key = "blessing_of_salvation", group = "paladin", code = "bv", castBy = { PALADIN = 26 }, spells = { 1038, 25895 } },
	{ key = "blessing_of_light", group = "paladin", code = "bl", castBy = { PALADIN = 40 }, spells = { 19977, 25890 } },
	{ key = "blessing_of_sanctuary", group = "paladin", code = "bc", castBy = { PALADIN = 30 }, spells = { 20911, 25899 } },
	{ key = "paladin_aura", group = "paladin", code = "pa", castBy = { PALADIN = 1 }, subgroup = true, label = "Paladin aura (any)",
		chatName = "a paladin aura", spells = { 465, 7294, 19746, 19876, 19888, 19891, 20218 } },

	-- Weapon enhancements --------------------------------------------------------
	{ key = "weapon_main", group = "weapon", kind = "weapon", slot = "MAIN", label = "Main-hand enchant",
		icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand",
		note = "Any temporary enchant on your main-hand weapon: poisons, oils, sharpening stones, weightstones or Shaman imbues. Ignored while no weapon is equipped there." },
	{ key = "weapon_off", group = "weapon", kind = "weapon", slot = "OFF", label = "Off-hand enchant",
		icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand",
		note = "Any temporary enchant on your off-hand weapon. Ignored while you hold a shield, an off-hand item or nothing there." },
	-- Shaman imbue enchant IDs per rank (from each rank's spell effect on Wowhead).
	{ key = "windfury_weapon", group = "weapon", kind = "weapon", slot = "ANY", classes = { SHAMAN = true },
		known = true, spell = 8232, enchantIDs = { 283, 284, 525, 1669 } },
	{ key = "rockbiter_weapon", group = "weapon", kind = "weapon", slot = "ANY", classes = { SHAMAN = true },
		known = true, spell = 8017, enchantIDs = { 29, 6, 1, 503, 1663, 683, 1664 } },
	{ key = "flametongue_weapon", group = "weapon", kind = "weapon", slot = "ANY", classes = { SHAMAN = true },
		known = true, spell = 8024, enchantIDs = { 5, 4, 3, 523, 1665, 1666 } },
	{ key = "frostbrand_weapon", group = "weapon", kind = "weapon", slot = "ANY", classes = { SHAMAN = true },
		known = true, spell = 8033, enchantIDs = { 2, 12, 524, 1667, 1668 } },

	-- Food, flasks and experience ------------------------------------------------
	{ key = "well_fed", group = "consumable", spells = { 19705 }, food = true,
		note = "Any food buff called Well Fed. Click it on the reminder to pick a food from your bags." },
	{ key = "flask", group = "consumable", label = "Flask (any)", spells = { 17626, 17627, 17628, 17629 } },
	{ key = "well_rested", group = "consumable", spells = { 429959 }, exactId = true, item = 211527,
		note = "The +1% experience buff (up to 3 stacks) from the Cozy Sleeping Bag. Click it on the reminder to use the bag, then click the ground to place it." },

	-- World buffs ----------------------------------------------------------------
	{ key = "rallying_cry", group = "world", spells = { 22888 } },
	{ key = "warchiefs_blessing", group = "world", spells = { 16609 } },
	{ key = "spirit_of_zandalar", group = "world", spells = { 24425 } },
	{ key = "songflower_serenade", group = "world", spells = { 15366 } },
	{ key = "fengus_ferocity", group = "world", spells = { 22817 } },
	{ key = "moldars_moxie", group = "world", spells = { 22818 } },
	{ key = "slipkiks_savvy", group = "world", spells = { 22820 } },
}

-- Alert sounds: keys of the game's SOUNDKIT table (Blizzard_SharedXML
-- SoundKitConstants.lua). Only keys that exist in the running client are offered.
-- Your own sound files are added on the Custom Sounds page (CustomSounds.lua).
ns.BuffSounds = {
	{ key = "NONE", label = "None" },
	{ key = "RAID_WARNING", label = "Raid warning" },
	{ key = "READY_CHECK", label = "Ready check" },
	{ key = "ALARM_CLOCK_WARNING_1", label = "Alarm clock 1" },
	{ key = "ALARM_CLOCK_WARNING_2", label = "Alarm clock 2" },
	{ key = "ALARM_CLOCK_WARNING_3", label = "Alarm clock 3" },
	{ key = "UI_RAID_BOSS_WHISPER_WARNING", label = "Boss whisper" },
	{ key = "RAID_BOSS_EMOTE_WARNING", label = "Boss emote" },
	{ key = "TELL_MESSAGE", label = "Whisper" },
	{ key = "IG_PLAYER_INVITE", label = "Group invite" },
	{ key = "PVP_THROUGH_QUEUE", label = "Queue ready" },
	{ key = "UI_BNET_TOAST", label = "Friend online" },
	{ key = "IG_QUEST_LIST_COMPLETE", label = "Quest complete" },
	{ key = "LFG_REWARDS", label = "Dungeon reward" },
	{ key = "UI_EPICLOOT_TOAST", label = "Epic loot" },
	{ key = "LOOT_WINDOW_COIN_SOUND", label = "Coins" },
	{ key = "AUCTION_WINDOW_OPEN", label = "Auction house" },
}
