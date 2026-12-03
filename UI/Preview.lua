local ADDON, ns = ...
local C = ns.C

-- 3D preview panel, docked to the right of the window. It opens by itself
-- when the entry on screen has something to show and closes when it has not:
--
--   wearable items  armor and weapons; a toggle switches between
--                   Transmog (the appearance alone, as in the Appearances
--                   collection) and Dressing Room (your character in your
--                   gear, wearing it)
--   mount items     the mount
--   pet items       the companion
--   recipes         the item they make, when the client knows the recipe
--   NPCs            the creature (the panel waits until the model loads,
--                   so an NPC the client has never seen stays closed)
--   quests          the quest giver (or the turn-in NPC)
--
-- Each tab remembers its own entry (P.subjects[tab]), so switching tabs shows
-- that tab's entry. The close button hides the panel for the current entry
-- only; the next entry with a model opens it again.
--
-- UNTESTED IN GAME: the model, transmog, mount and pet calls are the retail
-- ones, each guarded so a missing call just means no preview.

local P = { subjects = {}, gen = 0 }
ns.Preview = P

local WIDTH = 300
local PROBE_TIME = 4

-- Equip slots with something to see (Data's inventoryType numbers).
local ARMOR = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true,
                [9] = true, [10] = true, [16] = true, [19] = true, [20] = true }
local WEAPON = { [13] = true, [14] = true, [15] = true, [17] = true, [21] = true, [22] = true,
                 [23] = true, [25] = true, [26] = true }
local EQUIP_LOC = {
  INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5, INVTYPE_WAIST = 6,
  INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_CLOAK = 16,
  INVTYPE_TABARD = 19, INVTYPE_ROBE = 20, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15,
  INVTYPE_2HWEAPON = 17, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23,
  INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26,
}

-- obj:method(...) when the client has it. Returns pcall's results.
local function call(obj, method, ...)
  local fn = obj and obj[method]
  if type(fn) ~= "function" then return false end
  return pcall(fn, obj, ...)
end

-- ---------------------------------------------------------------------------
-- what an entry can show

local function invType(id)
  local item = ns.Data:Item(id)
  local inv = item and item.inventoryType or 0
  if inv > 0 then return inv end
  local _, _, _, loc = ns.GetItemInfoInstant(id)
  return EQUIP_LOC[loc] or 0
end

local function dressable(id)
  if C_Item and C_Item.IsDressableItemByID then
    local ok, v = pcall(C_Item.IsDressableItemByID, id)
    if ok and v == false then return false end
  end
  return true
end

-- appearanceID, sourceID (nil until the client has the item).
local function transmogInfo(id)
  local T = C_TransmogCollection
  if T and T.GetItemInfo then
    local ok, appearance, source = pcall(T.GetItemInfo, id)
    if ok then return appearance, source end
  end
end

