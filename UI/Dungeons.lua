local ADDON, ns = ...
local C = ns.C

-- Dungeons tab: a dungeon journal, drawn in the addon's own style (the
-- canvas mockup). Left, every instance as a card: journal art thumbnail,
-- name, zone and levels, your lockout; chips filter dungeons, raids and
-- "near my level". Right, a parchment page: the banner (entrance, progress,
-- Waypoint / Entrance on Map), then four page tabs:
--   Overview  what it is, where, levels, your quests and lockout, the bosses
--   Bosses    boss cards with framed portraits | the boss's 3D model, name
--             and NPC page | its loot, two lines a row, with drop chances
--   All loot  every drop of the instance, by slot
--   Quests    the instance's quests, done ones marked
--
-- With AtlasLoot Forever installed, bosses come in encounter order with
-- their curated loot tables and display ids (models that always load);
-- without it, bosses are found from ForeverDB (Data:DungeonDetail).

local D = { filter = "" }
ns.Dungeons = D

local WHITE = "Interface\\Buttons\\WHITE8X8"
local EDGE = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local BOX = "Interface\\Icons\\INV_Box_01"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local GREEN = ns.Progress and ns.Progress.GREEN or "|cff4cd95a"

-- Parchment ink (ns.INK) plus the journal's own few colours (synced when
-- Page brightness switches between light and dark pages).
local INK = ns.INK
local INK_GREEN = { 0.02, 0.30, 0.05 }
local INK_BOSS = { 0.48, 0.14, 0.01 }
local INK_RARE = { 0.20, 0.20, 0.28 }
local BRASS = { 0.48, 0.34, 0.08 }
local GOLD = { 0.78, 0.60, 0.17 }

local function syncDungeonInk()
  if ns.DarkPages and ns.DarkPages() then
    INK_GREEN[1], INK_GREEN[2], INK_GREEN[3] = 0.25, 0.88, 0.32
    INK_BOSS[1], INK_BOSS[2], INK_BOSS[3] = 1.00, 0.76, 0.30
    INK_RARE[1], INK_RARE[2], INK_RARE[3] = 0.74, 0.78, 0.90
  else
    INK_GREEN[1], INK_GREEN[2], INK_GREEN[3] = 0.02, 0.30, 0.05
    INK_BOSS[1], INK_BOSS[2], INK_BOSS[3] = 0.48, 0.14, 0.01
    INK_RARE[1], INK_RARE[2], INK_RARE[3] = 0.20, 0.20, 0.28
  end
end
syncDungeonInk()

-- The game's journal art for the classic instances, tried in order; an
-- instance without it gets a plain thumbnail.
local EJ = "Interface\\EncounterJournal\\UI-EJ-DUNGEONBUTTON-"
local ART = {
  [389] = { "RagefireChasm" }, [43] = { "WailingCaverns" }, [36] = { "Deadmines", "TheDeadmines" },
  [33] = { "ShadowfangKeep" }, [48] = { "BlackfathomDeeps" },
  [34] = { "StormwindStockades", "TheStockade", "Stockades" },
  [90] = { "Gnomeregan" }, [47] = { "RazorfenKraul" }, [189] = { "ScarletMonastery" },
  [129] = { "RazorfenDowns" }, [70] = { "Uldaman" }, [209] = { "ZulFarrak" }, [349] = { "Maraudon" },
  [109] = { "SunkenTemple", "TempleofAtalHakkar" }, [230] = { "BlackrockDepths" },
  [229] = { "BlackrockSpire", "LowerBlackrockSpire", "UpperBlackrockSpire" },
  [429] = { "DireMaul" }, [289] = { "Scholomance" }, [329] = { "Stratholme" },
  [409] = { "MoltenCore" }, [249] = { "OnyxiasLair", "Onyxia" }, [469] = { "BlackwingLair" },
  [309] = { "ZulGurub", "ZulGurubClassic" },
  [509] = { "AhnQirajRuins", "RuinsofAhnQiraj", "RuinsOfAhnQiraj" },
  [531] = { "AhnQirajTemple", "TempleofAhnQiraj", "TempleOfAhnQiraj" },
  [533] = { "Naxxramas" },
}
local ART_BY_NAME = {
  mounthyjal = { "HyjalPast", "MountHyjal", "TheBattleforMountHyjal", "CavernsOfTime" },
  cityofdalaran = { "VioletHold", "TheVioletHold" },
  karazhan = { "Karazhan" },
  karazhancrypts = { "Karazhan" },
}
local function normArtName(s)
  return type(s) == "string" and s:lower():gsub("[^%w]", "") or ""
end

-- The journal art is a 256x128 file holding a 174x96 picture. cropUV returns
-- (u0, u1, v0, v1) with aspect = width / height: cropped, never squashed.
local ART_U, ART_V = 0.68, 0.75
local function cropUV(aspect, isLoadScreen)
  if isLoadScreen then
    local u0, u1 = 0.06, 0.94
    local pic = 1.78
    if not aspect or aspect <= 0 or math.abs(aspect - pic) < 0.01 then
      return u0, u1, 0.14, 0.86
    elseif aspect < pic then
      local u = 0.72 * aspect / pic
      local m = (u0 + u1 - u) / 2
      return m, m + u, 0.14, 0.86
    else
      local v = math.min(0.88, (u1 - u0) * pic / aspect)
      local v0 = (1 - v) / 2
      return u0, u1, v0, v0 + v
    end
  end
  local pic = (ART_U * 256) / (ART_V * 128)
  if not aspect or aspect <= 0 or math.abs(aspect - pic) < 0.01 then
    return 0, ART_U, 0, ART_V
  elseif aspect < pic then
    local u = ART_V * 128 * aspect / 256
    local u0 = (ART_U - u) / 2
    return u0, u0 + u, 0, ART_V
  else
    local v = ART_U * 256 / aspect / 128
    local v0 = (ART_V - v) / 2
    return 0, ART_U, v0, v0 + v
  end
end

local function fallbackThumb(texL, d, texR)
  local al = d and d.al and d.al[1]
  local boss = al and al.bosses and al.bosses[1]
  if boss and boss.display and _G.SetPortraitTextureFromCreatureDisplayID then
    local ok = pcall(_G.SetPortraitTextureFromCreatureDisplayID, texL, boss.display)
    if ok then
      if texR then
        pcall(_G.SetPortraitTextureFromCreatureDisplayID, texR, boss.display)
        texL:SetTexCoord(0.08, 0.50, 0.28, 0.72)
        texR:SetTexCoord(0.50, 0.92, 0.28, 0.72)
      else
        texL:SetTexCoord(0.08, 0.92, 0.22, 0.78)
      end
      return true
    end
  end
  return false
end

local LOADSCREEN = "Interface\\Glues\\LoadingScreens\\LoadScreen"
local LOAD_BY_MAP = {
  [389] = { "RagefireChasm", "Orgrimmar" },
  [43]  = { "WailingCaverns" },
  [36]  = { "Deadmines", "TheDeadmines" },
  [33]  = { "ShadowfangKeep" },
  [48]  = { "BlackfathomDeeps" },
  [34]  = { "TheStockade", "Stockades", "Stormwind" },
  [90]  = { "Gnomeregan" },
  [47]  = { "RazorfenKraul" },
  [189] = { "ScarletMonastery" },
  [129] = { "RazorfenDowns" },
  [70]  = { "Uldaman" },
  [209] = { "ZulFarrak" },
  [349] = { "Maraudon" },
  [109] = { "SunkenTemple", "TempleOfAtalHakkar" },
  [230] = { "BlackrockDepths" },
  [229] = { "BlackrockSpire" },
  [429] = { "DireMaul" },
  [289] = { "Scholomance" },
  [329] = { "Stratholme" },
  [409] = { "MoltenCore" },
  [249] = { "OnyxiaLair", "OnyxiasLair" },
  [469] = { "BlackwingLair" },
  [309] = { "ZulGurub" },
  [509] = { "RuinsOfAhnQiraj", "AhnQirajRuins", "AhnQiraj" },
  [531] = { "AhnQiraj", "TempleOfAhnQiraj", "AhnQirajTemple" },
  [533] = { "Naxxramas" },
}
local LOAD_BY_NAME = {
  mounthyjal = { "Hyjal", "MountHyjal", "CavernsOfTime", "Kalimdor" },
  barrowdeepsraid = { "BarrowDeeps", "BarrowDeepsRaid", "Kalimdor" },
  cityofdalaran = { "Dalaran", "VioletHold", "EasternKingdoms" },
  hallofthanes = { "HallOfThanes", "Ironforge" },
  excavationsitewetlands = { "Wetlands", "EasternKingdoms" },
  thedrownedcity = { "DrownedCity", "Stranglethorn", "EasternKingdoms" },
  kroldokstronghold = { "KroldokStronghold", "Kalimdor" },
  alcazprison = { "AlcazPrison", "AlcazIsland", "Kalimdor" },
  blackmawhold = { "BlackmawHold", "Azshara", "Kalimdor" },
  shapersterrace = { "ShapersTerrace", "UngoroCrater", "Kalimdor" },
  karazhan = { "Karazhan" },
  karazhancrypts = { "KarazhanCrypts", "Karazhan" },
}

