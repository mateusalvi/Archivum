local ADDON, ns = ...

-- Palette shared by every window (0.4.0: the classic Blizzard colours; the
-- dark fills are only used where a Blizzard template is missing).
ns.C = {
  bg      = { 0.055, 0.055, 0.055 },
  panel   = { 0.100, 0.100, 0.100 },
  panel2  = { 0.075, 0.075, 0.075 },
  input   = { 0.030, 0.030, 0.030 },
  border  = { 0.365, 0.365, 0.365 },
  line    = { 0.200, 0.200, 0.200 },
  select  = { 0.220, 0.180, 0.060 },
  gold    = { 1.000, 0.820, 0.000 },
  subhead = { 0.945, 0.863, 0.588 },
  text    = { 1.000, 1.000, 1.000 },
  muted   = { 0.616, 0.616, 0.616 },
  link    = { 0.490, 0.770, 1.000 },
}

-- Item quality colours (0 poor .. 5 legendary).
ns.Quality = {
  [0] = { 0.64, 0.60, 0.52 },
  [1] = { 0.94, 0.90, 0.80 },
  [2] = { 0.24, 0.88, 0.29 },
  [3] = { 0.35, 0.65, 1.00 },
  [4] = { 0.78, 0.49, 1.00 },
  [5] = { 1.00, 0.50, 0.00 },
}

ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
-- The inspect shortcut: modifier keys plus a mouse button, matched exactly
-- (Ctrl + Shift does not fire when Alt is also held), so it stays clear of
-- other addons' Shift-, Ctrl- and Alt-clicks.
ns.DEFAULT_INSPECT = { ctrl = true, shift = true, alt = false, button = "RightButton" }
ns.BUTTON_NAMES = {
  LeftButton = "left-click", RightButton = "right-click", MiddleButton = "middle-click",
  Button4 = "mouse button 4", Button5 = "mouse button 5",
}

local defaults = {
  hideCompleted = false,
  tab = "items",
  open = {},
  sections = {},
  -- Options tab
  scale = 1,
  locked = false,
  escClose = true,
  tooltips = true,
  useQuestie = true,
  atlasLoot = true,
  -- 0.5.0: 3D preview panel and Inspector pages
  preview = true,
  previewMode = "transmog", -- or "dress" (Dressing Room)
  inspPage = {},            -- last page used per kind
  -- 0.6.0
  localNames = true,        -- load ForeverDB_Locales on non-English clients
  -- 0.8.0
  sort = {},                -- list sort orders by tab
  textSize = 12,            -- list & Options text size in points (Options)
  textScale = 1.2,          -- legacy list text scale (Options)
  pageBrightness = 0.60,    -- book page brightness, 0.40..1.00 (Options)
  simpleUI = false,         -- replace book/ribbon art with simple game tooltip panels
  simpleBgOpacity = 0.95,   -- Simple UI background opacity, 0.20..1.00 (Options)
  pauseInCombat = true,     -- pause background scans/preloads during combat lockdown
  -- 0.10.8
  djOpen = {},              -- journal instances shown with their wings unfolded
  pins = {},                -- Inspector pages pinned on top of the list
}

function ns:Print(msg)
  print("|cffe2b04aArchivum:|r " .. tostring(msg))
end

function ns.Inspect()
  local s = ns.db and ns.db.inspect
  if type(s) ~= "table" or not ns.BUTTON_NAMES[s.button] then return ns.DEFAULT_INSPECT end
  return s
end

