local ADDON, ns = ...
local C = ns.C

-- Items tab filters: level (or my level only), uncollected appearances,
-- usable by my class, and rarity. Saved in ArchivumDB.itemFilters.
local F = { tm = {}, use = {} }
ns.ItemFilters = F

local MAX_LEVEL = 60
local QUALITIES = { 0, 1, 2, 3, 4, 5 }
local QUALITY_NAMES = { [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }

local CLASS_WEAPON, CLASS_ARMOR = 2, 4

function F:Get()
  local db = ns.db
  if type(db.itemFilters) ~= "table" then db.itemFilters = {} end
  local s = db.itemFilters
  if s.minLevel == nil then s.minLevel = 0 end
  if s.maxLevel == nil then s.maxLevel = MAX_LEVEL end
  if type(s.quality) ~= "table" then s.quality = {} end
  for _, q in ipairs(QUALITIES) do
    if s.quality[q] == nil then s.quality[q] = true end
  end
  if s.bind == nil then s.bind = "all" end
  return s
end

-- Number of filters that hide something (shown on the button).
function F:ActiveCount()
  local s = self:Get()
  local n = 0
  if s.myLevel or s.minLevel > 0 or s.maxLevel < MAX_LEVEL then n = n + 1 end
  if s.uncollected then n = n + 1 end
  if s.collectible then n = n + 1 end
  if s.usable then n = n + 1 end
  if s.bind ~= "all" then n = n + 1 end
  for _, q in ipairs(QUALITIES) do
    if not s.quality[q] then n = n + 1 break end
  end
  return n
end

function F:Reset()
  ns.db.itemFilters = nil
  self:Get()
end

-- ---------------------------------------------------------------------------
-- Transmog: "none" (no appearance, e.g. a potion), "have" or "missing".

function F.HasTransmogApi()
  return C_TransmogCollection ~= nil and C_TransmogCollection.GetItemInfo ~= nil
end

local function appearanceState(id)
  local T = C_TransmogCollection
  local ok, _, sourceId = pcall(T.GetItemInfo, id)
  if not ok or not sourceId then return "none" end
  if T.GetAppearanceInfoBySource then
    local ok2, info = pcall(T.GetAppearanceInfoBySource, sourceId)
    if ok2 and type(info) == "table" and info.appearanceIsCollected ~= nil then
      return info.appearanceIsCollected and "have" or "missing"
    end
  end
  if T.PlayerHasTransmogItemModifiedAppearance then
    local ok3, has = pcall(T.PlayerHasTransmogItemModifiedAppearance, sourceId)
    if ok3 then return has and "have" or "missing" end
  end
  if T.PlayerHasTransmog then
    local ok4, has = pcall(T.PlayerHasTransmog, id)
    if ok4 then return has and "have" or "missing" end
  end
  return "none"
end

function F:Appearance(id)
  local v = self.tm[id]
  if v == nil then
    v = appearanceState(id)
    self.tm[id] = v
  end
  return v
end

-- ---------------------------------------------------------------------------
-- Usable: armor and weapon types the player's class can learn (classic rules),
-- plus the game's own check for class-only items such as grimoires.

local A_CLOTH, A_LEATHER, A_MAIL, A_PLATE, A_SHIELD, A_LIBRAM, A_IDOL, A_TOTEM = 1, 2, 3, 4, 6, 7, 8, 9
local W_AXE1, W_AXE2, W_BOW, W_GUN, W_MACE1, W_MACE2, W_POLE, W_SWORD1, W_SWORD2 = 0, 1, 2, 3, 4, 5, 6, 7, 8
local W_STAFF, W_FIST, W_DAGGER, W_THROWN, W_XBOW, W_WAND = 10, 13, 15, 16, 18, 19

local function set(list)
  local t = {}
  for _, v in ipairs(list) do t[v] = true end
  return t
end

-- Keyed by classId (UnitClass third return).
local PROFICIENCY = {
  [1] = { -- Warrior
    armor = set({ A_CLOTH, A_LEATHER, A_MAIL, A_PLATE, A_SHIELD }),
    weapon = set({ W_AXE1, W_AXE2, W_BOW, W_GUN, W_MACE1, W_MACE2, W_POLE, W_SWORD1, W_SWORD2, W_STAFF,
                   W_FIST, W_DAGGER, W_THROWN, W_XBOW }) },
  [2] = { -- Paladin
    armor = set({ A_CLOTH, A_LEATHER, A_MAIL, A_PLATE, A_SHIELD, A_LIBRAM }),
    weapon = set({ W_AXE1, W_AXE2, W_MACE1, W_MACE2, W_POLE, W_SWORD1, W_SWORD2 }) },
  [3] = { -- Hunter
    armor = set({ A_CLOTH, A_LEATHER, A_MAIL }),
    weapon = set({ W_AXE1, W_AXE2, W_BOW, W_GUN, W_POLE, W_SWORD1, W_SWORD2, W_STAFF, W_FIST, W_DAGGER,
                   W_THROWN, W_XBOW }) },
  [4] = { -- Rogue
    armor = set({ A_CLOTH, A_LEATHER }),
    weapon = set({ W_BOW, W_GUN, W_MACE1, W_SWORD1, W_FIST, W_DAGGER, W_THROWN, W_XBOW }) },
  [5] = { -- Priest
    armor = set({ A_CLOTH }),
    weapon = set({ W_MACE1, W_STAFF, W_DAGGER, W_WAND }) },
  [7] = { -- Shaman
    armor = set({ A_CLOTH, A_LEATHER, A_MAIL, A_SHIELD, A_TOTEM }),
    weapon = set({ W_AXE1, W_AXE2, W_MACE1, W_MACE2, W_STAFF, W_FIST, W_DAGGER }) },
  [8] = { -- Mage
    armor = set({ A_CLOTH }),
    weapon = set({ W_SWORD1, W_STAFF, W_DAGGER, W_WAND }) },
  [9] = { -- Warlock
    armor = set({ A_CLOTH }),
    weapon = set({ W_SWORD1, W_STAFF, W_DAGGER, W_WAND }) },
  [11] = { -- Druid
    armor = set({ A_CLOTH, A_LEATHER, A_IDOL }),
    weapon = set({ W_MACE1, W_MACE2, W_STAFF, W_FIST, W_DAGGER }) },
}
-- Subclasses every class can use: misc armor (rings, trinkets), misc weapons, fishing poles.
local ANY_ARMOR = set({ 0 })
local ANY_WEAPON = set({ 14, 20 })

local function proficient(it)
  local _, _, classId = UnitClass("player")
  local p = PROFICIENCY[classId or 0]
  if not p then return true end
  local sub = it.subclassId
  if sub == nil then return true end
  if it.classId == CLASS_ARMOR then return ANY_ARMOR[sub] or p.armor[sub] or false end
  if it.classId == CLASS_WEAPON then return ANY_WEAPON[sub] or p.weapon[sub] or false end
  return true
end

-- The game's own check, or nil when it can't answer yet: CanUseItem says
-- false for an item the client hasn't loaded, which is not a real "no".
local function gameSaysUsable(id)
  if C_Item and C_Item.IsItemDataCachedByID then
    local okC, cached = pcall(C_Item.IsItemDataCachedByID, id)
    if okC and cached == false then
      if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
      return nil
    end
  end
  if C_PlayerInfo and C_PlayerInfo.CanUseItem then
    local ok, v = pcall(C_PlayerInfo.CanUseItem, id)
    if ok and v ~= nil then return v and true or false end
  end
  return true
end

function F:Usable(it)
  local v = self.use[it.id]
  if v == nil then
    if not proficient(it) then
      v = false
    else
      local game = gameSaysUsable(it.id)
      if game == nil then return true end -- not loaded yet: ask again next time
      v = game
    end
    self.use[it.id] = v
  end
  return v
end

-- ---------------------------------------------------------------------------

F.bind = {}
local BIND_MAP = { [1] = "bop", [2] = "boe", [4] = "quest" }
local BIND_CHOICES = { { "all", "All" }, { "boe", "BoE" }, { "bop", "BoP" }, { "quest", "Quest" } }

function F:BindType(id)
  local cached = self.bind[id]
  if cached ~= nil then return cached ~= false and cached or nil end
  if ns.ItemCached and not ns.ItemCached(id) then
    if ns.RequestItem then ns.RequestItem(id) end
    return nil
  end
  local _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = GetItemInfo(id)
  local k = bindType and BIND_MAP[bindType] or false
  self.bind[id] = k
  return k or nil
end

function F:Pass(it)
  local s = self:Get()
  if s.quality[it.quality or 1] == false then return false end
  local lv = it.level or 0
  if s.myLevel then
    if lv ~= (UnitLevel("player") or 0) then return false end
  else
    local lo, hi = s.minLevel, s.maxLevel
    if lo > hi then lo, hi = hi, lo end
    if lv < lo or lv > hi then return false end
  end
  if s.usable and not self:Usable(it) then return false end
  if s.uncollected and self.HasTransmogApi() and self:Appearance(it.id) ~= "missing" then return false end
  if s.collectible then
    local fn = ns.Progress and ns.Progress.ItemCollected
    local ck, have
    if fn then ck, have = fn(it.id) end
    if not ck or have then return false end
  end
  if s.bind ~= "all" and self:BindType(it.id) ~= s.bind then return false end
  return true
end

-- Drop cached answers when the player changes.
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "TRANSMOG_COLLECTION_UPDATED",
                     "TRANSMOG_COLLECTION_SOURCE_ADDED", "TRANSMOG_COLLECTION_SOURCE_REMOVED",
                     "NEW_MOUNT_ADDED", "NEW_TOY_ADDED", "PET_JOURNAL_LIST_UPDATE" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
  if event:find("^TRANSMOG") then F.tm = {} else F.use = {} end
  if F.onChange and F:ActiveCount() > 0 and F.popup and F.popup:GetParent():IsVisible() then
    F.pending = true
    C_Timer.After(0.5, function()
      if F.pending then
        F.pending = false
        F.onChange()
      end
    end)
  end
end)

