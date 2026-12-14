local ADDON, ns = ...
local C = ns.C

-- Items tab: type -> subtype -> (equip slot | level band) -> item, folding like the Auction House.
local Items = { filter = "" }
ns.Items = Items

local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function byLabel(a, b)
  return a.label < b.label
end

local function byLevelThenLabel(a, b)
  if a.level ~= b.level then return a.level < b.level end
  return a.label < b.label
end

-- Sort orders for the items inside a group (the Sort button).
Items.SORTS = {
  { "level", "Sort: Level" }, { "name", "Sort: Name" }, { "ilvl", "Sort: Item level" }, { "quality", "Sort: Rarity" },
  -- 0.16: numbers the game client knows (Data:ItemStats), highest first.
  { "armor", "Sort: Armor" }, { "str", "Sort: Strength" }, { "agi", "Sort: Agility" }, { "sta", "Sort: Stamina" },
  { "int", "Sort: Intellect" }, { "spi", "Sort: Spirit" }, { "dps", "Sort: DPS" }, { "sell", "Sort: Sell price" },
}

-- Stat sorts: it.sv is the item's value (set by BuildTree), -1 when it has
-- none or the game hasn't loaded the item yet; those go last.
local STAT_SORT = { armor = true, str = true, agi = true, sta = true, int = true, spi = true, dps = true, sell = true }
local function byStat(a, b)
  if a.sv ~= b.sv then return a.sv > b.sv end
  return byLevelThenLabel(a, b)
end

-- The row's right-hand text for a stat sort: the value it is sorted by.
-- Shows "..." while the item's stats are not cached on the client yet.
local function statText(key, v, cached)
  if not cached then return "..." end
  if not v or v < 0 then return "" end
  if key == "sell" then return GetCoinTextureString and GetCoinTextureString(v) or tostring(v) end
  if key == "dps" then return string.format("%.1f", v) end
  return tostring(v)
end

-- Which way each sort runs unless turned around (right-click on Sort):
-- level and name low to high, the rest highest first.
local NATURAL_ASC = { level = true, name = true }
function Items.SortDir()
  local key = ns.db.sort and ns.db.sort.items or "level"
  local asc = NATURAL_ASC[key] or false
  if ns.db.sort and ns.db.sort.itemsReverse then asc = not asc end
  return asc and "asc" or "desc"
end

local SORT_FN = {
  level = byLevelThenLabel,
  name = byLabel,
  ilvl = function(a, b)
    if (a.itemLevel or 0) ~= (b.itemLevel or 0) then return (a.itemLevel or 0) > (b.itemLevel or 0) end
    return a.label < b.label
  end,
  quality = function(a, b)
    if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
    return byLevelThenLabel(a, b)
  end,
}

