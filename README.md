# Archivum

By **Comitê da Tocha**. A browsable item and quest database for WoW: Forever, with an
in-game inspector page for anything you Ctrl + Shift + right-click.

## Install

Copy the `Archivum` and `Archivum_Cache` folders into your Forever client's `Interface/AddOns` directory
(not the Classic or Retail one). `Archivum_Cache` keeps what Archivum reads from the game
(vendor reputations, recipes, the dungeon journal) so later sessions skip it; Archivum loads it
only when it needs it. Then install the **forever-db** data library from
CurseForge. It is the data source and is only loaded when you first open the window.
Its download has three folders, `ForeverDB`, `ForeverDB_Full` and `ForeverDB_Locales`;
copy all three into `AddOns`. `ForeverDB` is the one that holds the data.

Not to be confused with the **ForeverDB** quest helper (a player addon), which uses the
same `ForeverDB` folder name but keeps its data to itself. If you have it, move its
`AddOns/ForeverDB` folder out before installing the library; you can't keep both under
that name. `/archivum db` says which one you have.

## Use

| Command | What it does |
| --- | --- |
| `/archivum` | open or close the window |
| `/archivum items`, `quests`, `npcs`, `zones`, `factions`, `professions`, `classes`, `trainers`, `dungeons`, `inspector` | jump to a tab |
| `/archivum inspect item 6948` | inspect by id (`item`, `quest`, `npc`, `object`, `zone`, `faction`, `set`) |
| `/archivum options` | shortcut, window key and other settings |
| `/archivum modifier ctrl shift right` | set the inspect shortcut from chat |
| `/archivum db` | explain why ForeverDB was or wasn't found, in a box you can copy |
| `/archivum selftest` | check what works on this client (links, tabs, models, transmog, mounts, pets, map, search, names), in a box you can copy |
| `/archivum selftest stress` | about 30 seconds: scrolls a hidden NPC list hard over seen and never-seen creatures, with every portrait model guarded, and reports any call that would crash the game |
| `/archivum search hogger` | search items, quests, NPCs and objects at once |
| `/archivum clearmap` | close the Archivum map window |
| `/archivum dump` | show how ForeverDB is laid out, in a box you can copy |
| `/archivum demo` | toggle a tiny built-in sample, no ForeverDB needed |
| `/archivum minimap` | hide or show the minimap button |
| `/archivum reset` | put the window back in the centre |
| `/archivum sets` | open the Item Sets tab |
| `/archivum apiprobe` | ask the client what else it knows (item sets, spells, the dungeon journal...), in a box you can copy |
| `/archivum cache` | what the local cache holds and where; `/archivum cache clear` forgets it |

`/arch` works everywhere `/archivum` does.

Use the inspect shortcut (Ctrl + Shift + right-click by default) on an item, a quest in the quest log or tracker, a unit
frame (target, focus, party, raid, boss), or an NPC or object in the 3D world. In the
world the game's own right-click (talk, loot, attack) still happens too. Nameplates are
ignored. The entry opens on its own tab (an item on Items, a quest on Quests, an NPC on
NPCs, a zone on Zones, a faction on Factions), unfolded and selected in the list; objects
open in the Inspector.

**Linking in chat.** With a chat box open, Shift-click any row or the page icon to link
that entry, or press **Link in Chat** on an Inspector page (it opens a chat box for you).
Items, quests and recipes use the game's own links. The game has no link for NPCs and
objects, so these are sent as text, `[Archivum: Hogger (NPC 448)]`. Other players with
Archivum see a link they can click to open the page; everyone else sees the text.

**3D preview.** A panel to the right of the window opens by itself when the entry on
screen has a model, and closes when it has none. It shows armor and weapons, with a
**Transmog** / **Dressing Room** toggle (the look on its own, or your character wearing
it), mounts, companions, the item a recipe makes, NPCs and quest givers. Drag to turn it,
scroll to zoom. The close button hides it for that entry only. An NPC the client has
never seen may have no model, and then the panel stays closed. You can turn the panel
off in Options.