local function applyArt(texL, texR, file, aspect, isLoadScreen)
  local u0, u1, v0, v1 = cropUV(aspect, isLoadScreen)
  texL:SetTexture(file)
  if texR then
    local uMid = (u0 + u1) / 2
    texL:SetTexCoord(u0, uMid, v0, v1)
    texR:SetTexture(file)
    texR:SetTexCoord(uMid, u1, v0, v1)
  else
    texL:SetTexCoord(u0, u1, v0, v1)
  end
end

local function tryTexture(tex, path)
  local ok = pcall(tex.SetTexture, tex, path)
  local fid = ok and tex.GetTextureFileID and tex:GetTextureFileID()
  return ok and (not tex.GetTextureFileID or (tonumber(fid) or 0) > 0)
end

-- Puts the instance's art on texL (and texR when split for a 0->1->0 fade),
-- cropped to aspect without stretching. True when the client has the file.
function D.SetArt(texL, d, aspect, texR)
  if d and d.artFile then
    applyArt(texL, texR, d.artFile, aspect, d.artLoadScreen)
    return true, d.artFile
  end
  if d and d.artFile == false then
    return fallbackThumb(texL, d, texR)
  end
  local norm = d and normArtName(d.dngName or d.name) or ""
  -- Primary: client loading screen art (wide landscape).
  local lnames = (d and d.map and LOAD_BY_MAP[d.map]) or (norm ~= "" and LOAD_BY_NAME[norm])
  for _, n in ipairs(lnames or {}) do
    if tryTexture(texL, LOADSCREEN .. n) then
      if d then d.artFile = LOADSCREEN .. n; d.artLoadScreen = true end
      applyArt(texL, texR, LOADSCREEN .. n, aspect, true)
      return true, n
    end
  end
  -- Fallbacks: UI-EJ-DUNGEONBUTTON-*, JournalArt, then boss portrait / skull.
  local names = (d and d.map and ART[d.map]) or (norm ~= "" and ART_BY_NAME[norm])
  for _, n in ipairs(names or {}) do
    if tryTexture(texL, EJ .. n) then
      if d then d.artFile = EJ .. n; d.artLoadScreen = false end
      applyArt(texL, texR, EJ .. n, aspect, false)
      return true, n
    end
  end
  local okJ, fid = pcall(ns.Data.JournalArt, ns.Data, d)
  fid = okJ and fid or nil
  if fid and pcall(texL.SetTexture, texL, fid) then
    if d then d.artFile = fid; d.artLoadScreen = false end
    applyArt(texL, texR, fid, aspect, false)
    return true, fid
  end
  if d then d.artFile = false end
  if fallbackThumb(texL, d, texR) then return true end
  texL:SetTexture(nil)
  if texR then texR:SetTexture(nil) end
  return false
end

-- Equip slots (Data's inventoryType) for All loot, in paper-doll order.
local SLOTS = {
  { 1, "INVTYPE_HEAD", "Head" }, { 2, "INVTYPE_NECK", "Neck" }, { 3, "INVTYPE_SHOULDER", "Shoulder" },
  { 16, "INVTYPE_CLOAK", "Back" }, { 5, "INVTYPE_CHEST", "Chest" }, { 4, "INVTYPE_BODY", "Shirt" },
  { 9, "INVTYPE_WRIST", "Wrist" }, { 10, "INVTYPE_HAND", "Hands" }, { 6, "INVTYPE_WAIST", "Waist" },
  { 7, "INVTYPE_LEGS", "Legs" }, { 8, "INVTYPE_FEET", "Feet" }, { 11, "INVTYPE_FINGER", "Finger" },
  { 12, "INVTYPE_TRINKET", "Trinket" }, { 13, "INVTYPE_WEAPON", "One-Hand" },
  { 21, "INVTYPE_WEAPONMAINHAND", "Main Hand" }, { 17, "INVTYPE_2HWEAPON", "Two-Hand" },
  { 22, "INVTYPE_WEAPONOFFHAND", "Off Hand" }, { 14, "INVTYPE_SHIELD", "Off Hand" },
  { 23, "INVTYPE_HOLDABLE", "Held In Off-hand" }, { 15, "INVTYPE_RANGED", "Ranged" },
  { 26, "INVTYPE_RANGEDRIGHT", "Ranged" }, { 25, "INVTYPE_THROWN", "Thrown" }, { 28, "INVTYPE_RELIC", "Relic" },
  { 19, "INVTYPE_TABARD", "Tabard" }, { 18, "INVTYPE_BAG", "Bag" },
}
local SLOT_OF, SLOT_RANK = {}, {}
for i, s in ipairs(SLOTS) do
  local name = _G[s[2]]
  SLOT_OF[s[1]] = (type(name) == "string" and name ~= "") and name or s[3]
  SLOT_RANK[SLOT_OF[s[1]]] = SLOT_RANK[SLOT_OF[s[1]]] or i
end
SLOT_OF[20] = SLOT_OF[5] -- robes are chest pieces

local function usableOk(id)
  return not ns.db.djUsable or ns.Progress.ItemUsable(id) ~= false
end

local function itemIcon(id, it)
  if it and it.icon then return it.icon end
  if C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, id)
    if ok and icon then return icon end
  end
  return QUESTION
end

local function slotText(it)
  if not it then return "" end
  return SLOT_OF[it.inventoryType or 0] or it.subName or it.typeName or ""
end

local function itemNode(id, key, right)
  local it = ns.Data:Item(id)
  return { key = key, label = it and it.name or ns.Data:Name("item", id), link = { kind = "item", id = id },
           color = it and ns.Quality[it.quality] or C.link, icon = itemIcon(id, it), right = right }
end

local function questProgress(quests)
  local done = 0
  for _, q in ipairs(quests) do
    if ns.Progress.QuestDone(q) then done = done + 1 end
  end
  return done
end

local function levelText(d)
  if (d.maxLevel or 0) <= 0 then return nil end
  return d.minLevel == d.maxLevel and tostring(d.minLevel) or (d.minLevel .. "-" .. d.maxLevel)
end

local function resetText(sec)
  if not sec or sec <= 0 then return nil end
  if SecondsToTime then
    local ok, s = pcall(SecondsToTime, sec, true)
    if ok and type(s) == "string" and s ~= "" then return s end
  end
  local h = math.floor(sec / 3600)
  return h >= 24 and (math.floor(h / 24) .. " d " .. (h % 24) .. " h") or (h .. " h")
end

local function killed(saved, b)
  return saved and b.name and saved.killed[b.name:lower()] or false
end

-- ---------------------------------------------------------------------------
-- Small pieces in the journal's own style.

local inkStrings = setmetatable({}, { __mode = "k" })
local allChips = setmetatable({}, { __mode = "k" })

-- Text on parchment: adaptive ink, no shadow.
local function inkText(parent, font, col, size)
  local fs = parent:CreateFontString(nil, "OVERLAY", font ~= "MORPHEUS" and font or "GameFontNormal")
  if font == "MORPHEUS" then fs:SetFont(ns.MORPHEUS, size or 16, "") end
  fs:SetShadowOffset(0, 0)
  fs:SetTextColor(col[1], col[2], col[3])
  fs:SetJustifyH("LEFT")
  inkStrings[fs] = col
  return fs
end

-- A toggle chip (the mockup's rounded labels): gold rim when on. ink = on
-- parchment. get() / set(v); chip:Paint() after an outside change.
local function Chip(parent, text, get, set, ink)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetBackdrop(EDGE)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER", 0, 0)
  b.text:SetText(ns.T(text))
  if ink == nil and parent and parent.ink then ink = true end
  if ink then b.text:SetShadowOffset(0, 0) end
  b:SetSize(math.max(64, math.floor((b.text:GetStringWidth() or 50) + 22)), 20)
  function b:Paint()
    local on = get() and true or false
    local dark = ns.DarkPages and ns.DarkPages()
    if ink and not dark then
      if on then
        self:SetBackdropColor(BRASS[1], BRASS[2], BRASS[3], 0.28)
        self:SetBackdropBorderColor(BRASS[1], BRASS[2], BRASS[3], 1)
        self.text:SetTextColor(INK.header[1], INK.header[2], INK.header[3])
      else
        self:SetBackdropColor(0.24, 0.14, 0.04, 0.06)
        self:SetBackdropBorderColor(0.24, 0.14, 0.04, 0.45)
        self.text:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
      end
    elseif on then
      self:SetBackdropColor(GOLD[1], GOLD[2], GOLD[3], 0.22)
      self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
      self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    else
      self:SetBackdropColor(0, 0, 0, 0.35)
      self:SetBackdropBorderColor(0.45, 0.38, 0.26, 0.85)
      self.text:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
    end
  end
  allChips[b] = true
  b:SetScript("OnClick", function()
    set(not get())
    b:Paint()
    if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.U_CHAT_SCROLL_BUTTON) end
  end)
  b:Paint()
  return b