function Items:BuildTree()
  local list = ns.Data.itemIndex
  if not list then return end

  local f = self.filter:lower()
  local byType, types = {}, {}
  local shown = 0
  local filters = ns.ItemFilters
  local filtering = filters:ActiveCount() > 0

  for _, it in ipairs(list) do
    local hidden = ns.Data.Hidden(it)
    if not hidden and (f == "" or it.label:lower():find(f, 1, true)) and (not filtering or filters:Pass(it)) then
      local t = byType[it.type]
      if not t then
        t = { key = "i:" .. it.type, label = it.type, children = {}, subs = {}, count = 0 }
        byType[it.type] = t
        types[#types + 1] = t
      end
      local s = t.subs[it.sub]
      if not s then
        s = { key = "i:" .. it.type .. "/" .. it.sub, label = it.sub, children = {}, count = 0 }
        t.subs[it.sub] = s
        t.children[#t.children + 1] = s
      end
      local parent = s
      if it.group then
        local g = s.groups and s.groups[it.group]
        if not g then
          s.groups = s.groups or {}
          g = { key = s.key .. "/" .. it.group, label = it.group, order = it.groupOrder or 0,
                children = {}, count = 0 }
          s.groups[it.group] = g
          s.children[#s.children + 1] = g
        end
        g.count = g.count + 1
        parent = g
      end
      parent.children[#parent.children + 1] = it
      s.count = s.count + 1
      t.count = t.count + 1
      shown = shown + 1
    end
  end

  local sortKey = ns.db.sort and ns.db.sort.items or "level"
  local leafSort = SORT_FN[sortKey] or byLevelThenLabel
  -- A stat sort reads each shown item's value once (the game client's
  -- answer, kept for the session) and shows it on the right of the row.
  local stat = STAT_SORT[sortKey]
  if stat then leafSort = byStat end
  if ns.db.sort and ns.db.sort.itemsReverse then
    -- Turned around; items with no value (unloaded) still go last.
    local base = leafSort
    leafSort = function(a, b)
      if stat and (a.sv < 0) ~= (b.sv < 0) then return b.sv < 0 end
      return base(b, a)
    end
  end
  for _, t in ipairs(types) do
    for _, s in ipairs(t.children) do
      for _, g in ipairs(s.groups and s.children or { s }) do
        if g.children then
          for _, it in ipairs(g.children) do
            if stat then
              local st = ns.Data:ItemStats(it.id)
              local cached = st ~= nil
              local sv = st and st[sortKey] or nil
              if not sv and sortKey == "sell" and ns.Data.ItemPrice then
                local _, dbSell = ns.Data:ItemPrice(it.id)
                if dbSell then sv = dbSell; cached = true end
              end
              it.sv = sv or -1
              it.right = statText(sortKey, it.sv, cached)
            else
              it.right = (it.level or 0) > 0 and tostring(it.level) or ""
            end
          end
        end
      end
    end
  end
  table.sort(types, byLabel)
  for _, t in ipairs(types) do
    table.sort(t.children, byLabel)
    for _, s in ipairs(t.children) do
      if s.groups then
        table.sort(s.children, function(a, b)
          local ao, bo = a.order or 999, b.order or 999
          if ao ~= bo then return ao < bo end
          return a.label < b.label
        end)
        for _, g in ipairs(s.children) do
          if g.children then table.sort(g.children, leafSort) end
        end
      else
        table.sort(s.children, leafSort)
      end
    end
  end

  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(types)
  self.tree:ScrollToTop()
  self.tree:SetEmpty(ns.ListHint(self.filter, filtering and ns.T("Nothing passes the filters. Open Filters and clear some.") or nil))
  self.info:SetText(shown .. " items" .. (filtering and "  (filtered)" or ""))
end

function Items:Load()
  if not self.tree then return end
  if not ns.Data:HasData() then
    self.tree:SetNodes({})
    self.info:SetText(ns.T("No data loaded. See the Options tab."))
    return
  end
  self.info:SetText("Indexing items...")
  ns.Data:EnsureItemIndex(function(done, total)
    self.info:SetText(string.format("Indexing items... %d%%", math.floor(done / total * 100)))
  end, function(list)
    if not list then
      self.info:SetText(ns.T("No data loaded. See the Options tab."))
      return
    end
    self:BuildTree()
  end)
end

function Items:Reload()
  self.current = nil
  if self.detail then self:ShowDetail(nil) end
  self:Load()
  ns.Window:SetStatus(ns.Data:Status())
end

function Items:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  -- Professions reuses this pane for its recipe items.
  ns.Preview:Set(self.previewKey or (self == Items and "items" or "professions"), n and "item", n and n.id)
  d.portrait:Set(nil)
  if not n then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  local info, nodes = ns.Describe("item", n.id, true)
  d.header:SetEntry({ kind = "item", id = n.id, name = n.label, color = n.color or C.text,
                      icon = n.icon or UNKNOWN_ICON, you = info.you, foot = info.foot })
  d.pages:ShowEntry("item", nodes, n.id)
  d.actions:Set("item", n.id)
end

-- Opens item id on this tab (the inspect shortcut): its page, and its row
-- unfolded and selected in the list when the list shows it.
function Items:Select(id)
  ns.Window:Show("items")
  ns.Data:EnsureItemIndex(nil, function(list)
    if not list then return ns.Inspector:Open("item", id) end
    local n
    for _, it in ipairs(list) do
      if it.id == id then n = it break end
    end
    if not n then return ns.Inspector:Open("item", id) end
    self.current = n
    self:ShowDetail(n)
    self.tree:Reveal(n.key)
  end)
  return true
end

function Items:Build(content)
  local me = self
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local search = ns.SearchBox(left, 28, self.searchText or "Search items", function(text)
    me.token = (me.token or 0) + 1
    local token = me.token
    C_Timer.After(0.25, function()
      if token ~= me.token then return end
      me.filter = text or ""
      me:BuildTree()
    end)
  end)
  search:SetPoint("TOPLEFT", 8, -8)
  if self == Items then
    -- Filters only belong to the Items tab (Professions reuses this builder).
    local fb = ns.ItemFilters:CreateButton(left, function()
      if me.tree and ns.Data.itemIndex then me:BuildTree() end
    end)
    fb:SetPoint("TOPRIGHT", -8, -8)
    search:SetPoint("TOPRIGHT", fb, "TOPLEFT", -6, 0)
  else
    search:SetPoint("TOPRIGHT", -8, -8)
  end

  self.info = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.info:SetJustifyH("LEFT")
  ns.db.sort = ns.db.sort or {}
  if self == Items then
    -- Sort order of the items inside each group.
    local sortBtn = ns.CycleButton(left, 128, 22, ns.Items.SORTS, function() return ns.db.sort.items or "level" end,
      function(k)
        -- A new sort starts in its own direction.
        if ns.db.sort.items ~= k then ns.db.sort.itemsReverse = nil end
        ns.db.sort.items = k
        if me.tree and ns.Data.itemIndex then me:BuildTree() end
      end, "Sort items by", {
        menu = true,
        flip = {
          get = Items.SortDir,
          toggle = function()
            ns.db.sort.itemsReverse = not ns.db.sort.itemsReverse or nil
            if me.tree and ns.Data.itemIndex then me:BuildTree() end
          end,
        },
      })
    sortBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -40)
    self.info:SetPoint("LEFT", left, "TOPLEFT", 10, -51)
    self.info:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
  elseif self.check then
    -- A check box over the list (Professions: only the recipes that still
    -- give you skill-ups; Classes: only your class).
    local chk = self.check
    local box = ns.Checkbox(left, chk.label, ns.db[chk.key], function(on)
      ns.db[chk.key] = on
      if me.tree then me:BuildTree() end
    end)
    box:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -40)
    box:SetWidth(180)
    self.info:SetPoint("LEFT", box, "RIGHT", 4, 0)
    self.info:SetPoint("RIGHT", left, "RIGHT", -8, 0)
    self.info:SetJustifyH("RIGHT")
  else
    self.info:SetPoint("LEFT", left, "TOPLEFT", 10, -51)
    self.info:SetPoint("RIGHT", left, "RIGHT", -8, 0)
  end

  local onEnter, onLeave = ns.ItemHoverOpts()
  self.tree = ns.TreeList(left, {
    open = ns.db.open,
    stars = true,
    onEnter = onEnter,
    onLeave = onLeave,
    onSelect = function(n)
      me.current = n
      me:ShowDetail(n)
    end,
    onGroup = function(n) me.section:ShowGroup(n) end,
  })
  self.tree:SetPoint("TOPLEFT", 8, -68)
  self.tree:SetPoint("BOTTOMRIGHT", -8, 8)

  -- Detail pane: parchment on every tab built here (0.16: items, classes
  -- and trainers too, not only Professions).
  local d = ns.Page(content)
  d:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  d:SetPoint("BOTTOMRIGHT", 0, 0)
  self.detail = d

  d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  d.empty:SetPoint("CENTER")
  d.empty:SetText(self.emptyText or "Select an item")

  local body = CreateFrame("Frame", nil, d)
  body:SetAllPoints()
  d.body = body

  -- Icon (portrait for trainers on the Professions tab), name, tooltip text.
  ns.EntryHeader(body, d)
  ns.InkDetail(d)
  local onE, onL = ns.ItemHoverOpts()
  d.tree = ns.TreeList(body, {
    ink = d.ink,
    open = ns.db.sections,
    onEnter = onE,
    onLeave = onL,
    onSelect = function(node)
      if node.link then ns.OpenEntry(node.link.kind, node.link.id) end
    end,
  })
  -- Page tabs over the sections, as in the Inspector.
  d.pages = ns.PageBar(body, d.tree)
  d.pages:SetPoint("LEFT", body, "LEFT", 16, 0)
  d.pages:SetPoint("TOP", d.header, "BOTTOM", 0, -10)
  d.pages:SetPoint("RIGHT", body, "RIGHT", -16, 0)
  d.tree:SetPoint("TOPLEFT", d.pages, "BOTTOMLEFT", 0, -6)
  d.tree:SetPoint("BOTTOMRIGHT", -16, 64)

  -- Back / forward, Link in Chat, Waypoint for the entry shown.
  d.actions = ns.EntryActions(body, { nav = true })
  d.actions:SetPoint("BOTTOMLEFT", 24, 20)
  d.foot:SetPoint("LEFT", d.actions, "RIGHT", 12, 0)
  d.foot:SetPoint("RIGHT", body, "RIGHT", -20, 0)

  d.body:Hide()

  -- A clicked group lists its items over the pane (ns.AttachSectionList).
  local sOn, sOff = ns.ItemHoverOpts()
  self.section = ns.AttachSectionList(content, d, self.tree, {
    onEnter = sOn, onLeave = sOff, preview = self.previewKey or ((self == Items) and "items" or "professions"),
    onSelect = function(n)
      me.tree:SetSelected(n.key)
      me.current = n
      me:ShowDetail(n)
    end,
  })

  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      if not me.loaded then
        me:Load()
        -- Only count it as loaded once there is data, so a later open retries.
        me.loaded = ns.Data:HasData()
      end
    end,
  }
end

ns.Window:RegisterTab("items", "Items", function(content)
  return Items:Build(content)
end)
