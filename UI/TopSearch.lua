local ADDON, ns = ...
local C = ns.C

-- 0.16: "Search everything" in the window's title bar, beside the crest. As
-- you type, a list under the box previews the best matches of every kind;
-- click one (or pick it with the arrow keys and Enter) to open it on its own
-- tab. "See all" opens the full grouped search in the Inspector.

local S = {}
ns.TopSearch = S

local MAX_ROWS = 10
local BASE_ROW_H = 22
local WIDTH = 340
local DELAY = 0.12 -- wait for a pause in typing before searching
local function rowHeight()
  return math.floor(BASE_ROW_H * (ns.TextScale and ns.TextScale() or 1) + 0.5)
end

local KIND_LABEL = { zone = "Zone", dungeon = "Dungeon", item = "Item", quest = "Quest", npc = "NPC",
                     object = "Object", faction = "Faction", set = "Item set" }
-- Places before things: a handful of zones, dungeons, factions and sets
-- would otherwise drown under hundreds of items.
local KIND_ORDER = { zone = 1, dungeon = 2, faction = 3, set = 4, item = 5, quest = 6, npc = 7, object = 8 }

local function iconFor(e)
  if e.kind == "item" then
    local item = ns.Data:Item(e.id)
    return item and item.icon
  end
  return ns.KIND_ICON and ns.KIND_ICON[e.kind]
end

-- Places are few and what people look for most: for them a word that starts
-- with the text counts as much as the name starting with it ("dead" finds
-- The Deadmines before Deadly Poison).
local PLACE = { zone = true, dungeon = true, faction = true, set = true }

-- 0: the name starts with q; 1: one of its words does; 2: q is inside.
local function tier(e, q)
  local function of(s)
    if not s then return 2 end
    local at = s:find(q, 1, true)
    if at == 1 then return 0 end
    if at and s:find("[%s%-'\"(]" .. q:gsub("%p", "%%%0")) then return 1 end
    return 2
  end
  local t = math.min(of(e.low), of(e.en))
  if t == 1 and PLACE[e.kind] and #q >= 3 then t = 0 end
  return t
end

