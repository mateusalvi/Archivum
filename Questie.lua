local ADDON, ns = ...

-- Optional extra data from the QuestieDB library (the database Questie uses).
-- forever-db stays the base; this only adds fields forever-db lacks and merges
-- lists (quest givers, drops, vendors...). Every getter returns nil or an empty
-- table when QuestieDB is missing, so callers never need to check first.
--
-- QuestieDB's public API (contract 4): globals LibQuestieDB, QuestDB, NpcDB,
-- ItemDB, ObjectDB; Entity.Get(id, "field"), Entity.Exists(id), Entity.IdsByName(name).

local Q = { CONTRACT = 4 }
ns.Questie = Q

local function addonState(name)
  local A = C_AddOns
  local loaded = A and A.IsAddOnLoaded and A.IsAddOnLoaded(name) or (IsAddOnLoaded and IsAddOnLoaded(name))
  if loaded then return "loaded" end
  local getInfo = A and A.GetAddOnInfo or GetAddOnInfo
  if not getInfo then return "missing" end
  local ok, _, _, _, loadable, reason = pcall(getInfo, name)
  if not ok or reason == "MISSING" then return "missing" end
  if reason == "DISABLED" then return "disabled" end
  return loadable and "not loaded" or ("not loadable (" .. tostring(reason) .. ")")
end

-- true when the library is usable. Also sets self.reason / self.version.
function Q:Available()
  if ns.db and ns.db.useQuestie == false then
    self.reason = "Turned off in the Options tab"
    return false
  end
  if self.ok ~= nil then return self.ok end
  local L = _G.LibQuestieDB
  if type(L) ~= "table" or type(L.Quest) ~= "table" or type(L.Quest.Get) ~= "function" then
    local st = addonState("QuestieDB")
    self.reason = (st == "missing") and "QuestieDB is not installed"
      or ("QuestieDB is " .. st)
    -- Before login it may still be loading; after it, only a /reload changes this.
    if IsLoggedIn and IsLoggedIn() then self.ok = false end
    return false
  end
  if L.RequireContract then
    local ok, good, msg = pcall(L.RequireContract, self.CONTRACT)
    if not ok or not good then
      self.ok = false
      self.reason = (ok and msg) or "QuestieDB version check failed"
      return false
    end
  end
  local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
  self.version = nil
  if meta then
    local okv, v = pcall(meta, "QuestieDB", "Version")
    if okv and type(v) == "string" then self.version = v end
  end
  self.lib = L
  self.ok = true
  self.reason = nil
  return true
end

-- One field of an entity, or nil. kind: "Quest", "Npc", "Item", "Object".
function Q:Get(kind, id, key)
  if not id or not self:Available() then return nil end
  local e = self.lib[kind]
  if type(e) ~= "table" then return nil end
  local ok, exists = pcall(e.Exists, id)
  if not ok or not exists then return nil end
  local ok2, v = pcall(e.Get, id, key)
  if ok2 then return v end
  return nil
end

function Q:Exists(kind, id)
  if not id or not self:Available() then return false end
  local e = self.lib[kind]
  if type(e) ~= "table" then return false end
  local ok, exists = pcall(e.Exists, id)
  return ok and exists or false
end

function Q:IdsByName(kind, name)
  if type(name) ~= "string" or not self:Available() then return nil end
  local e = self.lib[kind]
  if type(e) ~= "table" or not e.IdsByName then return nil end
  local ok, list = pcall(e.IdsByName, name)
  if ok and type(list) == "table" then return list end
  return nil
end

-- ---------------------------------------------------------------------------
-- helpers

-- { 1, 2 } or { {1, "x"}, {2} } -> { 1, 2 } (positive numbers, unique, in order)
local function ids(v)
  local out, seen = {}, {}
  if type(v) == "number" then v = { v } end
  if type(v) ~= "table" then return out end
  for _, x in ipairs(v) do
    local id = type(x) == "table" and x[1] or x
    id = tonumber(id)
    if id and id > 0 and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  return out
end
Q.Ids = ids

