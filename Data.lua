local ADDON, ns = ...

-- ============================================================================
-- Data adapter. This is the ONLY file that knows how ForeverDB is laid out.
--
-- Layout, checked against the forever-db source (build 2026.11.24.46,
-- github.com/foreverfraddons/forever-db). Global ForeverDB, loaded on demand,
-- ForeverDB.meta holds build info. Records are plain arrays:
--   quest[id]  { title, level, minLevel }
--   qx[id]     positional extras: 3 { preQuestSingle, ... }, 7 nextInChain,
--              11 zoneOrSort (an area id; negative for class/profession)
--   qg / qe    [questId] = { "c123", ... }: quest givers / enders
--   qrw[id]    { money, xp, { choice items }, { fixed items } }
--   item[id]   { name, quality, reqLevel, itemLevel, class, subclass,
--              inventoryType, icon, ... }
--   npc[id]    { name, sub, minLv, maxLv, rank }
--   drop[id]   per item: { creature, chance, creature, chance, ... }, the
--              chance out of 10000, best first
--   vend[id]   per item: { vendor, vendor, ... }
--   area[id]   { name, continent, parentArea, ... }
--   Entity keys can be strings: "c123" is a creature, "o45" an object.
--
-- The adapter also accepts named fields and the other keyings (the demo data
-- uses them), and returns nil/empty when something does not match, so a
-- surprise shows "No data", not an error. /archivum dump shows the real shapes.
-- ============================================================================

local Data = { demo = false, token = 0, waiters = {} }
ns.Data = Data

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
ns.GetItemInfoInstant = function(idOrLink)
  if not GetItemInfoInstant then return nil end
  return GetItemInfoInstant(idOrLink)
end

-- Field order of a record that is stored as a plain array.
local LAYOUT = {
  item  = { "name", "quality", "reqLevel", "itemLevel", "class", "subclass", "inventoryType", "icon",
            "allowableClass", "requiredSkill", "requiredSkillRank", "allowableRaces", "minFaction", "minReputation" },
  quest = { "title", "level", "minLevel" },
  npc   = { "name", "sub", "minLv", "maxLv", "rank" },
}

-- qx positions (numbered from 1).
local QX_PREV, QX_NEXT, QX_ZONE = 3, 7, 11

local RANKS = { [0] = "", [1] = "Elite", [2] = "Rare Elite", [3] = "Boss", [4] = "Rare" }

local EK, KAL = "Eastern Kingdoms", "Kalimdor"
-- Classic AreaTable ids. Anything not listed lands under "Other" (named from
-- the game when possible) and still shows up.
local ZONES = {
  [1] = { "Dun Morogh", EK }, [3] = { "Badlands", EK }, [4] = { "Blasted Lands", EK },
  [8] = { "Swamp of Sorrows", EK }, [10] = { "Duskwood", EK }, [11] = { "Wetlands", EK },
  [12] = { "Elwynn Forest", EK }, [28] = { "Western Plaguelands", EK }, [33] = { "Stranglethorn Vale", EK },
  [36] = { "Alterac Mountains", EK }, [38] = { "Loch Modan", EK }, [40] = { "Westfall", EK },
  [41] = { "Deadwind Pass", EK }, [44] = { "Redridge Mountains", EK }, [45] = { "Arathi Highlands", EK },
  [46] = { "Burning Steppes", EK }, [47] = { "The Hinterlands", EK }, [51] = { "Searing Gorge", EK },
  [85] = { "Tirisfal Glades", EK }, [130] = { "Silverpine Forest", EK }, [139] = { "Eastern Plaguelands", EK },
  [267] = { "Hillsbrad Foothills", EK },
  [14] = { "Durotar", KAL }, [15] = { "Dustwallow Marsh", KAL }, [16] = { "Azshara", KAL },
  [17] = { "The Barrens", KAL }, [141] = { "Teldrassil", KAL }, [148] = { "Darkshore", KAL },
  [215] = { "Mulgore", KAL }, [331] = { "Ashenvale", KAL }, [357] = { "Feralas", KAL },
  [361] = { "Felwood", KAL }, [400] = { "Thousand Needles", KAL }, [405] = { "Desolace", KAL },
  [406] = { "Stonetalon Mountains", KAL }, [440] = { "Tanaris", KAL }, [490] = { "Un'Goro Crater", KAL },
  [493] = { "Moonglade", KAL }, [616] = { "Mount Hyjal", KAL }, [618] = { "Winterspring", KAL },
  [1377] = { "Silithus", KAL },
}

-- ---------------------------------------------------------------------------
-- helpers

local function num(v)
  return tonumber(v) or 0
end

-- t[id], also trying the id as a string.
local function row(t, id)
  if type(t) ~= "table" then return nil end
  local r = t[id]
  if r == nil then r = t[tostring(id)] end
  return r
end

-- Read one field of a record, whether it is stored with names or as an array.
local function field(rec, kind, name)
  if type(rec) == "string" then
    return (LAYOUT[kind] and LAYOUT[kind][1] == name) and rec or nil
  end
  if type(rec) ~= "table" then return nil end
  local v = rec[name]
  if v ~= nil then return v end
  local order = LAYOUT[kind]
  if order then
    for i = 1, #order do
      if order[i] == name then return rec[i] end
    end
  end
  return nil
end

-- "c123" -> 123 (creature). A plain number is taken as a creature id.
-- Objects ("o45") and anything else give nil.
local function parseEntity(v)
  if type(v) == "number" then return v end
  if type(v) == "string" then
    local kind, n = v:match("^(%a)(%d+)$")
    if kind == "c" then return tonumber(n) end
    if not kind and tonumber(v) then return tonumber(v) end
  end
  return nil
end

