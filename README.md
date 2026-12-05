# AlphaUtils

A small collection of quality-of-life tweaks for **World of Warcraft: Forever**.

- **Wide map.** Double-click the minimap to open a bigger map that shows more of the land
  around you, with your group on it. Double-click again to return to the minimap.
- **Square minimap (optional).** Swap the round minimap for a square one in the same bronze
  frame style.
- **No left-click ping.** A left-click on the minimap no longer sends a ping, so a double-click
  doesn't leave a ping either. Right-click and everything else work as they normally do.
- **Buff reminder.** Pick the buffs you care about, and a small, quiet list appears on screen
  whenever one of them is missing or about to run out. It only tracks buffs someone in your
  group can actually give you. An alert sound is optional, including your own sound files.

All source code is plain Lua in this folder.

## Installing

1. Close the game.
2. Find your Forever game folder. In the Battle.net app, select WoW: Forever, click the gear
   icon next to the Play button, and choose **Show in Explorer**.
3. In that game folder, open `Interface\AddOns`. Create these folders if they don't exist.
4. Copy the whole `AlphaUtils` folder into it. `AlphaUtils.toc` should end up directly inside
   `Interface\AddOns\AlphaUtils\`, not in a nested folder. You don't need to copy
   `CODEX_BRIEF.md`, but leaving it there does no harm.
5. Start the game. On the character select screen, open **AddOns** and make sure AlphaUtils is
   enabled. If it shows as "out of date", see *Interface version* below.

Updating from an earlier version: replace the files and `/reload`. Your settings are kept. If
you added your own sounds, keep the `Sounds` folder (or copy your files back into it).

## Settings and commands

Open the settings with **Game Menu > Options > AddOns > AlphaUtils**, or:

| Command | What it does |
|---|---|
| `/alphautils` | Opens the AlphaUtils settings |
| `/alphautils buffs` | Opens the Tracked Buffs list |
| `/alphautils sounds` | Opens the Custom Sounds page |
| `/alphautils move` | Unlocks the buff reminder so you can drag it. Run it again to lock it |

AlphaUtils has four settings pages: **AlphaUtils** (minimap), **Buff Reminder**, **Tracked
Buffs** and **Custom Sounds**. Settings are saved **per character**. The one exception is the
list of custom sound files, which all your characters share.

## Minimap

### The wide map

- **Double-click** anywhere on the minimap to open the wide map.
- **Scroll** the mouse wheel over it to zoom in or out. Your zoom is remembered.
- **Double-click** it again to return to the normal minimap.

The game's own minimap always covers a fixed distance, and making it bigger only stretches the
same area. So the wide map draws the land itself:

- **Close up** it uses the same detailed pictures the minimap uses, so it looks like a bigger
  minimap. It opens at the minimap's own scale: the land stays the same size and you see more
  of it.
- **Zoomed far out** it fades into the painted zone maps, with your explored areas. The detailed
  pictures come in one size only and would flicker if shrunk that far.

It also shows your arrow, party and raid members as class-coloured dots, and your corpse while
you're dead. North is always up. The detailed pictures show unexplored land too, as the minimap
does.

The minimap's own markers (herbs, ore, quest givers, quest areas) and other addons' minimap icons
don't appear on the wide map. Double-click back to the minimap to see them.

Untick **Detailed wide map** in the settings to use the painted zone maps at every zoom.

In **Ironforge and the Undercity** the wide map always uses the painted city map, because the
detailed pictures there show the ground above the city.

**Indoors, in caves and in dungeons** there's no usable map art, so a double-click enlarges
the normal minimap instead, as in earlier versions. Walk outside while it's open and it
switches to the wide map by itself, and back again when you go inside.

The wide map never opens or changes the World Map window, so world-map addons keep working as
they are. Their changes, such as fog removal, don't carry over to the wide map.

**Minimap expansion** sets how big the window gets:

| Slider | Window size |
|---|---|
| 0% | Same as the minimap |
| 50% (default) | 1.5x the minimap's width and height |
| 100% | 2x the minimap's width and height |

The window grows away from the screen corner the minimap is in. For example, from the default
top-right minimap it grows down and to the left, so it stays on screen. It may overlap other
parts of the UI while open. If it's open while you move the slider, it resizes right away. The
open or closed state isn't saved: after a `/reload` you start with the normal minimap.

### Square minimap

Tick **Square minimap** to switch shapes. Untick it to get Blizzard's round minimap back
exactly as it was. The change is instant and needs no reload. In square mode:

- The whole square shows map, framed by a square version of the original bronze frame. It
  keeps the same bevelled band, dark outline, soft shadow, segment seams and the small
  triangle marker at the top. The frame's colours were sampled from Forever's own minimap
  frame texture, side by side, so the light falls the same way as on the round frame.
- Double-click expansion, the corner pinning, mouse-wheel zoom, the zoom buttons, tracking and
  right-click all work the same. A double-click counts anywhere inside the square. The wide
  map follows the same shape: square with the bronze frame, or round with the round frame.
- The "Rotate Minimap" option still works. AlphaUtils re-applies the square shape after
  Blizzard redraws the minimap for it.
- Addons that put buttons around the minimap through LibDBIcon are told the map is square, so
  their buttons line up with the edges.

### Pings

- **Left-click:** no ping.
- **Double-click:** expands or restores the minimap, with no ping.
- **Right-click:** default behaviour (in the Forever client this pings, the same as before).

Pings from party members and other addons are not affected.

## Buff reminder

### Choosing buffs

Open **Tracked Buffs** (`/alphautils buffs`, or the **Choose buffs** button on the Buff Reminder
page) and tick the buffs you want. **Nothing is tracked until you tick something**, and while
nothing is ticked the reminder does no work at all.

The list adapts to your character. Buffs other players can give you are shown to everyone, and
self-only buffs are shown only to that class. Hover over any entry for details.

**Only buffs you can actually get are tracked.** Your ticks are kept, but a buff is skipped while
nobody can give it to you, and comes back by itself when someone can:

- **Your own class buffs** count once you know the spell, so level and talents both apply.
- **Buffs from other players** count while an online party or raid member of the right class
  and level is with you, or if you can cast the buff yourself. For example, Arcane Intellect
  needs a Mage, and Blessing of Kings needs a Paladin.
- **Party-only buffs** (Battle Shout, Trueshot Aura and Paladin auras) only reach the caster's
  own party, so in a raid the caster has to be in your group.
- **Talent buffs from other players** (Blessing of Kings and Sanctuary, Divine Spirit, Trueshot
  Aura) can't be checked, so any member of that class at the talent's level counts.
- **Food, flasks, the sleeping bag, weapon enchants and world buffs** are always tracked.

Changes in your group update the list quietly, so someone joining or leaving doesn't set off the
alert sound.

| Section | Buffs |
|---|---|
| Your class | Druid: Omen of Clarity. Hunter: any Aspect. Mage: Frost, Ice or Mage Armor. Paladin: Righteous Fury. Priest: Inner Fire, Shadowform. Shaman: Lightning Shield. Warlock: Demon Armor or Demon Skin. |
| Party and raid buffs | Arcane Intellect, Power Word: Fortitude, Mark of the Wild, Divine Spirit, Shadow Protection, Thorns, Battle Shout, Trueshot Aura |
| Paladin blessings and auras | Blessing of Might, Wisdom, Kings, Salvation, Light, Sanctuary, and any Paladin aura |
| Weapon enhancements | Main-hand enchant, off-hand enchant. Shaman also gets Windfury, Rockbiter, Flametongue and Frostbrand Weapon. |
| Food, flasks and experience | Well Fed, any Flask, and Well-Rested from the Cozy Sleeping Bag |
| World buffs | Rallying Cry of the Dragonslayer, Warchief's Blessing, Spirit of Zandalar, Songflower Serenade, and the three Dire Maul buffs |

How buffs are matched:

- **Group versions count.** The group version of a buff counts the same as the single version.
  For example, Arcane Brilliance counts as Arcane Intellect, Prayer of Fortitude as Fortitude,
  Gift of the Wild as Mark of the Wild, and Greater Blessing of Kings as Blessing of Kings.
- **Any rank counts.**
- **Weapon enchants are skipped when they can't apply.** The main-hand and off-hand entries cover
  poisons, oils, sharpening stones, weightstones and Shaman imbues. They are skipped while that
  hand has no weapon, for example while you hold a shield.
- **Shaman imbues are matched by type.** If you track Windfury Weapon and your weapon has
  Rockbiter on it, Windfury still shows as missing.
- **Well-Rested** only matches the sleeping bag buff, not the Legacy perk with the same name.

### The on-screen reminder

When a tracked buff is missing, a short list fades in, by default just above the middle of the
screen. It is headed "Missing buffs" and shows each buff's icon and name, left-aligned so the
icons form a neat column. The list is anchored by its top-left corner, so the icons stay in
place as entries come and go. It doesn't block mouse clicks, and it fades away as soon as
everything is back.

### Buff Reminder options

| Option | What it does |
|---|---|
| Enable buff reminders | Master on/off switch. On by default, but nothing shows until you track a buff. |
| Warn before a buff expires | Off by default. Choose 30 seconds, 1, 2 or 5 minutes to also list buffs that are about to run out. These show in orange with a countdown. |
| Hide in combat | Hides the list during combat. Anything still missing comes back when combat ends. |
| Hide while resting | Hides the list in inns and cities. |
| Show buff icons | Shows each buff's icon next to its name. |
| Reminder size | 50% to 200%. |
| Reset position | Puts the reminder back in its default place. |
| Alert sound | **None** by default. Pick from sounds already in the game (raid warning, ready check, alarm clocks, boss whisper and others) or your own files, listed as "Custom: …". Choosing one plays a preview. |
| Alert volume | 0% to 100%. Moving the slider plays a preview. Built-in sounds use the Master channel, so they follow your master volume even if game sound effects are turned down. Custom files always play at your Master volume. |
| Play sound | Plays the selected sound. |
| Custom sounds | Opens the Custom Sounds page. |

### Custom sounds

Use your own `.ogg` or `.mp3` files as alerts. The **Custom Sounds** page (`/alphautils sounds`)
walks you through it:

1. **Add the file.** Put it in `Interface\AddOns\AlphaUtils\Sounds\` inside your Forever game
   folder. The page shows this path in a box you can copy from. WoW can't open folders on your
   computer, so there's no button for that.
2. **Reload.** Type `/reload` so the game can see the new file. If it still isn't found,
   restart the game.
3. **Register it.** Type the file name, for example `MyAlert.ogg`, and click **Add**. It plays
   once to check the name. If it can't be played, the page says why.
4. **Pick it.** Choose it as the **Alert sound** on the Buff Reminder page.

Up to 8 files can be added. Each one has **Play** and **Remove** buttons. The list is shared by
all your characters, but each character picks its own alert sound. Custom files play at your
Master volume, because the game has no volume control for addon sound files.

The alert sound plays when a tracked buff drops off or enters the warning window. It plays at
most once every 3 seconds, and the list blinks twice at the same time. The sound stays quiet
for a few seconds after logging in or zoning. It also stays quiet when you change settings, so
loading screens and setup don't set it off. It does play after you're resurrected, since that's
when you need to rebuff.

### Moving and resizing the reminder

- **Edit Mode:** open **Game Menu > Edit Mode**. The reminder is highlighted like Blizzard's own
  frames and labelled "Buff Reminder". It shows sample lines if nothing is missing.
  - **Drag** it to move it.
  - **Click** it to select it. It turns gold, like a selected Edit Mode frame, and an options
    dialog opens beside it with:
    - **Size:** 50% to 200%, in 10% steps. The reminder grows from its top-left corner, so it
      stays where you put it.
    - **Show buff icons**
    - **Reset position**
    - **More options:** opens the Buff Reminder settings page.
  - **Deselect** it with the dialog's close button, by selecting another Edit Mode frame, or by
    closing Edit Mode.
- **Without Edit Mode:** type `/alphautils move`. The same box appears and works the same way:
  drag it, or click it for options. Type `/alphautils move` again to lock it.

Changes save immediately, and the Settings page shows the same values. The position is saved
per character. It isn't part of your Blizzard Edit Mode layouts, so switching layouts doesn't
move it, and Edit Mode's "Revert changes" doesn't undo it.

## Combat and addon restrictions

- **Protected frames:** AlphaUtils never changes protected frames in combat. Normally the
  minimap isn't protected, so it can expand in combat. If another addon has made it protected
  (for example by anchoring a secure button to it), the change waits until combat ends.
- **Buff restrictions:** the game does not let addons read your buffs during combat, boss
  fights and PvP matches. The list pauses at what it last knew, and catches up as soon as the
  game allows it. A buff that drops during a fight is reported when the fight ends.

## Checking it in game

- **Interface version:** `/dump select(4, GetBuildInfo())` should print `16001`.
- **Ping suppression:** run
  `/run hooksecurefunc(Minimap, "PingLocation", function() print("ping") end)`.
  Left-clicks and double-clicks should print nothing, and a right-click prints `ping`.
  A `/reload` removes this test hook.
- **Minimap range:** `/dump C_Minimap.GetViewRadius()` shows how far the game's own minimap
  reaches, in yards, at its current zoom.
- **Shape:** `/dump GetMinimapShape()` prints `SQUARE` or `ROUND`.

### Testing checklist

Minimap and wide map:
- [ ] Outdoors, double-click opens the wide map; a second double-click returns to the minimap.
- [ ] The wide map looks like the minimap and opens at the same scale, with more land around
      you. It is centred on your arrow, and the arrow turns with you.
- [ ] Roads and buildings on the wide map line up with where you are standing.
- [ ] Zooming out fades to the painted map, and zooming back in fades to the detailed one.
- [ ] No dark gaps or flicker while running or riding.
- [ ] Ironforge and the Undercity show their painted city maps.
- [ ] Unticking "Detailed wide map" changes it straight away.
- [ ] Walking across a zone border carries on smoothly, with the next zone drawn.
- [ ] Mouse-wheel zoom works, and the zoom is remembered after closing and reopening.
- [ ] Party and raid members show as class-coloured dots.
- [ ] Indoors (an inn or a cave), double-click enlarges the normal minimap instead. Walking
      in or out while it's open switches between the two.
- [ ] 0% = minimap size; 100% = 2x width and height.
- [ ] Growth stays on screen from every minimap corner.
- [ ] Left-click on the minimap leaves no ping; right-click is unchanged.
- [ ] Square minimap: the map fills the square, the bronze frame matches the round one
      (band, seams, top marker), and unticking restores the round frame.
- [ ] Square minimap at 100% expansion: the frame scales with the map and stays sharp.
- [ ] Square minimap: double-click expansion, zoom and right-click still work, including with
      "Rotate Minimap" on.
- [ ] The settings slider changes the size in 10% steps and persists after `/reload`.

Buff reminder:
- [ ] Nothing shows until a buff is ticked in Tracked Buffs.
- [ ] Solo, a ticked Arcane Intellect (if you're not a Mage) isn't shown. It appears once a Mage
      joins your group.
- [ ] In a raid, a ticked Battle Shout only shows when a Warrior is in your own group.
- [ ] A custom sound file can be added on the Custom Sounds page, plays as the alert, and can be
      removed. A wrong name shows an explanation.
- [ ] Track a buff you don't have: the reminder appears. Get the buff: the reminder fades out.
- [ ] Arcane Brilliance satisfies Arcane Intellect, and a Greater Blessing satisfies its
      single blessing.
- [ ] Weapon enchant entries disappear while that hand has no weapon.
- [ ] Expiry warning shows an orange countdown and then switches to missing.
- [ ] The alert sound and volume work, and nothing plays on login or `/reload`.
- [ ] Reminder text and icons are left-aligned in one column.
- [ ] The reminder can be moved in Edit Mode and with `/alphautils move`, and stays put after
      `/reload`.
- [ ] Clicking the reminder in Edit Mode turns it gold and opens the options dialog. The Size
      slider resizes it live, and the Settings page shows the same value afterwards.
- [ ] Selecting a Blizzard frame in Edit Mode deselects the reminder and closes its dialog.
- [ ] Hide in combat and hide while resting work.

Everything:
- [ ] Settings are per character.
- [ ] No Lua errors or ADDON_ACTION_BLOCKED messages.

## Interface version

`AlphaUtils.toc` uses `## Interface: 16001`, the value listed for WoW: Forever (client 1.60.1).
If a future Forever patch changes the number, the addon will show as out of date. Run
`/dump select(4, GetBuildInfo())` and put that number in `AlphaUtils.toc`, or tick
**Load out of date AddOns** on the AddOns screen.