-- Mount id of an item: the journal's item lookup, else the spell the item
-- teaches (Forever's bridles and reins only answer to their spell).
local function mountOf(id)
  local MJ = C_MountJournal
  if not MJ then return nil end
  if MJ.GetMountFromItem then
    local ok, mount = pcall(MJ.GetMountFromItem, id)
    if ok and type(mount) == "number" and mount > 0 then return mount end
  end
  if MJ.GetMountFromSpell then
    for _, spell in ipairs(ns.Data:ItemSpells(id)) do
      local ok, mount = pcall(MJ.GetMountFromSpell, spell)
      if ok and type(mount) == "number" and mount > 0 then return mount end
    end
  end
end

local function mountDisplay(id)
  local MJ = C_MountJournal
  local mount = mountOf(id)
  if not mount then return nil end
  if MJ.GetMountInfoExtraByID then
    local ok2, display = pcall(MJ.GetMountInfoExtraByID, mount)
    if ok2 and type(display) == "number" and display > 0 then return display end
  end
  if MJ.GetMountAllCreatureDisplayInfoByID then
    local ok3, all = pcall(MJ.GetMountAllCreatureDisplayInfoByID, mount)
    local first = ok3 and type(all) == "table" and all[1]
    if type(first) == "table" and first.creatureDisplayID then return first.creatureDisplayID end
  end
end

local function clean(v)
  return (type(v) == "number" and v > 0) and v or nil
end

-- display, creature of a companion item: the journal's item lookup, else the
-- spell it teaches -> ForeverDB's bpet species -> the journal's species info.
local function petModel(id)
  local PJ = C_PetJournal
  if PJ and PJ.GetPetInfoByItemID then
    -- name, icon, petType, creatureID, source, description, isWild, canBattle,
    -- tradable, unique, obtainable, displayID, speciesID
    local r = { pcall(PJ.GetPetInfoByItemID, id) }
    if r[1] and r[2] then
      local display, creature = clean(r[13]), clean(r[5])
      if display or creature then return display, creature end
    end
  end
  for _, spell in ipairs(ns.Data:ItemSpells(id)) do
    local species, creature = ns.Data:PetBySpell(spell)
    if species then
      local display
      if PJ and PJ.GetPetInfoBySpeciesID then
        -- name, icon, petType, creatureID, source, description, isWild,
        -- canBattle, tradable, unique, obtainable, displayID
        local r = { pcall(PJ.GetPetInfoBySpeciesID, species) }
        if r[1] then
          display = clean(r[13])
          creature = clean(r[5]) or creature
        end
      end
      if display or creature then return display, creature end
    end
  end
end

P.MountOf, P.PetModel = mountOf, petModel

-- The item a profession spell makes, when the client can say.
local function craftedItem(spell)
  local T = C_TradeSkillUI
  if not T or not spell then return nil end
  if T.GetRecipeOutputItemData then
    local ok, d = pcall(T.GetRecipeOutputItemData, spell)
    if ok and type(d) == "table" and type(d.itemID) == "number" then return d.itemID end
  end
  if T.GetRecipeSchematic then
    local ok, s = pcall(T.GetRecipeSchematic, spell, false)
    if ok and type(s) == "table" and type(s.outputItemID) == "number" then return s.outputItemID end
  end
end

-- A plan for the panel, or nil when the entry has nothing to show.
function P.Resolve(kind, id, depth)
  if not id or not ns.Data then return nil end
  depth = depth or 0
  if kind == "item" then
    local item = ns.Data:Item(id)
    local title = ns.Data:Name("item", id)
    local color = item and ns.Quality[item.quality] or nil
    local display = mountDisplay(id)
    if display then return { model = "display", display = display, title = title, color = color, sub = "Mount" } end
    local pd, pc = petModel(id)
    if pd or pc then
      return { model = pd and "display" or "creature", display = pd, creature = pc, title = title, color = color,
               sub = "Companion", probe = not pd }
    end
    local inv = invType(id)
    if (ARMOR[inv] or WEAPON[inv]) and dressable(id) then
      local appearance, source = transmogInfo(id)
      return { model = "wear", item = id, weapon = WEAPON[inv] and true or false, appearance = appearance,
               source = source, title = title, color = color }
    end
    if depth == 0 and item and item.classId == 9 then
      local product = craftedItem(ns.Data:TaughtSpell(id))
      if product and product ~= id then
        local p = P.Resolve("item", product, 1)
        if p then
          p.sub = "Made by this recipe"
          return p
        end
      end
    end
  elseif kind == "spell" then
    local product = craftedItem(id)
    local p = product and P.Resolve("item", product, 1)
    if p then
      p.sub = "Made by this recipe"
      return p
    end
  elseif kind == "npc" then
    return { model = "creature", creature = id, title = ns.Data:Name("npc", id), sub = "NPC", probe = true }
  elseif kind == "quest" then
    local q = ns.Data:Quest(id)
    if q then
      local npc, label = q.giver and q.giver[1], "Quest giver"
      if not npc then npc, label = q.ender and q.ender[1], "Turn in" end
      npc = tonumber(npc)
      if npc then
        return { model = "creature", creature = npc, title = ns.Data:Name("npc", npc), sub = label, probe = true }
      end
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- the panel

local function resetView(m)
  m.facing, m.zoom = 0, 1
  m.uiCamera, m.baseDist = false, nil
  call(m, "SetPosition", 0, 0, 0)
  call(m, "SetFacing", 0)
  call(m, "SetCamDistanceScale", 1)
  -- (No SetPortraitZoom here: on a model with nothing loaded it can crash
  -- the game, and the preview never zooms to a portrait anyway.)
end

local function makeModel(parent, frameType)
  local m = ns.TryTemplate(frameType, nil, parent) or CreateFrame("PlayerModel", nil, parent)
  m:SetPoint("TOPLEFT", 4, -4)
  m:SetPoint("BOTTOMRIGHT", -4, 4)
  m:EnableMouse(true)
  m:EnableMouseWheel(true)
  -- Left-drag turns the model, the wheel zooms.
  m:SetScript("OnMouseDown", function(self, btn)
    if btn == "LeftButton" then self.dragX = GetCursorPosition() end
  end)
  m:SetScript("OnMouseUp", function(self) self.dragX = nil end)
  m:SetScript("OnHide", function(self) self.dragX = nil end)
  m:SetScript("OnUpdate", function(self)
    if not self.dragX then return end
    local x = GetCursorPosition()
    self.facing = (self.facing or 0) + (x - self.dragX) * 0.015
    self.dragX = x
    call(self, "SetFacing", self.facing)
  end)
  m:SetScript("OnMouseWheel", function(self, delta)
    self.zoom = math.max(0.4, math.min(2.5, (self.zoom or 1) - delta * 0.1))
    if self.uiCamera then
      -- Transmog views use the game's appearance camera (Model_ApplyUICamera),
      -- a custom camera that SetCamDistanceScale throws off: move that camera
      -- in and out instead, or leave the zoom alone when the client can't.
      if self.baseDist then call(self, "SetCameraDistance", self.baseDist * self.zoom) end
      return
    end
    call(self, "SetCamDistanceScale", self.zoom)
  end)
  pcall(m.SetScript, m, "OnModelLoaded", function(self) P:OnModelLoaded(self) end)
  m:Hide()
  return m
end

function P:Build()
  if self.frame then return self.frame end
  local parent = ArchivumFrame
  local f = ns.TryTemplate("Frame", "ArchivumPreview", parent, "PortraitFrameTemplate")
  if f then
    if f.SetTitle then f:SetTitle("Preview") elseif f.TitleText then f.TitleText:SetText("Preview") end
    if f.PortraitContainer then f.PortraitContainer:Hide() end
    if f.portrait then f.portrait:Hide() end
    if f.NineSlice and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
      pcall(NineSliceUtil.ApplyLayoutByName, f.NineSlice, "ButtonFrameTemplateNoPortrait")
    end
  else
    f = ns.Panel(parent, C.bg, C.border, "ArchivumPreview")
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -8)
    title:SetText("Preview")
    f.CloseButton = ns.TryTemplate("Button", nil, f, "UIPanelCloseButton")
      or ns.FlatButton(f, "X", 26, 24)
    f.CloseButton:SetPoint("TOPRIGHT", 2, 2)
  end
  f:SetWidth(WIDTH)
  f:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, 0)
  f:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", 2, 0)
  f:EnableMouse(true)
  ns.AddGrain(f, 0.25, "BACKGROUND")
  if f.CloseButton then
    f.CloseButton:SetScript("OnClick", function() P:Dismiss() end)
  end

  f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.name:SetPoint("TOPLEFT", 16, -34)
  f.name:SetPoint("RIGHT", -16, 0)
  f.name:SetJustifyH("LEFT")
  f.name:SetWordWrap(false)
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -5)
  f.sub:SetPoint("RIGHT", -16, 0)
  f.sub:SetJustifyH("LEFT")

  local inset = ns.Inset(f)
  inset:SetPoint("TOPLEFT", 10, -76)
  inset:SetPoint("BOTTOMRIGHT", -8, 66)
  -- A soft dark floor so light models and the grain do not fight.
  local shade = inset:CreateTexture(nil, "BORDER")
  shade:SetPoint("TOPLEFT", 3, -3)
  shade:SetPoint("BOTTOMRIGHT", -3, 3)
  shade:SetColorTexture(1, 1, 1, 1)
  if not (CreateColor and pcall(shade.SetGradient, shade, "VERTICAL",
      CreateColor(0, 0, 0, 0.55), CreateColor(0, 0, 0, 0))) then
    shade:SetColorTexture(0, 0, 0, 0.3)
  end
  f.inset = inset

  -- wear: your character (Dressing Room); item: the appearance alone
  -- (Transmog); creature: NPCs, mounts and pets.
  self.wearModel = makeModel(inset, "DressUpModel")
  self.itemModel = makeModel(inset, "DressUpModel")
  self.creatureModel = makeModel(inset, "PlayerModel")
  self.models = { self.wearModel, self.itemModel, self.creatureModel }

  f.transmog = ns.Button(f, "Transmog", 136, 24, function() P:SetMode("transmog") end)
  f.transmog:SetPoint("BOTTOMLEFT", 12, 34)
  f.dress = ns.Button(f, "Dressing Room", 136, 24, function() P:SetMode("dress") end)
  f.dress:SetPoint("LEFT", f.transmog, "RIGHT", 4, 0)

  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("BOTTOM", 0, 12)
  f.hint:SetText("Drag to turn  ·  Scroll to zoom")

  -- Waiting for a model to load: check a few times, give up after PROBE_TIME.
  f:SetScript("OnUpdate", function(_, elapsed)
    local pr = P.probe
    if not pr then return end
    pr.t = pr.t + elapsed
    pr.next = pr.next - elapsed
    if pr.retry and pr.t >= (pr.retryAt or 0.8) then
      pr.retryAt = (pr.retryAt or 0.8) + 1.2
      pcall(pr.retry)
    end
    if pr.next <= 0 then
      pr.next = 0.15
      if P:IsLoaded(pr.model) then return P:Reveal() end
    end
    if pr.t >= PROBE_TIME then P:ProbeFailed() end
  end)

  f:Hide()
  self.frame = f
  return f
