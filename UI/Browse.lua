local ADDON, ns = ...
local C = ns.C

-- Zones and Factions tabs: one list-and-page layout shared by the
-- two (the NPCs tab's, with the entry's icon in place of a portrait).
-- Left, a searchable tree; right, the same page the Inspector shows (page
-- tabs, Link in Chat, Waypoint).
--
-- spec = {
--   key, label, kind,       tab key, tab label, Inspector kind of the leaves
--   search, empty,          search box placeholder, "Select a ..." text
--   nodes(filter, self),    returns tree nodes, how many leaves, or nil while loading
--   info(n),                optional: the line under the name for leaf n
-- }

local function Browse(spec)
  local B = { filter = "", spec = spec }

  function B:BuildTree()
    if not self.tree then return end
    if not ns.Data:HasData() then
      self.tree:SetNodes({})
      self.count:SetText(ns.T("No data loaded. See the Options tab."))
      return
    end
    local nodes, shown = spec.nodes(self.filter:lower(), self)
    if not nodes then
      self.tree:SetNodes({})
      self.count:SetText(ns.T("Loading..."))
      return
    end
    self.tree.forceOpen = (self.filter ~= "")
    self.tree:SetNodes(nodes)
    self.tree:ScrollToTop()
    self.tree:SetEmpty(ns.ListHint(self.filter))
    self.count:SetText(shown .. " " .. ns.T(spec.label):lower())
  end

  function B:ShowDetail(n)
    local d = self.detail
    self.current = n
    if self.section then self.section:Close() end
    if not n then
      d.body:Hide()
      d.empty:Show()
      d.actions:Set(nil, nil)
      return
    end
    d.empty:Hide()
    d.body:Show()
    -- The tab's own kind, or an item (a set's piece) shown in the same pane.
    local kind = n.kind or spec.kind
    local info, nodes = ns.Describe(kind, n.id, true)
    d.header:SetEntry({ kind = kind, id = n.id, name = info.name, color = info.color or C.gold, icon = info.icon,
                        you = info.you, foot = info.foot,
                        rep = kind == "faction" and ns.Progress.RepInfo(n.id) or nil })
    d.pages:ShowEntry(kind, nodes, n.id)
    d.actions:Set(kind, n.id)
    if ns.Preview then ns.Preview:Set(spec.key, kind == "item" and "item" or nil, kind == "item" and n.id or nil) end
  end

  -- Opens entry id here (another tab or the Inspector asked for it).
  function B:Select(id)
    ns.Window:Show(spec.key)
    self:ShowDetail({ id = id })
    if spec.leafKey then self.tree:Reveal(spec.leafKey(id)) end
    return true
  end

  function B:Build(content)
    local left = ns.Page(content)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(ns.LIST_W)

    local search = ns.SearchBox(left, 28, spec.search, function(text)
      B.token = (B.token or 0) + 1
      local token = B.token
      C_Timer.After(0.2, function()
        if token ~= B.token then return end
        B.filter = text or ""
        B:BuildTree()
      end)
    end)
    search:SetPoint("TOPLEFT", 8, -8)
    search:SetPoint("TOPRIGHT", -8, -8)

    self.count = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    self.count:SetPoint("TOPLEFT", 12, -46)
    self.count:SetPoint("RIGHT", -12, 0)
    self.count:SetJustifyH("LEFT")

    local hOn, hOff = ns.ItemHoverOpts()
    self.tree = ns.TreeList(left, {
      open = ns.db.open,
      stars = true,
      onEnter = hOn,
      onLeave = hOff,
      onSelect = function(n)
        if n.id then B:ShowDetail(n) end
      end,
      -- A group that is an entry itself (an item set) opens its page;
      -- plain groups preview what is under them.
      onGroup = function(n)
        if n.kind == spec.kind and n.id then return B:ShowDetail(n) end
        B.section:ShowGroup(n)
      end,
    })
    self.tree:SetPoint("TOPLEFT", 8, -62)
    self.tree:SetPoint("BOTTOMRIGHT", -8, 8)

    -- 0.16: parchment, as on the Quests and Dungeons tabs.
    local d = ns.Page(content)
    d:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
    d:SetPoint("BOTTOMRIGHT", 0, 0)
    self.detail = d

    d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    d.empty:SetPoint("CENTER")
    d.empty:SetText(ns.T(spec.empty))

    local body = CreateFrame("Frame", nil, d)
    body:SetAllPoints()
    d.body = body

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
    d.pages = ns.PageBar(body, d.tree)
    d.pages:SetPoint("LEFT", body, "LEFT", 20, 0)
    d.pages:SetPoint("TOP", d.header, "BOTTOM", 0, -10)
    d.pages:SetPoint("RIGHT", body, "RIGHT", -16, 0)
    d.tree:SetPoint("TOPLEFT", d.pages, "BOTTOMLEFT", 0, -6)
    d.tree:SetPoint("BOTTOMRIGHT", -16, 64)

    d.actions = ns.EntryActions(body, { nav = true })
    d.actions:SetPoint("BOTTOMLEFT", 24, 20)
    d.foot:SetPoint("LEFT", d.actions, "RIGHT", 12, 0)
    d.foot:SetPoint("RIGHT", body, "RIGHT", -20, 0)
    body:Hide()

    -- A clicked group lists its entries over the page.
    local sOn, sOff = ns.ItemHoverOpts()
    self.section = ns.AttachSectionList(content, d, self.tree, {
      onEnter = sOn, onLeave = sOff,
      onSelect = function(n)
        if not n.id then return end
        B.tree:SetSelected(n.key)
        B:ShowDetail(n)
      end,
    })

    return {
      onShow = function()
        ns.Window:SetStatus(ns.Data:Status())
        B:BuildTree()
      end,
    }
  end

  ns.Window:RegisterTab(spec.key, spec.label, function(content)
    return B:Build(content)
  end)
  return B