end

-- A scrolling list of custom rows (scaled height). make(list, i) builds a
-- row, paint(row, item) fills it; list:SetItems(items).
local function RowList(parent, baseRowH, make, paint)
  local f = CreateFrame("Frame", nil, parent)
  f.items, f.rows, f.offset = {}, {}, 0
  local rowH = math.floor(baseRowH * (ns.TextScale and ns.TextScale() or 1) + 0.5)
  local function scaleRowFonts(r)
    if not ns.ScaleFont then return end
    local sc = ns.TextScale()
    if r.name then ns.ScaleFont(r.name, r.nameFontObj or GameFontHighlightSmall, sc) end
    if r.sub then ns.ScaleFont(r.sub, GameFontDisableSmall, sc) end
    if r.prog then ns.ScaleFont(r.prog, GameFontHighlightSmall, sc) end
    if r.mark and r.mark.SetFont then ns.ScaleFont(r.mark, GameFontHighlightSmall, sc) end
    if r.pct then ns.ScaleFont(r.pct, GameFontHighlightSmall, sc) end
    if r.head then pcall(r.head.SetFont, r.head, ns.MORPHEUS, math.floor(14 * sc + 0.5), "") end
  end
  local sb = ns.ScrollBar(f, function(v)
    if f.syncing then return end
    f.offset = math.floor(v + 0.5)
    f:Refresh()
  end, function(delta)
    f.offset = f.offset + delta
    f:Refresh()
  end)
  function f:Refresh()
    local visible = math.max(1, math.floor((self:GetHeight() or 0) / rowH))
    while #self.rows < visible do
      local i = #self.rows + 1
      local r = make(self, i)
      r:SetHeight(rowH)
      scaleRowFonts(r)
      r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
      r:SetPoint("TOPRIGHT", self, "TOPRIGHT", -20, -(i - 1) * rowH)
      self.rows[i] = r
    end
    local maxOff = math.max(0, #self.items - visible)
    self.offset = math.max(0, math.min(self.offset, maxOff))
    self.syncing = true
    sb:SetMinMaxValues(0, maxOff)
    sb:SetValue(self.offset)
    self.syncing = false
    sb:SetShown(maxOff > 0)
    sb:SyncArrows()
    for i, r in ipairs(self.rows) do
      local it = self.items[self.offset + i]
      if it and i <= visible then
        r.item = it
        paint(r, it)
        r:Show()
      else
        r.item = nil
        r:Hide()
      end
    end
  end
  if ns.OnTextScale then
    ns.OnTextScale(function(_, sc)
      rowH = math.floor(baseRowH * sc + 0.5)
      for i, r in ipairs(f.rows) do
        r:SetHeight(rowH)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -(i - 1) * rowH)
        scaleRowFonts(r)
      end
      f:Refresh()
    end)
  end
  function f:SetItems(items)
    self.items = items or {}
    self:Refresh()
  end
  function f:ScrollToTop()
    self.offset = 0
    self:Refresh()
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    f.offset = f.offset - delta * 2
    f:Refresh()
  end)
  f:SetScript("OnSizeChanged", function() f:Refresh() end)
  return f
end

-- ---------------------------------------------------------------------------
-- Left: instance cards

