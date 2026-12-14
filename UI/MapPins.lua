local ADDON, ns = ...

-- Show on Map and Waypoint.
--
-- Show on Map opens the Archivum map window (below): the zone's own map art,
-- drawn in a window of ours, with every spot of the entry on it. The game's
-- world map is not touched.
--
--   NPC     its spawns
--   object  its spawns
--   item    the NPCs that drop it, the objects it is found in, its vendors
--   quest   quest giver and turn-in, the NPCs and objects of its objectives
--   zone    the zone's map with its dungeon entrances
--
-- Waypoint sets one waypoint on the spawn nearest to you: TomTom's when
-- TomTom is installed, else the game's own map pin and tracking arrow.
--
-- Positions come from ForeverDB (spw spawns, umaa map bounds); the map art
-- from C_Map.GetMapArtLayers / GetMapArtLayerTextures.

local M = { cache = {}, pins = {}, minis = setmetatable({}, { __mode = "k" }) }
ns.MapPins = M

local MAX_POINTS = 800

local ROLES = {
  npc = { "", { 1.00, 0.30, 0.22 } },
  object = { "Object", { 0.88, 0.62, 0.26 } },
  drop = { "Drops it", { 1.00, 0.30, 0.22 } },
  container = { "Found inside", { 0.88, 0.62, 0.26 } },
  vendor = { "Sells it", { 0.35, 0.90, 0.40 } },
  giver = { "Starts the quest", { 1.00, 0.82, 0.00 } },
  ender = { "Ends the quest", { 1.00, 0.82, 0.00 } },
  both = { "Starts and ends the quest", { 1.00, 0.82, 0.00 } },
  kill = { "Quest objective", { 1.00, 0.30, 0.22 } },
  use = { "Quest objective", { 0.88, 0.62, 0.26 } },
}

function M:Reset()
  self.cache = {}
  self.active = nil
  if self.win then self.win:Hide() end
end

-- ---------------------------------------------------------------------------
-- which spots belong to an entry

local function addEntity(set, kind, id, role)
  local key = kind .. ":" .. id
  local had = set.seen[key]
  if had then
    -- Giver and turn-in at once.
    if (had.role == "giver" and role == "ender") or (had.role == "ender" and role == "giver") then
      had.role, had.label, had.color = "both", ROLES.both[1], ROLES.both[2]
    end
    return
  end
  local r = ROLES[role] or ROLES.npc
  local meta = { kind = kind, id = id, name = ns.Data:Name(kind, id), role = role, label = r[1], color = r[2] }
  set.seen[key] = meta
  local n = ns.Data:SpawnPoints(kind == "object" and "o" or "c", id, set.points, meta, MAX_POINTS)
  if n > 0 then set.entities = set.entities + 1 end
end

local function each(list, max, fn)
  for i, v in ipairs(list or {}) do
    if i > max then break end
    fn(tonumber(v) or v)
  end
end

-- { key, kind, id, title, points = { {map,x,y,m} }, entities } for an entry.
function M:Build(kind, id)
  local key = kind .. ":" .. tostring(id)
  local hit = self.cache[key]
  if hit then return hit end
  local set = { key = key, kind = kind, id = id, title = ns.Data:Name(kind, id), points = {}, seen = {}, entities = 0 }
  if kind == "npc" then
    addEntity(set, "npc", id, "npc")
  elseif kind == "object" then
    addEntity(set, "object", id, "object")
  elseif kind == "item" then
    local det = ns.Data:ItemDetail(id)
    local s = det and det.sources
    if s then
      each(s.dropped, 25, function(n) addEntity(set, "npc", n, "drop") end)
      each(s.objects, 12, function(o) addEntity(set, "object", o, "container") end)
      each(s.sold, 12, function(n) addEntity(set, "npc", n, "vendor") end)
    end
  elseif kind == "quest" then
    local q = ns.Data:Quest(id, true)
    if q then
      each(q.giver, 10, function(n) addEntity(set, "npc", n, "giver") end)
      each(q.ender, 10, function(n) addEntity(set, "npc", n, "ender") end)
      local qq = q.questie
      if qq then
        each(qq.startObjects, 10, function(o) addEntity(set, "object", o, "giver") end)
        each(qq.endObjects, 10, function(o) addEntity(set, "object", o, "ender") end)
      end
      local det = ns.Data:QuestDetail(id)
      local kill, objects = det and det.kill or {}, {}
      if qq then
        kill = ns.Questie.Union(kill, qq.kill)
        objects = qq.objects or {}
      end
      each(kill, 15, function(n) addEntity(set, "npc", n, "kill") end)
      each(objects, 15, function(o) addEntity(set, "object", o, "use") end)
    end
  end
  self.cache[key] = set
  return set