**Search everything.** The box in the middle of the title band above the book searches zones,
dungeons, factions, item sets, items, quests, NPCs and objects at once. As you type, a list
under it shows the ten best matches: places first, then names that start with your text,
NPCs with their portrait. Click one, or pick it with the arrow keys and Enter, to open it on
its own tab; the last line opens every match, grouped by kind, in the Inspector. The
Inspector has the same search above its history; clear it to see your favorites and
history again.

**Loading.** Nothing loads at login. The first time you open the window in a session,
Archivum loads ForeverDB and builds every list and index in one pass (the status line at
the bottom shows each step); after that, pages open without waiting. What is slow to read
again (the drop, vendor and quest-giver tables, the NPC list, vendor reputations, recipes,
the dungeon journal) is kept in the `Archivum_Cache` addon and only read again when
ForeverDB, QuestieDB, Archivum, the game version or the game language changes. Then the
game is asked for any item data it doesn't have yet, which it keeps in its own cache.

**Archivum map.** An entry's Overview page opens with a small folding map of its spots;
click it for the Archivum map, a window of the addon's own: the zone's map art, with the areas you have explored, and every spot on it (an NPC's or object's spawns, the
NPCs that drop an item plus the objects it is found in and its vendors, a quest's givers,
turn-ins and objectives, or a zone's dungeon entrances), each pin the spot's own icon (an NPC's portrait, ore, herb) in a yellow rim, with a legend
and an arrow where you stand. **<** and **>** step through the zones that have spots.
Hover a spot for what it is, click to inspect it. The game's world map is left alone.
**Waypoint** sets one waypoint on the spot nearest to you, through TomTom when it is
installed, otherwise the game's own map pin and arrow. Dungeon spawns can't be shown on
an outdoor map.

**Quest text and gear.** Quest pages show the quest text (description, objectives, completion).
Item pages show the vendor sell price in their footer (the game's own tooltip compares gear
with what you wear); recipes list their reagents. With the search box empty, the Inspector
lists your favorites and what you inspected recently; zones, factions and item sets have
their own tabs.

**Zones, factions and item sets.** Zone names on pages are links. A zone page lists its
quests by level, quest givers, vendors, trainers, rares and bosses, gathering spots and
chests, quest objects and dungeon entrances. A faction page lists the quests that give
reputation with it, your standing, and how much of it you have earned (needs the Questie
database). On the Item Sets tab each set folds open on its pieces; a set's page lists its
pieces, its bonuses, which appearances you have collected, and where each piece comes from.

**Lists.** Items group by type and subtype (armour also by slot) and sort by level, name,
item level, rarity, armour, Strength, Agility, Stamina, Intellect, Spirit, DPS or sell price:
click **Sort** for the menu, right-click it to turn the order around (the arrow shows which
way). Stat and price sorts show the value on each row; items the game hasn't loaded yet go
last. The **Filters** panel drops down under its button. NPCs sort by name or level
and filter by rank, with a portrait on every row; Quests and Dungeons have **Near my level**; Professions has
**Skill-ups for me only**, and every recipe shows its skill-up colour for you (orange,
yellow, green, grey). Drop chances sit on the right of each source with a bar from green
(common) to red (very rare). Resting the pointer on any row shows a short card. Folding a
group folds everything inside it too.

**The book.** The window is an open book: a leather cover with the bronze corner filigree of
the game's Appearances window, and the game's own spellbook pages (our parchment where the
client lacks them). Each tab's list is on the left page and its entry on the right one; the
tabs are silk ribbon bookmarks hanging over the top of the pages, each with its icon. Above
the book a thin band holds the title, Search everything, the status line and the inspect
hint. The book is laid out at one size and never stretches: drag the grip in its
bottom-right corner to scale it evenly (50% to 140%). Options has a page brightness slider,
Simple UI (with a background opacity slider), an integer text size for the lists and Reset size and position. Every entry pane (Items, Quests, NPCs, Professions
and the Inspector) has the same **Link in Chat** and **Waypoint** buttons.

**Dungeon journal.** The Dungeons tab lists the 19 dungeons and 7 raids in level order.
An instance opens on a banner with where it is, its levels, the entrance (**Waypoint to
Entrance**, **Entrance on Map**) and your progress, then four pages: **Overview**,
**Bosses** (boss list with portraits, the boss's 3D model and its loot with drop
chances), **All loot** (every drop by slot) and **Quests**. **Usable by me** hides gear your
class can't use; bosses you killed this lockout are marked.

With **AtlasLoot Forever** installed (optional), bosses come in encounter order with
AtlasLoot's loot tables, display ids for the models, wings and extra tables, and
Forever's new dungeons and raids appear under **New in Forever**. The addon only reads
AtlasLoot's Dungeons and Raids module, loading it the first time the tab opens (Options >
Data turns this off). Without it, bosses are found from the NPCs ForeverDB places inside:
Boss rank, or loot of their own (green or better, 10% or more, dropped by at most three
creatures).

**Your character.** Pages show what you have done: completed quests are marked Done in
lists, chains and on quest pages; recipes say whether you know them, can learn them now,
need more skill, or need the profession; gear says when your class can't use it or you
are below its level. The Professions list marks the recipes you already know.

**Names in your language.** On a non-English client the addon also loads
`ForeverDB_Locales`, so names show in the client's language (Português, Deutsch, Español,
Français, 한국어, Русский, 中文). Search finds both the translated and the English name. It's
a large library, so the first time you open the window takes a little longer; turn it off
in Options if you prefer English names.

