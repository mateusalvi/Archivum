local ADDON, ns = ...

-- Inspect shortcut (default Ctrl + Shift + right-click, set in the Options tab).
--
-- One global mouse-up listener instead of hooking every button. It looks at
-- whatever is under the cursor, most specific first:
--   * the 3D world: the NPC or game object under the cursor (see below)
--   * a frame or list row that carries a quest, item, faction or NPC: quest
--     log and tracker entries, gossip quests, bag/bank/equipment slots,
--     reputation rows, unit frames (players are ignored)
--   * what GameTooltip shows (its tooltip data, a link, an item or a unit)
--   * the bare parts of an NPC's window (vendor, gossip, trainer, flight
--     master, bank): that NPC; the quest window: its quest
--   * the world map: the zone under the cursor; the minimap zone text: yours
-- Chat links (item, quest, unit) come through a SetItemRef hook.
--
-- UNTESTED IN GAME: GLOBAL_MOUSE_UP, the field names on Blizzard's buttons
-- and the tooltip accessors are used the way the retail client documents
-- them; every lookup is guarded, so a missing one just finds nothing.

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

local function mouseFocus()
  if GetMouseFoci then
    local t = GetMouseFoci()
    return t and t[1]
  end
  if GetMouseFocus then return GetMouseFocus() end
end

local function npcIdFromUnit(unit)
  if type(unit) ~= "string" then return nil end
  if not UnitExists(unit) or UnitIsPlayer(unit) then return nil end
  local guid = UnitGUID(unit)
  if type(guid) ~= "string" or isSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  return nil
end

local function itemIdFromTooltip()
  if not GameTooltip or not GameTooltip:IsShown() then return nil end
  local link
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, GameTooltip)
    if ok then link = l end
  end
  if not link and GameTooltip.GetItem then
    local ok, _, l = pcall(GameTooltip.GetItem, GameTooltip)
    if ok then link = l end
  end
  if type(link) ~= "string" or isSecret(link) then return nil end
  local id = ns.GetItemInfoInstant(link)
  return id
end

-- ---------------------------------------------------------------------------
-- What a frame, link or tooltip shows, as (kind, id) for ns.OpenEntry (its tab, else the Inspector).

local function npcFromGuid(guid)
  if type(guid) ~= "string" or isSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  return nil
end

local function objectFromGuid(guid)
  if type(guid) ~= "string" or isSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "GameObject" then return tonumber(id) end
  return nil
end

-- A game hyperlink, bare ("item:123:...") or full ("|cff..|Hitem:123|h[..]|h|r").
local function fromLink(link)
  if type(link) ~= "string" or isSecret(link) then return nil end
  local body = link:match("|H(.-)|h") or link
  local kind, rest = body:match("^(%a+):([^|]*)")
  if not kind then return nil end
  local id = tonumber(rest:match("^(%d+)"))
  if kind == "item" and id then return "item", id end
  if kind == "quest" and id then return "quest", id end
  if kind == "unit" then
    local npc = npcFromGuid(rest:match("^([^:]+%-[^:]+)") or rest)
    if npc then return "npc", npc end
  end
  return nil
end

-- The id of the quest at a quest log index (both the modern and old API).
local function questAtLogIndex(i)
  if type(i) ~= "number" or i <= 0 then return nil end
  if C_QuestLog and C_QuestLog.GetInfo then
    local ok, info = pcall(C_QuestLog.GetInfo, i)
    if ok and type(info) == "table" and not info.isHeader and (info.questID or 0) > 0 then return info.questID end
  end
  if GetQuestLogTitle then
    local ok, _, _, _, header, _, _, _, q = pcall(GetQuestLogTitle, i)
    if ok and not header and type(q) == "number" and q > 0 then return q end
  end
  return nil
end

local function factionAtIndex(i)
  if type(i) ~= "number" or i <= 0 then return nil end
  if C_Reputation and C_Reputation.GetFactionDataByIndex then
    local ok, info = pcall(C_Reputation.GetFactionDataByIndex, i)
    if ok and type(info) == "table" and not info.isHeader and (info.factionID or 0) > 0 then return info.factionID end
  end
  if GetFactionInfo then
    local r = { pcall(GetFactionInfo, i) }
    local id = r[1] and r[15]
    if type(id) == "number" and id > 0 then return id end
  end
  return nil
end

local function num(v)
  return type(v) == "number" and v > 0 and not isSecret(v) and v or nil
end

-- Fields a button or a list row (ScrollBox element data) commonly carries.
local function fromFields(t)
  if type(t) ~= "table" then return nil end
  local q = num(t.questID) or num(t.questId)
  if q then return "quest", q end
  local i = num(t.itemID) or num(t.itemId)
  if i then return "item", i end
  local k, id = fromLink(t.itemLink or t.hyperlink or t.link)
  if k then return k, id end
  local fa = num(t.factionID)
  if fa then return "faction", fa end
  local n = num(t.npcID) or num(t.creatureID)
  if n then return "npc", n end
  if type(t.info) == "table" then -- gossip quest rows: data.info.questID
    q = num(t.info.questID)
    if q then return "quest", q end
  end
  return nil
