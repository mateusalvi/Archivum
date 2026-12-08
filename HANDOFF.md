# Archivum — Session Handoff (v0.16.3)

## Overview
- **Addon:** `Archivum` (formerly Forever Codex), a World of Warcraft: Forever addon (Midnight Retail engine, Interface `16001`, Lua `5.1`) by **Comitê da Tocha**.
- **Version:** `0.16.3` (`Archivum.toc`)
- **Tabs:** `Items`, `Professions`, `Quests`, `NPCs`, `Zones`, `Factions`, `Sets`, `Classes`, `Trainers`, `Dungeons`, `Inspector`, `Options`.
- **External Data Libraries:** `ForeverDB`, `ForeverDB_Full`, `ForeverDB_Locales`, `QuestieDB`, `AtlasLootClassic` (all optional; `Data.lua` is the single module that reads raw `ForeverDB` tables).

## Architecture & Key Files
- `Core.lua`: Addon namespace (`ns`), `SavedVariables` (`ArchivumDB`) defaults (`textSize = 12`, `pageBrightness = 0.60`, `simpleUI = false`, `simpleBgOpacity = 0.95`, `pauseInCombat = true`), slash commands (`/archivum`, `/arc`), inspect-click modifier bindings, and combat-pause helper (`ns.CombatPaused()`).
- `Data.lua`: Indexes items, quests, NPCs, zones, factions, sets, recipes, classes, trainers, dungeons, and zone fishing (`Data:ZoneFish(ui)`), plus `Data:ItemStats(id)`.
- `Locale.lua`: `enUS` fallback + `ptBR` localization table (`ns.T(key)`).
- `UI/Window.lua`: Book window (`1250 x 748`, scale `0.5`–`2.0`), silk ribbon tabs (scaled via `ns.OnTextScale`), adaptive page brightness (`0.40`–`1.00`, default `0.60`), Simple UI mode (`ns.TooltipPanel` + dark tabs + opacity slider), and top header bar.
- `UI/Widgets.lua`: Shared UI widgets (`Slider` with `SetActive`, `Checkbox`, `Button`, `CycleButton`, `TooltipPanel`, `TreeList`, `ScrollBar`), adaptive ink theme (`ns.Ink`, `ns.DarkPages()`, `ns.OnPageTheme`), and integer font scaling (`ns.TextSize()`, `ns.TextScale()`, `ns.ScaleFont()`, `ns.OnTextScale()`).
- `UI/Options.lua`: Two-page player-centered layout (**Left:** Appearance, Window & Navigation; **Right:** Shortcuts, Gameplay & Lists, Integrations & Data).
- `UI/ItemFilters.lua` & `UI/Items.lua`: Item filters (`Level`, `Uncollected`, `Usable`, `Rarity`, `Bind` via `GetItemInfo` #14) and pending `"..."` indicator when `Data:ItemStats(id)` is not cached yet.
- `UI/Inspector.lua`: Universal entry page (`item`, `quest`, `npc`, `object`, `zone`, `faction`, `set`, `spell`), including Zone `"FISHING"` section.
- `UI/Dungeons.lua`: Dungeon journal with adaptive ink/chips, scaled `RowList` (guarding texture `r.mark` vs fontstring `r.mark`), and AtlasLoot Forever integration.
- `SelfTest.lua`: In-game `/archivum selftest` diagnostic suite.
- `tests/smoke_test.lua`: Headless LuaJIT smoke tests (`luajit tests/smoke_test.lua .`).
- `.luacheckrc`: Lua 5.1 lint configuration (`luacheck .`).
- `release.bat`: Windows release packager (runs `luacheck`, `smoke_test`, and builds `dist\Archivum-<version>.zip`).

## Development Guidelines
- **Lua 5.1 only:** No `goto`, `//`, `<const>`, `bit32`, `table.unpack`, `table.pack`, or `table.move`.
- **Lint & Tests:** Keep `luacheck .` at `0 warnings / 0 errors` and `luajit tests/smoke_test.lua .` passing before packaging.
- **Data Isolation:** Only `Data.lua` reads raw `ForeverDB` tables.
- **Localization:** Wrap user-facing UI strings in `ns.T(...)` and add `ptBR` translations in `Locale.lua`.
