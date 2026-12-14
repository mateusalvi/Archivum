# Archivum changelog

## 0.16.6

**Quest chains, abilities, talents, collections, and map polish**
- **Spell descriptions & object focus**: added automatic UI refresh when spell data finishes streaming (`SPELL_DATA_LOAD_RESULT`), `seff` triggered-spell description fallback, wrapped ability descriptions on **Classes**, and crafting **Focus** lines (`Anvil`, `Forge`, `Loom`, etc.) on object pages (`sfobj` / `gofocus` / `sfocus`)
- **NPC & Boss abilities**: reads ForeverDB's `nspell` to show clickable **ABILITIES** with tooltips on NPC pages and directly under boss loot on **Dungeons & Raids** boss cards
- **Class talents**: added a **Talents** section per specialization tree under each class on the **Classes** tab (`ttab` + `talent`), sorted by tier/column with known rank tracking, full rank lists, and clickable spell cross-links
- **Companions, toys & collections**: added **COMPANION** info on pet items (`bpitem` / `bpet` / `petstats`), collected/not-collected header badges (`Collected` / `Not collected`) for mounts, pets, and toys, and an **Uncollected mounts, pets & toys** filter checkbox in **Items > Filters**
- **Ordered quest chains & cleaner `/selftest`**: merged `qsrc` object starters into quest pages, upgraded **CHAIN** into an ordered step-by-step sequence with live quest states, expanded `DNT` developer-name filtering across lists and **Classes**, completed missing faction names in `Questie.lua`, and fixed deterministic `Pinto Bridle` (`2414`) racial mount matching
- **Map window upgrades**: added `<` / `>` multi-zone switching directly in the Overview map strip, interactive role filter chips (`Drops it`, `Sells it`, `Starts the quest`, etc.) in the full map window legend, and sub-zone labels (`zsub`) on pin tooltips
- **Localization**: updated `ptBR` translations in `Locale.lua` for all new features and UI elements

## 0.16.5

**Dungeons & Raids, Disenchanting, Containers, and Book Art**
- **Disenchanting & Containers**: added **Disenchants Into** (`idis`) on gear and **Contains** / **Inside Containers** (`contains` / `containers`) for clams, lockboxes, coin bags, and gift boxes, plus updated **Raids** and custom item set support
- **Dungeons & Raids**: uses dungeon/raid loading screens as primary banner art (falling back to Encounter Journal art and boss portraits), doubled fade-blended thumbnails with tighter row margins, enlarged expand (`+`) buttons on the left, and vertically centered instance titles
- **Book & Ribbon art**: replaced header text with painted **Archivum** logo art (`Title.tga`) featuring a pulsing warm glow and a masked 45° light sweep; upgraded tab ribbons (`Ribbon.tga`, `RibbonTrim.tga`) with hand-painted cloth drapery folds, beveled V-notch hems, carved brown side trim with page cast shadow, lowered hang length, uniform normalized tab widths, and removed redundant tab tooltips
- Excluded `.xcf` and `*_Old.tga` work files from `release.bat` packages

## 0.16.4

**ForeverDB integrations & cleaner lists**
- Expanded **ForeverDB (`2026.12.08.130`)** integrations across Inspector pages: instant buy/sell prices (`iprice`) and limited-stock vendor quantities (`vlim`), all **545** item sets (`iset`), missing faction names, sides, descriptions, turn-in items, kill-rep, and quest reputation (`rfac`, `rfaci`, `qrep`, `repitem`, `kovrep`, `repkill`), NPC creature types, services, world events, and trainer spell costs (`ctype`, `nsvc`, `nevent`, `gevent`, `trainer`, `tspell`), object lockpicking requirements (`oskill`, `lockpicking`, `golock`, `chestLock`), weekly/removed/replaced quest badges (`qwk`, `qgone`, `qreplaced`), and Toy tags (`toy`)
- Expanded developer/test entry filtering (`TEST`, `Test `, `ZZZ`, `[TEST]`, `(PH)`) and wired it across **Item Sets**, **Factions**, **Professions**, **Trainers**, and **Search** (in addition to Items, Quests, and NPCs)

## 0.16.3