end

local function fromFrame(f)
  local k, id = fromFields(f)
  if k then return k, id end
  if f.GetElementData then
    local ok, data = pcall(f.GetElementData, f)
    if ok then
      k, id = fromFields(data)
      if k then return k, id end
    end
  end
  -- Bag, bank and equipment slots: the item at the slot's location.
  if f.GetItemLocation and C_Item and C_Item.GetItemID then
    local ok, loc = pcall(f.GetItemLocation, f)
    if ok and type(loc) == "table" and loc.IsValid and loc:IsValid() then
      local ok2, item = pcall(C_Item.GetItemID, loc)
      if ok2 and num(item) then return "item", item end
    end
  end
  if f.GetBagID and f.GetID and C_Container and C_Container.GetContainerItemID then
    local ok, bag = pcall(f.GetBagID, f)
    if ok and type(bag) == "number" then
      local ok2, item = pcall(C_Container.GetContainerItemID, bag, f:GetID())
      if ok2 and num(item) then return "item", item end
    end
  end
  local fname = f.GetName and f:GetName()
  if type(fname) == "string" then
    if fname:find("^QuestLogTitle%d") and f.GetID then
      local q = questAtLogIndex(f:GetID())
      if q then return "quest", q end
    elseif fname:find("^ReputationBar%d") then
      local fa = factionAtIndex(f.index or (f.GetID and f:GetID()))
      if fa then return "faction", fa end
    end
  end
  local q = num(f.questLogIndex) and questAtLogIndex(f.questLogIndex)
  if q then return "quest", q end

  local unit = f.unit
  if not unit and f.GetAttribute then
    local ok, u = pcall(f.GetAttribute, f, "unit")
    if ok then unit = u end
  end
  local ok, npc = pcall(npcIdFromUnit, unit)
  if ok and npc then return "npc", npc end
  return nil
end

-- What GameTooltip shows: its tooltip data (modern clients), else the item
-- or unit accessors.
local function fromTooltip()
  if not GameTooltip or not GameTooltip:IsShown() then return nil end
  local get = GameTooltip.GetPrimaryTooltipData or GameTooltip.GetTooltipData
  local data
  if get then
    local ok, d = pcall(get, GameTooltip)
    if ok and type(d) == "table" then data = d end
  end
  local T = Enum and Enum.TooltipDataType
  if data then
    local k, id = fromLink(data.hyperlink)
    if k then return k, id end
    if T then
      local t = data.type
      if t ~= nil and not isSecret(t) then
        if t == T.Item and num(data.id) then return "item", data.id end
        if T.Quest and t == T.Quest and num(data.id) then return "quest", data.id end
        if t == T.Unit then
          local npc = npcFromGuid(data.guid)
          if npc then return "npc", npc end
        end
        if T.Object and t == T.Object then
          local o = objectFromGuid(data.guid)
          if o and ns.Data:Object(o) then return "object", o end
        end
      end
    end
  end
  local item = itemIdFromTooltip()
  if item then return "item", item end
  local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
  if ok and unit then
    local ok2, npc = pcall(npcIdFromUnit, unit)
    if ok2 and npc then return "npc", npc end
  end
  return nil
end

-- The nearest zone page for a map id: the map itself, else a parent.
local function zoneOfMap(map)
  for _ = 1, 5 do
    if type(map) ~= "number" or map <= 0 then return nil end
    if ns.Data:Zone(map) then return map end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    map = info and info.parentMapID
  end
  return nil
end

local function playerZone()
  return C_Map and C_Map.GetBestMapForUnit and zoneOfMap(C_Map.GetBestMapForUnit("player"))
end

-- The world map's zone under the cursor, read when the button goes down
-- (a right-click also zooms the map out before the button comes up).
local mapAtDown
local function worldMapUnderCursor()
  local wm = WorldMapFrame
  if not (wm and wm:IsShown() and wm.GetMapID and wm.ScrollContainer) then return nil end
  local sc = wm.ScrollContainer
  if not (sc:IsMouseOver() and sc.GetNormalizedCursorPosition) then return nil end
  local map = wm:GetMapID()
  local ok, x, y = pcall(sc.GetNormalizedCursorPosition, sc)
  if ok and x and C_Map and C_Map.GetMapInfoAtPosition then
    local ok2, info = pcall(C_Map.GetMapInfoAtPosition, map, x, y)
    if ok2 and type(info) == "table" and zoneOfMap(info.mapID) then return zoneOfMap(info.mapID) end
  end
  return zoneOfMap(map)