-- ---------------------------------------------------------------------------
-- UI: the Filters button and its popup. onChange() rebuilds the list.

local function setEnabled(frame, on)
  frame:SetAlpha(on and 1 or 0.4)
  frame:EnableMouse(on)
  -- A Blizzard check box row keeps its own clickable box inside.
  if frame.box then
    if on then frame.box:Enable() else frame.box:Disable() end
  end
end

local function levelBox(parent, value, onCommit)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(40, 22)
  local eb = ns.InputBox(p)
  eb:SetPoint("TOPLEFT", 6, 0)
  eb:SetPoint("BOTTOMRIGHT", 0, 0)
  eb:SetNumeric(true)
  eb:SetMaxLetters(2)
  eb:SetJustifyH("CENTER")
  eb:SetText(tostring(value))
  local function commit(self)
    local v = tonumber(self:GetText()) or 0
    if v > MAX_LEVEL then v = MAX_LEVEL end
    self:SetText(tostring(v))
    onCommit(v)
  end
  eb:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    p.token = (p.token or 0) + 1
    local token = p.token
    C_Timer.After(0.4, function()
      if token == p.token then commit(self) end
    end)
  end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", commit)
  p.edit = eb
  function p:SetEnabled(on)
    setEnabled(self, on)
    if on then eb:Enable() else eb:ClearFocus(); eb:Disable() end
  end
  return p
