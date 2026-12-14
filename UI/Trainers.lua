local ADDON, ns = ...
local C = ns.C
local Items = ns.Items

-- 0.14 Trainers tab: every trainer by what it teaches, then by zone:
--   Class trainers       class -> zone -> trainer (with the level it teaches up to)
--   Profession trainers  profession -> zone -> trainer
--   Weapon masters       zone -> trainer (the weapons it teaches)
-- A trainer's page is its NPC page, with what it teaches on Sells & teaches.
local Trainers = setmetatable({ filter = "", loaded = false, current = false, token = 0, dark = true,
  searchText = "Search trainers", emptyText = "Select a trainer", previewKey = "trainers" }, { __index = Items })
ns.Trainers = Trainers

local WEAPONS = {
  [43] = "Swords", [44] = "Axes", [45] = "Bows", [46] = "Guns", [54] = "Maces", [55] = "Two-Handed Swords",
  [136] = "Staves", [160] = "Two-Handed Maces", [162] = "Unarmed", [172] = "Two-Handed Axes", [173] = "Daggers",
  [176] = "Thrown", [226] = "Crossbows", [227] = "Wands", [228] = "Wands", [229] = "Polearms", [473] = "Fist Weapons",
}

-- zone -> trainer rows under parent; match(name) filters by the search.
local function byZone(parent, npcs, keyTail, right, match)
  local zones = {}
  local showAll = ns.db and ns.db.showAll
  for _, npc in ipairs(npcs) do
    local name = ns.Data:Name("npc", npc)
    if match(name) and (showAll or not ns.Data:IsUnobtainable("npc", npc, name)) then
      local zname, zmap = ns.Data:NpcZone(npc)
      local zk = zname .. " (" .. zmap .. ")"
      local z = zones[zk]
      if not z then
        z = { key = parent.key .. "/" .. zk, label = zk, children = {}, count = 0 }
        zones[zk] = z
        parent.children[#parent.children + 1] = z
      end
      z.children[#z.children + 1] = { key = "npc:" .. npc .. "@" .. keyTail, kind = "npc", id = npc, label = name,
                                      color = C.link, right = right and right(npc) or nil }
      z.count, parent.count = z.count + 1, parent.count + 1
    end
  end
  table.sort(parent.children, function(a, b) return a.label < b.label end)
  for _, z in ipairs(parent.children) do table.sort(z.children, function(a, b) return a.label < b.label end) end
end

function Trainers:Load()
  if not self.tree then return end
  if not ns.Data:HasData() then
    self.tree:SetNodes({})
    self.info:SetText(ns.T("No data loaded. See the Options tab."))
    return
  end
  self:BuildTree()
end

function Trainers:BuildTree()
  local f = self.filter:lower()
  local function match(name) return f == "" or (type(name) == "string" and name:lower():find(f, 1, true) ~= nil) end
  local list, shown = {}, 0

  local cls = { key = "tr:class", label = ns.T("Class trainers"), children = {}, count = 0 }
  local _, _, mine = UnitClass("player")
  local ct = ns.Data:ClassTrainers()
  for _, c in ipairs(ns.Data.CLASSES) do
    local npcs = ct[c.id]
    if npcs and #npcs > 0 then
      local rc = type(_G.RAID_CLASS_COLORS) == "table" and _G.RAID_CLASS_COLORS[c.file]
      local g = { key = cls.key .. "/" .. c.id, label = ns.Data.ClassName(c), children = {}, count = 0,
                  color = rc and { rc.r, rc.g, rc.b } or nil, startOpen = (c.id == mine), mine = (c.id == mine) }
      byZone(g, npcs, "tc", function(npc)
        local cap = ns.Data:TrainerCap(npc)
        return cap and (ns.T("up to level") .. " " .. cap) or nil
      end, match)
      if g.count > 0 then
        cls.children[#cls.children + 1] = g
        cls.count = cls.count + g.count
      end
    end
  end
  table.sort(cls.children, function(a, b)
    if a.mine ~= b.mine then return a.mine end
    return a.label < b.label
  end)
  if cls.count > 0 then list[#list + 1] = cls end

  local prof = { key = "tr:prof", label = ns.T("Profession trainers"), children = {}, count = 0 }
  for skill, npcs in pairs(ns.Data:ProfessionTrainers()) do
    local g = { key = prof.key .. "/" .. skill, label = ns.T(ns.Data.SKILLS[skill] or ("Skill " .. skill)), children = {}, count = 0 }
    byZone(g, npcs, "tp" .. skill, nil, match)
    if g.count > 0 then
      prof.children[#prof.children + 1] = g
      prof.count = prof.count + g.count
    end
  end
  table.sort(prof.children, function(a, b) return a.label < b.label end)
  if prof.count > 0 then list[#list + 1] = prof end

  local spf = ns.Data:Table("spf")
  local wm = spf and type(spf.WeaponMasters) == "table" and spf.WeaponMasters
  if wm then
    local npcs, teaches = {}, {}
    for k, skills in pairs(wm) do
      local npc = tonumber(k)
      if npc and type(skills) == "table" then
        npcs[#npcs + 1] = npc
        local names = {}
        for _, sk in ipairs(skills) do names[#names + 1] = ns.T(WEAPONS[tonumber(sk)] or ("Skill " .. tostring(sk))) end
        teaches[npc] = table.concat(names, ", ")
      end
    end
    local g = { key = "tr:weapons", label = ns.T("Weapon masters"), children = {}, count = 0 }
    byZone(g, npcs, "tw", function(npc) return teaches[npc] end, match)
    if g.count > 0 then list[#list + 1] = g end
  end

  for _, g in ipairs(list) do shown = shown + g.count end
  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(list)
  self.tree:ScrollToTop()
  self.tree:SetEmpty(ns.ListHint(self.filter))
  self.info:SetText(shown .. " " .. ns.T("trainers"))
end

function Trainers:Reload()
  self.current = false
  if self.detail then self:ShowDetail(nil) end
  self.loaded = false
  self:Load()
end

function Trainers:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  ns.Preview:Set("trainers", n and "npc", n and n.id)
  if not (n and n.kind == "npc") then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  local info, nodes = ns.Describe("npc", n.id, true)
  d.header:SetEntry({ kind = "npc", id = n.id, name = n.label, color = C.gold, icon = ns.NPC_ICON,
                      portrait = n.id, you = info.you, foot = info.foot })
  d.pages:ShowEntry("npc", nodes)
  d.actions:Set("npc", n.id)
end

ns.Window:RegisterTab("trainers", "Trainers", function(content)
  return Trainers:Build(content)
end, "Interface\\Icons\\INV_Misc_Book_07")
