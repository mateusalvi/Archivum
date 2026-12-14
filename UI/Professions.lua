local ADDON, ns = ...
local C = ns.C
local Items = ns.Items

-- Professions tab. Each profession has two categories:
--   Learned from trainers  - the trainers (by zone) and the recipes they teach
--   Recipe items           - patterns, formulae and plans you find or buy
-- Same browser and preview pane as the Items tab, different tree.
local Prof = setmetatable({ filter = "", loaded = false, current = false, token = 0,
  check = { label = "Skill-ups for me only", key = "skillUpsOnly" } }, { __index = Items })
ns.Professions = Prof

local CAT_TRAINERS = "Learned from trainers"
local CAT_ITEMS = "Recipe items (patterns, formulae, plans)"
local CLASS_RECIPE = 9
local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_09"

-- Classic skill ranks.
local BANDS = {
  { 300, "Master (300+)" }, { 225, "Artisan (225-299)" }, { 150, "Expert (150-224)" },
  { 75, "Journeyman (75-149)" }, { 1, "Apprentice (1-74)" }, { 0, "No skill requirement" },
}
local function band(rank)
  for i, b in ipairs(BANDS) do
    if rank >= b[1] then return b[2], #BANDS - i end
  end
  return BANDS[#BANDS][2], 0
end

local function byRankThenLabel(a, b)
  if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) < (b.skill or 0) end
  return a.label < b.label
end