end

-- Windows that belong to the NPC you are talking to: on their bare parts,
-- the shortcut opens that NPC ("npc" unit). The quest window opens its quest.
local NPC_WINDOWS = {
  MerchantFrame = true, GossipFrame = true, QuestFrame = true, ClassTrainerFrame = true,
  TaxiFrame = true, BankFrame = true, FlightMapFrame = true,
}

local function isMinimapZoneText(f)
  local fname = f.GetName and f:GetName()
  if type(fname) == "string" and fname:find("^MinimapZoneText") then return true end
  return MinimapCluster ~= nil and (f == MinimapCluster.ZoneTextButton or f == MinimapCluster.ZoneText)
end

local function inspectUnder(focus)
  local f, depth = focus, 0
  local window, onMap, onZoneText
  while f and depth < 8 do
    if f == ArchivumFrame then return false end
    -- Nameplates sit in the world and right-click interacts with them.
    local fname = f.GetName and f:GetName()
    if type(fname) == "string" and fname:find("^NamePlate") then return false end
    -- Chat links come through SetItemRef (below), not the frame.
    if f.GetObjectType and f:GetObjectType() == "ScrollingMessageFrame" then return false end

    local kind, id = fromFrame(f)
    if kind then
      ns.OpenEntry(kind, id)
      return true
    end
    if type(fname) == "string" and NPC_WINDOWS[fname] then window = window or fname end
    if f == WorldMapFrame then onMap = true end
    if isMinimapZoneText(f) then onZoneText = true end
    f = f.GetParent and f:GetParent() or nil
    depth = depth + 1
  end

  local kind, id = fromTooltip()
  if not kind and window then
    if window == "QuestFrame" and GetQuestID then
      local ok, q = pcall(GetQuestID)
      if ok and num(q) then kind, id = "quest", q end
    end
    if not kind then
      local ok, npc = pcall(npcIdFromUnit, "npc")
      if ok and npc then kind, id = "npc", npc end
    end
  end
  if not kind and onMap and mapAtDown then kind, id = "zone", mapAtDown end
  if not kind and onZoneText then
    local z = playerZone()
    if z then kind, id = "zone", z end
  end
  if kind then
    ns.OpenEntry(kind, id)
    return true
  end
  return false
end

-- Chat: the shortcut on an item, quest or unit link opens its page. (The
-- game's own click on the link still happens, as for every click.)
local chatAt = 0
if SetItemRef then
  pcall(hooksecurefunc, "SetItemRef", function(link, _, button)
    if not ns.db or button ~= ns.Inspect().button or not ns.ModifierDown() then return end
    if GetTime() - chatAt < 0.2 then return end
    local kind, id = fromLink(link)
    if kind then
      chatAt = GetTime()
      ns.OpenEntry(kind, id)
    end
  end)
end
ns.InspectParse = { link = fromLink, fields = fromFields, zoneOfMap = zoneOfMap }

-- ---------------------------------------------------------------------------
-- The 3D world. Modifier + right-click on an NPC or a game object (chest,
-- herb, ore, quest object). The game still does its own right-click as well
-- (talk, loot, attack): addons cannot stop that.
--   NPC    -> the "mouseover" unit
--   object -> the world tooltip that was showing: its GUID when the client
--             gives one, else its name matched against ForeverDB's obj table
--             (nearest spawn wins when several objects share the name).

local lastObject -- { id =, name =, t = }

local objectIdFromGuid = objectFromGuid

local function rememberObject(id, name)
  if isSecret(name) then name = nil end
  if not id and type(name) ~= "string" then return end
  lastObject = { id = id, name = name, t = GetTime() }
end

-- Retail tooltip data: world objects come through as their own data type.
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
    and Enum.TooltipDataType.Object then
  pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Object, function(tt, data)
    if tt ~= GameTooltip or type(data) ~= "table" then return end
    local name
    local line = type(data.lines) == "table" and data.lines[1]
    if type(line) == "table" then name = line.leftText end
    rememberObject(objectIdFromGuid(data.guid), name)
  end)
end

-- Fallback for clients without that: a world tooltip that is not a unit or an item.
GameTooltip:HookScript("OnShow", function(tt)
  local f = mouseFocus()
  if f and f ~= WorldFrame then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  if ok and unit then return end
  if itemIdFromTooltip() then return end
  local fs = _G.GameTooltipTextLeft1
  local name = fs and fs:GetText()
  if type(name) == "string" and not isSecret(name) and name ~= "" then
    if not (lastObject and lastObject.name == name and GetTime() - lastObject.t < 0.2) then
      rememberObject(nil, name)
    end
  end
end)