end

-- How many spots an entry has (0 = the buttons stay off).
function M:Count(kind, id)
  if kind == "zone" then return ns.Data:Zone(id) and 1 or 0 end
  if kind ~= "npc" and kind ~= "object" and kind ~= "item" and kind ~= "quest" then return 0 end
  return #self:Build(kind, id).points
end

-- The zone with most spots, preferring the one you are in.
function M:BestZone(set)
  local per, best, bestN = {}, nil, 0
  for _, p in ipairs(set.points) do
    local ui = ns.Data:ZoneMapAt(p.map, p.x, p.y)
    if ui then
      per[ui] = (per[ui] or 0) + 1
      if per[ui] > bestN then best, bestN = ui, per[ui] end
    end
  end
  if C_Map and C_Map.GetBestMapForUnit then
    local ok, here = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and here and per[here] then return here end
  end
  return best
end

-- ---------------------------------------------------------------------------
-- The Archivum map window. It draws the zone's own map art (C_Map map art
-- tiles) in a window of ours and puts the spots on it; the game's world map
-- is never touched. One entry at a time; < and > step through the zones
-- that have spots, best zone (or the one you are in) first.

local MAP_W, MAP_H = 780, 600
local PIN_SIZE_MAP = 14

-- 0.16: a pin is the spot's own icon in a bright yellow rim (plain colour
-- textures for the rim: the round mask texture drew nothing on this
-- client), with a faint dark line around it so it reads on any map art.
-- An NPC shows its flat portrait when its display id is known (else a
-- generic head), an object the object icon, an entrance the skull.
local PIN_RIM = { 1.00, 0.88, 0.10 }
local MAX_PORTRAITS = 64 -- more NPC spots on one map: heads, not portraits
local function newPin(parent)
  local b = CreateFrame("Button", nil, parent)
  b:RegisterForClicks("LeftButtonUp")
  b.shadow = b:CreateTexture(nil, "BACKGROUND")
  b.shadow:SetPoint("TOPLEFT", -1, 1)
  b.shadow:SetPoint("BOTTOMRIGHT", 1, -1)
  b.shadow:SetColorTexture(0, 0, 0, 0.55)
  b.ring = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.ring:SetAllPoints()
  b.ring:SetColorTexture(PIN_RIM[1], PIN_RIM[2], PIN_RIM[3], 1)
  b.bg = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.bg:SetColorTexture(0.05, 0.04, 0.02, 1)
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 3)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", -2, 2)
  hl:SetPoint("BOTTOMRIGHT", 2, -2)
  hl:SetColorTexture(1, 1, 1, 0.35)
  b:SetScript("OnEnter", function(self)
    local p = self.p
    if not p then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(p.m.name, p.m.color[1], p.m.color[2], p.m.color[3])
    if p.m.label ~= "" then GameTooltip:AddLine(ns.T(p.m.label), 1, 1, 1) end
    if self.u then
      local sub = self.ui and ns.Data and ns.Data.SubZoneAt and ns.Data:SubZoneAt(self.ui, self.u, self.v)
      local coords = string.format("%.1f, %.1f", self.u * 100, self.v * 100)
      GameTooltip:AddLine(sub and (sub .. "  (" .. coords .. ")") or coords, 0.64, 0.60, 0.52)
    end
    if p.m.kind ~= "entrance" then GameTooltip:AddLine(ns.T("Click to inspect"), 0.64, 0.60, 0.52) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    local p = self.p
    if p and p.m.kind ~= "entrance" then ns.OpenEntry(p.m.kind, p.m.id) end
  end)
  return b
end

-- The rim is 1px on small pins, 2px from 14px up; the icon fills the rest.
local function sizePin(pin, size)
  if pin.size == size then return end
  pin.size = size
  pin:SetSize(size, size)
  local r = size >= 14 and 2 or 1
  for _, t in ipairs({ pin.bg, pin.icon }) do
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", r, -r)
    t:SetPoint("BOTTOMRIGHT", -r, r)
  end
end

-- An object's pin icon, from its name (the data doesn't say what an object
-- is): a mining node (…Vein, …Deposit) the mining icon, a herb (named like
-- an item of the Herb class) that herb's own icon, anything else a box.
local herbByName
local function objectIcon(m)
  local name = m.name or ""
  if name:find("Vein") or name:find("Deposit") then return "Interface\\Icons\\Trade_Mining" end
  if herbByName == nil then
    herbByName = {}
    for id, r in pairs(ns.Data:Table("item") or {}) do
      if type(r) == "table" and tonumber(r.class or r[5]) == 7 and tonumber(r.subclass or r[6]) == 9 then
        local n = r.name or r[1]
        if type(n) == "string" and not herbByName[n] then herbByName[n] = tonumber(id) or id end
      end
    end
  end
  local herb = herbByName[name]
  local item = herb and ns.Data:Item(herb)
  if item and item.icon then return item.icon end
  return ns.KIND_ICON and ns.KIND_ICON.object or "Interface\\Icons\\INV_Box_01"