end

function P:IsLoaded(m)
  local ok, fid = call(m, "GetModelFileID")
  return ok and type(fid) == "number" and fid > 0
end

function P:OnModelLoaded(m)
  if m.tryOn then m.tryOn() end
  if self.probe and self.probe.model == m then self:Reveal() end
end

-- Show the panel for real (it may have been loading out of sight).
function P:Reveal()
  self.probe = nil
  local f = self.frame
  if not f then return end
  f:SetAlpha(1)
  f:EnableMouse(true)
  if f.CloseButton then f.CloseButton:Show() end
  local wear = self.plan and self.plan.model == "wear"
  f.transmog:SetShown(wear)
  f.dress:SetShown(wear)
  f.hint:Show()
  for _, m in ipairs(self.models) do m:EnableMouse(m:IsShown()) end
end

-- Keep the panel invisible and click-through while a model loads.
function P:Conceal()
  local f = self.frame
  f:SetAlpha(0)
  f:EnableMouse(false)
  if f.CloseButton then f.CloseButton:Hide() end
  f.transmog:Hide()
  f.dress:Hide()
  for _, m in ipairs(self.models) do m:EnableMouse(false) end
end

function P:ProbeFailed()
  local pr = self.probe
  self.probe = nil
  -- A weapon whose appearance would not load alone: show it worn instead.
  if pr and pr.fallback then return pr.fallback() end
  self:Close()