-- Any of: one id, { id, id }, { "c1", chance, "c2", chance }, { {src, chance} },
-- { [id] = true }  ->  sorted array of unique creature ids.
local function entityIds(v)
  local out, seen = {}, {}
  local function add(x)
    if x and not seen[x] then
      seen[x] = true
      out[#out + 1] = x
    end
  end
  if type(v) ~= "table" then
    add(parseEntity(v))
  else
    -- If sources are prefixed strings, bare numbers beside them are chances.
    local hasPrefixed = false
    for _, x in ipairs(v) do
      if type(x) == "string" and x:match("^%a%d+$") then
        hasPrefixed = true
        break
      end
    end
    for _, x in ipairs(v) do
      if type(x) == "table" then
        add(parseEntity(x[1]))
      elseif not (hasPrefixed and type(x) == "number") then
        add(parseEntity(x))
      end
    end
    if #out == 0 then
      for k in pairs(v) do add(parseEntity(k)) end
    end
  end
  table.sort(out)
  return out
end

-- Tables stored as flat { source, chance, source, chance, ... } lists, the
-- chance out of 10000. "Red Defias Mask" has { 122, 800, 6180, 262, ... }:
-- creature 122 at 8%, creature 6180 at 2.6%.
local PAIRED = { drop = true }

-- { src, chance, src, chance } -> ids in list order, and id -> chance. Falls
-- back to entityIds when the list does not have that shape.
local function pairedIds(v)
  if type(v) ~= "table" then return entityIds(v), {} end
  local out, chance = {}, {}
  for i = 1, #v - 1, 2 do
    local id, c = parseEntity(v[i]), v[i + 1]
    if id and type(c) == "number" and chance[id] == nil then
      out[#out + 1] = id
      chance[id] = c
    end
  end
  if #out == 0 then return entityIds(v), {} end
  return out, chance
end

-- A quest id from a qx field: a number, or a list whose first entry is one
-- (ForeverDB stores preQuestSingle as { 163 }).
local function questRef(v)
  if type(v) == "table" then v = v[1] end
  return (type(v) == "number" and v > 0) and v or nil
end

-- Item ids from a reward group: { id, id } or { {id, count}, ... }.
local function itemList(group, out, seen)
  if type(group) ~= "table" then return end
  for _, x in ipairs(group) do
    local id = type(x) == "table" and x[1] or x
    if type(id) == "number" and id > 0 and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
end

local function rewardItems(rec)
  local out, seen = {}, {}
  if type(rec) == "table" then
    itemList(rec[3], out, seen)
    itemList(rec[4], out, seen)
  end
  return out
end

-- Localised name from ForeverDB's locale data when it is loaded
-- (ForeverDB_Locales, see Data:LoadLocales). esMX reads esES, ptPT ptBR.
local LOC_FALLBACK = { enGB = "enUS", esMX = "esES", ptPT = "ptBR" }
local function locName(kind, id, fallback)
  local L = _G.ForeverDBLocale
  if type(L) == "table" and type(L.loc) == "table" and GetLocale then
    local cur = GetLocale()
    local byLocale = L.loc[cur] or L.loc[LOC_FALLBACK[cur] or ""]
    local t = type(byLocale) == "table" and byLocale[kind]
    local n = type(t) == "table" and t[id]
    if type(n) == "string" and n ~= "" then return n end
  end
  return fallback
end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local classCache = {}
local function classNames(c, s)
  if type(c) ~= "number" then return nil end
  local key = c * 1000 + (type(s) == "number" and s or 999)
  local hit = classCache[key]
  if hit then return hit[1], hit[2] end
  local getC = (C_Item and C_Item.GetItemClassInfo) or GetItemClassInfo
  local getS = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
  local t = getC and getC(c)
  if type(t) ~= "string" or t == "" then return nil end
  local sn = (type(s) == "number" and getS) and getS(c, s) or nil
  if type(sn) ~= "string" or sn == "" then sn = nil end
  classCache[key] = { t, sn }
  return t, sn
end

-- ---------------------------------------------------------------------------
-- access

local function norm(s)
  return (tostring(s or ""):lower():gsub("[^%w]", ""))
end

-- One field of an addon's .toc (Version, Author, ...), or nil.
local function tocField(name, key)
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  if not get then return nil end
  local ok, v = pcall(get, name, key)
  if ok and type(v) == "string" and v ~= "" then return v end
  return nil
end

-- Installed addons that could provide ForeverDB, most likely first: folder
-- name "ForeverDB" (ignoring case and punctuation, so "forever-db" counts),
-- then title "ForeverDB", then a folder name that contains it. Helper and
-- locale addons are left out. Several can match: the ForeverDB quest helper
-- (a player addon) uses the same name as the forever-db data library.
function Data:Candidates()
  if self.candidates then return self.candidates end
  local exact, titled, partial = {}, {}, {}
  local api = C_AddOns
  if api and api.GetNumAddOns and api.GetAddOnInfo then
    local okN, n = pcall(api.GetNumAddOns)
    n = okN and tonumber(n) or 0
    for i = 1, n do
      local ok, a, b = pcall(api.GetAddOnInfo, i)
      local name, title = a, b
      if ok and type(a) == "table" then name, title = a.name, a.title end
      if ok and type(name) == "string" then
        local nn, nt = norm(name), norm(title)
        if nn == "foreverdb" then
          exact[#exact + 1] = name
        elseif nt == "foreverdb" then
          titled[#titled + 1] = name
        elseif nn:find("foreverdb", 1, true) and not nn:find("locale", 1, true)
          and not nn:find("helper", 1, true) then
          partial[#partial + 1] = name
        end
      end
    end
  end
  for _, name in ipairs(titled) do exact[#exact + 1] = name end
  for _, name in ipairs(partial) do exact[#exact + 1] = name end
  self.candidates = exact
  return exact
end

-- The most likely candidate, or nil when nothing installed looks like ForeverDB.
function Data:ResolveName()
  return self:Candidates()[1]
end

-- The ForeverDB quest helper uses the folder name ForeverDB too, but keeps
-- its data private. These globals of its own give it away.
function Data:QuestHelperLoaded()
  return type(_G.ForeverDB_DB) == "table" or type(_G.ForeverDB_ToggleWindow) == "function"
end

-- Ask the game to load each candidate until one creates the ForeverDB table,
-- and remember every answer. loadInfo is the one worth reporting: the load
-- that worked, else the first that gave a reason, else the first.
function Data:TryLoad()
  self.loadTried = true
  self.loadAttempts = {}
  if _G.ForeverDB then return true end
  local names = self:Candidates()
  local scanned = #names > 0
  if not scanned then names = { "ForeverDB" } end
  local fn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
  local report
  for _, name in ipairs(names) do
    local info = { name = name, scanned = scanned }
    self.loadAttempts[#self.loadAttempts + 1] = info
    if fn then
      local ok, loaded, reason = pcall(fn, name)
      if ok then
        info.loaded, info.reason = loaded, reason
      else
        info.error = tostring(loaded)
      end
    end
    if _G.ForeverDB then
      self.loadInfo = info
      return true
    end
    if not report and (info.reason or info.error) then report = info end
  end
  self.loadInfo = report or self.loadAttempts[1]
  return false
end

-- Forget earlier failures so the next lookup tries again.
function Data:Retry()
  self.loadTried = false
  self.candidates = nil
end

function Data:DB()
  if self.demo then return ns.DemoData end
  if not _G.ForeverDB and not self.loadTried then self:TryLoad() end
  -- Names in the client's language load with the data, before any list
  -- or search index reads a name.
  if _G.ForeverDB and not self.localesTried then self:LoadLocales() end
  return _G.ForeverDB
end

-- ForeverDB_Locales (load on demand) fills ForeverDBLocale with the names
-- for this client's language only. English clients never need it, and the
-- Options tab can turn it off (it is a large library to load).
local ENGLISH = { enUS = true, enGB = true }
function Data:LoadLocales()
  self.localesTried = true
  local loc = GetLocale and GetLocale() or "enUS"
  local info = { locale = loc }
  self.localeInfo = info
  if type(_G.ForeverDBLocale) == "table" then
    info.state = "loaded"
  elseif ENGLISH[loc] then
    info.state = "not needed (English client)"
  elseif ns.db and ns.db.localNames == false then
    info.state = "off in Options"
  else
    local fn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if fn then
      local ok, loaded, reason = pcall(fn, "ForeverDB_Locales")
      if type(_G.ForeverDBLocale) == "table" then
        info.state = "loaded"
      else
        info.state = "not loaded: " .. tostring(ok and (reason or loaded) or loaded)
      end
    else
      info.state = "not loaded: no LoadAddOn"
    end
  end
  return info.state == "loaded"
end

function Data:LocaleStatus()
  if not self.localeInfo then self:DB() end
  local i = self.localeInfo or {}
  return (i.locale or "?") .. ", ForeverDB_Locales " .. (i.state or "not checked")
end

function Data:Table(name)
  local db = self:DB()
  local t = type(db) == "table" and db[name] or nil
  return type(t) == "table" and t or nil
end

function Data:Status()
  if self.demo then return "Demo data" end
  local db = self:DB()
  if not db then return "ForeverDB not found" end
  local meta = type(db.meta) == "table" and db.meta or {}
  local build = meta.build or meta.buildDate or meta.date or meta.version or meta.built
  if build then return "ForeverDB " .. tostring(build) end
  return "ForeverDB loaded"
end

function Data:HasData()
  return self:Table("item") ~= nil or self:Table("quest") ~= nil
end

local REASONS = {
  MISSING = "is not installed in this client's AddOns folder",
  DISABLED = "is installed but disabled (enable it in the AddOns list)",
  DEP_DISABLED = "needs another addon that is disabled",
  DEP_MISSING = "needs another addon that is missing",
  CORRUPT = "is corrupt",
  INTERFACE_VERSION = "is out of date for this client",
  INCOMPATIBLE = "is incompatible with this client",
}

-- A sentence saying why there is no data, or nil when there is some (or demo).
function Data:Problem()
  if self.demo then return nil end
  self:DB()
  if not _G.ForeverDB then
    local li = self.loadInfo
    if not li then return "ForeverDB not found. Run /archivum db for details." end
    local msg
    if li.error then
      msg = li.name .. " failed to load: " .. li.error
    elseif li.reason and REASONS[li.reason] then
      msg = li.name .. " " .. REASONS[li.reason]
    elseif li.reason then
      msg = li.name .. " could not be loaded (" .. tostring(li.reason) .. ")"
    elseif self:QuestHelperLoaded() then
      msg = "The ForeverDB installed is the quest helper, not the forever-db data library this addon reads"
    elseif type(_G.ForeverDBFull) == "table" then
      -- forever-db ships three folders: ForeverDB (the data), plus
      -- ForeverDB_Full and ForeverDB_Locales, which only add to it.
      msg = "ForeverDB_Full is installed, but the forever-db library's main ForeverDB folder is missing"
    elseif li.loaded then
      msg = li.name .. " loaded but did not create the ForeverDB table"
    else
      msg = "ForeverDB not found"
    end
    return msg .. ". Run /archivum db for details."
  end
  if not self:HasData() then
    return "ForeverDB is loaded but has no quest or item table. Run /archivum dump."
  end
  return nil
end

-- The forever-db library's globals: ForeverDB (the data), ForeverDBFull
-- (uncapped lists and positions) and ForeverDBLocale (names in 9 languages).
local LIBRARY_GLOBALS = { "ForeverDB", "ForeverDBFull", "ForeverDBLocale" }

-- "key = type(size), ..." for a table's own keys, sorted.
local function topLevel(t)
  local keys = {}
  for k, v in pairs(t) do
    local info = tostring(k) .. " = " .. type(v)
    if type(v) == "table" then info = info .. "(" .. count(v) .. ")" end
    keys[#keys + 1] = info
  end
  table.sort(keys)
  return #keys > 0 and table.concat(keys, ", ") or "(empty)"
end

local function emit(lines)
  local text = table.concat(lines, "\n")
  if ns.db then ns.db.lastDump = text end
  for _, l in ipairs(lines) do print(l) end
  Data:ShowCopyBox(text)
end

-- /archivum db: why can (or can't) the addon see ForeverDB?
function Data:Diagnose()
  self:Retry()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  add("Archivum " .. (tocField(ADDON, "Version") or "?") .. " diagnostics")
  add("locale: " .. tostring(GetLocale and GetLocale() or "?"))
  if self.demo then add("note: demo mode is on (/archivum demo turns it off)") end

  local api = C_AddOns
  local candidates = self:Candidates()
  if api and api.GetNumAddOns and api.GetAddOnInfo then
    local okN, n = pcall(api.GetNumAddOns)
    n = okN and tonumber(n) or 0
    add("installed addons: " .. n)
    local isCandidate = {}
    for _, name in ipairs(candidates) do isCandidate[name] = true end
    add("addons that could be ForeverDB (" .. #candidates .. "):")
    local others = {}
    for i = 1, n do
      local ok, a, b, _, d, e = pcall(api.GetAddOnInfo, i)
      local name, title, loadable, reason = a, b, d, e
      if ok and type(a) == "table" then
        name, title, loadable, reason = a.name, a.title, a.loadable, a.reason
      end
      if ok and type(name) == "string" and isCandidate[name] then
        local loaded, lod
        if api.IsAddOnLoaded then
          local o, v = pcall(api.IsAddOnLoaded, name)
          loaded = o and v
        end
        if api.IsAddOnLoadOnDemand then
          local o, v = pcall(api.IsAddOnLoadOnDemand, name)
          lod = o and v
        end
        add(string.format("  %s  (title: %s)  version=%s  author=%s  loaded=%s  loadOnDemand=%s  loadable=%s  reason=%s",
          name, tostring(title), tocField(name, "Version") or "?", tocField(name, "Author") or "?",
          tostring(loaded), tostring(lod), tostring(loadable), tostring(reason)))
      elseif ok and type(name) == "string"
        and (norm(name):find("forever", 1, true) or norm(title):find("forever", 1, true)) then
        others[#others + 1] = name
      end
    end
    if #candidates == 0 then add("  none: no installed addon is named like ForeverDB") end
    add("other addons with 'forever' in the name or title (" .. #others .. "): "
      .. (#others > 0 and table.concat(others, ", ") or "none"))
  else
    add("C_AddOns.GetNumAddOns / GetAddOnInfo are not available, so installed addons cannot be listed")
  end

  local ok = self:TryLoad()
  if #self.loadAttempts == 0 then add("load attempt: none needed, the ForeverDB table already existed") end
  for _, li in ipairs(self.loadAttempts) do
    add("load attempt: name=" .. tostring(li.name) .. "  loaded=" .. tostring(li.loaded)
      .. "  reason=" .. tostring(li.reason) .. "  error=" .. tostring(li.error))
  end
  add("ForeverDB table exists after loading: " .. tostring(ok))
  add("ForeverDB quest helper detected: " .. tostring(self:QuestHelperLoaded()))

  local globals = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and k:lower():find("foreverdb", 1, true) then
      local info = k .. " = " .. type(v)
      if type(v) == "table" then info = info .. "(" .. count(v) .. ")" end
      globals[#globals + 1] = info
    end
  end
  table.sort(globals)
  add("globals containing 'foreverdb': " .. (#globals > 0 and table.concat(globals, ", ") or "none"))
  for _, g in ipairs(LIBRARY_GLOBALS) do
    if type(_G[g]) == "table" then add("top-level of " .. g .. ": " .. topLevel(_G[g])) end
  end
  add("tables recognised: quest=" .. tostring(self:Table("quest") ~= nil) .. "  item=" .. tostring(self:Table("item") ~= nil))
  -- Problem() points at /archivum db, which is what is running now.
  local verdict = (self:Problem() or ("OK, " .. self:Status())):gsub(" Run /archivum db for details%.$", "")
  add("verdict: " .. verdict)
  emit(lines)
end

-- 0.16: the local cache section for an index built from ForeverDB, or nil
-- (demo data is never kept). Its src covers everything the index is read
-- from, so a new ForeverDB, QuestieDB or Archivum, or a changed name
-- setting, builds it again.
function Data:IndexCache(name)
  if self.demo or not ns.Cache or not self:HasData() then return nil end
  local src = ns.Cache.SourceKey("ForeverDB", "Archivum", "QuestieDB")
    .. "|names " .. tostring(not (ns.db and ns.db.localNames == false))
    .. "|questie " .. tostring(not (ns.db and ns.db.useQuestie == false))
  return ns.Cache:Section(name, src)
end

function Data:SetDemo(on)
  self.demo = on and true or false
  self.token = self.token + 1
  -- A running warm-up waits on callbacks this reset drops: start over.
  self.warm = nil
  self.journal = nil
  self.displays = nil
  self.itemIndex = nil
  self.questIndex = nil
  self.npcIndex = nil
  self.srcBits = nil
  self.zoneBoxes = nil
  self.objDrops, self.objQuests, self.objByName = nil, nil, nil
  self.dungeonCache = nil
  self.profTrainers = nil
  self.recipeSpells = nil
  self.recipeSet, self.recipeItems, self.recipeIndex, self.recipeIndexing = nil, nil, nil, nil
  self.factionRewards = nil
  self.zoneLevels = nil
  self.classSpells, self.classTrainers = nil, nil
  self.mountPreload = nil
  self.npcIndexing = false
  self.npcWaiters = {}
  self.searchIndex, self.searchIndexing, self.searchWaiters = nil, false, {}
  self.dungeons, self.petSpells = nil, nil
  self.zoneList, self.zoneContents, self.factionQuests, self.itemSets = nil, nil, nil, nil
  self.mapRegions = nil
  if ns.MapPins then ns.MapPins:Reset() end
  self.rel = nil
  self.rewardQuests = nil
  self.indexing = false
  self.waiters = {}
end

-- ---------------------------------------------------------------------------
-- relations (built once, on first use)

-- Reads a table that links numeric ids to creature lists (or the other way
-- round, when its keys are "c123" strings) and returns both directions:
--   byKey[numericId]  -> creature ids
--   byEntity[creature] -> numeric ids
function Data:Relation(tableName)
  self.rel = self.rel or {}
  local r = self.rel[tableName]
  if r then return r end
  r = { byKey = {}, byEntity = {}, chance = {} }
  self.rel[tableName] = r

  local t = self:Table(tableName)
  if not t then return r end
  -- 0.16: kept on disk (local cache, "rel.<table>"), rebuilt only when
  -- ForeverDB or Archivum changes: reading it back beats building it.
  local cache = self:IndexCache("rel." .. tableName)
  if cache and cache.complete and type(cache.data.byKey) == "table" then
    self.rel[tableName] = cache.data
    return cache.data
  end
  local paired = PAIRED[tableName]

  local function link(key, npc, chance)
    local a = r.byKey[key]
    if not a then
      a = {}
      r.byKey[key] = a
    end
    a[#a + 1] = npc
    local b = r.byEntity[npc]
    if not b then
      b = {}
      r.byEntity[npc] = b
    end
    b[#b + 1] = key
    if chance then
      local m = r.chance[key]
      if not m then
        m = {}
        r.chance[key] = m
      end
      m[npc] = chance
    end
  end

  for k, v in pairs(t) do
    if type(k) == "string" then
      local npc = k:match("^c(%d+)$")
      if npc then
        npc = tonumber(npc)
        for _, key in ipairs(entityIds(v)) do link(key, npc) end
      end
    else
      local key = tonumber(k)
      if key then
        if paired then
          local ids, chance = pairedIds(v)
          for _, npc in ipairs(ids) do link(key, npc, chance[npc]) end
        else
          for _, npc in ipairs(entityIds(v)) do link(key, npc) end
        end
      end
    end
  end
  if paired then
    -- Best chance first, both ways: an item's sources, a creature's drops.
    local function chanceOf(key, npc)
      local m = r.chance[key]
      return m and m[npc] or 0
    end
    for key, list in pairs(r.byKey) do
      table.sort(list, function(a, b)
        local ca, cb = chanceOf(key, a), chanceOf(key, b)
        if ca ~= cb then return ca > cb end
        return a < b
      end)
    end
    for npc, list in pairs(r.byEntity) do
      table.sort(list, function(a, b)
        local ca, cb = chanceOf(a, npc), chanceOf(b, npc)
        if ca ~= cb then return ca > cb end
        return a < b
      end)
    end
  else
    for _, list in pairs(r.byKey) do table.sort(list) end
    for _, list in pairs(r.byEntity) do table.sort(list) end
  end
  -- Kept only once it is whole (an error above leaves the cache as it was).
  if cache then
    cache.data = r
    ns.Cache:SetComplete("rel." .. tableName, true)
  end
  return r
end

-- Chance, out of 10000, that creature npc drops item; nil when not known.
function Data:DropChance(item, npc)
  local m = self:Relation("drop").chance[item]
  return m and m[npc] or nil
end

-- item id -> quest ids that reward it.
function Data:RewardQuests()
  if self.rewardQuests then return self.rewardQuests end
  local idx = {}
  self.rewardQuests = idx
  local t = self:Table("qrw")
  if t then
    for q, rec in pairs(t) do
      local qid = tonumber(q)
      if qid then
        for _, item in ipairs(rewardItems(rec)) do
          local a = idx[item]
          if not a then
            a = {}
            idx[item] = a
          end
          a[#a + 1] = qid
        end
      end
    end
    for _, list in pairs(idx) do table.sort(list) end
  end
  return idx
end

-- ---------------------------------------------------------------------------
-- zones


-- Returns zone name and map (continent) name for a raw zone value.
function Data:ZoneInfo(zone)
  if type(zone) == "number" then
    if zone < 0 then return "Class and Profession", "Other" end
    -- ForeverDB's area table: { name, continent, parentArea, ... }. A
    -- sub-zone (Northshire Valley) is listed under its zone (Elwynn Forest).
    local areas = self:Table("area")
    local a = areas and row(areas, zone)
    local aid = zone
    if type(a) == "table" then
      for _ = 1, 5 do
        local parent = tonumber(a[3])
        local pa = parent and parent > 0 and row(areas, parent)
        if type(pa) ~= "table" then break end
        a, aid = pa, parent
      end
      if type(a[1]) == "string" and a[1] ~= "" then
        return locName("area", aid, a[1]), Data.ContinentName(a[2])
      end
    end
    local z = ZONES[zone]
    if z then return z[1], z[2] end
    if zone > 0 and C_Map and C_Map.GetAreaInfo then
      local ok, name = pcall(C_Map.GetAreaInfo, zone)
      if ok and type(name) == "string" and name ~= "" then return name, "Other" end
    end
    if zone > 0 then return "Zone " .. zone, "Other" end
  end
  return "Unknown", "Other"
end

-- Dungeon a quest zone belongs to, from dng[areaId] = { name, zoneAreaId, {uiMap, x, y} }.
-- Sub-areas (a room inside the dungeon) walk up the area table. Returns
-- name, entrance zone name; nil when the zone is not a dungeon.
function Data:DungeonOf(zone)
  if type(zone) ~= "number" or zone <= 0 then return nil end
  self.dungeonCache = self.dungeonCache or {}
  local hit = self.dungeonCache[zone]
  if hit == nil then
    hit = false
    local dng, areas = self:Table("dng"), self:Table("area")
    if dng then
      local id = zone
      for _ = 1, 6 do
        local d = row(dng, id)
        if type(d) == "table" and type(d[1]) == "string" then
          local z = tonumber(d[2])
          local where = (z and z > 0) and (self:ZoneInfo(z)) or nil
          hit = { name = d[1], where = where }
          break
        end
        local a = areas and row(areas, id)
        local parent = type(a) == "table" and tonumber(a[3]) or nil
        if not parent or parent <= 0 then break end
        id = parent
      end
    end
    self.dungeonCache[zone] = hit
  end
  if hit then return hit.name, hit.where end
  return nil
end

-- ---------------------------------------------------------------------------
-- Dungeons and raids tab.
--   { instance map id, dng area id, English name, raid }
-- The map id is what spw spawns use inside the instance (checked against
-- the bosses: VanCleef 36, Arugal 33, Onyxia 249, C'Thun 531 ...); the area id
-- keys dng[area] = { name, entrance zone area, { uiMap, x, y (per mille) ... } }.
local INSTANCES = {
  { 389, 2437, "Ragefire Chasm" }, { 43, 718, "Wailing Caverns" }, { 36, 1581, "The Deadmines" },
  { 33, 209, "Shadowfang Keep" }, { 48, 719, "Blackfathom Deeps" }, { 34, 717, "The Stockade" },
  { 90, 133, "Gnomeregan" }, { 47, 491, "Razorfen Kraul" }, { 189, 796, "Scarlet Monastery" },
  { 129, 722, "Razorfen Downs" }, { 70, 1337, "Uldaman" }, { 209, 1176, "Zul'Farrak" },
  { 349, 2100, "Maraudon" }, { 109, 1477, "The Temple of Atal'Hakkar" }, { 230, 1584, "Blackrock Depths" },
  { 229, 1583, "Blackrock Spire" }, { 429, 2557, "Dire Maul" }, { 289, 2057, "Scholomance" },
  { 329, 2017, "Stratholme" },
  { 409, 2717, "Molten Core", true }, { 249, 2159, "Onyxia's Lair", true }, { 469, 2677, "Blackwing Lair", true },
  { 309, 1977, "Zul'Gurub", true }, { 509, 3429, "Ruins of Ahn'Qiraj", true },
  { 531, 3428, "Temple of Ahn'Qiraj", true }, { 533, 3456, "Naxxramas", true },
}
-- A boss drops loot of its own: green or better, at 10%+, from at most
-- BOSS_SOURCES creatures. Trash drops world loot that many creatures share,
-- or instance loot at a few percent (Defias Evoker 4%), and ranks don't help
-- (VanCleef is rank 0 in ForeverDB). Checked offline against ForeverDB
-- 2026-11-27 for Deadmines, RFC, WC, SFK, Stockade, RFK, SM and BRD.
local BOSS_CHANCE = 1000
local BOSS_SOURCES = 3
local LOOT_MIN = 100      -- boss loot shown from 1%

-- Dungeons before raids, then by level, then by name.
function Data.SortDungeons(a, b)
  if a.raid ~= b.raid then return not a.raid end
  if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
  return a.name < b.name
end

-- The instance list with residents, built once (one pass over spw).
function Data:Dungeons()
  if self.dungeons then return self.dungeons end
  local list, byMap, byArea = {}, {}, {}
  local dng = self:Table("dng")
  for _, def in ipairs(INSTANCES) do
    local d = { map = def[1], area = def[2], raid = def[4] and true or false, residents = {}, seen = {} }
    local r = dng and row(dng, d.area)
    d.dngName = (type(r) == "table" and type(r[1]) == "string") and r[1] or def[3]
    d.name = locName("area", d.area, d.dngName)
    if type(r) == "table" then
      local zone = tonumber(r[2])
      if zone and zone > 0 then d.where = (self:ZoneInfo(zone)) end
      local e = r[3]
      if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and type(e[3]) == "number" then
        d.entrance = { ui = e[1], u = e[2] / 1000, v = e[3] / 1000 }
      end
    end
    d.key = "dng:" .. d.map
    list[#list + 1] = d
    byMap[d.map], byArea[d.area] = d, d
  end
  local function add(d, id)
    if not d.seen[id] then
      d.seen[id] = true
      d.residents[#d.residents + 1] = id
    end
  end
  local spw = self:Table("spw")
  if spw then
    for k, v in pairs(spw) do
      local id = type(k) == "string" and tonumber(k:match("^c(%d+)$"))
      if id and type(v) == "table" then
        for _, g in ipairs(v) do
          local d = type(g) == "table" and byMap[g[1]]
          if d then add(d, id) end
        end
      end
    end
  end
  -- Residents ForeverDB places by area (ind) rather than by spawn.
  local ind = self:Table("ind")
  if ind then
    for k, v in pairs(ind) do
      local id = type(k) == "string" and tonumber(k:match("^c(%d+)$")) or tonumber(k)
      local a = type(v) == "table" and tonumber(v[1]) or tonumber(v)
      if id and a and byArea[a] then add(byArea[a], id) end
    end
  end
  -- Level range from the elites (critters and rats would widen it).
  local npcT = self:Table("npc")
  for _, d in ipairs(list) do
    local lo, hi, elo, ehi
    for _, id in ipairs(d.residents) do
      local r = npcT and row(npcT, id)
      local mn, mx, rank = num(field(r, "npc", "minLv")), num(field(r, "npc", "maxLv")), num(field(r, "npc", "rank"))
      if mn > 0 then
        lo, hi = math.min(lo or mn, mn), math.max(hi or mx, mx)
        if rank >= 1 then elo, ehi = math.min(elo or mn, mn), math.max(ehi or mx, mx) end
      end
    end
    d.minLevel, d.maxLevel = elo or lo or 0, ehi or hi or 0
    d.seen = nil
  end
  table.sort(list, Data.SortDungeons)
  self.dungeons = list
  return list
end

-- ---------------------------------------------------------------------------
-- 0.16 dungeon journal (EJ_*): each instance's journal art (the 256x128
-- dungeon button file) and its bosses' journal icons, matched to our
-- instances by map id, else by name. Read once per client build and kept
-- in the local cache (section "journal": data[map] = { ej, art, bosses =
-- { [lower-case name] = icon } }).
-- The journal's selected tier is the game's own state: it is put back
-- after the read, and nothing is read while the journal window is open.

local function lowName(s) return type(s) == "string" and s:lower() or nil end
local function goodFile(f)
  return (type(f) == "number" and f > 0) or (type(f) == "string" and f ~= "")
end

local function readJournal(list)
  local numTiers, selectTier = rawget(_G, "EJ_GetNumTiers"), rawget(_G, "EJ_SelectTier")
  local byIndex = rawget(_G, "EJ_GetInstanceByIndex")
  if not (numTiers and selectTier and byIndex) then
    local miss = {}
    if not numTiers then miss[#miss + 1] = "EJ_GetNumTiers" end
    if not selectTier then miss[#miss + 1] = "EJ_SelectTier" end
    return nil, "no " .. table.concat(miss, ", ") .. " in this client"
  end
  local frame = rawget(_G, "EncounterJournal")
  if type(frame) == "table" and frame.IsShown and frame:IsShown() then return nil, "the journal window was open" end
  local byMap, byName = {}, {}
  -- (Instances only AtlasLoot knows have no map id: the answers are kept by
  -- map id, so they are left out.)
  for _, d in ipairs(list) do
    if d.map ~= nil then
      byMap[d.map] = d
      for _, n in ipairs({ lowName(d.dngName) or false, lowName(d.name) or false }) do
        if n then byName[n] = byName[n] or d end
      end
    end
  end
  local getTier = rawget(_G, "EJ_GetCurrentTier")
  local okT, was = false, nil
  if getTier then okT, was = pcall(getTier) end
  local out = {}
  local function readTier()
    for _, raid in ipairs({ false, true }) do
      for i = 1, 200 do
        local ok, id, name, _, _, button, _, _, _, _, _, mapID = pcall(byIndex, i, raid)
        if not (ok and id) then break end
        local n = lowName(name)
        local d = byMap[tonumber(mapID) or -1] or (n and byName[n])
        if d and not out[d.map] then
          out[d.map] = { ej = id, art = goodFile(button) and button or nil, bosses = {} }
        end
      end
    end
  end
  local okN, tiers = pcall(numTiers)
  local nTiers = okN and tonumber(tiers) or 0
  if nTiers > 0 then
    for t = 1, nTiers do
      if pcall(selectTier, t) then readTier() end
    end
    if okT and tonumber(was) then pcall(selectTier, was) end
  else
    -- (Forever's client lists no tiers: what it shows without one.)
    readTier()
    if next(out) == nil then return nil, "the game's journal is empty (" .. nTiers .. " tiers, no instances)" end
  end
  local encounter, creature = rawget(_G, "EJ_GetEncounterInfoByIndex"), rawget(_G, "EJ_GetCreatureInfo")
  if encounter and creature then
    for _, e in pairs(out) do
      for i = 1, 40 do
        local ok, name, _, encID = pcall(encounter, i, e.ej)
        if not (ok and name) then break end
        local okC, _, cname, _, _, icon = pcall(creature, 1, encID)
        -- Only string names make keys: this client may answer other shapes.
        if okC and goodFile(icon) then
          for _, n in ipairs({ lowName(name) or false, lowName(cname) or false }) do
            if n then e.bosses[n] = icon end
          end
        end
      end
    end
  end
  return out
end

-- The journal's answers by instance map id, or nil (no journal API, or the
-- journal window is open: asked again next time).
function Data:Journal()
  if self.journal ~= nil then return self.journal or nil end
  if not rawget(_G, "EJ_GetInstanceByIndex") then
    self.journal = false
    return nil
  end
  local c = ns.Cache and ns.Cache:Section("journal", "")
  -- (An empty journal is never kept: one was, by a build that read no
  -- tiers at all.)
  if c and c.complete and next(c.data) ~= nil then
    self.journal = c.data
    return c.data
  end
  -- A journal that answers in an unexpected shape must never break the
  -- pages that ask for art: an error means no journal this session.
  local okR, out, why = pcall(readJournal, self:Dungeons())
  if not okR then
    self.journal, self.journalError = false, tostring(out)
    return nil
  end
  -- (Why it wasn't read, for the selftest. An open journal window is asked
  -- again next time; anything else waits for the next session.)
  self.journalWhy = why
  if not out then
    if why ~= "the journal window was open" then self.journal = false end
    return nil
  end
  if next(out) == nil then
    self.journalWhy = self.journalWhy or "no instance in the game's journal matched one of ours"
    if c then ns.Cache:SetComplete("journal", false) end
    self.journal = false
    return nil
  end
  if c then
    for k in pairs(c.data) do c.data[k] = nil end
    for k, v in pairs(out) do c.data[k] = v end
    ns.Cache:SetComplete("journal", true)
  end
  self.journal = out
  return out
end

-- The instance's journal art (a file id or path), or nil.
function Data:JournalArt(d)
  local j = d and self:Journal()
  local e = j and j[d.map]
  return e and e.art or nil
end

-- 0.16: creature id -> display id. ForeverDB has none, so they are learned:
-- every NPC model Archivum loads tells its display id (GetDisplayInfo), and
-- journal bosses come with theirs. Kept in the local cache per client build;
-- list rows then draw a flat portrait from it instead of a model.
function Data:NpcDisplay(npc)
  if self.demo then return nil end
  local c = self.displays
  if c == nil then
    local s = ns.Cache and ns.Cache:Section("display", "")
    c = s and s.data or false
    self.displays = c
  end
  return c and tonumber(c[tonumber(npc) or 0]) or nil
end

function Data:SaveNpcDisplay(npc, display)
  npc, display = tonumber(npc), tonumber(display)
  if self.demo or not npc or not display or display <= 0 then return end
  if self:NpcDisplay(npc) == display then return end
  if self.displays then self.displays[npc] = display end
end

-- A boss's journal icon (a 128x64 portrait file), by the boss's name, or nil.
function Data:JournalBossIcon(d, name)
  local j = d and name and self:Journal()
  local e = j and j[d.map]
  return e and type(e.bosses) == "table" and e.bosses[lowName(name)] or nil
end

-- Bosses found in ForeverDB alone: residents of rank Boss, encounter names,
-- or loot of their own (see BOSS_CHANCE). Ordered by level.
local function detectBosses(self, d)
  local npcT = self:Table("npc")
  local rel = self:Relation("drop")
  local drops, droppers = rel.byEntity, rel.byKey
  local enc = {}
  local et = self:Table("enc")
  if et then
    for _, e in pairs(et) do
      if type(e) == "table" and type(e[1]) == "string" and tonumber(e[2]) == d.map then enc[e[1]:lower()] = true end
    end
  end
  local bosses = {}
  for _, id in ipairs(d.residents) do
    local r = npcT and row(npcT, id)
    if r ~= nil then
      local rank = num(field(r, "npc", "rank"))
      local en = field(r, "npc", "name")
      local items = drops[id] or {}
      local boss = rank == 3 or (type(en) == "string" and enc[en:lower()])
      if not boss then
        for i = 1, math.min(10, #items) do
          local c = self:DropChance(items[i], id)
          if type(c) ~= "number" or c < BOSS_CHANCE then break end
          local it = self:Item(items[i])
          local sources = droppers[items[i]]
          if it and (it.quality or 0) >= 2 and type(sources) == "table" and #sources <= BOSS_SOURCES then
            boss = true
            break
          end
        end
      end
      if boss then
        local loot = {}
        for _, item in ipairs(items) do
          local c = self:DropChance(item, id)
          if type(c) == "number" and c >= LOOT_MIN then loot[#loot + 1] = item end
          if #loot >= 15 then break end
        end
        if #loot == 0 then
          for i = 1, math.min(5, #items) do loot[i] = items[i] end
        end
        bosses[#bosses + 1] = { id = id, name = locName("npc", id, type(en) == "string" and en or ("NPC " .. id)),
                                level = num(field(r, "npc", "maxLv")), rank = rank, loot = loot }
      end
    end
  end
  table.sort(bosses, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    return a.name < b.name
  end)
  return bosses
end

-- Bosses from AtlasLoot's tables, in encounter order, wing by wing. Boss
-- names come from ForeverDB when it knows the NPC (translated), else from
-- AtlasLoot. Tables marked ExtraList (trash, sets, quest rewards) are extras.
local function atlasBosses(self, d)
  local npcT = self:Table("npc")
  local bosses, extras = {}, {}
  local wings = #d.al > 1
  local function entry(t, e)
    local r = e.npc and npcT and row(npcT, e.npc)
    local en = r ~= nil and field(r, "npc", "name") or nil
    local name = (e.npc and type(en) == "string") and locName("npc", e.npc, en) or e.name or ("Boss " .. e.order)
    local loot, groups = {}, {}
    for _, l in ipairs(e.loot) do
      loot[#loot + 1] = l.id
      groups[l.id] = l.group
    end
    return { id = e.npc, npcs = e.npcs, name = name, display = e.display, rare = e.rare,
             level = e.level or (r ~= nil and num(field(r, "npc", "maxLv")) or 0),
             rank = r ~= nil and num(field(r, "npc", "rank")) or 0,
             loot = loot, lootGroup = groups, wing = wings and t.name or nil }
  end
  for _, t in ipairs(d.al) do
    for _, e in ipairs(t.bosses) do bosses[#bosses + 1] = entry(t, e) end
    for _, e in ipairs(t.extras) do extras[#extras + 1] = entry(t, e) end
  end
  return bosses, extras
end

-- Bosses (each with its loot), extra loot tables and quests of one
-- instance, worked out the first time it is opened.
function Data:DungeonDetail(d)
  if d.detail then return d.detail end
  local bosses, extras
  if d.al then bosses, extras = atlasBosses(self, d) end
  if not bosses or #bosses == 0 then bosses = detectBosses(self, d) end
  local quests = {}
  for _, q in ipairs(self:BuildQuestIndex() or {}) do
    if q.dungeon == d.dngName then quests[#quests + 1] = q.id end
  end
  table.sort(quests, function(a, b)
    local qa, qb = self:Quest(a), self:Quest(b)
    local la, lb = qa and qa.level or 0, qb and qb.level or 0
    if la ~= lb then return la < lb end
    return a < b
  end)
  d.detail = { bosses = bosses, extras = extras or {}, quests = quests, atlas = d.al ~= nil }
  return d.detail
end

-- Drop chance (out of 10000) of an item from a boss: ForeverDB first (any
-- of the boss's NPCs), then AtlasLoot's own drop rates (percent).
function Data:BossChance(b, item)
  local ids = b.npcs or { b.id }
  for _, n in ipairs(ids) do
    n = tonumber(n)
    local c = n and self:DropChance(item, n)
    if type(c) == "number" and c > 0 then return c end
  end
  local rate = self.alData and self.alData.rate
  if type(rate) == "table" and rate.GetData then
    for _, n in ipairs(ids) do
      local ok, v = pcall(rate.GetData, rate, tonumber(n), item)
      if ok and tonumber(v) then return math.floor(tonumber(v) * 100 + 0.5) end
    end
  end
  return nil
end

local function normDng(s)
  return type(s) == "string" and s:lower():gsub("^the%s+", ""):gsub("[^%w]", "") or ""
end

-- Your lockout for an instance, from the game: { killed = { [boss name
-- lower] = true }, done, total, reset (seconds) }, or nil when not saved.
function Data:SavedProgress(d)
  if not (GetNumSavedInstances and GetSavedInstanceInfo) then return nil end
  local ok, n = pcall(GetNumSavedInstances)
  if not ok or type(n) ~= "number" then return nil end
  local a, b = d.name:lower(), (d.dngName or d.name):lower()
  local na, nb = normDng(d.name), normDng(d.dngName or d.name)
  for i = 1, n do
    local ok2, name, _, reset, _, locked, extended, _, _, _, _, numEnc, progress, _, instId = pcall(GetSavedInstanceInfo, i)
    local lname = ok2 and type(name) == "string" and name:lower() or nil
    local nname = lname and normDng(lname) or nil
    if ok2 and (locked or extended) and ((d.map and instId == d.map) or lname == a or lname == b
        or (nname and nname ~= "" and (nname == na or nname == nb))) then
      local killed = {}
      for j = 1, tonumber(numEnc) or 0 do
        local ok3, bname, _, isKilled = pcall(GetSavedInstanceEncounterInfo, i, j)
        if ok3 and isKilled and type(bname) == "string" then killed[bname:lower()] = true end
      end
      return { killed = killed, done = tonumber(progress) or 0, total = tonumber(numEnc) or 0, reset = tonumber(reset) }
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- AtlasLoot Forever (optional). Its Dungeons and Raids module gives each
-- instance its bosses in encounter order, display ids for models, the
-- curated loot tables, and Forever's own new dungeons. Only read, and only
-- loaded when the Dungeons tab first opens (Data:AttachAtlasLoot).
--   ItemDB.Storage[module][key] = { name, MapID (area), InstanceID (map),
--     LevelRange { enter, from, to }, LoadDifficulty, ContentType,
--     items = { boss, ... } }
--   boss = { name, npcID (number or list), Level, DisplayIDs { { id } },
--     specialType, ExtraList, [difficulty] = { { slot, itemID }, ... } }
-- A loot row with a string where the item goes is a header ("Forever").
local AL_MODULE = "AtlasLootClassic_DungeonsAndRaids"
local AL_SKIP = { WorldBosses = true }
Data.AL_MODULE = AL_MODULE

local function plain(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:match("^%s*(.-)%s*$")
  return s ~= "" and s or nil
end

local function alLoot(b, diff)
  local rows = diff and b[diff]
  if type(rows) ~= "table" then
    local best
    for k, v in pairs(b) do
      if type(k) == "number" and type(v) == "table" and (not best or k < best) then best = k end
    end
    rows = best and b[best]
  end
  local loot, seen = {}, {}
  if type(rows) ~= "table" then return loot end
  local sorted = {}
  for _, r in ipairs(rows) do
    if type(r) == "table" then sorted[#sorted + 1] = r end
  end
  table.sort(sorted, function(x, y) return (tonumber(x[1]) or 0) < (tonumber(y[1]) or 0) end)
  local header
  for _, r in ipairs(sorted) do
    local id = r[2]
    if type(id) == "number" and id > 0 then
      if not seen[id] then
        seen[id] = true
        loot[#loot + 1] = { id = id, group = header }
      end
    elseif type(id) == "string" and type(r[4]) == "string" then
      header = plain(r[4]) or header
    end
  end
  return loot
end

local function alContent(key, c, raidType)
  local lv = type(c.LevelRange) == "table" and c.LevelRange or {}
  local t = { key = key, name = plain(c.name), map = tonumber(c.InstanceID), area = tonumber(c.MapID),
              enter = tonumber(lv[1]), minLevel = tonumber(lv[2]), maxLevel = tonumber(lv[3]),
              raid = raidType[c.ContentType] or false, bosses = {}, extras = {} }
  for i, b in ipairs(c.items) do
    if type(b) == "table" then
      local ids = type(b.npcID) == "table" and b.npcID or { b.npcID }
      local disp = type(b.DisplayIDs) == "table" and type(b.DisplayIDs[1]) == "table"
        and tonumber(b.DisplayIDs[1][1]) or nil
      local e = { name = plain(b.name), npc = tonumber(ids[1]), npcs = ids, display = disp,
                  level = tonumber(b.Level), rare = b.specialType == "rare", loot = alLoot(b, c.LoadDifficulty), order = i }
      if b.ExtraList then t.extras[#t.extras + 1] = e else t.bosses[#t.bosses + 1] = e end
    end
  end
  return t
end

-- "missing", "off", "combat" (try again later) or the module's tables.
function Data:AtlasLootState()
  if ns.db and ns.db.atlasLoot == false then return "off" end
  local AL = rawget(_G, "AtlasLoot")
  local idb = type(AL) == "table" and AL.ItemDB
  if type(idb) ~= "table" or type(idb.Storage) ~= "table" then return "missing" end
  if self.alData then return "loaded" end
  if self.alData == false then return "nomodule" end
  return "ready"
end

function Data:AtlasLoot()
  if ns.db and ns.db.atlasLoot == false then return nil end
  if self.alData ~= nil then return self.alData or nil end
  if self:AtlasLootState() ~= "ready" then return nil end
  local AL = rawget(_G, "AtlasLoot")
  local idb = AL.ItemDB
  if not idb.Storage[AL_MODULE] then
    -- AtlasLoot's own loader waits out combat; so do we (no cache).
    if ns.CombatPaused() then return nil end
    if type(AL.Loader) == "table" and AL.Loader.LoadModule then pcall(AL.Loader.LoadModule, AL.Loader, AL_MODULE) end
    if not idb.Storage[AL_MODULE] and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, AL_MODULE) end
  end
  local store = idb.Storage[AL_MODULE]
  if type(store) ~= "table" then
    self.alData = false
    return nil
  end
  local raidType = {}
  local ok, types = pcall(store.GetContentTypes, store)
  if ok and type(types) == "table" then
    for i, v in ipairs(types) do
      raidType[i] = type(v) == "table" and type(v[1]) == "string" and v[1]:lower():find("raid", 1, true) ~= nil
    end
  end
  local okv, version = pcall(AL.GetGameVersion, AL)
  version = okv and tonumber(version) or nil
  local list = {}
  for key, c in pairs(store) do
    if type(key) == "string" and not AL_SKIP[key] and type(c) == "table" and type(c.items) == "table"
      and not (version and tonumber(c.gameVersion) and tonumber(c.gameVersion) > version) then
      local okc, t = pcall(alContent, key, c, raidType)
      if okc and t then list[#list + 1] = t end
    end
  end
  table.sort(list, function(x, y)
    if (x.minLevel or 0) ~= (y.minLevel or 0) then return (x.minLevel or 0) < (y.minLevel or 0) end
    return x.key < y.key
  end)
  local dd = AL.Data
  self.alData = { list = list, rate = type(dd) == "table" and dd.Droprate or nil }
  return self.alData
end

-- Instances whose AtlasLoot wings are separate dungeons, each listed on its
-- own under a folding card (instance map ids): Scarlet Monastery
-- (Graveyard, Library, Armory, Cathedral), Dire Maul (East, West, North),
-- Blackrock Spire (Lower, Upper).
local SPLIT_WINGS = { [189] = true, [429] = true, [229] = true }

-- Merges AtlasLoot's tables into the instance list: wings join their
-- instance (by map id, else area id), its level range replaces the one
-- guessed from the elites, and instances only AtlasLoot knows (Forever's
-- new ones) are added with custom = true. Returns how many tables joined.
function Data:AttachAtlasLoot()
  local list = self:Dungeons()
  if list.alDone then return list.alCount end
  local al = self:AtlasLoot()
  if not al then return nil end
  list.alDone = true
  local byMap, byArea, byNorm = {}, {}, {}
  for _, d in ipairs(list) do
    if d.map then byMap[d.map] = d end
    if d.area then byArea[d.area] = d end
    if d.dngName then byNorm[normDng(d.dngName)] = byNorm[normDng(d.dngName)] or d end
    if d.name then byNorm[normDng(d.name)] = byNorm[normDng(d.name)] or d end
  end
  local dng = self:Table("dng")
  local dngByNorm = {}
  for ak, r in pairs(dng or {}) do
    local areaId = tonumber(ak)
    if areaId and type(r) == "table" and type(r[1]) == "string" then
      local nk = normDng(r[1])
      if nk ~= "" and not dngByNorm[nk] then dngByNorm[nk] = { area = areaId, r = r } end
    end
  end
  local n = 0
  local split = {}
  for _, t in ipairs(al.list) do
    local isPlaceholder = #t.bosses == 1 and #t.bosses[1].loot == 0 and #t.extras == 0
      and type(t.bosses[1].name) == "string" and t.bosses[1].name:find("Loot will be updated", 1, true) ~= nil
    local d = (t.map and byMap[t.map]) or (t.area and byArea[t.area]) or (t.name and byNorm[normDng(t.name)])
    if d and isPlaceholder and d.al then
      d = nil -- already have real bosses/loot for this instance; skip duplicate placeholder
    elseif d and d.map and SPLIT_WINGS[d.map] and not d.custom then
      -- A wing that is a dungeon of its own: its own entry, sharing the
      -- instance's place, art and residents, named "<instance> - <wing>".
      local wing = t.name and t.name:match("%s%-%s(.+)$") or t.name or t.key
      local w = { map = d.map, area = d.area, raid = d.raid, residents = d.residents, where = d.where,
                  entrance = d.entrance, dngName = d.dngName, artFile = d.artFile,
                  -- "Dire Maul East" already names its instance; "Library" does not.
                  name = wing:find(d.name, 1, true) and wing or (d.name .. " - " .. wing), key = d.key .. ":" .. t.key,
                  minLevel = d.minLevel, maxLevel = d.maxLevel, wingOf = d,
                  wing = wing, instName = d.name }
      list[#list + 1] = w
      split[d] = true
      d = w
    elseif not d and not (isPlaceholder and t.name and byNorm[normDng(t.name)]) then
      local name = t.name or t.key
      local match = dngByNorm[normDng(name)]
      local area = t.area or (match and match.area)
      d = { area = area, raid = t.raid, residents = {}, custom = true, key = "dng:al:" .. t.key,
            name = name, dngName = name, minLevel = 0, maxLevel = 0 }
      local r = (area and dng and row(dng, area)) or (match and match.r)
      if type(r) == "table" then
        local zone = tonumber(r[2])
        if zone and zone > 0 then d.where = (self:ZoneInfo(zone)) end
        local e = r[3]
        if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and type(e[3]) == "number" then
          d.entrance = { ui = e[1], u = e[2] / 1000, v = e[3] / 1000 }
        end
      end
      list[#list + 1] = d
    end
    if d then
      d.al = d.al or {}
      d.al[#d.al + 1] = t
      if t.enter and t.enter > 0 then d.enterLevel = math.min(d.enterLevel or t.enter, t.enter) end
      if t.minLevel and t.minLevel > 0 then
        local hi = t.maxLevel or t.minLevel
        if d.alRange then
          d.minLevel, d.maxLevel = math.min(d.minLevel, t.minLevel), math.max(d.maxLevel, hi)
        else
          d.minLevel, d.maxLevel, d.alRange = t.minLevel, hi, true
        end
      end
      d.detail = nil
      n = n + 1
    end
  end
  -- The whole instance gives way to its wings.
  for i = #list, 1, -1 do
    if split[list[i]] then table.remove(list, i) end
  end
  table.sort(list, Data.SortDungeons)
  list.alCount = n
  return n
end

-- ---------------------------------------------------------------------------
-- Zone pages (Inspector kind "zone", id = uiMap id of a zone or city).
--   umaa row [3] is the zone's area id, the one quests use.

-- { ui, area, name, continent } for every zone map, smallest first.
function Data:ZoneList()
  if self.zoneList then return self.zoneList end
  local list, byUi, byName, byArea = {}, {}, {}, {}
  local t = self:Table("umaa")
  local seen = {}
  for _, reg in ipairs(self:MapRegions().zones) do
    if not seen[reg.ui] then
      seen[reg.ui] = true
      local area
      if t then
        for _, a in pairs(t) do
          if type(a) == "table" and tonumber(a[1]) == reg.ui then area = tonumber(a[3]) break end
        end
      end
      local z = { ui = reg.ui, area = area, name = self:UiMapName(reg.ui), continent = Data.ContinentName(reg.map),
                  map = reg.map }
      list[#list + 1] = z
      byUi[reg.ui] = z
      byName[z.name:lower()] = z
      local u = self:Table("umap")
      local en = u and row(u, reg.ui)
      if type(en) == "table" and type(en[1]) == "string" then byName[en[1]:lower()] = byName[en[1]:lower()] or z end
      if area and area > 0 then byArea[area] = z end
    end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  self.zoneList = list
  self.zoneByUi, self.zoneByName, self.zoneByArea = byUi, byName, byArea
  return list
end

function Data:Zone(ui)
  self:ZoneList()
  return self.zoneByUi[ui]
end

-- A zone named in a page (quest zone, NPC location), or nil.
function Data:ZoneByName(name)
  if type(name) ~= "string" then return nil end
  self:ZoneList()
  return self.zoneByName[name:lower()]
end

-- Everything in one zone: quests (by quest zone area), and the NPCs and
-- objects whose first spawn is there. Built once for all zones (one pass
-- over the quest list and spw), the first time a zone page opens.
function Data:ZoneContents(ui)
  if not self.zoneContents then
    local by = {}
    self.zoneContents = by
    local function get(u)
      local c = by[u]
      if not c then
        c = { quests = {}, npcs = {}, objects = {} }
        by[u] = c
      end
      return c
    end
    self:ZoneList()
    local areas = self:Table("area")
    for _, q in ipairs(self:BuildQuestIndex() or {}) do
      local z = q.zone
      for _ = 1, 6 do
        if type(z) ~= "number" or z <= 0 then break end
        local zone = self.zoneByArea[z]
        if zone then
          local c = get(zone.ui)
          c.quests[#c.quests + 1] = q.id
          break
        end
        local a = areas and row(areas, z)
        z = type(a) == "table" and tonumber(a[3]) or nil
      end
    end
    local spw = self:Table("spw")
    if spw then
      for k, v in pairs(spw) do
        local pre, id = nil, nil
        if type(k) == "string" then pre, id = k:match("^([co])(%d+)$") end
        id = tonumber(id)
        local g = id and type(v) == "table" and v[1]
        if type(g) == "table" and type(g[1]) == "number" and type(g[2]) == "number" and type(g[3]) == "number" then
          local zui = self:ZoneMapAt(g[1], g[2], g[3])
          if zui then
            local c = get(zui)
            local list = pre == "o" and c.objects or c.npcs
            list[#list + 1] = id
          end
        end
      end
    end
  end
  return self.zoneContents[ui] or { quests = {}, npcs = {}, objects = {} }
end

-- Fishing loot per uiMapId from ForeverDB `fish`: { { id = itemId, chance = n }, ... }.
function Data:ZoneFish(ui)
  if not self.zoneFish then
    local by = {}
    self.zoneFish = by
    local fish = self:Table("fish")
    if fish then
      self:ZoneList()
      local areas = self:Table("area")
      local zoneByUi = {}
      for _, z in ipairs(self.zones or {}) do zoneByUi[z.ui] = z.ui end
      local function resolveUi(areaId)
        local z = tonumber(areaId)
        if not z or z <= 0 then return nil end
        for _ = 1, 6 do
          local zone = self.zoneByArea[z]
          if zone then return zone.ui end
          local a = areas and row(areas, z)
          z = type(a) == "table" and tonumber(a[3]) or nil
          if not z or z <= 0 then break end
        end
        return zoneByUi[tonumber(areaId)]
      end
      local seen = {}
      for k, v in pairs(fish) do
        local zui = resolveUi(k)
        if zui and type(v) == "table" then
          by[zui] = by[zui] or {}
          seen[zui] = seen[zui] or {}
          local list, map = by[zui], seen[zui]
          local function push(item, ch)
            item = tonumber(item)
            if not item or item <= 0 then return end
            ch = type(ch) == "number" and ch or 0
            local prev = map[item]
            if prev then
              if ch > prev.chance then prev.chance = ch end
            else
              local entry = { id = item, chance = ch }
              map[item] = entry
              list[#list + 1] = entry
            end
          end
          if type(v[1]) == "table" then
            for _, e in ipairs(v) do push(e[1] or e.id, e[2] or e.chance) end
          elseif type(v[2]) == "number" and (#v % 2 == 0) then
            for i = 1, #v - 1, 2 do push(v[i], v[i + 1]) end
          else
            for _, item in ipairs(v) do push(item, 0) end
          end
        end
      end
      for _, list in pairs(by) do
        table.sort(list, function(a, b)
          if a.chance ~= b.chance then return a.chance > b.chance end
          return self:Name("item", a.id) < self:Name("item", b.id)
        end)
      end
    end
  end
  return self.zoneFish[ui] or {}
end


-- 0.13: a zone's level range, lo, hi (nil when unknown). The client knows
-- none for Forever's maps (C_Map.GetMapLevels), so it comes from the zone's
-- quests (their levels, the lowest and highest tenth left out so one odd
-- quest doesn't stretch it), else its ordinary NPCs. Cached.
local function trimmedRange(v)
  if #v == 0 then return nil end
  table.sort(v)
  local cut = math.floor(#v / 10)
  return v[1 + cut], v[#v - cut]
end

function Data:ZoneLevels(ui)
  self.zoneLevels = self.zoneLevels or {}
  local hit = self.zoneLevels[ui]
  if hit == nil then
    hit = false
    if C_Map and C_Map.GetMapLevels then
      local ok, a, b = pcall(C_Map.GetMapLevels, ui)
      if ok and tonumber(a) and a > 0 then hit = { a, math.max(a, tonumber(b) or a), "map" } end
    end
    if not hit then
      local c = self:ZoneContents(ui)
      local lv = {}
      for _, qid in ipairs(c.quests) do
        local q = self:Quest(qid)
        if q and q.level > 0 then lv[#lv + 1] = q.level end
      end
      local lo, hi = trimmedRange(lv)
      local from = "quests"
      if not lo or #lv < 4 then
        local npcT, nv = self:Table("npc"), {}
        for _, id in ipairs(c.npcs) do
          local r = row(npcT, id)
          local l, rank = r and num(field(r, "npc", "minLv")), r and field(r, "npc", "rank")
          if l and l > 0 and l < 63 and (rank == nil or rank == 0 or rank == "") then nv[#nv + 1] = l end
        end
        if #nv >= 4 then
          lo, hi = trimmedRange(nv)
          from = "npcs"
        end
      end
      if lo then hit = { lo, hi, from } end
    end
    self.zoneLevels[ui] = hit
  end
  if hit then return hit[1], hit[2], hit[3] end
end
-- ---------------------------------------------------------------------------
-- Faction pages (Inspector kind "faction", id = faction id). Reputation per
-- quest comes from the Questie database (ForeverDB keeps only a few).

-- Run inside the search index's coroutine it pauses every 400 quests, so the
-- first search doesn't freeze the game; called directly (a faction page) it
-- runs in one go. Only a finished scan is kept.
function Data:FactionName(id)
  local n = ns.Questie and ns.Questie.FactionName and ns.Questie.FactionName(id)
  if type(n) == "string" and n ~= "" and n ~= ("Faction " .. tostring(id)) then return n end
  local rfac = self:Table("rfac")
  local fn = rfac and rfac[id]
  if type(fn) == "string" and fn ~= "" then return fn end
  return n or ("Faction " .. tostring(id))
end

function Data:FactionInfo(id)
  local rfaci = self:Table("rfaci")
  local r = rfaci and rfaci[id]
  if type(r) ~= "table" then return nil end
  return { side = r[1], desc = type(r[3]) == "string" and r[3] or nil }
end

function Data:QuestRep(id)
  local out, seen = {}, {}
  local qrep = self:Table("qrep")
  local qr = qrep and qrep[id]
  if type(qr) == "table" then
    for f, v in pairs(qr) do
      local fid, val = tonumber(f), tonumber(v)
      if fid and val and val ~= 0 then
        seen[fid] = true
        out[#out + 1] = { faction = fid, value = val }
      end
    end
  end
  local Q = ns.Questie
  if Q and Q:Available() then
    local rep = Q:Get("Quest", id, "reputationReward")
    if type(rep) == "table" then
      for _, r in ipairs(rep) do
        local fid = type(r) == "table" and tonumber(r[1])
        local val = type(r) == "table" and tonumber(r[2])
        if fid and val and val ~= 0 and not seen[fid] then
          seen[fid] = true
          out[#out + 1] = { faction = fid, value = val }
        end
      end
    end
  end
  table.sort(out, function(a, b) return math.abs(a.value) > math.abs(b.value) end)
  return out
end

function Data:FactionRepSources(id)
  local out = { items = {}, kills = {} }
  local seenItem = {}
  local function addTiered(tbl)
    local t = tbl and tbl[id]
    if type(t) ~= "table" then return end
    for tier, list in pairs(t) do
      if type(list) == "table" then
        for _, iid in ipairs(list) do
          local itemId = tonumber(iid)
          if itemId and not seenItem[itemId] then
            seenItem[itemId] = true
            out.items[#out.items + 1] = { id = itemId, rank = tonumber(tier) }
          end
        end
      end
    end
  end
  addTiered(self:Table("repitem"))
  addTiered(self:Table("kovrep"))
  table.sort(out.items, function(a, b)
    if (a.rank or 99) ~= (b.rank or 99) then return (a.rank or 99) < (b.rank or 99) end
    return a.id < b.id
  end)
  local rk = self:Table("repkill")
  local klist = rk and rk[id]
  if type(klist) == "table" then
    for _, nid in ipairs(klist) do
      local npcId = tonumber(nid)
      if npcId then out.kills[#out.kills + 1] = npcId end
    end
  end
  return out
end

function Data:FactionQuests()
  if self.factionQuests then return self.factionQuests end
  local by, seenPair = {}, {}
  local function add(f, qid, val)
    if not (f and qid and val and val ~= 0) then return end
    local k = f .. ":" .. qid
    if seenPair[k] then return end
    seenPair[k] = true
    local list = by[f]
    if not list then list = {}; by[f] = list end
    list[#list + 1] = { quest = qid, value = val }
  end
  local qrep = self:Table("qrep")
  for qk, qr in pairs(qrep or {}) do
    local qid = tonumber(qk)
    if qid and type(qr) == "table" then
      for fk, v in pairs(qr) do add(tonumber(fk), qid, tonumber(v)) end
    end
  end
  local inCo = coroutine.running() ~= nil
  local Q = ns.Questie
  if Q and Q:Available() then
    local t = self:Table("quest")
    local n = 0
    for k in pairs(t or {}) do
      n = n + 1
      if inCo and n % 400 == 0 then
        coroutine.yield()
        if self.factionQuests then return self.factionQuests end -- finished meanwhile
      end
      local id = tonumber(k)
      local rep = id and Q:Get("Quest", id, "reputationReward")
      if type(rep) == "table" then
        for _, r in ipairs(rep) do
          local f, v = type(r) == "table" and tonumber(r[1]), type(r) == "table" and tonumber(r[2])
          add(f, id, v)
        end
      end
    end
  end
  for _, list in pairs(by) do
    table.sort(list, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return a.quest < b.quest
    end)
  end
  self.factionQuests = self.factionQuests or by
  return self.factionQuests
end

-- Your standing with a faction (name of the standing), or nil.
function Data.FactionStanding(id)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
    if ok and type(d) == "table" and d.reaction then
      local label = _G["FACTION_STANDING_LABEL" .. tostring(d.reaction)]
      return label, d
    end
  end
end


-- ---------------------------------------------------------------------------
-- 0.12 faction rewards: items that need a reputation (ForeverDB item
-- minFaction / minReputation, plus AtlasLoot Forever's Factions module when
-- it is installed), and the vendors that sell them (quartermasters).
-- Returns { byFaction = {[faction] = { items = {id..}, vendors = {npc..} }},
--   item = {[item] = { faction =, rank = }}, vendor = {[npc] = faction} }.
-- rank is the standing index 0-7 (hated .. exalted), nil when unknown.

local AL_FACTIONS = "AtlasLootClassic_Factions"

local function standingRank(name)
  if type(name) ~= "string" then return nil end
  for i = 1, 8 do
    if _G["FACTION_STANDING_LABEL" .. i] == name then return i - 1 end
  end
end

function Data:FactionRewards()
  if self.factionRewards then return self.factionRewards end
  local by, itemRep, vendorOf = {}, {}, {}
  local function add(f, item, rank)
    if not (f and f > 0 and item) then return end
    local e = by[f]
    if not e then
      e = { items = {}, vendors = {}, seen = {} }
      by[f] = e
    end
    if not e.seen[item] then
      e.seen[item] = true
      e.items[#e.items + 1] = item
    end
    local cur = itemRep[item]
    if not cur then
      itemRep[item] = { faction = f, rank = rank }
    elseif cur.faction == f and cur.rank == nil then
      cur.rank = rank
    end
  end
  for k, r in pairs(self:Table("item") or {}) do
    local f = num(field(r, "item", "minFaction"))
    if f > 0 then add(f, tonumber(k), tonumber(field(r, "item", "minReputation"))) end
  end
  -- 0.13: what vendor items' tooltips asked for (StartRepScan).
  local scan = self:RepScanData()
  for item, e in pairs(type(scan) == "table" and scan or {}) do
    if type(e) == "table" then
      local fid = tonumber(e[1]) or 0
      if fid <= 0 and e[3] then fid = self:FactionIdByName(e[3]) or 0 end
      add(fid, tonumber(item), tonumber(e[2]))
    end
  end
  if not (self.repScanState and self.repScanState.running) then self:StartRepScan() end

  -- AtlasLoot Forever's faction tables (loaded out of combat only).
  local complete = true
  local AL = rawget(_G, "AtlasLoot")
  local idb = type(AL) == "table" and AL.ItemDB
  if not (ns.db and ns.db.atlasLoot == false) and type(idb) == "table" and type(idb.Storage) == "table" then
    if not idb.Storage[AL_FACTIONS] then
      if ns.CombatPaused() then
        complete = false
      else
        if type(AL.Loader) == "table" and AL.Loader.LoadModule then pcall(AL.Loader.LoadModule, AL.Loader, AL_FACTIONS) end
        if not idb.Storage[AL_FACTIONS] and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, AL_FACTIONS) end
      end
    end
    for _, c in pairs(type(idb.Storage[AL_FACTIONS]) == "table" and idb.Storage[AL_FACTIONS] or {}) do
      local f = type(c) == "table" and tonumber(c.FactionID)
      if f and type(c.items) == "table" then
        for _, tier in ipairs(c.items) do
          if type(tier) == "table" then
            local rank = standingRank(tier.name)
            for _, set in pairs(tier) do
              if type(set) == "table" then
                for _, e in ipairs(set) do
                  if type(e) == "table" and type(e[2]) == "number" then add(f, e[2], rank) end
                end
              end
            end
          end
        end
      end
    end
  end

  -- 0.14.1 racial mounts: the vendors only sell them to another race at
  -- Exalted with that race's faction, a rule the items don't carry (their
  -- tooltips name only the level and riding skill). A vendor mount counts
  -- by its kind, from its English name: skeletal horses Undercity,
  -- mechanostriders Gnomeregan Exiles, rams Ironforge, sabers Darnassus,
  -- wolves Orgrimmar, raptors Darkspear Trolls, kodos Thunder Bluff,
  -- horses Stormwind.
  local RACIAL = {
    { "skeletal", 68 }, { "mechanostrider", 54 }, { "ram", 47 }, { "saber", 69 }, { "frostsaber", 69 },
    { "nightsaber", 69 }, { "wolf", 76 }, { "raptor", 530 }, { "kodo", 81 }, { "horse", 72 }, { "stallion", 72 },
    { "palomino", 72 }, { "pinto", 72 }, { "mare", 72 },
  }
  local itemT = self:Table("item")
  local MJ = C_MountJournal
  local pending = {}
  local mstat = { vendor = 0, mounts = 0, matched = 0, sample = {} }
  -- The mount's own name (Pinto, Timber Wolf, Gray Kodo) from the mount
  -- journal, which needs no item data loaded; else the item's name (the
  -- library's, or the game's once loaded). nil, true: not known yet.
  local function mountName(item)
    if MJ and MJ.GetMountFromItem then
      local ok, mid = pcall(MJ.GetMountFromItem, item)
      if not (ok and mid) then return nil end
      if MJ.GetMountInfoByID then
        local ok2, n = pcall(MJ.GetMountInfoByID, mid)
        if ok2 and type(n) == "string" and n ~= "" then return n end
      end
    end
    local r = row(itemT, item)
    local n = r and field(r, "item", "name")
    if type(n) == "string" then return n end
    if C_Item and C_Item.GetItemNameByID then
      local ok, gn = pcall(C_Item.GetItemNameByID, item)
      if ok and type(gn) == "string" then return gn end
    end
    return nil, true
  end
  -- 0.15.1: only a race's own mount vendor counts. ForeverDB also lists
  -- test NPCs ("World Mount Vendor", "World Horse Vendor") that sell every
  -- mount, old copies included (two "Horn of the Red Wolf"), and the PvP
  -- officers' war mounts (one of each kind). A race's vendor sells several
  -- mounts of its kind, so a vendor counts for a kind when it sells two or
  -- more of them and is not a "World" test NPC.
  local vendRel = self:Relation("vend").byKey
  local cand, perVendor = {}, {}
  for item in pairs(vendRel) do
    mstat.vendor = mstat.vendor + 1
    local name, later = mountName(item)
    if type(name) == "string" and MJ and MJ.GetMountFromItem then mstat.mounts = mstat.mounts + 1 end
    if type(name) == "string" then
      local low = name:lower()
      for _, k in ipairs(RACIAL) do
        if low:find("%f[%a]" .. k[1] .. "%f[%A]") then
          cand[#cand + 1] = { item, k[2], name }
          for _, npc in ipairs(vendRel[item] or {}) do
            local key = npc .. ":" .. k[2]
            perVendor[key] = (perVendor[key] or 0) + 1
          end
          break
        end
      end
    elseif later and not (MJ and MJ.GetMountFromItem) then
      pending[#pending + 1] = item
    end
  end
  local function raceVendor(npc, f)
    if (perVendor[npc .. ":" .. f] or 0) < 2 then return false end
    local n = self:Name("npc", npc)
    return not (type(n) == "string" and n:find("^World "))
  end
  local mountSeen = {}
  table.sort(cand, function(a, b) return a[1] < b[1] end)
  for _, c in ipairs(cand) do
    local item, f, name = c[1], c[2], c[3]
    local ok = false
    for _, npc in ipairs(vendRel[item] or {}) do
      if raceVendor(npc, f) then ok = true break end
    end
    -- An item another faction already asks for (Winterspring Frostsaber:
    -- Wintersaber Trainers) is not a racial mount.
    local cur = itemRep[item]
    if cur and cur.faction ~= f then ok = false end
    -- One row per mount in the faction list: lower item ID wins deterministically,
    -- while duplicate item IDs still keep their itemRep faction mapping.
    local mid
    if ok and MJ and MJ.GetMountFromItem then
      local okM, m = pcall(MJ.GetMountFromItem, item)
      mid = okM and m or nil
    end
    local mkey = f .. ":" .. tostring(mid or name)
    if ok then
      if not mountSeen[mkey] then
        mountSeen[mkey] = true
        add(f, item, 7)
        mstat.matched = mstat.matched + 1
        if #mstat.sample < 4 then mstat.sample[#mstat.sample + 1] = name end
      elseif not itemRep[item] then
        itemRep[item] = { faction = f, rank = 7 }
      end
      local e = itemRep[item]
      if e and e.faction == f then e.note = "other races" end
    end
  end
  -- No mount journal: load the unnamed vendor items, then build again.
  if #pending > 0 and not self.mountPreload then
    self.mountPreload = true
    for _, item in ipairs(pending) do
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
    end
    C_Timer.After(5, function()
      self.factionRewards = nil
      if ns.RefreshPages then ns.RefreshPages() end
    end)
  end

  -- Who sells them.
  local sellers = self:Relation("vend").byKey
  for f, e in pairs(by) do
    e.seen = nil
    local seenV = {}
    for _, item in ipairs(e.items) do
      for _, npc in ipairs(sellers[item] or {}) do
        if not seenV[npc] then
          seenV[npc] = true
          e.vendors[#e.vendors + 1] = npc
          vendorOf[npc] = vendorOf[npc] or f
        end
      end
    end
    table.sort(e.items, function(a, b)
      local ra, rb = itemRep[a].rank or 99, itemRep[b].rank or 99
      if ra ~= rb then return ra < rb end
      return a < b
    end)
    table.sort(e.vendors)
  end
  local res = { byFaction = by, item = itemRep, vendor = vendorOf, mounts = mstat }
  -- The mount journal answers nothing until the game has set it up: build
  -- again next time rather than keep a list without the racial mounts.
  if MJ and MJ.GetMountFromItem and mstat.mounts == 0 then
    complete = false
    -- Look again shortly and redraw the pages, so the mounts appear by
    -- themselves once the journal is ready.
    if not self.mountRetry then
      self.mountRetry = true
      C_Timer.After(3, function()
        self.mountRetry = nil
        if ns.RefreshPages then ns.RefreshPages() end
      end)
    end
  end
  -- In combat AtlasLoot's part may be missing: build again next time.
  if complete then self.factionRewards = res end
  return res
end


-- ---------------------------------------------------------------------------
-- 0.13 vendor reputation items. ForeverDB only marks some items as needing
-- a reputation; the game's tooltip says it for every one ("Requires
-- Stormwind - Honored"). Every item a vendor sells is read once, in the
-- background (a few per frame, paused in combat, uncached items asked for
-- and read again later), and the answers are kept in the local cache
-- (Cache.lua, section "rep"), so later sessions only read what is new.

local REP_PATTERN
local function repPattern()
  if REP_PATTERN then return REP_PATTERN end
  local fmt = type(_G.ITEM_REQ_REPUTATION) == "string" and _G.ITEM_REQ_REPUTATION or "Requires %s - %s"
  -- "%1$s" (some locales) reads as "%s"; then every magic character is
  -- escaped and each "%s" becomes a capture.
  fmt = fmt:gsub("%%%d%$s", "%%s")
  local parts = {}
  for piece in (fmt .. "%s"):gmatch("(.-)%%s") do
    parts[#parts + 1] = (piece:gsub("[%%%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"))
  end
  REP_PATTERN = "^" .. table.concat(parts, "(.+)") .. "$"
  return REP_PATTERN
end

-- Faction name (as tooltips write it) -> id.
function Data:FactionIdByName(name)
  if not self.factionByName then
    local by = {}
    local function put(id, n)
      if type(n) == "string" and n ~= "" and not by[n] then by[n] = id end
    end
    for id, n in pairs(ns.Questie.FACTION_NAMES or {}) do
      put(id, self:FactionName(id))
      put(id, n)
    end
    for id, n in pairs(self:Table("rfac") or {}) do put(tonumber(id), n) end
    for id in pairs(self:FactionQuests()) do put(id, self:FactionName(id)) end
    self.factionByName = by
  end
  return self.factionByName[name]
end


-- "Requires Stormwind - Honored" -> faction id, standing index (or nil).
function Data:ParseRepLine(text)
  local fname, standing = tostring(text or ""):match(repPattern())
  if not fname then return nil end
  return self:FactionIdByName(fname), standingRank(standing), fname
end
-- 0.16: kept in the local cache (Cache.lua), section "rep": data[item] =
-- { factionId or 0, standing, faction name } or false (read, needs none).
-- Its src is the ForeverDB build: new data keeps the answers and reads
-- only the vendor items not seen yet.
local function repSrc() return ns.Cache.SourceKey("ForeverDB") end

local function scanStore()
  if not (ns.db and ns.Cache) then return nil end
  local s = ns.Cache:Section("rep", repSrc())
  local old = ns.db.repScan
  if type(old) == "table" then
    -- Saves from 0.13-0.15 kept the read in ArchivumDB: move it over once.
    if old.v == 2 and type(old.items) == "table" and type(old.seen) == "table" and next(s.data) == nil then
      for item in pairs(old.seen) do s.data[item] = old.items[item] or false end
    end
    ns.db.repScan = nil
  end
  return s
end

-- The cached read without starting anything: data table or nil.
function Data:RepScanData()
  local s = scanStore()
  return s and s.data
end

-- { running, done, total, found } for the pages.
function Data:RepScanState()
  return self.repScanState or { running = false, done = 0, total = 0, found = 0 }
end

-- The faction and standing an item's tooltip asks for, or false (none), or
-- nil (not loaded yet).
local function readRepLine(id)
  if ns.ItemCached and not ns.ItemCached(id) then return nil end
  local lines = ns.TipLines and ns.TipLines("GetItemByID", id, "SetHyperlink", "item:" .. id) or {}
  if #lines == 0 then return nil end
  local pat = repPattern()
  for i = 2, #lines do
    local t = lines[i][1]
    if ns.IsRetrieving and ns.IsRetrieving(t) then return nil end
    local fname, standing = t:match(pat)
    if fname then return { fname, standing } end
  end
  return false
end

function Data:StartRepScan()
  if self.repScanState and self.repScanState.running then return end
  local store = scanStore()
  if not store or not self:HasData() then return end
  local data = store.data
  if store.complete then
    local n = 0
    for _ in pairs(data) do n = n + 1 end
    self.repScanState = { running = false, done = n, total = n, found = 0 }
    return
  end
  local todo = {}
  for item in pairs(self:Relation("vend").byKey) do
    if data[item] == nil then todo[#todo + 1] = item end
  end
  table.sort(todo)
  local st = { running = true, done = 0, total = #todo, found = 0 }
  self.repScanState = st
  local retry, tries, missed = {}, {}, 0
  local i, token, dirty = 0, self.token, false
  local function finishScan()
    st.running = false
    ns.Cache:SetComplete("rep", missed == 0)
    self.factionRewards = nil
    if ns.RefreshPages then ns.RefreshPages() end
  end
  local function step()
    if self.token ~= token then return end
    if ns.CombatPaused() then return C_Timer.After(2, step) end
    local n = 0
    while n < 24 and i < #todo do
      i = i + 1
      local item = todo[i]
      local r = readRepLine(item)
      if r == nil then
        tries[item] = (tries[item] or 0) + 1
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
        if tries[item] <= 3 then retry[#retry + 1] = item else missed = missed + 1 end
      else
        st.done = st.done + 1
        data[item] = false
        if r then
          -- Kept by name too: a faction the character has not met yet may
          -- only get its id later (FactionIdByName at merge time).
          data[item] = { self:FactionIdByName(r[1]) or 0, standingRank(r[2]), r[1] }
          st.found = st.found + 1
          if st.found % 25 == 1 then dirty = true end
        end
      end
      n = n + 1
    end
    if dirty then
      -- Pages show what was found so far.
      dirty = false
      self.factionRewards = nil
      if ns.RefreshPages then ns.RefreshPages() end
    end
    if i >= #todo and #retry > 0 then
      -- Items the client was still loading: once more, a bit later.
      todo, retry, i = retry, {}, 0
      return C_Timer.After(1.5, step)
    end
    if i >= #todo then return finishScan() end
    C_Timer.After(0.05, step)
  end
  C_Timer.After(1, step)
end

-- ---------------------------------------------------------------------------
-- 0.14 item preload: asks the game for every item ForeverDB lists, a few at
-- a time in the background (paused in combat), so names, icons, tooltips,
-- sell prices and the reputation lines are there when a page wants them.
-- The game keeps what it loads in its own cache between sessions, so only
-- the first run takes long; items it already has are skipped at once.
-- 0.16: no longer an option; it runs once the first-open warm-up (WarmUp)
-- is done. The game's own item cache is its disk cache.

local PRELOAD_BATCH, PRELOAD_GAP = 20, 0.2 -- 100 requests a second

-- { running, asked, cached, total, done } for Options and the selftest.
function Data:PreloadState()
  return self.preload or { running = false, asked = 0, cached = 0, total = 0, done = false }
end

function Data:StartPreload()
  if self.preload or self.demo then return end
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  local t = self:Table("item")
  if not t then return end
  local ids = {}
  for k in pairs(t) do
    local id = tonumber(k)
    if id then ids[#ids + 1] = id end
  end
  table.sort(ids)
  local st = { running = true, asked = 0, cached = 0, total = #ids, done = false, started = GetTime and GetTime() or 0 }
  self.preload = st
  local i, token = 0, self.token
  local function step()
    if self.token ~= token then
      st.running = false
      return
    end
    if ns.CombatPaused() then return C_Timer.After(3, step) end
    local asked = 0
    -- Cached items cost nothing: skip through them, ask for the rest.
    while asked < PRELOAD_BATCH and i < #ids do
      i = i + 1
      local id = ids[i]
      if ns.ItemCached and ns.ItemCached(id) then
        st.cached = st.cached + 1
      else
        pcall(C_Item.RequestLoadItemDataByID, id)
        st.asked = st.asked + 1
        asked = asked + 1
      end
    end
    if i < #ids then return C_Timer.After(PRELOAD_GAP, step) end
    -- Done: give the last answers a moment, then redo what reads item data.
    st.running = false
    C_Timer.After(5, function()
      st.done = true
      self.factionRewards = nil
      if not ns.Cache.IsComplete("rep", repSrc()) then self:StartRepScan() end
      if ns.RefreshPages then ns.RefreshPages() end
    end)
  end
  C_Timer.After(PRELOAD_GAP, step)
end

-- ---------------------------------------------------------------------------
-- 0.16 warm-up: the first time the window opens in a session, everything
-- the pages need is loaded and indexed in one pass (one step a frame,
-- paused in combat), shown in the window's status line. Indexes the local
-- cache holds (relations, NPCs, recipes, reputations, the journal) are
-- read back instead of built; the rest is quicker to build than to load.
-- Then the item preload asks the game for any item it doesn't have yet.

-- { running, done, step, total, label } for the window and the selftest.
function Data:WarmUpState()
  return self.warm or { running = false, done = false, step = 0, total = 0, label = "" }
end

function Data:WarmUp(onChange)
  local st = self.warm
  if st then
    if onChange and st.running and not tContains(st.listeners, onChange) then
      st.listeners[#st.listeners + 1] = onChange
    end
    return st
  end
  if self.demo or not self:HasData() then return nil end
  st = { running = true, done = false, step = 0, total = 0, label = "", errors = {}, listeners = { onChange } }
  self.warm = st
  local token = self.token
  local function waitFor(test, nxt)
    local function poll()
      if test() then return nxt() end
      C_Timer.After(0.1, poll)
    end
    poll()
  end
  local steps = {
    { "Loading the cache", function(nxt)
      if ns.Cache then ns.Cache:Root() end
      nxt()
    end },
    { "Indexing sources", function(nxt)
      for _, name in ipairs({ "drop", "vend", "qg", "qe" }) do self:Relation(name) end
      nxt()
    end },
    { "Indexing quests", function(nxt)
      self:BuildQuestIndex()
      nxt()
    end },
    { "Indexing items", function(nxt) self:EnsureItemIndex(nil, function() nxt() end) end },
    { "Indexing NPCs", function(nxt) self:EnsureNpcIndex(nil, function() nxt() end) end },
    { "Indexing search", function(nxt) self:EnsureSearchIndex(function() nxt() end) end },
    { "Reading dungeons", function(nxt)
      self:Dungeons()
      self:Journal()
      nxt()
    end },
    { "Indexing recipes", function(nxt)
      waitFor(function() return self:RecipeIndex() ~= nil end, nxt)
    end },
    { "Faction rewards", function(nxt)
      self:FactionRewards()
      nxt()
    end },
  }
  st.total = #steps
  local function tell()
    for _, fn in ipairs(st.listeners) do pcall(fn, st) end
  end
  local run
  local function finish()
    st.running, st.done, st.label = false, true, ""
    tell()
    st.listeners = {}
    self:StartPreload()
    if ns.RefreshPages then ns.RefreshPages() end
  end
  run = function()
    if self.token ~= token then
      -- Data changed meanwhile (demo): the next open starts over.
      st.running = false
      self.warm = nil
      return
    end
    if ns.CombatPaused() then return C_Timer.After(1, run) end
    st.step = st.step + 1
    local s = steps[st.step]
    if not s then return finish() end
    st.label = s[1]
    tell()
    local moved = false
    local function nxt()
      if moved then return end
      moved = true
      C_Timer.After(0, run)
    end
    local ok, err = pcall(s[2], nxt)
    if not ok then
      st.errors[#st.errors + 1] = s[1] .. ": " .. tostring(err)
      nxt()
    end
  end
  C_Timer.After(0, run)
  return st
end

-- "Honored" for a standing index 0-7.
function Data.StandingName(rank)
  if not rank then return nil end
  return _G["FACTION_STANDING_LABEL" .. (rank + 1)] or ("Standing " .. rank)
end
-- ---------------------------------------------------------------------------
-- Quest text (description, objectives, completion): qtext[id] = { d =, o =, c = }
-- lives in the ForeverDB_Full library, loaded the first time a quest page
-- asks for it (one short pause, once). Names in your language when the
-- locale library has them.

function Data:LoadFull()
  if type(_G.ForeverDBFull) == "table" then return true end
  if self.fullTried then return false end
  self.fullTried = true
  local fn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
  if fn then pcall(fn, "ForeverDB_Full") end
  return type(_G.ForeverDBFull) == "table"
end

-- ---------------------------------------------------------------------------
-- Entries players never get. ForeverDB_Full's src[kind][id] has one bit per
-- source database that lists the entry (forever-db's merge order: clientloc,
-- client, questie, att, vmangos, cmangos, pfquest, ...). QuestieDB (Forever)
-- and AllTheThings list only what exists in WoW Forever, so an item, quest or
-- NPC that neither knows is a vanilla leftover: OLDRecruit's Belt, <UNUSED>
-- quests, [UNUSED] NPCs, test gear. Developer tags in the English name catch
-- the rest (Questie keeps the <NYI> quests). Objects only get the name check:
-- the two skip most chests, veins and chairs, so the bits would hide real ones.

local SRC_FOREVER_DEF = 8 + 16       -- questie (bit 3), att (bit 4)
local SRC_VANILLA_DEF = 32 + 64 + 128 -- vmangos (5), cmangos (6), pfquest (7)
local SRC_KINDS = { item = true, quest = true, npc = true }
local NAME_FIELD = { item = "name", quest = "title", npc = "name" }
local DEV_NAME = { "^OLD%u", "^OLD ", "%(TEST%)", "%[TEST%]", "^TEST[%s:]", "^TEST$", "^Test[%s:]",
                   "%sTEST$", "%sTEST%s", "^ZZZ", "^zzz", "^TEMP ", "Placeholder", "DO NOT USE",
                   "^Deprecated ", "^Monster %- ", "<NYI>", "%(NYI%)", "<TXT>", "<UNUSED>", "%sUNUSED$",
                   "^Unused ", "<TEST>", "%[UNUSED%]", "%[PH%]", "%(PH%)", "%[DND%]", "%(DND%)",
                   "^DNT[%s:]", "%(DNT%)", "%[DNT%]", "^Neutral Both", "Only GM can see" }

local function srcMasks(s)
  local names = type(s) == "table" and type(s._names) == "table" and s._names
  if not (names and bit and bit.lshift) then return SRC_FOREVER_DEF, SRC_VANILLA_DEF end
  local fMask, vMask = 0, 0
  for idx, name in pairs(names) do
    local b = type(idx) == "number" and bit.lshift(1, idx) or 0
    if name == "questie" or name == "att" then
      fMask = fMask + b
    elseif name == "vmangos" or name == "cmangos" or name == "pfquest" then
      vMask = vMask + b
    end
  end
  return fMask > 0 and fMask or SRC_FOREVER_DEF, vMask > 0 and vMask or SRC_VANILLA_DEF
end

-- src[kind], or false when ForeverDB_Full is missing or its bits are not laid
-- out the way SRC_FOREVER expects (Worn Shortsword is in both, Martin Fury in
-- neither). Loads ForeverDB_Full the first time (the quest pages use it too).
function Data:SourceBits(kind)
  self.srcBits = self.srcBits or {}
  local c = self.srcBits[kind]
  if c ~= nil then return c end
  c = false
  if not self.demo and bit and self:LoadFull() then
    local s = _G.ForeverDBFull.src
    local items = type(s) == "table" and s.item
    local fMask, vMask = srcMasks(s)
    self.srcMaskForever, self.srcMaskVanilla = fMask, vMask
    if type(items) == "table" and bit.band(items[25] or 0, fMask) == fMask
        and bit.band(items[17] or 0, fMask) == 0 and type(s[kind]) == "table" then
      c = s[kind]
    end
  end
  self.srcBits[kind] = c
  return c
end

-- True for an entry players can never get (see above). name is the English
-- name; left out, it is read from the data. kind: item, quest, npc, object.
function Data:IsUnobtainable(kind, id, name)
  if name == nil and NAME_FIELD[kind] then
    local r = row(self:Table(kind), id)
    name = r ~= nil and field(r, kind, NAME_FIELD[kind]) or nil
  end
  if type(name) == "string" then
    for _, p in ipairs(DEV_NAME) do
      if name:find(p) then return true end
    end
  end
  if not SRC_KINDS[kind] then return false end
  local bits = self:SourceBits(kind)
  local m = bits and bits[id]
  local fMask = self.srcMaskForever or SRC_FOREVER_DEF
  return type(m) == "number" and bit.band(m, fMask) == 0
end

-- 0.16: entries new in WoW Forever: listed by its own sources (QuestieDB
-- Forever, AllTheThings) and by none of the vanilla databases (VMaNGOS,
-- cMaNGOS, pfQuest), the same src bits as above. About 5400 NPCs (Dalaran's
-- and Northrend's people, new rares), 800 objects and many items and quests.
local NEW_KIND = { item = "item", quest = "quest", npc = "npc", object = "obj" }

function Data:IsNewInForever(kind, id)
  local k = NEW_KIND[kind]
  local bits = k and self:SourceBits(k)
  local m = bits and bits[tonumber(id) or id]
  local fMask = self.srcMaskForever or SRC_FOREVER_DEF
  local vMask = self.srcMaskVanilla or SRC_VANILLA_DEF
  return type(m) == "number" and bit.band(m, fMask) ~= 0 and bit.band(m, vMask) == 0
end

-- Nothing known yet about where to find it: no spawn for an NPC or object,
-- no source for an item, nobody to start or end a quest.
local function sparse(self, kind, id)
  if kind == "npc" or kind == "object" then
    return self:SpawnPoints(kind == "object" and "o" or "c", id, {}, nil, 1) == 0
  elseif kind == "item" then
    local s = self:ItemSources(id)
    if #s.dropped + #s.reward + #s.sold + #s.objects + #(s.containers or {}) > 0 then return false end
    local ri = self.recipeIndex
    return not (ri and ri.byOutput[id])
  elseif kind == "quest" then
    local q = self:Quest(id, true)
    local qq = q and q.questie
    return not q or (#(q.giver or {}) == 0 and #(q.ender or {}) == 0
      and #(q.startObjects or {}) == 0
      and not (qq and (#(qq.startObjects or {}) > 0 or #(qq.endObjects or {}) > 0)))
  end
  return false
end

-- "New in WoW Forever" (with "data pending" when little is known), or nil.
function Data:ForeverNote(kind, id)
  if self.demo or not self:IsNewInForever(kind, id) then return nil end
  -- (Developer leftovers only Questie keeps, <NYI> quests, are not new.)
  if self:IsUnobtainable(kind, id) then return nil end
  local ok, few = pcall(sparse, self, kind, id)
  local text = ns.T("New in WoW Forever")
  if ok and few then text = text .. "  ·  " .. ns.T("data pending") end
  return text
end
Data.FOREVER_COLOR = { 0.30, 0.80, 0.95 }

-- Hidden from the lists and search unless Options says show everything.
function Data.Hidden(e)
  return (e.unnamed or e.dev) and not ns.db.showAll
end

-- Game text codes: $B new line, $N your name, $C class, $R race, $Gmale:female;.
local function questText(s)
  if type(s) ~= "string" or s == "" then return nil end
  local name = UnitName and UnitName("player") or "you"
  local class = UnitClass and UnitClass("player") or "adventurer"
  local race = UnitRace and UnitRace("player") or "adventurer"
  s = s:gsub("%$[Bb]", "\n"):gsub("%$[Nn]", name):gsub("%$[Cc]", class):gsub("%$[Rr]", race)
  s = s:gsub("%$[Gg]([^:;]*):([^;]*);", "%1")
  return s
end

-- { description =, objectives =, completion = } or nil; loaded = false while
-- the library isn't there yet.
function Data:QuestText(id)
  local full = type(_G.ForeverDBFull) == "table" and _G.ForeverDBFull.qtext
  local r = full and row(full, id)
  local L = _G.ForeverDBLocale
  if type(L) == "table" and type(L.loc) == "table" and GetLocale then
    local cur = GetLocale()
    local byLocale = L.loc[cur] or L.loc[LOC_FALLBACK[cur] or ""]
    local lt = type(byLocale) == "table" and byLocale.qtext
    local lr = lt and row(lt, id)
    if type(lr) == "table" then r = lr end
  end
  if type(r) ~= "table" then return nil, full ~= nil end
  return { description = questText(r.d), objectives = questText(r.o), completion = questText(r.c) }, true
end

-- ---------------------------------------------------------------------------
-- Item sets (Inspector kind "set", Item Sets tab). 0.15.1: from the game
-- client (C_LootJournal.GetItemSets: 174 sets on Forever 1.60.1, each with
-- its pieces), which knows the real sets; ForeverDB's tset table listed no
-- usable ones. tset stays as a fallback for a client without the journal.
-- { [setID] = { id, name, itemLevel, items = { itemID.. }, slots = { [itemID] = invType } } }

local function clientSets()
  local LJ = C_LootJournal
  if not (LJ and LJ.GetItemSets and LJ.GetItemSetItems) then return nil end
  local ok, list = pcall(LJ.GetItemSets)
  if not (ok and type(list) == "table") or #list == 0 then return nil end
  local sets, ofItem = {}, {}
  for _, s in ipairs(list) do
    local id = type(s) == "table" and tonumber(s.setID)
    if id and type(s.name) == "string" and s.name ~= "" then
      local items, slots = {}, {}
      local okP, pieces = pcall(LJ.GetItemSetItems, id)
      for _, p in ipairs(okP and type(pieces) == "table" and pieces or {}) do
        local iid = type(p) == "table" and tonumber(p.itemID)
        if iid and not slots[iid] then
          items[#items + 1] = iid
          slots[iid] = tonumber(p.invType) or 0
          ofItem[iid] = id
        end
      end
      if #items > 0 then
        sets[id] = { id = id, name = s.name, itemLevel = tonumber(s.itemLevel) or 0, items = items, slots = slots }
      end
    end
  end
  return sets, ofItem
end
ns.ClientItemSets = clientSets

function Data:ItemSets()
  if self.itemSets then return self.itemSets end
  local sets, ofItem = {}, {}
  local cs, cOf = clientSets()
  if cs then
    for id, s in pairs(cs) do sets[id] = s end
    for iid, sid in pairs(cOf or {}) do ofItem[iid] = sid end
    self.setsFromClient = true
  end
  local iset = self:Table("iset")
  for k, r in pairs(iset or {}) do
    local id = tonumber(k)
    if id and type(r) == "table" and type(r.n) == "string" and type(r.items) == "table" then
      local existing = sets[id]
      if existing then
        if not existing.bonus and type(r.bonus) == "table" then existing.bonus = r.bonus end
      else
        local items = {}
        for _, it in ipairs(r.items) do
          local iid = tonumber(it)
          if iid then
            items[#items + 1] = iid
            if not ofItem[iid] then ofItem[iid] = id end
          end
        end
        if #items > 0 then
          sets[id] = { id = id, name = r.n, items = items, bonus = r.bonus }
        end
      end
    end
  end
  if not next(sets) then
    if C_LootJournal and C_LootJournal.GetItemSets then
      self.setOfItem = {}
      return {}
    end
    local t = self:Table("tset")
    for k, r in pairs(t or {}) do
      local id = tonumber(k)
      if id and type(r) == "table" and type(r[1]) == "string" and type(r[5]) == "table" then
        local items = {}
        for _, it in ipairs(r[5]) do
          local iid = tonumber(it)
          if iid then
            items[#items + 1] = iid
            ofItem[iid] = id
          end
        end
        sets[id] = { id = id, name = r[1], items = items }
      end
    end
  end
  self.itemSets, self.setOfItem = sets, ofItem
  return sets
end

function Data:ItemSet(id)
  return self:ItemSets()[id]
end

function Data:SetOfItem(item)
  self:ItemSets()
  local s = self.setOfItem[item]
  if s or not self.setsFromClient then return s end
  -- A piece the journal does not list: the item's own set id (16th value).
  local getInfo = C_Item and C_Item.GetItemInfo
  if getInfo then
    local ok, v = pcall(function() return select(16, getInfo(item)) end)
    if ok and type(v) == "number" and self.itemSets[v] then return v end
  end
  return nil
end

-- 0.15.1: the spell an item casts (C_Item.GetItemSpell: potion 118 ->
-- Healing Potion 439), or nil (no spell, or not loaded yet).
function ns.ItemSpell(id)
  local fn = C_Item and C_Item.GetItemSpell
  if not fn then return nil end
  local ok, _, spell = pcall(fn, id)
  if ok and type(spell) == "number" and spell > 0 then return spell end
  -- Not cached yet: ask for it, so the next look has the spell.
  if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return nil
end

-- 0.15.1: the other items that share this item's look (the game's
-- appearance sources), lowest required level first. {} when none or the
-- client can't tell.
function ns.SameAppearance(id)
  local TC = C_TransmogCollection
  if not (TC and TC.GetItemInfo and TC.GetAllAppearanceSources and TC.GetSourceInfo) then return {} end
  local ok, app = pcall(TC.GetItemInfo, id)
  if not (ok and type(app) == "number") then return {} end
  local okS, srcs = pcall(TC.GetAllAppearanceSources, app)
  if not (okS and type(srcs) == "table") then return {} end
  local out, seen = {}, { [id] = true }
  for _, s in ipairs(srcs) do
    local okI, si = pcall(TC.GetSourceInfo, s)
    local iid = okI and type(si) == "table" and tonumber(si.itemID)
    if iid and not seen[iid] then
      seen[iid] = true
      out[#out + 1] = iid
    end
  end
  table.sort(out, function(a, b)
    local ia, ib = Data:Item(a), Data:Item(b)
    local la, lb = ia and ia.level or 0, ib and ib.level or 0
    if la ~= lb then return la < lb end
    return a < b
  end)
  return out
end

-- Word-wrap helper shared across Inspector, Classes, and spell panels.
function ns.TextRows(out, s, width)
  out = out or {}
  if type(s) ~= "string" or s == "" then return out end
  width = width or 84
  for para in (s .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      if #line + #word + 1 > width and line ~= "" then
        out[#out + 1] = line
        line = word
      else
        line = (line == "") and word or (line .. " " .. word)
      end
    end
    out[#out + 1] = line
  end
  while #out > 0 and out[#out] == "" do out[#out] = nil end
  return out
end

local pendingSpells, spellLoadFrame, spellRefreshQueued = {}, nil, false
local function watchSpellLoad(id)
  pendingSpells[id] = true
  if spellLoadFrame or not CreateFrame then return end
  local ok, f = pcall(CreateFrame, "Frame")
  if not ok or not f then return end
  spellLoadFrame = f
  pcall(f.RegisterEvent, f, "SPELL_DATA_LOAD_RESULT")
  f:SetScript("OnEvent", function(_, _, spellID)
    if not pendingSpells[spellID] then return end
    pendingSpells[spellID] = nil
    if not spellRefreshQueued and C_Timer and C_Timer.After then
      spellRefreshQueued = true
      C_Timer.After(0.15, function()
        spellRefreshQueued = false
        if ns.RefreshPages then ns.RefreshPages() end
      end)
    end
  end)
end

-- 0.15.1: a spell's description from the game ("Hurls a fiery ball..."),
-- falling back to seff's triggered spell when the wrapper aura is blank.
function ns.SpellDescription(id, depth)
  local fn = C_Spell and C_Spell.GetSpellDescription
  if not fn then return nil end
  local ok, t = pcall(fn, id)
  if ok and type(t) == "string" and t ~= "" then return t end
  if (depth or 0) == 0 then
    local se = Data:Table("seff")
    local list = se and se[id]
    if type(list) == "table" then
      for _, rec in ipairs(list) do
        local trig = type(rec) == "table" and tonumber(rec[4])
        if trig and trig > 0 and trig ~= id then
          local sub = ns.SpellDescription(trig, 1)
          if sub then return sub end
        end
      end
    end
  end
  if C_Spell.RequestLoadSpellData then
    watchSpellLoad(id)
    pcall(C_Spell.RequestLoadSpellData, id)
  end
  return nil
end

-- The set bonus lines ("(2) Set: +10 Stamina.") from a piece's tooltip, or
-- nil while that piece is still loading. The tooltip greys the bonuses you
-- don't have; here they keep the tooltip's colours.
local function bonusFromDb(self, s)
  if type(s and s.bonus) ~= "table" or #s.bonus == 0 then return nil end
  local sorted = {}
  for _, b in ipairs(s.bonus) do
    if type(b) == "table" and tonumber(b[1]) and tonumber(b[2]) then
      sorted[#sorted + 1] = { pieces = tonumber(b[1]), spell = tonumber(b[2]) }
    end
  end
  if #sorted == 0 then return nil end
  table.sort(sorted, function(a, b) return a.pieces < b.pieces end)
  local out = {}
  for _, b in ipairs(sorted) do
    local desc = ns.SpellDescription and ns.SpellDescription(b.spell)
    if type(desc) ~= "string" or desc == "" then desc = self.SpellName(b.spell) end
    out[#out + 1] = { string.format("(%d) Set: %s", b.pieces, desc) }
  end
  return out
end

function Data:SetBonuses(id)
  local s = self:ItemSet(id)
  local first = s and s.items[1]
  if not first then
    local dbLines = bonusFromDb(self, s)
    return dbLines or {}, true
  end
  if ns.ItemCached and not ns.ItemCached(first) then
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, first) end
    local dbLines = bonusFromDb(self, s)
    if dbLines then return dbLines, true, first end
    return {}, false, first
  end
  local lines = ns.TipLines and ns.TipLines("GetItemByID", first, "SetHyperlink", "item:" .. first) or {}
  local fmt = type(_G.ITEM_SET_BONUS) == "string" and _G.ITEM_SET_BONUS or "Set: %s"
  local prefix = fmt:match("^(.-)%%") or "Set: "
  local out = {}
  for i = 2, #lines do
    local t = lines[i][1]
    if ns.IsRetrieving and ns.IsRetrieving(t) then
      local dbLines = bonusFromDb(self, s)
      if dbLines then return dbLines, true, first end
      return {}, false, first
    end
    if t:find(prefix, 1, true) then out[#out + 1] = lines[i] end
  end
  if #out == 0 then
    local dbLines = bonusFromDb(self, s)
    if dbLines then return dbLines, true, first end
  end
  return out, true, first
end

-- ---------------------------------------------------------------------------
-- normalised records

local function mergeQsrc(self, id, giver)
  local raw = row(self:Table("qsrc"), id)
  if type(raw) ~= "table" then return giver, {} end
  local seenN, seenO, g, objs = {}, {}, {}, {}
  for _, n in ipairs(giver or {}) do
    if not seenN[n] then seenN[n] = true; g[#g + 1] = n end
  end
  for _, v in ipairs(raw) do
    if type(v) == "string" then
      local c = tonumber(v:match("^c(%d+)$"))
      if c and not seenN[c] then
        seenN[c] = true
        g[#g + 1] = c
      else
        local o = tonumber(v:match("^o(%d+)$"))
        if o and not seenO[o] then
          seenO[o] = true
          objs[#objs + 1] = o
        end
      end
    end
  end
  return g, objs
end

-- extra = true also merges what the Questie database knows (pages only, not
-- the browser indexes: those read thousands of records).
function Data:Quest(id, extra)
  local r = row(self:Table("quest"), id)
  local qq = extra and ns.Questie:Quest(id) or nil
  if r == nil then
    if not qq then return nil end
    -- Only Questie knows this quest.
    local g, objs = mergeQsrc(self, id, qq.startNpcs)
    local q = {
      id = id, name = type(qq.name) == "string" and qq.name or ("Quest " .. id),
      level = qq.level or 0, minLevel = math.max(qq.minLevel or 1, 1), zone = qq.zone,
      giver = g, ender = qq.endNpcs, startObjects = objs, rewards = {},
      prev = qq.preSingle[1], next = qq.next, questie = qq,
    }
    q.zoneName, q.mapName = self:ZoneInfo(q.zone)
    return q
  end
  local x = row(self:Table("qx"), id)
  x = type(x) == "table" and x or {}

  local title = field(r, "quest", "title")
  local q = {
    id = id,
    name = locName("quest", id, type(title) == "string" and title or ("Quest " .. id)),
    level = num(field(r, "quest", "level")),
    minLevel = num(field(r, "quest", "minLevel")),
    zone = x[QX_ZONE] or x.zoneOrSort,
    giver = self:Relation("qg").byKey[id] or {},
    ender = self:Relation("qe").byKey[id] or {},
    rewards = rewardItems(row(self:Table("qrw"), id)),
  }
  q.prev = questRef(x[QX_PREV] or x.preQuestSingle)
  q.next = questRef(x[QX_NEXT] or x.nextInChain)
  if qq then
    local U = ns.Questie.Union
    q.giver = U(q.giver, qq.startNpcs)
    q.ender = U(q.ender, qq.endNpcs)
    q.prev = q.prev or qq.preSingle[1]
    q.next = q.next or qq.next
    if q.zone == nil then q.zone = qq.zone end
    q.questie = qq
  end
  q.giver, q.startObjects = mergeQsrc(self, id, q.giver)
  -- No minimum level means the quest can be taken from level 1.
  if q.minLevel <= 0 then q.minLevel = 1 end
  q.zoneName, q.mapName = self:ZoneInfo(q.zone)
  return q
end

-- Ordered linear quest chain passing through id (prev... -> id -> ...next).
function Data:QuestChain(id)
  local seen = { [id] = true }
  local prev, cur, step = {}, id, 0
  while step < 25 do
    step = step + 1
    local q = self:Quest(cur, true)
    local p = q and q.prev
    if not p or p <= 0 or seen[p] then break end
    seen[p] = true
    table.insert(prev, 1, p)
    cur = p
  end
  local chain = {}
  for _, p in ipairs(prev) do chain[#chain + 1] = p end
  chain[#chain + 1] = id
  cur, step = id, 0
  while step < 25 do
    step = step + 1
    local q = self:Quest(cur, true)
    local n = q and q.next
    if not n or n <= 0 or seen[n] then break end
    seen[n] = true
    chain[#chain + 1] = n
    cur = n
  end
  return chain
end

function Data:Item(id)
  local r = row(self:Table("item"), id)
  local name = r ~= nil and field(r, "item", "name") or nil
  if type(name) ~= "string" then
    name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
  end
  if r == nil and name == nil then return nil end

  local quality = field(r, "item", "quality")
  if type(quality) ~= "number" then
    quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id) or 1
  end
  local class, subclass = field(r, "item", "class"), field(r, "item", "subclass")
  local icon = field(r, "item", "icon")

  local typeName, subName = classNames(class, subclass)
  do
    -- 0.16: the client's own icon first. ForeverDB's file id can name an
    -- icon this client doesn't ship, which draws nothing at all; the
    -- client answers from its item records at once, cached or not.
    local _, t, s, _, instIcon, c, sc = ns.GetItemInfoInstant(id)
    icon = instIcon or icon or "Interface\\Icons\\INV_Misc_QuestionMark"
    if not typeName then
      class = class or c
      subclass = subclass or sc
      typeName, subName = classNames(c, sc)
      if not typeName and type(t) == "string" and t ~= "" then
        typeName = t
        subName = (type(s) == "string" and s ~= "") and s or nil
      end
    end
  end

  local skillId = num(field(r, "item", "requiredSkill"))
  local skillRank = num(field(r, "item", "requiredSkillRank"))
  if skillRank == 0 and tonumber(class) == 9 then
    local s, rk = self:TaughtSkill(id)
    if s then
      if skillId == 0 then skillId = s end
      skillRank = rk
    end
  end

  return {
    id = id,
    -- No name anywhere: the lists hide it unless Options says show all.
    unnamed = (name == nil),
    name = locName("item", id, name or ("Item " .. id)),
    quality = quality or 1,
    level = num(field(r, "item", "reqLevel")),
    itemLevel = num(field(r, "item", "itemLevel")),
    icon = icon,
    typeName = typeName,
    subName = subName,
    classId = tonumber(class),
    subclassId = tonumber(subclass),
    inventoryType = num(field(r, "item", "inventoryType")),
    skillId = skillId,
    skillRank = skillRank,
  }
end

-- The profession spell a recipe item teaches (ieff, checked against sla so
-- the generic "learn" spell is skipped), or nil.
function Data:TaughtSpell(id)
  local effects = row(self:Table("ieff"), id)
  if type(effects) ~= "table" then return nil end
  local sla = self:Table("sla")
  for _, e in ipairs(effects) do
    local spell = tonumber(type(e) == "table" and e[1] or e)
    if spell and spell > 0 and row(sla, spell) ~= nil then return spell end
  end
  return nil
end

-- Every spell an item casts or teaches (ieff), in order. Mount items teach
-- the mount's spell, companion items the pet's (55884 is the generic "learn").
function Data:ItemSpells(id)
  local effects = row(self:Table("ieff"), id)
  local out = {}
  if type(effects) ~= "table" then return out end
  for _, e in ipairs(effects) do
    local spell = tonumber(type(e) == "table" and e[1] or e)
    if spell and spell > 0 and spell ~= 55884 then out[#out + 1] = spell end
  end
  return out
end

-- bpet[species] = { creatureId, spellId, icon, ... } read by spell:
-- returns species, creature for a companion spell.
function Data:PetBySpell(spell)
  if not self.petSpells then
    local by = {}
    self.petSpells = by
    local t = self:Table("bpet")
    if t then
      for k, r in pairs(t) do
        local species = tonumber(k)
        if species and type(r) == "table" and tonumber(r[2]) then by[tonumber(r[2])] = { species, tonumber(r[1]) } end
      end
    end
  end
  local hit = self.petSpells[spell]
  if hit then return hit[1], hit[2] end
end

-- Nearest sub-zone name on uiMap ui for normalized coordinates (u, v in 0..1),
-- using ForeverDB.zsub (0..1000 coords), or nil.
function Data:SubZoneAt(ui, u, v)
  if not (ui and u and v) then return nil end
  local zt = self:Table("zsub")
  local subs = zt and zt[tonumber(ui) or ui]
  if type(subs) ~= "table" then return nil end
  local tu, tv = u * 1000, v * 1000
  local bestName, bestD = nil, 8100 -- within ~9% of map width
  for name, pts in pairs(subs) do
    if type(pts) == "table" then
      for i = 1, #pts - 1, 2 do
        local x, y = tonumber(pts[i]), tonumber(pts[i + 1])
        if x and y then
          local dx, dy = x - tu, y - tv
          local d = dx * dx + dy * dy
          if d < bestD then bestName, bestD = name, d end
        end
      end
    end
  end
  return bestName
end

local PET_TYPES = {
  "Humanoid", "Dragonkin", "Flying", "Undead", "Critter",
  "Magic", "Elemental", "Beast", "Aquatic", "Mechanical",
}

function Data:PetInfo(itemId)
  local id = tonumber(itemId)
  if not id then return nil end
  if not self.petByItem then
    local m = {}
    for sp, items in pairs(self:Table("bpitem") or {}) do
      local species = tonumber(sp)
      if species and type(items) == "table" then
        for _, it in ipairs(items) do
          local iid = tonumber(it)
          if iid and not m[iid] then m[iid] = species end
        end
      end
    end
    self.petByItem = m
  end
  local species = self.petByItem[id]
  local creature, spell
  if not species then
    for _, sp in ipairs(self:ItemSpells(id)) do
      local s, c = self:PetBySpell(sp)
      if s then species, creature, spell = s, c, sp break end
    end
  end
  local PJ = _G.C_PetJournal
  if not species and PJ and PJ.GetPetInfoByItemID then
    local r = { pcall(PJ.GetPetInfoByItemID, id) }
    if r[1] and r[2] then
      species = tonumber(r[14]) or tonumber(r[13])
      creature = tonumber(r[5]) or creature
    end
  end
  if not species then return nil end
  local rowB = row(self:Table("bpet"), species)
  local ps = self:Table("petstats")
  local pt = type(rowB) == "table" and tonumber(rowB[4])
  return {
    species = species,
    creature = creature or (type(rowB) == "table" and tonumber(rowB[1])) or nil,
    spell = spell or (type(rowB) == "table" and tonumber(rowB[2])) or nil,
    petType = pt and PET_TYPES[pt] or nil,
    hasStats = ps and ps[species] ~= nil or false,
  }
end

-- forever-db item records carry no skill fields. A recipe item's rank comes
-- from the spell it teaches: ieff[itemId] = { {spellId, ...}, ... } and
-- sla[spellId] = { {skillLine, _, rank, yellow, ...} }. Returns skillLine, rank.
function Data:TaughtSkill(id)
  local effects = row(self:Table("ieff"), id)
  if type(effects) ~= "table" then return nil end
  local sla = self:Table("sla")
  for _, e in ipairs(effects) do
    local spell = type(e) == "table" and e[1] or e
    local rec = row(sla, tonumber(spell))
    local s = type(rec) == "table" and rec[1]
    if type(s) == "table" and num(s[1]) > 0 then
      return num(s[1]), num(s[3])
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- extra detail for the preview panes (read on demand, not for every row)

local INV_TYPES = {
  [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist",
  [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Trinket",
  [13] = "One-Hand", [14] = "Shield", [15] = "Ranged", [16] = "Back", [17] = "Two-Hand",
  [18] = "Bag", [19] = "Tabard", [20] = "Chest", [21] = "Main Hand", [22] = "Off Hand",
  [23] = "Held In Off-hand", [24] = "Ammo", [25] = "Thrown", [26] = "Ranged", [28] = "Relic",
}
local QUALITY_NAMES = { [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare", [4] = "Epic",
                        [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom" }
Data.SKILLS = { [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy",
                [185] = "Cooking", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting",
                [356] = "Fishing", [755] = "Jewelcrafting", [773] = "Inscription", [182] = "Herbalism",
                [186] = "Mining", [393] = "Skinning", [40] = "Poisons" }

-- Classic race / class bit masks (bit = id - 1).
local RACE_BITS = { { 1, "Human" }, { 2, "Orc" }, { 4, "Dwarf" }, { 8, "Night Elf" }, { 16, "Undead" },
                    { 32, "Tauren" }, { 64, "Gnome" }, { 128, "Troll" }, { 512, "Blood Elf" }, { 1024, "Draenei" } }
local CLASS_BITS = { { 1, "Warrior" }, { 2, "Paladin" }, { 4, "Hunter" }, { 8, "Rogue" }, { 16, "Priest" },
                     { 32, "Death Knight" }, { 64, "Shaman" }, { 128, "Mage" }, { 256, "Warlock" },
                     { 512, "Monk" }, { 1024, "Druid" } }

-- A bit mask as a list of names. Empty when nothing is restricted (0 or every bit).
local function maskNames(mask, bits)
  mask = num(mask)
  if mask <= 0 then return {} end
  local out = {}
  for _, b in ipairs(bits) do
    if math.floor(mask / b[1]) % 2 == 1 then out[#out + 1] = b[2] end
  end
  if #out == #bits then return {} end
  return out
end

-- Ids out of an objectives list: { id, id } or { { id, "name" }, ... } or { "c12" }.
local function objectiveIds(v)
  local out, seen = {}, {}
  if type(v) ~= "table" then return out end
  for _, x in ipairs(v) do
    local id = type(x) == "table" and x[1] or x
    id = parseEntity(id)
    if id and id > 0 and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  return out
end

-- { id, id } or { { id, count }, ... } -> { { id = , count = }, ... }
local function itemEntries(group)
  local out = {}
  if type(group) ~= "table" then return out end
  for _, x in ipairs(group) do
    local id = type(x) == "table" and x[1] or x
    local n = type(x) == "table" and tonumber(x[2]) or 1
    if type(id) == "number" and id > 0 then out[#out + 1] = { id = id, count = (n and n > 1) and n or 1 } end
  end
  return out
end

-- Copper as "1g 20s 5c".
function Data.Money(copper)
  copper = math.floor(num(copper))
  if copper <= 0 then return nil end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if c > 0 then out[#out + 1] = c .. "c" end
  return table.concat(out, " ")
end

-- Third level of the Items tree: armor and weapons by equip slot, consumables
-- and recipes by required-level band. Returns label, sort order (or nil).
local SLOT_ORDER = { [1] = 1, [2] = 2, [3] = 3, [16] = 4, [5] = 5, [20] = 5, [4] = 6, [19] = 7, [9] = 8,
                     [10] = 9, [6] = 10, [7] = 11, [8] = 12, [11] = 13, [12] = 14, [14] = 15, [23] = 16 }
local CLASS_ARMOR, CLASS_CONSUMABLE, CLASS_RECIPE = 4, 0, 9
function Data.ItemGroup(item)
  local c = item.classId
  -- 0.16: weapons are not split by slot: the type already says it (a
  -- two-handed sword is two-handed), and the few ForeverDB gives a wrong
  -- or no slot made "One-Hand" and "Other" groups under Two-Handed Swords.
  if c == CLASS_ARMOR then
    local inv = item.inventoryType or 0
    local name = INV_TYPES[inv]
    if not name then return "Other", 99 end
    return name, SLOT_ORDER[inv] or (20 + inv)
  elseif c == CLASS_CONSUMABLE or c == CLASS_RECIPE then
    local lv = item.level or 0
    if lv <= 0 then return "Any level", 0 end
    local lo = math.floor(lv / 10) * 10
    return "Level " .. math.max(lo, 1) .. "-" .. (lo + 9), math.max(lo, 1)
  end
  return nil
end

-- 0.16: numbers to sort items by that ForeverDB doesn't keep: armour, the
-- five stats, weapon DPS and the vendor sell price, read from the game
-- client: { armor, str, agi, sta, int, spi, dps, sell } (missing = nil),
-- or nil while the game hasn't loaded the item (it is asked for; the next
-- look has it). Kept for the session.
local STAT_KEYS = {
  armor = "RESISTANCE0_NAME", str = "ITEM_MOD_STRENGTH_SHORT", agi = "ITEM_MOD_AGILITY_SHORT",
  sta = "ITEM_MOD_STAMINA_SHORT", int = "ITEM_MOD_INTELLECT_SHORT", spi = "ITEM_MOD_SPIRIT_SHORT",
  dps = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
}
function Data:ItemPrice(id)
  local ip = self:Table("iprice")
  local r = ip and ip[id]
  if type(r) ~= "table" then return nil, nil end
  local buy = tonumber(r[1])
  local sell = tonumber(r[2])
  return (buy and buy > 0) and buy or nil, (sell and sell > 0) and sell or nil
end

function Data:VendorLimit(npcId, itemId)
  local vl = self:Table("vlim")
  local n = vl and vl[npcId]
  local r = type(n) == "table" and n[itemId]
  if type(r) ~= "table" then return nil end
  return { stock = tonumber(r[1]) or 1, restock = tonumber(r[2]) or 0 }
end

function Data:IsToy(id)
  local t = self:Table("toy")
  return t and t[id] ~= nil or false
end

function Data:ItemDisplay(id)
  local t = self:Table("idis")
  local v = t and tonumber(t[id])
  return (v and v > 0) and v or nil
end

function Data:ItemStats(id)
  self.itemStats = self.itemStats or {}
  local s = self.itemStats[id]
  if s then return s end
  if ns.ItemCached and not ns.ItemCached(id) then
    return nil
  end
  s = {}
  local getStats = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
  if getStats then
    local ok, st = pcall(getStats, "item:" .. id)
    if ok and type(st) == "table" then
      for k, key in pairs(STAT_KEYS) do s[k] = tonumber(st[key]) end
    end
  end
  local info = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  if info then
    local ok, sell = pcall(function() return select(11, info(id)) end)
    sell = ok and tonumber(sell) or nil
    s.sell = (sell and sell > 0) and sell or nil
  end
  if not s.sell then
    local _, dbSell = self:ItemPrice(id)
    if dbSell then s.sell = dbSell end
  end
  self.itemStats[id] = s
  return s
end

function Data:ItemDetail(id)
  local r = row(self:Table("item"), id)
  local inv = r ~= nil and field(r, "item", "inventoryType") or nil
  local item = self:Item(id)
  return {
    slot = INV_TYPES[inv or -1],
    qualityName = QUALITY_NAMES[item and item.quality or 1] or "Common",
    sources = self:ItemSources(id),
  }
end

function Data:QuestFlags(id)
  local qwk = self:Table("qwk")
  local qgone = self:Table("qgone")
  local qrep = self:Table("qreplaced")
  local repBy = qrep and tonumber(qrep[id])
  return {
    weekly = qwk and qwk[id] ~= nil or false,
    gone = qgone and qgone[id] ~= nil or false,
    replacedBy = (repBy and repBy > 0) and repBy or nil,
  }
end

function Data:QuestDetail(id)
  local x = row(self:Table("qx"), id)
  x = type(x) == "table" and x or {}
  local w = row(self:Table("qrw"), id)
  w = type(w) == "table" and w or {}
  return {
    races = maskNames(x[1], RACE_BITS),
    classes = maskNames(x[2], CLASS_BITS),
    preGroup = (function()
      local out = {}
      if type(x[4]) == "table" then
        for _, v in ipairs(x[4]) do if type(v) == "number" and v > 0 then out[#out + 1] = v end end
      end
      return out
    end)(),
    kill = objectiveIds(x[8]),
    collect = objectiveIds(x[10]),
    objects = {},
    money = num(w[1]),
    xp = num(w[2]),
    choice = itemEntries(w[3]),
    fixed = itemEntries(w[4]),
    rep = self:QuestRep(id),
    flags = self:QuestFlags(id),
  }
end

-- ---------------------------------------------------------------------------
-- 0.15.2 Needed for: the quests that ask for an item, with how many.
-- Neither ForeverDB (qx[10] lists the items only) nor QuestieDB (its third
-- slot is an icon) stores the amount, so it comes from the game while the
-- quest is in your log ("Tough Wolf Meat: 3/8"), else from the objective
-- text ("Bring 8 pieces of Tough Wolf Meat").

-- item -> { quest, ... } from ForeverDB's collect objectives. Built once.
function Data:QuestCollectIndex()
  if self.questCollect then return self.questCollect end
  local idx = {}
  self.questCollect = idx
  local t = self:Table("qx")
  if t then
    for q, x in pairs(t) do
      local qid = tonumber(q)
      if qid and type(x) == "table" then
        for _, item in ipairs(objectiveIds(x[10])) do
          local a = idx[item]
          if not a then
            a = {}
            idx[item] = a
          end
          a[#a + 1] = qid
        end
      end
    end
  end
  return idx
end

local function has(list, x)
  for _, v in ipairs(list or {}) do
    if v == x then return true end
  end
  return false
end

-- The amount in one objective line for an item named name (lower case), or
-- nil. Takes the last number in the same clause before the name: "bring 8
-- pieces of tough wolf meat" -> 8; "bring the gnoll paw" -> 1.
local function amountIn(text, name)
  if type(text) ~= "string" or name == "" then return nil end
  local low = text:lower()
  local at = low:find(name, 1, true)
  -- "Gnoll Paws" holds "gnoll paw"; also try without a trailing "s".
  if not at and #name > 3 and name:sub(-1) == "s" then
    name = name:sub(1, -2)
    at = low:find(name, 1, true)
  end
  if not at then return nil end
  local before = low:sub(math.max(1, at - 40), at - 1):match("[^%.;:,!?]*$") or ""
  local n
  for d in before:gmatch("%d+") do n = tonumber(d) end
  if n and n > 0 then return n end
  -- "bring the X", "a X", "collect 'X'": one.
  if before:find("%f[%a]an? $") or before:find("%f[%a]the $") or before:find("['\"]$") then return 1 end
  return nil
end

-- How many of an item a quest needs: count, have (have only while the quest
-- is in your log), or nil when nothing says.
function ns.QuestItemCount(quest, item)
  local name = Data:Name("item", item)
  name = type(name) == "string" and name:lower() or ""
  local QL = C_QuestLog
  if QL and QL.GetQuestObjectives and name ~= "" then
    local ok, objs = pcall(QL.GetQuestObjectives, quest)
    if ok and type(objs) == "table" then
      for _, o in ipairs(objs) do
        if type(o) == "table" and o.type == "item" and type(o.text) == "string"
            and o.text:lower():find(name, 1, true) and tonumber(o.numRequired) then
          return tonumber(o.numRequired), tonumber(o.numFulfilled)
        end
      end
    end
  end
  local qq = ns.Questie:Quest(quest)
  for _, t in ipairs(qq and qq.objectivesText or {}) do
    local n = amountIn(t, name)
    if n then return n end
  end
  local qt = Data:QuestText(quest)
  return amountIn(qt and qt.objectives, name)
end

-- The quests that need an item: { { quest =, count =, have =, how = } },
-- how "collect" (an objective, the amount when known) or "source" (needed to
-- take or finish it, not an objective). Lowest quest level first.
function Data:ItemNeededFor(id)
  local out, seen = {}, {}
  local showAll = ns.db and ns.db.showAll
  local function add(q, how)
    if seen[q] then return end
    seen[q] = true
    if not showAll and self:IsUnobtainable("quest", q) then return end
    local e = { quest = q, how = how }
    if how == "collect" then e.count, e.have = ns.QuestItemCount(q, id) end
    out[#out + 1] = e
  end
  for _, q in ipairs(self:QuestCollectIndex()[id] or {}) do add(q, "collect") end
  local qi = ns.Questie:Item(id)
  for _, q in ipairs(qi and qi.related or {}) do
    if not seen[q] then
      local qq = ns.Questie:Quest(q)
      if qq and has(qq.collect, id) then
        add(q, "collect")
      elseif qq and has(qq.sourceItems, id) then
        add(q, "source")
      end
    end
  end
  local lv = {}
  for _, e in ipairs(out) do
    local q = self:Quest(e.quest)
    lv[e.quest] = q and q.level or 0
  end
  table.sort(out, function(a, b)
    if lv[a.quest] ~= lv[b.quest] then return lv[a.quest] < lv[b.quest] end
    return a.quest < b.quest
  end)
  return out
end

-- Faction an NPC is friendly to, from the nfac table ("A", "H" or "AH").
local FACTIONS = { A = "Alliance", H = "Horde", AH = "Neutral" }
function Data:NpcFaction(id)
  local t = self:Table("nfac")
  local v = t and (row(t, id) or t["c" .. id])
  if type(v) == "table" then v = v[1] end
  if type(v) == "string" and FACTIONS[v:upper()] then return FACTIONS[v:upper()] end
  return "Other"
end

-- Where NPCs stand. spw[c123] = { { continent, x, y }, ... } holds world
-- coordinates; spf.Zones[uiMapId] = { map, minX, maxX, minY, maxY, ... } holds a
-- bounding box per zone or city. The smallest box around a spawn names its zone.
local WORLD_MAPS = { [0] = "Eastern Kingdoms", [1] = "Kalimdor", [530] = "Outland", [571] = "Northrend" }
local CONTINENT_UI = { [0] = 1415, [1] = 1414 }

-- A continent's name in the client's language (falls back to English).
function Data.ContinentName(map)
  local en = WORLD_MAPS[map]
  if not en then return "Other" end
  local ui = CONTINENT_UI[map]
  return ui and locName("uimap", ui, en) or en
end

-- ---------------------------------------------------------------------------
-- Map positions (Show on Map, waypoints).
--   spw["c123"] / spw["o45"] = { { continent, x1, y1, x2, y2, ... }, ... }
--   umaa[id] = { uiMap, continent, area, uMin, vMin, uMax, vMax,
--                minX, minY, minZ, maxX, maxY, maxZ }   (UiMapAssignment)
--   umap[uiMap] = { name, parent, mapType (2 continent, 3 zone), flags }
-- World x points north and y west, so on a map u = (maxY - y) / (maxY - minY)
-- and v = (maxX - x) / (maxX - minX), scaled into the map's u/v rectangle.

-- Appends { map, x, y, m = meta } for every spawn of "c<id>" or "o<id>".
-- Returns how many were added; stops at limit.
function Data:SpawnPoints(prefix, id, out, meta, limit)
  local spw = self:Table("spw")
  local v = spw and (spw[prefix .. id] or (prefix == "c" and row(spw, id)) or nil)
  local added = 0
  if type(v) ~= "table" then return 0 end
  for _, g in ipairs(v) do
    if type(g) == "table" and type(g[1]) == "number" then
      for i = 2, #g - 1, 2 do
        local x, y = g[i], g[i + 1]
        if type(x) == "number" and type(y) == "number" then
          if limit and #out >= limit then return added end
          out[#out + 1] = { map = g[1], x = x, y = y, m = meta }
          added = added + 1
        end
      end
    end
  end
  return added
end

function Data:MapRegions()
  if self.mapRegions then return self.mapRegions end
  local r = { byUi = {}, zones = {}, count = 0 }
  self.mapRegions = r
  local t, u = self:Table("umaa"), self:Table("umap")
  if not t then return r end
  for _, a in pairs(t) do
    if type(a) == "table" then
      local reg = { ui = tonumber(a[1]), map = a[2], u0 = a[4], v0 = a[5], u1 = a[6], v1 = a[7],
                    minX = a[8], minY = a[9], maxX = a[11], maxY = a[12] }
      local ok = reg.ui and type(reg.map) == "number"
      for _, k in ipairs({ "u0", "v0", "u1", "v1", "minX", "minY", "maxX", "maxY" }) do
        if type(reg[k]) ~= "number" then ok = false end
      end
      if ok and reg.maxX > reg.minX and reg.maxY > reg.minY then
        local m = u and row(u, reg.ui)
        reg.mapType = type(m) == "table" and m[3] or nil
        reg.size = (reg.maxX - reg.minX) * (reg.maxY - reg.minY)
        local list = r.byUi[reg.ui]
        if not list then
          list = {}
          r.byUi[reg.ui] = list
        end
        list[#list + 1] = reg
        r.count = r.count + 1
        if reg.mapType == 3 and reg.u0 == 0 and reg.v0 == 0 and reg.u1 == 1 and reg.v1 == 1 then
          r.zones[#r.zones + 1] = reg
        end
      end
    end
  end
  table.sort(r.zones, function(a, b) return a.size < b.size end)
  return r
end

-- u, v (0..1) of a world position on one region, or nil when outside it.
function Data.RegionPos(reg, map, x, y)
  if reg.map ~= map or x < reg.minX or x > reg.maxX or y < reg.minY or y > reg.maxY then return nil end
  local u = reg.u0 + (reg.u1 - reg.u0) * (reg.maxY - y) / (reg.maxY - reg.minY)
  local v = reg.v0 + (reg.v1 - reg.v0) * (reg.maxX - x) / (reg.maxX - reg.minX)
  return u, v
end

-- u, v of a world position on the given uiMap, or nil.
function Data:MapPos(ui, map, x, y)
  for _, reg in ipairs(self:MapRegions().byUi[ui] or {}) do
    local u, v = Data.RegionPos(reg, map, x, y)
    if u then return u, v end
  end
  return nil
end

-- The smallest zone (or city) map around a world position: ui, u, v.
function Data:ZoneMapAt(map, x, y)
  for _, reg in ipairs(self:MapRegions().zones) do
    local u, v = Data.RegionPos(reg, map, x, y)
    if u then return reg.ui, u, v end
  end
  return nil
end

function Data:UiMapName(ui)
  if C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, ui)
    if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
  end
  local u = self:Table("umap")
  local r = u and row(u, ui)
  if type(r) == "table" and type(r[1]) == "string" then return r[1] end
  return "Map " .. ui
end

function Data:ZoneBoxes()
  if self.zoneBoxes then return self.zoneBoxes end
  local boxes = {}
  self.zoneBoxes = boxes
  local spf = self:Table("spf")
  local zs = spf and spf.Zones
  if type(zs) == "table" then
    for ui, z in pairs(zs) do
      if type(z) == "table" and z.map and z.minX and z.maxX and z.minY and z.maxY then
        boxes[#boxes + 1] = { ui = ui, map = z.map, minX = z.minX, maxX = z.maxX, minY = z.minY, maxY = z.maxY,
                              size = (z.maxX - z.minX) * (z.maxY - z.minY) }
      end
    end
    table.sort(boxes, function(a, b) return a.size < b.size end)
  end
  return boxes
end

function Data:ZoneAt(map, x, y)
  for _, b in ipairs(self:ZoneBoxes()) do
    if b.map == map and x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY then
      return self:UiMapName(b.ui), Data.ContinentName(map)
    end
  end
  return nil
end

-- Zones an NPC is found in: { { name =, map =, n = spawns }, ... }, most spawns first.
-- prefix "o" reads an object's spawns instead.
function Data:NpcZones(id, prefix)
  local out, seen = {}, {}
  local function add(name, map)
    local key = name .. "/" .. map
    local z = seen[key]
    if not z then
      z = { name = name, map = map, n = 0 }
      seen[key] = z
      out[#out + 1] = z
    end
    z.n = z.n + 1
  end
  local spw = self:Table("spw")
  local v
  if spw then
    if prefix then v = spw[prefix .. id] else v = spw["c" .. id] or row(spw, id) end
  end
  if type(v) == "table" then
    for _, sp in ipairs(v) do
      if type(sp) == "table" and type(sp[1]) == "number" and type(sp[2]) == "number" and type(sp[3]) == "number" then
        local name, map = self:ZoneAt(sp[1], sp[2], sp[3])
        add(name or "Unmapped area", name and map or Data.ContinentName(sp[1]))
      end
    end
  end
  if #out == 0 and not prefix then
    -- Dungeon residents: ind["c123"] = { areaId, ... }.
    local t = self:Table("ind")
    local iv = t and (t["c" .. id] or row(t, id))
    if type(iv) == "table" then iv = iv[1] end
    if type(iv) == "number" then
      local name, map = self:ZoneInfo(iv)
      add(name, map)
    end
  end
  table.sort(out, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  return out
end

function Data:NpcZone(id)
  local z = self:NpcZones(id)[1]
  if z then return z.name, z.map end
  return "Unknown location", "Other"
end

-- Profession trainers: spf.ProfessionTrainers[npcId] = skillLineId.
function Data:ProfessionTrainers()
  if self.profTrainers then return self.profTrainers end
  local by = {}
  self.profTrainers = by
  local spf = self:Table("spf")
  local t = spf and spf.ProfessionTrainers
  if type(t) == "table" then
    for npc, skill in pairs(t) do
      npc = tonumber(npc)
      if npc and type(skill) == "number" then
        local a = by[skill]
        if not a then
          a = {}
          by[skill] = a
        end
        a[#a + 1] = npc
      end
    end
    for _, list in pairs(by) do table.sort(list) end
  end
  return by
end

-- Recipe spells taught by trainers, from sla[spellId] = { { skillLine, _, orange, yellow, ... } }.
-- Returns { [skillLine] = { { id =, rank =, yellow = }, ... } } for known professions.
function Data:RecipeSpells()
  if self.recipeSpells then return self.recipeSpells end
  local by = {}
  self.recipeSpells = by
  local t = self:Table("sla")
  if t then
    for spell, rec in pairs(t) do
      local id = tonumber(spell)
      local e = type(rec) == "table" and rec[1]
      if id and type(e) == "table" and Data.SKILLS[e[1]] and num(e[3]) > 0 then
        local a = by[e[1]]
        if not a then
          a = {}
          by[e[1]] = a
        end
        -- sla: { skillLine, minRank, yellowAt, greyAt, ... }; green is half way
        -- (Bolt of Linen 25 / 50 -> orange to 25, yellow 25, green 37, grey 50).
        -- rank / yellow keep their old names for the Professions bands.
        a[#a + 1] = { id = id, rank = num(e[3]), yellow = num(e[4]), yellowAt = num(e[3]), greyAt = num(e[4]) }
      end
    end
  end
  return by
end


-- ---------------------------------------------------------------------------
-- 0.12 cross-links between items and recipes. ForeverDB has no create-item
-- spell effects, so what a recipe makes and needs comes from the game
-- (C_TradeSkillUI.GetRecipeSchematic), read for every trainer recipe in
-- slices the first time a page asks. ns.RefreshPages() redraws when done.

-- Recipe spell -> { skill =, rank = } for every trainer recipe.
function Data:RecipeInfo(spell)
  if not self.recipeSet then
    local set = {}
    for skill, list in pairs(self:RecipeSpells()) do
      for _, r in ipairs(list) do set[r.id] = { skill = skill, rank = r.rank } end
    end
    self.recipeSet = set
  end
  return self.recipeSet[spell]
end

function Data:IsRecipeSpell(spell)
  return self:RecipeInfo(tonumber(spell) or 0) ~= nil
end

local function schematic(spell)
  local T = C_TradeSkillUI
  if not (T and T.GetRecipeSchematic) then return nil end
  local ok, s = pcall(T.GetRecipeSchematic, spell, false)
  return ok and type(s) == "table" and s or nil
end

-- The item a recipe makes, or nil.
function Data:RecipeOutput(spell)
  local idx = self.recipeIndex
  if idx and idx.output[spell] then return idx.output[spell] end
  local s = schematic(spell)
  local out = s and tonumber(s.outputItemID)
  return (out and out > 0) and out or nil
end

-- 0.16: a recipe's icon as the game's trade-skill window shows it: the
-- item it makes (the client's icon for it), else the spell's own icon
-- (enchants make no item). Many trade spells' own icons are placeholders
-- on this client (a blue square, or the WoW logo for a missing file).
function Data:RecipeIcon(spell)
  spell = tonumber(spell)
  if not spell then return nil end
  local out = self:RecipeOutput(spell)
  if out then
    local _, _, _, _, icon = ns.GetItemInfoInstant(out)
    if icon then return icon end
  end
  return Data.SpellIcon(spell)
end

-- { byOutput = {[item] = {spell..}}, byReagent = {[item] = {spell..}},
--   output = {[spell] = item}, spells, read, api }, or nil while it builds.
function Data:RecipeIndex()
  if self.recipeIndex then return self.recipeIndex end
  if self.recipeIndexing then return nil end
  local idx = { byOutput = {}, byReagent = {}, output = {}, spells = 0, read = 0,
                api = (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) and true or false }
  if not idx.api then
    self.recipeIndex = idx
    return idx
  end
  local spells = {}
  for _, list in pairs(self:RecipeSpells()) do
    for _, r in ipairs(list) do spells[#spells + 1] = r.id end
  end
  idx.spells = #spells
  self.recipeIndexing = true
  local token = self.token
  local function add(map, k, v)
    local a = map[k]
    if not a then
      a = {}
      map[k] = a
    end
    if a[#a] ~= v then a[#a + 1] = v end
  end
  -- 0.16: each recipe's answer is kept in the local cache (section
  -- "recipe": data[spell] = { output, reagent, reagent, ... }), so once
  -- every recipe was read the index is built at once. Only answers are
  -- kept: a recipe the game didn't answer for is asked again next session.
  local cache = ns.Cache and ns.Cache:Section("recipe", ns.Cache.SourceKey("ForeverDB"))
  local known = cache and cache.data or {}
  local function answer(spell)
    local a = known[spell]
    if a then return a end
    local s = schematic(spell)
    if not s then
      known[spell] = nil -- (older caches kept false here)
      return false
    end
    a = { tonumber(s.outputItemID) or 0 }
    for _, slot in ipairs(type(s.reagentSlotSchematics) == "table" and s.reagentSlotSchematics or {}) do
      local r = type(slot.reagents) == "table" and slot.reagents[1]
      if r and r.itemID and (slot.reagentType == nil or slot.reagentType == 1 or slot.required) then
        a[#a + 1] = r.itemID
      end
    end
    known[spell] = a
    return a
  end
  local function read(first, last)
    for j = first, last do
      local spell = spells[j]
      local a = answer(spell)
      if a then
        idx.read = idx.read + 1
        local out = a[1]
        if out > 0 then
          idx.output[spell] = out
          add(idx.byOutput, out, spell)
        end
        for k = 2, #a do add(idx.byReagent, a[k], spell) end
      end
    end
  end
  local function finish()
    if cache then ns.Cache:SetComplete("recipe", true) end
    self.recipeIndex, self.recipeIndexing = idx, nil
  end
  if cache and cache.complete then
    read(1, #spells)
    finish()
    return idx
  end
  local i = 0
  local function step()
    if self.token ~= token then return end -- data reloaded meanwhile
    local stop = math.min(#spells, i + 150)
    read(i + 1, stop)
    i = stop
    if i < #spells then
      C_Timer.After(0, step)
    else
      finish()
      if ns.RefreshPages then ns.RefreshPages() end
    end
  end
  C_Timer.After(0, step)
  return nil
end

-- Recipe items (patterns, plans) that teach spell, from ieff.
function Data:RecipeItemsFor(spell)
  if not self.recipeItems then
    local by = {}
    self.recipeItems = by
    local t, sla = self:Table("ieff"), self:Table("sla")
    for k, effects in pairs(t or {}) do
      local item = tonumber(k)
      if item and type(effects) == "table" then
        for _, e in ipairs(effects) do
          local s = tonumber(type(e) == "table" and e[1] or e)
          if s and s > 0 and row(sla, s) ~= nil then
            by[s] = by[s] or {}
            by[s][#by[s] + 1] = item
          end
        end
      end
    end
  end
  return self.recipeItems[spell] or {}
end

-- ---------------------------------------------------------------------------
-- 0.14 class abilities and trainers. sla[spell] = { { skillLine, _, _, _,
-- learn, classMask, _, previousRank } }: a class ability is a spell on one of
-- its class's three tree skill lines with that class's bit (so mounts,
-- languages, weapon skills, pet spells and the rest the game also calls a
-- skill stay out). Trainers: spf.ClassTrainers[npc] = class id, with the
-- level they teach up to in spf.ClassTrainerCaps[npc].

Data.CLASSES = {
  { id = 1, file = "WARRIOR", name = "Warrior", trees = { { 26, "Arms" }, { 256, "Fury" }, { 257, "Protection" } } },
  { id = 2, file = "PALADIN", name = "Paladin", trees = { { 594, "Holy" }, { 267, "Protection" }, { 184, "Retribution" } } },
  { id = 3, file = "HUNTER", name = "Hunter", trees = { { 50, "Beast Mastery" }, { 163, "Marksmanship" }, { 51, "Survival" } } },
  { id = 4, file = "ROGUE", name = "Rogue", trees = { { 253, "Assassination" }, { 38, "Combat" }, { 39, "Subtlety" } } },
  { id = 5, file = "PRIEST", name = "Priest", trees = { { 613, "Discipline" }, { 56, "Holy" }, { 78, "Shadow" } } },
  { id = 7, file = "SHAMAN", name = "Shaman", trees = { { 375, "Elemental" }, { 373, "Enhancement" }, { 374, "Restoration" } } },
  { id = 8, file = "MAGE", name = "Mage", trees = { { 237, "Arcane" }, { 8, "Fire" }, { 6, "Frost" } } },
  { id = 9, file = "WARLOCK", name = "Warlock", trees = { { 355, "Affliction" }, { 354, "Demonology" }, { 593, "Destruction" } } },
  { id = 11, file = "DRUID", name = "Druid", trees = { { 574, "Balance" }, { 134, "Feral Combat" }, { 573, "Restoration" } } },
}

-- The class's name in the client's language.
function Data.ClassName(c)
  local loc = type(_G.LOCALIZED_CLASS_NAMES_MALE) == "table" and _G.LOCALIZED_CLASS_NAMES_MALE[c.file]
  return loc or c.name
end

-- The level a spell is learned at, or nil.
function Data.SpellLevel(id)
  for _, fn in ipairs({ C_Spell and C_Spell.GetSpellLevelLearned, rawget(_G, "GetSpellLevelLearned") }) do
    if fn then
      local ok, lv = pcall(fn, id)
      if ok and type(lv) == "number" and lv > 0 then return lv end
    end
  end
end

-- "Rank 3" (the game's subtext), or nil.
function Data.SpellRank(id)
  if C_Spell and C_Spell.GetSpellSubtext then
    local ok, t = pcall(C_Spell.GetSpellSubtext, id)
    if ok and type(t) == "string" and t ~= "" then return t end
  end
end

-- { byClass = {[classId] = { class =, count =, trees = { { skill, name, abilities } } }},
--   ability = {[spell] = ability} } with ability = { name, class, skill, ranks = {spell..}, top }.
function Data:ClassSpells()
  if self.classSpells then return self.classSpells end
  local byClass, abilityOf = {}, {}
  local treeOf, classByBit = {}, {}
  for _, c in ipairs(Data.CLASSES) do
    classByBit[2 ^ (c.id - 1)] = c
    local e = { class = c, count = 0, trees = {} }
    byClass[c.id] = e
    for _, t in ipairs(c.trees) do
      local tr = { skill = t[1], name = t[2], abilities = {}, byName = {} }
      e.trees[#e.trees + 1] = tr
      treeOf[c.id .. ":" .. t[1]] = tr
    end
  end
  for k, rec in pairs(self:Table("sla") or {}) do
    local spell = tonumber(k)
    local e = spell and type(rec) == "table" and rec[1]
    if type(e) == "table" then
      local c = classByBit[num(e[6])]
      local tr = c and treeOf[c.id .. ":" .. num(e[1])]
      if tr then
        local name = Data.SpellName(spell)
        local a = tr.byName[name]
        if not a then
          a = { name = name, class = c.id, skill = tr.skill, ranks = {} }
          tr.byName[name] = a
          tr.abilities[#tr.abilities + 1] = a
          byClass[c.id].count = byClass[c.id].count + 1
        end
        a.ranks[#a.ranks + 1] = spell
        abilityOf[spell] = a
      end
    end
  end
  -- Ranks low to high (by level learned when the game says, else by id);
  -- the top rank stands for the ability.
  for _, e in pairs(byClass) do
    for _, tr in ipairs(e.trees) do
      tr.byName = nil
      for _, a in ipairs(tr.abilities) do
        local lv = {}
        for _, s in ipairs(a.ranks) do lv[s] = Data.SpellLevel(s) or 0 end
        table.sort(a.ranks, function(x, y)
          if lv[x] ~= lv[y] then return lv[x] < lv[y] end
          return x < y
        end)
        a.top = a.ranks[#a.ranks]
        a.level = lv[a.ranks[1]] > 0 and lv[a.ranks[1]] or nil
      end
      table.sort(tr.abilities, function(x, y)
        local lx, ly = x.level or 99, y.level or 99
        if lx ~= ly then return lx < ly end
        return x.name < y.name
      end)
    end
  end
  self.classSpells = { byClass = byClass, ability = abilityOf }
  return self.classSpells
end

-- Class talent trees and talent nodes from ForeverDB ttab + talent.
function Data:ClassTalents()
  if self.classTalents then return self.classTalents end
  local byClass, bySpell = {}, {}
  local classByBit, tabsById = {}, {}
  for _, c in ipairs(Data.CLASSES) do
    classByBit[2 ^ (c.id - 1)] = c
    byClass[c.id] = { class = c, count = 0, trees = {} }
  end
  for tid, r in pairs(self:Table("ttab") or {}) do
    local tabId = tonumber(tid)
    local c = tabId and type(r) == "table" and classByBit[num(r.cls)]
    if c then
      local tr = { id = tabId, name = r.n or ("Tab " .. tabId), icon = r.icon, order = num(r.order),
                   class = c.id, talents = {} }
      local ce = byClass[c.id]
      ce.trees[#ce.trees + 1] = tr
      tabsById[tabId] = tr
    end
  end
  for tid, r in pairs(self:Table("talent") or {}) do
    local talId = tonumber(tid)
    local tr = talId and type(r) == "table" and tabsById[num(r.tab)]
    local ranks = tr and type(r.ranks) == "table" and r.ranks
    if tr and ranks and #ranks > 0 then
      local cleanRanks = {}
      for _, s in ipairs(ranks) do
        local sid = tonumber(s)
        if sid and sid > 0 then cleanRanks[#cleanRanks + 1] = sid end
      end
      if #cleanRanks > 0 then
        local tal = {
          id = talId, tab = tr.id, class = tr.class, treeName = tr.name,
          tier = num(r.tier) + 1, col = num(r.col) + 1,
          ranks = cleanRanks, top = cleanRanks[#cleanRanks],
          name = Data.SpellName(cleanRanks[1]),
          icon = Data.SpellIcon(cleanRanks[1]) or tr.icon,
        }
        tr.talents[#tr.talents + 1] = tal
        byClass[tr.class].count = byClass[tr.class].count + 1
        for _, sid in ipairs(cleanRanks) do bySpell[sid] = tal end
      end
    end
  end
  for _, ce in pairs(byClass) do
    table.sort(ce.trees, function(a, b)
      if a.order ~= b.order then return a.order < b.order end
      return a.name < b.name
    end)
    for _, tr in ipairs(ce.trees) do
      table.sort(tr.talents, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.col ~= b.col then return a.col < b.col end
        return a.name < b.name
      end)
    end
  end
  self.classTalents = { byClass = byClass, bySpell = bySpell }
  return self.classTalents
end

-- { [classId] = { npc.. } }, and the level a class trainer teaches up to.
function Data:ClassTrainers()
  if self.classTrainers then return self.classTrainers end
  local by = {}
  self.classTrainers = by
  local spf = self:Table("spf")
  for k, cid in pairs(spf and type(spf.ClassTrainers) == "table" and spf.ClassTrainers or {}) do
    local npc, c = tonumber(k), tonumber(cid)
    if npc and c then
      by[c] = by[c] or {}
      by[c][#by[c] + 1] = npc
    end
  end
  for _, list in pairs(by) do table.sort(list) end
  return by
end

function Data:TrainerClass(npc)
  local spf = self:Table("spf")
  local t = spf and spf.ClassTrainers
  return type(t) == "table" and tonumber(t[npc]) or nil
end

function Data:TrainerCap(npc)
  local spf = self:Table("spf")
  local t = spf and spf.ClassTrainerCaps
  return type(t) == "table" and tonumber(t[npc]) or nil
end
function Data.SpellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return "Spell " .. id
end

function Data.SpellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, tex = pcall(C_Spell.GetSpellTexture, id)
    if ok and tex then return tex end
  end
  return nil
end

-- Item drop sources grouped by the zone each creature stands in, best chance
-- first: { { name, map, best, npcs = {ids best first} }, ... }
function Data:FarmZones(itemId)
  local src = self:ItemSources(itemId)
  local zones, list = {}, {}
  for _, npc in ipairs(src.dropped) do
    local name, map = self:NpcZone(npc)
    local key = name .. "/" .. map
    local z = zones[key]
    if not z then
      z = { name = name, map = map, best = 0, npcs = {}, unknown = (name == "Unknown location") }
      zones[key] = z
      list[#list + 1] = z
    end
    z.npcs[#z.npcs + 1] = npc
    local c = src.dropChance[npc]
    if type(c) == "number" and c > z.best then z.best = c end
  end
  table.sort(list, function(a, b)
    if a.unknown ~= b.unknown then return not a.unknown end
    if a.best ~= b.best then return a.best > b.best end
    return a.name < b.name
  end)
  return list, src
end

-- The few fields the NPC browser needs for each row.
function Data:NpcSummary(id)
  local r = row(self:Table("npc"), id)
  if r == nil then return nil end
  local name = field(r, "npc", "name")
  local rank = field(r, "npc", "rank")
  if type(rank) == "number" then rank = RANKS[rank] or "" end
  local zone, map = self:NpcZone(id)
  return {
    id = id,
    name = locName("npc", id, type(name) == "string" and name or ("NPC " .. id)),
    minLevel = num(field(r, "npc", "minLv")),
    maxLevel = num(field(r, "npc", "maxLv")),
    rank = type(rank) == "string" and rank or "",
    faction = self:NpcFaction(id),
    zoneName = zone,
    mapName = map,
  }
end

local SVC_NAMES = {
  v = "Vendor", r = "Repair", t = "Trainer", f = "Flight Master",
  i = "Innkeeper", b = "Banker", a = "Auctioneer", s = "Stable Master",
}

function Data:NpcType(id)
  local ct = self:Table("ctype")
  local r = ct and ct[id]
  return type(r) == "table" and type(r[1]) == "string" and r[1] or nil
end

function Data:NpcServices(id)
  local nsvc = self:Table("nsvc")
  local s = nsvc and nsvc[id]
  if type(s) ~= "string" or s == "" then return {} end
  local out = {}
  for i = 1, #s do
    local label = SVC_NAMES[s:sub(i, i)]
    if label then out[#out + 1] = label end
  end
  return out
end

function Data:NpcEvents(id)
  local ne = self:Table("nevent")
  local ge = self:Table("gevent")
  local list = ne and ne[id]
  if type(list) ~= "table" then return {} end
  local out = {}
  for _, evId in ipairs(list) do
    local name = ge and ge[evId]
    if type(name) == "string" and name ~= "" then out[#out + 1] = name end
  end
  return out
end

function Data:TrainerSpells(npcId)
  local tr = self:Table("trainer")
  local r = tr and tr[npcId]
  if type(r) ~= "table" or type(r.s) ~= "table" then return nil end
  local ts = self:Table("tspell")
  local list = {}
  for sk, v in pairs(r.s) do
    local sid = tonumber(sk)
    if sid and type(v) == "table" then
      local info = ts and ts[sid]
      list[#list + 1] = {
        id = sid,
        cost = tonumber(v[1]) or 0,
        reqSkill = tonumber(v[2]) or 0,
        reqRank = tonumber(v[3]) or 0,
        reqLevel = tonumber(v[4]) or 0,
        name = (type(info) == "table" and type(info.n) == "string") and info.n or nil,
        learn = (type(info) == "table") and tonumber(info.learn) or nil,
        item = (type(info) == "table") and tonumber(info.item) or nil,
      }
    end
  end
  table.sort(list, function(a, b)
    if a.reqLevel ~= b.reqLevel then return a.reqLevel < b.reqLevel end
    return a.id < b.id
  end)
  return list
end

function Data:Npc(id)
  local r = row(self:Table("npc"), id)
  if r == nil then return nil end
  local rank = field(r, "npc", "rank")
  if type(rank) == "number" then rank = RANKS[rank] or "" end
  local name = field(r, "npc", "name")
  local starts = self:Relation("qg").byEntity[id] or {}
  local ends = self:Relation("qe").byEntity[id] or {}
  local n = {
    id = id,
    name = locName("npc", id, type(name) == "string" and name or ("NPC " .. id)),
    subtitle = field(r, "npc", "sub"),
    minLevel = num(field(r, "npc", "minLv")),
    maxLevel = num(field(r, "npc", "maxLv")),
    rank = type(rank) == "string" and rank or "",
    npcType = self:NpcType(id),
    starts = starts,
    ends = ends,
    drops = self:Relation("drop").byEntity[id] or {},
    sells = self:Relation("vend").byEntity[id] or {},
    faction = self:NpcFaction(id),
    zoneName = (self:NpcZone(id)),
    mapName = select(2, self:NpcZone(id)),
    services = self:NpcServices(id),
    events = self:NpcEvents(id),
  }
  local qn = ns.Questie:Npc(id)
  if qn then
    local U = ns.Questie.Union
    n.starts = U(n.starts, qn.starts)
    n.ends = U(n.ends, qn.ends)
    if #n.services == 0 then n.services = qn.services end
    n.faction = qn.friendly
    if (type(n.subtitle) ~= "string" or n.subtitle == "") and type(qn.subName) == "string" then n.subtitle = qn.subName end
    if n.zoneName == "Unknown location" and qn.zone then n.zoneName, n.mapName = self:ZoneInfo(qn.zone) end
    n.questie = true
  end
  return n
end

function Data:Name(kind, id)
  local label
  if kind == "quest" then
    local r = row(self:Table("quest"), id)
    local title = r ~= nil and field(r, "quest", "title") or nil
    if type(title) == "string" then label = locName("quest", id, title) end
  elseif kind == "item" then
    local item = self:Item(id)
    label = item and item.name
  elseif kind == "npc" then
    local r = row(self:Table("npc"), id)
    local n = r ~= nil and field(r, "npc", "name") or nil
    if type(n) == "string" then label = locName("npc", id, n) end
  elseif kind == "object" then
    label = self:ObjectName(id)
  end
  if not label then
    local qk = (kind == "quest" and "Quest") or (kind == "npc" and "Npc") or (kind == "object" and "Object") or nil
    local n = qk and ns.Questie:Get(qk, id, "name")
    if type(n) == "string" and n ~= "" then label = n end
  end
  if not label then
    if kind == "zone" then
      label = self:UiMapName(id)
    elseif kind == "faction" then
      label = self:FactionName(id)
    elseif kind == "set" then
      local s = self:ItemSet(id)
      label = s and s.name
    end
  end
  if label then return label end
  local prefix = kind == "npc" and "NPC" or (kind:sub(1, 1):upper() .. kind:sub(2))
  return prefix .. " " .. tostring(id)
end

function Data:ItemDisenchant(id)
  local item = self:Item(id)
  if not item or (item.classId ~= 2 and item.classId ~= 4) then return {} end
  local q, ilvl = item.quality or 0, item.itemLevel or 0
  if q < 2 or q > 4 or ilvl <= 0 then return {} end
  local drule = self:Table("drule")
  local dloot = self:Table("dloot")
  if not (drule and dloot) then return {} end
  local lootId
  for _, r in pairs(drule) do
    if type(r) == "table" and r[1] == item.classId and (r[2] == -1 or r[2] == item.subclassId)
        and r[3] == q and ilvl >= (r[4] or 0) and ilvl <= (r[5] or 0) then
      lootId = r[6]
      break
    end
  end
  local entries = lootId and dloot[lootId]
  if type(entries) ~= "table" then return {} end
  local out = {}
  for _, e in ipairs(entries) do
    if type(e) == "table" and tonumber(e[1]) then
      out[#out + 1] = {
        id = tonumber(e[1]),
        chance = tonumber(e[2]) or 0,
        min = tonumber(e[3]) or 1,
        max = tonumber(e[4]) or 1,
      }
    end
  end
  table.sort(out, function(a, b)
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.id < b.id
  end)
  return out
end

function Data:ItemContainers()
  if self.itemContainers then return self.itemContainers end
  local byC, ch, byI, ich = {}, {}, {}, {}
  local t = self:Table("idrop")
  for ik, list in pairs(t or {}) do
    local item = tonumber(ik)
    if item and type(list) == "table" then
      for i = 1, #list, 2 do
        local cid, c = tonumber(list[i]), tonumber(list[i + 1]) or 0
        if cid then
          ch[cid] = ch[cid] or {}
          if not ch[cid][item] or c > ch[cid][item] then ch[cid][item] = c end
          ich[item] = ich[item] or {}
          if not ich[item][cid] or c > ich[item][cid] then ich[item][cid] = c end
        end
      end
    end
  end
  for cid, map in pairs(ch) do
    local items = {}
    for iid in pairs(map) do items[#items + 1] = iid end
    table.sort(items, function(a, b)
      if map[a] ~= map[b] then return map[a] > map[b] end
      return a < b
    end)
    byC[cid] = items
  end
  for iid, map in pairs(ich) do
    local cids = {}
    for cid in pairs(map) do cids[#cids + 1] = cid end
    table.sort(cids, function(a, b)
      if map[a] ~= map[b] then return map[a] > map[b] end
      return a < b
    end)
    byI[iid] = cids
  end
  self.itemContainers = { byContainer = byC, chance = ch, byItem = byI, itemChance = ich }
  return self.itemContainers
end

function Data:ItemSources(id)
  local od = self:ObjectDrops()
  local ic = self:ItemContainers()
  local s = {
    dropped = self:Relation("drop").byKey[id] or {},
    dropChance = self:Relation("drop").chance[id] or {},
    reward = self:RewardQuests()[id] or {},
    sold = self:Relation("vend").byKey[id] or {},
    objects = od.byItem[id] or {},
    objectChance = od.itemChance[id] or {},
    containers = ic.byItem[id] or {},
    containerChance = ic.itemChance[id] or {},
    contains = ic.byContainer[id] or {},
    containChance = ic.chance[id] or {},
    related = {},
  }
  local qi = ns.Questie:Item(id)
  if qi then
    -- Questie adds sources forever-db lacks (without drop chances).
    local U = ns.Questie.Union
    s.dropped = U(s.dropped, qi.npcDrops)
    s.objects = U(s.objects, qi.objectDrops)
    s.reward = U(s.reward, qi.questRewards)
    s.sold = U(s.sold, qi.vendors)
    s.containers = U(s.containers, qi.containers)
    s.related = qi.related
    s.startQuest = qi.startQuest
  end
  return s
end

-- ---------------------------------------------------------------------------
-- game objects (chests, herbs, ore veins, quest objects)
--   obj[id]          { name }
--   odrop[id]        { item, chance, item, chance, ... }   chance out of 10000
--   spw["o<id>"]     spawns, same shape as creatures
--   qg / qe          list "o<id>" beside "c<id>" as quest starters / enders

-- odrop both ways: byObject[o] = items (best first), chance[o][item],
-- byItem[item] = objects (best first), itemChance[item][o].
function Data:ObjectDrops()
  if self.objDrops then return self.objDrops end
  local r = { byObject = {}, chance = {}, byItem = {}, itemChance = {} }
  self.objDrops = r
  local t = self:Table("odrop")
  if not t then return r end
  for k, v in pairs(t) do
    local o = tonumber(k)
    if o and type(v) == "table" then
      local items, ch = {}, {}
      for i = 1, #v - 1, 2 do
        local item, c = tonumber(v[i]), v[i + 1]
        if item and type(c) == "number" and ch[item] == nil then
          items[#items + 1] = item
          ch[item] = c
          local a = r.byItem[item]
          if not a then
            a = {}
            r.byItem[item] = a
            r.itemChance[item] = {}
          end
          a[#a + 1] = o
          r.itemChance[item][o] = c
        end
      end
      table.sort(items, function(a, b)
        if ch[a] ~= ch[b] then return ch[a] > ch[b] end
        return a < b
      end)
      r.byObject[o], r.chance[o] = items, ch
    end
  end
  for item, list in pairs(r.byItem) do
    local ch = r.itemChance[item]
    table.sort(list, function(a, b)
      if ch[a] ~= ch[b] then return ch[a] > ch[b] end
      return a < b
    end)
  end
  return r
end

-- Quests an object starts (qg) or ends (qe): { [objectId] = { questId, ... } }.
function Data:ObjectQuests(tableName)
  self.objQuests = self.objQuests or {}
  local by = self.objQuests[tableName]
  if by then return by end
  by = {}
  self.objQuests[tableName] = by
  local t = self:Table(tableName)
  if not t then return by end
  local function add(o, q)
    local a = by[o]
    if not a then
      a = {}
      by[o] = a
    end
    a[#a + 1] = q
  end
  local function objectOf(x)
    if type(x) == "table" then x = x[1] end
    local o = type(x) == "string" and x:match("^o(%d+)$")
    return o and tonumber(o)
  end
  for k, v in pairs(t) do
    local o = objectOf(k)
    if o then
      for _, q in ipairs(entityIds(v)) do add(o, q) end
    elseif tonumber(k) and type(v) == "table" then
      for _, x in ipairs(v) do
        local ob = objectOf(x)
        if ob then add(ob, tonumber(k)) end
      end
    end
  end
  for _, list in pairs(by) do table.sort(list) end
  return by
end

function Data:ObjectName(id)
  local r = row(self:Table("obj"), id)
  local n = type(r) == "table" and r[1] or r
  if type(n) ~= "string" then return nil end
  return locName("obj", id, locName("object", id, n))
end

function Data:ObjectLock(id)
  for _, tbl in ipairs({ "oskill", "lockpicking", "golock", "chestLock" }) do
    local t = self:Table(tbl)
    local v = t and tonumber(t[id])
    if v and v > 0 then return v end
  end
  return nil
end

function Data:ObjectFocus(id)
  local sf = self:Table("sfocus")
  if not sf then return nil end
  local gf = self:Table("gofocus")
  local fid = gf and tonumber(gf[id])
  if fid and sf[fid] then return sf[fid] end
  if not self.objFocus then
    local m = {}
    for fk, objs in pairs(self:Table("sfobj") or {}) do
      local fnum = tonumber(fk)
      if fnum and type(objs) == "table" then
        for _, oid in ipairs(objs) do m[oid] = m[oid] or fnum end
      end
    end
    self.objFocus = m
  end
  fid = self.objFocus[id]
  return fid and sf[fid] or nil
end

function Data:NpcSpells(id)
  local t = self:Table("nspell")
  local raw = t and t[tonumber(id) or id]
  if type(raw) ~= "table" then return {} end
  local out = {}
  for sid, meta in pairs(raw) do
    local s = tonumber(sid)
    if s and s > 0 then
      local name = Data.SpellName(s)
      if not self:IsUnobtainable("spell", s, name) then
        local mode = type(meta) == "table" and meta[1] or nil
        out[#out + 1] = { id = s, name = name, icon = Data.SpellIcon(s), mode = mode }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return out
end

function Data:Object(id)
  local name = self:ObjectName(id)
  local od = self:ObjectDrops()
  local starts = self:ObjectQuests("qg")[id] or {}
  local ends = self:ObjectQuests("qe")[id] or {}
  local qo = ns.Questie:Object(id)
  if not name and not od.byObject[id] and #starts == 0 and #ends == 0 and not qo then return nil end
  local o = {
    id = id,
    name = name or ("Object " .. id),
    drops = od.byObject[id] or {},
    dropChance = od.chance[id] or {},
    starts = starts,
    ends = ends,
    zones = self:NpcZones(id, "o"),
    lock = self:ObjectLock(id),
    focus = self:ObjectFocus(id),
  }
  if qo then
    local U = ns.Questie.Union
    o.starts = U(o.starts, qo.starts)
    o.ends = U(o.ends, qo.ends)
    if not name and type(qo.name) == "string" then o.name = qo.name end
    if #o.zones == 0 and qo.zone then
      local zn, zm = self:ZoneInfo(qo.zone)
      o.zones = { { name = zn, map = zm, n = 1 } }
    end
  end
  return o
end

-- Objects with this name (as shown in the game's tooltip), case-insensitive.
function Data:ObjectsNamed(name)
  if type(name) ~= "string" or name == "" then return {} end
  if not self.objByName then
    local idx = {}
    self.objByName = idx
    local t = self:Table("obj")
    if t then
      for k in pairs(t) do
        local id = tonumber(k)
        local n = id and self:ObjectName(id)
        if n then
          local key = n:lower()
          local a = idx[key]
          if not a then
            a = {}
            idx[key] = a
          end
          a[#a + 1] = id
          -- Also index the English name when a localised one is shown.
          local r = row(t, id)
          local en = type(r) == "table" and r[1] or r
          if type(en) == "string" and en:lower() ~= key then
            local b = idx[en:lower()] or {}
            idx[en:lower()] = b
            b[#b + 1] = id
          end
        end
      end
      for _, list in pairs(idx) do table.sort(list) end
    end
  end
  return self.objByName[name:lower()] or {}
end

-- The object with this name nearest to the player (UnitPosition and spw use
-- the same world coordinates), else the one with the most data.
function Data:NearestObjectNamed(name)
  local ids = self:ObjectsNamed(name)
  if #ids == 0 then ids = ns.Questie:IdsByName("Object", name) or {} end
  if #ids <= 1 then return ids[1] end
  local px, py, inst
  if UnitPosition then
    local ok, a, b, _, d = pcall(UnitPosition, "player")
    if ok and type(a) == "number" and type(b) == "number" then px, py, inst = a, b, d end
  end
  local spw = self:Table("spw")
  local best, bestD
  if px and spw then
    for _, id in ipairs(ids) do
      local v = spw["o" .. id]
      if type(v) == "table" then
        for _, sp in ipairs(v) do
          if type(sp) == "table" and sp[1] == inst and type(sp[2]) == "number" and type(sp[3]) == "number" then
            local dx, dy = sp[2] - px, sp[3] - py
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then best, bestD = id, d end
          end
        end
      end
    end
  end
  if best then return best end
  local od = self:ObjectDrops()
  local function weight(id)
    return #(od.byObject[id] or {}) + #(self:ObjectQuests("qg")[id] or {}) + #(self:ObjectQuests("qe")[id] or {})
  end
  best = ids[1]
  for _, id in ipairs(ids) do
    if weight(id) > weight(best) then best = id end
  end
  return best
end

-- ---------------------------------------------------------------------------
-- indexes used by the browsers

function Data:BuildQuestIndex()
  if self.questIndex then return self.questIndex end
  local src = self:Table("quest")
  if not src then return nil end
  local list = {}
  for k in pairs(src) do
    local id = tonumber(k)
    if id then
      local q = self:Quest(id)
      if q then
        q.key = "quest:" .. id
        q.kind = "quest"
        q.label = q.name
        q.dungeon, q.dungeonWhere = self:DungeonOf(q.zone)
        q.dev = self:IsUnobtainable("quest", id)
        list[#list + 1] = q
      end
    end
  end
  self.questIndex = list
  return list
end

-- Builds the item list in small chunks to avoid a long freeze.
-- Callbacks: onProgress(done, total), onDone(list|nil).
function Data:EnsureItemIndex(onProgress, onDone)
  if self.itemIndex then
    onDone(self.itemIndex)
    return
  end
  local src = self:Table("item")
  if not src then
    onDone(nil)
    return
  end
  self.waiters[#self.waiters + 1] = { progress = onProgress, done = onDone }
  if self.indexing then return end
  self.indexing = true

  local order = {}
  for k in pairs(src) do
    local id = tonumber(k)
    if id then order[#order + 1] = id end
  end
  table.sort(order)

  local list, i, n = {}, 1, #order
  local token = self.token
  local CHUNK = 250

  local function step()
    if token ~= self.token then return end
    local stop = math.min(i + CHUNK - 1, n)
    for j = i, stop do
      local id = order[j]
      local item = self:Item(id)
      if item then
        list[#list + 1] = {
          key = "item:" .. id,
          kind = "item",
          id = id,
          label = item.name,
          type = item.typeName or "Other",
          sub = item.subName or "Other",
          icon = item.icon,
          quality = item.quality,
          color = ns.Quality[item.quality] or ns.Quality[1],
          level = item.level,
          itemLevel = item.itemLevel,
          unnamed = item.unnamed,
          dev = self:IsUnobtainable("item", id),
          right =item.level > 0 and tostring(item.level) or "",
        }
        list[#list].group, list[#list].groupOrder = Data.ItemGroup(item)
        list[#list].classId = item.classId
        list[#list].subclassId = item.subclassId
        list[#list].skill = item.skillRank
        list[#list].skillId = item.skillId
      end
    end
    i = stop + 1
    if i <= n then
      for _, w in ipairs(self.waiters) do
        if w.progress then w.progress(i - 1, n) end
      end
      C_Timer.After(0, step)
    else
      self.itemIndex = list
      self.indexing = false
      local waiters = self.waiters
      self.waiters = {}
      for _, w in ipairs(waiters) do w.done(list) end
    end
  end
  step()
end

function Data:HideSet(id, s)
  if ns.db and ns.db.showAll then return false end
  if self:IsUnobtainable("set", id, s and s.name) then return true end
  local items = s and s.items
  if type(items) == "table" and #items > 0 then
    for _, iid in ipairs(items) do
      if not self:IsUnobtainable("item", iid) then return false end
    end
    return true
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Search everything: one list of { kind, id, name, low, en } over items,
-- quests, NPCs and objects, built in the background the first time the
-- search box is used (never at login). low is the shown name in lower case,
-- en the English one when the shown name is translated, so both match.

local SEARCH_SOURCES = {
  { kind = "item", tbl = "item", loc = "item", field = function(r) return field(r, "item", "name") end },
  { kind = "quest", tbl = "quest", loc = "quest", field = function(r) return field(r, "quest", "title") end },
  { kind = "npc", tbl = "npc", loc = "npc", field = function(r) return field(r, "npc", "name") end },
  { kind = "object", tbl = "obj", loc = "obj", field = function(r) return type(r) == "table" and r[1] or r end },
}
Data.SEARCH_KINDS = { "zone", "dungeon", "item", "quest", "npc", "object", "faction", "set" }

function Data:EnsureSearchIndex(onDone)
  if self.searchIndex then return onDone(self.searchIndex) end
  self.searchWaiters = self.searchWaiters or {}
  self.searchWaiters[#self.searchWaiters + 1] = onDone
  if self.searchIndexing then return end
  self.searchIndexing = true
  local token = self.token
  local list = {}
  local co = coroutine.create(function()
    local n = 0
    for _, src in ipairs(SEARCH_SOURCES) do
      local t = self:Table(src.tbl)
      if t then
        for k, r in pairs(t) do
          local id = tonumber(k)
          local en = id and src.field(r)
          if type(en) == "string" and en ~= "" then
            local shown = locName(src.loc, id, en)
            local e = { kind = src.kind, id = id, name = shown, low = shown:lower() }
            if shown ~= en then e.en = en:lower() end
            e.dev = self:IsUnobtainable(src.kind, id, en) or nil
            list[#list + 1] = e
          end
          n = n + 1
          if n % 4000 == 0 then coroutine.yield() end
        end
      end
    end
    -- Zones, item sets and reputation factions are small lists of their own.
    local function addNamed(kind, id, name, dev)
      if type(name) == "string" and name ~= "" then
        list[#list + 1] = { kind = kind, id = id, name = name, low = name:lower(), dev = dev or nil }
      end
    end
    for _, z in ipairs(self:ZoneList()) do addNamed("zone", z.ui, z.name) end
    -- Dungeons: id is the instance record itself (the journal opens it).
    pcall(self.AttachAtlasLoot, self)
    for _, d in ipairs(self:Dungeons()) do addNamed("dungeon", d, d.name) end
    for id, s in pairs(self:ItemSets()) do
      local dev = self:IsUnobtainable("set", id, s.name)
      if not dev and type(s.items) == "table" and #s.items > 0 then
        dev = true
        for _, iid in ipairs(s.items) do
          if not self:IsUnobtainable("item", iid) then dev = false break end
        end
      end
      addNamed("set", id, s.name, dev)
    end
    coroutine.yield()
    for f in pairs(self:FactionQuests()) do
      local fn = self:FactionName(f)
      addNamed("faction", f, fn, self:IsUnobtainable("faction", f, fn))
    end
  end)
  local function step()
    if token ~= self.token then
      self.searchIndexing = false
      return
    end
    local ok = coroutine.resume(co)
    if ok and coroutine.status(co) ~= "dead" then
      C_Timer.After(0, step)
      return
    end
    self.searchIndex = list
    self.searchIndexing = false
    local waiters = self.searchWaiters
    self.searchWaiters = {}
    for _, f in ipairs(waiters) do pcall(f, list) end
  end
  step()
end

-- Matches for text (2+ characters), names that start with it first, then
-- shorter names. Returns { [kind] = { entries } }, { [kind] = total found },
-- or nil when the text is too short or the index is not built yet.
function Data:Search(text, perKind)
  local list = self.searchIndex
  if not list or type(text) ~= "string" then return nil end
  local q = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if #q < 2 then return nil end
  perKind = perKind or 40
  local hits, totals = {}, {}
  for _, k in ipairs(Data.SEARCH_KINDS) do
    hits[k], totals[k] = {}, 0
  end
  for _, e in ipairs(list) do
    local at
    if not Data.Hidden(e) then
      at = e.low:find(q, 1, true)
      if not at and e.en then at = e.en:find(q, 1, true) end
    end
    if at then
      totals[e.kind] = totals[e.kind] + 1
      local h = hits[e.kind]
      h[#h + 1] = { e = e, score = (at == 1 and 0 or 100000) + #e.low }
    end
  end
  for _, k in ipairs(Data.SEARCH_KINDS) do
    local h = hits[k]
    table.sort(h, function(a, b)
      if a.score ~= b.score then return a.score < b.score end
      return a.e.low < b.e.low
    end)
    local out = {}
    for i = 1, math.min(perKind, #h) do out[i] = h[i].e end
    hits[k] = out
  end
  return hits, totals
end

-- Builds the NPC list in small chunks. Callbacks: onProgress(done, total), onDone(list|nil).
function Data:EnsureNpcIndex(onProgress, onDone)
  if self.npcIndex then
    onDone(self.npcIndex)
    return
  end
  local src = self:Table("npc")
  if not src then
    onDone(nil)
    return
  end
  -- 0.16: kept on disk (local cache, "npcIndex").
  local cache = self:IndexCache("npcIndex")
  if cache and cache.complete and #cache.data > 0 then
    self.npcIndex = cache.data
    onDone(self.npcIndex)
    return
  end
  self.npcWaiters = self.npcWaiters or {}
  self.npcWaiters[#self.npcWaiters + 1] = { progress = onProgress, done = onDone }
  if self.npcIndexing then return end
  self.npcIndexing = true

  local order = {}
  for k in pairs(src) do
    local id = tonumber(k)
    if id then order[#order + 1] = id end
  end
  table.sort(order)

  local list, i, n = {}, 1, #order
  local token = self.token
  local CHUNK = 250

  local function step()
    if token ~= self.token then return end
    local stop = math.min(i + CHUNK - 1, n)
    for j = i, stop do
      local sm = self:NpcSummary(order[j])
      if sm then
        local lv = ""
        if sm.minLevel > 0 then
          lv = (sm.maxLevel > sm.minLevel) and (sm.minLevel .. "-" .. sm.maxLevel) or tostring(sm.minLevel)
        end
        list[#list + 1] = {
          key = "npc:" .. sm.id, kind = "npc", id = sm.id, label = sm.name,
          faction = sm.faction, zone = sm.zoneName, map = sm.mapName,
          rank = sm.rank, minLevel = sm.minLevel, maxLevel = sm.maxLevel, right = lv,
          dev = self:IsUnobtainable("npc", sm.id),
        }
      end
    end
    i = stop + 1
    if i <= n then
      for _, w in ipairs(self.npcWaiters) do
        if w.progress then w.progress(i - 1, n) end
      end
      C_Timer.After(0, step)
    else
      self.npcIndex = list
      self.npcIndexing = false
      if cache then
        cache.data = list
        ns.Cache:SetComplete("npcIndex", true)
      end
      local waiters = self.npcWaiters
      self.npcWaiters = {}
      for _, w in ipairs(waiters) do w.done(list) end
    end
  end
  step()
end

-- ---------------------------------------------------------------------------
-- /archivum dump: show how ForeverDB is really laid out so the adapter above can
-- be corrected. Prints to chat and opens a box you can copy from.

local function ser(v, depth, maxItems)
  local t = type(v)
  if t == "string" then
    local s = v
    if #s > 60 then s = s:sub(1, 60) .. "..." end
    return string.format("%q", s)
  end
  if t ~= "table" then return tostring(v) end
  if depth <= 0 then return "{...}" end
  local parts, n = {}, 0
  for k, val in pairs(v) do
    n = n + 1
    if n > maxItems then
      parts[#parts + 1] = "..."
      break
    end
    parts[#parts + 1] = "[" .. tostring(k) .. "]=" .. ser(val, depth - 1, maxItems)
  end
  return "{" .. table.concat(parts, ", ") .. "}"
end

local DUMP_TABLES = { "quest", "qx", "qg", "qe", "qrw", "item", "npc", "obj", "drop", "vend", "spm",
                      "spw", "sla", "spf", "ieff", "start", "odrop", "idrop", "nfac", "ind", "taxi", "area" }

-- A few records from each named table of t; with names nil, from every
-- table-valued key except meta, in sorted order.
local function samples(add, t, names, perTable, width)
  local list = names
  if not list then
    list = {}
    for k, v in pairs(t) do
      if type(v) == "table" and k ~= "meta" then list[#list + 1] = k end
    end
    table.sort(list, function(a, b) return tostring(a) < tostring(b) end)
  end
  for _, name in ipairs(list) do
    local sub = t[name]
    if type(sub) == "table" then
      add(tostring(name) .. " samples:")
      local shown = 0
      for id, rec in pairs(sub) do
        add("  [" .. tostring(id) .. "] = " .. ser(rec, 3, width))
        shown = shown + 1
        if shown >= perTable then break end
      end
    end
  end
end

function Data:Dump()
  local db = self:DB()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end

  if type(db) ~= "table" then
    add("ForeverDB is not available. Run /archivum db to see why.")
  else
    add("ForeverDB dump (" .. self:Status() .. ")")
    add("top-level: " .. topLevel(db))
    if type(db.meta) == "table" then add("meta: " .. ser(db.meta, 2, 12)) end
    samples(add, db, DUMP_TABLES, 2, 14)
  end

  -- ForeverDB_Full's layout is not documented at all, so show it too. It is
  -- only loaded for the dump; the browsers don't use it yet.
  if not self.demo then
    if _G.ForeverDBFull == nil then
      local fn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
      if fn then pcall(fn, "ForeverDB_Full") end
    end
    local full = _G.ForeverDBFull
    if type(full) == "table" then
      add("ForeverDBFull (from ForeverDB_Full)")
      add("top-level: " .. topLevel(full))
      if type(full.meta) == "table" then add("meta: " .. ser(full.meta, 2, 12)) end
      samples(add, full, nil, 1, 8)
    end
  end

  emit(lines)
end

-- /archivum dump <table> [key]: the record for key (a number, or text such as
-- c3143), or the first few records of that table.
function Data:DumpTable(name, key)
  local lines = {}
  local t = self:Table(name)
  if not t and type(_G.ForeverDBFull) == "table" then t = _G.ForeverDBFull[name] end
  if type(t) ~= "table" then
    lines[1] = "No table called '" .. tostring(name) .. "'. Run /archivum dump to see what exists."
    emit(lines)
    return
  end
  if key and key ~= "" then
    local v = t[key]
    if v == nil then v = t[tonumber(key) or key] end
    lines[1] = name .. "[" .. key .. "] = " .. ser(v, 4, 40)
  else
    lines[1] = name .. ": " .. topLevel(t)
    local shown = 0
    for id, rec in pairs(t) do
      lines[#lines + 1] = "  [" .. tostring(id) .. "] = " .. ser(rec, 4, 40)
      shown = shown + 1
      if shown >= 8 then break end
    end
  end
  emit(lines)
end

function Data:ShowCopyBox(text)
  if not self.copyBox then
    local C = ns.C
    local f = ns.Panel(UIParent, C.bg, C.gold, "ArchivumDumpFrame")
    f:SetSize(680, 440)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hint:SetPoint("TOPLEFT", 12, -10)
    hint:SetText("Press Ctrl+A then Ctrl+C to copy, then paste it back to the developer. Esc closes.")
    -- Scrolls when the text is longer than the box (/archivum selftest is).
    local sf = ns.TryTemplate("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
      or CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", 12, -34)
    sf:SetPoint("BOTTOMRIGHT", -32, 12)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetMaxLetters(0) -- no limit; the text is capped below
    eb:SetFontObject("ChatFontNormal")
    eb:SetWidth(630)
    eb:SetAutoFocus(true)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    sf:SetScrollChild(eb)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(s, delta)
      local max = s:GetVerticalScrollRange() or 0
      s:SetVerticalScroll(math.max(0, math.min(max, s:GetVerticalScroll() - delta * 40)))
    end)
    f.edit = eb
    self.copyBox = f
  end
  self.copyBox.edit:SetText(text:sub(1, 100000))
  self.copyBox:Show()
  self.copyBox.edit:HighlightText()
  self.copyBox.edit:SetFocus()
end
