local ADDON, ns = ...

-- /archivum apiprobe: asks the client the questions Archivum does not use
-- yet (item sets, shared appearances, item spells, stats, sell prices,
-- spell and faction descriptions, quest titles, the dungeon journal), on a
-- few known ids, and shows every answer in a box the player can copy back.
-- Nothing here changes a page; it only tells us what Forever's client knows.

local P = {}
ns.ApiProbe = P

local SET_PIECE = 10399 -- Blackened Defias Armor (Defias Leather)
local POTION = 118      -- Minor Healing Potion (on-use spell)
local SPELL = 133       -- Fireball
local FACTION = 72      -- Stormwind
local QUEST = 783       -- A Threat Within
local SHARED = { 25, 6096, 2361, 1395 } -- Worn Shortsword, Apprentice's Shirt, Battleworn Hammer, Apprentice's Pants
local WAIT = 4         -- seconds the client gets to load items, spells and quests

local out

local function str(v)
  if v == nil then return "nil" end
  if issecretvalue and issecretvalue(v) then return "<secret>" end
  if type(v) == "string" then
    v = v:gsub("|", "||")
    if #v > 160 then v = v:sub(1, 157) .. "..." end
  end
  return tostring(v)
end

local function lookup(path)
  local v = _G
  for part in path:gmatch("[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

local function line(s) out[#out + 1] = s end

-- Keeps every value, nils in the middle included.
local function pack(...) return { n = select("#", ...), ... } end

-- Calls path(...) and prints what came back: "missing", "error: ..." or the values.
local function call(path, ...)
  local fn = lookup(path)
  if type(fn) ~= "function" then
    line("  " .. path .. ": MISSING")
    return nil
  end
  local res = pack(pcall(fn, ...))
  if not res[1] then
    line("  " .. path .. ": ERROR " .. str(res[2]))
    return nil
  end
  local parts = {}
  for i = 2, res.n do parts[#parts + 1] = str(res[i]) end
  line("  " .. path .. " -> " .. (res.n <= 1 and "(nothing)" or table.concat(parts, ", ")))
  return unpack(res, 2, res.n)
end

-- A table answer: its length and the first few entries (or fields).
local function show(label, t, max)
  if type(t) ~= "table" then
    line("    " .. label .. ": " .. str(t))
    return
  end
  local parts, n = {}, 0
  local function flat(v)
    if type(v) ~= "table" then return str(v) end
    local f = {}
    for k2, v2 in pairs(v) do f[#f + 1] = str(k2) .. ":" .. (type(v2) == "table" and "{..}" or str(v2)) end
    table.sort(f)
    return "{" .. table.concat(f, " ") .. "}"
  end
  for k, v in pairs(t) do
    n = n + 1
    if n <= (max or 8) then parts[#parts + 1] = str(k) .. "=" .. flat(v) end
  end
  line("    " .. label .. ": " .. n .. " entries")
  for _, p in ipairs(parts) do line("      " .. p) end
end

local function head(title)
  line("")
  line("== " .. title .. " ==")
end

local function run()
  out = {}
  local okB, version, build = pcall(GetBuildInfo)
  line("Archivum apiprobe" .. (okB and ("  -  client " .. str(version) .. " (" .. str(build) .. ")") or ""))

  head("Item info (" .. SET_PIECE .. ")")
  local GII = (C_Item and C_Item.GetItemInfo) and "C_Item.GetItemInfo" or "GetItemInfo"
  local info = pack(pcall(lookup(GII) or function() end, SET_PIECE))
  if info[1] then
    local names = { "name", "link", "quality", "itemLevel", "minLevel", "type", "subType", "stackCount", "equipLoc",
                    "texture", "sellPrice", "classID", "subclassID", "bindType", "expansionID", "setID", "isCraftingReagent" }
    for i, nm in ipairs(names) do line("  " .. i .. " " .. nm .. " = " .. str(info[i + 1])) end
  else
    line("  " .. GII .. ": ERROR " .. str(info[2]))
  end
  local setID = info[1] and info[17]

  head("Item sets")
  if type(setID) == "number" and setID > 0 then
    call("C_Item.GetItemSetInfo", setID)
    call("GetItemSetInfo", setID)
    local gsi = lookup("C_LootJournal.GetItemSetItems")
    if gsi then
      local ok, items = pcall(gsi, setID)
      show("C_LootJournal.GetItemSetItems(" .. setID .. ")", ok and items or ("ERROR " .. str(items)))
    else
      line("  C_LootJournal.GetItemSetItems: MISSING")
    end
  else
    line("  no setID from item info (" .. str(setID) .. ")")
  end
  local getSets = lookup("C_LootJournal.GetItemSets")
  if getSets then
    local ok, sets = pcall(getSets)
    show("C_LootJournal.GetItemSets()", ok and sets or ("ERROR " .. str(sets)), 4)
  else
    line("  C_LootJournal.GetItemSets: MISSING")
  end
  local allT = lookup("C_TransmogSets.GetAllSets")
  if allT then
    local ok, sets = pcall(allT)
    show("C_TransmogSets.GetAllSets()", ok and sets or ("ERROR " .. str(sets)), 3)
  else
    line("  C_TransmogSets.GetAllSets: MISSING")
  end

  head("Shared appearances")
  local appearanceID, sourceID = call("C_TransmogCollection.GetItemInfo", SET_PIECE)
  if appearanceID then
    local fn = lookup("C_TransmogCollection.GetAllAppearanceSources")
    if fn then
      local ok, srcs = pcall(fn, appearanceID)
      show("GetAllAppearanceSources(" .. appearanceID .. ")", ok and srcs or ("ERROR " .. str(srcs)))
      if ok and type(srcs) == "table" then
        local items = {}
        for _, s in ipairs(srcs) do
          local okS, si = pcall(C_TransmogCollection.GetSourceInfo, s)
          if okS and type(si) == "table" then items[#items + 1] = str(si.itemID) .. " " .. str(si.name) end
          if #items >= 6 then break end
        end
        line("    items: " .. (#items > 0 and table.concat(items, "  |  ") or "none"))
      end
    else
      line("  C_TransmogCollection.GetAllAppearanceSources: MISSING")
    end
  end
  if sourceID then
    local okS, si = pcall(C_TransmogCollection.GetSourceInfo, sourceID)
    show("GetSourceInfo(" .. sourceID .. ")", okS and si or ("ERROR " .. str(si)), 20)
  end
  -- Plain starter gear reuses looks a lot: a better test of "same appearance".
  for _, id in ipairs(SHARED) do
    local okA, app = pcall(C_TransmogCollection.GetItemInfo, id)
    local fn = lookup("C_TransmogCollection.GetAllAppearanceSources")
    if okA and app and fn then
      local ok, srcs = pcall(fn, app)
      local items = {}
      for _, s in ipairs(ok and type(srcs) == "table" and srcs or {}) do
        local okS, si = pcall(C_TransmogCollection.GetSourceInfo, s)
        if okS and type(si) == "table" then items[#items + 1] = str(si.itemID) end
        if #items >= 10 then break end
      end
      line("  item " .. id .. ": appearance " .. str(app) .. ", " .. (ok and type(srcs) == "table" and #srcs or 0)
        .. " items share it: " .. table.concat(items, " "))
    else
      line("  item " .. id .. ": no appearance (" .. str(app) .. ")")
    end
  end

  head("Item spell (" .. POTION .. ")")
  call("C_Item.GetItemSpell", POTION)
  call("GetItemSpell", POTION)

  head("Item stats (" .. SET_PIECE .. ")")
  local link = info[1] and info[3]
  if type(link) == "string" then
    local fn = lookup("C_Item.GetItemStats") or lookup("GetItemStats")
    if fn then
      local ok, st = pcall(fn, link)
      show("GetItemStats", ok and st or ("ERROR " .. str(st)), 12)
    else
      line("  GetItemStats: MISSING")
    end
  else
    line("  no item link yet")
  end

  head("Spell description (" .. SPELL .. ")")
  call("C_Spell.GetSpellDescription", SPELL)
  call("GetSpellDescription", SPELL)

  head("Faction (" .. FACTION .. ")")
  local fd = lookup("C_Reputation.GetFactionDataByID")
  if fd then
    local ok, d = pcall(fd, FACTION)
    if ok and type(d) == "table" then
      line("  name = " .. str(d.name))
      line("  description = " .. str(d.description))
    else
      line("  C_Reputation.GetFactionDataByID -> " .. str(d))
    end
  else
    line("  C_Reputation.GetFactionDataByID: MISSING")
  end
  -- The first factions this character has met, by index and then by their id:
  -- does ByID only answer for met factions, and is there a description?
  local byIndex = lookup("C_Reputation.GetFactionDataByIndex")
  local shown = 0
  for i = 1, 40 do
    if not byIndex or shown >= 3 then break end
    local ok, d = pcall(byIndex, i)
    if not (ok and type(d) == "table") then break end
    if not d.isHeader and d.factionID then
      shown = shown + 1
      local okI, dI = pcall(fd, d.factionID)
      line("  #" .. i .. " " .. str(d.name) .. " (id " .. str(d.factionID) .. "): by id "
        .. ((okI and type(dI) == "table") and "answers" or "nil") .. ", description = " .. str(d.description))
    end
  end

  head("Quest title (" .. QUEST .. ")")
  call("C_QuestLog.GetTitleForQuestID", QUEST)
  call("C_QuestLog.GetQuestObjectives", QUEST)

  head("Dungeon journal")
  call("EJ_GetNumTiers")
  call("EJ_GetInstanceByIndex", 1, false)
  call("C_EncounterJournal.GetLootInfo")

  line("")
  line("End of report.")
  ns:Print("apiprobe done. The report is in the box.")
  ns.Data:ShowCopyBox(table.concat(out, "\n"))
  P.running = false
end

function P:Run()
  if self.running then
    ns:Print("apiprobe is already running.")
    return
  end
  self.running = true
  ns:Print("asking the client (" .. WAIT .. " seconds)...")
  -- Ask first, read after a wait: item, spell and quest data come from the server.
  for _, id in ipairs({ SET_PIECE, POTION, unpack(SHARED) }) do
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, SPELL) end
  if C_QuestLog and C_QuestLog.RequestLoadQuestByID then pcall(C_QuestLog.RequestLoadQuestByID, QUEST) end
  C_Timer.After(WAIT, function()
    local ok, err = pcall(run)
    if not ok then
      self.running = false
      ns:Print("apiprobe crashed: " .. str(err))
    end
  end)
end
