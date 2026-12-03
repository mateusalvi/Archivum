local ADDON, ns = ...
local C = ns.C
local Items = ns.Items

-- 0.14 Classes tab: every class's own abilities, class -> talent tree ->
-- ability (all its ranks on its page), and the class's trainers by zone.
-- Only class abilities: the spells on a class's three tree skill lines
-- (Data:ClassSpells), not the mounts, languages and weapon skills the game
-- also lists as skills. Same browser and pane as the Items tab.
local Classes = setmetatable({ filter = "", loaded = false, current = false, token = 0, dark = true,
  searchText = "Search abilities", emptyText = "Select an ability or a trainer", previewKey = "classes",
  check = { label = "My class only", key = "myClassOnly" } }, { __index = Items })
ns.Classes = Classes

local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_11"
local TRAINERS = "Trainers"

local function classColor(c)
  local rc = type(_G.RAID_CLASS_COLORS) == "table" and _G.RAID_CLASS_COLORS[c.file]
  if rc then return { rc.r, rc.g, rc.b } end
  return C.gold
end

local function myClassId()
  local _, _, id = UnitClass("player")
  return id
end

-- "Level 20" / "Rank 3 of 5, level 20" on an ability row.
local function abilityRight(a)
  local bits = {}
  if #a.ranks > 1 then bits[#bits + 1] = #a.ranks .. " " .. ns.T("ranks") end
  if a.level then bits[#bits + 1] = ns.T("level") .. " " .. a.level end
  return table.concat(bits, ", ")
end

function Classes:Load()
  if not self.tree then return end
  if not ns.Data:HasData() then
    self.tree:SetNodes({})
    self.info:SetText(ns.T("No data loaded. See the Options tab."))
    return
  end
  self:BuildTree()
end

function Classes:BuildTree()
  local f = self.filter:lower()
  local CS = ns.Data:ClassSpells()
  local trainers = ns.Data:ClassTrainers()
  local mine = myClassId()
  local only = ns.db.myClassOnly
  local list, shown = {}, 0
  for _, c in ipairs(ns.Data.CLASSES) do
    local e = CS.byClass[c.id]
    if e and (not only or c.id == mine) then
      local cnode = { key = "cl:" .. c.id, label = ns.Data.ClassName(c), color = classColor(c), children = {}, count = 0,
                      startOpen = (c.id == mine), order = (c.id == mine) and 0 or 1 }
      for _, tr in ipairs(e.trees) do
        local tnode = { key = cnode.key .. "/" .. tr.skill, label = ns.T(tr.name), children = {}, count = 0 }
        for _, a in ipairs(tr.abilities) do
          if f == "" or a.name:lower():find(f, 1, true) then
            local known = ns.Progress.SpellKnown(a.top)
            tnode.children[#tnode.children + 1] = {
              key = "cs:" .. a.top, kind = "spell", spell = a.top, label = a.name, icon = ns.Data.SpellIcon(a.top),
              right = abilityRight(a), ability = a, color = (c.id == mine and not known) and C.muted or nil,
            }
            tnode.count = tnode.count + 1
          end
        end
        if #tnode.children > 0 then
          cnode.children[#cnode.children + 1] = tnode
          cnode.count = cnode.count + tnode.count
          shown = shown + tnode.count
        end
      end
      -- Trainers (not while searching: a search is for abilities).
      local tl = trainers[c.id]
      if f == "" and tl and #tl > 0 then
        local tn = { key = cnode.key .. "/trainers", label = ns.T(TRAINERS), children = {}, count = 0, zones = {} }
        for _, npc in ipairs(tl) do
          local zname, zmap = ns.Data:NpcZone(npc)
          local zk = zname .. " (" .. zmap .. ")"
          local z = tn.zones[zk]
          if not z then
            z = { key = tn.key .. "/" .. zk, label = zk, children = {}, count = 0 }
            tn.zones[zk] = z
            tn.children[#tn.children + 1] = z
          end
          local cap = ns.Data:TrainerCap(npc)
          z.children[#z.children + 1] = { key = "npc:" .. npc .. "@cl" .. c.id, kind = "npc", id = npc,
            label = ns.Data:Name("npc", npc), color = C.link,
            right = cap and (ns.T("up to level") .. " " .. cap) or nil }
          z.count, tn.count = z.count + 1, tn.count + 1
        end
        table.sort(tn.children, function(a, b) return a.label < b.label end)
        tn.zones = nil
        cnode.children[#cnode.children + 1] = tn
      end
      if #cnode.children > 0 then list[#list + 1] = cnode end
    end
  end
  table.sort(list, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.label < b.label
  end)
  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(list)
  self.tree:ScrollToTop()
  self.tree:SetEmpty(ns.ListHint(self.filter))
  self.info:SetText(shown .. " " .. ns.T("abilities"))
end

function Classes:Reload()
  self.current = false
  if self.detail then self:ShowDetail(nil) end
  self.loaded = false
  self:Load()
end

-- The ability's ranks (each a link, the level, a check when you know it),
-- the class trainers who teach it.
local function abilityNodes(a)
  local nodes = {}
  local ranks = {}
  for i, s in ipairs(a.ranks) do
    local lv = ns.Data.SpellLevel(s)
    local known = ns.Progress.SpellKnown(s)
    ranks[#ranks + 1] = {
      key = "spell:" .. s .. "@cr", kind = "spell", spell = s, link = { kind = "spell", id = s },
      label = a.name .. "  (" .. (ns.Data.SpellRank(s) or (ns.T("Rank") .. " " .. i)) .. ")", color = C.link,
      icon = ns.Data.SpellIcon(s),
      right = (known and (ns.Progress.GREEN .. ns.T("Known") .. "|r  ") or "") .. (lv and (ns.T("level") .. " " .. lv) or ""),
    }
  end
  ns.Group(nodes, "RANKS", "cranks", ranks, #ranks)
  -- Trainers that teach up to at least the first rank's level.
  local need = ns.Data.SpellLevel(a.ranks[1]) or 0
  local rows = {}
  for _, npc in ipairs(ns.Data:ClassTrainers()[a.class] or {}) do
    local cap = ns.Data:TrainerCap(npc)
    if not cap or cap >= need then rows[#rows + 1] = npc end
  end
  table.sort(rows, function(x, y) return ns.Data:Name("npc", x) < ns.Data:Name("npc", y) end)
  local kids = {}
  ns.LinkNodes(kids, "npc", rows, "ctrain", nil, 120)
  for _, k in ipairs(kids) do
    if k.link then k.right = (ns.Data:NpcZone(k.link.id)) end
  end
  if #kids == 0 then kids[1] = { muted = true, label = ns.T("No trainers known") } end
  ns.Group(nodes, "TRAINERS", "ctrainers", kids, #rows)
  return nodes
end

function Classes:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  ns.Preview:Set("classes", n and (n.kind == "spell" and "spell" or n.kind), n and (n.spell or n.id))
  if not n then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  if n.kind == "npc" then
    local info, nodes = ns.Describe("npc", n.id, true)
    d.header:SetEntry({ kind = "npc", id = n.id, name = n.label, color = C.gold, icon = ns.NPC_ICON,
                        portrait = n.id, you = info.you, foot = info.foot })
    d.pages:ShowEntry("npc", nodes)
    d.actions:Set("npc", n.id)
    return
  end
  local a = n.ability or ns.Data:ClassSpells().ability[n.spell]
  if not a then return end
  local c
  for _, x in ipairs(ns.Data.CLASSES) do
    if x.id == a.class then c = x end
  end
  local you
  if ns.Progress.SpellKnown(a.top) then
    you = ns.Progress.GREEN .. ns.T("Known") .. "|r"
  elseif a.class == myClassId() then
    local lv = ns.Data.SpellLevel(a.ranks[1])
    you = lv and ((UnitLevel("player") or 1) >= lv and ns.T("You can learn it") or (ns.T("From level") .. " " .. lv)) or nil
  end
  d.header:SetEntry({ kind = "spell", id = a.top, name = a.name, color = c and classColor(c) or C.gold,
                      icon = ns.Data.SpellIcon(a.top) or BOOK_ICON, you = you,
                      foot = (c and ns.Data.ClassName(c) or "") .. "  ·  " .. ns.T("Spell") .. " " .. a.top })
  d.pages:ShowEntry("classspell", abilityNodes(a))
  d.actions:Set("spell", a.top)
end

-- Opens a class ability (any of its ranks) here, unfolded and selected.
function Classes:Select(spell)
  ns.Window:Show("classes")
  local a = ns.Data:ClassSpells().ability[spell]
  if not a then return false end
  if self.tree and #(self.tree.nodes or {}) == 0 then self:BuildTree() end
  local key = "cs:" .. a.top
  local n = self.tree and self.tree:Find(key)
  n = n or { key = key, kind = "spell", spell = a.top, label = a.name, ability = a }
  self:ShowDetail(n)
  if self.tree then self.tree:Reveal(key) end
  return true
end

ns.Window:RegisterTab("classes", "Classes", function(content)
  return Classes:Build(content)
end, "Interface\\Icons\\INV_Misc_Book_11")
