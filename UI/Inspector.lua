local ADDON, ns = ...
local C = ns.C

-- Inspector tab: our own in-game "wiki page" for an item, quest or NPC.
local Insp = { history = {}, pos = 0, retried = {} }
ns.Inspector = Insp

local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local MAX_LINKS = 40

local OBJECT_ICON = "Interface\\Icons\\INV_Box_01"
local ZONE_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local FACTION_ICON = "Interface\\Icons\\INV_Scroll_03"
local SET_ICON = "Interface\\Icons\\INV_Chest_Cloth_17"
local DUNGEON_ICON = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local KIND_LABEL = { item = "Item", quest = "Quest", npc = "NPC", object = "Object", zone = "Zone",
                     faction = "Faction", set = "Item set" }
ns.KIND_LABEL = KIND_LABEL
ns.KIND_ICON = { quest = QUEST_ICON, object = OBJECT_ICON, zone = ZONE_ICON, faction = FACTION_ICON, set = SET_ICON,
                 dungeon = DUNGEON_ICON }
-- Header-sized (64px) icons where the row icon is a small texture.
ns.QUEST_BIG_ICON = "Interface\\Icons\\INV_Misc_Note_01"
ns.NPC_ICON = "Interface\\Icons\\INV_Misc_Head_Human_01"

-- A drop chance out of 10000 as a short percentage: 8%, 2.6%, 0.02%.
local function percent(per10000)
  local p = per10000 / 100
  if p >= 10 then return string.format("%d%%", math.floor(p + 0.5)) end
  if p >= 1 then return (string.format("%.1f", p):gsub("%.0$", "")) .. "%" end
  return (string.format("%.2f", p):gsub("0$", "")) .. "%"
end

ns.Percent = percent

-- A folding section: gold title, count on the right, open until folded.
local function group(out, title, sec, rows, count)
  out[#out + 1] = {
    key = "s:" .. sec, label = ns.T(title), children = rows, count = count or #rows,
    startOpen = true, section = true,
  }
end

