local ADDON, ns = ...

-- What this character has done or can do, for the pages:
--   quests   completed (C_QuestLog.IsQuestFlaggedCompleted)
--   recipes  already known, learnable now, needs more skill, or a profession
--            you don't have (IsPlayerSpell, the profession skill ranks)
--   gear     usable by your class (the Items Filters rule: armour and weapon
--            proficiency plus the game's own check)
--
-- Everything here is read when a page draws, never at login. Skill ranks are
-- cached until the game says they changed.

local P = {}
ns.Progress = P

local GREEN, RED, YELLOW, GREY = "|cff40c040", "|cffff4040", "|cffffd100", "|cff9d9d9d"
P.GREEN, P.RED, P.YELLOW, P.GREY = GREEN, RED, YELLOW, GREY

function P.QuestDone(id)
  if not id then return false end
  local f = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or _G.IsQuestFlaggedCompleted
  if not f then return false end
  local ok, done = pcall(f, id)
  return ok and done and true or false
end

function P.SpellKnown(id)
  if not id then return false end
  if IsPlayerSpell then
    local ok, v = pcall(IsPlayerSpell, id)
    if ok and v then return true end
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, v = pcall(C_SpellBook.IsSpellKnown, id)
    if ok and v then return true end
  end
  if IsSpellKnown then
    local ok, v = pcall(IsSpellKnown, id)
    if ok and v then return true end
  end
  return false
end

-- { [skillLineId] = rank } for this character's professions.
local skillCache

local function readSkills()
  local out = {}
  -- Retail: GetProfessions -> GetProfessionInfo(index).
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, e, f = pcall(GetProfessions)
    if ok then
      for _, index in ipairs({ a, b, c, d, e, f }) do
        if index then
          local okI, _, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, index)
          if okI and type(skillLine) == "number" and type(rank) == "number" then out[skillLine] = rank end
        end
      end
    end
  end
  -- Classic-style skill list, by name against Data.SKILLS.
  if next(out) == nil and GetNumSkillLines and GetSkillLineInfo then
    local byName = {}
    for id, name in pairs(ns.Data.SKILLS) do byName[name:lower()] = id end
    local okN, n = pcall(GetNumSkillLines)
    for i = 1, (okN and n or 0) do
      local okS, name, header, _, rank = pcall(GetSkillLineInfo, i)
      if okS and not header and type(name) == "string" and byName[name:lower()] then out[byName[name:lower()]] = rank end
    end
  end
  return out
end

function P.Skills()
  if not skillCache then skillCache = readSkills() end
  return skillCache
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_LIST_UPDATE", "LEARNED_SPELL_IN_TAB", "PLAYER_LOGIN" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function() skillCache = nil end)

-- Skill-up colour of a recipe for a skill rank, from its yellow and grey
-- thresholds (green is half way): "orange", "yellow", "green" or "grey".
P.COLOR = { orange = "|cffff8040", yellow = "|cffffff00", green = "|cff40c040", grey = "|cff9d9d9d" }
P.COLOR_NAME = { orange = "Orange", yellow = "Yellow", green = "Green", grey = "Grey" }

function P.SkillColor(rank, yellowAt, greyAt)
  if not rank or not yellowAt or yellowAt <= 0 then return nil end
  greyAt = (greyAt and greyAt > yellowAt) and greyAt or yellowAt
  local greenAt = math.floor((yellowAt + greyAt) / 2)
  if rank < yellowAt then return "orange" end
  if rank < greenAt then return "yellow" end
  if rank < greyAt then return "green" end
  return "grey"
end

-- The colour for this character: colour, your rank; nil without the profession.
function P.RecipeColor(skillId, yellowAt, greyAt)
  local have = skillId and P.Skills()[skillId]
  if not have then return nil end
  return P.SkillColor(have, yellowAt, greyAt), have
end

-- Recipe status: text (coloured), state ("known", "orange" ... "grey", "none").
-- spell = the recipe's spell; skillId with its yellow / grey thresholds.
function P.Recipe(spell, skillId, yellowAt, greyAt)
  local skillName = ns.Data.SKILLS[skillId or 0]
  local known = spell and P.SpellKnown(spell)
  if not skillName then
    if known then return GREEN .. "You know this recipe|r", "known" end
    return nil
  end
  local have = P.Skills()[skillId]
  if not have then
    return (known and (GREEN .. "You know this recipe|r") or (GREY .. "You don't have " .. skillName .. "|r")),
      known and "known" or "none"
  end
  local color = P.SkillColor(have, yellowAt, greyAt)
  local skill = color and (P.COLOR[color] .. P.COLOR_NAME[color] .. " for you|r") or nil
  local text = (known and (GREEN .. "You know this recipe|r") or (YELLOW .. "Not learned yet|r"))
    .. (skill and ("  ·  " .. skill) or "") .. "  (" .. skillName .. " " .. have .. ")"
  return text, known and "known" or (color or "learn")
end

-- Equippable gear only: nil for other items, else true / false.
function P.ItemUsable(id)
  local it = ns.Data:Item(id)
  if not it or (it.classId ~= 2 and it.classId ~= 4) then return nil end
  if not ns.ItemFilters or not ns.ItemFilters.Usable then return nil end
  local ok, v = pcall(ns.ItemFilters.Usable, ns.ItemFilters, it)
  if not ok then return nil end
  return v and true or false
end