-- The best matches across every kind: by tier, then by kind (zones,
-- dungeons, items...), then shorter names. Same kind and name once (the
-- database has several "Elwynn Forest" objects, two Thunderfury items).
local function bestMatches(q)
  local hits, totals = ns.Data:Search(q, MAX_ROWS * 2)
  if not hits then return nil end
  local all, total = {}, 0
  for _, k in ipairs(ns.Data.SEARCH_KINDS) do
    total = total + (totals[k] or 0)
    for _, e in ipairs(hits[k] or {}) do
      all[#all + 1] = { e = e, tier = tier(e, q) }
    end
  end
  table.sort(all, function(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    local ka, kb = KIND_ORDER[a.e.kind] or 99, KIND_ORDER[b.e.kind] or 99
    if ka ~= kb then return ka < kb end
    if #a.e.low ~= #b.e.low then return #a.e.low < #b.e.low end
    return a.e.low < b.e.low
  end)
  local out, seen = {}, {}
  for _, m in ipairs(all) do
    local key = m.e.kind .. "\1" .. m.e.low
    if not seen[key] then
      seen[key] = true
      out[#out + 1] = m.e
      if #out >= MAX_ROWS then break end
    end
  end
  return out, total
end

-- Opens a match where it lives (its tab, the journal, or the Inspector).
local function open(e)
  if not e then return end
  if e.kind == "dungeon" then
    if ns.Dungeons and ns.Dungeons.Open then ns.Dungeons:Open(e.id) end
  else
    ns.OpenEntry(e.kind, e.id)
  end
end

-- y (0.16.1): the box's top below f's top edge (the book's title band);
-- w, h its size (default 230 x 20).
function S:Attach(f, x, y, w, h)
  if self.box then return end
  local top = f:GetFrameLevel()
  if f.NineSlice then top = math.max(top, f.NineSlice:GetFrameLevel()) end

  local box = ns.SearchBox(f, h or 20, "Search everything", function(text) S:Changed(text) end)
  box:SetPoint("TOPLEFT", f, "TOPLEFT", x, y or -1)
  box:SetWidth(w or 230)
  box:SetFrameLevel(top + 10)
  self.box = box
  local eb = box.edit
  eb:SetFrameLevel(top + 11)

  -- The preview list, under the box and over the page.
  local list = ns.DialogPanel(f)
  list:SetFrameStrata("DIALOG")
  list:SetWidth(math.max(WIDTH, w or 0))
  list:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -2)
  list:EnableMouse(true)
  list:Hide()
  self.list = list
  self.rows = {}
  local rh = rowHeight()
  local iconSz = math.max(14, math.floor(18 * (ns.TextScale and ns.TextScale() or 1) + 0.5))
  self.portraits = ns.PortraitPool(iconSz, true)
  for i = 1, MAX_ROWS + 1 do
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(rh)
    r:SetPoint("TOPLEFT", 10, -10 - (i - 1) * rh)
    r:SetPoint("TOPRIGHT", -10, -10 - (i - 1) * rh)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0, 0.14)
    r.hl:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(iconSz, iconSz)
    r.icon:SetPoint("LEFT", 2, 0)
    r.kind = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.kind:SetPoint("RIGHT", -4, 0)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", iconSz + 8, 0)
    r.name:SetPoint("RIGHT", r.kind, "LEFT", -6, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    if ns.ScaleFont then
      ns.ScaleFont(r.kind, GameFontDisableSmall)
      ns.ScaleFont(r.name, GameFontHighlightSmall)
    end
    r:SetScript("OnEnter", function(me)
      S:Highlight(me.index)
      if me.entry and me.entry.kind == "item" then ns.ShowItemTooltip(me, me.entry.id) end
    end)
    r:SetScript("OnLeave", ns.HideTooltip)
    r:SetScript("OnClick", function(me) S:Pick(me.index) end)
    r.index = i
    self.rows[i] = r
  end

  -- Keys: arrows move the highlight, Enter opens it, Escape clears.
  eb:HookScript("OnEnterPressed", function(me)
    S:Pick(S.sel or 1)
    me:ClearFocus()
  end)
  eb:HookScript("OnEscapePressed", function(me)
    me:SetText("")
    S:Changed("")
  end)
  pcall(eb.HookScript, eb, "OnArrowPressed", function(_, key)
    if not list:IsShown() then return end
    local n = S.count or 0
    if n == 0 then return end
    local i = S.sel or 0
    if key == "DOWN" then i = i % n + 1 elseif key == "UP" then i = (i - 2) % n + 1 else return end
    S:Highlight(i)
  end)
  -- Leaving the box closes the list, a moment later so a click on a row
  -- still lands.
  eb:HookScript("OnEditFocusLost", function()
    C_Timer.After(0.2, function()
      if not eb:HasFocus() and not list:IsMouseOver() then list:Hide() end
    end)
  end)
  eb:HookScript("OnEditFocusGained", function(me)
    if (me:GetText() or "") ~= "" and S.count and S.count > 0 then list:Show() end
  end)
  f:HookScript("OnHide", function() list:Hide() end)
end

function S:Changed(text)
  self.text = text or ""
  self.token = (self.token or 0) + 1
  local token = self.token
  C_Timer.After(DELAY, function()
    if token ~= S.token then return end
    S:Run()
  end)
end

function S:Run()
  local q = (self.text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if #q < 2 then
    self.count = 0
    self.list:Hide()
    return
  end
  if not ns.Data.searchIndex then
    self:Paint(nil, 0, ns.T("Preparing search..."))
    local token = self.token
    ns.Data:EnsureSearchIndex(function()
      if token == S.token then S:Run() end
    end)
    return
  end
  local matches, total = bestMatches(q)
  self:Paint(matches or {}, total or 0)
end

-- matches: entries; total: every match; note: a line instead of matches.
function S:Paint(matches, total, note)
  local rows, n = self.rows, 0
  self.matches, self.total = matches, total
  self.portraits:Begin(MAX_ROWS)
  for i = 1, MAX_ROWS do
    local r, e = rows[i], matches and matches[i]
    r.entry = e
    if e then
      n = i
      r.name:SetText(e.name or "")
      local col = C.text or { 1, 1, 1 }
      if e.kind == "item" then
        local item = ns.Data:Item(e.id)
        col = item and ns.Quality[item.quality] or col
      end
      r.name:SetTextColor(col[1], col[2], col[3])
      r.kind:SetText(ns.T(KIND_LABEL[e.kind] or ""))
      if e.kind == "npc" and not (ns.db and ns.db.portraits == false) then
        r.icon:Hide()
        self.portraits:Want(r, e.id, 2)
      else
        self.portraits:Want(r, nil)
        r.icon:SetTexture(iconFor(e) or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.icon:Show()
      end
      r:Show()
    else
      self.portraits:Want(r, nil)
      r:Hide()
    end
  end
  self.portraits:Finish(rows)
  -- The last line: a note, "nothing found", or "See all N matches".
  local rh = rowHeight()
  local last = rows[MAX_ROWS + 1]
  last:ClearAllPoints()
  last:SetPoint("TOPLEFT", 10, -10 - n * rh)
  last:SetPoint("TOPRIGHT", -10, -10 - n * rh)
  last.icon:Hide()
  last.kind:SetText("")
  last.entry = nil
  local c = C.muted or { 0.64, 0.6, 0.52 }
  last.name:SetTextColor(c[1], c[2], c[3])
  if note then
    last.name:SetText(note)
    last.more = false
  elseif n == 0 then
    last.name:SetText(ns.T("Nothing found"))
    last.more = false
  else
    last.name:SetText(string.format(ns.T("See all %d matches in the Inspector"), total))
    last.more = true
  end
  last:Show()
  self.count = n
  self.sel = n > 0 and 1 or nil
  self:Highlight(self.sel)
  self.list:SetHeight(20 + (n + 1) * rh)
  if self.box.edit:HasFocus() or self.list:IsMouseOver() then self.list:Show() end
end

if ns.OnTextScale then
  ns.OnTextScale(function(_, sc)
    if not S.rows then return end
    local rh = rowHeight()
    local iconSz = math.max(14, math.floor(18 * sc + 0.5))
    if S.portraits and S.portraits.SetSize then S.portraits:SetSize(iconSz) end
    for i, r in ipairs(S.rows) do
      r:SetHeight(rh)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 10, -10 - (i - 1) * rh)
      r:SetPoint("TOPRIGHT", -10, -10 - (i - 1) * rh)
      r.icon:SetSize(iconSz, iconSz)
      r.name:ClearAllPoints()
      r.name:SetPoint("LEFT", iconSz + 8, 0)
      r.name:SetPoint("RIGHT", r.kind, "LEFT", -6, 0)
      if ns.ScaleFont then
        ns.ScaleFont(r.kind, GameFontDisableSmall, sc)
        ns.ScaleFont(r.name, GameFontHighlightSmall, sc)
      end
    end
    if S.list and S.list:IsShown() then
      S.list:SetHeight(20 + ((S.count or 0) + 1) * rh)
    end
  end)
end

function S:Highlight(i)
  self.sel = i
  for j, r in ipairs(self.rows) do r.hl:SetShown(j == i) end
end

-- Opens row i, or the full search for the "See all" line.
function S:Pick(i)
  local r = i and self.rows[i]
  if not r or not r:IsShown() then return end
  if r.entry then
    open(r.entry)
  elseif r.more then
    if ns.Inspector and ns.Inspector.SearchFor then ns.Inspector:SearchFor(self.text) end
  else
    return
  end
  self.list:Hide()
  self.box.edit:ClearFocus()
end