local function bandNode(parent, label, order)
  parent.bands = parent.bands or {}
  local b = parent.bands[label]
  if not b then
    b = { key = parent.key .. "/" .. label, label = label, order = order, children = {}, count = 0 }
    parent.bands[label] = b
    parent.children[#parent.children + 1] = b
  end
  return b
end

function Prof:BuildTree()
  local f = self.filter:lower()
  local profs, plist = {}, {}
  local shown = 0

  local function prof(name)
    local p = profs[name]
    if not p then
      p = { key = "p:" .. name, label = name, children = {}, count = 0 }
      p.tr = { key = p.key .. "/trainers", label = CAT_TRAINERS, children = {}, count = 0 }
      p.it = { key = p.key .. "/items", label = CAT_ITEMS, children = {}, count = 0 }
      p.children = { p.tr, p.it }
      profs[name] = p
      plist[#plist + 1] = p
    end
    return p
  end

  -- Recipe items.
  for _, it in ipairs(ns.Data.itemIndex or {}) do
    if it.classId == CLASS_RECIPE and not ns.Data.Hidden(it)
        and (f == "" or it.label:lower():find(f, 1, true))
        and (not ns.db.skillUpsOnly or ns.Progress.Skills()[it.skillId or 0]) then
      local p = prof(ns.Data.SKILLS[it.skillId or 0] or it.sub)
      local label, order = band(it.skill or 0)
      local b = bandNode(p.it, label, order)
      b.children[#b.children + 1] = it
      b.count, p.it.count, p.count = b.count + 1, p.it.count + 1, p.count + 1
      shown = shown + 1
    end
  end

  -- Trainers and the recipes they teach.
  local spells = ns.Data:RecipeSpells()
  local trainers = ns.Data:ProfessionTrainers()
  for skill, name in pairs(ns.Data.SKILLS) do
    local list = trainers[skill]
    local recs = spells[skill]
    if (list and #list > 0) or (recs and #recs > 0) then
      local p
      -- Trainers (only when not searching, a search is for recipes).
      if list and f == "" and not ns.db.skillUpsOnly then
        p = prof(name)
        local tnode = { key = p.tr.key .. "/who", label = "Trainers", children = {}, zones = {}, count = 0 }
        for _, npc in ipairs(list) do
          if (ns.db and ns.db.showAll) or not ns.Data:IsUnobtainable("npc", npc) then
            local zname, zmap = ns.Data:NpcZone(npc)
            local zk = zname .. " (" .. zmap .. ")"
            local z = tnode.zones[zk]
            if not z then
              z = { key = tnode.key .. "/" .. zk, label = zk, children = {}, count = 0 }
              tnode.zones[zk] = z
              tnode.children[#tnode.children + 1] = z
            end
            z.children[#z.children + 1] = { key = "npc:" .. npc .. "@" .. skill, kind = "npc", id = npc,
                                            label = ns.Data:Name("npc", npc), color = C.link }
            z.count, tnode.count = z.count + 1, tnode.count + 1
          end
        end
        table.sort(tnode.children, function(a, b) return a.label < b.label end)
        for _, z in ipairs(tnode.children) do table.sort(z.children, function(a, b) return a.label < b.label end) end
        p.tr.children[#p.tr.children + 1] = tnode
        p.tr.count = p.tr.count + tnode.count
      end
      for _, r in ipairs(recs or {}) do
        local sname = ns.Data.SpellName(r.id)
        -- Skill-up colour for you (nil when you don't have the profession).
        local color = ns.Progress.RecipeColor(skill, r.yellowAt, r.greyAt)
        local keep = (not ns.db.skillUpsOnly or (color and color ~= "grey"))
          and ((ns.db and ns.db.showAll) or not ns.Data:IsUnobtainable("spell", r.id, sname))
        if keep and (f == "" or sname:lower():find(f, 1, true)) then
          p = p or prof(name)
          local label, order = band(r.rank)
          local b = bandNode(p.tr, label, order + 1)
          b.children[#b.children + 1] = {
            key = "spell:" .. r.id, kind = "spell", spell = r.id, label = sname, skill = r.rank,
            skillId = skill, yellow = r.yellow, yellowAt = r.yellowAt, greyAt = r.greyAt, icon = ns.Data:RecipeIcon(r.id),
            -- "known" on recipes this character has, and the threshold in the
            -- recipe's skill-up colour for you.
            right = (ns.Progress.SpellKnown(r.id) and (ns.Progress.GREEN .. "known|r  ") or "")
              .. (color and ns.Progress.COLOR[color] or "") .. tostring(r.rank) .. (color and "|r" or ""),
          }
          b.count, p.tr.count, p.count = b.count + 1, p.tr.count + 1, p.count + 1
          shown = shown + 1
        end
      end
    end
  end

  table.sort(plist, function(a, b) return a.label < b.label end)
  for _, p in ipairs(plist) do
    -- Drop a category with nothing in it.
    local kids = {}
    for _, cat in ipairs({ p.tr, p.it }) do
      if #cat.children > 0 then kids[#kids + 1] = cat end
      table.sort(cat.children, function(a, b)
        if a.order and b.order and a.order ~= b.order then return a.order < b.order end
        if (a.order == nil) ~= (b.order == nil) then return a.order == nil end -- Trainers first
        return a.label < b.label
      end)
      for _, b in ipairs(cat.children) do
        if b.order then table.sort(b.children, byRankThenLabel) end
      end
    end
    p.children = kids
  end

  self.tree.forceOpen = (f ~= "")
  self.tree:SetNodes(plist)
  self.tree:ScrollToTop()
  local why = ns.db.skillUpsOnly
    and ns.T("Nothing to show: \"Skill-ups for me only\" hides recipes that no longer raise your skill.") or nil
  self.tree:SetEmpty(ns.ListHint(self.filter, why))
  self.info:SetText(shown .. " recipes")
end

function Prof:Reload()
  self.current = false
  if self.detail then self:ShowDetail(nil) end
  self.loaded = false
  self:Load()
end

-- Items show as on the Items tab; trainers as NPCs; spells get their own page.
function Prof:ShowDetail(n)
  self.current = n
  local d = self.detail
  if self.section then self.section:Close() end
  if n and n.kind == "item" then
    return Items.ShowDetail(self, n)
  end
  if n and n.kind == "spell" then
    ns.Preview:Set("professions", "spell", n.spell)
  else
    ns.Preview:Set("professions", n and n.kind, n and n.id)
  end
  if not n then
    d.body:Hide()
    d.empty:Show()
    return
  end
  d.empty:Hide()
  d.body:Show()
  local nodes = {}
  if n.kind == "npc" then
    local info, nn = ns.Describe("npc", n.id, true)
    nodes = nn
    d.header:SetEntry({ kind = "npc", id = n.id, name = n.label, color = C.gold, icon = BOOK_ICON,
                        portrait = n.id, you = info.you, foot = info.foot })
  elseif n.kind == "spell" then
    local skillName = ns.Data.SKILLS[n.skillId] or "Profession"
    -- sla thresholds: orange below yellowAt, yellow, green half way, grey at greyAt.
    local ya, ga = n.yellowAt or n.skill or 0, n.greyAt or n.yellow or 0
    local bands = skillName
    if ya > 0 then
      local P = ns.Progress
      bands = bands .. "  " .. P.COLOR.orange .. "orange|r to " .. ya .. ", " .. P.COLOR.yellow .. "yellow|r " .. ya
      if ga > ya then
        bands = bands .. ", " .. P.COLOR.green .. "green|r " .. math.floor((ya + ga) / 2) .. ", " .. P.COLOR.grey .. "grey|r " .. ga
      end
    end
    d.header:SetEntry({ kind = "spell", id = n.spell, name = n.label, color = C.gold, icon = n.icon or BOOK_ICON,
                        you = ns.Progress.Recipe(n.spell, n.skillId, ya, ga),
                        extra = { { bands, { 1, 0.82, 0 } } }, foot = ns.T("Recipe spell") .. " " .. n.spell })
    -- 0.12: what it makes, and the recipe items that teach it.
    local out = ns.Data:RecipeOutput(n.spell)
    if out then
      local kids = {}
      ns.LinkNodes(kids, "item", { out }, "pmake")
      ns.Group(nodes, "CREATES", "pcreates", kids, 1)
    end
    -- What the recipe needs (from the game).
    local reag = ns.ReagentNodes(n.spell, "preag")
    if #reag > 0 then ns.Group(nodes, "REAGENTS", "preagents", reag) end
    local taughtBy = ns.Data:RecipeItemsFor(n.spell)
    if #taughtBy > 0 then
      local kids = {}
      ns.LinkNodes(kids, "item", taughtBy, "plearn")
      ns.Group(nodes, "LEARNED FROM ITEM", "plearn", kids, #taughtBy)
    end
    local rows = {}
    for _, npc in ipairs(ns.Data:ProfessionTrainers()[n.skillId] or {}) do rows[#rows + 1] = npc end
    local kids = {}
    if #rows == 0 then
      kids[1] = { muted = true, label = "No trainers" }
    else
      ns.LinkNodes(kids, "npc", rows, "trainers")
    end
    ns.Group(nodes, "TAUGHT BY", "taught", kids, #rows)
  end
  -- Trainers get the NPC pages; a recipe spell has one page (no tabs).
  d.pages:ShowEntry(n.kind == "npc" and "npc" or "spell", nodes)
  if n.kind == "npc" then d.actions:Set("npc", n.id) else d.actions:Set("spell", n.spell) end
end

-- Opens recipe spell id on this tab (a "Crafted with" / "Used in" link): its
-- row unfolded and selected when the tree lists it (a filter or "skill-ups
-- only" may hide it; the page still opens).
function Prof:Select(spell)
  ns.Window:Show("professions")
  ns.Data:EnsureItemIndex(nil, function()
    local rec, skill
    for sk, list in pairs(ns.Data:RecipeSpells()) do
      for _, r in ipairs(list) do
        if r.id == spell then rec, skill = r, sk break end
      end
      if rec then break end
    end
    if not rec then return end
    if self.tree and #(self.tree.nodes or {}) == 0 then self:BuildTree() end
    local n = self.tree and self.tree:Find("spell:" .. spell)
    n = n or { key = "spell:" .. spell, kind = "spell", spell = spell, label = ns.Data.SpellName(spell),
               skill = rec.rank, skillId = skill, yellow = rec.yellow, yellowAt = rec.yellowAt, greyAt = rec.greyAt,
               icon = ns.Data:RecipeIcon(spell) }
    self.current = n
    self:ShowDetail(n)
    if self.tree then self.tree:Reveal(n.key) end
  end)
  return true
end

ns.Window:RegisterTab("professions", "Professions", function(content)
  local api = Prof:Build(content)
  Prof.detail.empty:SetText("Select a recipe")
  return api
end)
