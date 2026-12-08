local ADDON, ns = ...

-- 0.12 entry header: the large icon (or portrait), the name, and beside them
-- the entry's own tooltip text line by line in the tooltip's colours, so the
-- page reads like hovering the entry. Long tooltips flow into two columns.
-- Shared by the detail panes of the Items, Professions, Quests, NPCs, Zones
-- and Factions tabs; the page tabs sit under it.
--
-- ns.EntryHeader(body, d) builds it into pane d (sets d.header, d.iconBtn,
-- d.icon, d.portrait, d.name, d.you, d.foot) and returns the header.
-- header:SetEntry{ kind, id, name, color, icon, portrait, you, extra, foot }.
--
-- ns.EntryTip(kind, id) -> lines { { left, {r,g,b}, right, {r,g,b} } }, native
-- (items and recipes from the game's tooltip, the rest from the hover card).

local ICON = 64
local MAX_LINES = 14
local LINE_H = 13
local ONE_COL_MAX = 80 -- px of wrapped text before it goes to two columns
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local WHITE = { 1, 1, 1 }

-- The library's idea of an item while the client hasn't loaded it.
local function itemFallback(id)
  local item = ns.Data:Item(id)
  if not item then return {} end
  local det = ns.Data:ItemDetail(id)
  local out = {}
  local kind = item.subName or item.typeName
  if det.slot then
    out[#out + 1] = { det.slot, WHITE, kind, WHITE }
  elseif kind then
    out[#out + 1] = { kind, WHITE }
  end
  if item.level > 0 then out[#out + 1] = { "Requires Level " .. item.level, WHITE } end
  return out
end

-- Tooltip lines minus the name (the header shows it) and the sell price
-- (the footer does); "Retrieving..." lines make the result not native.
local function strip(lines)
  local out, native = {}, #lines > 0
  local sell = ns.TipSellPrefix or "Sell Price"
  for i = 2, #lines do
    local l = lines[i]
    local t = l[1]:gsub("%s*\n%s*", " ")
    if ns.IsRetrieving(t) then
      native = false
    elseif t:sub(1, #sell) ~= sell then
      out[#out + 1] = { t, l[2], l[3], l[4] }
    end
  end
  return out, native
end

function ns.EntryTip(kind, id)
  if kind == "item" then
    if not ns.ItemCached(id) then
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
      return itemFallback(id), false
    end
    local out, native = strip(ns.TipLines("GetItemByID", id, "SetHyperlink", "item:" .. id))
    if #out == 0 and not native then return itemFallback(id), false end
    return out, native
  elseif kind == "spell" then
    return strip(ns.TipLines("GetSpellByID", id, "SetSpellByID", id))
  end
  local out = {}
  local card = ns.EntryCard and ns.EntryCard(kind, id)
  if card then
    for _, l in ipairs(card.lines) do out[#out + 1] = { l[1], l[2] } end
  end
  return out, true
end

function ns.EntryHeader(body, d)
  local h = CreateFrame("Frame", nil, body)
  h:SetPoint("TOPLEFT", 20, -20)
  h:SetPoint("RIGHT", body, "RIGHT", -20, 0)
  h:SetHeight(ICON)
  d.header = h

  local btn = CreateFrame("Button", nil, h)
  btn:SetSize(ICON, ICON)
  btn:SetPoint("TOPLEFT")
  btn:SetScript("OnEnter", function(b)
    if h.kind == "item" then
      ns.ShowItemTooltip(b, h.id, "ANCHOR_RIGHT")
    elseif h.kind == "spell" then
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      if pcall(GameTooltip.SetSpellByID, GameTooltip, h.id) then GameTooltip:Show() end
    end
  end)
  btn:SetScript("OnLeave", ns.HideTooltip)
  btn:SetScript("OnClick", function()
    if h.kind and ns.Links.IsChatClick() then ns.Links.Insert(h.kind, h.id) end
  end)
  d.iconBtn = btn
  d.icon = btn:CreateTexture(nil, "ARTWORK")
  d.icon:SetAllPoints()
  d.portrait = ns.NpcPortrait(btn)
  d.portrait:SetAllPoints()
  d.portrait:Set(nil)

  d.you = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  d.you:SetPoint("TOPRIGHT", 0, -5)
  d.you:SetJustifyH("RIGHT")
  d.name = h:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  d.name:SetPoint("TOPLEFT", btn, "TOPRIGHT", 14, -1)
  d.name:SetPoint("RIGHT", d.you, "LEFT", -10, 0)
  d.name:SetJustifyH("LEFT")
  d.name:SetWordWrap(false)
  -- 0.13: your reputation with a faction, top right in place of the note.
  d.repBar = ns.RepBar(h, 200, 15)
  d.repBar:SetPoint("TOPRIGHT", 0, -3)

  -- The tooltip text: one full-width column, or two (A | B) when long.
  local cols = CreateFrame("Frame", nil, h)
  cols:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -5)
  cols:SetPoint("RIGHT", h, "RIGHT")
  cols:SetHeight(1)
  local colA = CreateFrame("Frame", nil, cols)
  colA:SetPoint("TOPLEFT")
  colA:SetPoint("TOPRIGHT", cols, "TOP", -10, 0)
  colA:SetHeight(1)
  local colB = CreateFrame("Frame", nil, cols)
  colB:SetPoint("TOPLEFT", cols, "TOP", 10, 0)
  colB:SetPoint("TOPRIGHT")
  colB:SetHeight(1)
  h.cols = cols

  h.L, h.R = {}, {}
  for i = 1, MAX_LINES do
    local L = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    L:SetJustifyH("LEFT")
    L:Hide()
    local R = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    R:SetJustifyH("RIGHT")
    R:Hide()
    h.L[i], h.R[i] = L, R
  end

  -- Footer: ids and numbers the page doesn't show elsewhere (the pane anchors it).
  d.foot = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  d.foot:SetJustifyH("RIGHT")
  d.foot:SetWordWrap(false)
  if d.ink then d.foot:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3]) end

  local function paint(fs, c)
    c = c or WHITE
    if d.ink then
      c = ns.Ink(c)
      fs:SetShadowOffset(0, 0)
    end
    fs:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1)
  end

  local function place(i, l, col, y, wrap)
    local L, R = h.L[i], h.R[i]
    L:ClearAllPoints()
    R:ClearAllPoints()
    L:SetWordWrap(wrap)
    if L.SetMaxLines then L:SetMaxLines(wrap and 2 or 1) end
    L:SetText(d.ink and ns.InkCodes(l[1]) or l[1])
    paint(L, l[2])
    L:SetPoint("TOPLEFT", col, "TOPLEFT", 0, -y)
    if l[3] and l[3] ~= "" then
      R:SetText(d.ink and ns.InkCodes(l[3]) or l[3])
      paint(R, l[4])
      R:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, -y)
      R:Show()
      L:SetPoint("TOPRIGHT", R, "TOPLEFT", -8, 0)
    else
      R:Hide()
      L:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, -y)
    end
    L:Show()
    if not wrap then return LINE_H end
    return math.max(LINE_H, math.ceil(L:GetStringHeight() or LINE_H))
  end

  function h:Layout()
    for i = 1, MAX_LINES do
      self.L[i]:Hide()
      self.R[i]:Hide()
    end
    local lines = self.lines or {}
    local n = math.min(#lines, MAX_LINES)
    local y = 0
    -- Before the pane is laid out the width is unknown: two columns for now,
    -- OnSizeChanged lays it out again.
    local wide = (cols:GetWidth() or 0) > 120
    if wide then
      for i = 1, n do y = y + place(i, lines[i], cols, y, true) + 1 end
    end
    if not wide or (y > ONE_COL_MAX and n > 1) then
      for i = 1, MAX_LINES do
        self.L[i]:Hide()
        self.R[i]:Hide()
      end
      local half = math.ceil(n / 2)
      for i = 1, n do
        local inA = i <= half
        place(i, lines[i], inA and colA or colB, ((inA and i or (i - half)) - 1) * LINE_H, false)
      end
      y = half * LINE_H
    end
    self:SetHeight(math.max(ICON, 26 + y))
  end
  h:SetScript("OnSizeChanged", function(self) self:Layout() end)

  function h:Refresh()
    local lines, native = ns.EntryTip(self.kind, self.id)
    for _, l in ipairs(self.extra or {}) do lines[#lines + 1] = l end
    -- 0.16: "New in WoW Forever" right under the name.
    if self.note then table.insert(lines, 1, { self.note, ns.Data.FOREVER_COLOR }) end
    self.lines = lines
    self.pending = not native
    -- A recipe's tooltip waits on the item it makes: ask for that item.
    self.waitItem = nil
    if self.pending and self.kind == "spell" then
      local out = ns.Data:RecipeOutput(self.id)
      if out and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, out)
        self.waitItem = out
      end
    end
    self:Layout()
    if self.pending and (self.tries or 0) < 4 then
      self.tries = (self.tries or 0) + 1
      local k, i = self.kind, self.id
      C_Timer.After(0.6, function()
        if self.kind == k and self.id == i and self.pending and self:IsVisible() then self:Refresh() end
      end)
    end
  end

  -- e: kind, id, name, color, icon, portrait (npc id), you, extra (lines), foot.
  function h:SetEntry(e)
    self.kind, self.id, self.extra, self.tries = e.kind, e.id, e.extra, 0
    self.nameColor = e.color
    self.rawYou = e.you or ""
    self.note = ns.Data.ForeverNote and ns.Data:ForeverNote(e.kind, e.id) or nil
    d.icon:SetTexture(e.icon or QUESTION)
    d.portrait:Set(e.portrait)
    d.name:SetText(e.name or "")
    ns.PaintName(d, e.color)
    d.name:ClearAllPoints()
    d.name:SetPoint("TOPLEFT", d.iconBtn, "TOPRIGHT", 14, -1)
    if e.rep then
      d.repBar:SetRep(e.rep)
      d.you:SetText("")
      d.name:SetPoint("RIGHT", d.repBar, "LEFT", -10, 0)
    else
      d.repBar:SetRep(nil)
      if d.ink then
        d.you:SetShadowOffset(0, 0)
        d.you:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
      end
      d.you:SetText(d.ink and ns.InkCodes(self.rawYou) or self.rawYou)
      d.name:SetPoint("RIGHT", d.you, "LEFT", -10, 0)
    end
    d.foot:SetText(e.foot or "")
    self:Refresh()
  end

  if d.ink and ns.OnPageTheme then
    ns.OnPageTheme(function()
      d.foot:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
      d.you:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
      if h.rawYou then d.you:SetText(ns.InkCodes(h.rawYou)) end
      if h.kind then
        ns.PaintName(d, h.nameColor)
        if h.lines then h:Layout() end
      end
    end)
  end

  h:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  h:SetScript("OnEvent", function(self, _, itemId)
    if not (self.pending and self:IsVisible()) then return end
    if (self.kind == "item" and itemId == self.id) or (itemId ~= nil and itemId == self.waitItem) then self:Refresh() end
  end)

  return h
end