The logo also shows in the minimap's addon menu and as a round button on the minimap's
edge. Click either to open or close the window. Drag the button to move it around the
minimap; `/archivum minimap` hides it if you prefer the menu.

## Status: 0.16.3

0.16.3 resizes the book to match the in-game Spellbook's portrait-page proportions (with a left/centre/right-aligned title band), dims the pages by 30% by default (70% brightness) with an Options > Page brightness slider (40% to 100%, right-click to reset), adapts text and quality colours automatically between deep inks on light pages (70%-100%) and warm cream / vivid native quality colours on dark pages (40%-65%), adds an Enable Simple UI toggle with a Background opacity slider (mutually locked with Page brightness), and switches Options > Text size from percentages to integer point sizes.

Earlier (0.16.2): 0.16.2 fixes list text growing bigger on every redraw when Options > Text size isn't 100%, and applies a new text size at once, with no /reload.

Earlier (0.16.1): 0.16.1 turns the window into an open book: a leather cover with rounded corners, a gold tooled line and the bronze corner filigree of the game's Appearances window; the game's own spellbook pages, the list on the left and the entry on the right, written in ink; silk ribbon bookmarks with icons for the tabs; a thin title band with a wider Search everything box; and a corner grip that scales the whole book evenly. CHANGELOG.md has the details.

Earlier (0.16.0): 0.16.0 loads everything on the window's first open (nothing at login) and keeps what is slow to read in a new companion addon, `Archivum_Cache`, so later sessions skip it. The background preload option is gone. Items and recipes take their icons from the game client (recipes show the item they make), item sets fold open on their pieces, and Items gain sorts by armour, stats, DPS and sell price, either way round, with weapons no longer split by slot. The NPCs list and group pages show flat portraits (display ids learned from the models Archivum loads) that follow their NPC as you scroll, every right pane but Options sits on parchment, and folding a group folds what is inside it. It also fixes a game crash while scrolling the NPCs list. CHANGELOG.md has the details.