end

local function byLabel(a, b) return a.label < b.label end

local function match(filter, name)
  return filter == "" or (type(name) == "string" and name:lower():find(filter, 1, true) ~= nil)
end

-- ---------------------------------------------------------------------------
-- Zones: by continent, cities apart (as Wowhead files them).

local ZONE_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local CITY_ICON = "Interface\\Icons\\Spell_Holy_DivineSpirit"
-- Capital cities (uiMap ids, classic and modern numbering).
local CITIES = {
  [1453] = true, [1455] = true, [1457] = true, [1454] = true, [1456] = true, [1458] = true, -- classic
  [84] = true, [87] = true, [89] = true, [85] = true, [88] = true, [90] = true,             -- retail
}

-- 0.13: "10-20" for a zone row (quests and NPCs give the range).
local function levelText(ui)
  local lo, hi = ns.Data:ZoneLevels(ui)
  if not lo then return nil end
  return hi > lo and (lo .. "-" .. hi) or tostring(lo)
end

ns.ZonesTab = Browse({
  key = "zones", label = "Zones", kind = "zone", search = "Search zones", empty = "Select a zone",
  leafKey = function(id) return "zt:z:" .. id end,
  nodes = function(f)
    local conts, list, shown = {}, {}, 0
    local cities = { key = "zt:cities", label = ns.T("Cities"), children = {}, count = 0 }
    for _, z in ipairs(ns.Data:ZoneList()) do
      if match(f, z.name) then
        local city = CITIES[z.ui]
        local g = city and cities or conts[z.continent]
        if not g then
          g = { key = "zt:" .. z.continent, label = z.continent, children = {}, count = 0 }
          conts[z.continent] = g
          list[#list + 1] = g
        end
        g.children[#g.children + 1] = { key = "zt:z:" .. z.ui, label = z.name, kind = "zone", id = z.ui,
                                        icon = city and CITY_ICON or ZONE_ICON, right = city and z.continent or levelText(z.ui) }
        g.count = g.count + 1
        shown = shown + 1
      end
    end
    table.sort(list, byLabel)
    if cities.count > 0 then list[#list + 1] = cities end
    for _, g in ipairs(list) do table.sort(g.children, byLabel) end
    return list, shown
  end,
  info = function(n)
    local z = ns.Data:Zone(n.id)
    return z and z.continent or ""
  end,
})

-- ---------------------------------------------------------------------------
-- Factions: the ones quests give reputation with, grouped like the game's
-- reputation panel (Alliance, Horde, Steamwheedle Cartel, the rest).

local FACTION_ICON = "Interface\\Icons\\INV_Scroll_03"
local FACTION_GROUP = {
  [72] = "Alliance", [47] = "Alliance", [69] = "Alliance", [54] = "Alliance", [930] = "Alliance",
  [730] = "Alliance Forces", [890] = "Alliance Forces", [509] = "Alliance Forces",
  [76] = "Horde", [68] = "Horde", [81] = "Horde", [530] = "Horde", [911] = "Horde",
  [729] = "Horde Forces", [889] = "Horde Forces", [510] = "Horde Forces",
  [21] = "Steamwheedle Cartel", [369] = "Steamwheedle Cartel", [470] = "Steamwheedle Cartel",
  [577] = "Steamwheedle Cartel",
}
local GROUP_ORDER = { "Alliance", "Alliance Forces", "Horde", "Horde Forces", "Steamwheedle Cartel", "Other" }
local GROUP_COLOR = {
  Alliance = { 0.35, 0.65, 1.00 }, ["Alliance Forces"] = { 0.35, 0.65, 1.00 },
  Horde = { 0.90, 0.30, 0.25 }, ["Horde Forces"] = { 0.90, 0.30, 0.25 },
}

ns.FactionsTab = Browse({
  key = "factions", label = "Factions", kind = "faction", search = "Search factions", empty = "Select a faction",
  leafKey = function(id) return "ft:f:" .. id end,
  nodes = function(f, self)
    local fq = ns.Data.factionQuests
    if not fq then
      if not self.waiting then
        self.waiting = true
        ns.Data:EnsureSearchIndex(function()
          self.waiting = false
          self:BuildTree()
        end)
      end
      return nil
    end
    local showAll = ns.db and ns.db.showAll
    local allFactions = {}
    for id, quests in pairs(fq) do allFactions[id] = #quests end
    local fr = ns.Data.factionRewards and ns.Data.factionRewards.byFaction
    for id in pairs(fr or {}) do allFactions[id] = allFactions[id] or 0 end
    for _, tbl in ipairs({ "repitem", "kovrep", "repkill" }) do
      for id in pairs(ns.Data:Table(tbl) or {}) do
        local fid = tonumber(id)
        if fid then allFactions[fid] = allFactions[fid] or 0 end
      end
    end
    local groups, shown = {}, 0
    for id, qCount in pairs(allFactions) do
      local name = ns.Data:Name("faction", id)
      if match(f, name) and (showAll or not ns.Data:IsUnobtainable("faction", id, name)) then
        local gk = FACTION_GROUP[id] or "Other"
        local g = groups[gk]
        if not g then
          g = { key = "ft:" .. gk, label = ns.T(gk), children = {}, count = 0, color = GROUP_COLOR[gk] }
          groups[gk] = g
        end
        -- 0.13: your standing as a bar; the quest count for factions not met yet.
        local rep = ns.Progress.RepInfo(id)
        g.children[#g.children + 1] = { key = "ft:f:" .. id, label = name, kind = "faction", id = id,
                                        icon = FACTION_ICON, rep = rep, right = (not rep and qCount > 0) and tostring(qCount) or nil }
        g.count = g.count + 1
        shown = shown + 1
      end
    end
    local list = {}
    for _, gk in ipairs(GROUP_ORDER) do
      local g = groups[gk]
      if g then
        table.sort(g.children, byLabel)
        list[#list + 1] = g
      end
    end
    return list, shown
  end,
  info = function(n)
    local q = ns.Data.factionQuests and ns.Data.factionQuests[n.id]
    local standing = ns.Data.FactionStanding(n.id)
    local bits = {}
    if standing then bits[#bits + 1] = ns.T("You") .. ": " .. standing end
    if q then bits[#bits + 1] = #q .. " " .. ns.T("quests give reputation") end
    return table.concat(bits, "   ·   ")
  end,
})

-- ---------------------------------------------------------------------------
-- 0.15.1 Item Sets: the game client's sets (Data:ItemSets), grouped by the
-- armour their pieces are (cloth, leather, mail, plate; jewellery and
-- weapon sets under Other), highest item level first.

local SET_ICON = "Interface\\Icons\\INV_Chest_Chain_15"
local ARMOR = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
local ARMOR_ORDER = { "Cloth", "Leather", "Mail", "Plate", "Other" }

-- The armour type most of the set's pieces are, or "Other".
local function setArmor(s)
  local n = {}
  for _, item in ipairs(s.items) do
    local it = ns.Data:Item(item)
    local a = it and it.classId == 4 and ARMOR[it.subclassId]
    if a then n[a] = (n[a] or 0) + 1 end
  end
  local best, bn = "Other", 0
  for a, c in pairs(n) do
    if c > bn then best, bn = a, c end
  end
  return best
end

local function setIcon(s)
  local first = s.items[1] and ns.Data:Item(s.items[1])
  return first and first.icon or SET_ICON
end
ns.SetIcon = setIcon

ns.SetsTab = Browse({
  key = "sets", label = "Item Sets", kind = "set", search = "Search item sets", empty = "Select an item set",
  leafKey = function(id) return "st:s:" .. id end,
  nodes = function(f)
    local groups, shown = {}, 0
    for id, s in pairs(ns.Data:ItemSets()) do
      if match(f, s.name) and not ns.Data:HideSet(id, s) then
        local gk = setArmor(s)
        local g = groups[gk]
        if not g then
          g = { key = "st:" .. gk, label = ns.T(gk), children = {}, count = 0 }
          groups[gk] = g
        end
        -- 0.16: each set folds open on its pieces (its click also opens
        -- the set's page; a piece's click opens the item's page here).
        local pieces = {}
        for _, item in ipairs(s.items) do
          local it = ns.Data:Item(item)
          local _, _, _, equipLoc = ns.GetItemInfoInstant(item)
          local slot = type(equipLoc) == "string" and _G[equipLoc]
          pieces[#pieces + 1] = { key = "st:p:" .. id .. ":" .. item, kind = "item", id = item,
            label = it and it.name or ("Item " .. item), icon = it and it.icon,
            color = it and ns.Quality[it.quality] or nil,
            right = (type(slot) == "string" and slot ~= "") and slot or nil }
        end
        g.children[#g.children + 1] = { key = "st:s:" .. id, label = s.name, kind = "set", id = id, icon = setIcon(s),
          ilvl = s.itemLevel or 0, pinGroup = true, children = pieces,
          right = ((s.itemLevel or 0) > 0 and (ns.T("item level") .. " " .. s.itemLevel .. "  ·  ") or "")
            .. #s.items .. " " .. ns.T("pieces") }
        g.count = g.count + 1
        shown = shown + 1
      end
    end
    local list = {}
    for _, gk in ipairs(ARMOR_ORDER) do
      local g = groups[gk]
      if g then
        table.sort(g.children, function(a, b)
          if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
          return a.label < b.label
        end)
        list[#list + 1] = g
      end
    end
    return list, shown
  end,
})

-- 0.13: a reputation change redraws the bars where they are (no rebuild,
-- the list keeps its place) and the page that shows the faction.
do
  local ev = CreateFrame("Frame")
  local pending = false
  ev:RegisterEvent("UPDATE_FACTION")
  ev:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(1, function()
      pending = false
      local F = ns.FactionsTab
      if not (F and F.tree and F.tree:IsVisible()) then return end
      local function walk(list)
        for _, n in ipairs(list or {}) do
          if n.kind == "faction" and n.id then
            n.rep = ns.Progress.RepInfo(n.id)
            if n.rep then n.right = nil end
          end
          walk(n.children)
        end
      end
      walk(F.tree.nodes)
      F.tree:Refresh()
      ns.RefreshPages()
    end)
  end)
end