-- a then whatever of b is not in a. Never changes a or b.
function Q.Union(a, b)
  if type(b) ~= "table" or #b == 0 then return a or {} end
  if type(a) ~= "table" or #a == 0 then return b end
  local out, seen = {}, {}
  for _, x in ipairs(a) do
    if not seen[x] then seen[x] = true; out[#out + 1] = x end
  end
  for _, x in ipairs(b) do
    if not seen[x] then seen[x] = true; out[#out + 1] = x end
  end
  return out
end

-- A single id field: Questie uses 0 for "none".
local function idOrNil(v)
  v = tonumber(v)
  if v and v > 0 then return v end
  return nil
end

local function bitSet(mask, b)
  mask = tonumber(mask) or 0
  return math.floor(mask / b) % 2 == 1
end

-- ---------------------------------------------------------------------------
-- per-kind views (nil when Questie does not know the id)

function Q:Quest(id)
  if not self:Exists("Quest", id) then return nil end
  local function g(k) return self:Get("Quest", id, k) end
  local started = g("startedBy") or {}
  local finished = g("finishedBy") or {}
  local obj = g("objectives") or {}
  local skill = g("requiredSkill")
  local text = {}
  for _, s in ipairs(type(g("objectivesText")) == "table" and g("objectivesText") or {}) do
    if type(s) == "string" and s ~= "" then text[#text + 1] = s end
  end
  local rep = {}
  for _, r in ipairs(type(g("reputationReward")) == "table" and g("reputationReward") or {}) do
    if type(r) == "table" and tonumber(r[1]) and tonumber(r[2]) then
      rep[#rep + 1] = { faction = tonumber(r[1]), value = tonumber(r[2]) }
    end
  end
  return {
    name = g("name"),
    level = tonumber(g("questLevel")),
    minLevel = tonumber(g("requiredLevel")),
    maxLevel = tonumber(g("requiredMaxLevel")),
    zone = g("zoneOrSort"),
    startNpcs = ids(started[1]),
    startObjects = ids(started[2]),
    startItems = ids(started[3]),
    endNpcs = ids(finished[1]),
    endObjects = ids(finished[2]),
    objectivesText = text,
    kill = ids(obj[1]),
    objects = ids(obj[2]),
    collect = ids(obj[3]),
    sourceItems = ids(g("requiredSourceItems")),
    preGroup = ids(g("preQuestGroup")),
    preSingle = ids(g("preQuestSingle")),
    next = idOrNil(g("nextQuestInChain")),
    breadcrumbs = ids(g("breadcrumbs")),
    breadcrumbFor = idOrNil(g("breadcrumbForQuestId")),
    exclusive = ids(g("exclusiveTo")),
    skill = (type(skill) == "table" and tonumber(skill[1])) and { id = tonumber(skill[1]), value = tonumber(skill[2]) or 0 } or nil,
    repeatable = bitSet(g("specialFlags"), 1),
    rep = rep,
  }
end

-- NPC function names in display order, from Questie's npcFlags bits.
local SERVICES = {
  { "VENDOR", "Vendor" }, { "REPAIR", "Repair" }, { "TRAINER", "Trainer" }, { "FLIGHT_MASTER", "Flight master" },
  { "INNKEEPER", "Innkeeper" }, { "BANKER", "Banker" }, { "AUCTIONEER", "Auctioneer" },
  { "STABLEMASTER", "Stable master" }, { "BATTLEMASTER", "Battlemaster" }, { "SPIRIT_HEALER", "Spirit healer" },
  { "TABARD_DESIGNER", "Tabard designer" }, { "PETITIONER", "Guild registrar" }, { "TRANSMOGRIFIER", "Transmogrifier" },
  { "BARBER", "Barber" },
}
local FRIENDLY = { A = "Alliance", H = "Horde", AH = "Alliance and Horde" }

function Q:Npc(id)
  if not self:Exists("Npc", id) then return nil end
  local function g(k) return self:Get("Npc", id, k) end
  local flags = tonumber(g("npcFlags")) or 0
  local enum = self.lib.Enum and self.lib.Enum.npcFlags or {}
  local services = {}
  for _, s in ipairs(SERVICES) do
    local b = enum[s[1]]
    if type(b) == "number" and b > 0 and bitSet(flags, b) then services[#services + 1] = s[2] end
  end
  local fr = g("friendlyToFaction")
  return {
    name = g("name"),
    subName = g("subName"),
    minLevel = tonumber(g("minLevel")),
    maxLevel = tonumber(g("maxLevel")),
    starts = ids(g("questStarts")),
    ends = ids(g("questEnds")),
    services = services,
    friendly = type(fr) == "string" and (FRIENDLY[fr:upper()] or fr) or "Hostile to both",
    zone = idOrNil(g("zoneID")),
  }
end

function Q:Item(id)
  if not self:Exists("Item", id) then return nil end
  local function g(k) return self:Get("Item", id, k) end
  return {
    npcDrops = ids(g("npcDrops")),
    objectDrops = ids(g("objectDrops")),
    containers = ids(g("itemDrops")),
    startQuest = idOrNil(g("startQuest")),
    questRewards = ids(g("questRewards")),
    vendors = ids(g("vendors")),
    related = ids(g("relatedQuests")),
    teaches = idOrNil(g("teachesSpell")),
  }
end

function Q:Object(id)
  if not self:Exists("Object", id) then return nil end
  local function g(k) return self:Get("Object", id, k) end
  return {
    name = g("name"),
    starts = ids(g("questStarts")),
    ends = ids(g("questEnds")),
    zone = idOrNil(g("zoneID")),
  }
end

-- The game only names factions the character has met (a Horde character
-- gets nothing for Stormwind), so known ids fall back to their English name.
local FACTION_NAMES = {
  [21] = "Booty Bay", [46] = "Blacksmithing - Armorsmithing", [47] = "Ironforge", [54] = "Gnomeregan Exiles",
  [59] = "Thorium Brotherhood", [67] = "Horde", [68] = "Undercity",
  [69] = "Darnassus", [70] = "Syndicate", [72] = "Stormwind",
  [76] = "Orgrimmar", [81] = "Thunder Bluff", [83] = "Leatherworking - Elemental",
  [86] = "Leatherworking - Dragonscale", [87] = "Bloodsail Buccaneers",
  [92] = "Gelkis Clan Centaur", [93] = "Magram Clan Centaur",
  [169] = "Steamwheedle Cartel", [270] = "Zandalar Tribe", [289] = "Blacksmithing - Weaponsmithing",
  [349] = "Ravenholdt", [369] = "Gadgetzan", [469] = "Alliance", [470] = "Ratchet",
  [471] = "Wildhammer Clan", [509] = "The League of Arathor",
  [510] = "The Defilers", [529] = "Argent Dawn", [530] = "Darkspear Trolls",
  [549] = "Leatherworking - Tribal", [550] = "Engineering - Goblin", [551] = "Engineering - Gnome",
  [569] = "Blacksmithing - Hammersmithing", [570] = "Blacksmithing - Axesmithing",
  [571] = "Blacksmithing - Swordsmithing", [574] = "Caer Darrow",
  [576] = "Timbermaw Hold", [577] = "Everlook", [589] = "Wintersaber Trainers",
  [609] = "Cenarion Circle", [629] = "Shatterspear Trolls", [630] = "Ravasaur Trainers",
  [709] = "Battleground Neutral", [729] = "Frostwolf Clan", [730] = "Stormpike Guard",
  [749] = "Hydraxian Waterlords", [789] = "Moro'gai", [809] = "Shen'dralar",
  [889] = "Warsong Outriders", [890] = "Silverwing Sentinels",
  [891] = "Alliance Forces", [892] = "Horde Forces", [909] = "Darkmoon Faire",
  [910] = "Brood of Nozdormu", [911] = "Silvermoon City", [922] = "Tranquillien",
  [930] = "Exodar", [932] = "The Aldor", [933] = "The Consortium",
  [934] = "The Scryers", [935] = "The Sha'tar", [941] = "The Mag'har",
  [942] = "Cenarion Expedition", [946] = "Honor Hold", [947] = "Thrallmar",
  [967] = "The Violet Eye", [970] = "Sporeggar", [978] = "Kurenai",
  [989] = "Keepers of Time", [990] = "The Scale of the Sands",
  [1011] = "Lower City", [1012] = "Ashtongue Deathsworn", [1015] = "Netherwing",
  [1031] = "Sha'tari Skyguard", [1038] = "Ogri'la",
  [1077] = "Shattered Sun Offensive",
  [2586] = "Azeroth Commerce Authority", [2587] = "Durotar Supply and Logistics",
  [2641] = "Emerald Wardens", [2719] = "Cenarion Scouts", [2740] = "Kirin Tor",
  [2747] = "Barkskin Burrow", [2758] = "Nightclaw Druids", [2765] = "Guardians of Hyjal",
  [2778] = "Windshapers", [2779] = "High Order", [2782] = "Bolder'ok Clan",
  [2787] = "Earthen Ring", [2798] = "Darkspear Raiders", [2799] = "Theramore Expeditionary Force",
  [2819] = "The Watchers", [2826] = "Brotherhood of the Horse", [2827] = "Powderfuse",
}

-- Faction name for a reputation reward.
function Q.FactionName(id)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
    if ok and type(d) == "table" and type(d.name) == "string" and d.name ~= "" then return d.name end
  end
  if GetFactionInfoByID then
    local ok, name = pcall(GetFactionInfoByID, id)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return FACTION_NAMES[tonumber(id)] or ("Faction " .. id)
end
Q.FACTION_NAMES = FACTION_NAMES