local function inspectWorld()
  local ok, npc = pcall(npcIdFromUnit, "mouseover")
  if ok and npc then
    ns.OpenEntry("npc", npc)
    return true
  end
  -- The tooltip can close a moment before the click lands (looting opens a window).
  local o = lastObject
  if not o or GetTime() - o.t > 1.5 then return false end
  local id = o.id
  if id and not ns.Data:Object(id) and o.name then id = nil end
  if not id and o.name then id = ns.Data:NearestObjectNamed(o.name) end
  if id then
    ns.OpenEntry("object", id)
    return true
  end
  if o.name then ns:Print("no object named \"" .. o.name .. "\" in ForeverDB.") end
  return false
end

-- Only a click counts in the world, not a right-drag to turn the camera.
local downAt, downX, downY = 0, 0, 0

local listener = CreateFrame("Frame")
listener:RegisterEvent("GLOBAL_MOUSE_DOWN")
listener:RegisterEvent("GLOBAL_MOUSE_UP")
listener:SetScript("OnEvent", function(_, event, button)
  if not ns.db or ns.capturingShortcut then return end
  if button ~= ns.Inspect().button then return end
  if event == "GLOBAL_MOUSE_DOWN" then
    downAt = GetTime()
    downX, downY = GetCursorPosition()
    local ok, z = pcall(worldMapUnderCursor)
    mapAtDown = ok and z or nil
    return
  end
  if not ns.db or not ns.ModifierDown() then return end
  local focus = mouseFocus()
  if not focus or focus == WorldFrame then
    local x, y = GetCursorPosition()
    local moved = math.abs(x - downX) + math.abs(y - downY)
    if GetTime() - downAt < 0.5 and moved < 12 then inspectWorld() end
    return
  end
  inspectUnder(focus)
end)

-- ---------------------------------------------------------------------------
-- The hint on game tooltips: one grey line saying the shortcut opens this
-- in Archivum, on items, NPCs and world objects the data knows. Off with
-- Options > "Hint on game tooltips". Our own window's tooltips are left
-- alone (they say "Click to open" already).

local function insideArchivum(f)
  for _ = 1, 12 do
    if not f then return false end
    if f == ArchivumFrame then return true end
    f = f.GetParent and f:GetParent() or nil
  end
  return false
end

local function known(kind, id)
  -- 0.16: never load ForeverDB for a tooltip (a long pause mid-play): the
  -- hint shows once the window's first open has loaded the data.
  if not _G.ForeverDB and not ns.Data.demo then return false end
  if kind == "item" then return ns.Data:Item(id) ~= nil end
  if kind == "object" then return ns.Data:Object(id) ~= nil end
  if kind == "npc" then
    local t = ns.Data:Table("npc")
    return t ~= nil and (t[id] ~= nil or t[tostring(id)] ~= nil)
  end
  return false
end

local function addHint(tt, kind, id)
  if tt ~= GameTooltip or not ns.db or ns.db.tipHint == false or not id then return false end
  if tt.fcHinted then return false end
  local ok, owner = pcall(tt.GetOwner, tt)
  if ok and insideArchivum(owner) then return false end
  local okk, yes = pcall(known, kind, id)
  if not (okk and yes) then return false end
  tt.fcHinted = true
  tt:AddLine(ns.InspectText() .. ": " .. ns.T("open in Archivum"), 0.55, 0.55, 0.55)
  return true
end
ns.AddTooltipHint = addHint

GameTooltip:HookScript("OnHide", function(tt) tt.fcHinted = nil end)
if GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipCleared") then
  GameTooltip:HookScript("OnTooltipCleared", function(tt) tt.fcHinted = nil end)
end

local T = Enum and Enum.TooltipDataType
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and T then
  if T.Item then
    pcall(TooltipDataProcessor.AddTooltipPostCall, T.Item, function(tt, data)
      if type(data) == "table" and num(data.id) then addHint(tt, "item", data.id) end
    end)
  end
  if T.Unit then
    pcall(TooltipDataProcessor.AddTooltipPostCall, T.Unit, function(tt, data)
      local npc = type(data) == "table" and npcFromGuid(data.guid)
      if npc then addHint(tt, "npc", npc) end
    end)
  end
  if T.Object then
    pcall(TooltipDataProcessor.AddTooltipPostCall, T.Object, function(tt, data)
      local o = type(data) == "table" and objectFromGuid(data.guid)
      if o then addHint(tt, "object", o) end
    end)
  end
else
  -- Older clients: the tooltip's own item and unit events.
  pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt)
    local id = itemIdFromTooltip()
    if id and addHint(tt, "item", id) then tt:Show() end
  end)
  pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tt)
    local ok, _, unit = pcall(tt.GetUnit, tt)
    local okn, npc = pcall(npcIdFromUnit, ok and unit)
    if okn and npc and addHint(tt, "npc", npc) then tt:Show() end
  end)
end