-- Text rows under a folding title. A row is a string, or a table
-- { label =, link = { kind, id } } for a row that opens a page.
local function detailRows(out, title, rows, sec)
  if #rows == 0 then return end
  local kids = {}
  for i, r in ipairs(rows) do
    if type(r) == "table" then
      kids[#kids + 1] = { key = "dl:" .. (sec or "details") .. i .. ":" .. tostring(r.link and r.link.id),
                          label = r.label, link = r.link, color = r.link and C.link or C.text, right = r.right }
    else
      kids[#kids + 1] = { label = r, color = C.text }
    end
  end
  group(out, title, sec or "details", kids)
end

-- "Zone: Elwynn Forest" as a link to the zone page when the zone is known.
local function zoneRow(prefix, name, suffix)
  local z = ns.Data:ZoneByName(name)
  local label = prefix .. tostring(name) .. (suffix or "")
  if z then return { label = label, link = { kind = "zone", id = z.ui } } end
  return label
end
ns.ZoneRow = zoneRow

-- chanceOf(id), when given, returns a drop chance: shown on the right with a
-- bar under it. max overrides how many links are listed (MAX_LINKS).
local function linkNodes(out, kind, list, sec, chanceOf, max)
  max = max or MAX_LINKS
  for i, id in ipairs(list) do
    if i > max then
      out[#out + 1] = { key = "more:" .. sec, muted = true, label = "... and " .. (#list - max) .. " more" }
      break
    end
    local label = ns.Data:Name(kind, id)
    local chance = chanceOf and chanceOf(id)
    local node = {
      key = kind .. ":" .. id .. "@" .. sec,
      label = label,
      link = { kind = kind, id = id },
      color = C.link,
    }
    if type(chance) == "number" and chance > 0 then
      node.chance = chance
      node.right = percent(chance)
    end
    if kind == "item" then
      local item = ns.Data:Item(id)
      node.icon = item and item.icon
    elseif kind == "quest" then
      node.icon = QUEST_ICON
      local st = ns.Progress.QuestState(id)
      if st == "done" or st == "active" then node.right = ns.Progress.QuestStateShort(st) end
    elseif ns.KIND_ICON[kind] then
      node.icon = ns.KIND_ICON[kind]
    end
    out[#out + 1] = node
  end
end

ns.LinkNodes = linkNodes
ns.Group = group

local function section(out, title, kind, list, sec, chanceOf, max)
  local rows = {}
  if #list == 0 then
    rows[1] = { muted = true, label = "No data" }
  else
    linkNodes(rows, kind, list, sec, chanceOf, max)
  end
  group(out, title, sec, rows, #list)
end

-- ---------------------------------------------------------------------------
-- Helpers for the 0.9 page sections.

-- Long text as rows of about width characters (list rows don't wrap).
local function textRows(out, s, width)
  return ns.TextRows(out, s, width)
end

-- Redraw whatever is showing a page (after the quest text library loads).
function ns.RefreshPages()
  if Insp.tree and Insp.tree:IsVisible() then Insp:Render() end
  -- The tabs' panes, when one shows an entry (not a group's list).
  for _, T in ipairs({ ns.Quests, ns.Items, ns.Professions, ns.Npcs, ns.ZonesTab, ns.FactionsTab, ns.SetsTab, ns.Classes, ns.Trainers }) do
    local d = T and rawget(T, "detail")
    if d and rawget(T, "current") and d:IsVisible() and d.body and d.body:IsShown() then
      T:ShowDetail(T.current)
    end
  end
end


-- Reagents of a profession spell from the game: { { item, count } }.
local function reagents(spell)
  local T = C_TradeSkillUI
  if not (spell and T and T.GetRecipeSchematic) then return {} end
  local ok, s = pcall(T.GetRecipeSchematic, spell, false)
  local out = {}
  if ok and type(s) == "table" and type(s.reagentSlotSchematics) == "table" then
    for _, slot in ipairs(s.reagentSlotSchematics) do
      local r = type(slot.reagents) == "table" and slot.reagents[1]
      if r and r.itemID and (slot.reagentType == nil or slot.reagentType == 1 or slot.required) then
        out[#out + 1] = { item = r.itemID, count = slot.quantityRequired or 1 }
      end
    end
  end
  return out
end
ns.Reagents = reagents

-- Reagent rows: item links with "x N" on the right.
local function reagentNodes(spell, sec)
  local kids = {}
  for _, r in ipairs(reagents(spell)) do
    local it = ns.Data:Item(r.item)
    kids[#kids + 1] = { key = "item:" .. r.item .. "@" .. sec, label = ns.Data:Name("item", r.item),
                        link = { kind = "item", id = r.item }, color = C.link, icon = it and it.icon, right = "x" .. r.count }
  end
  return kids
end
ns.ReagentNodes = reagentNodes

-- Recipe spell rows (they open on the Professions tab), lowest skill first.
local function spellNodes(list, sec, max)
  max = max or MAX_LINKS
  local function rank(s)
    local r = ns.Data:RecipeInfo(s)
    return r and r.rank or 0
  end
  local sorted = {}
  for i, s in ipairs(list) do sorted[i] = s end
  table.sort(sorted, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra < rb end
    return a < b
  end)
  local kids = {}
  for i, s in ipairs(sorted) do
    if i > max then
      kids[#kids + 1] = { key = "more:" .. sec, muted = true, label = "... and " .. (#sorted - max) .. " more" }
      break
    end
    local r = ns.Data:RecipeInfo(s)
    kids[#kids + 1] = {
      key = "spell:" .. s .. "@" .. sec, kind = "spell", spell = s, label = ns.Data.SpellName(s),
      link = { kind = "spell", id = s }, color = C.link, icon = ns.Data:RecipeIcon(s),
      right = r and ((ns.Data.SKILLS[r.skill] or "") .. (r.rank > 0 and (" " .. r.rank) or "")) or nil,
    }
  end
  return kids
end
ns.SpellNodes = spellNodes

-- Set pages waiting on their first piece's tooltip: redraws asked per set.
local bonusTries = {}

-- Returns header info and the section nodes for an entry. Also used by the
-- detail panes of the other tabs; header true (those panes) means the pane
-- shows the tooltip header and footer, so the item details and the ID rows
-- are left out. info.you / info.foot feed them.
local function describe(kind, id, header)
  local info = { name = ns.Data:Name(kind, id), icon = UNKNOWN_ICON, color = C.gold, line = KIND_LABEL[kind] or kind,
                 foot = ns.T(KIND_LABEL[kind] or kind) .. " " .. tostring(id) }
  local nodes = {}

  if kind == "item" then
    local item = ns.Data:Item(id)
    if item then
      if item.icon then info.icon = item.icon end
      info.color = ns.Quality[item.quality] or ns.Quality[1]
      local bits = { "Item" }
      if item.typeName then bits[#bits + 1] = item.typeName end
      if item.subName and item.subName ~= item.typeName then bits[#bits + 1] = item.subName end
      if item.level > 0 then bits[#bits + 1] = "Requires level " .. item.level end
      local mine = ns.Progress.ItemLine(id)
      if mine then bits[#bits + 1] = mine end
      info.line = table.concat(bits, "  ·  ")
    end
    local det = ns.Data:ItemDetail(id)
    local mine = ns.Progress.ItemLine(id)
    info.you = mine
    local foot = { ns.T("Item") .. " " .. id }
    if item and item.itemLevel > 0 then foot[#foot + 1] = ns.T("item level") .. " " .. item.itemLevel end
    -- What a vendor pays for it (the game knows once the item is loaded).
    local sellText
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
      local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(getInfo, id)
      if ok and type(sell) == "number" and sell > 0 then
        sellText = (GetCoinTextureString and GetCoinTextureString(sell)) or (ns.Data.Money(sell) or tostring(sell))
        foot[#foot + 1] = ns.T("sells for") .. " " .. sellText
      elseif ok and sell == 0 then
        foot[#foot + 1] = ns.T("can't be sold")
      end
    end
    local dbBuy, dbSell = ns.Data:ItemPrice(id)
    if not sellText and dbSell then
      sellText = (GetCoinTextureString and GetCoinTextureString(dbSell)) or (ns.Data.Money(dbSell) or tostring(dbSell))
      foot[#foot + 1] = ns.T("sells for") .. " " .. sellText
    end
    info.foot = table.concat(foot, "  ·  ")
    -- With the tooltip header (the tabs' panes) the details are all on it.
    if not header then
      local rows = { "Quality: " .. det.qualityName }
      if ns.Data:IsToy(id) then rows[#rows + 1] = ns.T("Toy") end
      if item and item.itemLevel > 0 then rows[#rows + 1] = "Item level: " .. item.itemLevel end
      if item and item.level > 0 then rows[#rows + 1] = "Required level: " .. item.level end
      if det.slot then rows[#rows + 1] = "Slot: " .. det.slot end
      if item and item.skillRank > 0 then
        rows[#rows + 1] = "Requires skill: " .. (ns.Data.SKILLS[item.skillId] or "profession")
          .. " " .. item.skillRank
      end
      if mine then rows[#rows + 1] = "You: " .. mine end
      if dbBuy then
        local buyText = (GetCoinTextureString and GetCoinTextureString(dbBuy)) or (ns.Data.Money(dbBuy) or tostring(dbBuy))
        rows[#rows + 1] = ns.T("Buy price:") .. " " .. buyText
      end
      if sellText then rows[#rows + 1] = "Sells to vendors for: " .. sellText end
      rows[#rows + 1] = "Item ID: " .. id
      detailRows(nodes, "DETAILS", rows)
    end
    -- Recipe items: what the recipe needs.
    if item and item.classId == 9 then
      local kids = reagentNodes(ns.Data:TaughtSpell(id), "ireag")
      if #kids > 0 then group(nodes, "REAGENTS", "ireagents", kids) end
    end
    local src = det.sources
    if src.startQuest then section(nodes, "STARTS QUEST", "quest", { src.startQuest }, "istart") end
    section(nodes, "DROPPED BY", "npc", src.dropped, "drop", function(npc) return src.dropChance[npc] end)
    local zones = ns.Data:FarmZones(id)
    if #zones > 0 then
      local farmRows = {}
      for i, z in ipairs(zones) do
        if i > 12 then break end
        local kids = {}
        linkNodes(kids, "npc", z.npcs, "farm" .. i, function(npc) return src.dropChance[npc] end)
        local best = z.best > 0 and ("  best " .. percent(z.best)) or ""
        farmRows[#farmRows + 1] = { key = "farm:" .. z.name .. "/" .. z.map, label = z.name .. " (" .. z.map .. ")" .. best,
                            children = kids, count = #z.npcs, startOpen = (i == 1), color = C.text }
      end
      group(nodes, "WHERE TO FARM", "farm", farmRows, #zones)
    end
    if #src.objects > 0 then
      section(nodes, "FOUND IN", "object", src.objects, "objects", function(o) return src.objectChance[o] end)
    end
    if #src.contains > 0 then
      section(nodes, "CONTAINS", "item", src.contains, "contains", function(it) return src.containChance and src.containChance[it] end)
    end
    if #src.containers > 0 then
      section(nodes, "INSIDE CONTAINERS", "item", src.containers, "containers", function(c) return src.containerChance and src.containerChance[c] end)
    end
    section(nodes, "REWARD FROM", "quest", src.reward, "reward")
    section(nodes, "SOLD BY", "npc", src.sold, "sold", function(npc)
      local vl = ns.Data:VendorLimit(npc, id)
      return vl and string.format(ns.T("Limit: %d"), vl.stock) or nil
    end)
    -- 0.12: the recipes that make it, and the ones it goes into.
    local dis = ns.Data:ItemDisenchant(id)
    if #dis > 0 then
      local dkids = {}
      for _, e in ipairs(dis) do
        local mat = ns.Data:Item(e.id)
        local amt = (e.max > e.min) and (e.min .. "-" .. e.max) or (e.min > 1 and tostring(e.min) or nil)
        local pct = e.chance > 0 and percent(e.chance) or nil
        dkids[#dkids + 1] = {
          key = "item:" .. e.id .. "@dis", kind = "item", id = e.id, link = { kind = "item", id = e.id },
          label = ns.Data:Name("item", e.id) .. (amt and ("  x" .. amt) or ""),
          icon = mat and mat.icon or UNKNOWN_ICON,
          color = mat and ns.Quality[mat.quality] or C.text,
          right = pct, chance = e.chance > 0 and e.chance or nil,
        }
      end
      group(nodes, "DISENCHANTS INTO", "idis", dkids, #dkids)
    end
    local ri = ns.Data:RecipeIndex()
    if ri then
      local made, used = ri.byOutput[id] or {}, ri.byReagent[id] or {}
      if #made > 0 then group(nodes, "CRAFTED WITH", "icraft", spellNodes(made, "icraft"), #made) end
      if #used > 0 then group(nodes, "REAGENT IN RECIPES", "iused", spellNodes(used, "iused", 200), #used) end
    end
    -- 0.15.2 Needed for: the quests that ask for it, with how many (your
    -- progress while the quest is in your log).
    local need = ns.Data:ItemNeededFor(id)
    local needSeen = {}
    if #need > 0 then
      local qids = {}
      for i, e in ipairs(need) do
        qids[i] = e.quest
        needSeen[e.quest] = true
      end
      local kids = {}
      linkNodes(kids, "quest", qids, "ineed", nil, 200)
      for i, k in ipairs(kids) do
        local e = k.link and need[i]
        if e then
          local amt
          if e.how == "source" then
            amt = ns.T("needed to take or hand in")
          elseif e.count then
            amt = e.have and (e.have .. " / " .. e.count) or ("x" .. e.count)
          end
          if amt then k.right = k.right and (amt .. "  ·  " .. k.right) or amt end
        end
      end
      group(nodes, "NEEDED FOR QUESTS", "ineed", kids, #need)
    end
    local rel = {}
    for _, q in ipairs(src.related) do
      if not needSeen[q] then rel[#rel + 1] = q end
    end
    if #rel > 0 then section(nodes, "USED IN QUESTS", "quest", rel, "related") end
    -- 0.12: the reputation it needs, as a link to the faction.
    local rq = ns.Data:FactionRewards().item[id]
    if rq then
      group(nodes, "REPUTATION", "irep", { { key = "faction:" .. rq.faction .. "@irep",
        label = ns.Data:Name("faction", rq.faction), link = { kind = "faction", id = rq.faction }, color = C.link,
        icon = FACTION_ICON, right = rq.rank and (ns.T("requires") .. " " .. ns.Data.StandingName(rq.rank)
          .. (rq.note and (" (" .. ns.T(rq.note) .. ")") or "")) or nil } }, 1)
    end
    local setId = ns.Data:SetOfItem(id)
    if setId then
      section(nodes, "PART OF A SET", "set", { setId }, "iset")
      local s = ns.Data:ItemSet(setId)
      if s and nodes[#nodes].children[1] then
        nodes[#nodes].children[1].icon = ns.SetIcon and ns.SetIcon(s)
        nodes[#nodes].children[1].right = #s.items .. " " .. ns.T("pieces")
      end
    end
    local pet = ns.Data:PetInfo(id)
    if pet then
      local prows = {}
      if pet.petType then prows[#prows + 1] = ns.T("Type:") .. " " .. ns.T(pet.petType) end
      local PJ = _G.C_PetJournal
      if PJ and PJ.GetNumCollectedInfo then
        local okC, nHad, nLim = pcall(PJ.GetNumCollectedInfo, pet.species)
        if okC and type(nHad) == "number" then
          prows[#prows + 1] = ns.T("Collected:") .. " " .. nHad .. (nLim and nLim > 0 and (" / " .. nLim) or "")
        end
      end
      prows[#prows + 1] = ns.T("Species:") .. " " .. pet.species
      if pet.creature and pet.creature > 0 then
        prows[#prows + 1] = { label = ns.T("Creature:") .. " " .. ns.Data:Name("npc", pet.creature),
                              link = { kind = "npc", id = pet.creature } }
      end
      detailRows(nodes, "COMPANION", prows, "ipet")
    end
    -- 0.15.1: the spell it casts (potions, trinkets, devices), from the game.
    -- Recipes are left out: CREATES / LEARNED FROM already cover them.
    local sp = not (item and item.classId == 9) and ns.ItemSpell(id)
    if sp then
      group(nodes, "ITEM SPELL", "ispell", { { key = "spell:" .. sp .. "@ispell", kind = "spell", spell = sp,
        label = ns.Data.SpellName(sp), link = { kind = "spell", id = sp }, color = C.link, icon = ns.Data.SpellIcon(sp) } }, 1)
    end
    -- 0.15.1: other items with this item's look.
    local same = ns.SameAppearance(id)
    if #same > 0 then
      local kids = {}
      linkNodes(kids, "item", same, "isame", nil, 40)
      for _, k in ipairs(kids) do
        local it = k.link and ns.Data:Item(k.link.id)
        if it and it.level > 0 then k.right = ns.T("level") .. " " .. it.level end
      end
      group(nodes, "SAME APPEARANCE", "isame", kids, #same)
    end

  elseif kind == "quest" then
    info.icon = QUEST_ICON
    local q = ns.Data:Quest(id, true)
    if q then
      local qq = q.questie
      local U = ns.Questie.Union
      local done = ns.Progress.QuestDone(id)
      local qstate = ns.Progress.QuestState(id, q)
      info.you = ns.Progress.QuestStateText(qstate)
      info.line = "Quest  ·  " .. q.mapName .. "  ·  " .. q.zoneName
        .. "  ·  Starts at level " .. q.minLevel .. (done and ("  ·  " .. ns.Progress.GREEN .. "Completed|r") or "")
      local det = ns.Data:QuestDetail(id)
      if qq then
        det.kill = U(det.kill, qq.kill)
        det.collect = U(det.collect, qq.collect)
        det.objects = qq.objects
        if #det.preGroup == 0 then det.preGroup = qq.preGroup end
      end
      local rows = { "Quest level: " .. q.level, "Starts at level: " .. q.minLevel,
                     zoneRow("Zone: ", q.zoneName, " (" .. q.mapName .. ")") }
      if q.dungeon then
        for _, dg in ipairs(ns.Data:Dungeons()) do
          if dg.dngName == q.dungeon or dg.name == q.dungeon then
            rows[#rows + 1] = { label = (dg.raid and "Raid: " or "Dungeon: ") .. dg.name, link = { kind = "dungeon", id = dg.key } }
            break
          end
        end
      end
      if qq and qq.maxLevel and qq.maxLevel > 0 then rows[#rows + 1] = "Not available after level: " .. qq.maxLevel end
      if #det.races > 0 then rows[#rows + 1] = "Races: " .. table.concat(det.races, ", ") end
      if #det.classes > 0 then rows[#rows + 1] = "Classes: " .. table.concat(det.classes, ", ") end
      if qq and qq.skill then
        rows[#rows + 1] = "Requires skill: " .. (ns.Data.SKILLS[qq.skill.id] or ("skill " .. qq.skill.id))
          .. (qq.skill.value > 0 and (" " .. qq.skill.value) or "")
      end
      if qq and qq.repeatable then rows[#rows + 1] = "Repeatable" end
      if det.flags and det.flags.weekly then rows[#rows + 1] = ns.T("Weekly quest") end
      if det.flags and det.flags.gone then rows[#rows + 1] = ns.T("Removed from the game") end
      rows[#rows + 1] = ns.T("You") .. ": " .. ns.Progress.QuestStateText(qstate)
      if not header then rows[#rows + 1] = "Quest ID: " .. id end
      detailRows(nodes, "DETAILS", rows)
      -- Quest text, from the full library (loaded once, the first time).
      local qt, have = ns.Data:QuestText(id)
      if not have and not ns.Data.fullTried then
        detailRows(nodes, "DESCRIPTION", { "Loading the quest text..." }, "qdesc")
        C_Timer.After(0.05, function()
          if ns.Data:LoadFull() then ns.RefreshPages() end
        end)
      elseif qt and qt.description then
        detailRows(nodes, "DESCRIPTION", textRows({}, qt.description), "qdesc")
      end
      if qq and #qq.objectivesText > 0 then
        local kids = {}
        for _, t in ipairs(qq.objectivesText) do kids[#kids + 1] = { label = t, color = C.text } end
        group(nodes, "OBJECTIVES", "objtext", kids)
      elseif qt and qt.objectives then
        detailRows(nodes, "OBJECTIVES", textRows({}, qt.objectives), "objtext")
      end
      if qt and qt.completion then
        detailRows(nodes, "ON COMPLETION", textRows({}, qt.completion), "qcomplete")
      end
      section(nodes, "QUEST GIVER", "npc", q.giver, "giver")
      local startObjs = ns.Questie.Union(q.startObjects or {}, qq and qq.startObjects or {})
      if #startObjs > 0 then section(nodes, "STARTS FROM OBJECT", "object", startObjs, "gobj") end
      if qq and #qq.startItems > 0 then section(nodes, "STARTS FROM ITEM", "item", qq.startItems, "gitem") end
      section(nodes, "TURN IN", "npc", q.ender, "ender")
      if qq and #qq.endObjects > 0 then section(nodes, "TURN IN AT OBJECT", "object", qq.endObjects, "eobj") end
      if #det.kill > 0 then section(nodes, "KILL / TALK TO", "npc", det.kill, "kill") end
      if #det.collect > 0 then section(nodes, "COLLECT", "item", det.collect, "collect") end
      if #det.objects > 0 then section(nodes, "USE OBJECT", "object", det.objects, "useobj") end

      local chain = {}
      local function chainRight(qid)
        local st = ns.Progress.QuestState(qid)
        if st == "done" then return ns.Progress.GREEN .. ns.T("Done") .. "|r" end
        if st == "active" then return "|cffffd200" .. ns.T("In log") .. "|r" end
        return nil
      end
      local function qlink(prefix, qid, tag)
        chain[#chain + 1] = { key = "quest:" .. qid .. "@" .. tag, label = prefix .. ns.Data:Name("quest", qid),
                              link = { kind = "quest", id = qid }, color = C.link, icon = QUEST_ICON,
                              right = chainRight(qid) }
      end
      local fullChain = ns.Data:QuestChain(id)
      if #fullChain > 1 then
        for i, qid in ipairs(fullChain) do
          local label = i .. ". " .. ns.Data:Name("quest", qid)
          if qid == id then
            chain[#chain + 1] = { key = "quest:" .. qid .. "@cur", label = label, color = C.gold, icon = QUEST_ICON,
                                  right = chainRight(qid) or ("|cffffd200" .. ns.T("Current") .. "|r") }
          else
            chain[#chain + 1] = { key = "quest:" .. qid .. "@step" .. i, label = label,
                                  link = { kind = "quest", id = qid }, color = C.link, icon = QUEST_ICON,
                                  right = chainRight(qid) }
          end
        end
      end
      for _, pid in ipairs(det.preGroup) do qlink("Also required: ", pid, "pre") end
      if qq then
        for _, b in ipairs(qq.breadcrumbs) do qlink("Breadcrumb from: ", b, "crumb" .. b) end
        if qq.breadcrumbFor then qlink("Leads to: ", qq.breadcrumbFor, "leads") end
        for _, x in ipairs(qq.exclusive) do qlink("Cannot do with: ", x, "excl" .. x) end
      end
      if det.flags and det.flags.replacedBy then qlink("Replaced by: ", det.flags.replacedBy, "repl") end
      local links = #chain
      if links == 0 then chain[1] = { muted = true, label = "Not part of a chain" } end
      group(nodes, "CHAIN", "chain", chain, links)

      local pay = {}
      if det.xp > 0 then pay[#pay + 1] = "Experience: " .. det.xp end
      local money = ns.Data.Money(det.money)
      if money then pay[#pay + 1] = "Money: " .. money end
      for _, r in ipairs(det.rep or {}) do
        pay[#pay + 1] = { label = "Reputation: " .. (r.value > 0 and "+" or "") .. r.value .. " "
          .. ns.Data:FactionName(r.faction), link = { kind = "faction", id = r.faction } }
      end
      detailRows(nodes, "REWARD: XP AND MONEY", pay, "pay")
      local function ids(list) local o = {} for _, e in ipairs(list) do o[#o + 1] = e.id end return o end
      if #det.fixed > 0 then section(nodes, "REWARD: YOU RECEIVE", "item", ids(det.fixed), "fixed") end
      if #det.choice > 0 then section(nodes, "REWARD: CHOOSE ONE", "item", ids(det.choice), "choice") end
      if #det.fixed == 0 and #det.choice == 0 and #q.rewards > 0 then
        section(nodes, "REWARDS", "item", q.rewards, "rewards")
      end
    else
      nodes[#nodes + 1] = { key = "e:none", muted = true, label = "No data for this quest" }
    end

  elseif kind == "npc" then
    local n = ns.Data:Npc(id)
    if n then
      local bits = { "NPC" }
      if type(n.subtitle) == "string" and n.subtitle ~= "" then bits[#bits + 1] = n.subtitle end
      if n.npcType then bits[#bits + 1] = n.npcType end
      if n.minLevel > 0 then
        bits[#bits + 1] = (n.maxLevel > n.minLevel) and ("Level " .. n.minLevel .. "-" .. n.maxLevel)
          or ("Level " .. n.minLevel)
      end
      if n.rank ~= "" then bits[#bits + 1] = n.rank end
      info.line = table.concat(bits, "  ·  ")
      local rows = {}
      if n.minLevel > 0 then
        rows[#rows + 1] = "Level: " .. ((n.maxLevel > n.minLevel) and (n.minLevel .. "-" .. n.maxLevel) or n.minLevel)
      end
      if n.npcType then rows[#rows + 1] = ns.T("Type:") .. " " .. n.npcType end
      if n.rank ~= "" then rows[#rows + 1] = "Classification: " .. n.rank end
      rows[#rows + 1] = (n.questie and "Friendly to: " or "Faction: ") .. n.faction
      if #n.services > 0 then rows[#rows + 1] = "Services: " .. table.concat(n.services, ", ") end
      if #n.events > 0 then rows[#rows + 1] = ns.T("Event:") .. " " .. table.concat(n.events, ", ") end
      rows[#rows + 1] = zoneRow("Location: ", n.zoneName, " (" .. n.mapName .. ")")
      -- 0.12: inside an instance, a link to its Dungeons page.
      for _, dg in ipairs(ns.Data:Dungeons()) do
        if dg.name == n.zoneName then
          rows[#rows + 1] = { label = (dg.raid and "Raid: " or "Dungeon: ") .. dg.name, link = { kind = "dungeon", id = dg.key } }
          break
        end
      end
      if not header then rows[#rows + 1] = "NPC ID: " .. id end
      detailRows(nodes, "DETAILS", rows)
      section(nodes, "STARTS QUESTS", "quest", n.starts, "starts")
      section(nodes, "ENDS QUESTS", "quest", n.ends, "ends")
      section(nodes, "DROPS", "item", n.drops, "drops", function(item) return ns.Data:DropChance(item, id) end)
      if #n.sells > 0 then
        section(nodes, "SELLS", "item", n.sells, "sells", function(item)
          local vl = ns.Data:VendorLimit(id, item)
          return vl and string.format(ns.T("Limit: %d"), vl.stock) or nil
        end)
      end
      -- 0.12: a quartermaster links the faction whose rewards it sells.
      local qf = ns.Data:FactionRewards().vendor[id]
      if qf then
        group(nodes, "QUARTERMASTER", "nqm", { { key = "faction:" .. qf .. "@nqm", label = ns.Data:Name("faction", qf),
          link = { kind = "faction", id = qf }, color = C.link, icon = FACTION_ICON, right = ns.T("reputation rewards") } }, 1)
      end
      -- 0.14: a class trainer lists its class's abilities up to the level it
      -- teaches (all of them when ForeverDB gives no cap).
      local tc = ns.Data:TrainerClass(id)
      if tc then
        local cap = ns.Data:TrainerCap(id) or 99
        local abil = {}
        for _, e in ipairs((ns.Data:ClassSpells().byClass[tc] or {}).trees or {}) do
          for _, a in ipairs(e.abilities) do
            if (a.level or 0) <= cap then
              abil[#abil + 1] = { key = "spell:" .. a.top .. "@ct", kind = "spell", spell = a.top,
                link = { kind = "spell", id = a.top }, label = a.name, color = C.link, icon = ns.Data.SpellIcon(a.top),
                right = (a.level and (ns.T("level") .. " " .. a.level) or "") }
            end
          end
        end
        table.sort(abil, function(x, y) return x.label < y.label end)
        local cname
        for _, c in ipairs(ns.Data.CLASSES) do
          if c.id == tc then cname = ns.Data.ClassName(c) end
        end
        if #abil > 0 then
          group(nodes, string.format(ns.T("%s ABILITIES"), string.upper(cname or "Class"))
            .. (cap < 99 and ("  (" .. ns.T("up to level") .. " " .. cap .. ")") or ""), "cteaches", abil, #abil)
        end
      end
      -- 0.12: a profession trainer lists that profession's trainer recipes
      -- (ForeverDB knows which profession a trainer teaches, not their rank cap).
      local profTrainer = false
      for skill, list in pairs(ns.Data:ProfessionTrainers()) do
        for _, npc in ipairs(list) do
          if npc == id then
            profTrainer = true
            local spells = {}
            for _, r in ipairs(ns.Data:RecipeSpells()[skill] or {}) do spells[#spells + 1] = r.id end
            if #spells > 0 then
              local title = string.format(ns.T("%s RECIPES FROM TRAINERS"), string.upper(ns.Data.SKILLS[skill] or "Profession"))
              group(nodes, title, "teaches", spellNodes(spells, "teaches", 400), #spells)
            end
            break
          end
        end
      end
      if not tc and not profTrainer then
        local tspells = ns.Data:TrainerSpells(id)
        if tspells and #tspells > 0 then
          local tkids = {}
          for i, sp in ipairs(tspells) do
            if i > 200 then break end
            local rightBits = {}
            if sp.reqLevel > 0 then rightBits[#rightBits + 1] = ns.T("level") .. " " .. sp.reqLevel end
            if sp.cost > 0 then rightBits[#rightBits + 1] = ns.Data.Money(sp.cost) or "" end
            local sid = sp.learn or sp.id
            tkids[#tkids + 1] = {
              key = "spell:" .. sid .. "@ttrn", kind = "spell", spell = sid,
              link = { kind = "spell", id = sid },
              label = sp.name or ns.Data.SpellName(sid),
              color = C.link, icon = ns.Data.SpellIcon(sid),
              right = #rightBits > 0 and table.concat(rightBits, "  ") or nil,
            }
          end
          group(nodes, "TEACHES", "ttrn", tkids, #tspells)
        end
      end
      local nspells = ns.Data:NpcSpells(id)
      if #nspells > 0 then
        local skids = {}
        for i, sp in ipairs(nspells) do
          if i > 100 then break end
          local rk = ns.Data.SpellRank and ns.Data.SpellRank(sp.id)
          skids[#skids + 1] = {
            key = "spell:" .. sp.id .. "@nab", kind = "spell", spell = sp.id,
            link = { kind = "spell", id = sp.id },
            label = sp.name, color = C.link,
            icon = sp.icon or UNKNOWN_ICON,
            right = rk,
          }
        end
        group(nodes, "ABILITIES", "nab", skids, #nspells)
      end
    else
      nodes[#nodes + 1] = { key = "e:none", muted = true, label = "No data for this NPC" }
    end

  elseif kind == "object" then
    info.icon = OBJECT_ICON
    local o = ns.Data:Object(id)
    if o then
      local where = o.zones[1]
      local bits = { "Object" }
      if where then bits[#bits + 1] = where.name .. " (" .. where.map .. ")" end
      info.line = table.concat(bits, "  ·  ")
      local rows = {}
      for i, z in ipairs(o.zones) do
        if i > 6 then
          rows[#rows + 1] = "... and " .. (#o.zones - 6) .. " more zones"
          break
        end
        rows[#rows + 1] = zoneRow("Found in: ", z.name, " (" .. z.map .. ")" .. (z.n > 1 and ("  x" .. z.n) or ""))
      end
      if #o.zones == 0 then rows[#rows + 1] = "Location: unknown" end
      if o.focus then rows[#rows + 1] = ns.T("Focus:") .. " " .. o.focus end
      if o.lock then rows[#rows + 1] = string.format(ns.T("Requires Lockpicking %d"), o.lock) end
      if not header then rows[#rows + 1] = "Object ID: " .. id end
      detailRows(nodes, "DETAILS", rows)
      section(nodes, "CONTAINS", "item", o.drops, "contains", function(item) return o.dropChance[item] end)
      if #o.starts > 0 then section(nodes, "STARTS QUESTS", "quest", o.starts, "ostarts") end
      if #o.ends > 0 then section(nodes, "ENDS QUESTS", "quest", o.ends, "oends") end
    else
      nodes[#nodes + 1] = { key = "e:none", muted = true, label = "No data for this object" }
    end

  elseif kind == "zone" then
    info.icon = ZONE_ICON
    local z = ns.Data:Zone(id)
    if z then
      local c = ns.Data:ZoneContents(id)
      local quests = {}
      local lo, hi, done = nil, nil, 0
      for _, qid in ipairs(c.quests) do
        local q = ns.Data:Quest(qid)
        if q then
          quests[#quests + 1] = q
          if q.minLevel > 0 then lo = math.min(lo or q.minLevel, q.minLevel) end
          if q.level > 0 then hi = math.max(hi or q.level, q.level) end
          if ns.Progress.QuestDone(qid) then done = done + 1 end
        end
      end
      table.sort(quests, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.name < b.name
      end)
      local bits = { "Zone", z.continent }
      if lo then bits[#bits + 1] = "Quests level " .. lo .. "-" .. (hi or lo) end
      info.line = table.concat(bits, "  ·  ")
      local rows = { "Continent: " .. z.continent }
      if lo then rows[#rows + 1] = "Quest levels: " .. lo .. "-" .. (hi or lo) end
      rows[#rows + 1] = "Quests: " .. #quests .. (#quests > 0 and ("  (you have done " .. done .. ")") or "")
      local fish = ns.Data:ZoneFish(id)
      rows[#rows + 1] = "NPCs: " .. #c.npcs .. "   ·   Objects: " .. #c.objects
        .. (#fish > 0 and ("   ·   Fishing: " .. #fish) or "")
      if not header then rows[#rows + 1] = "Map ID: " .. id end
      info.foot = ns.T("Map") .. " " .. id
      detailRows(nodes, "DETAILS", rows)
      -- Dungeon entrances in this zone.
      -- 0.12: links to their Dungeons pages.
      local ent = {}
      for _, d in ipairs(ns.Data:Dungeons()) do
        if d.entrance and d.entrance.ui == id then
          ent[#ent + 1] = {
            key = "dungeon:" .. d.key .. "@zd", label = d.name, link = { kind = "dungeon", id = d.key }, dungeon = d,
            color = C.link, icon = DUNGEON_ICON,
            right = string.format("%s %d-%d  ·  %.1f, %.1f", d.raid and "raid" or "level", d.minLevel, d.maxLevel,
              d.entrance.u * 100, d.entrance.v * 100),
          }
        end
      end
      if #ent > 0 then group(nodes, "DUNGEON ENTRANCES", "zdungeons", ent) end
      local qids = {}
      for i, q in ipairs(quests) do qids[i] = q.id end
      section(nodes, "QUESTS", "quest", qids, "zquests", nil, 300)
      -- Notable NPCs: quest givers, vendors, trainers, rares and bosses.
      local npcT = ns.Data:Table("npc")
      local givers, vendors, trainers, rares = {}, {}, {}, {}
      local qg, vend = ns.Data:Relation("qg").byEntity, ns.Data:Relation("vend").byEntity
      local tr = {}
      for _, list in pairs(ns.Data:ProfessionTrainers()) do
        for _, n in ipairs(list) do tr[n] = true end
      end
      for _, n in ipairs(c.npcs) do
        if qg[n] and #qg[n] > 0 then givers[#givers + 1] = n end
        if vend[n] and #vend[n] > 0 then vendors[#vendors + 1] = n end
        if tr[n] then trainers[#trainers + 1] = n end
        local r = npcT and (npcT[n] or npcT[tostring(n)])
        local rank = type(r) == "table" and tonumber(r[5]) or 0
        if rank == 2 or rank == 3 or rank == 4 then rares[#rares + 1] = n end
      end
      local function byName(list)
        table.sort(list, function(a, b) return ns.Data:Name("npc", a) < ns.Data:Name("npc", b) end)
        return list
      end
      if #givers > 0 then section(nodes, "QUEST GIVERS", "npc", byName(givers), "zgivers", nil, 200) end
      if #vendors > 0 then section(nodes, "VENDORS", "npc", byName(vendors), "zvendors", nil, 200) end
      if #trainers > 0 then section(nodes, "PROFESSION TRAINERS", "npc", byName(trainers), "ztrainers") end
      if #rares > 0 then section(nodes, "RARES AND BOSSES", "npc", byName(rares), "zrares") end
      -- Objects: what can be gathered or looted, and quest objects.
      local od = ns.Data:ObjectDrops()
      local qgo, qeo = ns.Data:ObjectQuests("qg"), ns.Data:ObjectQuests("qe")
      local gather, qobj = {}, {}
      for _, o in ipairs(c.objects) do
        if od.byObject[o] and #od.byObject[o] > 0 then gather[#gather + 1] = o end
        if qgo[o] or qeo[o] then qobj[#qobj + 1] = o end
      end
      local function byObj(list)
        table.sort(list, function(a, b) return ns.Data:Name("object", a) < ns.Data:Name("object", b) end)
        return list
      end
      if #gather > 0 then section(nodes, "GATHERING AND CHESTS", "object", byObj(gather), "zgather", nil, 150) end
      if #qobj > 0 then section(nodes, "QUEST OBJECTS", "object", byObj(qobj), "zqobj", nil, 150) end
      if #fish > 0 then
        local kids = {}
        for _, f in ipairs(fish) do
          local item = ns.Data:Item(f.id)
          kids[#kids + 1] = {
            key = "item:" .. f.id .. "@zfish", kind = "item", id = f.id, link = { kind = "item", id = f.id },
            label = ns.Data:Name("item", f.id),
            icon = item and item.icon or UNKNOWN_ICON,
            color = item and ns.Quality[item.quality] or C.text,
            right = f.chance > 0 and ns.Percent(f.chance) or nil,
            chance = f.chance > 0 and f.chance or nil,
          }
        end
        group(nodes, "FISHING", "zfish", kids, #kids)
      end
    else
      nodes[#nodes + 1] = { key = "e:none", muted = true, label = "No data for this zone" }
    end

  elseif kind == "faction" then
    info.icon = FACTION_ICON
    local list = ns.Data:FactionQuests()[id] or {}
    local standing, fd = ns.Data.FactionStanding(id)
    info.you = standing
    local total, done = 0, 0
    for _, r in ipairs(list) do
      if r.value > 0 then
        total = total + r.value
        if ns.Progress.QuestDone(r.quest) then done = done + r.value end
      end
    end
    local bits = { "Faction" }
    if standing then bits[#bits + 1] = "You: " .. standing end
    bits[#bits + 1] = #list .. " quests"
    info.line = table.concat(bits, "  ·  ")
    local rows = {}
    if standing then
      local extra = ""
      if type(fd) == "table" and tonumber(fd.currentStanding) and tonumber(fd.nextReactionThreshold)
          and tonumber(fd.currentReactionThreshold) then
        extra = string.format("  (%d / %d)", fd.currentStanding - fd.currentReactionThreshold,
          fd.nextReactionThreshold - fd.currentReactionThreshold)
      end
      rows[#rows + 1] = "Your standing: " .. standing .. extra
    end
    rows[#rows + 1] = "Quests that give reputation: " .. #list
    rows[#rows + 1] = "Reputation from quests: " .. total .. "  (you have earned " .. done .. " of it)"
    if not header then rows[#rows + 1] = "Faction ID: " .. id end
    local fi = ns.Data:FactionInfo(id)
    if fi and fi.side then
      local sideName = (fi.side == "a" and "Alliance") or (fi.side == "h" and "Horde") or "Neutral"
      rows[#rows + 1] = ns.T("Side:") .. " " .. ns.T(sideName)
    end
    detailRows(nodes, "DETAILS", rows)
    if fi and fi.desc then detailRows(nodes, "DESCRIPTION", textRows({}, fi.desc), "fdesc") end
    local kids = {}
    for i, r in ipairs(list) do
      if i > 300 then
        kids[#kids + 1] = { key = "more:fq", muted = true, label = "... and " .. (#list - 300) .. " more" }
        break
      end
      local isDone = ns.Progress.QuestDone(r.quest)
      kids[#kids + 1] = {
        key = "quest:" .. r.quest .. "@fq", label = ns.Data:Name("quest", r.quest), link = { kind = "quest", id = r.quest },
        color = C.link, icon = QUEST_ICON,
        right = (isDone and (ns.Progress.GREEN .. "Done|r  ") or "") .. (r.value > 0 and "+" or "") .. r.value,
      }
    end
    if #kids == 0 then
      kids[1] = { muted = true, label = ns.Questie:Available() and "No quests give reputation with it"
        or "No reputation data" }
    end
    group(nodes, "QUESTS", "fquests", kids, #list)
    -- 0.12: what the reputation buys, and who sells it. 0.13: vendor items
    -- found by their tooltips too; the standing each needs in its colour,
    -- green check when yours is high enough.
    local FR = ns.Data:FactionRewards()
    local fr = FR.byFaction[id]
    local mine = ns.Progress.RepInfo(id)
    local scanning = ns.Data:RepScanState()
    local rew = {}
    if fr and #fr.items > 0 then
      linkNodes(rew, "item", fr.items, "frew", nil, 300)
      for _, nd in ipairs(rew) do
        local r = nd.link and FR.item[nd.link.id]
        if r and r.rank then
          local c = ns.Progress.StandingColor(r.rank + 1)
          local ok = mine and mine.reaction >= r.rank + 1
          nd.right = (ok and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t " or "") .. ns.Progress.Hex(c) .. ns.Data.StandingName(r.rank) .. "|r"
            .. (r.note and ("  |cff9d9d9d(" .. ns.T(r.note) .. ")|r") or "")
        end
      end
    end
    if #rew > 0 then group(nodes, "REPUTATION REWARDS", "frewards", rew, #rew) end
    if fr and #fr.vendors > 0 then section(nodes, "QUARTERMASTERS", "npc", fr.vendors, "fvendors", nil, 100) end
    local frep = ns.Data:FactionRepSources(id)
    if #frep.items > 0 then
      local ritems = {}
      for _, e in ipairs(frep.items) do ritems[#ritems + 1] = e.id end
      section(nodes, "REPUTATION ITEMS", "item", ritems, "frepitems", nil, 100)
    end
    if #frep.kills > 0 then section(nodes, "REPUTATION FROM KILLS", "npc", frep.kills, "frepkills", nil, 100) end
    if scanning.running then
      -- Stays on Overview while the background read runs.
      detailRows(nodes, "VENDOR ITEMS", { string.format(ns.T("Reading vendor items for reputation rewards: %d of %d"),
        scanning.done, scanning.total) }, "fscan")
    end

  elseif kind == "set" then
    info.icon = SET_ICON
    local s = ns.Data:ItemSet(id)
    if s then
      local first = s.items[1] and ns.Data:Item(s.items[1])
      if first and first.icon then info.icon = first.icon end
      local have = 0
      local canCheck = ns.ItemFilters and ns.ItemFilters.HasTransmogApi and ns.ItemFilters.HasTransmogApi()
      local pieces = {}
      linkNodes(pieces, "item", s.items, "spieces", nil, 50)
      for _, n in ipairs(pieces) do
        -- 0.15.1: the slot first ("Chest"), then whether you have the look.
        local slot = n.link and ns.Data:ItemDetail(n.link.id).slot
        local bits = {}
        if slot then bits[#bits + 1] = slot end
        if n.link and canCheck then
          local st = ns.ItemFilters:Appearance(n.link.id)
          if st == "have" then
            have = have + 1
            bits[#bits + 1] = ns.Progress.GREEN .. ns.T("collected") .. "|r"
          elseif st == "missing" then
            bits[#bits + 1] = ns.Progress.GREY .. ns.T("not collected") .. "|r"
          end
        end
        if #bits > 0 then n.right = table.concat(bits, "  ") end
      end
      local ilvl = (s.itemLevel or 0) > 0 and s.itemLevel or nil
      info.line = "Item set  ·  " .. #s.items .. " pieces" .. (ilvl and ("  ·  item level " .. ilvl) or "")
        .. (canCheck and ("  ·  " .. have .. " collected") or "")
      if canCheck then info.you = have .. " / " .. #s.items .. " " .. ns.T("collected") end
      info.foot = ns.T("Item set") .. " " .. id .. (ilvl and ("  ·  " .. ns.T("item level") .. " " .. ilvl) or "")
      local rows = { "Pieces: " .. #s.items }
      if ilvl then rows[#rows + 1] = "Item level: " .. ilvl end
      if canCheck then rows[#rows + 1] = "Appearances collected: " .. have .. " of " .. #s.items end
      if not header then rows[#rows + 1] = "Set ID: " .. id end
      detailRows(nodes, "DETAILS", rows)
      group(nodes, "PIECES", "spieces", pieces, #s.items)
      -- 0.15.1: the bonuses, as the pieces' tooltip lists them.
      local bonus, ready = ns.Data:SetBonuses(id)
      local bkids = {}
      for _, l in ipairs(bonus) do bkids[#bkids + 1] = { label = l[1], color = l[2] or C.text } end
      if not ready then
        bkids[1] = { muted = true, label = ns.T("Loading the set bonuses...") }
        -- The piece is on its way: redraw the page once it is (a few tries).
        bonusTries[id] = (bonusTries[id] or 0) + 1
        if bonusTries[id] <= 5 then C_Timer.After(0.8, function() ns.RefreshPages() end) end
      end
      if #bkids > 0 then group(nodes, "SET BONUSES", "sbonus", bkids, #bonus) end
      -- Where each piece comes from: its best sources.
      local srcRows = {}
      for i, item in ipairs(s.items) do
        local src = ns.Data:ItemSources(item)
        local kids = {}
        linkNodes(kids, "npc", src.dropped, "ss" .. item, function(n) return src.dropChance[n] end, 5)
        linkNodes(kids, "object", src.objects, "so" .. item, function(o) return src.objectChance[o] end, 3)
        linkNodes(kids, "npc", src.sold, "sv" .. item, nil, 3)
        linkNodes(kids, "quest", src.reward, "sq" .. item, nil, 3)
        if #kids == 0 then kids[1] = { muted = true, label = "No source data" } end
        srcRows[#srcRows + 1] = { key = "ssrc:" .. item, label = ns.Data:Name("item", item), children = kids,
                                  count = #kids, startOpen = (i == 1), color = C.text }
      end
      group(nodes, "WHERE THE PIECES COME FROM", "ssources", srcRows, #s.items)
    else
      nodes[#nodes + 1] = { key = "e:none", muted = true, label = "No data for this item set" }
    end

  elseif kind == "spell" then
    -- 0.15.1: spells that are neither recipes nor class abilities (an item's
    -- spell: Healing Potion) open here. The pane headers show the spell's
    -- tooltip; the Inspector card has none, so the description is a section.
    local sid = tonumber(id) or 0
    info.name = ns.Data.SpellName(sid) or info.name
    info.icon = ns.Data.SpellIcon(sid) or info.icon
    info.line = ns.T("Spell") .. (ns.Data.SpellRank and ns.Data.SpellRank(sid) and ("  ·  " .. ns.Data.SpellRank(sid)) or "")
    info.foot = ns.T("Spell") .. " " .. sid
    if not header then
      local desc = ns.SpellDescription(sid)
      if desc then detailRows(nodes, "DESCRIPTION", textRows({}, desc), "spdesc") end
      detailRows(nodes, "DETAILS", { "Spell ID: " .. sid })
    end

  end

  return info, nodes
end

ns.Describe = describe

-- ---------------------------------------------------------------------------
-- ns.EntryActions(parent): Link in Chat and Waypoint for one entry, right
-- to left, the same on the Inspector and on every tab's pane.
-- bar:Set(kind, id) shows the bar for an entry (nil hides it); Waypoint is
-- dimmed when ForeverDB has no position for it.

local function actionTip(b, title, text, spots)
  GameTooltip:SetOwner(b, "ANCHOR_BOTTOMLEFT")
  GameTooltip:SetText(title)
  GameTooltip:AddLine(text, 1, 1, 1, true)
  if spots ~= nil then
    GameTooltip:AddLine(spots > 0 and (spots .. " " .. ns.T("spots")) or ns.T("No map positions"), 0.64, 0.60, 0.52)
  end
  GameTooltip:Show()
end

-- opts.nav: < and > (ns.Nav) left of the buttons, for the tabs' panes.
function ns.EntryActions(parent, opts)
  local bar = CreateFrame("Frame", nil, parent)
  local nav = opts and opts.nav
  bar:SetSize(116 + 92 + 6 + (nav and (28 + 28 + 4 + 10) or 0), 26)
  local function current() return bar.kind, bar.id end

  bar.link = ns.Button(bar, "Link in Chat", 116, 26, function()
    local k, i = current()
    if k then ns.Links.Insert(k, i, true) end
  end)
  bar.link:SetPoint("RIGHT", 0, 0)
  bar.link:HookScript("OnEnter", function(b)
    actionTip(b, "Link in chat", "Items, quests and recipes use the game's own link. NPCs, objects, zones, "
      .. "factions and sets are sent as text that players with Archivum can click. Shift-click any row "
      .. "with a chat box open to link it too.")
  end)
  bar.link:HookScript("OnLeave", ns.HideTooltip)

  -- (0.16: no Show on Map button: the map on the Overview page opens the
  -- map window when clicked.)
  bar.way = ns.Button(bar, "Waypoint", 92, 26, function()
    local k, i = current()
    if k then ns.MapPins:Waypoint(k, i) end
  end)
  bar.way:SetPoint("RIGHT", bar.link, "LEFT", -6, 0)
  bar.way:HookScript("OnEnter", function(b)
    actionTip(b, "Waypoint", "A waypoint on the spot nearest to you: TomTom's when it is installed, otherwise "
      .. "the game's own map pin and arrow.", bar.spots)
  end)
  bar.way:HookScript("OnLeave", ns.HideTooltip)

  if nav then
    bar.fwd = ns.Button(bar, ">", 28, 26, function() ns.Nav:Go(1) end)
    bar.fwd:SetPoint("RIGHT", bar.way, "LEFT", -10, 0)
    bar.back = ns.Button(bar, "<", 28, 26, function() ns.Nav:Go(-1) end)
    bar.back:SetPoint("RIGHT", bar.fwd, "LEFT", -4, 0)
    for _, b in ipairs({ bar.back, bar.fwd }) do
      b:HookScript("OnEnter", function(btn)
        actionTip(btn, ns.T(btn == bar.back and "Back" or "Forward"),
          ns.T("Steps through the entries you opened, on any tab, each on its own tab again."))
      end)
      b:HookScript("OnLeave", ns.HideTooltip)
    end
    ns.Nav.bars[bar] = true
  end

  local function enable(b, on)
    if b.SetEnabled then b:SetEnabled(on) end
    b:SetAlpha(on and 1 or 0.5)
  end

  function bar:Set(kind, id)
    self.kind, self.id = kind, id
    if not (kind and id) then return self:Hide() end
    self:Show()
    if nav then ns.Nav:Visit(kind, id) end
    self.link:SetShown(ns.Links.CanLink(kind))
    local spots = ns.MapPins:Count(kind, id)
    self.spots = spots
    -- Recipes have no place; the waypoint only for things with one.
    local placeable = kind ~= "spell" and kind ~= "faction" and kind ~= "set"
    self.way:SetShown(placeable)
    enable(self.way, spots > 0 and kind ~= "zone")
  end

  bar:Hide()
  return bar
end

-- ---------------------------------------------------------------------------
-- Hover cards: a short summary of an NPC, quest, object, zone, dungeon,
-- faction or item set, shown when the pointer rests on a row (ItemHoverOpts).
-- Kept light: nothing here builds a whole page.

local GOLD, GREY = { 1, 0.82, 0 }, { 0.64, 0.60, 0.52 }

local function cardLines(kind, id)
  local D = ns.Data
  local out = { lines = {} }
  local function title(t, c) out.title, out.color = t, c end
  local function line(t, c) out.lines[#out.lines + 1] = { t, c or { 1, 1, 1 } } end
  if kind == "npc" then
    local n = D:NpcSummary(id)
    if not n then return nil end
    title(n.name, GOLD)
    local r = D:Table("npc")
    r = r and (r[id] or r[tostring(id)])
    local sub = type(r) == "table" and r[2]
    if type(sub) == "string" and sub ~= "" then line("<" .. sub .. ">", GREY) end
    local lv = n.minLevel > 0 and ("Level " .. n.minLevel .. ((n.maxLevel > n.minLevel) and ("-" .. n.maxLevel) or "")) or nil
    local lvl = (table.concat({ lv or "", n.rank ~= "" and n.rank or "" }, "  "):gsub("^%s+", ""))
    if lvl ~= "" then line(lvl) end
    line(n.zoneName .. " (" .. n.mapName .. ")  ·  " .. n.faction, GREY)
    local drops = D:Relation("drop").byEntity[id]
    local starts = D:Relation("qg").byEntity[id]
    local bits = {}
    if drops and #drops > 0 then bits[#bits + 1] = #drops .. " drops" end
    if starts and #starts > 0 then bits[#bits + 1] = "starts " .. #starts .. " quests" end
    if #bits > 0 then line(table.concat(bits, "  ·  ")) end
  elseif kind == "quest" then
    local q = D:Quest(id)
    if not q then return nil end
    title(q.name, { 1, 1, 0 })
    line("Level " .. q.level .. "  ·  starts at " .. q.minLevel)
    line(q.zoneName .. " (" .. q.mapName .. ")", GREY)
    if q.giver and q.giver[1] then line("From " .. D:Name("npc", q.giver[1]), GREY) end
    local det = D:QuestDetail(id)
    local pay = {}
    if det.xp > 0 then pay[#pay + 1] = det.xp .. " xp" end
    local money = D.Money(det.money)
    if money then pay[#pay + 1] = money end
    local items = #det.fixed + #det.choice
    if items > 0 then pay[#pay + 1] = items .. " item" .. (items > 1 and "s" or "") end
    if #pay > 0 then line("Reward: " .. table.concat(pay, ", ")) end
    local st = ns.Progress.QuestState(id, q)
    if st == "done" then line(ns.T("Completed"), { 0.25, 0.75, 0.25 })
    elseif st == "active" then line(ns.T("In your quest log"), { 1, 0.82, 0 }) end
  elseif kind == "object" then
    local o = D:Object(id)
    if not o then return nil end
    title(o.name, GOLD)
    if o.zones[1] then line(o.zones[1].name .. " (" .. o.zones[1].map .. ")", GREY) end
    local bits = {}
    if #o.drops > 0 then bits[#bits + 1] = "contains " .. #o.drops .. " items" end
    if #o.starts + #o.ends > 0 then bits[#bits + 1] = (#o.starts + #o.ends) .. " quests" end
    if #bits > 0 then line(table.concat(bits, "  ·  ")) end
  elseif kind == "zone" then
    local z = D:Zone(id)
    if not z then return nil end
    title(z.name, GOLD)
    line(z.continent, GREY)
    local lo, hi = D:ZoneLevels(id)
    if lo then line(ns.T("Levels") .. " " .. lo .. (hi > lo and ("-" .. hi) or "")) end
    local c = D.zoneContents and D.zoneContents[id]
    if c then line(#c.quests .. " quests  ·  " .. #c.npcs .. " NPCs  ·  " .. #c.objects .. " objects") end
  elseif kind == "dungeon" then
    local d = id
    title(d.name, GOLD)
    line((d.raid and "Raid" or "Dungeon") .. (d.maxLevel > 0 and ("  ·  level " .. d.minLevel .. "-" .. d.maxLevel) or ""))
    if d.where then line(d.where, GREY) end
    if d.detail then line(#d.detail.bosses .. " bosses  ·  " .. #d.detail.quests .. " quests") end
  elseif kind == "faction" then
    title(D:Name("faction", id), GOLD)
    local standing = D.FactionStanding(id)
    if standing then line("You: " .. standing) end
    local list = D:FactionQuests()[id]
    if list then line(#list .. " quests give reputation", GREY) end
    local fr = D:FactionRewards().byFaction[id]
    if fr and #fr.items > 0 then line(#fr.items .. " " .. ns.T("reputation rewards") .. "  ·  " .. #fr.vendors .. " " .. ns.T("quartermasters"), GREY) end
  elseif kind == "set" then
    local s = D:ItemSet(id)
    if not s then return nil end
    title(s.name, GOLD)
    line(#s.items .. " pieces", GREY)
  else
    return nil
  end
  return out
end

-- The hover card's text without showing it: { title, color, lines = { { text, {r,g,b} } } }.
ns.EntryCard = cardLines

function ns.ShowEntryCard(owner, kind, id)
  local card = cardLines(kind, id)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if not card then return GameTooltip:Hide() end
  local c = card.color or GOLD
  GameTooltip:SetText(card.title or "", c[1], c[2], c[3])
  for _, l in ipairs(card.lines) do
    GameTooltip:AddLine(l[1], l[2][1], l[2][2], l[2][3], true)
  end
  if kind ~= "dungeon" then GameTooltip:AddLine("Click to open", GREY[1], GREY[2], GREY[3], true) end
  GameTooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Pages: an entry's sections split into tabs under its header. A section
-- (by its sec key) goes to the page that lists it; anything else, and every
-- non-section node, stays on Overview. The preview panes of the other tabs
-- still show all sections in one list.
local PAGES = {
  item = {
    { "overview", "Overview" },
    { "sources", "Sources", { drop = 1, farm = 1, objects = 1, containers = 1, sold = 1, icraft = 1 } },
    { "quests", "Quests", { istart = 1, reward = 1, related = 1 } },
    { "needed", "Needed for", { ineed = 1 } },
    { "usedin", "Used in", { iused = 1 } },
  },
  quest = {
    { "overview", "Overview" },
    { "people", "Start & Finish", { giver = 1, gobj = 1, gitem = 1, ender = 1, eobj = 1 } },
    { "chain", "Chain", { chain = 1 } },
    { "rewards", "Rewards", { pay = 1, fixed = 1, choice = 1, rewards = 1 , qcomplete = 1 } },
  },
  npc = {
    { "overview", "Overview" },
    { "quests", "Quests", { starts = 1, ends = 1 } },
    { "drops", "Drops", { drops = 1 } },
    { "sells", "Sells & teaches", { sells = 1, teaches = 1, cteaches = 1 } },
  },
  object = {
    { "overview", "Overview" },
    { "contains", "Contains", { contains = 1 } },
    { "quests", "Quests", { ostarts = 1, oends = 1 } },
  },
  zone = {
    { "overview", "Overview" },
    { "quests", "Quests", { zquests = 1 } },
    { "npcs", "NPCs", { zgivers = 1, zvendors = 1, ztrainers = 1, zrares = 1 } },
    { "objects", "Objects", { zgather = 1, zqobj = 1 } },
  },
  faction = {
    { "overview", "Overview" },
    { "quests", "Quests", { fquests = 1 } },
    { "rewards", "Rewards", { frewards = 1, fvendors = 1 } },
  },
  set = {
    { "overview", "Overview", { spieces = 1 } },
    { "sources", "Sources", { ssources = 1 } },
  },
  -- Dungeons tab pages (UI/Dungeons.lua).
  dungeon = {
    { "bosses", "Bosses", nil, true }, -- true: show the count on the first page too
    { "quests", "Quests", { dquests = 1 } },
  },
}
local MAX_PAGES = 5
local TREE_TOP = -164

local PREVIEW_ROWS = 3

local function splitPages(kind, nodes, bar)
  local defs = PAGES[kind] or { { "overview", "Overview" } }
  local pages, bySec = {}, {}
  for i, d in ipairs(defs) do
    pages[i] = { key = d[1], label = ns.T(d[2]), nodes = {}, count = 0 }
    for sec in pairs(d[3] or {}) do bySec[sec] = pages[i] end
  end
  for _, n in ipairs(nodes) do
    local sec = n.section and type(n.key) == "string" and n.key:match("^s:(.+)$")
    local page = (sec and bySec[sec]) or pages[1]
    page.nodes[#page.nodes + 1] = n
    if n.section then page.count = page.count + (tonumber(n.count) or 0) end
  end
  for i, p in ipairs(pages) do
    p.enabled = (i == 1) or p.count > 0
    p.text = (i == 1 and not defs[1][4]) and p.label or (p.label .. " (" .. p.count .. ")")
  end
  -- 0.12: Overview ends with a short preview of every other page: each of
  -- its sections with the first rows and a "See all" row that opens it.
  if bar and #pages > 1 and not defs[1][4] then
    local over = pages[1].nodes
    for i = 2, #pages do
      for _, n in ipairs(pages[i].nodes) do
        if n.section and n.children and (tonumber(n.count) or 0) > 0 then
          local kids = {}
          for j = 1, math.min(PREVIEW_ROWS, #n.children) do kids[j] = n.children[j] end
          if #n.children > PREVIEW_ROWS or (tonumber(n.count) or 0) > #kids then
            kids[#kids + 1] = { key = "pv:all:" .. tostring(n.key), label = ns.T("See all") .. " (" .. n.count .. ")  >",
                                color = C.gold, run = function() bar:ShowPage(i) end }
          end
          over[#over + 1] = { key = "pv:" .. tostring(n.key), label = n.label, children = kids, count = n.count,
                              startOpen = true, section = true, preview = true }
        end
      end
    end
  end
  return pages
end

-- ---------------------------------------------------------------------------
-- ns.PageBar(parent, tree): the page tabs over a TreeList, shared by the
-- Inspector and the detail panes of the other tabs. bar:ShowEntry(kind, nodes)
-- splits an entry's sections into pages (PAGES above) and shows the page last
-- used for that kind; one page only hides the tabs (bar shrinks to 1px, so a
-- tree anchored under it moves up). bar:Clear() empties it.
--
-- Tabs are PanelTopTabButtonTemplate, as along the window's top, on a thin
-- gold rule; flat buttons when the client lacks the template.

local barCount = 0

function ns.PageBar(parent, tree)
  barCount = barCount + 1
  local name = "ArchivumPages" .. barCount
  local bar = CreateFrame("Frame", name, parent)
  bar:SetHeight(36)
  bar.tree = tree
  bar.Tabs = {}
  for i = 1, MAX_PAGES do
    local b = ns.TryTemplate("Button", name .. "Tab" .. i, bar, "PanelTopTabButtonTemplate")
    if b then
      bar.templated = true
      b:SetID(i)
      b:SetText("")
      if i == 1 then
        b:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2, -2)
      else
        b:SetPoint("BOTTOMLEFT", bar.Tabs[i - 1], "BOTTOMRIGHT", 3, 0)
      end
    else
      b = ns.FlatButton(bar, "", 104, 24)
      b:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2 + (i - 1) * 108, 2)
    end
    b:HookScript("OnClick", function()
      local p = bar.pages and bar.pages[i]
      if not (p and p.enabled) then return end
      if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      bar:ShowPage(i)
    end)
    b:Hide()
    bar.Tabs[i] = b
  end
  bar.numTabs = 0
  -- 0.10.6: the page sits on a sheet the tabs stand on, so the sections no
  -- longer float under them. Framed around the tree (it follows the tree's
  -- anchors), in the pane's own style: a darker leaf of parchment with an
  -- ink rim on parchment panes, the game's inset on dark ones.
  local sheet = ns.PageSheet(parent, tree.ink)
  sheet:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", -4, 0)
  sheet:SetPoint("BOTTOMRIGHT", tree, "BOTTOMRIGHT", 4, -6)
  sheet:SetFrameLevel(math.max(0, parent:GetFrameLevel()))
  tree:SetFrameLevel(sheet:GetFrameLevel() + 2)
  bar:SetFrameLevel(sheet:GetFrameLevel() + 3) -- the active tab overlaps the rim
  sheet:Hide()
  bar.sheet = sheet

  -- 0.16: the entry's map, folding, on top of the Overview page
  -- (MapPins:MiniMap). It is the tree's header, so it scrolls with the page
  -- under the same scroll bar.
  local mini = tree.SetHeader and ns.MapPins and ns.MapPins.MiniMap
    and ns.MapPins:MiniMap(tree.headerClip, tree.ink)
  bar.mini = mini
  -- Shown on the first page (or the only one) when the entry has spots.
  function bar:UpdateMap()
    if not mini then return end
    local on = mini.has and (self.index == 1 or not self.pages or #self.pages <= 1) or false
    if not on then mini:Hide() end
    self.tree:SetHeader(on and mini or nil)
  end
  if mini then
    mini.onChange = function() if bar.kind then bar:UpdateMap() end end
  end

  local function tabsShown(on)
    bar:SetHeight(on and 36 or 1)
    sheet:Show()
    if not on then
      for _, b in ipairs(bar.Tabs) do b:Hide() end
      bar.numTabs = 0
    end
  end

  function bar:ShowPage(i)
    local p = self.pages and self.pages[i]
    if not p then
      self.tree:SetNodes({})
      self:UpdateMap()
      return
    end
    self.index = i
    self:UpdateMap()
    self.tree:SetEmpty(i == 1 and ns.T("Nothing else is known about this entry. The other pages may have more.")
      or ns.T("Nothing known for this page."))
    self.tree:SetNodes(p.nodes)
    self.tree:ScrollToTop()
    if self.templated and PanelTemplates_SetTab then
      pcall(PanelTemplates_SetTab, self, i)
    else
      for j, b in ipairs(self.Tabs) do
        if b.SetLit then b:SetLit(j == i) end
      end
    end
    if ns.db and self.kind then
      ns.db.inspPage = ns.db.inspPage or {}
      ns.db.inspPage[self.kind] = p.key
    end
  end

  -- id (0.16): the entry, for its map on the Overview page.
  function bar:ShowEntry(kind, nodes, id)
    self.kind = kind
    if mini then mini:SetEntry(kind, id) end
    local pages = splitPages(kind, nodes or {}, self)
    self.pages = pages
    if #pages <= 1 then
      self.index = 1
      self:UpdateMap()
      tabsShown(false)
      self.tree:SetEmpty(ns.T("Nothing is known about this entry yet."))
      self.tree:SetNodes(nodes or {})
      self.tree:ScrollToTop()
      return
    end
    tabsShown(true)
    for i = 1, MAX_PAGES do
      local b, p = self.Tabs[i], pages[i]
      if p then
        if b.SetLabel then b:SetLabel(p.text) else b:SetText(p.text) end
        if self.templated and PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 0) end
        b:Show()
        if self.templated then
          local fn = p.enabled and PanelTemplates_EnableTab or PanelTemplates_DisableTab
          if fn then pcall(fn, self, i) end
        end
        b:SetAlpha(p.enabled and 1 or 0.55)
      else
        b:Hide()
      end
    end
    self.numTabs = #pages
    -- 0.15.2: five tabs can run wider than a narrow pane: then they share
    -- its width evenly (the labels shorten).
    if self.templated and PanelTemplates_TabResize then
      local avail, total = self:GetWidth() or 0, 0
      for i = 1, #pages do total = total + (self.Tabs[i]:GetWidth() or 0) + 3 end
      if avail > 0 and total > avail then
        local each = math.floor((avail - 3 * #pages) / #pages)
        for i = 1, #pages do pcall(PanelTemplates_TabResize, self.Tabs[i], 0, each) end
      end
    end
    -- Stay on the page last used for this kind when this entry has it.
    local want = ns.db and ns.db.inspPage and ns.db.inspPage[kind]
    local pick = 1
    for i, p in ipairs(pages) do
      if p.key == want and p.enabled then pick = i end
    end
    self:ShowPage(pick)
  end

  function bar:Clear()
    self.pages, self.kind = nil, nil
    if mini then mini:SetEntry(nil) end
    self:UpdateMap()
    tabsShown(false)
    sheet:Hide()
    self.tree:SetNodes({})
  end

  tabsShown(false)
  sheet:Hide()
  return bar
end

function Insp:Render()
  if not self.tree then return end
  local e = self.history[self.pos]
  if not e then
    self.card:Hide()
    self.empty:Show()
    self.pageBar:Clear()
    self:ShowTooltipPanel(nil)
  else
    self.empty:Hide()
    self.card:Show()
    local info, nodes = describe(e.kind, e.id)
    self.cardIcon:SetTexture(info.icon)
    self.cardPortrait:Set(e.kind == "npc" and e.id or nil)
    self:ShowTooltipPanel(e.kind == "item" and e.id or nil)
    self.cardName:SetText(info.name)
    -- On parchment: gold becomes dark brown, quality colours darken.
    local col = (info.color == C.gold) and ns.INK.header or ns.Ink(info.color)
    self.cardName:SetTextColor(col[1], col[2], col[3])
    local note = ns.Data:ForeverNote(e.kind, e.id)
    if note then
      local c = ns.Ink(ns.Data.FOREVER_COLOR)
      note = string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), note)
      local line = info.line or ""
      self.cardLine:SetText(line ~= "" and (line .. "  ·  " .. note) or note)
    else
      self.cardLine:SetText(info.line)
    end
    self.pageBar:ShowEntry(e.kind, nodes, e.id)
    ns.Nav:Visit(e.kind, e.id)
  end
  self.actions:Set(e and e.kind, e and e.id)
  self.back:SetAlpha(self.pos > 1 and 1 or 0.4)
  self.forward:SetAlpha(self.pos < #self.history and 1 or 0.4)
  self:RefreshHistory()
  if ns.Preview then ns.Preview:Set("inspector", e and e.kind, e and e.id) end
end

-- open: the Link button opens a chat box; a Shift-click on the icon only
-- fills one that is already open.
function Insp:LinkCurrent(open)
  local e = self.history[self.pos]
  if e then ns.Links.Insert(e.kind, e.id, open) end
end

local TIP_W = 240

-- Shows the item's tooltip text beside its icon (items only), or hides it.
function Insp:ShowTooltipPanel(itemId)
  local tip = self.tip
  local right = itemId and (TIP_W + 28) or 20
  self.cardName:ClearAllPoints()
  self.cardName:SetPoint("TOPLEFT", self.cardIcon, "TOPRIGHT", 14, -2)
  self.cardName:SetPoint("RIGHT", self.card, "RIGHT", -right, 0)
  self.cardLine:ClearAllPoints()
  self.cardLine:SetPoint("TOPLEFT", self.cardName, "BOTTOMLEFT", 0, -6)
  self.cardLine:SetPoint("RIGHT", self.card, "RIGHT", -right, 0)
  self.tree:ClearAllPoints()
  self.tree:SetPoint("TOPLEFT", 16, TREE_TOP)
  self.tree:SetPoint("BOTTOMRIGHT", itemId and -(TIP_W + 28) or -16, 12)
  self.pageBar:SetPoint("RIGHT", self.card, "RIGHT", itemId and -(TIP_W + 28) or -16, 0)
  if not itemId then
    tip:Hide()
    return
  end
  local text, native = ns.ItemTooltipText(itemId)
  tip.text:SetText(text)
  tip:SetHeight(math.min(470, math.max(40, (tip.text:GetStringHeight() or 0) + 20)))
  tip:Show()
  if not native and not self.retried[itemId] then
    -- The client may not know the item yet; look again shortly.
    self.retried[itemId] = true
    C_Timer.After(0.8, function()
      local cur = Insp.history[Insp.pos]
      if cur and cur.kind == "item" and cur.id == itemId and Insp.tip:IsShown() then
        local t2 = ns.ItemTooltipText(itemId)
        Insp.tip.text:SetText(t2)
        Insp.tip:SetHeight(math.min(470, math.max(40, (Insp.tip.text:GetStringHeight() or 0) + 20)))
      end
    end)
  end
end

-- ---------------------------------------------------------------------------
-- Search everything (the box over the history list). While it holds text the
-- list shows matches grouped by kind; empty, it shows the history again.

local SEARCH_GROUPS = { zone = "Zones", dungeon = "Dungeons", item = "Items", quest = "Quests", npc = "NPCs", object = "Objects",
                        faction = "Factions", set = "Item sets" }

function Insp:SetSearch(text)
  self.searchText = text or ""
  self.searchToken = (self.searchToken or 0) + 1
  local token = self.searchToken
  local q = self.searchText:gsub("^%s+", ""):gsub("%s+$", "")
  if #q < 2 then
    self.searchNodes = nil
    self.head:SetText(ns.T(#q == 0 and "BROWSE" or "TYPE 2 OR MORE LETTERS"))
    self:RefreshHistory()
    return
  end
  if not ns.Data.searchIndex then
    self.head:SetText("PREPARING SEARCH...")
    self.searchNodes = {}
    self:RefreshHistory()
  end
  ns.Data:EnsureSearchIndex(function()
    if token ~= Insp.searchToken then return end
    Insp:ShowSearch(q)
  end)
end

-- /archivum search <text>: put the text in the box and search.
function Insp:SearchFor(text)
  ns.Window:Show("inspector")
  local box = self.searchBox and self.searchBox.edit
  if box then box:SetText(text or "") end
  self:SetSearch(text)
end

function Insp:ShowSearch(q)
  local hits, totals = ns.Data:Search(q, 40)
  local nodes, found = {}, 0
  for _, kind in ipairs(ns.Data.SEARCH_KINDS) do
    local list = hits and hits[kind] or {}
    local total = totals and totals[kind] or 0
    found = found + total
    if total > 0 then
      local kids = {}
      for _, e in ipairs(list) do
        local n = { key = "sr:" .. kind .. ":" .. (type(e.id) == "table" and (e.id.key or e.name) or e.id),
                    label = e.name, kind = kind, id = e.id }
        if kind == "dungeon" then
          n.icon = DUNGEON_ICON
          n.right = e.id.raid and ns.T("Raid") or ns.T("Dungeon")
          n.dungeon = e.id
          n.kind, n.id = nil, nil -- not an Inspector page: the journal opens it
        elseif kind == "item" then
          local item = ns.Data:Item(e.id)
          n.icon = item and item.icon
          n.color = item and ns.Quality[item.quality] or nil
        elseif kind == "quest" then
          n.icon = QUEST_ICON
        elseif ns.KIND_ICON[kind] then
          n.icon = ns.KIND_ICON[kind]
        end
        kids[#kids + 1] = n
      end
      if total > #list then
        kids[#kids + 1] = { key = "sr:more:" .. kind, muted = true,
                            label = "... and " .. (total - #list) .. " more, type more letters" }
      end
      nodes[#nodes + 1] = { key = "sr:" .. kind, label = SEARCH_GROUPS[kind], children = kids, count = total,
                            startOpen = true }
    end
  end
  self.head:SetText(found > 0 and ("SEARCH: " .. found .. " FOUND") or "NOTHING FOUND")
  self.searchNodes = nodes
  self:RefreshHistory()
  self.histTree:ScrollToTop()
end

function Insp:RefreshHistory()
  if not self.histTree then return end
  if self.searchNodes then
    self.histTree:SetNodes(self.searchNodes)
    return
  end
  local hist = {}
  for i = #self.history, 1, -1 do
    local e = self.history[i]
    hist[#hist + 1] = {
      key = "hist:" .. i,
      label = ns.Data:Name(e.kind, e.id),
      right = ns.T(KIND_LABEL[e.kind]),
      histIndex = i,
      kind = e.kind, id = e.id, -- Shift-click links it
      color = (i == self.pos) and C.gold or nil,
    }
  end
  if #hist == 0 then hist[1] = { muted = true, label = ns.T("Nothing inspected yet") } end
  if self.clearBtn then
    if #self.history > 0 then self.clearBtn:Enable() else self.clearBtn:Disable() end
  end
  -- Favorites first (starred anywhere, alphabetically; kept across sessions
  -- and Clear history), then what you inspected, newest first.
  local nodes = {}
  local pins = {}
  for i, p in ipairs(ns.db.pins or {}) do
    pins[#pins + 1] = { key = "pin:" .. i, label = ns.Data:Name(p.kind, p.id), right = ns.T(KIND_LABEL[p.kind] or p.kind),
                        kind = p.kind, id = p.id,
                        icon = p.kind == "item" and (ns.Data:Item(p.id) or {}).icon or ns.KIND_ICON[p.kind] }
  end
  if #pins > 0 then
    table.sort(pins, function(a, b) return a.label < b.label end)
    nodes[#nodes + 1] = { key = "br:pins", label = ns.T("Favorites"), children = pins, count = #pins, startOpen = true }
  end
  nodes[#nodes + 1] = { key = "br:hist", label = ns.T("Recently inspected"), children = hist,
                        count = #self.history, startOpen = true, keepOrder = true }
  self.histTree:SetNodes(nodes)
end

function Insp:Open(kind, id)
  if not id or not KIND_LABEL[kind] then return end
  local cur = self.history[self.pos]
  if not (cur and cur.kind == kind and cur.id == id) then
    -- Opening something new drops any "forward" entries, like a browser.
    for i = #self.history, self.pos + 1, -1 do self.history[i] = nil end
    self.history[#self.history + 1] = { kind = kind, id = id }
    if #self.history > 60 then table.remove(self.history, 1) end
    self.pos = #self.history
  end
  ns.Window:Show("inspector")
  self:Render()
end

-- The inspect shortcut: an entry opens on its own tab (an item on Items, a
-- quest on Quests, ...), unfolded and selected in the list. Anything without
-- a tab (objects), or that the data doesn't know, goes to the Inspector.
local TAB_FOR = {
  item = function(id) return ns.Data:Item(id) and ns.Items end,
  quest = function() return ns.Quests end,
  npc = function(id) return ns.Data:Table("npc") and ns.Data:Name("npc", id) and ns.Npcs end,
  zone = function(id) return ns.Data:Zone(id) and ns.ZonesTab end,
  faction = function() return ns.FactionsTab end,
  set = function(id) return ns.Data:ItemSet(id) and ns.SetsTab end,
  -- 0.12: recipe spells on Professions, dungeons (by key) on Dungeons.
  spell = function(id)
    if ns.Data:IsRecipeSpell(id) then return ns.Professions end
    return ns.Data:ClassSpells().ability[tonumber(id) or 0] and ns.Classes or nil
  end,
  dungeon = function() return ns.Dungeons end,
}

-- The tab (its module) that shows kind/id, or nil for the Inspector.
local function tabFor(kind, id)
  local pick = TAB_FOR[kind]
  local ok, tab = pcall(function() return pick and ns.Data:HasData() and pick(id) end)
  return ok and tab and tab.Select and tab or nil
end
ns.EntryTabFor = tabFor

function ns.OpenEntry(kind, id)
  if not id then return end
  local tab = tabFor(kind, id)
  if tab then
    local shown, res = pcall(tab.Select, tab, id)
    if shown and res then return end
  end
  Insp:Open(kind, id)
end

-- ---------------------------------------------------------------------------
-- 0.12 navigation history across the tabs: every entry a pane shows (its
-- actions bar is set) is a visit; the < and > buttons on the panes step
-- through them, each opening on its own tab again. Like a browser, a new
-- visit after stepping back drops the forward entries.
local Nav = { list = {}, pos = 0, bars = setmetatable({}, { __mode = "k" }) }
ns.Nav = Nav

function Nav:Update()
  for b in pairs(self.bars) do
    if b.back then
      b.back:SetAlpha(self.pos > 1 and 1 or 0.4)
      b.fwd:SetAlpha(self.pos < #self.list and 1 or 0.4)
    end
  end
end

function Nav:Visit(kind, id)
  if self.moving or not (kind and id) then return end
  local cur = self.list[self.pos]
  if cur and cur.kind == kind and cur.id == id then return end
  for i = #self.list, self.pos + 1, -1 do self.list[i] = nil end
  self.list[#self.list + 1] = { kind = kind, id = id }
  if #self.list > 60 then table.remove(self.list, 1) end
  self.pos = #self.list
  self:Update()
end

function Nav:Go(delta)
  local e = self.list[self.pos + delta]
  if not e then return end
  self.pos = self.pos + delta
  self.moving = true
  -- Pages that open later (an index still building) find this entry
  -- current, so they don't count as a new visit.
  local ok = pcall(ns.OpenEntry, e.kind, e.id)
  self.moving = false
  if not ok then self.pos = self.pos - delta end
  self:Update()
end

function Insp:ClearHistory()
  if #self.history == 0 then return end
  wipe(self.history)
  self.pos = 0
  self:Render()
end

function Insp:Go(delta)
  local p = self.pos + delta
  if p >= 1 and p <= #self.history then
    self.pos = p
    self:Render()
  end
end

function Insp:Build(content)
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local search = ns.SearchBox(left, 28, "Search everything", function(text)
    Insp.typeToken = (Insp.typeToken or 0) + 1
    local token = Insp.typeToken
    C_Timer.After(0.25, function()
      if token == Insp.typeToken then Insp:SetSearch(text) end
    end)
  end)
  search:SetPoint("TOPLEFT", 8, -8)
  search:SetPoint("TOPRIGHT", -8, -8)
  self.searchBox = search

  local head = left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  head:SetPoint("TOPLEFT", 14, -46)
  head:SetText(ns.T("BROWSE"))
  head:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  self.head = head

  -- Clear history: forgets every page inspected (back / forward too).
  local clear = ns.Button(left, "Clear history", 104, 20, function() Insp:ClearHistory() end)
  clear:SetPoint("RIGHT", left, "RIGHT", -10, 0)
  clear:SetPoint("TOP", left, "TOP", 0, -40)
  head:SetPoint("RIGHT", clear, "LEFT", -6, 0)
  head:SetJustifyH("LEFT")
  self.clearBtn = clear

  local hOn, hOff = ns.ItemHoverOpts()
  self.histTree = ns.TreeList(left, {
    open = {},
    stars = true,
    rowH = 28,
    onEnter = hOn,
    onLeave = hOff,
    onSelect = function(n)
      if n.histIndex then
        Insp.pos = n.histIndex
        Insp:Render()
      elseif n.dungeon then
        ns.Dungeons:Open(n.dungeon)
      elseif n.kind and n.id then
        Insp:Open(n.kind, n.id)
      end
    end,
  })
  self.histTree:SetPoint("TOPLEFT", 6, -66)
  self.histTree:SetPoint("BOTTOMRIGHT", -6, 80)

  local how = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  how:SetPoint("BOTTOMLEFT", 14, 14)
  how:SetPoint("RIGHT", -14, 0)
  how:SetJustifyH("LEFT")
  how:SetWordWrap(true)
  self.how = how

  -- 0.16: parchment, as on the other tabs (dark ink, MORPHEUS name).
  local right = ns.Page(content)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 0)

  local nav = CreateFrame("Frame", nil, right)
  nav:SetPoint("TOPLEFT", 0, 0)
  nav:SetPoint("TOPRIGHT", 0, 0)
  nav:SetHeight(44)
  self.back = ns.Button(nav, "<", 32, 28, function() Insp:Go(-1) end)
  self.back:SetPoint("LEFT", 14, 0)
  self.forward = ns.Button(nav, ">", 32, 28, function() Insp:Go(1) end)
  self.forward:SetPoint("LEFT", self.back, "RIGHT", 6, 0)
  -- Link in Chat, Waypoint (the same bar sits on every pane).
  self.actions = ns.EntryActions(nav)
  self.actions:SetPoint("RIGHT", -16, 0)

  self.empty = right:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  self.empty:SetPoint("CENTER")
  self.empty:SetJustifyH("CENTER")

  local card = CreateFrame("Frame", nil, right)
  card:SetPoint("TOPLEFT", 0, -44)
  card:SetPoint("TOPRIGHT", 0, -44)
  card:SetHeight(76)
  self.card = card
  local iconBtn = CreateFrame("Button", nil, card)
  iconBtn:SetSize(52, 52)
  iconBtn:SetPoint("TOPLEFT", 24, -8)
  iconBtn:SetScript("OnEnter", function(b)
    local e = Insp.history[Insp.pos]
    if e and e.kind == "item" then ns.ShowItemTooltip(b, e.id, "ANCHOR_RIGHT") end
  end)
  iconBtn:SetScript("OnLeave", ns.HideTooltip)
  iconBtn:SetScript("OnClick", function()
    if ns.Links.IsChatClick() then Insp:LinkCurrent() end
  end)
  self.cardIcon = iconBtn:CreateTexture(nil, "ARTWORK")
  self.cardIcon:SetAllPoints()
  -- NPCs show their portrait over the icon.
  self.cardPortrait = ns.NpcPortrait(iconBtn)
  self.cardPortrait:SetAllPoints()
  self.cardPortrait:Set(nil)
  self.cardName = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  self.cardName:SetPoint("TOPLEFT", self.cardIcon, "TOPRIGHT", 14, -2)
  self.cardName:SetPoint("RIGHT", -20, 0)
  self.cardName:SetJustifyH("LEFT")
  self.cardLine = card:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  self.cardLine:SetPoint("TOPLEFT", self.cardName, "BOTTOMLEFT", 0, -6)
  self.cardLine:SetPoint("RIGHT", -20, 0)
  self.cardLine:SetJustifyH("LEFT")
  self.cardLine:SetWordWrap(false)
  self.cardName:SetFont(ns.MORPHEUS, 20, "")
  for _, fs in ipairs({ self.cardName, self.cardLine, self.empty }) do fs:SetShadowOffset(0, 0) end
  self.cardLine:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
  self.empty:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])

  local tip = ns.TooltipPanel(right)
  tip:SetWidth(TIP_W)
  tip:SetPoint("TOPRIGHT", right, "TOPRIGHT", -16, -52)
  tip.text = tip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tip.text:SetPoint("TOPLEFT", 10, -10)
  tip.text:SetWidth(TIP_W - 20)
  tip.text:SetJustifyH("LEFT")
  tip.text:SetWordWrap(true)
  tip:Hide()
  self.tip = tip

  local onEnter, onLeave = ns.ItemHoverOpts()
  self.tree = ns.TreeList(right, {
    ink = true,
    open = ns.db.sections,
    onEnter = onEnter,
    onLeave = onLeave,
    onSelect = function(n)
      if n.link then Insp:Open(n.link.kind, n.link.id) end
    end,
  })
  self.tree:SetPoint("TOPLEFT", 16, TREE_TOP)
  self.tree:SetPoint("BOTTOMRIGHT", -16, 12)

  -- Page tabs under the header (the tree keeps its place; every Inspector
  -- kind has several pages).
  self.pageBar = ns.PageBar(right, self.tree)
  self.pageBar:SetPoint("TOPLEFT", right, "TOPLEFT", 16, -124)
  self.pageBar:SetPoint("RIGHT", card, "RIGHT", -16, 0)

  card:Hide()

  if ns.OnPageTheme then
    ns.OnPageTheme(function()
      if Insp.cardLine then Insp.cardLine:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3]) end
      if Insp.empty then Insp.empty:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3]) end
      if Insp.card and Insp.card:IsShown() then Insp:Render() end
    end)
  end

  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      local m = ns.InspectText()
      Insp.how:SetText(m .. " on an item, a quest, a unit frame, "
        .. "or an NPC or object in the world opens it here. Change it in the Options tab.\n"
        .. "Shift-click an entry to link it in chat.")
      Insp.empty:SetText("Nothing inspected yet.\n\nUse " .. m .. " on an item, quest,\n"
        .. "unit frame, or an NPC or object in the world to open it here.")
      Insp:Render()
    end,
  }
end

ns.Window:RegisterTab("inspector", "Inspector", function(content)
  return Insp:Build(content)
end)