**The book, readability and options**
- Resized the book to match the game's own Spellbook proportions (`1250 x 748`, equal portrait pages instead of wide landscape ones), trimming the excess blank width on list panes while keeping both sides proportional, and aligned the title band (title left, Search everything centred, inspect hint right); window scale range is now `50%` to `200%`
- The book's pages are 40% darker by default (60% brightness), with a new **Options > Page brightness** slider (40% to 100% in 5% steps; mouse wheel nudges it, right-click resets to 60%)
- Adaptive page text contrast: on lighter pages (70% to 100%), text uses deeper perceptual-luminance inks (deep forest green, royal navy, imperial plum, crimson and espresso body ink, with a warm sepia selection wash instead of bright yellow); on darker pages (40% to 65%), text switches live to warm vellum cream, gold headers and Blizzard's vivid native item-quality colours
- **Options > Enable Simple UI** (off by default): swaps the book cover, corners, pages and silk ribbons for the game's dark tooltip panel and compact dark tabs without changing panel sizes or layout, paired with a **Background opacity** slider (20% to 100%, 95% default; locked when Simple UI is off, and locks Page brightness when Simple UI is on)
- **Options > Text size** now defaults to `12` and steps by integer font point sizes (`8` to `16`) across lists, Options, and top ribbon tabs, migrating any saved percentage setting automatically
- Reorganized the **Options** tab around player-facing groups (**Appearance**, **Window & Navigation**, **Shortcuts**, **Gameplay & Lists**, **Integrations & Data**) and added a toggle for **Pause background work in combat**
- Added a **Bind** filter (`All`, `BoE`, `BoP`, `Quest`) in **Items > Filters**, a `"..."` pending indicator when item stats are still loading, and a **FISHING** section on Zone pages in the Inspector

## 0.16.2

**Fixes**
- Text size (Options) other than 100% made list text grow bigger every time a list was redrawn (scrolling, changing tabs), until rows were unreadable. Lists now keep the size you chose
- Text size applies at once to every list, no /reload needed

## 0.16.1

**The book**
- The window is an open book: a leather cover with rounded corners (5 px) and a gold tooled line (softly blurred, its strength wavering along it), and two pages meeting at the spine. Every tab's list fills the left page and its entry the right one, both the same width
- The pages are the game's own spellbook pages where the client has them, drawn whole with their decorated border; only the solid dark grey background round the art is hidden. They are scaled to the page's height and drawn 10% narrower across. Elsewhere the pages are our parchment, shaded where they curve into the spine
- The cover's corners carry the bronze filigree of the game's Collections window (Appearances), flush with the window's corners, where the client has it; elsewhere brass corner guards
- The tabs are silk ribbon bookmarks hanging over the top of the pages, each in its own colour, with its icon and name; the open tab's ribbon hangs longer. Where the names don't all fit (a long language), only the open tab's name shows and the rest show their icons
- A thin title band above the book holds the title on the left, a wider Search everything box in the middle, the status line between them, the inspect hint to its right and the close button in the corner. The crest is gone
- One size: the book is laid out once (1464 x 688 at 100%), so nothing in it stretches. Drag the grip in the bottom-right corner to scale it evenly from 50% to 140%, never bigger than the screen (the percentage shows while you hover or drag it); its top-left corner stays put. Options > Reset size and position puts it back at 100%, centred
- Lists, their search and filter lines and the Options tab write in ink on the page; dark popups (Filters, tooltips) keep their light text
- A group's list on the right page (e.g. Items > Armor > Cosmetic) sits on the same faint sheet as the entry tabs, in ink, instead of the dark panel
- New textures: LeatherTile (seamless cover leather), Ribbon (white silk, tinted per tab), CornerGuard, GoldLineH and GoldLineV (the gold line), and SpellbookPageMask and SpellbookPageMaskMirror (hide the spellbook art's background)
- `/archivum selftest` reports which page art and corner filigree the client has

## 0.16.0

**Loading and the local cache**
- Nothing loads at login any more. The first time the window opens in a session, Archivum loads ForeverDB and builds every index it needs in one pass (sources, quests, items, NPCs, search, dungeons, recipes, faction rewards), with the step shown in the window's status line
- New companion addon **Archivum_Cache** (load on demand, its own saved variables) keeps what is slow to read again: the drop, vendor and quest-giver tables, the NPC list, vendor items' reputation lines, recipe outputs and reagents, the dungeon journal and learned NPC display ids. Later sessions read it back instead of rebuilding. A new client build or game language starts it over; a new ForeverDB, QuestieDB, Archivum or names setting rebuilds only what depends on it. Install the `Archivum_Cache` folder next to `Archivum`; without it the cache goes in Archivum's own settings. The old vendor reputation read is moved over once
- The other indexes rebuild faster than they would load from disk, so they aren't kept
- Options: "Load every item's data in the background" is gone. The game is asked for items it doesn't have yet once the warm-up finishes; the game keeps them in its own cache, so later sessions skip them
- The recipe index (what an item makes and is used in) is built at once from the cache after the first full read
- The status line says why there's no data (e.g. ForeverDB disabled) instead of only "See the Options tab"
- `/archivum cache`: what the cache holds and where; `/archivum cache clear` forgets it. The selftest lists it too

**Search**
- Search everything in the title bar, beside the crest: as you type, a list under the box previews the ten best matches of every kind (zones, dungeons, factions and sets first, then names that start with your text; the same name once; NPCs with their portrait). Click one, or use the arrow keys and Enter, to open it on its own tab; "See all" opens the full grouped search in the Inspector

**Pages**
- An entry's Overview opens with its map: a folding strip at the top of the page that scrolls with the sections under the same scroll bar, with the zone holding most of its spots (the one you are in first), every spot as its own icon (an NPC's portrait once Archivum has seen it, the mining icon on ore, the herb's icon on herbs, a box on other objects) in a bright yellow rim, and you. Hover a pin for what it is and its role (drops it, sells it, starts the quest); the map window's legend lists the roles. Maps (here and in the map window) show the areas you have explored, as the game's world map does, and fill in as you explore. Click a pin to open it; click the map for the Archivum map window. Shown for NPCs, objects, items, quests and zones that have a spot on an outdoor map; folded or open is remembered. It replaces the Show on Map button (Waypoint and Link in Chat stay)
- "New in WoW Forever" under the name of entries that only WoW Forever's own sources list (QuestieDB Forever, AllTheThings) and none of the vanilla databases (VMaNGOS, cMaNGOS, pfQuest): Dalaran's and Northrend's people, new rares and nodes, Forever's own quests and gear. "Data pending" is added when nothing is known yet about where to find it (no spawn, no source, nobody starting the quest), as is the case for every new NPC so far. Also on the Inspector's card

**Lists**
- Every tab's list is the same width, so the page beside it no longer jumps when you switch tabs (Zones, Factions, Item Sets, Dungeons and the Inspector were narrower)
- Folding a group folds every group inside it too, so it reopens on its first level only
- Spells show their own icon instead of a book, and dungeon rows the skull instead of a question mark

**Items**
- Weapons are no longer split into slot groups under their type (Two-Handed Swords showed "One-Hand" and "Other" because ForeverDB gives some weapons a wrong or missing slot); the type already says it. Armour keeps its slot groups
- New sorts by Armour, Strength, Agility, Stamina, Intellect, Spirit, DPS and sell price, read from the game client; the value shows at the right of each row, and items the game hasn't loaded yet go last until it has. The Sort button opens a menu; right-click turns the order around (an arrow on the button shows which way it runs; a new sort starts in its own direction)
- The Filters panel drops down from under its button, always in the same place
- Icons come from the game client first: ForeverDB's icon file id can name an icon this client doesn't have, which drew nothing (Crusty Cuffs). Items neither knows show a question mark
- Item Sets: each set folds open on its pieces (with their slot). Clicking a set opens its page and folds it; clicking a piece shows the item's page in the same pane. Sets keep their star

**NPC portraits**
- The NPCs list and section pages (a whole group shown on the right) show flat portraits, like the target frame's. ForeverDB has no display ids, so Archivum learns them: every NPC model it loads (list rows, entry headers, the Inspector) and every journal boss gives its display id, kept in the local cache for the client build. A row whose NPC isn't learned yet shows its model held still on its first frame, and turns flat once the model has loaded. Entry pages, headers and the Inspector keep animated portraits
- Smooth scrolling: a portrait follows its NPC from row to row instead of being redrawn for every row the list reuses, so scrolling one line draws one new portrait and scrolling back draws none. New ones wait until the list stops, then draw a few a frame; a portrait makes a 3D model only if its NPC has no display id yet

**Professions and dungeons**
- Recipes show the icon of the item they make, as the game's trade-skill window does (many trade spells' own icons are placeholders on Forever: a blue square, or the WoW logo); enchants keep their spell icon. On the Professions list, its header, Inspector recipe rows and group previews
- Dungeons: ready for the game's dungeon journal (`EJ_*`): instances without art would take it from there, and bosses without a portrait their journal icon instead of the skull. Forever's client ships an empty journal for now (the selftest says so), so nothing changes in game yet. An empty journal is never kept; it is read at most once a session, never while its window is open, and its selected tier is put back