-- The bits an item page adds to its header line, or nil.
function P.ItemLine(id)
  local it = ns.Data:Item(id)
  if not it then return nil end
  if it.classId == 9 then
    local spell = ns.Data:TaughtSpell(id)
    local rec
    for _, r in ipairs(ns.Data:RecipeSpells()[it.skillId] or {}) do
      if r.id == spell then rec = r break end
    end
    return (P.Recipe(spell, it.skillId, rec and rec.yellowAt or it.skillRank, rec and rec.greyAt))
  end
  local use = P.ItemUsable(id)
  if use == false then return RED .. "Your class can't use this|r" end
  if use == true and it.level > 0 and UnitLevel and UnitLevel("player") < it.level then
    return RED .. "You're below level " .. it.level .. "|r"
  end
  local ckind, collected = P.ItemCollected(id)
  if ckind ~= nil then
    return collected and (GREEN .. ns.T("Collected") .. "|r") or (GREY .. ns.T("Not collected") .. "|r")
  end
  return nil
end

-- Returns kind ("mount"|"pet"|"toy"), collected (boolean) for collectible items, else nil.
function P.ItemCollected(id)
  if not id then return nil end
  local MJ = _G.C_MountJournal
  if MJ and MJ.GetMountFromItem and MJ.GetMountInfoByID then
    local ok, mid = pcall(MJ.GetMountFromItem, id)
    if ok and type(mid) == "number" and mid > 0 then
      local r = { pcall(MJ.GetMountInfoByID, mid) }
      if r[1] and r[2] then return "mount", r[12] and true or false end
    end
  end
  local PJ = _G.C_PetJournal
  local pet = ns.Data and ns.Data.PetInfo and ns.Data:PetInfo(id)
  local species = pet and pet.species
  if not species and PJ and PJ.GetPetInfoByItemID then
    local r = { pcall(PJ.GetPetInfoByItemID, id) }
    if r[1] and r[2] then species = tonumber(r[14]) or tonumber(r[13]) end
  end
  if species and PJ and PJ.GetNumCollectedInfo then
    local ok, num = pcall(PJ.GetNumCollectedInfo, species)
    if ok and type(num) == "number" then return "pet", num > 0 end
  end
  local isToy = (ns.Data and ns.Data.IsToy and ns.Data:IsToy(id))
  if not isToy and _G.C_ToyBox and _G.C_ToyBox.GetToyInfo then
    local ok, itemId = pcall(_G.C_ToyBox.GetToyInfo, id)
    if ok and itemId then isToy = true end
  end
  if isToy and _G.PlayerHasToy then
    local ok, has = pcall(_G.PlayerHasToy, id)
    if ok then return "toy", has and true or false end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- 0.13 reputation: your standing with a faction, as the character pane's
-- bar draws it. RepInfo(id) -> { reaction 1-8, label, value, max, frac,
-- exalted } or nil (the character has not met the faction).

-- The game's bar colours by standing (hated red .. exalted green).
local STANDING_FALLBACK = {
  { 0.80, 0.13, 0.13 }, { 0.80, 0.25, 0.00 }, { 0.75, 0.27, 0.00 }, { 0.90, 0.70, 0.00 },
  { 0.00, 0.60, 0.10 }, { 0.00, 0.65, 0.20 }, { 0.00, 0.70, 0.35 }, { 0.00, 0.75, 0.45 },
}
function P.StandingColor(reaction)
  local c = type(_G.FACTION_BAR_COLORS) == "table" and _G.FACTION_BAR_COLORS[reaction]
  if type(c) == "table" and c.r then return { c.r, c.g, c.b } end
  return STANDING_FALLBACK[reaction] or STANDING_FALLBACK[4]
end

function P.Hex(c)
  return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5))
end

function P.RepInfo(id)
  local label, d = ns.Data.FactionStanding(id)
  if not (label and type(d) == "table") then return nil end
  local reaction = tonumber(d.reaction) or 4
  local cur, lo, hi = tonumber(d.currentStanding), tonumber(d.currentReactionThreshold), tonumber(d.nextReactionThreshold)
  local value, max, frac = 0, 0, 1
  if cur and lo and hi and hi > lo then
    value, max = cur - lo, hi - lo
    frac = math.max(0, math.min(1, value / max))
  end
  local exalted = reaction >= 8 or not (hi and lo and hi > lo)
  return { reaction = reaction, label = label, value = value, max = max, frac = exalted and 1 or frac, exalted = exalted }
end

-- ---------------------------------------------------------------------------
-- 0.13 quest state for this character:
--   "done"       completed
--   "active"     in the quest log
--   "locked"     its previous quest isn't done
--   "available"  you can pick it up (level)
--   "high"       starts above your level
function P.QuestActive(id)
  if not id then return false end
  if C_QuestLog and C_QuestLog.IsOnQuest then
    local ok, v = pcall(C_QuestLog.IsOnQuest, id)
    if ok then return v and true or false end
  end
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local ok, v = pcall(C_QuestLog.GetLogIndexForQuestID, id)
    return ok and v ~= nil and v > 0
  end
  return false
end

function P.QuestState(id, q)
  if P.QuestDone(id) then return "done" end
  if P.QuestActive(id) then return "active" end
  q = q or ns.Data:Quest(id)
  if q and q.prev and not P.QuestDone(q.prev) then return "locked" end
  local lvl = UnitLevel and UnitLevel("player") or 1
  if q and (q.minLevel or 0) > lvl then return "high" end
  return "available"
end

local STATE_TEXT = {
  done = { GREEN, "Completed" }, active = { YELLOW, "In your quest log" }, locked = { GREY, "Needs the quest before it" },
  available = { "|cff71d5ff", "Available" }, high = { RED, "Above your level" },
}
local STATE_SHORT = {
  done = { GREEN, "Done" }, active = { YELLOW, "Active" }, locked = { GREY, "Locked" }, high = { RED, "High" },
}
local function say(t) return t and (t[1] .. ns.T(t[2]) .. "|r") or nil end
function P.QuestStateText(state) return say(STATE_TEXT[state]) end
function P.QuestStateShort(state) return say(STATE_SHORT[state]) end