local function dungeonRow(list, _)
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(66)
  r.sel = r:CreateTexture(nil, "BACKGROUND")
  r.sel:SetAllPoints()
  r.sel:SetColorTexture(1, 1, 1, 1)
  if not (CreateColor and pcall(r.sel.SetGradient, r.sel, "HORIZONTAL",
    CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.34), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.04))) then
    r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.2)
  end
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.06)
  local line = r:CreateTexture(nil, "BORDER")
  line:SetHeight(1)
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  line:SetColorTexture(0.12, 0.12, 0.12, 1)
  -- Wide fading thumbnail (0 -> 1 -> 0 alpha, centered pivot, no stretch).
  r.tile = CreateFrame("Frame", nil, r)
  r.tile:SetPoint("TOP", 0, -2)
  r.tile:SetPoint("BOTTOM", 0, 2)
  r.tile:SetPoint("RIGHT", r, "RIGHT", -24, 0)
  r.tile:SetWidth(280)
  r.tile:SetFrameLevel(r:GetFrameLevel())
  r.thumbL = r.tile:CreateTexture(nil, "ARTWORK", nil, 1)
  r.thumbL:SetPoint("TOPLEFT")
  r.thumbL:SetPoint("BOTTOMRIGHT", r.tile, "BOTTOM", 0, 0)
  r.thumbR = r.tile:CreateTexture(nil, "ARTWORK", nil, 1)
  r.thumbR:SetPoint("TOPLEFT", r.tile, "TOP", 0, 0)
  r.thumbR:SetPoint("BOTTOMRIGHT")
  if CreateColor then
    pcall(r.thumbL.SetGradient, r.thumbL, "HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 1))
    pcall(r.thumbR.SetGradient, r.thumbR, "HORIZONTAL", CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 0))
  end
  r.mark = r.tile:CreateTexture(nil, "ARTWORK", nil, 2)
  r.mark:SetSize(22, 22)
  r.mark:SetPoint("CENTER", r.tile, "CENTER")
  r.mark:SetAlpha(0.55)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.nameFontObj = GameFontHighlight
  r.name:SetPoint("BOTTOMLEFT", r, "LEFT", 10, 1)
  r.name:SetPoint("RIGHT", r, "RIGHT", -38, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.sub:SetPoint("RIGHT", r, "RIGHT", -38, 0)
  r.sub:SetJustifyH("LEFT")
  r.sub:SetWordWrap(false)
  r.prog = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.prog:SetPoint("RIGHT", -6, 0)
  r.name:SetShadowOffset(0, 0)
  r.sub:SetShadowOffset(0, 0)
  r.prog:SetShadowOffset(0, 0)
  -- An instance split into wings folds them under it (the game's +/- art, 24x24 on the left).
  r.fold = r:CreateTexture(nil, "OVERLAY")
  r.fold:SetSize(24, 24)
  r.fold:SetPoint("LEFT", 6, 0)
  r:SetScript("OnClick", function(b)
    local it = b.item
    if not it then return end
    if it.group then
      D:ToggleGroup(it.inst)
    else
      D:ShowDetail(it)
    end
  end)
  r:SetScript("OnEnter", function(b)
    local it = b.item
    if not it or ns.db.tooltips == false then return end
    if it.group then
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      GameTooltip:SetText(it.inst.name, GOLD[1], GOLD[2], GOLD[3])
      for _, w in ipairs(it.wings) do
        local lv = levelText(w)
        GameTooltip:AddDoubleLine(w.wing or w.name, lv or "", 1, 1, 1, 0.6, 0.6, 0.6)
      end
      GameTooltip:AddLine(ns.T(it.open and "Click to fold" or "Click to show its wings"), 0.6, 0.6, 0.6)
      GameTooltip:Show()
    elseif ns.ShowEntryCard then
      ns.ShowEntryCard(b, "dungeon", it)
    end
  end)
  r:SetScript("OnLeave", ns.HideTooltip)
  return r
end

local WING_INDENT = 16

local function paintDungeon(r, it)
  local group = it.group and it
  local d = group and it.inst or it
  -- Wings sit indented under their instance's folding card.
  local indent = (not group and d.wingOf) and WING_INDENT or 0
  local leftPad = group and 34 or (10 + indent)
  r.name:ClearAllPoints()
  r.name:SetPoint("BOTTOMLEFT", r, "LEFT", leftPad, 1)
  local w = r.tile:GetWidth() or 280
  local h = math.max(1, (r:GetHeight() or 66) - 4)
  local art = D.SetArt(r.thumbL, d, w / h, r.thumbR)
  r.thumbL:SetShown(art)
  r.thumbR:SetShown(art)
  r.mark:SetShown(not art)
  r.mark:SetTexture(SKULL)
  local cur = D.current
  r.sel:SetShown(cur == d or (group and not group.open and cur and cur.wingOf == d) or false)
  r.fold:SetShown(group and true or false)
  r.sub:SetTextColor(INK.muted[1], INK.muted[2], INK.muted[3])
  if group then
    r.fold:SetTexture(group.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    r.name:SetTextColor(INK.header[1], INK.header[2], INK.header[3])
    r.name:SetText(d.name)
    local bits = { #group.wings .. " " .. ns.T("wings") }
    local lv = levelText(group)
    if lv then bits[#bits + 1] = lv end
    r.sub:SetText(table.concat(bits, "  ·  "))
    r.prog:SetText("")
    return
  end
  -- A wing shows its own name first: "Library", "Scarlet Monastery · 29-39".
  r.name:SetTextColor(INK.text[1], INK.text[2], INK.text[3])
  r.name:SetText(d.wing or d.name)
  local bits = {}
  if d.custom then bits[#bits + 1] = ns.T("New") end
  bits[#bits + 1] = d.instName or d.where or (d.raid and ns.T("Raid") or ns.T("Dungeon"))
  local lv = levelText(d)
  if lv then bits[#bits + 1] = lv end
  r.sub:SetText(table.concat(bits, "  ·  "))
  local s = ns.Data:SavedProgress(d)
  local prog = s and (GREEN .. s.done .. "/" .. s.total .. "|r") or ""
  r.prog:SetText(ns.InkCodes and ns.InkCodes(prog) or prog)
end

-- Folding: ns.db.djOpen[instance key] = true while its wings are shown.
function D:ToggleGroup(inst)
  ns.db.djOpen = ns.db.djOpen or {}
  local k = inst.key or inst.name
  ns.db.djOpen[k] = not ns.db.djOpen[k] or nil
  self:BuildTree()
end

function D:BuildTree()
  local list = ns.Data:Dungeons()
  local f = self.filter:lower()
  local plevel = UnitLevel("player") or 1
  local items, nd, nr = {}, 0, 0
  local groups = {}
  local open = ns.db.djOpen or {}
  for _, d in ipairs(list) do
    local kindOk = (d.raid and ns.db.djRaids ~= false) or (not d.raid and ns.db.djDungeons ~= false)
    local nearOk = not ns.db.dungeonsNear or (d.maxLevel <= 0)
      or (d.minLevel <= plevel + 5 and d.maxLevel >= plevel - 5)
    if kindOk and nearOk and (f == "" or d.name:lower():find(f, 1, true) or d.dngName:lower():find(f, 1, true)) then
      if d.raid then nr = nr + 1 else nd = nd + 1 end
      local inst = d.wingOf
      if inst then
        -- The first wing that passes puts the instance's card here; the
        -- wings follow it, in the list's own order.
        local g = groups[inst]
        if not g then
          local k = inst.key or inst.name
          -- A search opens every card it matches.
          g = { group = true, inst = inst, wings = {}, open = f ~= "" or open[k] == true,
                minLevel = d.minLevel, maxLevel = d.maxLevel }
          groups[inst] = g
          items[#items + 1] = g
        end
        g.wings[#g.wings + 1] = d
        if d.maxLevel > 0 then
          g.minLevel = (g.maxLevel > 0) and math.min(g.minLevel, d.minLevel) or d.minLevel
          g.maxLevel = math.max(g.maxLevel, d.maxLevel)
        end
      else
        items[#items + 1] = d
      end
    end
  end
  -- Lay each open card's wings out right under it.
  local rows = {}
  for _, it in ipairs(items) do
    rows[#rows + 1] = it
    if it.group and it.open then
      for _, w in ipairs(it.wings) do rows[#rows + 1] = w end
    end
  end
  items = rows
  self.list:SetItems(items)
  self.listEmpty:SetText(#list == 0 and ns.T("No data loaded. See the Options tab.")
    or (#items == 0 and ns.T("Nothing matches") or ""))
  self.count:SetText(nd .. " " .. ns.T("dungeons") .. "  ·  " .. nr .. " " .. ns.T("raids"))
end

-- ---------------------------------------------------------------------------
-- Page tabs, as along the window's top (PanelTopTabButtonTemplate).

local PAGES = { { "overview", "Overview" }, { "bosses", "Bosses" }, { "loot", "All loot" }, { "quests", "Quests" } }

local function TabBar(parent, onPick)
  local name = "ArchivumJournalTabs"
  local bar = CreateFrame("Frame", name, parent)
  bar:SetHeight(36)
  bar.Tabs = {}
  for i, pg in ipairs(PAGES) do
    local b = ns.TryTemplate("Button", name .. "Tab" .. i, bar, "PanelTopTabButtonTemplate")
    if b then
      bar.templated = true
      b:SetID(i)
      if i == 1 then
        b:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2, -2)
      else
        b:SetPoint("BOTTOMLEFT", bar.Tabs[i - 1], "BOTTOMRIGHT", 3, 0)
      end
    else
      b = ns.FlatButton(bar, "", 104, 24)
      b:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2 + (i - 1) * 108, 2)
    end
    b:HookScript("OnClick", function()
      if b.off then return end
      if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      onPick(pg[1])
    end)
    bar.Tabs[i] = b
  end
  bar.numTabs = #PAGES
  local rule = bar:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -1)
  rule:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -1)
  rule:SetColorTexture(0.36, 0.2, 0.05, 0.5)
  bar.rule = rule

  -- counts[key]: a number shows "(n)" and dims the tab at 0; nil shows none.
  function bar:SetCounts(counts)
    for i, pg in ipairs(PAGES) do
      local b, c = self.Tabs[i], counts[pg[1]]
      local text = ns.T(pg[2]) .. (c and (" (" .. c .. ")") or "")
      if b.SetLabel then b:SetLabel(text) else b:SetText(text) end
      if self.templated and PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 0) end
      b.off = c ~= nil and c <= 0
      if self.templated then
        local fn = b.off and PanelTemplates_DisableTab or PanelTemplates_EnableTab
        if fn then pcall(fn, self, i) end
      end
      b:SetAlpha(b.off and 0.55 or 1)
    end
  end

  function bar:Select(key)
    for i, pg in ipairs(PAGES) do
      if pg[1] == key then
        if self.templated and PanelTemplates_SetTab then
          pcall(PanelTemplates_SetTab, self, i)
        else
          for j, b in ipairs(self.Tabs) do
            if b.SetLit then b:SetLit(j == i) end
          end
        end
      end
    end
  end

  function bar:IsOff(key)
    for i, pg in ipairs(PAGES) do
      if pg[1] == key then return self.Tabs[i].off end
    end
  end
  return bar
end

-- ---------------------------------------------------------------------------
-- The boss's 3D model on a dim stage: drag to turn, wheel to zoom. Display
-- ids from AtlasLoot load for any creature; without one the NPC id is tried.

local function BossModel(parent)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetBackdrop(EDGE)
  f:SetBackdropColor(0.12, 0.07, 0.02, 0.22)
  f:SetBackdropBorderColor(0.24, 0.14, 0.04, 0.45)
  -- A shadow under the feet.
  local floor = f:CreateTexture(nil, "BORDER")
  floor:SetSize(110, 14)
  floor:SetPoint("BOTTOM", 0, 10)
  floor:SetTexture("Interface\\Common\\ShadowOverlay-Bottom")
  floor:SetVertexColor(0, 0, 0, 0.5)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(40, 40)
  f.icon:SetPoint("CENTER")
  f.icon:SetTexture(SKULL)
  f.icon:SetAlpha(0.6)
  local ok, m = pcall(CreateFrame, "PlayerModel", nil, f)
  if not ok or not m then
    function f:Set() end
    return f
  end
  m:SetPoint("TOPLEFT", 1, -1)
  m:SetPoint("BOTTOMRIGHT", -1, 1)
  m:EnableMouse(true)
  m:EnableMouseWheel(true)
  pcall(m.SetScript, m, "OnModelLoaded", function() f.icon:Hide() end)
  m:SetScript("OnMouseDown", function(self)
    self.dragX = GetCursorPosition()
    self:SetScript("OnUpdate", function(me)
      local x = GetCursorPosition()
      me.facing = (me.facing or 0) + (x - (me.dragX or x)) / 80
      me.dragX = x
      pcall(me.SetFacing, me, me.facing)
    end)
  end)
  m:SetScript("OnMouseUp", function(self)
    self.dragX = nil
    self:SetScript("OnUpdate", nil)
  end)
  m:SetScript("OnMouseWheel", function(self, delta)
    self.zoom = math.max(0.5, math.min(2.5, (self.zoom or 1) - delta * 0.15))
    pcall(self.SetCamDistanceScale, self, self.zoom)
  end)
  f.model = m

  function f:Set(b)
    self.icon:SetTexture((b and not (b.display or b.id)) and BOX or SKULL)
    self.icon:Show()
    if not b or not (b.display or b.id) then
      m:Hide()
      return
    end
    m:Show()
    pcall(m.ClearModel, m)
    m.facing, m.zoom = 0.35, 1
    if b.display then
      if b.id then ns.Data:SaveNpcDisplay(b.id, b.display) end
      pcall(m.SetDisplayInfo, m, b.display)
    else
      pcall(m.SetCreature, m, b.id)
    end
    pcall(m.SetCamDistanceScale, m, 1)
    pcall(m.SetFacing, m, m.facing)
  end
  return f
end

-- ---------------------------------------------------------------------------
-- Bosses page: boss cards and loot rows

local function bossRow(list, _)
  local r = CreateFrame("Button", nil, list, "BackdropTemplate")
  r:SetHeight(37)
  r:SetBackdrop(EDGE)
  r.sel = r:CreateTexture(nil, "BORDER")
  r.sel:SetPoint("TOPLEFT", 1, -1)
  r.sel:SetPoint("BOTTOMRIGHT", -1, 1)
  r.sel:SetColorTexture(1, 1, 1, 1)
  if not (CreateColor and pcall(r.sel.SetGradient, r.sel, "HORIZONTAL",
    CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.45), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0.08))) then
    r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.3)
  end
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetPoint("TOPLEFT", 1, -1)
  r.hl:SetPoint("BOTTOMRIGHT", -1, 1)
  r.hl:SetColorTexture(0.36, 0.2, 0.05, 0.10)
  -- Face: the portrait in a brass frame.
  r.ring = r:CreateTexture(nil, "ARTWORK")
  r.ring:SetSize(30, 30)
  r.ring:SetPoint("LEFT", 4, 0)
  r.ring:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 1)
  r.well = r:CreateTexture(nil, "ARTWORK", nil, 1)
  r.well:SetSize(26, 26)
  r.well:SetPoint("CENTER", r.ring, "CENTER")
  r.well:SetColorTexture(0.06, 0.04, 0.02, 1)
  r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
  r.icon:SetSize(22, 22)
  r.icon:SetPoint("CENTER", r.ring, "CENTER")
  r.face = ns.NpcPortrait(r)
  r.face:SetSize(26, 26)
  r.face:SetPoint("CENTER", r.ring, "CENTER")
  r.face:SetFrameLevel(r:GetFrameLevel() + 2)
  r.name = inkText(r, "GameFontHighlightSmall", INK.text)
  r.name:SetPoint("TOPLEFT", r.ring, "TOPRIGHT", 8, -2)
  r.name:SetPoint("RIGHT", r, "RIGHT", -44, 0)
  r.name:SetWordWrap(false)
  r.sub = inkText(r, "GameFontDisableSmall", INK.muted)
  r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.sub:SetPoint("RIGHT", r, "RIGHT", -44, 0)
  r.sub:SetWordWrap(false)
  r.mark = inkText(r, "GameFontHighlightSmall", INK.muted)
  r.mark:SetPoint("RIGHT", -6, 0)
  r.mark:SetJustifyH("RIGHT")
  -- Wing and "Other loot" titles use the same row, without the card.
  r.head = inkText(r, "MORPHEUS", INK.header, 14)
  r.head:SetPoint("BOTTOMLEFT", 2, 4)
  r:SetScript("OnClick", function(b)
    if b.item and b.item.index then D:ShowBoss(b.item.index) end
  end)
  r:SetScript("OnEnter", function(b)
    local e = b.item and b.item.boss
    if e and e.id and not e.extra and ns.db.tooltips ~= false and ns.ShowEntryCard then
      ns.ShowEntryCard(b, "npc", e.id)
    end
  end)
  r:SetScript("OnLeave", ns.HideTooltip)
  return r
end

local function paintBoss(r, it)
  local card = not it.header
  r.head:SetShown(not card)
  for _, k in ipairs({ "ring", "well", "icon", "name", "sub", "mark" }) do r[k]:SetShown(card) end
  if not card then
    r:SetBackdropColor(0, 0, 0, 0)
    r:SetBackdropBorderColor(0, 0, 0, 0)
    r.sel:Hide()
    r.hl:Hide()
    r.face:Set(nil)
    r:EnableMouse(false)
    r.head:SetText(it.header)
    return
  end
  r:EnableMouse(true)
  r.hl:Show()
  local e, on = it.boss, it.index == D.bossIndex
  r.sel:SetShown(on)
  if on then
    r:SetBackdropColor(0, 0, 0, 0)
    r:SetBackdropBorderColor(BRASS[1], BRASS[2], BRASS[3], 1)
  else
    r:SetBackdropColor(0.24, 0.14, 0.04, 0.10)
    r:SetBackdropBorderColor(0.24, 0.14, 0.04, 0.30)
  end
  local col = e.extra and INK.header or (e.rare and INK_RARE or INK_BOSS)
  r.name:SetTextColor(col[1], col[2], col[3])
  r.name:SetText(e.name)
  local bits = {}
  if e.extra then
    bits[1] = #e.loot .. " items"
  else
    if (e.level or 0) > 0 then bits[#bits + 1] = "Level " .. (e.level >= 99 and "??" or e.level) end
    if e.rare then bits[#bits + 1] = ns.T("Rare") end
  end
  r.sub:SetText(table.concat(bits, "  ·  "))
  if not e.extra and killed(D.saved, e) then
    r.mark:SetTextColor(INK_GREEN[1], INK_GREEN[2], INK_GREEN[3])
    r.mark:SetText(ns.T("Killed"))
  else
    r.mark:SetText("")
  end
  local portrait = (not e.extra) and e.id and ns.db.portraits ~= false
  r.face:Set(portrait and e.id or nil)
  -- 0.16: the journal's boss icon (a 128x64 bust: its middle square) when
  -- there is no portrait, else the skull.
  local jicon
  if not portrait and not e.extra then
    local okJ, icon = pcall(ns.Data.JournalBossIcon, ns.Data, D.current, e.name)
    jicon = okJ and icon or nil
  end
  if jicon then
    r.icon:SetTexture(jicon)
    r.icon:SetTexCoord(0.25, 0.75, 0, 1)
    r.icon:SetSize(26, 26)
  else
    r.icon:SetTexture(e.extra and BOX or SKULL)
    r.icon:SetTexCoord(0, 1, 0, 1)
    r.icon:SetSize(22, 22)
  end
  r.icon:SetShown(not portrait)
end

local function lootRow(list, _)
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(32)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(0.36, 0.2, 0.05, 0.10)
  r.line = r:CreateTexture(nil, "BORDER")
  r.line:SetHeight(1)
  r.line:SetPoint("BOTTOMLEFT")
  r.line:SetPoint("BOTTOMRIGHT")
  r.line:SetColorTexture(0.24, 0.14, 0.04, 0.2)
  r.frame = r:CreateTexture(nil, "ARTWORK")
  r.frame:SetSize(28, 28)
  r.frame:SetPoint("LEFT", 2, 0)
  r.frame:SetColorTexture(0, 0, 0, 1)
  r.icon = r:CreateTexture(nil, "ARTWORK", nil, 1)
  r.icon:SetSize(26, 26)
  r.icon:SetPoint("CENTER", r.frame, "CENTER")
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.name = inkText(r, "GameFontHighlightSmall", INK.text)
  r.name:SetPoint("TOPLEFT", r.frame, "TOPRIGHT", 8, -2)
  r.name:SetPoint("RIGHT", r, "RIGHT", -58, 0)
  r.name:SetWordWrap(false)
  r.sub = inkText(r, "GameFontDisableSmall", INK.muted)
  r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.sub:SetPoint("RIGHT", r, "RIGHT", -58, 0)
  r.sub:SetWordWrap(false)
  r.pct = inkText(r, "GameFontHighlightSmall", INK.text)
  r.pct:SetPoint("TOPRIGHT", -6, -5)
  r.pct:SetJustifyH("RIGHT")
  r.barBg = r:CreateTexture(nil, "ARTWORK")
  r.barBg:SetSize(44, 4)
  r.barBg:SetPoint("TOPRIGHT", r.pct, "BOTTOMRIGHT", 0, -4)
  r.barBg:SetColorTexture(0, 0, 0, 0.25)
  r.bar = r:CreateTexture(nil, "ARTWORK", nil, 1)
  r.bar:SetHeight(4)
  r.bar:SetPoint("LEFT", r.barBg, "LEFT")
  r.head = inkText(r, "MORPHEUS", INK.header, 14)
  r.head:SetPoint("BOTTOMLEFT", 2, 4)
  r:SetScript("OnClick", function(b)
    if b.item and b.item.spell then
      local node = { link = { kind = "spell", id = b.item.spell } }
      if ns.Links and ns.Links.TryRowLink(node) then return end
      ns.OpenEntry("spell", b.item.spell)
      return
    end
    local id = b.item and b.item.id
    if not id then return end
    local node = { link = { kind = "item", id = id } }
    if ns.Links and ns.Links.TryRowLink(node) then return end
    ns.OpenEntry("item", id)
  end)
  r:SetScript("OnEnter", function(b)
    if not b.item or ns.db.tooltips == false then return end
    if b.item.spell then
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      if not pcall(GameTooltip.SetSpellByID, GameTooltip, b.item.spell) then GameTooltip:SetText(b.item.name or "") end
      GameTooltip:Show()
    elseif b.item.id then
      ns.ShowItemTooltip(b, b.item.id, "ANCHOR_RIGHT")
    end
  end)
  r:SetScript("OnLeave", ns.HideTooltip)
  return r
end

local function paintLoot(r, it)
  local row = not it.header
  for _, k in ipairs({ "frame", "icon", "name", "sub", "pct", "barBg", "bar", "line" }) do r[k]:SetShown(row) end
  r.head:SetShown(not row)
  r.hl:SetShown(row)
  if not row then
    r.head:SetText(it.header)
    return
  end
  if it.spell then
    r.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local col = ns.Ink(C.link)
    r.name:SetTextColor(col[1], col[2], col[3])
    r.name:SetText(it.name or ns.Data.SpellName(it.spell))
    local desc = ns.SpellDescription and ns.SpellDescription(it.spell)
    r.sub:SetText(desc or (ns.T("Spell") .. " " .. it.spell))
    r.pct:SetText("")
    r.barBg:Hide()
    r.bar:Hide()
    return
  end
  local item = ns.Data:Item(it.id)
  r.icon:SetTexture(itemIcon(it.id, item))
  local col = ns.Ink(item and ns.Quality[item.quality] or C.text)
  r.name:SetTextColor(col[1], col[2], col[3])
  r.name:SetText(item and item.name or ns.Data:Name("item", it.id))
  local sub = slotText(item)
  if it.from then sub = (sub ~= "" and (sub .. "  ·  ") or "") .. it.from end
  r.sub:SetText(sub)
  local c = it.chance
  local hasBar = type(c) == "number" and c > 0
  r.pct:SetText(hasBar and ns.Percent(c) or "")
  r.barBg:SetShown(hasBar)
  r.bar:SetShown(hasBar)
  if hasBar then
    local f, bc = ns.ChanceBar(c)
    r.bar:SetWidth(math.max(1, 44 * f))
    r.bar:SetColorTexture(bc[1] * 0.8, bc[2] * 0.8, bc[3] * 0.8, 1)
  end
end

-- A boss's loot as rows: AtlasLoot's groups ("Forever" drops) as titles.
local function bossLootItems(b)
  local groups, order = {}, {}
  for _, id in ipairs(b.loot) do
    if usableOk(id) then
      local g = b.lootGroup and b.lootGroup[id] or ""
      if not groups[g] then
        groups[g] = {}
        order[#order + 1] = g
      end
      local list = groups[g]
      list[#list + 1] = id
    end
  end
  local items = {}
  for _, g in ipairs(order) do
    if g ~= "" then items[#items + 1] = { header = g } end
    for _, id in ipairs(groups[g]) do
      items[#items + 1] = { id = id, chance = ns.Data:BossChance(b, id) }
    end
  end
  return items
end

function D:ShowBoss(i)
  local e = self.entries and self.entries[i]
  local bp = self.bossPage
  self.bossIndex = i
  self.bossList:Refresh()
  if not e then
    bp.model:Set(nil)
    bp.name:SetText("")
    bp.info:SetText("")
    bp.npcBtn:Hide()
    bp.loot:SetItems({})
    bp.lootEmpty:SetText("")
    return
  end
  bp.model:Set(e.extra and {} or e)
  bp.name:SetText(e.name)
  local col = e.extra and INK.header or (e.rare and INK_RARE or INK_BOSS)
  bp.name:SetTextColor(col[1], col[2], col[3])
  local lines = {}
  if e.extra then
    lines[#lines + 1] = ns.T("Other loot")
  else
    local first = {}
    if (e.level or 0) > 0 then first[#first + 1] = "Level " .. (e.level >= 99 and "??" or e.level) end
    if e.rare then first[#first + 1] = ns.T("Rare") end
    if #first > 0 then lines[#lines + 1] = table.concat(first, "  ·  ") end
    if killed(self.saved, e) then lines[#lines + 1] = "|cff1a6614Killed this lockout|r" end
  end
  if e.wing then lines[#lines + 1] = e.wing end
  lines[#lines + 1] = #e.loot .. " items"
  bp.info:SetText(table.concat(lines, "\n"))
  bp.npcBtn:SetShown(e.id ~= nil and not e.extra)
  local items = bossLootItems(e)
  if not e.extra and e.id and ns.Data.NpcSpells then
    local abs = ns.Data:NpcSpells(e.id)
    if #abs > 0 then
      items[#items + 1] = { header = ns.T("Abilities") }
      for _, sp in ipairs(abs) do
        items[#items + 1] = { spell = sp.id, name = sp.name, icon = sp.icon }
      end
    end
  end
  bp.loot:SetItems(items)
  bp.loot:ScrollToTop()
  bp.lootEmpty:SetText(#items == 0 and ((#e.loot > 0) and "Nothing here your class can use" or "No loot data") or "")
end

function D:BossItems()
  local items, wing = {}, nil
  for i, e in ipairs(self.entries) do
    if e.extra and (i == 1 or not self.entries[i - 1].extra) then
      items[#items + 1] = { header = ns.T("Other loot") }
      wing = nil
    elseif not e.extra and e.wing and e.wing ~= wing then
      wing = e.wing
      items[#items + 1] = { header = wing }
    end
    items[#items + 1] = { index = i, boss = e }
  end
  return items
end

-- ---------------------------------------------------------------------------
-- Overview, All loot and Quests: folding lists on the parchment.

function D:OverviewNodes(d, det)
  local nodes = {}
  local about = {}
  local kind = d.raid and ns.T("Raid") or ns.T("Dungeon")
  if d.custom then kind = kind .. "  ·  " .. ns.T("New in Forever") end
  about[#about + 1] = { label = kind }
  if d.where then
    local z = ns.ZoneRow("Zone: ", d.where)
    if type(z) == "table" then
      about[#about + 1] = { key = "jo:zone", label = z.label, link = z.link, color = C.link }
    else
      about[#about + 1] = { label = z }
    end
  end
  local lv = levelText(d)
  if lv then
    about[#about + 1] = { label = "Level " .. lv .. (d.enterLevel and ("  (enter from " .. d.enterLevel .. ")") or "") }
  end
  if d.entrance then
    about[#about + 1] = { label = string.format("Entrance: %s %.1f, %.1f", ns.Data:UiMapName(d.entrance.ui),
      d.entrance.u * 100, d.entrance.v * 100) }
  end
  if d.al and #d.al > 1 then
    local w = {}
    for _, t in ipairs(d.al) do w[#w + 1] = t.name or t.key end
    about[#about + 1] = { label = "Wings: " .. table.concat(w, ", ") }
  end
  ns.Group(nodes, "ABOUT", "jabout", about)

  local mine = {}
  if #det.quests > 0 then
    local done = questProgress(det.quests)
    mine[#mine + 1] = { label = "Quests: " .. done .. " of " .. #det.quests .. " done" }
  end
  local s = self.saved
  if s then
    local r = resetText(s.reset)
    mine[#mine + 1] = { label = "Saved: " .. s.done .. " of " .. s.total .. " bosses killed"
      .. (r and ("  ·  resets in " .. r) or "") }
  else
    mine[#mine + 1] = { muted = true, label = "Not saved to this instance" }
  end
  local usable = 0
  for _, e in ipairs(self.entries) do
    for _, id in ipairs(e.loot) do
      if ns.Progress.ItemUsable(id) == true then usable = usable + 1 end
    end
  end
  if usable > 0 then mine[#mine + 1] = { label = "Gear your class can use: " .. usable .. " items" } end
  ns.Group(nodes, "YOUR PROGRESS", "jmine", mine)

  local bosses = {}
  for i, e in ipairs(self.entries) do
    if not e.extra then
      bosses[#bosses + 1] = {
        key = "jo:b" .. i, label = e.name, bossIndex = i, portrait = e.id, icon = (not e.id) and SKULL or nil,
        color = e.rare and { 0.78, 0.80, 0.86 } or { 1.00, 0.50, 0.25 }, -- the tree inks them
        right = killed(s, e) and "Killed" or (#e.loot .. " items"),
      }
    end
  end
  if #bosses == 0 then bosses[1] = { muted = true, label = "No bosses found" } end
  ns.Group(nodes, "BOSSES", "jbosses", bosses, #det.bosses)
  return nodes
end

-- Every drop once, by slot (gear) or by type (the rest), with its boss.
function D:LootNodes()
  local bySlot, seen = {}, {}
  for _, e in ipairs(self.entries) do
    for _, id in ipairs(e.loot) do
      if not seen[id] and usableOk(id) then
        seen[id] = true
        local it = ns.Data:Item(id)
        local g = it and SLOT_OF[it.inventoryType or 0]
        if not g then g = (it and it.typeName) or ns.T("Other") end
        bySlot[g] = bySlot[g] or {}
        local list = bySlot[g]
        list[#list + 1] = itemNode(id, "ja:" .. id, e.name)
      end
    end
  end
  local names = {}
  for g in pairs(bySlot) do names[#names + 1] = g end
  table.sort(names, function(a, b)
    local ra, rb = SLOT_RANK[a] or 1000, SLOT_RANK[b] or 1000
    if ra ~= rb then return ra < rb end
    return a < b
  end)
  local nodes = {}
  for _, g in ipairs(names) do
    table.sort(bySlot[g], function(a, b) return a.label < b.label end)
    nodes[#nodes + 1] = { key = "s:jslot:" .. g, label = g, children = bySlot[g], count = #bySlot[g],
                          startOpen = true, section = true }
  end
  if #nodes == 0 then
    nodes[1] = { muted = true, label = ns.db.djUsable and "Nothing here your class can use" or "No loot data" }
  end
  return nodes
end

function D:LootCount()
  local seen, n = {}, 0
  for _, e in ipairs(self.entries or {}) do
    for _, id in ipairs(e.loot) do
      if not seen[id] then
        seen[id] = true
        n = n + 1
      end
    end
  end
  return n
end

function D:ShowPage(key)
  if self.bar:IsOff(key) then key = "overview" end
  self.page = key
  ns.db.djPage = key
  self.bar:Select(key)
  for k, f in pairs(self.pages) do f:SetShown(k == key) end
  local d, det = self.current, self.det
  if not d then return end
  if key == "overview" then
    self.pages.overview:SetNodes(self:OverviewNodes(d, det))
    self.pages.overview:ScrollToTop()
  elseif key == "bosses" then
    self.bossList:SetItems(self:BossItems())
    self:ShowBoss(self.bossIndex or 1)
  elseif key == "loot" then
    self.lootTree:SetNodes(self:LootNodes())
    self.lootTree:ScrollToTop()
  elseif key == "quests" then
    local kids = {}
    if #det.quests == 0 then
      kids[1] = { muted = true, label = "No quests" }
    else
      ns.LinkNodes(kids, "quest", det.quests, "jquests", nil, 200)
    end
    self.pages.quests:SetNodes(kids)
    self.pages.quests:ScrollToTop()
  end
end

-- Redraws the open page (the Usable filter changed).
function D:RefreshPage()
  for _, c in ipairs(self.usableChips or {}) do c:Paint() end
  if self.current and self.page then self:ShowPage(self.page) end
end

-- Opens dungeon d in the journal (a search hit elsewhere): its wing card
-- unfolds and the list scrolls to it.
function D:Open(d)
  if type(d) ~= "table" then return end
  ns.Window:Show("dungeons")
  if d.wingOf then
    ns.db.djOpen = ns.db.djOpen or {}
    ns.db.djOpen[d.wingOf.key or d.wingOf.name] = true
  end
  self.filter = ""
  if self.searchBox and self.searchBox.edit then self.searchBox.edit:SetText("") end
  self:BuildTree()
  self:ShowDetail(d)
  local list = self.list
  for i, it in ipairs(list.items) do
    if it == d then
      list.offset = math.max(0, i - 3)
      list:Refresh()
      break
    end
  end
end


-- Opens the instance with this key ("dng:<map>") here: a dungeon link on a
-- zone or NPC page, or a step back through the history.
function D:Select(key)
  for _, d in ipairs(ns.Data:Dungeons()) do
    if d.key == key then
      self:Open(d)
      return true
    end
  end
  return false
end
function D:ShowDetail(d)
  local p = self.detail
  local same = self.current == d
  self.current = d
  ns.Preview:Set("dungeons", nil) -- the journal shows its own model
  self.list:Refresh()
  if not d then
    p.body:Hide()
    p.empty:Show()
    return
  end
  p.empty:Hide()
  p.body:Show()
  if d.key then ns.Nav:Visit("dungeon", d.key) end
  local det = ns.Data:DungeonDetail(d)
  self.det = det
  self.saved = ns.Data:SavedProgress(d)
  local entries = {}
  for _, b in ipairs(det.bosses) do entries[#entries + 1] = b end
  for _, b in ipairs(det.extras or {}) do
    b.extra = true
    entries[#entries + 1] = b
  end
  self.entries = entries
  if not same then self.bossIndex = 1 end

  -- Banner.
  local ban = p.banner
  ban.name:SetText(d.name)
  local bits = { d.raid and ns.T("Raid") or ns.T("Dungeon") }
  if d.custom then bits[#bits + 1] = ns.T("New in Forever") end
  if d.entrance then
    bits[#bits + 1] = string.format("%s %.1f, %.1f", ns.Data:UiMapName(d.entrance.ui), d.entrance.u * 100, d.entrance.v * 100)
  elseif d.where then
    bits[#bits + 1] = d.where
  end
  local lv = levelText(d)
  if lv then bits[#bits + 1] = "Level " .. lv end
  ban.sub:SetText(table.concat(bits, "  ·  "))
  local prog = {}
  local bossCount = #det.bosses
  if self.saved then
    prog[#prog + 1] = "Bosses defeated: " .. self.saved.done .. " / " .. self.saved.total
  elseif bossCount > 0 then
    prog[#prog + 1] = bossCount .. " bosses"
  end
  if #det.quests > 0 then prog[#prog + 1] = "Quests done: " .. questProgress(det.quests) .. " / " .. #det.quests end
  ban.prog:SetText(table.concat(prog, "   ·   "))
  ban.wayBtn:SetShown(d.entrance ~= nil)
  ban.mapBtn:SetShown(d.entrance ~= nil)

  self.bar:SetCounts({ bosses = #det.bosses, loot = self:LootCount(), quests = #det.quests })
  self:ShowPage(ns.db.djPage or "bosses")
end

-- ---------------------------------------------------------------------------
-- Build

function D:Build(content)
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local search = ns.SearchBox(left, 28, "Search dungeons", function(text)
    D.filter = text or ""
    D:BuildTree()
  end)
  search:SetPoint("TOPLEFT", 8, -8)
  search:SetPoint("TOPRIGHT", -8, -8)
  self.searchBox = search

  -- Chips: Dungeons, Raids, Near my level.
  local rebuild = function() D:BuildTree() end
  local cD = Chip(left, "Dungeons", function() return ns.db.djDungeons ~= false end,
    function(v) ns.db.djDungeons = v; rebuild() end)
  cD:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 2, -7)
  local cR = Chip(left, "Raids", function() return ns.db.djRaids ~= false end,
    function(v) ns.db.djRaids = v; rebuild() end)
  cR:SetPoint("LEFT", cD, "RIGHT", 6, 0)
  local cN = Chip(left, "Near my level", function() return ns.db.dungeonsNear end,
    function(v) ns.db.dungeonsNear = v; rebuild() end)
  cN:SetPoint("LEFT", cR, "RIGHT", 6, 0)

  self.count = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.count:SetPoint("BOTTOMLEFT", 10, 8)
  self.count:SetPoint("BOTTOMRIGHT", -10, 8)
  self.count:SetJustifyH("LEFT")

  self.list = RowList(left, 66, dungeonRow, paintDungeon)
  self.list:SetPoint("TOPLEFT", 6, -66)
  self.list:SetPoint("BOTTOMRIGHT", -6, 24)
  self.listEmpty = left:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  self.listEmpty:SetPoint("TOP", self.list, "TOP", 0, -30)

  -- Right: the parchment page.
  local p = ns.Page(content)
  p:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  p:SetPoint("BOTTOMRIGHT", 0, 0)
  self.detail = p

  p.empty = inkText(p, "GameFontNormal", INK.muted)
  p.empty:SetPoint("CENTER")
  p.empty:SetJustifyH("CENTER")
  p.empty:SetText(ns.T("Select a dungeon or raid"))

  local body = CreateFrame("Frame", nil, p)
  body:SetAllPoints()
  p.body = body

  -- Banner: name, where and levels, progress with the buttons on its right.
  local ban = CreateFrame("Frame", nil, body)
  ban:SetPoint("TOPLEFT", 16, -12)
  ban:SetPoint("TOPRIGHT", -16, -12)
  ban:SetHeight(76)
  p.banner = ban
  ban.name = inkText(ban, "MORPHEUS", INK.header, 24)
  ban.name:SetPoint("TOPLEFT", 4, -2)
  ban.name:SetPoint("RIGHT", ban, "RIGHT", -4, 0)
  ban.name:SetWordWrap(false)
  ban.sub = inkText(ban, "GameFontHighlightSmall", INK.text)
  ban.sub:SetPoint("TOPLEFT", ban.name, "BOTTOMLEFT", 0, -6)
  ban.sub:SetPoint("RIGHT", ban, "RIGHT", -4, 0)
  ban.sub:SetWordWrap(false)
  ban.mapBtn = ns.Button(ban, "Entrance on Map", 130, 22, function()
    local d = D.current
    if d and d.entrance then
      ns.MapPins:ShowPoint(d.entrance.ui, d.entrance.u, d.entrance.v, d.name, (d.raid and "Raid" or "Dungeon") .. " entrance")
    end
  end)
  ban.mapBtn:SetPoint("BOTTOMRIGHT", ban, "BOTTOMRIGHT", 0, 2)
  ban.wayBtn = ns.Button(ban, "Waypoint", 96, 22, function()
    local d = D.current
    if d and d.entrance then
      ns.MapPins:SetWaypoint(d.entrance.ui, d.entrance.u, d.entrance.v, d.name .. " (entrance)")
    end
  end)
  ban.wayBtn:SetPoint("RIGHT", ban.mapBtn, "LEFT", -6, 0)
  ban.prog = inkText(ban, "GameFontHighlightSmall", INK.muted)
  ban.prog:SetPoint("LEFT", ban, "BOTTOMLEFT", 4, 13)
  ban.prog:SetPoint("RIGHT", ban.wayBtn, "LEFT", -8, 0)
  ban.prog:SetWordWrap(false)
  local rule = ban:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", ban, "BOTTOMLEFT", 0, -4)
  rule:SetPoint("TOPRIGHT", ban, "BOTTOMRIGHT", 0, -4)
  rule:SetColorTexture(0.36, 0.2, 0.05, 0.45)

  -- Page tabs.
  self.bar = TabBar(body, function(key) D:ShowPage(key) end)
  self.bar:SetPoint("TOPLEFT", ban, "BOTTOMLEFT", -2, -8)
  self.bar:SetPoint("RIGHT", body, "RIGHT", -16, 0)

  local area = CreateFrame("Frame", nil, body)
  area:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 4, -8)
  area:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -16, 12)
  -- The page sits on a sheet the tabs stand on, as on the other panes.
  local sheet = ns.PageSheet(body, true)
  sheet:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", -2, 0)
  sheet:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -10, 6)
  sheet:SetFrameLevel(math.max(0, body:GetFrameLevel()))
  area:SetFrameLevel(sheet:GetFrameLevel() + 2)
  self.bar:SetFrameLevel(sheet:GetFrameLevel() + 3) -- the active tab overlaps the rim
  self.bar.rule:Hide()

  local iOn, iOff = ns.ItemHoverOpts()
  local function openLink(node)
    if node.bossIndex then
      D.bossIndex = node.bossIndex
      D:ShowPage("bosses")
    elseif node.link then
      ns.OpenEntry(node.link.kind, node.link.id)
    end
  end
  local function inkTree(parent)
    return ns.TreeList(parent, { open = ns.db.sections, ink = true, onEnter = iOn, onLeave = iOff, onSelect = openLink })
  end
  local function usableChip(parent)
    local c = Chip(parent, "Usable by me", function() return ns.db.djUsable end,
      function(v) ns.db.djUsable = v; D:RefreshPage() end, true)
    D.usableChips = D.usableChips or {}
    D.usableChips[#D.usableChips + 1] = c
    return c
  end

  self.pages = {}
  self.pages.overview = inkTree(area)
  self.pages.overview:SetAllPoints()
  self.pages.quests = inkTree(area)
  self.pages.quests:SetAllPoints()
  -- All loot: the filter chip over the list.
  local lp = CreateFrame("Frame", nil, area)
  lp:SetAllPoints()
  self.pages.loot = lp
  local lc = usableChip(lp)
  lc:SetPoint("TOPRIGHT", -20, 0)
  self.lootTree = inkTree(lp)
  self.lootTree:SetPoint("TOPLEFT", 0, -26)
  self.lootTree:SetPoint("BOTTOMRIGHT", 0, 0)

  -- Bosses page: boss cards | model and name | loot.
  local bp = CreateFrame("Frame", nil, area)
  bp:SetAllPoints()
  self.pages.bosses = bp
  self.bossPage = bp
  self.bossList = RowList(bp, 40, bossRow, paintBoss)
  self.bossList:SetPoint("TOPLEFT", 0, 0)
  self.bossList:SetPoint("BOTTOMLEFT", 0, 0)
  self.bossList:SetWidth(172)

  local col = CreateFrame("Frame", nil, bp)
  col:SetPoint("TOPLEFT", self.bossList, "TOPRIGHT", 4, 0)
  col:SetPoint("BOTTOMLEFT", self.bossList, "BOTTOMRIGHT", 4, 0)
  col:SetWidth(146)
  bp.model = BossModel(col)
  bp.model:SetPoint("TOPLEFT", 0, 0)
  bp.model:SetPoint("TOPRIGHT", 0, 0)
  bp.model:SetHeight(184)
  bp.name = inkText(col, "MORPHEUS", INK_BOSS, 17)
  bp.name:SetPoint("TOPLEFT", bp.model, "BOTTOMLEFT", 2, -8)
  bp.name:SetPoint("RIGHT", col, "RIGHT", 0, 0)
  bp.name:SetWordWrap(true)
  bp.info = inkText(col, "GameFontHighlightSmall", INK.muted)
  bp.info:SetPoint("TOPLEFT", bp.name, "BOTTOMLEFT", 0, -5)
  bp.info:SetPoint("RIGHT", col, "RIGHT", 0, 0)
  bp.info:SetSpacing(3)
  bp.npcBtn = ns.Button(col, "NPC page", 100, 22, function()
    local e = D.entries and D.entries[D.bossIndex or 0]
    if e and e.id then ns.OpenEntry("npc", e.id) end
  end)
  bp.npcBtn:SetPoint("TOPLEFT", bp.info, "BOTTOMLEFT", -2, -10)

  local lootCol = CreateFrame("Frame", nil, bp)
  lootCol:SetPoint("TOPLEFT", col, "TOPRIGHT", 10, 0)
  lootCol:SetPoint("BOTTOMRIGHT", bp, "BOTTOMRIGHT", 0, 0)
  local lh = inkText(lootCol, "MORPHEUS", INK.header, 16)
  lh:SetPoint("TOPLEFT", 2, -2)
  lh:SetText(ns.T("Loot"))
  local bc = usableChip(lootCol)
  bc:SetPoint("TOPRIGHT", -20, 0)
  local lr = lootCol:CreateTexture(nil, "ARTWORK")
  lr:SetHeight(1)
  lr:SetPoint("TOPLEFT", 0, -24)
  lr:SetPoint("TOPRIGHT", -20, -24)
  lr:SetColorTexture(0.36, 0.2, 0.05, 0.4)
  bp.loot = RowList(lootCol, 34, lootRow, paintLoot)
  bp.loot:SetPoint("TOPLEFT", 0, -28)
  bp.loot:SetPoint("BOTTOMRIGHT", 0, 0)
  bp.lootEmpty = inkText(lootCol, "GameFontHighlightSmall", INK.muted)
  bp.lootEmpty:SetPoint("TOPLEFT", 4, -36)

  for _, f in pairs(self.pages) do f:Hide() end
  body:Hide()

  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      -- AtlasLoot's tables join the first time the tab opens (again later
      -- if that was during combat, when AtlasLoot waits to load).
      local all = ns.Data:Dungeons()
      local fresh = not all.alDone and ns.Data:AttachAtlasLoot()
      if not D.built or fresh then
        D.built = true
        D:BuildTree()
        if fresh and D.current then D:ShowDetail(D.current) end
      end
    end,
  }
end

function D:Reload()
  self.current = nil
  self.built = false
  if self.detail then self:ShowDetail(nil) end
  if self.list then
    self.built = true
    ns.Data:AttachAtlasLoot()
    self:BuildTree()
  end
end

if ns.OnPageTheme then
  ns.OnPageTheme(function()
    syncDungeonInk()
    for fs, col in pairs(inkStrings) do fs:SetTextColor(col[1], col[2], col[3]) end
    for c in pairs(allChips) do c:Paint() end
    if D.list then D.list:Refresh() end
    if D.bossList then D.bossList:Refresh() end
    if D.bossPage and D.bossPage.loot then D.bossPage.loot:Refresh() end
  end)
end

ns.Window:RegisterTab("dungeons", "Dungeons", function(content)
  return D:Build(content)
end)