**Look**
- Every right pane sits on the parchment, with or without a selection: Items, Classes, Trainers, NPCs, Zones, Factions, Item Sets and the Inspector, as Quests, Professions and Dungeons already did. Options keeps its dark panel
- New parchment: a seamless tile of softly crumpled paper, repeated at its own size instead of one picture stretched over the pane, so it stays sharp at any window size. The darker aged edges are drawn as smooth gradients

**Fixes**
- Fixed a game crash while scrolling the NPCs list: a portrait asked its 3D model to zoom before the creature had loaded. Zoom and freeze now wait until the model has loaded
- A dungeon journal that answers in an unexpected shape no longer blanks the Dungeons list (rows after the fourth showed only empty tiles); a failed read now just means no journal art that session

**Selftest**
- `/archivum selftest stress`: about 30 seconds of fast scrolling on a hidden NPC list (hundreds of NPCs, seen and never seen, with jumps and pauses). Every portrait model is guarded while it runs, so a zoom or freeze before the creature has loaded is blocked and reported instead of crashing the game; it also checks that each row keeps its own NPC and that nothing draws while the list moves. The normal selftest runs a short version on NPCs already drawn flat
- New checks for the flat portraits (display ids read back from models, `SetPortraitTextureFromCreatureDisplayID`), the warm-up and the cache