end

local function pinIcon(pin, m, portraits)
  local key = m.kind .. ":" .. tostring(m.id or m.name) .. (portraits and ":p" or "")
  if pin.iconKey == key then return end
  pin.iconKey = key
  local tex = pin.icon
  tex:SetTexCoord(0, 1, 0, 1)
  if m.kind == "entrance" then
    tex:SetTexture(ns.KIND_ICON and ns.KIND_ICON.dungeon or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    return
  end
  if m.kind == "npc" then
    local fn = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
    local d = portraits and type(fn) == "function" and ns.Data:NpcDisplay(m.id)
    if d and pcall(fn, tex, d) then return end
    tex:SetTexture(ns.NPC_ICON or "Interface\\Icons\\INV_Misc_Head_Human_01")
  elseif m.kind == "object" then
    tex:SetTexture(objectIcon(m))
  else
    tex:SetTexture(ns.KIND_ICON and ns.KIND_ICON[m.kind] or "Interface\\Icons\\INV_Box_01")
  end
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- the icon without its own border
end

local spotUV -- below

-- Puts the spots of set that are on uiMap ui on map (w x h), reusing pins;
-- hides the rest. roles (optional) counts every role present on this map;
-- hiddenRoles (optional) omits toggled-off role labels. Returns shown count.
local function placePins(pins, map, set, ui, w, h, size, roles, hiddenRoles)
  local shown, npcs = {}, 0
  for _, p in ipairs(set.points) do
    local u, v = spotUV(p, ui)
    if u then
      local rl = p.m.label ~= "" and p.m.label or p.m.name
      if roles then roles[rl] = (roles[rl] or 0) + 1 end
      if not (hiddenRoles and hiddenRoles[rl]) then
        shown[#shown + 1] = { p, u, v }
        if p.m.kind == "npc" then npcs = npcs + 1 end
      end
    end
  end
  local portraits = npcs <= MAX_PORTRAITS
  for n, s in ipairs(shown) do
    local p, u, v = s[1], s[2], s[3]
    local pin = pins[n]
    if not pin then
      pin = newPin(map)
      pins[n] = pin
    end
    pin.p, pin.ui, pin.u, pin.v = p, ui, u, v
    sizePin(pin, size)
    pinIcon(pin, p.m, portraits)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", map, "TOPLEFT", u * w, -v * h)
    pin:SetFrameLevel(map:GetFrameLevel() + 5)
    pin:Show()
  end
  for n = #shown + 1, #pins do pins[n]:Hide() end
  return #shown
end


function M:BuildWindow()
  if self.win then return self.win end
  local f = ns.TryTemplate("Frame", "ArchivumMapFrame", UIParent, "PortraitFrameTemplate")
  if f then
    if f.SetTitle then f:SetTitle("Archivum  ·  Map") elseif f.TitleText then f.TitleText:SetText("Archivum  ·  Map") end
    if f.PortraitContainer then f.PortraitContainer:Hide() end
    if f.portrait then f.portrait:Hide() end
    if f.NineSlice and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
      pcall(NineSliceUtil.ApplyLayoutByName, f.NineSlice, "ButtonFrameTemplateNoPortrait")
    end
  else
    f = ns.Panel(UIParent, ns.C.bg, ns.C.border, "ArchivumMapFrame")
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOP", 0, -8)
    t:SetText("Archivum  ·  Map")
    local close = ns.TryTemplate("Button", nil, f, "UIPanelCloseButton") or ns.FlatButton(f, "X", 26, 24, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", 2, 2)
  end
  f:SetSize(MAP_W, MAP_H)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(fr) fr:StartMoving() end)
  f:SetScript("OnDragStop", function(fr)
    fr:StopMovingOrSizing()
    local p, _, rp, x, y = fr:GetPoint()
    if ns.db then ns.db.mapPos = { p, rp, x, y } end
  end)
  local pos = ns.db and ns.db.mapPos
  f:ClearAllPoints()
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER", 80, 0) end
  tinsert(UISpecialFrames, "ArchivumMapFrame")
  ns.AddGrain(f, 0.25, "BACKGROUND")

  -- Zone bar: < Zone (n spots) >, the entry, and a colour legend.
  f.prev = ns.Button(f, "<", 30, 24, function() M:Step(-1) end)
  f.prev:SetPoint("TOPLEFT", 16, -32)
  f.zone = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.zone:SetPoint("LEFT", f.prev, "RIGHT", 10, 0)
  f.next = ns.Button(f, ">", 30, 24, function() M:Step(1) end)
  f.next:SetPoint("LEFT", f.zone, "RIGHT", 10, 0)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.title:SetPoint("TOPRIGHT", -18, -36)
  f.title:SetJustifyH("RIGHT")

  local inset = ns.Inset(f)
  inset:SetPoint("TOPLEFT", 10, -62)
  inset:SetPoint("BOTTOMRIGHT", -10, 34)
  f.inset = inset
  local map = CreateFrame("Frame", nil, inset)
  map:SetPoint("CENTER")
  map:SetSize(100, 100)
  if map.SetClipsChildren then map:SetClipsChildren(true) end
  f.map = map
  f.tiles = {}
  f.noArt = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.noArt:SetPoint("CENTER")
  f.noArt:SetText("No map art for this zone on this client.")
  f.noArt:Hide()
  f.you = map:CreateTexture(nil, "OVERLAY", nil, 7)
  f.you:SetSize(16, 16)
  f.you:SetTexture("Interface\\Minimap\\MinimapArrow")
  f.you:Hide()

  f.legend = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.legend:SetPoint("BOTTOMLEFT", 16, 12)
  f.roleChips = {}
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("BOTTOMRIGHT", -16, 12)
  f.hint:SetText(ns.T("Hover a spot for what it is  ·  click it to inspect"))
  f:Hide()
  self.win = f
  self.mapPins = {}
  return f
end

-- 0.16: the areas you have explored, over the base art, as the game's own
-- world map draws them: C_MapExplorationInfo.GetExploredMapTextures gives
-- each explored area's size and offset in the art layer's pixels, cut into
-- tiles of the layer's tile size; a last, partial tile comes from a file
-- rounded up to a power of two, so only its used part is shown. Overlays
-- that only light up under the mouse (isShownByMouseOver) are skipped.
-- s scales layer pixels to the frame, as for the base tiles.
local function pow2(n)
  local p = 16
  while p < n do p = p * 2 end
  return p
end
local function drawExplored(f, ui, s, tw, th)
  f.explored = f.explored or {}
  for _, t in ipairs(f.explored) do t:Hide() end
  local get = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
  if not get then return 0 end
  local ok, list = pcall(get, ui)
  if not ok or type(list) ~= "table" then return 0 end
  local n = 0
  for _, e in ipairs(list) do
    local ids = e.fileDataIDs
    local ew, eh = e.textureWidth or 0, e.textureHeight or 0
    if type(ids) == "table" and ew > 0 and eh > 0 and not e.isShownByMouseOver then
      local wide, tall = math.ceil(ew / tw), math.ceil(eh / th)
      for j = 1, tall do
        local ph, fh = th, th
        if j == tall then
          ph = eh % th; if ph == 0 then ph = th end
          fh = pow2(ph)
        end
        for k = 1, wide do
          local file = ids[(j - 1) * wide + k]
          if file then
            local pw, fw = tw, tw
            if k == wide then
              pw = ew % tw; if pw == 0 then pw = tw end
              fw = pow2(pw)
            end
            n = n + 1
            local t = f.explored[n]
            if not t then
              t = f.map:CreateTexture(nil, "BORDER")
              f.explored[n] = t
            end
            t:ClearAllPoints()
            t:SetSize(pw * s, ph * s)
            t:SetTexCoord(0, pw / fw, 0, ph / fh)
            t:SetPoint("TOPLEFT", f.map, "TOPLEFT", ((e.offsetX or 0) + tw * (k - 1)) * s,
              -((e.offsetY or 0) + th * (j - 1)) * s)
            t:SetTexture(file)
            t:Show()
          end
        end
      end
    end
  end
  return n
end

-- Map art tiles for a uiMap scaled evenly into aw x ah, on f.map (f.tiles,
-- f.noArt), with the areas you have explored over them: returns width,
-- height. Shared by the window and the Overview map.
local function drawArt(f, ui, aw, ah)
  for _, t in ipairs(f.tiles) do t:Hide() end
  for _, t in ipairs(f.explored or {}) do t:Hide() end
  local layers = C_Map and C_Map.GetMapArtLayers and select(2, pcall(C_Map.GetMapArtLayers, ui))
  local L = type(layers) == "table" and layers[1]
  local files = L and C_Map.GetMapArtLayerTextures and select(2, pcall(C_Map.GetMapArtLayerTextures, ui, 1))
  if type(L) ~= "table" or type(files) ~= "table" or not L.layerWidth or not L.tileWidth then
    -- No art: an empty 3:2 board, the pins still land right.
    local w = math.min(aw, ah * 1.5)
    f.map:SetSize(w, w / 1.5)
    f.noArt:Show()
    return w, w / 1.5
  end
  f.noArt:Hide()
  local W, H, tw, th = L.layerWidth, L.layerHeight, L.tileWidth, L.tileHeight
  local s = math.min(aw / W, ah / H)
  f.map:SetSize(W * s, H * s)
  local cols, rows = math.ceil(W / tw), math.ceil(H / th)
  for r = 1, rows do
    for c = 1, cols do
      local i = (r - 1) * cols + c
      local t = f.tiles[i]
      if not t then
        t = f.map:CreateTexture(nil, "BACKGROUND")
        f.tiles[i] = t
      end
      t:ClearAllPoints()
      t:SetSize(tw * s, th * s)
      t:SetPoint("TOPLEFT", f.map, "TOPLEFT", (c - 1) * tw * s, -(r - 1) * th * s)
      t:SetTexture(files[i])
      t:Show()
    end
  end
  drawExplored(f, ui, s, tw, th)
  return W * s, H * s
end

function M:DrawArt(ui)
  local f = self.win
  return drawArt(f, ui, f.inset:GetWidth() - 8, f.inset:GetHeight() - 8)
end

-- Where spot p lands on uiMap ui (0..1), or nil when it is elsewhere.
function spotUV(p, ui)
  if p.ui then
    if p.ui == ui then return p.u, p.v end
    return nil
  end
  return ns.Data:MapPos(ui, p.map, p.x, p.y)
end

-- Spots of the current entry on the shown zone, and you when you're there.
function M:DrawPins()
  local f, set, ui = self.win, self.active, self.zoneUi
  for _, pin in ipairs(self.mapPins) do pin:Hide() end
  f.you:Hide()
  if not (set and ui) then return end
  local w, h = self:DrawArt(ui)
  local roles = {}
  local n = placePins(self.mapPins, f.map, set, ui, w, h, PIN_SIZE_MAP, roles, self.hiddenRoles)
  -- You, when you are on this map (reading the game's position only).
  if C_Map and C_Map.GetPlayerMapPosition then
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, ui, "player")
    if ok and pos and pos.GetXY then
      local x, y = pos:GetXY()
      if x and y and x > 0 and y > 0 then
        f.you:ClearAllPoints()
        f.you:SetPoint("CENTER", f.map, "TOPLEFT", x * w, -y * h)
        f.you:Show()
      end
    end
  end
  local roleList = {}
  for label in pairs(roles) do roleList[#roleList + 1] = label end
  table.sort(roleList)
  for _, c in ipairs(f.roleChips or {}) do c:Hide() end
  if #roleList >= 2 then
    f.legend:SetText("")
    local rx = 14
    for i, label in ipairs(roleList) do
      local chip = f.roleChips[i]
      if not chip then
        chip = CreateFrame("Button", nil, f)
        chip:SetHeight(20)
        chip.text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        chip.text:SetPoint("CENTER")
        local hl = chip:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.82, 0, 0.14)
        f.roleChips[i] = chip
      end
      local off = self.hiddenRoles and self.hiddenRoles[label]
      local txt = (off and "|cff707070" or "|cffffd200") .. ns.T(label) .. " (" .. roles[label] .. ")|r"
      chip.text:SetText(txt)
      local cw = math.max(48, math.ceil((chip.text:GetStringWidth() or 40) + 12))
      chip:SetWidth(cw)
      chip:ClearAllPoints()
      chip:SetPoint("BOTTOMLEFT", rx, 8)
      chip:SetScript("OnClick", function()
        self.hiddenRoles = self.hiddenRoles or {}
        self.hiddenRoles[label] = not self.hiddenRoles[label]
        self:DrawPins()
      end)
      chip:Show()
      rx = rx + cw + 4
    end
  else
    local parts = {}
    for _, label in ipairs(roleList) do parts[#parts + 1] = ns.T(label) end
    if f.you:IsShown() then parts[#parts + 1] = "|cffffffff" .. ns.T("You (arrow)") .. "|r" end
    f.legend:SetText(table.concat(parts, "    "))
  end
  local zi = self.zoneIndex or 1
  f.zone:SetText(ns.Data:UiMapName(ui) .. "  |cff9d9d9d(" .. n .. " " .. ns.T(n == 1 and "spot" or "spots")
    .. (#self.zones > 1 and (", " .. zi .. " / " .. #self.zones) or "") .. ")|r")
  f.prev:SetShown(#self.zones > 1)
  f.next:SetShown(#self.zones > 1)
  f.title:SetText(set.title)
end

-- Zones with spots, most spots first, the one you are in at the front.
function M:ZonesOf(set)
  local per, list = {}, {}
  for _, p in ipairs(set.points) do
    local ui = p.ui or ns.Data:ZoneMapAt(p.map, p.x, p.y)
    if ui then
      if not per[ui] then
        per[ui] = 0
        list[#list + 1] = ui
      end
      per[ui] = per[ui] + 1
    end
  end
  local here
  if C_Map and C_Map.GetBestMapForUnit then
    local ok, h = pcall(C_Map.GetBestMapForUnit, "player")
    if ok then here = h end
  end
  table.sort(list, function(a, b)
    if (a == here) ~= (b == here) then return a == here end
    if per[a] ~= per[b] then return per[a] > per[b] end
    return a < b
  end)
  return list
end

function M:Step(delta)
  if not self.zones or #self.zones == 0 then return end
  self.zoneIndex = ((self.zoneIndex or 1) - 1 + delta) % #self.zones + 1
  self.zoneUi = self.zones[self.zoneIndex]
  self:DrawPins()
end

-- Open the map window on a set of spots (see Build).
function M:ShowSet(set, ui)
  local f = self:BuildWindow()
  self.active = set
  self.hiddenRoles = {}
  self.zones = self:ZonesOf(set)
  if ui and not tContains(self.zones, ui) then table.insert(self.zones, 1, ui) end
  if #self.zones == 0 then
    ns:Print("no spots for " .. set.title .. " on an outdoor map (inside an instance?).")
    return false
  end
  self.zoneIndex = 1
  for i, z in ipairs(self.zones) do
    if z == ui then self.zoneIndex = i end
  end
  self.zoneUi = self.zones[self.zoneIndex]
  f:Show()
  f:Raise()
  self:DrawPins()
  -- Draw again once the window has its final size (a first open can lay
  -- the map out before the frame is sized).
  C_Timer.After(0, function()
    if f:IsShown() and self.active == set then self:DrawPins() end
  end)
  return true
end

-- A zone's own map, with the dungeon entrances in it.
local function zoneSet(id)
  local set = { key = "zone:" .. id, title = ns.Data:Name("zone", id), points = {} }
  for _, d in ipairs(ns.Data:Dungeons()) do
    if d.entrance and d.entrance.ui == id then
      set.points[#set.points + 1] = { ui = id, u = d.entrance.u, v = d.entrance.v,
        m = { kind = "entrance", name = d.name, label = (d.raid and "Raid" or "Dungeon") .. " entrance",
              color = { 0.55, 0.75, 1.00 } } }
    end
  end
  return set
end

function M:Show(kind, id)
  if kind == "zone" then return self:ShowSet(zoneSet(id), id) end
  local set = self:Build(kind, id)
  if #set.points == 0 then
    ns:Print("no map positions for " .. set.title .. ".")
    return false
  end
  return self:ShowSet(set)
end

-- A single spot given on a map (a dungeon entrance).
function M:ShowPoint(ui, u, v, title, label)
  local set = { key = "pt:" .. ui, title = title, points = {
    { ui = ui, u = u, v = v, m = { kind = "entrance", name = title, label = label or "", color = { 0.55, 0.75, 1.00 } } } } }
  return self:ShowSet(set, ui)
end

function M:Clear()
  self.active = nil
  if self.win then self.win:Hide() end
end

-- ---------------------------------------------------------------------------
-- 0.16: the map on an entry's Overview page (PageBar, UI/Inspector.lua): a
-- folding strip with the zone that has most of the entry's spots (the one
-- you are in first), the spots on it and you. Clicking the map opens the
-- map window above; a pin opens what it marks. Folded or open is kept.
--
-- mini:SetEntry(kind, id) -> true when the entry has spots on a zone map.
-- mini.onChange() is called when its height changes (folded or opened).

local MINI_H = 210
local MINI_HEAD = 22
local PIN_SIZE_MINI = 10
local MINI_KINDS = { npc = true, object = true, item = true, quest = true, zone = true }

local function miniOpen() return not (ns.db and ns.db.overviewMap == false) end

function M:MiniMap(parent, ink)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(MINI_HEAD)
  f:Hide()

  local head = CreateFrame("Button", nil, f)
  head:SetPoint("TOPLEFT")
  head:SetPoint("TOPRIGHT")
  head:SetHeight(MINI_HEAD)
  head.sign = head:CreateTexture(nil, "ARTWORK")
  head.sign:SetSize(16, 16) -- the plus / minus buttons' own size
  head.sign:SetPoint("LEFT", 2, 0)
  head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  head.text:SetPoint("LEFT", head.sign, "RIGHT", 6, 0)
  head.text:SetJustifyH("LEFT")
  head.nextBtn = ns.Button(head, ">", 20, 18, function() f:StepZone(1) end)
  head.nextBtn:SetPoint("RIGHT", -2, 0)
  head.prevBtn = ns.Button(head, "<", 20, 18, function() f:StepZone(-1) end)
  head.prevBtn:SetPoint("RIGHT", head.nextBtn, "LEFT", -2, 0)
  head.prevBtn:Hide()
  head.nextBtn:Hide()
  head.hint = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  head.hint:SetPoint("RIGHT", head.prevBtn, "LEFT", -6, 0)
  head.hint:SetJustifyH("RIGHT")
  head.text:SetPoint("RIGHT", head.hint, "LEFT", -8, 0)
  head.text:SetWordWrap(false)
  local hl = head:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.82, 0, 0.08)
  if ink then
    head.text:SetTextColor(ns.INK.header[1], ns.INK.header[2], ns.INK.header[3])
    head.text:SetShadowOffset(0, 0)
    head.hint:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
    head.hint:SetShadowOffset(0, 0)
    if ns.OnPageTheme then
      ns.OnPageTheme(function()
        head.text:SetTextColor(ns.INK.header[1], ns.INK.header[2], ns.INK.header[3])
        head.hint:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
      end)
    end
  end
  head:SetScript("OnClick", function()
    if ns.db then ns.db.overviewMap = not miniOpen() end
    if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    f:Update()
  end)
  f.head = head

  -- The map art sits straight on the page (no panel behind it); only the
  -- art itself is clickable.
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  body:SetPoint("RIGHT")
  body:SetHeight(MINI_H)
  f.body = body
  local map = CreateFrame("Button", nil, body)
  map:SetPoint("CENTER")
  map:SetSize(100, 100)
  if map.SetClipsChildren then map:SetClipsChildren(true) end
  f.map, f.tiles, f.pins = map, {}, {}
  M.minis[f] = true -- redrawn when you explore (below)
  f.noArt = body:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.noArt:SetPoint("CENTER")
  f.noArt:SetText(ns.T("No map art for this zone on this client."))
  f.noArt:Hide()
  f.you = map:CreateTexture(nil, "OVERLAY", nil, 7)
  f.you:SetSize(16, 16)
  f.you:SetTexture("Interface\\Minimap\\MinimapArrow")
  f.you:Hide()
  map:SetScript("OnClick", function()
    if f.kind then M:Show(f.kind, f.id) end
  end)
  map:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:SetText(ns.T("Show on map"))
    GameTooltip:AddLine(ns.T("Click to open the Archivum map, with every zone and the role of each spot."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  map:SetScript("OnLeave", ns.HideTooltip)
  body:SetScript("OnSizeChanged", function() if f:IsShown() and miniOpen() then f:Draw() end end)

  function f:Draw()
    for _, pin in ipairs(self.pins) do pin:Hide() end
    self.you:Hide()
    local set, ui = self.set, self.ui
    local aw = (body:GetWidth() or 0) - 8
    if not (set and ui) or aw <= 0 then return end
    local w, h = drawArt(self, ui, aw, MINI_H - 8)
    placePins(self.pins, map, set, ui, w, h, PIN_SIZE_MINI)
    if C_Map and C_Map.GetPlayerMapPosition then
      local ok, pos = pcall(C_Map.GetPlayerMapPosition, ui, "player")
      if ok and pos and pos.GetXY then
        local x, y = pos:GetXY()
        if x and y and x > 0 and y > 0 then
          self.you:ClearAllPoints()
          self.you:SetPoint("CENTER", map, "TOPLEFT", x * w, -y * h)
          self.you:Show()
        end
      end
    end
  end

  -- Folded: the header alone; open: the map under it.
  function f:Update()
    local open = miniOpen()
    head.sign:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    body:SetShown(open)
    self:SetHeight(open and (MINI_HEAD + 4 + MINI_H) or MINI_HEAD)
    if open then self:Draw() end
    if self.onChange then self.onChange() end
  end

  function f:RefreshZoneHeader()
    local ui, zones = self.ui, self.zones or {}
    local n = 0
    for _, p in ipairs(self.set.points) do
      if spotUV(p, ui) then n = n + 1 end
    end
    local text = ns.T("Map") .. "  ·  " .. ns.Data:UiMapName(ui)
    if n > 0 then text = text .. "  ·  " .. n .. " " .. ns.T(n == 1 and "spot" or "spots") end
    if #zones > 1 then
      text = text .. "  (" .. (self.zoneIdx or 1) .. "/" .. #zones .. ")"
    end
    head.text:SetText(text)
    local multi = #zones > 1
    head.prevBtn:SetShown(multi)
    head.nextBtn:SetShown(multi)
    head.hint:ClearAllPoints()
    if multi then
      head.hint:SetPoint("RIGHT", head.prevBtn, "LEFT", -6, 0)
    else
      head.hint:SetPoint("RIGHT", -4, 0)
    end
    head.hint:SetText(ns.T("Click the map for the full window"))
  end

  function f:StepZone(delta)
    local zones = self.zones
    if not (zones and #zones > 1) then return end
    self.zoneIdx = ((self.zoneIdx or 1) - 1 + delta) % #zones + 1
    self.ui = zones[self.zoneIdx]
    self:RefreshZoneHeader()
    if miniOpen() then self:Draw() end
  end

  function f:SetEntry(kind, id)
    self.kind, self.id, self.set, self.ui, self.zones, self.zoneIdx, self.has = nil, nil, nil, nil, nil, nil, false
    if not (kind and id and MINI_KINDS[kind]) then return false end
    local ok, set = pcall(function()
      if kind == "zone" then return zoneSet(id) end
      return M:Build(kind, id)
    end)
    if not (ok and set) then return false end
    local zones = kind == "zone" and { id } or M:ZonesOf(set)
    if #zones == 0 or (kind ~= "zone" and #set.points == 0) then return false end
    self.kind, self.id, self.set, self.zones, self.zoneIdx, self.ui, self.has = kind, id, set, zones, 1, zones[1], true
    self:RefreshZoneHeader()
    self:Update()
    return true
  end

  return f
end

-- ---------------------------------------------------------------------------
-- waypoint

local function playerPos()
  if not UnitPosition then return nil end
  local ok, x, y, _, inst = pcall(UnitPosition, "player")
  if ok and type(x) == "number" and type(y) == "number" and not (issecretvalue and issecretvalue(x)) then
    return x, y, inst
  end
end

-- The spot nearest to you (same continent), else the first in the best zone.
function M:Nearest(set)
  local px, py, inst = playerPos()
  local best, bestD
  if px then
    for _, p in ipairs(set.points) do
      if p.map == inst then
        local dx, dy = p.x - px, p.y - py
        local d = dx * dx + dy * dy
        if not bestD or d < bestD then best, bestD = p, d end
      end
    end
  end
  if best then return best end
  local zone = self:BestZone(set)
  for _, p in ipairs(set.points) do
    if not zone or ns.Data:ZoneMapAt(p.map, p.x, p.y) == zone then return p end
  end
  return set.points[1]
end

function M:Waypoint(kind, id)
  local set = self:Build(kind, id)
  local p = #set.points > 0 and self:Nearest(set)
  if not p then
    ns:Print("no map positions for " .. set.title .. ".")
    return false
  end
  local ui, u, v = ns.Data:ZoneMapAt(p.map, p.x, p.y)
  if not ui then
    ns:Print(p.m.name .. " is somewhere the map can't show (an instance?).")
    return false
  end
  return self:SetWaypoint(ui, u, v, p.m.name .. (p.m.label ~= "" and (" (" .. p.m.label .. ")") or ""))
end

-- A waypoint at u, v (0..1) on a uiMap: TomTom's, else the game's own.
function M:SetWaypoint(ui, u, v, title)
  local where = string.format("%s %.1f, %.1f", ns.Data:UiMapName(ui), u * 100, v * 100)
  local TT = _G.TomTom
  if type(TT) == "table" and type(TT.AddWaypoint) == "function" then
    local ok = pcall(TT.AddWaypoint, TT, ui, u, v, { title = title, from = "Archivum", persistent = false,
                                                       minimap = true, world = true })
    if ok then
      ns:Print("TomTom waypoint: " .. title .. ", " .. where .. ".")
      return true
    end
  end
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
    if C_Map.CanSetUserWaypointOnMap then
      local okC, can = pcall(C_Map.CanSetUserWaypointOnMap, ui)
      if okC and can == false then
        ns:Print(title .. " is at " .. where .. " (the game can't put a waypoint on that map).")
        return false
      end
    end
    local ok = pcall(function()
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(ui, u, v))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
      end
    end)
    if ok then
      ns:Print("waypoint: " .. title .. ", " .. where .. ".")
      return true
    end
  end
  ns:Print(title .. " is at " .. where .. ".")
  return false
end

-- 0.16: a newly explored area shows on the maps that are open.
do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("MAP_EXPLORATION_UPDATED")
  ev:SetScript("OnEvent", function()
    if M.win and M.win:IsShown() then pcall(M.DrawPins, M) end
    for mini in pairs(M.minis) do
      if mini:IsShown() and mini.body:IsShown() and mini.set then pcall(mini.Draw, mini) end
    end
  end)
end
