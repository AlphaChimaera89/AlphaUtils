# AlphaUtils V2

An addon for **World of Warcraft: Forever**. It is free, and all of its code is readable in
this folder.

- **Map window.** Double-click the minimap to open a small world map. Double-click again to get
  the minimap back.
- **Live icons.** Herbs, ore and everything else you track show in the map window too.
- **Gathering Assist.** A round radar in the middle of the screen that turns with you. It shows
  nearby herbs and ore and draws the shortest walk through them. Left-click the AlphaUtils
  button on the minimap to turn it on.
- **Points of interest.** Innkeepers, repair vendors, trainers and more. You choose which.
- **Quest icons.** Quest givers, turn-ins and objectives from the addon Questie.
- **Direction arrow.** Click an icon and an arrow points the way there.
- **Square minimap.** Optional.
- **No accidental pings.** Left-clicking the minimap never pings. Right-click still does.
- **Buff reminder.** Shows which of your chosen buffs are missing. Unchanged from the first
  AlphaUtils.

## Installing

1. Close the game.
2. Copy the whole `AlphaUtilsV2` folder into your Forever game folder, under
   `Interface\AddOns`. The file `AlphaUtilsV2.toc` should end up in
   `Interface\AddOns\AlphaUtilsV2\`.
3. Start the game. On the character screen, open **AddOns**. Turn **AlphaUtils V2 on** and the
   first **AlphaUtils off**.

The two versions can't run together. If both are on, V2 stays off and says so in chat.

When updating, replace the whole folder and **restart the game**. The game only finds new picture
files at start-up; `/reload` isn't enough for them.

V2 starts with fresh settings. To keep your own alert sounds, copy the files from
`AlphaUtils\Sounds` to `AlphaUtilsV2\Sounds` and add them again on the Custom Sounds page.

## Commands

| Command | What it does |
|---|---|
| `/alphautils` | Opens the settings |
| `/alphautils places` | Opens the Points of Interest page |
| `/alphautils arrow` | Turns the direction arrow on or off |
| `/alphautils lock` | Locks or unlocks the map window |
| `/alphautils gather` | Turns Gathering Assist on or off, like left-clicking the minimap button |
| `/alphautils gather check` | Says in chat what the minimap has told Gathering Assist. For finding problems |
| `/alphautils buffs` | Opens the Tracked Buffs list |
| `/alphautils sounds` | Opens the Custom Sounds page |
| `/alphautils move` | Lets you drag the buff reminder. Type it again to lock it |

You can also type `/alphautilsv2`. The settings are in **Game Menu > Options > AddOns >
AlphaUtils V2**. They are saved for each character.

## Map window

| To do this | Do this |
|---|---|
| Open or close it | Double-click the minimap, or anywhere on the window |
| Resize it | Drag a corner |
| Move it | Drag its bronze border |
| Lock its size and place | Click the padlock in its corner |
| Look around | Drag inside it. It comes back to you when you move |
| Zoom | Mouse wheel |

The window opens over the minimap until you move it. After that, it opens where you left it, at
the size you gave it. Opening Edit Mode closes it. The name of the zone you are in is at the top.

| Setting | What it does |
|---|---|
| Detailed map | On: close up, the map uses the same pictures as the minimap. Off: the painted map at every zoom. |
| Size and position | Gives the window its first size and place again. |
| Fade while moving, Fade in combat | Makes the window see-through then. Pointing at it shows it fully. Both are off at first. |
| Visibility when faded | How much of it you still see. |

The map is always north-up. Ironforge and the Undercity always use their painted city maps.

**Zoomed far out**, the map is painted:

- **With the addon OpenMap**, it shows OpenMap's stitched world map. The pictures are shown from
  OpenMap's own folder. None are copied.
- **Without OpenMap**, it shows the game's continent map, with the areas you have explored on top.

**In caves, dungeons and battlegrounds** there is no land to draw. There, the window shows the
minimap itself, as big as fits. In a wide window that leaves dark bars at the sides.

## Live icons

The game doesn't tell addons where herbs and ore are. Only the minimap can show them. So the
addon puts the real minimap inside the window, with its ground made see-through.

- You see what your minimap would show: whatever you track and your professions allow.
- Icons reach as far as the minimap does, about 230 yards. A bigger window doesn't reach further.
- Icons never leave the window. If you drag the map, or zoom in, they reach less far. If you drag it
  until you are near the window's edge or outside it, they hide until you come back.
- Old nodes are not remembered.
- Buttons around the minimap are hidden while the window is open.

## The minimap button

A round herb button sits on the edge of the minimap.

| To do this | Do this |
|---|---|
| Turn Gathering Assist on or off | Left-click it. Its ring is green while it is on |
| Open the settings | Right-click it |
| Move it around the minimap | Drag it |

It hides while the map window is open. The minimap goes from normal to the map window, or from
normal to the radar, never straight from one to the other.

## Gathering Assist

A round radar in the middle of the screen. Straight up is the way you face, and it turns as you
turn.

- **The dot in the middle** is you.
- **The bronze outer circle** has four studs. The bigger one on top is the way you face.
- **The gold inner ring** is how far away the minimap shows nodes: 100 yards. It is always the
  same size on the screen.
- **Nodes** show as badges: a leaf for a herb, a rock for ore. Their colour shows how hard the node
  is for you, in the game's colours: red (your skill is too low), orange, yellow, green, grey (no
  more skill points). They sit on top of the minimap's own yellow dots.
- **Point at a node** to see its name, the skill it needs and how far away it is. Clicks go
  through the radar, so it never gets in the way of the game.
- **The crawling dotted line** is the shortest walk from you through every node you can gather,
  ending at the last one. Red nodes are left out. It is worked out again when a node is gathered,
  disappears or shows up, and when a clearly shorter walk turns up as you move.
- **The land** is drawn from the minimap's own pictures, so it reaches the edge of the radar.
  Each picture's corners are put exactly on its neighbours' corners, so there are no seams. In
  caves, Ironforge and the Undercity, the minimap's own ground shows instead.

| Setting | What it does |
|---|---|
| Radar size | 100% to 200%. A bigger radar shows more land around you at the same scale. Nothing is zoomed, and the gold ring stays the same size. |
| Terrain transparency | How see-through the land is. 100% shows no land at all. |

**If the game hides node names.** In Forever the game can hide what the minimap says from addons.
The radar can then still see that *something* is there, but not what it is:

- The badge is **light grey**: a leaf if only Find Herbs is on, a rock if only Find Minerals is
  on, a star if both are.
- Pointing at it shows the name if the game allows it, but no difficulty.
- Hidden nodes stay on the walk, as their difficulty is unknown.
- The dots of people in your group also have hidden names. Hidden names right next to a group
  member, or right under your own arrow, are left out.

**If no nodes show up**, stand near some herbs or ore for a few seconds and type
`/alphautils gather check`. It says how many spots the radar asked about, and how many answers
had node names, hidden names, other names or nothing at all.

How it works, and its limits:

- The game doesn't tell addons where nodes are. The addon asks the minimap which icon is at many
  spots around you, about a second for all of them, and works out where each node is from that.
  It uses only the game's own functions for this, the ones made for the gamepad's on-screen
  cursor. The real mouse is never moved. While a gamepad cursor is showing, the radar doesn't ask.
- While the radar is on, the real minimap sits inside it. The game's **Rotate Minimap** option is
  switched on while the radar is open and put back afterwards.
- Only nodes the minimap shows are found, so you must be tracking herbs or ore. Old nodes are not
  remembered.
- Node names are read in English, so the radar finds nodes only in an English game.
- The search pauses for a moment while you turn quickly.
- Questie's minimap icons are hidden while the radar is open, as they would catch your clicks in
  the middle of the screen.
- The radar closes when you open Edit Mode, and can't be opened while the map window is open.

## Points of interest

Pick them on the **Points of Interest** page.

- **From the game**: it draws them close to you. Most of these checkboxes are the same switches as
  in the minimap's tracking menu.
- **From the addon Questie**, if you have it: near and far. Close to you, these cover the game's own
  icons. Without Questie, only flight masters show far away.

Questie's lists are read while you play. Nothing from Questie is copied into this addon.

## Quest icons

With the addon **Questie**, its quest icons show on the whole map window, not just near you.

- **Point at one** to see the same text as on the zone map. Hold Shift for more.
- **Click one** to set the arrow.
- **Choose which show** in Questie's own settings. One checkbox on the **Points of Interest** page
  turns them all off.
- **Zoomed far out**, they are left out, as there would be too many.

Questie's icons on the minimap are moved out of the way while the window is open, as they would
show twice. Nothing from Questie is copied into this addon.

## Direction arrow

- **Click an icon** on the minimap or the map window to set the arrow. Clicking another icon
  replaces it. Clicking waits a moment, in case it's a double-click.
- **It goes away** when you are within about 10 yards, or when you right-click it.
- **Green** means you face the right way. Red means it's behind you.
- **Move it** in Edit Mode.
- **It hides** in dungeons and on other continents, and comes back afterwards.

The game says what icon is under the mouse, but not where it is. So the arrow points at the
spot you clicked: **click the middle of the icon**. Zooming in makes it more exact. Far-away
points of interest are always exact.

## Buff reminder

1. Type `/alphautils buffs` and tick the buffs you want. Nothing is tracked until you do.
2. A short list appears when one of them is missing.
3. Move and resize it in Edit Mode: drag it, or click it for options.

- Only buffs someone in your group can give you are listed.
- Group versions and all ranks count.
- The game hides buffs from addons in combat, so the list pauses there and catches up after.

**Your own alert sounds:** put `.ogg` or `.mp3` files in `AlphaUtilsV2\Sounds`, type `/reload`,
then add the file name on the Custom Sounds page. They play at your Master volume.

## Things to check in game

Map window:
- [ ] Dragging a corner resizes it. Dragging the border moves it. The padlock stops both.
- [ ] Its size and place are remembered after closing it, and after `/reload`.
- [ ] Closing it puts the minimap back exactly as it was, with its zoom and buttons.
- [ ] Roads and buildings line up with where you stand.
- [ ] In a cave, the cave map stays inside the window.
- [ ] Zoomed far out, the map is one stitched picture (with OpenMap), and zones line up with it.
- [ ] The zone's name is at the top. Fading works while moving and in combat.

Icons:
- [ ] Herbs and ore show in the window, in the right spots.
- [ ] They stay inside the window when you drag the map. Dragged far, they hide. Dragged back, they return.
- [ ] Places and quest icons don't flicker or disappear while you move or drag.
- [ ] Quest icons show far away. Pointing at one shows what Questie says on the zone map.
- [ ] Hovering over an icon shows its name.
- [ ] Points of interest appear and disappear with their checkboxes.

Gathering Assist:
- [ ] The button sits on the minimap's edge. Left-click turns the radar on and off, right-click
  opens the settings, dragging moves it. It hides while the map window is open.
- [ ] The radar turns with you. The land lines up with the world, with no squares or lines between
  pictures.
- [ ] The outer circle and the inner ring look smooth, not pixelly.
- [ ] Herbs show a leaf and ore a rock, in the right colour for your skill. (Light grey: see
  "If the game hides node names".)
- [ ] Pointing at a node shows its name and distance. Clicks and the camera work through the radar.
- [ ] The dotted line crawls from you through the nodes and changes when you gather one.
- [ ] `/alphautils gather check` near some nodes: what it says.
- [ ] Nodes appear about as far away as the gold ring. If they appear well outside it, or
  only well inside it, say how many yards the tooltip shows.
- [ ] Radar size and terrain transparency work. Closing the radar leaves the minimap and the Rotate
  Minimap option as they were.

Arrow:
- [ ] Clicking an icon sets it, on both maps. Following it leads to the icon.
- [ ] It goes away on arrival and on right-click, and can be moved in Edit Mode.

Everything:
- [ ] No Lua errors, also in combat.
- [ ] Left-clicks don't ping. Right-clicks do.

## If it says "out of date"

The addon is made for Interface `16001`. After a game patch, type
`/dump select(4, GetBuildInfo())` and put the new number in `AlphaUtilsV2.toc`.

## For developers

| File | Purpose |
|---|---|
| `Core.lua` | Start-up, default settings, waiting for combat to end |
| `World.lua` | Turns map positions into world positions |
| `Minimap.lua` | Minimap clicks, ping suppression, square shape |
| `LiveIcons.lua` | Puts the real minimap into the window, and back |
| `MapGround.lua` | Draws the land |
| `MinimapTiles.lua` | Which game picture covers which piece of land |
| `StitchedTiles.lua` | Which of OpenMap's pictures covers which piece of the world map |
| `MapWindow.lua` | The map window |
| `MapPins.lua` | The clickable icons on the map window |
| `PointsOfInterest.lua`, `PointsOfInterestSettings.lua` | Points of interest and their page |
| `QuestIcons.lua` | Quest icons, read from Questie while you play |
| `DirectionArrow.lua` | The arrow |
| `GatheringData.lua` | Herb and ore names, the skill each needs, and difficulty colours |
| `GatheringScan.lua` | Finds where the node icons are on the minimap |
| `GatheringRoute.lua` | The shortest walk through the nodes |
| `GatheringRadar.lua` | The Gathering Assist radar |
| `MinimapButton.lua` | The button on the minimap's edge |
| `Settings.lua` | The main settings page and the chat command |
| `BuffData.lua`, `BuffReminder.lua`, `BuffReminderSettings.lua`, `CustomSounds.lua` | Buff reminder |
| `Textures\` | Arrow, padlock, radar ring and node badge pictures, drawn for this addon |

- **Pings:** the minimap's `OnMouseUp` script is wrapped. Left clicks are not passed on to
  Blizzard's handler, which would ping. Other buttons are passed on unchanged.
- **Combat:** the minimap is normally not protected. If another addon makes it so, changes wait
  until combat ends.
- **Work done:** nothing runs while the window and the radar are closed and the arrow has no
  target. While the radar is open it asks the minimap about 30 to 90 spots each frame.
- **Asking the minimap:** each frame, `Minimap:SetUsingSoftCursor(true)`, then
  `Minimap:UpdateMouseoverAtPoint` and `C_TooltipInfo.GetMinimapMouseover` for each spot, then
  `SetUsingSoftCursor(false)`. The minimap's mouse is switched on only for that moment, so clicks
  still go through the radar.
- **Seamless land and smooth rings:** pictures are placed corner by corner with
  `SetVertexOffset`, with pixel snapping off.
- **Rotate Minimap:** the radar saves the old value in the settings while it has changed it, so it
  can be put back at the next login if the game closed meanwhile.
- **Global names:** `AlphaUtilsV2DB`, `AlphaUtilsV2SharedDB`, the chat command, and
  `GetMinimapShape` if no other addon made it.

## Credits

Drawing the minimap pictures by file number is how the addon
[OpenMap](https://github.com/openmap-world/openmap) gets its detail. The picture lists for
Kalimdor and the Eastern Kingdoms, and for the stitched world map, come from OpenMap (MIT
licence, see `Licenses\OpenMap.txt`).

No map pictures are included here. The minimap's are Blizzard's and already in the game. The
stitched world map's are Blizzard's, with parts painted by Santiago Reyes for OpenMap. They only
show if you have OpenMap.