## 0.15.1
- New Item Sets tab: the game's own 174 sets (from the client's loot journal, so new sets show up with Forever's patches), grouped by armour (cloth, leather, mail, plate, other), highest item level first. A set's page lists each piece with its slot and whether you have its look, the set bonuses from the pieces' tooltip, and where every piece comes from. Item pages link their set again
- Item pages: the spell an item casts (potions, trinkets, devices) as a link, and the other items that share its look ("Same appearance"). Spells that are neither recipes nor class abilities open in the Inspector with their description
- Faction rewards: racial mounts are listed once each, and only those the race's own mount vendor sells. ForeverDB also lists two test NPCs ("World Mount Vendor", "World Horse Vendor") that sell every mount, including old copies with the same name, and the PvP officers' war mounts, which made the city pages show duplicates and wrong mounts
- Item pages have a **Needed for** tab: the quests that ask for the item, with how many ("x8"; "3 / 8" while the quest is in your log), lowest quest level first, and quests that need it to be taken or handed in. The amount comes from the game for quests in your log, else from the objective text (neither ForeverDB nor QuestieDB stores it), so a few quests show no amount. The page tabs shrink to share a narrow pane
- Item pages ask the game to load an item that isn't cached, so its spell shows on the next look
- The Item Sets tab has an icon (Thunderfury's)
- `/archivum apiprobe`: asks the client what else it knows (item sets, items sharing an appearance, item spells, stats, sell prices, spell and faction descriptions, quest titles, the dungeon journal) on a few known ids, and shows the answers in a copyable box

## 0.15.0
- Forever Codex is now **Archivum**. The addon folder is `Archivum`, the chat command `/archivum` (or `/arch`), chat links read `[Archivum: ...]` and the key binding sits under Archivum. Settings are saved under the new name, so they start fresh: to keep them, copy `WTF\Account\<account>\SavedVariables\ForeverCodex.lua` to `Archivum.lua` and rename `ForeverCodexDB` inside it to `ArchivumDB`. Entries below this one keep the old name
- Items, quests and NPCs players never get are hidden from the lists and search: ones that neither QuestieDB (Forever) nor AllTheThings lists (read from ForeverDB_Full's per-source marks: OLDRecruit's Belt, Martin Fury, <UNUSED> quests, [UNUSED] NPCs), plus names with developer tags (<NYI>, <TXT>, (TEST), [PH], "Monster -" weapons, GM waypoints). About 3,200 named items, 190 quests and 330 NPCs. Options > "Show unnamed, unused and developer-only entries" shows them again. Inspector pages and links still open them
- The window can no longer be resized narrower than its tab row: once the tabs are at their shortest, the minimum width stops there (and a saved size that's too narrow grows to fit), so no tab slides under Options

## 0.14.0
- New Classes tab: every class's own abilities, class > talent tree > ability, lowest level first, your class on top and open ("My class only" hides the rest). Only real class abilities: the spells on each class's three tree skill lines, so mounts, languages, weapon skills and pet spells stay out. An ability's page has its tooltip, every rank (level, Known when you have it) and the class trainers who teach it. Each class also lists its trainers by zone, with the level they teach up to
- New Trainers tab: class trainers (by class, then zone, with their level cap), profession trainers (by profession, then zone) and weapon masters (with the weapons they teach). A trainer's page is its NPC page; class trainers list their class's abilities up to their level on Sells & teaches
- Spell links open on their tab: recipes on Professions, class abilities on Classes
- Item preload: 15 seconds after login the game is asked for every item ForeverDB lists, 100 a second in the background (paused in combat; items the game already has are skipped), so names, icons, tooltips, sell prices and the vendor reputation read are there when a page opens. The game keeps what it loads, so only the first run takes a few minutes. When it finishes, faction rewards and the vendor read run again. Options > "Load every item's data in the background" turns it off; its tooltip shows the progress
- Vendor mounts are named from the mount journal (no item data needed), so racial mounts reach the faction rewards even before the items load
- Racial mounts are faction rewards: the main cities' pages list their mounts at Exalted, marked "other races" (vendors sell them to another race only at Exalted; the items' own tooltips don't say so, so they are matched by kind: horses Stormwind, rams Ironforge, mechanostriders Gnomeregan Exiles, sabers Darnassus, wolves Orgrimmar, raptors Darkspear Trolls, kodos Thunder Bluff, skeletal horses Undercity)
- Vendor reputation read: pages fill in as it goes (no need to wait for the whole read), twice as many items per frame, and a reputation whose faction the character hasn't met yet is kept by name and matched later (the old saved read starts over once)
- `/codex selftest`: a 0.14.0 section (abilities per class and tree, Fireball's class and ranks, the level-learned API, class trainers and a trainer's ability list, spell routing, weapon masters), and the 0.13.0 section now reads the mounts' tooltips (the reputation line, who sells them, whether they made the rewards) and lists reputation names it couldn't match to a faction

## 0.13.0
- Faction rewards include vendor items: every item a vendor sells is read once in the background for its "Requires <faction> - <standing>" tooltip line (a few per frame, paused in combat), and the answers are saved, so later sessions only read what is new. A faction page shows the progress while it reads
- Reputation bars like the character pane's, coloured by standing (red for hated to green for exalted): on every row of the Factions list and at the top of a faction's page, with your points in the standing. Reward rows show the standing they need in its colour, with a check when yours is high enough. The bars update when your reputation changes
- Quest states: the Quests list marks quests in your log (the gossip "active" icon), and greys out quests whose previous quest you haven't done. Quest pages say Completed, In your quest log, Available, Above your level or Needs the quest before it; quest rows on other pages say Done or Active. Accepting, abandoning or turning in a quest updates the list in place
- Empty lists and pages say why: no match for the search (with a hint to Search everything), the Filters or a check box hiding everything, a page with nothing known, an empty group
- Zone levels: the Zones list and zone pages show each zone's level range, worked out from its quests (or its NPCs where it has few quests), since the game has none for Forever's maps
- Portuguese (Brazil) for the new section titles, footers, quest states, hints and buttons
- `/codex selftest`: a 0.13.0 section (reputation line parsing, the vendor read, your reputation and its bar, standing colours, quest states, the empty hint), zone levels from the new source, the recipe row check waits for the recipe's item, and a new Data gaps section counting what ForeverDB is missing (items without a name or icon, quests without a zone or giver, NPCs and objects without a spawn position, NPCs without a level, zones and dungeons without levels, factions without a name), with sample ids

## 0.12.0
- Entry header: the Items, Professions, Quests, NPCs, Zones and Factions panes show a 64px icon (portrait for NPCs) with the name, and beside it the entry's own tooltip text line by line in the tooltip's colours. Long tooltips flow into two columns. A short "you" note sits top right (in your bags, Completed, your standing)
- Overview previews every other page: each of its sections with its first 3 rows and a "See all (n)" row that opens that page
- Item pages drop the Details block (the header shows it). Item ID, item level and the sell price move to a grey footer next to the buttons; other kinds put their ID there too. The Inspector keeps its Details
- Item pages no longer have "Compared with yours": the game's own tooltip compares items with what you wear
- Recipe headers and list rows ask the game for the item a recipe makes, so its tooltip text fills in once that item loads
- Cross-links: items list the recipes that make them (Crafted with, on Sources) and the recipes they go into (new Used in page). Recipes list what they create and the recipe items that teach them. Profession trainers list their profession's trainer recipes (Sells & teaches page). Zone dungeon entrances and NPCs inside an instance link to the Dungeons tab. What recipes make and need is read from the game the first time a page asks
- Reputation: faction pages get a Rewards page with the items the reputation unlocks (and the standing each needs) and the quartermasters who sell them. Items that need a reputation link their faction; quartermasters link the faction whose rewards they sell. Read from ForeverDB's item requirements, plus AtlasLoot Forever's faction tables when it is installed
- Links inside a page open on the entry's own tab (an item on Items, a recipe on Professions, a dungeon on Dungeons) instead of the Inspector; objects still open in the Inspector
- Back and forward buttons (< >) on every tab's pane step through the entries you opened, across tabs
- `/codex selftest` has a 0.12.0 section: header text per kind, the header layout and two-column mode, item details moving to the footer, the Overview previews and "See all", recipe and dungeon routing, zone dungeon links, trainer recipes, the back / forward history and the recipe index

## 0.11.0
- The inspect shortcut opens the entry on its own tab: an item from your bags on Items, a quest on Quests, an NPC on NPCs, a zone (world map, minimap) on Zones. Its list unfolds to it, selects it and scrolls it into view. Objects in the world, and anything the data doesn't know, still open in the Inspector
- Section preview: click a group in the Items, Professions, Quests, NPCs, Zones or Factions list and the right pane lists everything under it, sub-groups as headers. Each row has a bag-slot-sized icon (NPC portraits for NPCs) and the text of the entry's own tooltip on two lines, coloured as the game colours it: name and required level, then the rest of the tooltip with the bind type on the right. Items get a light wash of their rarity colour. Click a row to open it, Shift-click to link it, hover for the full tooltip. The Dungeons tab and the Inspector stay as they were
- Lists: the gold rim marks only the open groups on the path of your last click, so a group opened earlier no longer stays lit
- Factions the character has not met yet show their names instead of "Faction 54"
- `/codex selftest` has a 0.11.0 section: faction names, the rim following the last click, a list unfolding to an entry, which tab the shortcut picks for each kind, the section list layout and which tabs have it, how tooltips are read, and sample row text for an item, recipe, NPC, quest and zone

## 0.10.8
- The inspect shortcut finds more: quest log and tracker entries, gossip quests, bag, bank and equipment slots, reputation rows, anything whose tooltip names an item, quest, NPC or object, and item, quest and unit links in chat. On the bare parts of a vendor's, trainer's, flight master's or banker's window (or a gossip window) it opens that NPC, and on the quest window, its quest. On the world map it opens the zone under the cursor; on the minimap zone text, the zone you are in
- Dungeons: Scarlet Monastery is one folding card with its four wings under it (+/− to open or close; it remembers). With AtlasLoot Forever, Dire Maul (East, West, North) and Blackrock Spire (Lower, Upper) fold the same way. A search opens the cards it matches, and a folded card lights up while one of its wings is open
- New tabs: Zones (by continent, capital cities apart) and Factions (grouped like the reputation panel, with your standing). Each has a search box and the same pages as the Inspector. The tab row narrows its tabs evenly when the window is too small for all of them
- Favorites: a star before every entry in the Items, Quests, NPCs, Zones, Factions and Inspector lists. A starred entry moves to the top of its list (starred ones alphabetically) and goes back to its place when unstarred. The Inspector lists every favorite under Favorites, above Recently inspected; they stay across sessions and Clear history. Zones and factions moved from the Inspector's list to their own tabs; item sets are found with Search everything and on their items' pages
- Every window tab has a small icon before its name, and the tabs are a little larger
- Search everything (Inspector) also finds dungeons and raids; picking one opens it in the journal
- Game tooltips of items, NPCs and objects the Codex knows get a grey "Ctrl + Shift + right-click: open in Forever Codex" line. Turn it off with Options > Hint on game tooltips
- `/codex selftest` reports the dungeon wings, whether the tabs had to narrow, the 0.10.8 shortcut pieces, the favorite star art, and what the data holds for upcoming features

## 0.10.7b
- Modern look: the window uses retail's newer art where the client has it: the red buttons, the thin minimal scroll bars, and the Auction House category buttons for list groups (gold text on top-level groups, white on lower levels, a gold rim on an open group). The classic art stays as the fallback
- Native art is drawn at its own proportions: nothing is stretched or squashed any more (crisp corners on buttons and list groups, dungeon thumbnails cropped to fit). The gold rim and hover glow sit exactly on each list group, lower levels included
- Page tabs (Inspector, Items, Quests, NPCs, Professions and the dungeon journal) stand on a framed sheet that holds the page: a darker leaf on parchment panes, the game's inset on dark ones
- Dungeons: with AtlasLoot Forever, Scarlet Monastery is four dungeons (Graveyard, Library, Armory, Cathedral), each with its own bosses, loot and levels; their cards show the wing first
- Inspector: a Clear history button above the history list
- The Filters popup is solid; the page behind no longer shows through it
- Options: the version line sits inside the left panel
- `/codex selftest` reports which pieces of modern art loaded, what each atlas declares, and the size a list group is drawn at; an item the client has not loaded yet is no longer a warning

## 0.10.3
- List groups use the classic Auction House filter buttons when the client has them: a flat 20px bar, with the gold tab glow on hover and kept lit on an open group. The newer Auction House art stays as the fallback (`/codex selftest`: "Classic filter button art")

## 0.10.2
- Dungeon journal redrawn in the addon's own style, as designed: instance cards on the left (journal art thumbnail, zone and levels, your lockout) with Dungeons / Raids / Near my level chips; the page is parchment, with the banner, boss cards with framed portraits, the boss's model on its own stage, and loot two lines a row (icon, name, slot, drop chance and bar)
- Lists: second and third level groups use the same button art as the top level (their own art did not stretch and showed as a thin strip)
- Options fits the window again: Display and Data moved up, Unfold everything sits beside Reset size and position (its note is now its tooltip), and the version line moved under Data status
- Loot without an icon in the data takes the game's icon, or a question mark

## 0.10.1
- Lists look like the Auction House: every group is a category button in the game's own art (gold for the top level, white below, indented by level), an open group gets the gold rim, and entries use the results-list glow and selection
- Classic scroll bars on every list: arrow buttons, the round knob and a dark groove
- Filters popup in the game's own controls: its check boxes and level boxes are the game's, and Rarity is a set of check boxes named in each quality's colour
- Where the client lacks a piece of art the addon keeps its own look; `/codex selftest` lists which pieces loaded (Window art section)

## 0.10.0
- The Dungeons tab is now a dungeon journal. Each instance opens on a banner (with the game's journal art when the client has it) showing where it is, its levels, the entrance and your progress, then four page tabs: Overview, Bosses, All loot and Quests
- Bosses page: the boss list with portraits, the chosen boss's 3D model (drag to turn, wheel to zoom) and its loot with drop chances. "Usable by me" hides gear your class can't use, on Bosses and All loot
- All loot: every drop of the instance once, grouped by slot, with the boss that drops it
- Your lockout: bosses you have killed this lockout are marked, and Overview shows when the instance resets
- With AtlasLoot Forever installed (optional), bosses come in encounter order with AtlasLoot's loot tables, models that always load, wings (Scarlet Monastery, Dire Maul, Blackrock Spire) and extra tables (trash, sets, quest rewards); its "Forever" drops get their own heading. Forever's new dungeons and raids (Hall of Thanes, The Drowned City, Krol'dok Stronghold and more) are listed under New in Forever. Without AtlasLoot the tab works as before, with bosses found from ForeverDB
- Options > Data: "Use AtlasLoot Forever for dungeon bosses and loot", and its status under Data status

## 0.9.4
- NPC portraits, like the target frame's: on NPC pages (Inspector, NPCs tab, trainers in Professions) and as small portraits on every NPC row. Your target, mouseover or focus uses the game's own portrait; a creature the client has never seen keeps a plain head icon. Options can turn them off
- Entries the data has no name for ("Item 239217") are hidden from the Items and Professions lists; Options > Data > "Show entries with no name or data" brings them back
- Options fixed: Text size has its own row under Scale, and the data status moved to the left panel, so nothing runs past the window any more

## 0.9.3
- Removed the Comitee Achievements tab and achievement pages: the game's own Legacy system now covers the same ground

## 0.9.2
- Achievements summary fixed: the category list scrolls (mouse wheel) instead of running past the window, the recent cards are shorter and the progress bars sit in three columns, so everything fits
- Internal achievements are gone: counters, hidden and tracking entries, "[DNT]" / "<Hidden>" names and the "Do Not Display" category
- Same-name categories (two "Player vs. Player") merge into one, and same-name variants of an achievement show once (completed if any variant is)
- Points come from the game; when it has none, the header shows how many you have earned instead

## 0.9.1
- Comitee Achievements rebuilt in the style of the game's achievement window: wooden category buttons (sub-categories open under the chosen one), big parchment cards with a framed icon, title, description and the points shield with the date, greyed when not earned. A Summary page shows the three newest and green progress bars per category. Click a card for its full page in the Inspector
- The tab borrows the game's own achievement-window art; any piece the client lacks falls back to the addon's own (`/codex selftest` lists which loaded)
- The Comitee Achievements tab now sits just left of Options

## 0.9.0
- New tab: Comitee Achievements, with a torch icon. Every achievement by category, with your completion and points; each page shows the description, reward and criteria, each criterion linking to the NPC, quest, item or achievement it asks for. Achievements link in chat with the game's own link
- Inspector Browse: when the search box is empty, the Inspector lists Zones (by continent), Factions and Item sets above Recently inspected
- Quest pages show the quest's description, objectives and completion text (loaded the first time a quest page opens)
- Item pages show the vendor sell price, a comparison with what you wear in that slot (item level and every stat, green when better), and recipe items list their reagents; recipes in the Professions tab list reagents too
- The addon's own text in Portuguese (Brazil) on ptBR / ptPT clients: tabs, buttons, check boxes, search boxes, sort and filter buttons, section titles and page tabs
- Options sits at the right end of the tab row, apart from the other tabs
- The data library build, the Questie database and the names status moved to the Options tab (Data); the window no longer shows them, and pages say "No data" without naming the library
- Bigger crest (+30%), the tabs start where it ends
- Faster first search: the faction list is built in small steps in the background

## 0.8.1
- Fixed: hover cards never showed on NPC, quest, object, zone, faction and set rows (only items had tooltips)
- Codex map: pins are now plain coloured squares with a black rim (the round mask drew nothing) and a little larger, and the map draws again once the window has its final size
- Link in Chat, Show on Map and Waypoint now sit on every entry pane (Items, Quests, NPCs, Professions) in place of "Open in Inspector", the same bar as on the Inspector
- Removed the keyboard navigation

## 0.8.0
Second roadmap: data presentation, UI and UX, all inside the addon's own windows.
- Codex map window: Show on Map now opens a map window of the addon's own, with the zone's map art, every spot (coloured by role), a legend, your position, and < > through the zones that have spots. Nothing is drawn on the game's world map any more
- Sorting and filters: Items sort by level, name, item level or rarity; NPCs sort by name or level and filter by rank (elites, rares, bosses); Quests and Dungeons get "Near my level"; Professions get "Skill-ups for me only"
- Drop chances on the right of each source, with a bar coloured from common (green) to very rare (red)
- Hover cards for NPCs, quests, objects, zones, dungeons, factions and item sets on every list
- Zone pages: quests by level, quest givers, vendors, trainers, rares and bosses, gathering spots and chests, quest objects and dungeon entrances; zone names on pages are links, and Show on Map opens the zone
- Recipe skill-up colours: every recipe shows orange / yellow / green / grey for your skill, and recipe pages list all four thresholds
- Faction pages: the quests that give reputation and how much, your standing, and how much of it you have earned; reputation rewards on quest pages link to them
- Keyboard, while the pointer is over the window: Ctrl+F searches the tab, Up / Down walk the list, Enter opens the entry in the Inspector, Backspace goes back. Other keys go to the game
- Resizable window (drag the bottom-right corner; Reset size and position in Options) and a text size setting for the lists
- Item set pages: the pieces, which you have collected, and where each piece comes from; item pages link to their set
- Search also finds zones, factions and item sets; Dungeons pages get Entrance on Map
- Fixed: recipe thresholds were read as "requires" and "yellow"; they are the yellow and grey skill-up thresholds

## 0.7.2
- The page tabs from the Inspector are now on every detail pane: Items, Quests, NPCs and Professions (items and trainers) use the same Overview / Sources / Quests / Rewards ... tabs, and dungeon pages get Bosses and Quests tabs. Each kind remembers the tab you used last, shared across panes

## 0.7.1
- Fixed: the transmog preview broke when zooming with the mouse wheel. It now moves the appearance camera in and out instead
- Dungeon bosses found by their own loot (green or better at 10%+, from at most three creatures): VanCleef is back in the Deadmines and trash such as Defias Evoker is out
- Mount and companion items now preview: Forever's bridles, reins and pet carriers only answer to the spell they teach, so the preview looks up the mount or pet species by that spell
- NPC preview: shows your target's model when you inspect the NPC you have targeted, and asks again while a creature the client has never seen is loading
- Fixed: "usable by your class" could say no for an item the client had not loaded yet, and remember it
- `/codex selftest`: late results stay in their own section; tests your targeted NPC; an unseen NPC is a warning, not a failure

## 0.7.0
- New Dungeons tab: 19 dungeons and 7 raids in level order. Each page lists the bosses with their loot and drop chances, the instance's quests (with how many you have done) and the entrance, with a Waypoint to Entrance button. The last boss shows in the 3D preview
- Your character on every page: completed quests are marked Done (lists, chains, quest pages), recipes say whether you know them, can learn them now, need more skill or need the profession, and gear says when your class can't use it or you are below its level
- Professions list marks the recipes you already know
- `/codex dungeons` jumps to the new tab; `/codex selftest` checks the progress calls and the Deadmines bosses

## 0.6.0
- Search everything: a box over the Inspector's history finds items, quests, NPCs and objects at once, grouped by kind (also `/codex search <text>`). It matches English names too when names are translated
- Names in your language: on non-English clients the addon loads ForeverDB_Locales with the data, so items, quests, NPCs, objects, zones and continents show in the client's language. Turn it off in Options
- Show on Map: pins every spot of an NPC or object, an item's droppers, containers and vendors, or a quest's givers and objectives on the world map. Click a pin to inspect, right-click (or `/codex clearmap`) to clear
- Waypoint: one waypoint on the nearest spot, through TomTom when installed, otherwise the game's own map pin and arrow
- `/codex selftest` also checks translated names, search speed, the world map calls, and compares Codex map coordinates with the game's where you stand

## 0.5.1
- New `/codex selftest`: checks every client call the addon relies on (chat links, page tabs, window art, 3D models, transmog, mounts, pets, recipes) and shows a report you can copy
- The copy box (`/codex db`, `dump`, `selftest`) is bigger and scrolls

## 0.5.0
- Link entries in chat: Shift-click a row or the page icon (with a chat box open), or use the new Link in Chat button
- Items, quests and recipes use the game's own links; NPCs and objects are sent as [Codex: Name (NPC 123)], which other Forever Codex users can click to open
- New 3D preview panel to the right of the window. It opens by itself when an entry has a model and closes when it has not
- Preview shows armor and weapons (toggle between Transmog and Dressing Room), mounts, companions, the item a recipe makes, NPCs and quest givers
- Drag the preview to turn it, scroll to zoom. Turn it off in Options
- Inspector pages are split into tabs (Overview, Sources, Quests, Rewards and so on), each with a count; empty ones are dimmed

## 0.4.1
- Inspect shortcut is now Ctrl + Shift + right-click, matched exactly, so it no longer clashes with other addons
- New Options tab
- Rebind the inspect shortcut: hold any keys and click with any mouse button
- Key to open or close the window, also in the game's Key Bindings
- Window scale, lock position and close with Escape
- Show or hide the minimap button and item tooltips on lists
- Hide completed quests, turn the Questie database on or off, unfold everything

## 0.4.0
- New classic look: the game's own frame, red buttons, check boxes and search box
- Tabs along the top of the window
- Quest and profession pages on parchment
- Comitê da Tocha crest in an item-slot frame
- Fixed "Quest 0" showing under Starts quest

## 0.3.8
- Default inspect key is now Shift + right-click (change it with `/codex modifier`)

## 0.3.7
- Quests tab: new Dungeons section, each dungeon with its quests

## 0.3.6
- Optional Questie database support: quest objectives, breadcrumbs, reputation rewards, NPC services and more sources
- Corner status shows whether the Questie database is connected

## 0.3.5
- Inspect NPCs and objects in the world (chests, herbs, ore, quest objects)
- New object pages: contents, quests and where they spawn
- Item pages list the objects an item is found in

## 0.3.4
- Items tab: Filters for level (or my level only), uncollected appearances, usable by my class and rarity

## 0.3.3
- Fixed recipes all showing under "No skill requirement"

## 0.3.0 – 0.3.2
- New Professions tab: recipes learned from trainers and recipe items, by skill rank
- Trainers listed by zone
- Item pages: Where to farm, droppers grouped by zone