-- "Ctrl + Shift + right-click"
function ns.InspectText(s)
  s = s or ns.Inspect()
  local parts = {}
  if s.ctrl then parts[#parts + 1] = "Ctrl" end
  if s.shift then parts[#parts + 1] = "Shift" end
  if s.alt then parts[#parts + 1] = "Alt" end
  parts[#parts + 1] = ns.BUTTON_NAMES[s.button] or "right-click"
  return table.concat(parts, " + ")
end

-- True when exactly the shortcut's modifier keys are held.
function ns.ModifierDown()
  local s = ns.Inspect()
  return (IsControlKeyDown() and true or false) == (s.ctrl and true or false)
    and (IsShiftKeyDown() and true or false) == (s.shift and true or false)
    and (IsAltKeyDown() and true or false) == (s.alt and true or false)
end

function ns.SetInspect(ctrl, shift, alt, button)
  ns.db.inspect = { ctrl = ctrl and true or false, shift = shift and true or false,
                    alt = alt and true or false, button = button or "RightButton" }
  if ns.Window and ns.Window.RefreshHint then ns.Window:RefreshHint() end
end

-- Key binding (Bindings.xml) that opens or closes the window.
BINDING_HEADER_ARCHIVUM = "Archivum"
BINDING_NAME_ARCHIVUM_TOGGLE = "Open or close Archivum"
function Archivum_Toggle()
  ns.Window:Toggle()
end

-- True when background scans/preloads should wait out combat lockdown.
function ns.CombatPaused()
  if ns.db and ns.db.pauseInCombat == false then return false end
  return InCombatLockdown and InCombatLockdown() and true or false
end

local function applyDefaults(db, def)
  for k, v in pairs(def) do
    if db[k] == nil then
      if type(v) == "table" then
        db[k] = {}
      else
        db[k] = v
      end
    end
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and name == ADDON then
    ArchivumDB = ArchivumDB or {}
    -- 0.4.1: the shortcut became Ctrl + Shift + right-click (single Shift
    -- clashed with other addons). Older saves are moved over once.
    if (ArchivumDB.modifierVersion or 0) < 3 then
      ArchivumDB.modifier = nil
      ArchivumDB.inspect = nil
      ArchivumDB.modifierVersion = 3
    end
    applyDefaults(ArchivumDB, defaults)
    -- 0.16: the item preload is no longer an option (it follows the
    -- first-open warm-up, Data:WarmUp); nothing loads at login.
    ArchivumDB.preload = nil
    ns.db = ArchivumDB
    if ns.ApplyPageTheme then ns.ApplyPageTheme(true) end
  end
end)

local function printHelp()
  ns:Print("commands:")
  print("  /archivum  -  open or close the window")
  -- The tab names as registered (so the list is never out of date).
  local keys = {}
  for _, k in ipairs(ns.Window and ns.Window.order or {}) do keys[#keys + 1] = k end
  print("  /archivum " .. table.concat(keys, " | ") .. "  -  jump to a tab")
  print("  /archivum inspect <item|quest|npc|object> <id>  -  inspect by id")
  print("  /archivum options  -  shortcut, window key and other settings")
  print("  /archivum modifier ctrl shift [left|right|middle]  -  set the inspect shortcut")
  print("  /archivum db  -  why can't the addon see ForeverDB? (copyable)")
  print("  /archivum selftest  -  check what works on this client (copyable)")
  print("  /archivum selftest stress  -  scroll a test NPC list hard, looking for crash paths (about 30 s)")
  print("  /archivum apiprobe  -  ask the client what else it knows (copyable)")
  print("  /archivum cache [clear]  -  what the local cache holds (or forget it)")
  print("  /archivum search <text>  -  search items, quests, NPCs and objects at once")
  print("  /archivum clearmap  -  close the Archivum map window")
  print("  /archivum dump [table [key]]  -  show how ForeverDB is laid out (copyable)")
  print("  /archivum demo  -  toggle the small built-in sample data")
  print("  /archivum minimap  -  hide or show the minimap button")
  print("  /archivum reset  -  put the window back in the centre")
end

local function slash(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  rest = rest or ""

  -- 0.14: every registered tab is a command, singular or plural
  -- ("/archivum class" opens Classes), so a new tab never needs a line here.
  local TAB_ALIAS = { item = "items", quest = "quests", npc = "npcs", zone = "zones", faction = "factions",
                      profession = "professions", prof = "professions", class = "classes", trainer = "trainers",
                      dungeon = "dungeons", insp = "inspector", option = "options" }
  local tabKey = TAB_ALIAS[cmd] or cmd
  if cmd == "" or cmd == "toggle" then
    ns.Window:Toggle()
  elseif ns.Window.tabs and ns.Window.tabs[tabKey] then
    ns.Window:Show(tabKey)
  elseif cmd == "inspect" then
    local kind, id = rest:match("^(%a+)%s+(%d+)$")
    kind = kind and kind:lower()
    if kind == "obj" then kind = "object" end
    if kind and ns.KIND_LABEL[kind] then
      ns.Inspector:Open(kind, tonumber(id))
    else
      ns:Print("usage: /archivum inspect <item|quest|npc|object> <id>")
    end
  elseif cmd == "modifier" then
    -- Words in any order: ctrl, shift, alt, and left / right / middle.
    local ctrl, shift, alt, button = false, false, false, "RightButton"
    for w in rest:lower():gmatch("[%a]+") do
      if w == "ctrl" then ctrl = true
      elseif w == "shift" then shift = true
      elseif w == "alt" then alt = true
      elseif w == "left" then button = "LeftButton"
      elseif w == "right" then button = "RightButton"
      elseif w == "middle" then button = "MiddleButton" end
    end
    if ctrl or shift or alt then
      ns.SetInspect(ctrl, shift, alt, button)
      ns:Print("inspect shortcut is now " .. ns.InspectText() .. ".")
    else
      ns:Print("usage: /archivum modifier ctrl shift [left|right|middle]  (now " .. ns.InspectText() .. ")")
    end
  elseif cmd == "db" then
    ns.Data:Diagnose()
  elseif cmd == "selftest" or cmd == "test" then
    ns.SelfTest:Run(rest:lower():match("^stress") and "stress" or nil)
  elseif cmd == "apiprobe" or cmd == "probe" then
    ns.ApiProbe:Run()
  elseif cmd == "cache" then
    if rest:lower() == "clear" then
      ns.Cache:Clear()
      ns.Data.factionRewards, ns.Data.recipeIndex, ns.Data.repScanState = nil, nil, nil
      ns:Print("local cache cleared; it is read again as pages need it.")
    else
      for _, l in ipairs(ns.Cache:Report()) do print(l) end
    end
  elseif cmd == "search" or cmd == "find" then
    ns.Inspector:SearchFor(rest)
  elseif cmd == "clearmap" then
    ns.MapPins:Clear()
  elseif cmd == "dump" then
    local tbl, key = rest:match("^(%S+)%s*(%S*)$")
    if tbl then ns.Data:DumpTable(tbl, key) else ns.Data:Dump() end
  elseif cmd == "demo" then
    ns.Data:SetDemo(not ns.Data.demo)
    ns:Print(ns.Data.demo and "demo data ON (sample items and quests)." or "demo data OFF.")
    if ns.Items.Reload then ns.Items:Reload() end
    if ns.Quests.Reload then ns.Quests:Reload() end
    if ns.Npcs and ns.Npcs.Reload then ns.Npcs:Reload() end
    if ns.Professions and ns.Professions.Reload then ns.Professions:Reload() end
    if ns.Dungeons and ns.Dungeons.Reload then ns.Dungeons:Reload() end
  elseif cmd == "minimap" then
    ns.MinimapButton:Toggle()
  elseif cmd == "reset" then
    ns.db.pos = nil
    ns.Window:ResetPosition()
    ns:Print("window position reset.")
  else
    printHelp()
  end
end

SLASH_ARCHIVUM1 = "/archivum"
SLASH_ARCHIVUM2 = "/arch"
SlashCmdList["ARCHIVUM"] = slash

-- Entry in the minimap's addon menu (the TOC's AddonCompartment lines point
-- here). The menu shows the TOC's IconTexture, which is the Comitê da Tocha
-- logo. If the client has no such menu these are simply never called.
function Archivum_OnCompartmentClick()
  ns.Window:Toggle()
end

-- Tooltip shared by the addon-menu entry and the minimap button. extra is an
-- optional list of hint lines shown under the usual ones.
function ns.LauncherTooltip(owner, anchor, extra)
  GameTooltip:SetOwner(owner or UIParent, anchor or "ANCHOR_LEFT")
  GameTooltip:SetText("Archivum")
  GameTooltip:AddLine("Comitê da Tocha", 0.64, 0.60, 0.52)
  GameTooltip:AddLine("Click to open or close", 1, 1, 1)
  for _, line in ipairs(extra or {}) do
    GameTooltip:AddLine(line, 0.64, 0.60, 0.52)
  end
  GameTooltip:Show()
end

function Archivum_OnCompartmentEnter(_, frame)
  ns.LauncherTooltip(frame, "ANCHOR_LEFT")
end

function Archivum_OnCompartmentLeave()
  GameTooltip:Hide()
end