## How it works (for developers)

| File | Purpose |
|---|---|
| `AlphaUtils.toc` | Addon metadata, load order, and the saved variables (`AlphaUtilsDB` per character, `AlphaUtilsSharedDB` account-wide) |
| `Core.lua` | Private namespace, saved-variable defaults, module bootstrap, and the after-combat queue |
| `Minimap.lua` | Double-click expansion (wide map or magnify), left-click ping suppression, and the square shape |
| `MinimapTiles.lua` | Which of the game's minimap pictures covers which piece of ground (file numbers only) |
| `WideMap.lua` | The wide map, drawn from those pictures and the painted zone maps |
| `Settings.lua` | The AlphaUtils Settings category, the minimap options, and `/alphautils` |
| `BuffData.lua` | The list of trackable buffs (spell and enchant IDs, who can cast them) and the alert sounds |
| `BuffReminder.lua` | Buff checking, availability, the on-screen reminder, Edit Mode moving, and alert sounds |
| `BuffReminderSettings.lua` | The Buff Reminder and Tracked Buffs settings pages |
| `CustomSounds.lua` | Custom sound files and the Custom Sounds settings page |
| `Sounds\` | Where your own sound files go (with a short README) |
| `Licenses\OpenMap.txt` | Licence for the picture list taken from OpenMap |

- **Ping suppression:** in the Forever UI the ping comes from the Minimap's `OnMouseUp` script
  (`MinimapMixin:OnClick`, which calls `Minimap:PingLocation`). AlphaUtils wraps that script
  with `Minimap:GetScript("OnMouseUp")` and `Minimap:SetScript("OnMouseUp", ...)`. Left-button
  releases are not passed on, so they can't ping. Every other button is passed to the original
  Blizzard handler unchanged.
- **Expansion (magnify):** used indoors. `Minimap:SetScale()`, animated with a short `OnUpdate`
  on a separate driver frame. The `OnUpdate` is removed when the animation finishes. While the
  minimap is not at its default size it is pinned by its outer corner. Its original anchors and
  scale are restored when it shrinks back.
- **Wide map:**
  - **Detailed pictures:** the game's minimap pictures, drawn by file number with `SetTexture`. Each
    covers 533.33 yards. They are placed with `C_Map.GetWorldPosFromMapPos`, and the opening scale
    comes from `C_Minimap.GetViewRadius`. Only the pictures near the view are loaded.
  - **Painted map:** read with `C_Map.GetMapArtLayers` / `GetMapArtLayerTextures`. Zones are
    positioned with `GetMapRectOnMap` on the continent, sized with `GetMapWorldSize`, and
    trimmed of the torn parchment edge.
  - **Explored areas:** `C_MapExplorationInfo.GetExploredMapTextures`, drawn the way Blizzard's
    world map does.
  - **Position:** `C_Map.GetPlayerMapPosition` on the continent map.
  - **Drawing:** all pieces sit on one canvas frame that is moved 20 times a second while the
    map is open, inside a clipping frame with a round or square mask.
  - **Over the minimap:** the game's minimap is faded out with `SetAlpha` while the wide map
    covers it.
  - **Switching:** zone and indoor events, watched only while expanded, switch between wide and
    magnify.
- **Availability:** your own spells via `C_SpellBook.IsSpellKnown`, and the group via
  `GetRaidRosterInfo` / `UnitClass` / `UnitLevel`. Both are cached and rebuilt on
  `GROUP_ROSTER_UPDATE`, `UNIT_CONNECTION`, `UNIT_LEVEL`, `PLAYER_LEVEL_UP` and `SPELLS_CHANGED`.
- **Custom sounds:** `PlaySoundFile("Interface\\AddOns\\AlphaUtils\\Sounds\\<name>", "Master")`.
  Its return value tells Add whether the file exists. The page is a canvas subcategory
  (`Settings.RegisterCanvasLayoutSubcategory`).
- **Square shape:** `Minimap:SetMaskTexture()` with a solid square texture. Blizzard's ring
  (`MinimapCompassTexture`) is hidden and replaced by a square frame:
  - **Band:** nested one-pixel rings coloured from per-side samples of Forever's
    `UI-HUD-Minimap-Frame` art. Nesting them gives mitred corners.
  - **Seams:** drawn across the band on every side.
  - **Top marker:** Blizzard's `UI-HUD-Minimap-Frame-Pointer` atlas.

  A `hooksecurefunc` on `MinimapCluster:UpdateMinimapConfig` re-applies the square shape after
  Blizzard's rotate-minimap redraw. Going back to round calls Blizzard's own
  `UpdateMinimapConfig`. `GetMinimapShape()` is defined only if no other addon has defined it
  already.
- **Buff checks:** `C_UnitAuras.GetAuraDataByIndex` on `UNIT_AURA` (player only, batched once
  per frame), and `C_Item.GetWeaponEnchantInfo` on weapon-enchant and equipment events. There is
  no polling. A single `C_Timer` handles warning windows and enchant expiry, and it ticks once
  a second only while a countdown is visible. Events are registered only while at least one
  buff is tracked.
- **Edit Mode:**
  - **Overlay:** the reminder listens for Blizzard's `EventRegistry` callbacks `EditMode.Enter`
    and `EditMode.Exit`, and shows a draggable overlay while Edit Mode is open.
  - **Highlight:** the overlay uses Blizzard's Edit Mode selection nine-slice
    (`editmode-actionbar-highlight` / `-selected`).
  - **Dialog:** clicking the overlay opens a dialog built from the same templates as
    `EditModeSystemSettingsDialog` (`DialogBorderTranslucentTemplate`,
    `MinimalSliderWithSteppersTemplate`, `UIPanelCloseButton`).
  - **Selection:** selecting the reminder calls `EditModeManagerFrame:ClearSelectedSystem()`,
    which Blizzard runs through a secure delegate. A `hooksecurefunc` on `SelectSystem`
    deselects the reminder when you pick a Blizzard frame.
- **Sound:** `PlaySound(soundKitID, "Master", false, false, nil, volume)`. The last argument is
  the per-sound volume scale (0 to 1) in the Forever client's sound API.
- **Settings:** only the current Settings API: `Settings.RegisterVerticalLayoutCategory` and
  `Settings.RegisterVerticalLayoutSubcategory`, plus `Settings.RegisterAddOnSetting`,
  `Settings.CreateCheckbox`, `CreateDropdown` and `CreateSlider`, and the section header and
  button initializers. There are no deprecated `InterfaceOptions` calls.
- **Globals:** everything lives in the addon's private namespace table, except `AlphaUtilsDB`,
  `AlphaUtilsSharedDB`, the `/alphautils` slash-command entries, and the conventional
  `GetMinimapShape()`.

To add a feature, create a new Lua file with a module table that has optional
`OnInitialize(db)`, `OnPostInitialize()` and `OnEnable()` methods. Call
`ns:RegisterModule(module)` in it, and add the file to `AlphaUtils.toc`.

## Credits

Drawing the minimap pictures by file number is how the addon
[OpenMap](https://github.com/openmap-world/openmap) gets its close-up detail. The picture list for
Kalimdor and the Eastern Kingdoms comes from OpenMap (MIT licence, see `Licenses\OpenMap.txt`).
The pictures are Blizzard's and are already in the game; none are included here.
