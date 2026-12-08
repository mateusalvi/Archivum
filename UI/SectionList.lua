local ADDON, ns = ...
local C = ns.C

-- Section preview: when a group (not an entry) is clicked in a tab's tree,
-- its pane lists everything under it, one row per entry, a bag-slot-sized
-- icon and the text of the entry's own tooltip beside it, coloured as the
-- game colours it, so you can skim without hovering each one. Sub-groups
-- become headers. Items get a light wash of their rarity colour.
--
-- ns.AttachSectionList(content, detail, opts) puts one over a tab's detail
-- pane: list:ShowGroup(node) shows it (and hides the pane), list:Close()
-- gives the pane back. opts: onSelect(n), onEnter(n, row), onLeave(n, row),
-- preview (the tab's Preview key, cleared while a group shows).

local ICON = 37        -- a bag slot
local ENTRY_H = 41
local HEADER_H = 24
local GAP = 2
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local KIND_ICON = {
  quest = "Interface\\Icons\\INV_Misc_Note_01",
  npc = "Interface\\Icons\\INV_Misc_Head_Human_01",
  object = "Interface\\Icons\\INV_Misc_Bag_10",
  zone = "Interface\\Icons\\INV_Misc_Map_01",
  faction = "Interface\\Icons\\INV_Scroll_03",
  set = "Interface\\Icons\\INV_Chest_Chain",
  spell = "Interface\\Icons\\INV_Misc_Book_09",
  dungeon = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
}
local SEP = "|cff6a6a6a  ·  |r"

local function hex(r, g, b)
  return string.format("|cff%02x%02x%02x", math.floor((r or 1) * 255 + 0.5),
    math.floor((g or 1) * 255 + 0.5), math.floor((b or 1) * 255 + 0.5))
end

local function colorOf(c)
  if type(c) ~= "table" then return 1, 1, 1 end
  if c.r then return c.r, c.g, c.b end
  return c[1] or 1, c[2] or 1, c[3] or 1
end

-- 0.16.1: on a book page the game's tooltip colours become ink (ns.Ink):
-- white the page's ink, the rest darkened to read on parchment.
local function inkOf(c)
  local r, g, b = colorOf(c)
  local k = ns.Ink({ r, g, b })
  return k[1], k[2], k[3]
end
local function inkCodes(s)
  return ns.InkCodes and ns.InkCodes(s) or s
end

-- ---------------------------------------------------------------------------
-- Tooltip lines: { left, {r,g,b}, right, {r,g,b} } from the game's tooltip
-- data, or a hidden tooltip read back where the client has no tooltip API.

local scan
local function scanTip()
  if not scan then
    scan = CreateFrame("GameTooltip", "ArchivumScanTip", nil, "GameTooltipTemplate")
  end
  scan:SetOwner(WorldFrame, "ANCHOR_NONE")
  scan:ClearLines()
  return scan
end

-- api(apiArg) is the C_TooltipInfo call, tooltip:setter(arg) the fallback.
local function tipLines(api, apiArg, setter, arg)
  local out = {}
  if C_TooltipInfo and C_TooltipInfo[api] then
    local ok, data = pcall(C_TooltipInfo[api], apiArg)
    if ok and type(data) == "table" and type(data.lines) == "table" then
      for _, ln in ipairs(data.lines) do
        if type(ln.leftText) == "string" and ln.leftText ~= "" then
          out[#out + 1] = { ln.leftText, { colorOf(ln.leftColor) },
                            type(ln.rightText) == "string" and ln.rightText or nil, { colorOf(ln.rightColor) } }
        end
      end
      if #out > 0 then return out end
    end
  end
  local tip = scanTip()
  if not pcall(tip[setter], tip, arg) then return out end
  for i = 1, tip:NumLines() or 0 do
    local L, R = _G["ArchivumScanTipTextLeft" .. i], _G["ArchivumScanTipTextRight" .. i]
    local lt = L and L:GetText()
    if type(lt) == "string" and lt ~= "" then
      local rt = R and R:IsShown() and R:GetText() or nil
      out[#out + 1] = { lt, { L:GetTextColor() }, (type(rt) == "string" and rt ~= "") and rt or nil,
                        R and { R:GetTextColor() } or { 1, 1, 1 } }
    end
  end
  tip:Hide()
  return out
end

-- "Requires Level %d" (localized) as a pattern.
local function fmtPattern(fmt)
  local p = fmt:gsub("[%%%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
  p = p:gsub("%%%%d", "%%d+"):gsub("%%%%s", ".+")
  return "^" .. p .. "$"
end
local REQ = fmtPattern(type(_G.ITEM_MIN_LEVEL) == "string" and _G.ITEM_MIN_LEVEL or "Requires Level %d")
local BIND = {}
for _, k in ipairs({ "ITEM_BIND_ON_EQUIP", "ITEM_BIND_ON_PICKUP", "ITEM_BIND_ON_USE", "ITEM_BIND_QUEST",
                     "ITEM_SOULBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT" }) do
  if type(_G[k]) == "string" then BIND[_G[k]] = true end
end
for _, t in ipairs({ "Binds when equipped", "Binds when picked up", "Binds when used", "Quest Item", "Soulbound" }) do
  BIND[t] = true
end
local SELL = type(_G.SELL_PRICE) == "string" and _G.SELL_PRICE or "Sell Price"

-- One tooltip line as a coloured piece of line 2. Lines with breaks in them
-- ("Reagents:\n...") are joined into one.
local function seg(text, c)
  text = text:gsub("%s*\n%s*", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return hex(c[1], c[2], c[3]) .. text .. "|r"
end

-- A recipe's made item (or an item) the client hasn't loaded yet.
local RETRIEVING = type(_G.RETRIEVING_ITEM_INFO) == "string" and _G.RETRIEVING_ITEM_INFO or "Retrieving item information"
local function retrieving(t)
  return t == RETRIEVING or t == "Retrieving item information"
end

-- One entry's row text: { name, color, right1, line2, right2, tint, native }.
local cache = {}

-- Whether the client has the item's data; before that its tooltip only says
-- "Retrieving item information".
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local function itemCached(id)
  if C_Item and C_Item.IsItemDataCachedByID then
    local ok, v = pcall(C_Item.IsItemDataCachedByID, id)
    if ok then return v and true or false end
  end
  if not GetItemInfo then return true end
  local ok, name = pcall(GetItemInfo, id)
  return ok and name ~= nil
end

local function itemEntry(id, n)
  local lines = itemCached(id) and tipLines("GetItemByID", id, "SetHyperlink", "item:" .. id) or {}
  if #lines == 0 then
    -- Not in the client's cache yet: what the data library knows, for now.
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    local item = ns.Data:Item(id)
    local det = item and ns.Data:ItemDetail(id)
    local q = ns.Quality[item and item.quality or 1] or ns.Quality[1]
    local kind = {}
    if det and det.slot then kind[#kind + 1] = det.slot end
    if item and (item.subName or item.typeName) then kind[#kind + 1] = item.subName or item.typeName end
    return { name = item and item.name or n.label or ("Item " .. id), color = q,
             right1 = (item and item.level > 0) and ("Requires Level " .. item.level) or "",
             line2 = table.concat(kind, "  "), right2 = "", tint = q }
  end
  local e = { name = lines[1][1], color = lines[1][2], right1 = "", right2 = "", tint = lines[1][2], native = true }
  local segs = {}
  for i = 2, #lines do
    local l = lines[i]
    local t = l[1]
    if retrieving(t) then
      -- Not loaded after all: show the rest, read it again later.
      e.native = false
    elseif t:find(REQ) and e.right1 == "" then
      e.right1 = seg(t, l[2])
    elseif BIND[t] and e.right2 == "" then
      e.right2 = seg(t, l[2])
    elseif t:sub(1, #SELL) ~= SELL then
      local s = seg(t, l[2])
      if l[3] then s = s .. "  " .. seg(l[3], l[4]) end
      segs[#segs + 1] = s
    end
  end
  e.line2 = table.concat(segs, SEP)
  return e
end

local function spellEntry(id, n)
  local lines = tipLines("GetSpellByID", id, "SetSpellByID", id)
  if #lines == 0 then
    return { name = n.label or "", color = C.gold, right1 = "", line2 = "", right2 = "" }
  end
  local segs, complete = {}, true
  for i = 2, #lines do
    local l = lines[i]
    if retrieving(l[1]) then
      -- The recipe's made item isn't loaded: skip it, read it again later.
      complete = false
    else
      local s = seg(l[1], l[2])
      if l[3] then s = s .. "  " .. seg(l[3], l[4]) end
      segs[#segs + 1] = s
    end
  end
  if not complete then
    -- Ask for the made item; GET_ITEM_INFO_RECEIVED redraws the list.
    local out = ns.Data:RecipeOutput(id)
    if out and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, out) end
  end
  return { name = lines[1][1], color = lines[1][2], right1 = "", line2 = table.concat(segs, SEP), right2 = "",
           native = complete }
end

local function cardEntry(kind, id, n)
  local card = ns.EntryCard and ns.EntryCard(kind, id)
  if not card then
    return { name = n.label or "", color = n.color or C.text, right1 = "", line2 = n.right or "", right2 = "" }
  end
  local segs = {}
  for _, l in ipairs(card.lines) do segs[#segs + 1] = seg(l[1], l[2]) end
  -- Not cached: cards carry live state (quest completed, your standing).
  return { name = card.title or n.label or "", color = card.color or C.gold, right1 = "",
           line2 = table.concat(segs, SEP), right2 = "" }
end

local function entryText(n)
  local key
  local id = ns.NodeItemId(n)
  if id then
    key = "item:" .. id
  elseif n.spell then
    key = "spell:" .. n.spell
  elseif n.dungeon then
    key = nil
  else
    local kind, eid = ns.Links.FromNode(n)
    if kind and eid then key = kind .. ":" .. tostring(eid) end
  end
  if key and cache[key] then return cache[key] end
  local e
  if id then
    e = itemEntry(id, n)
  elseif n.spell then
    e = spellEntry(n.spell, n)
  elseif n.dungeon then
    e = cardEntry("dungeon", n.dungeon, n)
  else
    local kind, eid = ns.Links.FromNode(n)
    e = cardEntry(kind, eid, n)
  end
  -- Keep it only once it came from the game (an uncached item is retried).
  if key and e.native then cache[key] = e end
  return e
end

-- For /archivum selftest: a row's text, and which way tooltips are read.
ns.SectionEntryText = entryText
function ns.SectionTooltipSource()
  return (C_TooltipInfo and C_TooltipInfo.GetItemByID) and "C_TooltipInfo" or "hidden tooltip"
end
function ns.SectionRequiresPattern() return REQ end

-- Shared with the entry header (UI/EntryHeader.lua).
ns.TipLines = tipLines
ns.ItemCached = itemCached
ns.IsRetrieving = retrieving
ns.TipSellPrefix = SELL

local function entryIcon(n)
  local id = ns.NodeItemId(n)
  if id then
    if n.icon then return n.icon end
    local tex = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
    return tex or QUESTION
  end
  local kind, kid = ns.Links.FromNode(n)
  if n.spell then kind, kid = "spell", n.spell end
  -- Quest rows carry small state icons in the tree; here the note.
  if kind == "quest" then return KIND_ICON.quest end
  if n.icon then return n.icon end
  -- 0.16: a spell's own icon, and dungeons' skull, before the generic ones.
  if kind == "spell" and tonumber(kid) then
    local tex = ns.Data:RecipeIcon(kid)
    if tex then return tex end
  end
  if n.dungeon or kind == "dungeon" then return KIND_ICON.dungeon end
  return KIND_ICON[kind] or QUESTION
end

-- ---------------------------------------------------------------------------

function ns.SectionList(parent, opts)
  opts = opts or {}
  -- On a book page (opts.ink): the page's own sheet, written in ink.
  local ink = opts.ink and true or false
  local L = ink and ns.PageSheet(parent, true) or ns.Inset(parent)
  L.ink = ink
  L.flat = {}
  L.rows = {}
  L.offset = 0
  L.maxOff = 0

  local sc = ns.TextScale and ns.TextScale() or 1
  local iconSz = math.max(26, math.floor(ICON * sc + 0.5))
  local entryH = math.floor(ENTRY_H * sc + 0.5)
  local headerH = math.floor(HEADER_H * sc + 0.5)

  L.title = L:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  L.title:SetPoint("TOPLEFT", 18, -16)
  L.title:SetJustifyH("LEFT")
  L.count = L:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  L.count:SetPoint("TOPRIGHT", -22, -20)
  L.count:SetJustifyH("RIGHT")
  L.path = L:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  L.path:SetPoint("BOTTOMLEFT", L.title, "BOTTOMRIGHT", 10, 1)
  L.path:SetPoint("RIGHT", L.count, "LEFT", -10, 0)
  L.path:SetJustifyH("LEFT")
  L.path:SetWordWrap(false)
  L.title:SetWordWrap(false)
  if ink then
    pcall(L.title.SetFont, L.title, ns.MORPHEUS, math.floor(18 * sc + 0.5), "")
    for _, fs in ipairs({ L.title, L.count, L.path }) do fs:SetShadowOffset(0, 0) end
    local m = ns.INK.muted
    L.count:SetTextColor(m[1], m[2], m[3])
    L.path:SetTextColor(m[1], m[2], m[3])
  elseif ns.ScaleFont then
    ns.ScaleFont(L.title, GameFontNormalLarge, sc)
  end
  if ns.ScaleFont then
    ns.ScaleFont(L.count, GameFontDisableSmall, sc)
    ns.ScaleFont(L.path, GameFontDisableSmall, sc)
  end

  local body = CreateFrame("Frame", nil, L)
  body:SetPoint("TOPLEFT", 10, -44)
  body:SetPoint("BOTTOMRIGHT", -8, 8)
  L.body = body

  local sb = ns.ScrollBar(body, function(v)
    if L.syncing then return end
    L.offset = math.floor(v + 0.5)
    L:Refresh()
  end, function(delta)
    L.offset = L.offset + delta * 3
    L:Refresh()
  end)

  local function applyRowFonts(r)
    if not ns.ScaleFont then return end
    ns.ScaleFont(r.name, GameFontNormal, sc)
    ns.ScaleFont(r.right1, GameFontHighlightSmall, sc)
    ns.ScaleFont(r.right2, GameFontHighlightSmall, sc)
    ns.ScaleFont(r.line2, GameFontHighlightSmall, sc)
    ns.ScaleFont(r.head, GameFontNormal, sc)
    ns.ScaleFont(r.headCount, GameFontDisableSmall, sc)
  end

  local function makeRow()
    local r = CreateFrame("Button", nil, body)
    r:RegisterForClicks("LeftButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    if ink then
      hl:SetColorTexture(1, 0.82, 0, 0.10)
    else
      hl:SetColorTexture(1, 1, 1, 0.06)
    end
    r.hl = hl
    r.rule = r:CreateTexture(nil, "BORDER")
    r.rule:SetPoint("BOTTOMLEFT", 0, 0)
    r.rule:SetPoint("BOTTOMRIGHT", 0, 0)
    r.rule:SetHeight(1)
    if ink and not ns.DarkPages() then
      r.rule:SetColorTexture(0.36, 0.2, 0.05, 0.45)
    else
      r.rule:SetColorTexture(0.78, 0.6, 0.17, 0.45)
    end

    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(iconSz, iconSz)
    r.icon:SetPoint("LEFT", 2, 0)

    r.right1 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right1:SetPoint("TOPRIGHT", -8, -5)
    r.right1:SetJustifyH("RIGHT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
    r.name:SetPoint("RIGHT", r.right1, "LEFT", -10, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.right2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right2:SetPoint("BOTTOMRIGHT", -8, 5)
    r.right2:SetJustifyH("RIGHT")
    r.line2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.line2:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 3)
    r.line2:SetPoint("RIGHT", r.right2, "LEFT", -10, 0)
    r.line2:SetJustifyH("LEFT")
    r.line2:SetWordWrap(false)

    -- Headers: the group's name and count.
    r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.head:SetJustifyH("LEFT")
    r.head:SetWordWrap(false)
    r.headCount = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.headCount:SetPoint("RIGHT", -8, 0)
    r.head:SetPoint("RIGHT", r.headCount, "LEFT", -8, 0)
    applyRowFonts(r)
    if ink then
      local t, m = ns.INK.text, ns.INK.muted
      for _, fs in ipairs({ r.name, r.right1, r.right2, r.line2, r.head, r.headCount }) do
        fs:SetShadowOffset(0, 0)
        fs:SetTextColor(t[1], t[2], t[3])
      end
      r.headCount:SetTextColor(m[1], m[2], m[3])
    end

    r:SetScript("OnClick", function(btn)
      local e = btn.entry
      if not e or e.header then return end
      if ns.Links and ns.Links.TryRowLink(e.node) then return end
      if opts.onSelect then opts.onSelect(e.node) end
    end)
    r:SetScript("OnEnter", function(btn)
      local e = btn.entry
      if e and not e.header and opts.onEnter then opts.onEnter(e.node, btn) end
    end)
    r:SetScript("OnLeave", function(btn)
      if opts.onLeave then opts.onLeave(btn.entry and btn.entry.node, btn) end
    end)
    return r
  end

  -- 0.16: flat portraits that follow their NPC as the page scrolls.
  local portraits = ns.PortraitPool(iconSz, true)

  local function paint(r, e)
    r.entry = e
    local entryOnly = not e.header
    for _, k in ipairs({ "icon", "name", "right1", "line2", "right2" }) do r[k]:SetShown(entryOnly) end
    r.head:SetShown(e.header)
    r.headCount:SetShown(e.header)
    r.rule:SetShown(e.header)
    r.hl:SetShown(entryOnly)
    if ink then
      if ns.DarkPages() then
        r.rule:SetColorTexture(0.78, 0.6, 0.17, 0.45)
      else
        r.rule:SetColorTexture(0.36, 0.2, 0.05, 0.45)
      end
      r.headCount:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
    end
    if e.header then
      portraits:Want(r, nil)
      r.bg:SetColorTexture(0, 0, 0, 0)
      r.head:ClearAllPoints()
      r.head:SetPoint("LEFT", 8 + e.depth * 14, 0)
      r.head:SetPoint("RIGHT", r.headCount, "LEFT", -8, 0)
      local c = e.depth == 0 and C.gold or C.subhead
      if ink then c = e.depth == 0 and ns.INK.header or ns.INK.muted end
      r.head:SetTextColor(c[1], c[2], c[3])
      r.head:SetText(e.node.label or "")
      r.headCount:SetText(tostring(e.node.count or ""))
      return
    end
    local n = e.node
    local t = entryText(n)
    local npc = (n.kind == "npc" and n.id) or (n.link and n.link.kind == "npc" and n.link.id) or nil
    if npc and not (ns.db and ns.db.portraits == false) then
      portraits:Want(r, npc, 2)
      r.icon:Hide()
    else
      portraits:Want(r, nil)
      r.icon:SetTexture(entryIcon(n))
    end
    local cr, cg, cb = (ink and inkOf or colorOf)(t.color)
    r.name:SetTextColor(cr, cg, cb)
    r.name:SetText(t.name or "")
    if ink then
      local tc, mc = ns.INK.text, ns.INK.muted
      r.right1:SetTextColor(tc[1], tc[2], tc[3])
      r.right2:SetTextColor(tc[1], tc[2], tc[3])
      r.line2:SetTextColor(tc[1], tc[2], tc[3])
      r.headCount:SetTextColor(mc[1], mc[2], mc[3])
      if ns.DarkPages() then
        r.hl:SetColorTexture(1, 0.82, 0, 0.10)
      else
        r.hl:SetColorTexture(0.36, 0.2, 0.05, 0.12)
      end
    end
    local tx = ink and inkCodes or tostring
    r.right1:SetText(tx(t.right1 or ""))
    r.line2:SetText(tx(t.line2 or ""))
    r.right2:SetText(tx(t.right2 or ""))
    -- Items: a light wash of the rarity colour; the rest a faint one.
    if t.tint then
      local tr, tg, tb = colorOf(t.tint)
      r.bg:SetColorTexture(tr, tg, tb, ink and 0.10 or 0.13)
    elseif ink then
      r.bg:SetColorTexture(0.36, 0.2, 0.05, 0.05)
    else
      r.bg:SetColorTexture(1, 1, 1, 0.04)
    end
  end

  local function heightOf(e) return e.header and headerH or entryH end

  function L:Refresh()
    local h = body:GetHeight() or 0
    if self.offset > self.maxOff then self.offset = self.maxOff end
    if self.offset < 0 then self.offset = 0 end
    self.syncing = true
    sb:SetMinMaxValues(0, self.maxOff)
    sb:SetValue(self.offset)
    self.syncing = false
    sb:SetShown(self.maxOff > 0)
    if sb.SyncArrows then sb:SyncArrows() end
    local y, used = 0, 0
    portraits:Begin(math.floor(h / iconSz))
    for i = 1, #self.flat - self.offset do
      local e = self.flat[self.offset + i]
      local rh = heightOf(e)
      if y + rh > h then break end
      used = i
      local r = self.rows[i]
      if not r then
        r = makeRow()
        self.rows[i] = r
      end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -y)
      r:SetPoint("TOPRIGHT", -20, -y)
      r:SetHeight(rh)
      paint(r, e)
      r:Show()
      y = y + rh + GAP
    end
    for i = used + 1, #self.rows do
      self.rows[i].entry = nil
      self.rows[i]:Hide()
    end
    portraits:Finish(self.rows)
  end

  -- The last offset that still fills the pane.
  local function computeMax()
    local h = body:GetHeight() or 0
    local y, k = 0, #L.flat
    while k > 0 do
      y = y + heightOf(L.flat[k]) + GAP
      if y - GAP > h then break end
      k = k - 1
    end
    L.maxOff = math.max(0, k)
  end

  local function walk(nodes, depth, out)
    for _, n in ipairs(nodes) do
      if n.children then
        out[#out + 1] = { header = true, node = n, depth = depth }
        walk(n.children, depth + 1, out)
      elseif not n.header and not n.muted then
        out[#out + 1] = { node = n }
      end
    end
  end

  function L:SetGroup(node, path)
    -- Tooltips change with the character (level, known recipes): read them
    -- again for each group shown.
    wipe(cache)
    local out = {}
    walk(node.children or {}, 0, out)
    self.flat = out
    self.offset = 0
    self.node = node
    local c = node.color or C.gold
    if ink then c = (c == C.gold) and ns.INK.header or ns.Ink(c) end
    self.title:SetTextColor(c[1], c[2], c[3])
    self.title:SetText(node.label or "")
    self.path:SetText(path or "")
    self.count:SetText(tostring(node.count or "") .. (node.count and "  " .. ns.T("entries") or ""))
    -- 0.13: say so when there is nothing under it.
    if not self.emptyFs then
      self.emptyFs = self:CreateFontString(nil, "OVERLAY", "GameFontDisable")
      self.emptyFs:SetPoint("TOP", self.title, "BOTTOM", 0, -40)
      self.emptyFs:SetPoint("LEFT", 20, 0)
      self.emptyFs:SetPoint("RIGHT", -20, 0)
      if ink then
        local m = ns.INK.muted
        self.emptyFs:SetTextColor(m[1], m[2], m[3])
        self.emptyFs:SetShadowOffset(0, 0)
      end
    end
    self.emptyFs:SetText(ns.T("Nothing in this group. A search or a filter may be hiding its entries."))
    self.emptyFs:SetShown(#out == 0)
    computeMax()
    self:Refresh()
  end

  if ns.OnTextScale then
    ns.OnTextScale(function(_, newSc)
      sc = newSc
      iconSz = math.max(26, math.floor(ICON * sc + 0.5))
      entryH = math.floor(ENTRY_H * sc + 0.5)
      headerH = math.floor(HEADER_H * sc + 0.5)
      if portraits.SetSize then portraits:SetSize(iconSz) end
      if ink then
        pcall(L.title.SetFont, L.title, ns.MORPHEUS, math.floor(18 * sc + 0.5), "")
      elseif ns.ScaleFont then
        ns.ScaleFont(L.title, GameFontNormalLarge, sc)
      end
      if ns.ScaleFont then
        ns.ScaleFont(L.count, GameFontDisableSmall, sc)
        ns.ScaleFont(L.path, GameFontDisableSmall, sc)
        if L.emptyFs then ns.ScaleFont(L.emptyFs, GameFontDisable, sc) end
      end
      for _, r in ipairs(L.rows) do
        r.icon:SetSize(iconSz, iconSz)
        applyRowFonts(r)
      end
      computeMax()
      L:Refresh()
    end)
  end

  if ink and ns.OnPageTheme then
    ns.OnPageTheme(function()
      local m = ns.INK.muted
      L.count:SetTextColor(m[1], m[2], m[3])
      L.path:SetTextColor(m[1], m[2], m[3])
      if L.emptyFs then L.emptyFs:SetTextColor(m[1], m[2], m[3]) end
      if L.node then
        local c = L.node.color or C.gold
        c = (c == C.gold) and ns.INK.header or ns.Ink(c)
        L.title:SetTextColor(c[1], c[2], c[3])
        L:Refresh()
      end
    end)
  end

  body:SetScript("OnSizeChanged", function()
    computeMax()
    L:Refresh()
  end)
  L:EnableMouseWheel(true)
  L:SetScript("OnMouseWheel", function(_, delta)
    L.offset = L.offset - delta * 3
    L:Refresh()
  end)

  -- Items the client had not cached come in later: paint them again.
  L:SetScript("OnEvent", function()
    if L.pending or not L:IsShown() then return end
    L.pending = true
    C_Timer.After(0.2, function()
      L.pending = false
      if L:IsShown() then L:Refresh() end
    end)
  end)
  pcall(L.RegisterEvent, L, "GET_ITEM_INFO_RECEIVED")
  return L
end

-- Path of group keys to node in a tree's nodes, as "A  ·  B" (without node).
local function pathTo(nodes, target, acc)
  for _, n in ipairs(nodes or {}) do
    if n == target then return true end
    if n.children then
      acc[#acc + 1] = n.label or ""
      if pathTo(n.children, target, acc) then return true end
      acc[#acc] = nil
    end
  end
  return false
end

function ns.AttachSectionList(content, detail, tree, opts)
  if opts.ink == nil then opts.ink = detail.ink end
  local L = ns.SectionList(content, opts)
  L:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
  L:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 0)
  L:SetFrameLevel(detail:GetFrameLevel() + 5)
  L:Hide()

  function L:ShowGroup(n)
    local acc = {}
    pathTo(tree.nodes, n, acc)
    detail:Hide()
    self:Show()
    self:SetGroup(n, table.concat(acc, "  ·  "))
    if opts.preview then ns.Preview:Set(opts.preview, nil, nil) end
  end

  function L:Close()
    if self:IsShown() then
      self:Hide()
      detail:Show()
    end
  end

  -- The tree was rebuilt (search, filters, sort): show the same group from
  -- the new nodes, where it was scrolled to, or give the pane back.
  local function find(nodes, key)
    for _, n in ipairs(nodes or {}) do
      if n.children then
        if n.key == key then return n end
        local f = find(n.children, key)
        if f then return f end
      end
    end
  end
  local setNodes = tree.SetNodes
  function tree.SetNodes(t, nodes)
    setNodes(t, nodes)
    if not (L:IsShown() and L.node) then return end
    local n = find(t.nodes, L.node.key)
    if not n then return L:Close() end
    local off = L.offset
    L:ShowGroup(n)
    L.offset = off
    L:Refresh()
  end
  return L
end