end

local function header(parent, text, anchor, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  fs:SetText(text)
  fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  return fs
end

-- Builds the button inside `parent` (the list panel) and returns it.
function F:CreateButton(parent, onChange)
  local me = self
  self.onChange = onChange
  local s = self:Get()

  local btn = ns.Button(parent, "Filters", 96, 24)
  local popup = ns.DialogPanel(parent)
  self.popup, self.button = popup, btn
  popup:SetSize(252, 444)
  -- 0.16: drops down from under its button, always in the same place.
  popup:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
  popup:SetFrameStrata("DIALOG")
  popup:EnableMouse(true)
  popup:Hide()

  local function changed()
    me:PaintButton()
    onChange()
  end

  btn:SetScript("OnClick", function()
    popup:SetShown(not popup:IsShown())
    me:PaintButton()
  end)

  local top = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  top:SetPoint("TOPLEFT", 18, -16)
  top:SetText("Filters")
  top:SetTextColor(C.gold[1], C.gold[2], C.gold[3])

  local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
  close:SetSize(24, 24)
  close:SetPoint("TOPRIGHT", -6, -6)
  close:SetScript("OnClick", function()
    popup:Hide()
    me:PaintButton()
  end)

  -- Level
  local lvHead = header(popup, "LEVEL", top, -14)
  local lo, hi
  local myLv = ns.Checkbox(popup, "My level only", s.myLevel, function(on)
    s.myLevel = on
    lo:SetEnabled(not on)
    hi:SetEnabled(not on)
    changed()
  end)
  myLv:SetPoint("TOPLEFT", lvHead, "BOTTOMLEFT", 0, -4)

  local range = CreateFrame("Frame", nil, popup)
  range:SetSize(200, 22)
  range:SetPoint("TOPLEFT", myLv, "BOTTOMLEFT", 0, -4)
  local rl = range:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  rl:SetPoint("LEFT", 0, 0)
  rl:SetText("Required level")
  rl:SetTextColor(C.text[1], C.text[2], C.text[3])
  lo = levelBox(range, s.minLevel, function(v)
    if v ~= s.minLevel then s.minLevel = v; changed() end
  end)
  lo:SetPoint("LEFT", rl, "RIGHT", 10, 0)
  local dash = range:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dash:SetPoint("LEFT", lo, "RIGHT", 6, 0)
  dash:SetText("to")
  dash:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
  hi = levelBox(range, s.maxLevel, function(v)
    if v ~= s.maxLevel then s.maxLevel = v; changed() end
  end)
  hi:SetPoint("LEFT", dash, "RIGHT", 6, 0)
  lo:SetEnabled(not s.myLevel)
  hi:SetEnabled(not s.myLevel)

  -- Collection and use
  local colHead = header(popup, "SHOW", range, -12)
  local hasTm = self.HasTransmogApi()
  local unc = ns.Checkbox(popup, hasTm and "Uncollected appearances" or "Uncollected (no transmog API)",
    s.uncollected, function(on)
      s.uncollected = on
      changed()
    end)
  unc:SetWidth(220)
  unc:SetPoint("TOPLEFT", colHead, "BOTTOMLEFT", 0, -4)
  if not hasTm then setEnabled(unc, false) end
  unc:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Uncollected appearances")
    GameTooltip:AddLine("Only items whose look you have not collected yet. Items with no appearance (potions, reagents, recipes) are hidden.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  unc:SetScript("OnLeave", ns.HideTooltip)

  local colCb = ns.Checkbox(popup, "Uncollected mounts, pets & toys", s.collectible, function(on)
    s.collectible = on
    changed()
  end)
  colCb:SetWidth(220)
  colCb:SetPoint("TOPLEFT", unc, "BOTTOMLEFT", 0, -2)

  local use = ns.Checkbox(popup, "Usable by my class", s.usable, function(on)
    s.usable = on
    changed()
  end)
  use:SetWidth(220)
  use:SetPoint("TOPLEFT", colCb, "BOTTOMLEFT", 0, -2)

  -- Rarity: check boxes named in the quality's colour, as in the Auction
  -- House filter list; two per row.
  local rarHead = header(popup, "RARITY", use, -12)
  local chips = {}
  for i, q in ipairs(QUALITIES) do
    local col = ns.Quality[q]
    local chip = ns.Checkbox(popup, QUALITY_NAMES[q], s.quality[q], function(on)
      s.quality[q] = on and true or false
      changed()
    end)
    chip:SetWidth(108)
    local colIdx, rowIdx = (i - 1) % 2, math.floor((i - 1) / 2)
    chip:SetPoint("TOPLEFT", rarHead, "BOTTOMLEFT", colIdx * 112, -4 - rowIdx * 24)
    if chip.label then chip.label:SetTextColor(col[1], col[2], col[3]) end
    function chip:Paint()
      self:SetChecked(s.quality[q])
    end
    chips[#chips + 1] = chip
  end

  local bindHead = header(popup, "BIND", rarHead, -104)
  local bindBtn = ns.CycleButton(popup, 140, 22, BIND_CHOICES,
    function() return s.bind end,
    function(k) s.bind = k; changed() end,
    "Filter by bind type (BoE, BoP, Quest).")
  bindBtn:SetPoint("TOPLEFT", bindHead, "BOTTOMLEFT", 0, -4)

  local reset = ns.Button(popup, "Reset", 80, 24, function()
    me:Reset()
    s = me:Get()
    myLv:SetChecked(false)
    lo.edit:SetText(tostring(s.minLevel))
    hi.edit:SetText(tostring(s.maxLevel))
    lo:SetEnabled(true)
    hi:SetEnabled(true)
    unc:SetChecked(false)
    colCb:SetChecked(false)
    use:SetChecked(false)
    for _, c in ipairs(chips) do c:Paint() end
    bindBtn:Refresh()
    changed()
  end)
  reset:SetPoint("BOTTOMLEFT", 18, 16)

  self:PaintButton()
  return btn
end

function F:PaintButton()
  local b = self.button
  if not b then return end
  local n = self:ActiveCount()
  b:SetLabel(n > 0 and ("Filters (" .. n .. ")") or "Filters")
  -- Glows while its popup is open.
  b:SetLit(self.popup and self.popup:IsShown() and true or false)
end
