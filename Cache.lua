local ADDON, ns = ...

-- 0.16 local cache: answers the game client is slow to give (vendor items'
-- reputation tooltip lines, recipe schematics, the dungeon journal) are
-- read once and kept, so later sessions skip the work.
--
-- They live in a small load-on-demand companion addon, Archivum_Cache,
-- with its own saved variables (ArchivumCacheDB). WoW reads a saved
-- variables file in full at every login, so keeping the cache out of
-- ArchivumDB means a login or /reload pays nothing for it until a page or
-- a background read first needs it. Without the companion (missing or
-- disabled), the cache goes in ArchivumDB.cache instead.
--
-- Every section is stamped with what it was read from:
--   base  the cache layout, the client build and the game language. A
--         change wipes the section (tooltip text and journal files differ).
--   src   the data it was read for (a section's own choice, e.g. the
--         ForeverDB build). A change keeps the answers and marks the section
--         incomplete, so only what is new is read again.
-- A tiny copy of each stamp sits in ArchivumDB.cacheMeta, so "is it all
-- read already?" never loads the companion.

local Cache = {}
ns.Cache = Cache

local COMPANION = "Archivum_Cache"
local LAYOUT = 1

local function addonVersion(name)
  local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or rawget(_G, "GetAddOnMetadata")
  if not fn then return nil end
  local ok, v = pcall(fn, name, "Version")
  return ok and v or nil
end

-- Layout, client build and language: what every section depends on.
local baseKey
function Cache.BaseKey()
  if baseKey then return baseKey end
  local version, build = "?", "?"
  if GetBuildInfo then
    local v, b = GetBuildInfo()
    version, build = tostring(v or "?"), tostring(b or "?")
  end
  baseKey = table.concat({ LAYOUT, version, build, (GetLocale and GetLocale()) or "?" }, "|")
  return baseKey
end

-- The data sources' own versions, for a section's src key.
function Cache.SourceKey(...)
  local parts = {}
  for i = 1, select("#", ...) do
    local name = select(i, ...)
    if name == "ForeverDB" then
      -- The build date alone repeats when two releases come out in a day:
      -- the data hash and the TOC version tell them apart.
      local db = ns.Data and ns.Data:DB()
      local meta = type(db) == "table" and type(db.meta) == "table" and db.meta or {}
      parts[#parts + 1] = (ns.Data and ns.Data:Status() or "?") .. " " .. tostring(meta.hash or "")
        .. " " .. tostring(addonVersion("ForeverDB") or "")
    else
      parts[#parts + 1] = name .. " " .. tostring(addonVersion(name) or "-")
    end
  end
  return table.concat(parts, "|")
end

local function loadCompanion()
  local CA = C_AddOns
  local isLoaded = (CA and CA.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  if isLoaded then
    local ok, yes = pcall(isLoaded, COMPANION)
    if ok and yes then return true end
  end
  local load = (CA and CA.LoadAddOn) or rawget(_G, "LoadAddOn")
  if not load then return false, "no LoadAddOn" end
  local ok, loaded, reason = pcall(load, COMPANION)
  if ok and loaded then return true end
  return false, ok and tostring(reason or "not loaded") or "error"
end

-- The cache's saved table, loading the companion the first time.
function Cache:Root()
  if self.root then return self.root end
  local db
  local ok, why = loadCompanion()
  if ok then
    if type(ArchivumCacheDB) ~= "table" then ArchivumCacheDB = {} end
    db = ArchivumCacheDB
    self.where = "Archivum_Cache"
    -- A fallback cache from a session without the companion is not needed.
    if ns.db then ns.db.cache = nil end
  else
    if not ns.db then return nil end
    if type(ns.db.cache) ~= "table" then ns.db.cache = {} end
    db = ns.db.cache
    self.where = "ArchivumDB (Archivum_Cache " .. tostring(why) .. ")"
  end
  if db.layout ~= LAYOUT then
    for k in pairs(db) do db[k] = nil end
    db.layout = LAYOUT
  end
  if type(db.sections) ~= "table" then db.sections = {} end
  self.root = db
  return db
end

local function mark(name, s)
  if not ns.db then return end
  if type(ns.db.cacheMeta) ~= "table" then ns.db.cacheMeta = {} end
  ns.db.cacheMeta[name] = { base = s.base, src = s.src, complete = s.complete and true or false }
end

-- The section `name` read for src: { base, src, complete, data }, or nil
-- when there is nowhere to keep it (no saved variables yet).
function Cache:Section(name, src)
  local root = self:Root()
  if not root then return nil end
  src = tostring(src or "")
  local base = Cache.BaseKey()
  local s = root.sections[name]
  if type(s) ~= "table" or s.base ~= base or type(s.data) ~= "table" then
    s = { base = base, src = src, complete = false, data = {} }
    root.sections[name] = s
    mark(name, s)
  elseif s.src ~= src then
    s.src, s.complete = src, false
    mark(name, s)
  end
  return s
end

function Cache:SetComplete(name, done)
  local s = self.root and self.root.sections[name]
  if type(s) ~= "table" then return end
  s.complete = done and true or false
  mark(name, s)
end

-- True when section `name` was read in full for src, without loading the
-- companion (from ArchivumDB.cacheMeta).
function Cache.IsComplete(name, src)
  local m = ns.db and type(ns.db.cacheMeta) == "table" and ns.db.cacheMeta[name]
  return type(m) == "table" and m.complete == true and m.base == Cache.BaseKey() and m.src == tostring(src or "")
end

-- Forget everything (the Options button and /archivum cache clear).
function Cache:Clear()
  local root = self:Root()
  if root then root.sections = {} end
  if ns.db then ns.db.cacheMeta = {} end
end

-- One line per section for /archivum cache and the selftest.
function Cache:Report()
  local root = self:Root()
  local out = { "Cache kept in " .. tostring(self.where) .. ", key " .. Cache.BaseKey() }
  local names = {}
  for name in pairs(root and root.sections or {}) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local s = root.sections[name]
    local n = 0
    for _ in pairs(type(s.data) == "table" and s.data or {}) do n = n + 1 end
    out[#out + 1] = "  " .. name .. ": " .. n .. " entries, " .. (s.complete and "complete" or "incomplete")
      .. ((s.src ~= "" and s.src) and (" (for " .. s.src:gsub("|", ", ") .. ")") or "")
  end
  if #names == 0 then out[#out + 1] = "  (empty)" end
  return out
end