end

function P:Close()
  self.probe = nil
  self.key = nil
  if self.frame then self.frame:Hide() end
end

function P:Dismiss()
  self.dismissed = self.key
  self:Close()
end

function P:SetMode(mode)
  if ns.db then ns.db.previewMode = mode end
  if self.plan then self:Apply() end
end

local function tryOnLater(m, plan, undress)
  local gen = P.gen
  local done = false
  m.tryOn = function()
    if done or gen ~= P.gen then return end
    done = true
    m.tryOn = nil
    if undress then call(m, "Undress") end
    local ok = call(m, "TryOn", "item:" .. plan.item)
    if not ok and plan.source then call(m, "TryOn", plan.source) end
  end
  C_Timer.After(0.05, function() if m.tryOn then m.tryOn() end end)
end

local function applyCamera(m, cameraID)
  if type(cameraID) == "number" and cameraID > 0 and Model_ApplyUICamera then
    local ok = pcall(Model_ApplyUICamera, m, cameraID)
    if ok then
      m.uiCamera = true
      local okD, d = call(m, "GetCameraDistance")
      m.baseDist = (okD and type(d) == "number" and d > 0) and d or nil
    end
    return ok
  end
  return false
end

-- The unit showing this NPC right now (target, mouseover, focus), if any:
-- a unit model always loads, a creature id only once the client has seen it.
local function unitFor(npc)
  for _, u in ipairs({ "target", "mouseover", "focus" }) do
    if UnitExists(u) and not UnitIsPlayer(u) then
      local guid = UnitGUID(u)
      if type(guid) == "string" and not (issecretvalue and issecretvalue(guid)) then
        local kind, _, _, _, _, id = strsplit("-", guid)
        if (kind == "Creature" or kind == "Vehicle") and tonumber(id) == npc then return u end
      end
    end
  end
end

local function cameraFor(plan)
  local T = C_TransmogCollection
  if not T then return nil end
  local ok, cam
  if plan.weapon and plan.appearance and T.GetAppearanceCameraID then
    ok, cam = pcall(T.GetAppearanceCameraID, plan.appearance)
  elseif plan.source and T.GetAppearanceCameraIDBySource then
    ok, cam = pcall(T.GetAppearanceCameraIDBySource, plan.source)
  end
  return ok and cam or nil
end

