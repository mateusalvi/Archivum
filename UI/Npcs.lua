local ADDON, ns = ...
local C = ns.C

-- NPCs tab: faction -> location -> NPC.
local Npcs = { filter = "" }
ns.Npcs = Npcs

local FACTION_ORDER = { Alliance = 1, Horde = 2, Neutral = 3, Other = 4 }
local FACTION_COLOR = {
  Alliance = { 0.35, 0.65, 1.00 },
  Horde = { 0.90, 0.30, 0.25 },
  Neutral = { 0.94, 0.90, 0.80 },
  Other = { 0.64, 0.60, 0.52 },
}
local FACTION_LABEL = { Neutral = "Neutral (both factions)", Other = "Other / hostile / unknown" }

local function byLabel(a, b)
  return a.label < b.label
end

Npcs.SORTS = { { "name", "Sort: Name" }, { "level", "Sort: Level" } }
Npcs.RANKS = { { "all", "All ranks" }, { "elite", "Elites" }, { "rare", "Rares" }, { "boss", "Bosses" } }
local RANK_PASS = {
  all = function() return true end,
  elite = function(r) return r ~= "" end,
  rare = function(r) return r == "Rare" or r == "Rare Elite" end,
  boss = function(r) return r == "Boss" end,
}
local function byLevel(a, b)
  if (a.maxLevel or 0) ~= (b.maxLevel or 0) then return (a.maxLevel or 0) < (b.maxLevel or 0) end
  return a.label < b.label
end

