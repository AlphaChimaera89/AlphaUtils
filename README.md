# AlphaUtils V2

An addon for **World of Warcraft: Forever**. It is free, and all of its code is readable in
this folder.

- **Map window.** Double-click the minimap to open a small world map. Double-click again to get
  the minimap back.
- **Live icons.** Herbs, ore and everything else you track show in the map window too.
- **Gathering Assist.** A round radar in the middle of the screen that turns with you. Point at
  herb and ore dots on it and it draws the shortest walk through them. Left-click the AlphaUtils
  button on the minimap to turn it on.
- **Skill on herb and ore tooltips.** Point at a herb or ore in the world to see the skill it
  needs and how hard it is for you.
- **Points of interest.** Innkeepers, repair vendors, trainers and more. You choose which.
- **Quest icons.** Quest givers, turn-ins and objectives from the addon Questie.
- **Direction arrow.** Click an icon and an arrow points the way there.
- **Square minimap.** Optional.
- **No accidental pings.** Left-clicking the minimap never pings. Right-click still does.
- **Buff reminder.** Shows which of your chosen buffs are missing. Click a buff to cast it, eat,
  or ask your group for it. Group members with this addon see which buffs they can give you.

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
| `/alphautils gather check` | Says in chat what Gathering Assist has seen since the radar opened. For finding problems |
| `/alphautils buffs` | Opens the Tracked Buffs list |
| `/alphautils party` | Says in chat whether party messages are going out, each group member and what they shared, and any message from a name it couldn't match to your group |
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
| Look around | Drag inside it. It comes back to you when you move, if following is on |
| Stop or start following you | Click the button with the centre mark, next to the padlock |
| Zoom | Mouse wheel |

The window opens over the minimap until you move it. After that, it opens where you left it, at
the size you gave it. Opening Edit Mode closes it. The name of the zone you are in is at the top.

- **Following.** On (a plain centre mark, the default), the map stays centred on you. Off (the
  mark has a red "no" sign through it), the map stays where you leave it: it doesn't move as you
  walk, and doesn't come back after you drag it. Your choice is remembered.
- **Mouse coordinates.** Below the window are the coordinates of the spot under the mouse, the
  same numbers the world map uses. If that spot is in another zone, its name is shown too. The
  game's own coordinates for where you stand show next to them when you have those turned on.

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
- **Nodes** are the minimap's own yellow dots for herbs and ore.
- **The crawling dotted line** is the shortest walk from you through every node on the route,
  ending at the last one. It is worked out again when a node joins or leaves the route, and when
  a clearly shorter walk turns up as you move.
- **The land** is drawn from the minimap's own pictures, so it reaches the edge of the radar.
  Each picture's corners are put exactly on its neighbours' corners, so there are no seams. In
  caves, Ironforge and the Undercity, the minimap's own ground shows instead.

**Building the route.** The game doesn't tell addons where nodes are, so you show the radar:

| To do this | Do this |
|---|---|
| Add a node to the route | Point at its dot inside the gold ring. The game's own tooltip shows its name, and the dot joins the route |
| Take a node off the route (for example, one you can't gather) | Hold Alt and click its dot. The tooltip says "Alt-click: take it off the route" |
| Put it back | Alt-click the same spot again. Just pointing at it doesn't put it back |

**While Alt is held, nothing new joins the route.** So you can hold Alt first, move the mouse
across other dots to the one you want, and Alt-click it, without picking up the dots on the way.
Let go of Alt and pointing adds dots again. A node you took off stays off, even if the mouse is
still on it when you let go.

Dots outside the gold ring can't be added. They would be dropped again straight away, as nodes
leave the route when they leave the ring.

A node also leaves the route by itself when:

- you gather it (your Herb Gathering or Mining finishes right next to it),
- you point at its spot and nothing is there any more, or
- you walk so far away that it leaves the gold ring.

The game doesn't say when someone else takes a node. It stays on the route until you point at
its empty spot or Alt-click it. Nothing is remembered after the radar closes.

**While the radar is open:**

- **Quest and town markers are switched off** on the minimap, so pointing at one can't put it on
  the route by mistake. That is every entry in the minimap's tracking menu that isn't a tracking
  spell (quest areas, points of interest, mailboxes, flight masters, vendors, trainers and so
  on), plus the game's quest arrow and quest objective markers. Find Herbs and Find Minerals stay
  on. Only what was on is switched off, and exactly that is switched back on when the radar
  closes, or at the next login if the game closed meanwhile.
- **Your group's dots and your own arrow** can't be switched off, so the radar leaves them out.
- **The game world under the radar's square doesn't react to the mouse**: no gathering cursor
  and no world tooltip there. Clicks and the camera still go through the radar. To gather, click
  the herb or ore itself outside that square, or walk up to it.
- **The mouse wheel** still zooms the camera.

| Setting | What it does |
|---|---|
| Radar size | 100% to 200%. A bigger radar shows more land around you at the same scale. Nothing is zoomed, and the gold ring stays the same size. |
| Terrain transparency | How see-through the land is. 100% shows no land at all. |

**If pointing does nothing**, point at a few herb or ore dots and type
`/alphautils gather check`. It says what you are tracking, how many nodes are on the route, how
many markers are switched off, and how many dots you pointed at, split into hidden names, node
names, your arrow or group, other things and unreadable ones.

Limits:

- While the radar is on, the real minimap sits inside it. The game's **Rotate Minimap** option is
  switched on while the radar is open and put back afterwards.
- Only nodes the minimap shows can be added, so you must be tracking herbs or ore.
- The game usually hides node names from addons, so the radar usually can't tell how hard a
  node is. The skill and colours are on the tooltip in the world instead (next section).
- Reading the mouse pauses for a moment while you turn quickly.
- Questie's minimap icons are hidden while the radar is open, as they would catch your clicks in
  the middle of the screen.
- The radar closes when you open Edit Mode, and can't be opened while the map window is open.

## Herb and ore tooltips

Point at a herb or ore in the world (not on the minimap) and its tooltip gets two extra lines:

- **The skill it needs and your skill**, in the colour of how hard it is for you: red (your skill
  is too low), orange, yellow, green, grey (no more skill points).
- **A coloured bar** of those colours, with a white mark at your skill. The numbers under it are
  the skill where orange, yellow, green and grey start.

If the game hides the node's details from addons, nothing is added.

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

**Clicking a buff on the list** (out of combat only, and not while you are moving the list).
Point at a buff first: its tooltip says what a click will do.

| Buff | What a click does |
|---|---|
| One you can cast | Casts it on yourself, at its highest rank. Weapon buffs go on your weapon |
| Well Rested | Uses your Cozy Sleeping Bag. Then click the ground to place it |
| Well Fed | Opens a small window with the food in your bags. Click one to eat it |
| One a group member with this addon can cast | Their list flashes with a soft sound so they know. Nothing is said in chat |
| One a group member without this addon could cast | Says in group chat "Can I get *buff name* buff please?" At most once a minute per buff |

Nothing goes to chat for buffs you can give yourself.

**The food window** lists food that gives Well Fed first, then all other food and drink, in case
a food was missed. It closes after you eat, and when combat starts.

**Party buffs.** Group members who also use this addon share, with hidden addon messages that
never show in chat, which buffs they can cast and which tracked buffs they are missing.

- A **Party buffs** list opens to the right of your own list, with one line per person and buff
  they need from you, by first name, for example "Arcane Intellect - Sam". Click a line to cast
  it on them.
- Your own list only gets a Party buffs section when someone else with the addon is missing a
  tracked buff that *you* can cast.
- Messages are only sent when something changes or someone joins, at most once every 2 seconds,
  and never while the game blocks addon messages (during some boss fights). They are sent after.
- Turn it off with **Share buffs with your group** on the Buff Reminder page.

**If party buffs don't work**, have each player type `/alphautils party`. It says:

- whether the addon is listening for party messages, how many it has sent, and the last problem
  if one went wrong;
- each group member, and either what they shared or "no message from them yet";
- any message from a name that matched nobody in your group.

WoW: Forever writes names as "First Surname", with no realm. Version 2.4.0 expected
"Name-Realm", so it never matched messages to group members. 2.4.2 fixes this.

**Your own alert sounds:** put `.ogg` or `.mp3` files in `AlphaUtilsV2\Sounds`, type `/reload`,
then add the file name on the Custom Sounds page. They play at your Master volume.

## Things to check in game

Map window:
- [ ] Dragging a corner resizes it. Dragging the border moves it. The padlock stops both.
- [ ] Its size and place are remembered after closing it, and after `/reload`.
- [ ] The follow button shows a plain centre mark when on, and one with a red "no" sign when off.
  Off, the map stays put as you walk and after a drag. On again, it comes back to you.
- [ ] The coordinates under the window match the world map's for the same spot. Pointing into a
  different zone adds that zone's name.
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
- [ ] Pointing at a herb or ore dot shows the game's tooltip and adds the dot to the dotted line.
- [ ] Clicks and the camera work through the radar. The mouse wheel zooms the camera.
- [ ] Alt-click on a dot on the route takes it off (the tooltip says so first). Alt-click again
  puts it back. Without Alt, clicks still go through.
- [ ] Holding Alt and moving across dots adds none of them. Letting go of Alt over a dot adds it,
  unless it was taken off with Alt-click.
- [ ] Dots outside the gold ring (at a radar size over 100%) are never added.
- [ ] Gathering a node takes it off the line. Pointing at a spot whose node is gone does too.
- [ ] Quest markers, the quest arrow and town icons disappear from the minimap while the radar is
  open, and come back exactly as they were when it closes. Find Herbs or Find Minerals stays on.
- [ ] Your group's dots are never added to the route.
- [ ] `/alphautils gather check` after pointing at some dots: what it says.
- [ ] Radar size and terrain transparency work. Closing the radar leaves the minimap and the Rotate
  Minimap option as they were.

Herb and ore tooltips:
- [ ] Pointing at a herb or ore in the world adds the skill line and the coloured bar, with the
  white mark at your skill.

Buff reminder:
- [ ] Clicking a buff you can cast casts it on you (a weapon buff on your weapon).
- [ ] Clicking Well Rested uses the sleeping bag, and the next click on the ground places it.
- [ ] Clicking Well Fed opens the food window. Food that gives Well Fed is listed first. Clicking
  one eats it and closes the window.
- [ ] In a group with someone without the addon who can give a buff you are missing: clicking it
  says "Can I get ... buff please?" in group chat, once a minute at most.
- [ ] Two players with the addon (both on 2.4.2): the Party buffs list shows on the right with
  "Buff - First name". Clicking casts on them. Clicking your own missing buff flashes their line
  with a sound, and nothing goes to chat.
- [ ] `/alphautils party` on both sides: "Listening for messages: yes", some messages sent, the
  other player "uses AlphaUtils V2" with what they can cast, and no "Heard from ..." line.
- [ ] A Paladin's `/alphautils party` says "You can cast:" with `bm` for Blessing of Might.
- [ ] In combat, clicking the list does nothing and the world behind it still takes clicks.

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
| `GatheringData.lua` | Herb and ore names, object numbers, the skill each needs, and difficulty colours |
| `GatheringNodes.lua` | The nodes on the route, and the spots taken off with Alt-click |
| `GatheringRoute.lua` | The shortest walk through the nodes |
| `GatheringMarkers.lua` | Switches quest and town markers off while the radar is open, and back on |
| `GatheringRadar.lua` | The Gathering Assist radar |
| `GatheringTooltip.lua` | The skill lines on herb and ore tooltips in the world |
| `MinimapButton.lua` | The button on the minimap's edge |
| `Settings.lua` | The main settings page and the chat command |
| `BuffData.lua`, `BuffReminder.lua`, `BuffReminderSettings.lua`, `CustomSounds.lua` | Buff reminder |
| `BuffFood.lua` | The food window |
| `BuffParty.lua` | Party buffs: the hidden addon messages between group members |
| `Textures\` | Arrow, padlock, follow button and radar ring pictures, drawn for this addon |

- **Pings:** the minimap's `OnMouseUp` script is wrapped. Left clicks are not passed on to
  Blizzard's handler, which would ping. Other buttons are passed on unchanged.
- **Combat:** the minimap is normally not protected. If another addon makes it so, changes wait
  until combat ends.
- **Work done:** nothing runs while the window and the radar are closed and the arrow has no
  target. The buff reminder has no OnUpdate loop; party messages are sent only on changes.
- **Pointing on the radar:** the minimap gets `SetMouseMotionEnabled(true)` with clicks off, so
  the game shows its own tooltip but clicks and the camera pass through. Only while Alt is held
  (`MODIFIER_STATE_CHANGED`) does it take left clicks. What is under the mouse is read with
  `C_TooltipInfo.GetMinimapMouseover`; the real mouse is never moved.
- **Buff clicks:** each line is an `InsecureActionButtonTemplate` button (attributes `type`,
  `spell`, `item`, `toy`, `unit`). It only casts when you click it and does nothing in combat.
  The lines turn their mouse off in combat and in move mode.
- **Party messages:** prefix `AlphaUtilsV2`, sent to the group channel with
  `C_ChatInfo.SendAddonMessage`. `S1;<can cast>;<missing>[;R]` is your state, `N1;<buff>` is a
  nudge. Nothing is sent while `C_ChatInfo.InChatMessagingLockdown()` is true. Messages from
  anyone outside your group are ignored.
- **Markers:** switched off with `C_Minimap.SetTracking` and the `questPOI` setting. What was
  changed is kept in the saved settings until it has been put back.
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