Earlier (0.15.1): 0.15.1 adds the Item Sets tab (the game's own 174 sets, with their bonuses and where each piece comes from), a Needed for page on items (the quests that ask for it, and how many), item spells and "Same appearance" on item pages, and lists each racial mount once on the city pages. CHANGELOG.md has the details.

Earlier (0.15.0): 0.15.0 renames the addon from Forever Codex to Archivum (folder, `/archivum` or `/arch`, chat links, saved settings under `ArchivumDB`), hides items, quests and NPCs players never get (Options shows them again), and keeps the window from being resized narrower than its tab row. CHANGELOG.md says how to carry old settings over.

Earlier (0.14.0): 0.14.0 adds the Classes and Trainers tabs. It also ships 0.12 and 0.13, which were not released apart: the tooltip header and Overview previews on entry pages, cross-links (recipes, trainers, dungeons, reputation), back / forward across tabs, reputation bars and faction rewards, quest states, zone levels, empty-state hints, and a background item preload (Options can turn it off). All of it passes `/archivum selftest` in game; CHANGELOG.md has the details.

Earlier (0.10.0): the Dungeons tab became a dungeon journal, with AtlasLoot Forever as an optional source.

Earlier (0.9.0): the Inspector Browse list, quest text, sell prices, the comparison with your gear, recipe reagents and the Portuguese interface, and the data status in Options (0.9.3 removed the achievements tab again).

Earlier (0.8.1):

0.8.0 is the second roadmap (data presentation, UI and UX, inside the addon's own
windows), not seen in the game yet. `/archivum selftest` now checks the map art calls (with
Elwynn Forest's tiles), zone contents, factions, item sets and recipe colours.

Earlier:

First `/archivum selftest` run in the game (0.7.0, build 71139): 80 pass. Seen working: chat
links, page tabs and window art, the 3D preview models (Transmog and Dressing Room), the
search index (60,828 names in about 0.3 s, a search in under 20 ms), the world-map calls
and map coordinates (exact match with the game's). 0.7.1 fixes what it found: Deadmines
bosses, mount and companion lookups, the transmog zoom, and NPC models (`SetCreature` only
loads creatures the client has seen; ForeverDB has no display ids to fall back on).

0.7.0 adds the Dungeons tab and your character's progress on pages. Not seen in the game
yet; `/archivum selftest` reports the progress calls and the bosses it finds in the Deadmines.

0.6.0 adds search everything, translated names, and map pins and waypoints. Not seen in
the game yet; `/archivum selftest` checks the world map calls and compares Archivum's map
coordinates with the game's where you stand.

0.5.1 adds `/archivum selftest`. Run it once in the game and paste the report back: it says which of the untested calls below work on the Forever client.

0.5.0 adds chat links, the 3D preview and Inspector page tabs. None of them has been seen in
the game yet: the chat `addon` link type, the `SetItemRef` event and every model,
transmog, mount, pet and recipe call follow the retail documentation and are guarded,
so a missing call means no link or no preview, not an error.

0.4.0 is the classic interface pass: the window uses the game's own frame art (metal
portrait frame, bottom tabs, red buttons, check boxes, search box, dark insets), the
quest and profession pages are parchment, and the Comitê da Tocha crest sits in an
item-slot square. Each Blizzard template falls back to the flat 0.3 look if the client
lacks it.

Written against the retail/Midnight API (interface 16001). Seen working in the game so
far: the window, the minimap button and the `/archivum db` diagnostics. Not yet seen in the
game with the forever-db data loaded.

`Data.lua` has been checked against the forever-db source (build 2026.11.24.46): records
are plain arrays, `qg`/`qe` are keyed by quest, drops are `{ creature, chance, ... }`
pairs with the chance out of 10000, and zones come from its `area` table, so a sub-zone
such as Northshire Valley is listed under Elwynn Forest. `/archivum dump` shows the shapes
in your copy if a later build changes them.

Also untested in the real client: `GLOBAL_MOUSE_UP`, the `questID` field on quest buttons,
and the tooltip item lookup used by the inspect hook.

## Layout

- `Data.lua` is the only file that knows ForeverDB's layout. `Data:WarmUp` is the first-open pass that builds every index.
- `Cache.lua` is the local cache (`ns.Cache`): sections stamped with the client build, language and data versions, kept in the load-on-demand `Archivum_Cache` addon (its own folder, saved variables `ArchivumCacheDB`), or in `ArchivumDB.cache` without it.
- `Questie.lua` reads the optional Questie database; `Demo.lua` is the tiny sample for `/archivum demo`; `ApiProbe.lua` is `/archivum apiprobe`.
- `UI/Browse.lua` builds the Zones, Factions and Item Sets tabs; `UI/ItemFilters.lua` is the Items tab's Filters popup.
- `UI/Widgets.lua` holds the shared widgets, including the folding list that only draws
  visible rows.
- `UI/Items.lua`, `UI/Quests.lua`, `UI/Npcs.lua`, `UI/Professions.lua`, `UI/Dungeons.lua`, `UI/Inspector.lua` are the tabs. Detail panes reuse the Inspector's page builder (`ns.Describe`) and its page tabs (`ns.PageBar`, pages per kind in `PAGES`), so every pane shows the same tabs and folding sections.
- Inspector pages split their sections into tabs (`PAGES` in `UI/Inspector.lua`, keyed by section id); Overview previews the other tabs. `ns.OpenEntry` sends a link to the entry's own tab (`TAB_FOR`), and `ns.Nav` is the back / forward history.
- `UI/EntryHeader.lua` is the pane header (icon, name, the entry's tooltip text); `UI/SectionList.lua` the group preview.
- `UI/Classes.lua` and `UI/Trainers.lua` are the 0.14 tabs (they reuse the Items tab's builder, as Professions does). Their data: `Data:ClassSpells`, `Data:ClassTrainers`.
- Faction rewards are `Data:FactionRewards` (ForeverDB, AtlasLoot, the vendor tooltip read `Data:StartRepScan`, racial mounts from the mount journal); recipe outputs and reagents `Data:RecipeIndex`; zone levels `Data:ZoneLevels`; the item preload `Data:StartPreload`.
- `Links.lua` builds chat links and turns `[Archivum: ...]` text in chat back into clickable links.
- `UI/MapPins.lua` is Show on Map (the Archivum map window, map art from `C_Map`) and Waypoint; map maths lives in `Data.lua` (`SpawnPoints`, `MapRegions`, `MapPos`). Zone, faction and item set data are `Data:ZoneContents`, `Data:FactionQuests`, `Data:ItemSets`.
- `SelfTest.lua` is `/archivum selftest`.
- `UI/Dungeons.lua` is the dungeon journal; its data (instance list, residents, bosses) is `Data:Dungeons` / `Data:DungeonDetail`, and AtlasLoot Forever's tables are read in `Data:AtlasLoot` and merged by `Data:AttachAtlasLoot`.
- `Locale.lua` holds the addon's own text in other languages (`ns.T`).
- `Progress.lua` reads what this character has done (quests, recipes, skills, usable gear).
- `UI/Preview.lua` is the 3D preview panel. Each tab tells it what it is showing (`ns.Preview:Set`).
- `Hooks.lua` is the inspect-shortcut listener; `UI/Options.lua` the Options tab; `Bindings.xml` the window key.
- `UI/MinimapButton.lua` is the minimap button (hand-written, no LibDBIcon).
- `UI/Window.lua` draws the book (cover, pages, ribbon tabs, title band, scale grip).
- `Media/Logo.tga` and `Media/Icon.tga` are the Comitê da Tocha logo as WoW textures;
  `Media/Crest.tga` is the transparent logo (no longer on the window).
- `Media/LeatherTile.tga`, `Ribbon.tga`, `CornerGuard.tga`, `GoldLineH.tga` / `GoldLineV.tga`
  and `ParchmentTile.tga` are the book's own textures; `SpellbookPageMask.tga` and
  `SpellbookPageMaskMirror.tga` hide the grey background round the game's spellbook page art.
- `Media/Parchment.tga` (aged paper with light-brown grain) and `Media/MetalGrain.tga`
  (tiled brushed-metal grain) are the 0.4.0 textures.
