local ADDON, ns = ...
local C = ns.C

-- Quests tab: map -> region -> start level -> quest, plus
-- Dungeons -> dungeon -> quest for quests whose zone is a dungeon.
local Quests = { filter = "" }
ns.Quests = Quests

local ICON_AVAILABLE = "Interface\\GossipFrame\\AvailableQuestIcon"
local ICON_DONE = "Interface\\Buttons\\UI-CheckBox-Check"
-- 0.13: the quest's state for you as its row icon and colour.
local ICON_ACTIVE = "Interface\\GossipFrame\\ActiveQuestIcon"
local function paintState(q)
  local st = ns.Progress.QuestState(q.id, q)
  q.icon, q.color = nil, nil
  if st == "done" then
    q.icon, q.color = ICON_DONE, C.muted
  elseif st == "active" then
    q.icon = ICON_ACTIVE
  elseif st == "available" then
    q.icon = ICON_AVAILABLE
  elseif st == "locked" then
    q.color = C.muted
  end
  return st
end

local function byLabel(a, b)
  return a.label < b.label
end

local function isDone(id)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
    return ok and done and true or false
  end
  return false
end

function Quests:BuildTree()
  local list = ns.Data:BuildQuestIndex()
  if not list then
    self.tree:SetNodes({})
    self.info:SetText(ns.T("No data loaded. See the Options tab."))
    return
  end

  local f = self.filter:lower()
  local hide = ns.db.hideCompleted
  local plevel = UnitLevel("player") or 1
  local maps, mapList = {}, {}
  local dungeons
  local shown = 0

  for _, q in ipairs(list) do
    local done = isDone(q.id)
    local nearOk = not ns.db.questsNear or (q.minLevel <= plevel + 2 and (q.level <= 0 or q.level >= plevel - 5))
    if not (hide and done) and nearOk and not ns.Data.Hidden(q) and (f == ""or q.label:lower():find(f, 1, true)) then
      q.right = tostring(q.level)
      paintState(q)

      if q.dungeon then
        -- Dungeons -> dungeon -> quests (by level).
        if not dungeons then
          dungeons = { key = "q:#dungeons", label = "Dungeons", children = {}, byName = {}, count = 0 }
        end
        local d = dungeons.byName[q.dungeon]
        if not d then
          local label = q.dungeon
          if q.dungeonWhere and q.dungeonWhere ~= q.dungeon then label = label .. "  ·  " .. q.dungeonWhere end
          d = { key = dungeons.key .. "/" .. q.dungeon, label = label, children = {}, count = 0, low = q.level }
          dungeons.byName[q.dungeon] = d
          dungeons.children[#dungeons.children + 1] = d
        end
        d.children[#d.children + 1] = q
        if q.level > 0 and (d.low <= 0 or q.level < d.low) then d.low = q.level end
        d.count, dungeons.count = d.count + 1, dungeons.count + 1
      else
        local m = maps[q.mapName]
        if not m then
          m = { key = "q:" .. q.mapName, label = q.mapName, children = {}, zones = {}, count = 0 }
          maps[q.mapName] = m
          mapList[#mapList + 1] = m
        end
        local z = m.zones[q.zoneName]
        if not z then
          z = { key = m.key .. "/" .. q.zoneName, label = q.zoneName, children = {}, levels = {}, count = 0 }
          m.zones[q.zoneName] = z
          m.children[#m.children + 1] = z
        end
        local lv = z.levels[q.minLevel]
        if not lv then
          lv = { key = z.key .. "/L" .. q.minLevel, label = "Starts at level " .. q.minLevel,
                 level = q.minLevel, children = {}, count = 0 }
          z.levels[q.minLevel] = lv
          z.children[#z.children + 1] = lv
        end
        lv.children[#lv.children + 1] = q
        lv.count, z.count, m.count = lv.count + 1, z.count + 1, m.count + 1
      end
      shown = shown + 1
    end
  end

  table.sort(mapList, function(a, b)
    if a.label == "Other" then return false end
    if b.label == "Other" then return true end
    return a.label < b.label
  end)
  for _, m in ipairs(mapList) do
    table.sort(m.children, byLabel)
    for _, z in ipairs(m.children) do
      table.sort(z.children, function(a, b) return a.level < b.level end)
      for _, lv in ipairs(z.children) do table.sort(lv.children, byLabel) end
    end
  end

  -- Dungeons in level order, after the continents and before "Other".
  if dungeons then
    table.sort(dungeons.children, function(a, b)
      if a.low ~= b.low then return a.low < b.low end
      return a.label < b.label
    end)
    for _, d in ipairs(dungeons.children) do
      table.sort(d.children, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.label < b.label
      end)
    end
    local at = #mapList + 1
    for i, m in ipairs(mapList) do
      if m.label == "Other" then at = i break end
    end
    table.insert(mapList, at, dungeons)
  end

  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(mapList)
  self.tree:ScrollToTop()
  local why = (ns.db.hideCompleted or ns.db.questsNear)
    and ns.T("Nothing to show: \"Hide completed quests\" or \"Near my level\" may be hiding every quest.") or nil
  self.tree:SetEmpty(ns.ListHint(self.filter, why))
  self.info:SetText(shown .. " quests")
end

function Quests:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  ns.Preview:Set("quests", n and "quest", n and n.id)
  if not n then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  local info, nodes = ns.Describe("quest", n.id, true)
  d.header:SetEntry({ kind = "quest", id = n.id, name = n.label, color = C.gold, icon = ns.QUEST_BIG_ICON,
                      you = info.you, foot = info.foot })
  d.pages:ShowEntry("quest", nodes, n.id)
  d.actions:Set("quest", n.id)
end

-- Opens quest id on this tab (the inspect shortcut). False when the quest
-- isn't in the data, so the caller can use the Inspector.
function Quests:Select(id)
  local list = ns.Data:BuildQuestIndex()
  local q
  for _, it in ipairs(list or {}) do
    if it.id == id then q = it break end
  end
  if not q then return false end
  ns.Window:Show("quests")
  self.current = q
  self:ShowDetail(q)
  self.tree:Reveal(q.key)
  return true
end

function Quests:Reload()
  self.current = nil
  if self.detail then self:ShowDetail(nil) end
  if self.tree then self:BuildTree() end
end

function Quests:Build(content)
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local search = ns.SearchBox(left, 28, "Search quests", function(text)
    Quests.token = (Quests.token or 0) + 1
    local token = Quests.token
    C_Timer.After(0.25, function()
      if token ~= Quests.token then return end
      Quests.filter = text or ""
      Quests:BuildTree()
    end)
  end)
  search:SetPoint("TOPLEFT", 8, -8)
  search:SetPoint("TOPRIGHT", -8, -8)

  local hide = ns.Checkbox(left, "Hide completed quests", ns.db.hideCompleted, function(on)
    ns.db.hideCompleted = on
    Quests:BuildTree()
  end)
  hide:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -6)
  hide:SetWidth(160)
  Quests.hideBox = hide
  -- Only quests you can take now or soon (starts at most 2 levels above you,
  -- not more than 5 below).
  local near = ns.Checkbox(left, "Near my level", ns.db.questsNear, function(on)
    ns.db.questsNear = on
    Quests:BuildTree()
  end)
  near:SetPoint("LEFT", hide, "RIGHT", 2, 0)
  near:SetWidth(120)

  self.info = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.info:SetPoint("LEFT", near, "RIGHT", 4, 0)
  self.info:SetPoint("RIGHT", left, "RIGHT", -8, 0)
  self.info:SetJustifyH("RIGHT")

  local hOn, hOff = ns.ItemHoverOpts()
  self.tree = ns.TreeList(left, {
    open = ns.db.open,
    stars = true,
    onEnter = hOn,
    onLeave = hOff,
    onSelect = function(n)
      Quests.current = n
      Quests:ShowDetail(n)
    end,
    onGroup = function(n) Quests.section:ShowGroup(n) end,
  })
  self.tree:SetPoint("TOPLEFT", 8, -72)
  self.tree:SetPoint("BOTTOMRIGHT", -8, 8)

  -- The quest page is parchment, like the quest log.
  local d = ns.Page(content)
  d:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  d:SetPoint("BOTTOMRIGHT", 0, 0)
  self.detail = d

  d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  d.empty:SetPoint("CENTER")
  d.empty:SetText("Select a quest")

  local body = CreateFrame("Frame", nil, d)
  body:SetAllPoints()
  d.body = body

  -- Quest icon, title and its card text (level, zone, giver, reward).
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

  -- Link in Chat, Show on Map, Waypoint for the entry shown.
  d.actions = ns.EntryActions(body, { nav = true })
  d.actions:SetPoint("BOTTOMLEFT", 24, 20)
  d.foot:SetPoint("LEFT", d.actions, "RIGHT", 12, 0)
  d.foot:SetPoint("RIGHT", body, "RIGHT", -20, 0)

  d.body:Hide()

  -- A clicked map, zone, level band or dungeon lists its quests over the page.
  local sOn, sOff = ns.ItemHoverOpts()
  self.section = ns.AttachSectionList(content, d, self.tree, {
    onEnter = sOn, onLeave = sOff, preview = "quests",
    onSelect = function(n)
      Quests.tree:SetSelected(n.key)
      Quests.current = n
      Quests:ShowDetail(n)
    end,
  })

  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      if not Quests.loaded then
        Quests:BuildTree()
        -- Only count it as loaded once there is data, so a later open retries.
        Quests.loaded = ns.Data:Table("quest") ~= nil
      end
    end,
  }
end

ns.Window:RegisterTab("quests", "Quests", function(content)
  return Quests:Build(content)
end)

-- 0.13: accepting, abandoning or turning in a quest repaints the list where
-- it is (states and icons) and the page that shows a quest.
do
  local ev = CreateFrame("Frame")
  local pending = false
  for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do pcall(ev.RegisterEvent, ev, e) end
  ev:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
      pending = false
      local Q = ns.Quests
      if not (Q and Q.tree and Q.tree:IsVisible()) then return end
      local function walk(list)
        for _, n in ipairs(list or {}) do
          if n.kind == "quest" and n.id and not n.children then paintState(n) end
          walk(n.children)
        end
      end
      walk(Q.tree.nodes)
      Q.tree:Refresh()
      ns.RefreshPages()
    end)
  end)
end