-- Put the current plan on screen.
function P:Apply()
  local f, plan = self:Build(), self.plan
  if not plan then return self:Close() end
  self.gen = self.gen + 1
  self.probe = nil
  for _, m in ipairs(self.models) do
    m.tryOn = nil
    m:Hide()
  end

  f.name:SetText(plan.title or "")
  local col = plan.color or C.gold
  f.name:SetTextColor(col[1], col[2], col[3])
  f:Show()

  local function reveal(m)
    m:Show()
    self:Reveal()
  end
  local function probe(m, fallback)
    m:Show()
    self:Conceal()
    if self:IsLoaded(m) then return self:Reveal() end
    self.probe = { model = m, t = 0, next = 0.15, fallback = fallback }
  end

  if plan.model == "wear" then
    local function wearSub(t)
      if plan.sub and plan.sub ~= "" then t = plan.sub .. "  ·  " .. t end
      f.sub:SetText(t)
    end
    local mode = (ns.db and ns.db.previewMode) or "transmog"
    f.transmog:SetLit(mode == "transmog")
    f.dress:SetLit(mode == "dress")
    local function dressingRoom(m, undress)
      m:Show()
      call(m, "ClearModel")
      call(m, "SetUnit", "player")
      resetView(m)
      tryOnLater(m, plan, undress)
      if undress then applyCamera(m, cameraFor(plan)) end
      reveal(m)
    end
    if mode == "transmog" then
      wearSub(plan.weapon and "Transmog appearance" or "Transmog appearance, on your character")
      if plan.weapon and plan.appearance then
        local m = self.itemModel
        m:Show()
        call(m, "ClearModel")
        resetView(m)
        local ok = call(m, "SetItemAppearance", plan.appearance)
        if not ok then ok = call(m, "SetItem", plan.item) end
        if ok then
          applyCamera(m, cameraFor(plan))
          return probe(m, function()
            m:Hide()
            wearSub("Transmog appearance, on your character")
            dressingRoom(self.itemModel, true)
          end)
        end
      end
      dressingRoom(self.itemModel, true)
    else
      wearSub("Dressing room: your character")
      dressingRoom(self.wearModel, false)
    end

  elseif plan.model == "display" or plan.model == "creature" then
    f.sub:SetText(plan.sub or "")
    local m = self.creatureModel
    m:Show()
    call(m, "ClearModel")
    resetView(m)
    local ok
    if plan.display then ok = call(m, "SetDisplayInfo", plan.display) end
    local unit = not ok and plan.creature and unitFor(plan.creature)
    if unit then
      ok = call(m, "SetUnit", unit)
      if ok then return reveal(m) end
    end
    if not ok and plan.creature then
      ok = call(m, "SetCreature", plan.creature)
      if ok then
        -- An unseen creature: the first call asks the server about it, so
        -- ask again while waiting (the answer can arrive a moment later).
        probe(m)
        if self.probe then
          self.probe.retry = function() call(m, "SetCreature", plan.creature) end
        end
        return
      end
    end
    if not ok then return self:Close() end
    probe(m)
  end
end

-- Show the entry's preview, or close the panel.
function P:Show(subject)
  if ns.db and ns.db.preview == false then return self:Close() end
  local key = subject and (subject.kind .. ":" .. subject.id)
  if key ~= self.dismissed then self.dismissed = nil end
  if not key or key == self.dismissed then return self:Close() end
  if key == self.key and self.frame and self.frame:IsShown() then return end
  local plan = P.Resolve(subject.kind, subject.id)
  if not plan then return self:Close() end
  self.key, self.plan = key, plan
  self:Apply()
  -- The client may not know the item yet (no transmog data): look again
  -- once it has loaded.
  if plan.model == "wear" and not plan.appearance and subject.kind == "item" and Item and Item.CreateFromItemID then
    local ok, it = pcall(Item.CreateFromItemID, Item, plan.item)
    if ok and it and it.ContinueOnItemLoad and not (it.IsItemEmpty and it:IsItemEmpty()) then
      pcall(it.ContinueOnItemLoad, it, function()
        if self.key ~= key then return end
        local again = P.Resolve(subject.kind, subject.id)
        if again and again.appearance then
          self.plan = again
          self:Apply()
        end
      end)
    end
  end
end

-- A tab says what it is showing now (kind and id, or nil for nothing).
function P:Set(tab, kind, id)
  self.subjects[tab] = (kind and id) and { kind = kind, id = id } or nil
  local W = ns.Window
  if W and W.current == tab and W.frame and W.frame:IsShown() then
    self:Show(self.subjects[tab])
  end
end

function P:OnTab(tab)
  self:Show(self.subjects[tab])
end