function Npcs:BuildTree()
  local list = ns.Data.npcIndex
  if not list then return end
  local f = self.filter:lower()
  local facs, facList = {}, {}
  local shown = 0
  local rankOk = RANK_PASS[ns.db.npcRank or "all"] or RANK_PASS.all
  local leafSort = (ns.db.sort and ns.db.sort.npcs == "level") and byLevel or byLabel

  for _, n in ipairs(list) do
    if not ns.Data.Hidden(n) and (f == "" or n.label:lower():find(f, 1, true)) and rankOk(n.rank or "") then
      local fc = facs[n.faction]
      if not fc then
        fc = { key = "n:" .. n.faction, label = FACTION_LABEL[n.faction] or n.faction, order = FACTION_ORDER[n.faction] or 9,
               color = FACTION_COLOR[n.faction], children = {}, zones = {}, count = 0 }
        facs[n.faction] = fc
        facList[#facList + 1] = fc
      end
      local zk = n.zone .. " (" .. n.map .. ")"
      local z = fc.zones[zk]
      if not z then
        z = { key = fc.key .. "/" .. zk, label = zk, children = {}, count = 0 }
        fc.zones[zk] = z
        fc.children[#fc.children + 1] = z
      end
      z.children[#z.children + 1] = n
      z.count, fc.count = z.count + 1, fc.count + 1
      shown = shown + 1
    end
  end

  table.sort(facList, function(a, b) return a.order < b.order end)
  for _, fc in ipairs(facList) do
    table.sort(fc.children, byLabel)
    for _, z in ipairs(fc.children) do table.sort(z.children, leafSort) end
  end

  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(facList)
  self.tree:ScrollToTop()
  self.tree:SetEmpty(ns.ListHint(self.filter))
  self.info:SetText(shown .. " NPCs")
end

function Npcs:Load()
  if not self.tree then return end
  if not ns.Data:Table("npc") then
    self.tree:SetNodes({})
    self.info:SetText(ns.T("No data loaded. See the Options tab."))
    return
  end
  self.info:SetText("Indexing NPCs...")
  ns.Data:EnsureNpcIndex(function(done, total)
    self.info:SetText(string.format("Indexing NPCs... %d%%", math.floor(done / total * 100)))
  end, function(list)
    if not list then
      self.info:SetText(ns.T("No data loaded. See the Options tab."))
      return
    end
    Npcs:BuildTree()
  end)
end

function Npcs:Reload()
  self.current = nil
  if self.detail then self:ShowDetail(nil) end
  self.loaded = false
  self:Load()
end

function Npcs:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  ns.Preview:Set("npcs", n and "npc", n and n.id)
  if not n then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  local info, nodes = ns.Describe("npc", n.id, true)
  d.header:SetEntry({ kind = "npc", id = n.id, name = n.label, color = FACTION_COLOR[n.faction] or C.gold,
                      icon = ns.NPC_ICON, portrait = n.id, you = info.you, foot = info.foot })
  d.pages:ShowEntry("npc", nodes, n.id)
  d.actions:Set("npc", n.id)
end

-- Opens NPC id on this tab (the inspect shortcut), once the NPC list is built.
function Npcs:Select(id)
  ns.Window:Show("npcs")
  ns.Data:EnsureNpcIndex(nil, function(list)
    local n
    for _, it in ipairs(list or {}) do
      if it.id == id then n = it break end
    end
    if not n then return ns.Inspector:Open("npc", id) end
    self.current = n
    self:ShowDetail(n)
    self.tree:Reveal(n.key)
  end)
  return true
end

function Npcs:Build(content)
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local search = ns.SearchBox(left, 28, "Search NPCs", function(text)
    Npcs.token = (Npcs.token or 0) + 1
    local token = Npcs.token
    C_Timer.After(0.25, function()
      if token ~= Npcs.token then return end
      Npcs.filter = text or ""
      Npcs:BuildTree()
    end)
  end)
  search:SetPoint("TOPLEFT", 8, -8)
  search:SetPoint("TOPRIGHT", -8, -8)

  -- Rank filter and sort order, beside the count.
  ns.db.sort = ns.db.sort or {}
  local sortBtn = ns.CycleButton(left, 112, 22, Npcs.SORTS, function() return ns.db.sort.npcs or "name" end,
    function(k)
      ns.db.sort.npcs = k
      Npcs:BuildTree()
    end, "Sort NPCs by")
  sortBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -40)
  local rankBtn = ns.CycleButton(left, 112, 22, Npcs.RANKS, function() return ns.db.npcRank or "all" end,
    function(k)
      ns.db.npcRank = k
      Npcs:BuildTree()
    end, "Show NPCs of rank")
  rankBtn:SetPoint("RIGHT", sortBtn, "LEFT", -4, 0)

  self.info = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.info:SetPoint("LEFT", left, "TOPLEFT", 10, -51)
  self.info:SetPoint("RIGHT", rankBtn, "LEFT", -6, 0)
  self.info:SetJustifyH("LEFT")

  local hOn, hOff = ns.ItemHoverOpts()
  self.tree = ns.TreeList(left, {
    open = ns.db.open,
    stars = true,
    staticPortraits = true, -- 0.16: flat portraits in this list only
    onEnter = hOn,
    onLeave = hOff,
    onSelect = function(n)
      Npcs.current = n
      Npcs:ShowDetail(n)
    end,
    onGroup = function(n) Npcs.section:ShowGroup(n) end,
  })
  self.tree:SetPoint("TOPLEFT", 8, -68)
  self.tree:SetPoint("BOTTOMRIGHT", -8, 8)

  -- 0.16: parchment, as on the Quests and Dungeons tabs.
  local d = ns.Page(content)
  d:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  d:SetPoint("BOTTOMRIGHT", 0, 0)
  self.detail = d

  d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  d.empty:SetPoint("CENTER")
  d.empty:SetText("Select an NPC")

  local body = CreateFrame("Frame", nil, d)
  body:SetAllPoints()
  d.body = body

  -- Portrait (like the target frame's), name and the NPC's card text.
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
  -- Under the portrait and the lines beside it, from the pane's left edge.
  d.pages:SetPoint("LEFT", body, "LEFT", 20, 0)
  d.pages:SetPoint("TOP", d.header, "BOTTOM", 0, -10)
  d.pages:SetPoint("RIGHT", body, "RIGHT", -16, 0)
  d.tree:SetPoint("TOPLEFT", d.pages, "BOTTOMLEFT", 0, -6)
  d.tree:SetPoint("BOTTOMRIGHT", -16, 64)

  -- Link in Chat, Show on Map, Waypoint for the entry shown.
  d.actions = ns.EntryActions(body, { nav = true })
  d.actions:SetPoint("BOTTOMLEFT", 24, 20)
  d.foot:SetPoint("LEFT", d.actions, "RIGHT", 12, 0)
  d.foot:SetPoint("RIGHT", body, "RIGHT", -20, 0)

  d.body:Hide()

  -- A clicked faction or zone lists its NPCs over the pane.
  local sOn, sOff = ns.ItemHoverOpts()
  self.section = ns.AttachSectionList(content, d, self.tree, {
    onEnter = sOn, onLeave = sOff, preview = "npcs",
    onSelect = function(n)
      Npcs.tree:SetSelected(n.key)
      Npcs.current = n
      Npcs:ShowDetail(n)
    end,
  })

  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      if not Npcs.loaded then
        Npcs:Load()
        Npcs.loaded = ns.Data:Table("npc") ~= nil
      end
    end,
  }
end

ns.Window:RegisterTab("npcs", "NPCs", function(content)
  return Npcs:Build(content)
end)
