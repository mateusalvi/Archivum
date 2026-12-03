local ADDON, ns = ...
local C = ns.C

-- Options tab: the inspect shortcut and the open-window key (both rebindable
-- here), plus general settings. Everything is saved in ArchivumDB.
local O = {}
ns.Options = O

local BINDING = "ARCHIVUM_TOGGLE"
local MIN_SCALE, MAX_SCALE, STEP = 0.5, 1.4, 0.05
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
                        LMETA = true, RMETA = true, UNKNOWN = true }

local function header(parent, text, x, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", x, y)
  fs:SetText(ns.T(text))
  local rule = parent:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
  rule:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
  rule:SetHeight(1)
  rule:SetColorTexture(0.78, 0.6, 0.17, 0.5)
  return fs
end

local function note(parent, text, anchor, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  fs:SetWidth(width or 400)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(true)
  fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
  fs:SetText(ns.T(text))
  return fs
end

local function keyText(key)
  if not key then return nil end
  if GetBindingText then
    local ok, t = pcall(GetBindingText, key)
    if ok and type(t) == "string" and t ~= "" then return t end
  end
  return key
end

local function setKeyboardCapture(frame, on)
  frame:EnableKeyboard(on)
  if frame.SetPropagateKeyboardInput then pcall(frame.SetPropagateKeyboardInput, frame, not on) end
end

-- ---------------------------------------------------------------------------

-- The three data lines in the Data section (green: fine, grey: off or absent,
-- red: a problem).
function O:RefreshData()
  if not self.dataLines then return end
  local GREEN, GREY, RED = { 0.30, 0.85, 0.35 }, C.muted, { 0.90, 0.25, 0.20 }
  local function set(i, col, text)
    local r = self.dataLines[i]
    r.dot:SetColorTexture(col[1], col[2], col[3], 1)
    r.text:SetText(text)
  end
  local problem = ns.Data:Problem()
  set(1, problem and RED or GREEN, problem and ("Data library: " .. problem)
    or ("Data library: " .. ns.Data:Status()))
  local Q = ns.Questie
  local on = Q:Available()
  local off = ns.db.useQuestie == false
  set(2, on and GREEN or GREY, on and ("Questie database: connected" .. (Q.version and (" (" .. Q.version .. ")") or ""))
    or (off and "Questie database: off" or "Questie database: not detected"))
  local info = ns.Data.localeInfo
  set(3, (info and info.state == "loaded") and GREEN or GREY, "Names: " .. ns.Data:LocaleStatus())
  local st = ns.Data:AtlasLootState()
  local al = ns.Data.alData
  local AL_TEXT = {
    loaded = "AtlasLoot Forever: " .. (al and #al.list or 0) .. " loot tables in the Dungeons tab",
    ready = "AtlasLoot Forever: installed, read when the Dungeons tab opens",
    nomodule = "AtlasLoot Forever: Dungeons and Raids module not loaded",
    missing = "AtlasLoot Forever: not detected",
    off = "AtlasLoot Forever: off",
  }
  set(4, (st == "loaded" or st == "ready") and GREEN or GREY, AL_TEXT[st] or ("AtlasLoot Forever: " .. tostring(st)))
end

function O:Refresh()
  if not self.built then return end
  local db = ns.db
  self.shortcutText:SetText(ns.InspectText())
  -- Both keys: "f and f()" would keep only the first.
  local k1, k2
  if GetBindingKey then k1, k2 = GetBindingKey(BINDING) end
  local keys = {}
  if k1 then keys[#keys + 1] = keyText(k1) end
  if k2 then keys[#keys + 1] = keyText(k2) end
  self.keyText:SetText(#keys > 0 and table.concat(keys, "  or  ") or "|cff9d9d9dNot set|r")
  self.scaleText:SetText(string.format("%d%%", math.floor((db.scale or 1) * 100 + 0.5)))
  self.textText:SetText(string.format("%d%%", math.floor((db.textScale or 1) * 100 + 0.5)))
  self.lock:SetChecked(db.locked)
  self.esc:SetChecked(db.escClose ~= false)
  self.minimap:SetChecked(not ns.MinimapButton:IsHidden())
  self.tips:SetChecked(db.tooltips ~= false)
  self.tipHint:SetChecked(db.tipHint ~= false)
  self.hideDone:SetChecked(db.hideCompleted)
  self.preview:SetChecked(db.preview ~= false)
  self.localNames:SetChecked(db.localNames ~= false)
  self.portraits:SetChecked(db.portraits ~= false)
  self.showAll:SetChecked(db.showAll == true)
  self.questie:SetChecked(db.useQuestie ~= false)
  self.atlasLoot:SetChecked(db.atlasLoot ~= false)end

function O:StopCapture()
  ns.capturingShortcut = false
  if self.mouseCap then
    self.mouseCap:Hide()
    setKeyboardCapture(self.mouseCap, false)
  end
  if self.keyCap then
    self.keyCap:Hide()
    setKeyboardCapture(self.keyCap, false)
  end
  self.warn:SetText("")
end

function O:Build(content)
  local me = self

  -- Left: the two rebinds.
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local h1 = header(left, "Inspect shortcut", 18, -16)
  local d1 = note(left, "Hold these keys and click an item, a quest, a unit frame, a chat link, a bag slot, "
    .. "the world map, or an NPC or object in the world to open it on its tab (Items, Quests, NPCs, Zones, Factions; "
    .. "objects in the Inspector). The keys must match exactly, so other addons' "
    .. "Shift- or Ctrl-clicks are left alone.", h1, -12, 430)
  self.shortcutText = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  self.shortcutText:SetPoint("TOPLEFT", d1, "BOTTOMLEFT", 0, -14)
  local change = ns.Button(left, "Change shortcut", 150, 24, function()
    me:StopCapture()
    ns.capturingShortcut = true
    me.mouseCap:Show()
    setKeyboardCapture(me.mouseCap, true)
  end)
  change:SetPoint("TOPLEFT", self.shortcutText, "BOTTOMLEFT", 0, -12)
  local def = ns.Button(left, "Default", 90, 24, function()
    me:StopCapture()
    local s = ns.DEFAULT_INSPECT
    ns.SetInspect(s.ctrl, s.shift, s.alt, s.button)
    me:Refresh()
  end)
  def:SetPoint("LEFT", change, "RIGHT", 8, 0)
  -- A grey "<shortcut>: open in Archivum" line on the game's tooltips.
  self.tipHint = ns.Checkbox(left, "Hint on game tooltips", false, function(on)
    ns.db.tipHint = on
  end)
  self.tipHint:SetWidth(170)
  self.tipHint:SetHeight(22)
  self.tipHint:SetPoint("LEFT", def, "RIGHT", 14, 0)

  -- The capture box: hold modifiers, click it with any mouse button.
  local cap = ns.TooltipPanel(left)
  cap:SetPoint("TOPLEFT", change, "BOTTOMLEFT", 0, -10)
  cap:SetSize(430, 64)
  cap:EnableMouse(true)
  cap:SetFrameLevel(left:GetFrameLevel() + 10)
  local capText = cap:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  capText:SetPoint("TOPLEFT", 12, -12)
  capText:SetPoint("RIGHT", -12, 0)
  capText:SetJustifyH("LEFT")
  capText:SetWordWrap(true)
  capText:SetText("Hold Ctrl, Shift and/or Alt and click here with the mouse button you want.\n"
    .. "|cff9d9d9dEsc cancels.|r")
  cap:SetScript("OnMouseUp", function(_, button)
    local c, s, a = IsControlKeyDown(), IsShiftKeyDown(), IsAltKeyDown()
    if not (c or s or a) then
      me.warn:SetText("Hold at least one of Ctrl, Shift or Alt, or every plain click would inspect.")
      return
    end
    if not ns.BUTTON_NAMES[button] then
      me.warn:SetText("That mouse button can't be used. Try left, right or middle.")
      return
    end
    ns.SetInspect(c, s, a, button)
    me:StopCapture()
    me:Refresh()
    ns:Print("inspect shortcut is now " .. ns.InspectText() .. ".")
  end)
  cap:SetScript("OnKeyDown", function(_, key)
    if key == "ESCAPE" then me:StopCapture() end
  end)
  cap:Hide()
  self.mouseCap = cap

  local h2 = header(left, "Open window key", 18, -214)
  local d2 = note(left, "A keyboard key that opens or closes this window. It is also listed in the game's "
    .. "Key Bindings under AddOns.", h2, -12, 430)
  self.keyText = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  self.keyText:SetPoint("TOPLEFT", d2, "BOTTOMLEFT", 0, -14)
  local setKey = ns.Button(left, "Set key", 150, 24, function()
    me:StopCapture()
    if InCombatLockdown and InCombatLockdown() then
      me.warn:SetText("Key bindings can't change during combat.")
      return
    end
    me.keyCap:Show()
    setKeyboardCapture(me.keyCap, true)
  end)
  setKey:SetPoint("TOPLEFT", self.keyText, "BOTTOMLEFT", 0, -12)
  local clear = ns.Button(left, "Clear", 90, 24, function()
    me:StopCapture()
    if InCombatLockdown and InCombatLockdown() then
      me.warn:SetText("Key bindings can't change during combat.")
      return
    end
    O.Unbind()
    me:Refresh()
  end)
  clear:SetPoint("LEFT", setKey, "RIGHT", 8, 0)

  local kcap = ns.TooltipPanel(left)
  kcap:SetPoint("TOPLEFT", setKey, "BOTTOMLEFT", 0, -10)
  kcap:SetSize(430, 52)
  kcap:SetFrameLevel(left:GetFrameLevel() + 10)
  local kText = kcap:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  kText:SetPoint("TOPLEFT", 12, -12)
  kText:SetPoint("RIGHT", -12, 0)
  kText:SetJustifyH("LEFT")
  kText:SetText("Press a key, with Ctrl, Shift or Alt if you like.\n|cff9d9d9dEsc cancels.|r")
  kcap:SetScript("OnKeyDown", function(_, key)
    if key == "ESCAPE" then
      me:StopCapture()
      return
    end
    if MODIFIER_KEYS[key] then return end
    local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
      .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
    local was = GetBindingAction and GetBindingAction(combo)
    if O.Bind(combo) then
      me:StopCapture()
      me:Refresh()
      local msg = "window key is now " .. (keyText(combo) or combo) .. "."
      if type(was) == "string" and was ~= "" and was ~= BINDING then
        msg = msg .. " It was bound to " .. was .. " before."
      end
      ns:Print(msg)
    else
      me.warn:SetText("Couldn't set that key (in combat?).")
    end
  end)
  kcap:Hide()
  self.keyCap = kcap

  self.warn = left:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
  self.warn:SetPoint("BOTTOMLEFT", 18, 14)
  self.warn:SetPoint("RIGHT", -18, 0)
  self.warn:SetJustifyH("LEFT")

  -- Right: general settings.
  local right = ns.Page(content)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 0)

  local w = header(right, "Window", 18, -16)
  local sl = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sl:SetPoint("TOPLEFT", w, "BOTTOMLEFT", 2, -16)
  sl:SetText(ns.T("Scale"))
  local minus = ns.Button(right, "-", 28, 22, function() O.SetScale((ns.db.scale or 1) - STEP) end)
  minus:SetPoint("LEFT", sl, "LEFT", 90, 0)
  self.scaleText = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  self.scaleText:SetPoint("LEFT", minus, "RIGHT", 8, 0)
  self.scaleText:SetWidth(46)
  local plus = ns.Button(right, "+", 28, 22, function() O.SetScale((ns.db.scale or 1) + STEP) end)
  plus:SetPoint("LEFT", self.scaleText, "RIGHT", 8, 0)

  -- Text size of the lists (rows grow with it); after /reload.
  local tl = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tl:SetPoint("TOPLEFT", sl, "BOTTOMLEFT", 0, -16)
  tl:SetText(ns.T("Text size"))
  local function setText(v)
    v = math.max(0.85, math.min(1.3, math.floor(v * 20 + 0.5) / 20))
    ns.db.textScale = v
    O.textText:SetText(string.format("%d%%", math.floor(v * 100 + 0.5)))
    ns:Print("text size " .. math.floor(v * 100 + 0.5) .. "%. Type /reload for the lists to use it.")
  end
  local tminus = ns.Button(right, "-", 28, 22, function() setText((ns.db.textScale or 1) - 0.05) end)
  tminus:SetPoint("LEFT", tl, "LEFT", 90, 0)
  self.textText = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  self.textText:SetPoint("LEFT", tminus, "RIGHT", 8, 0)
  self.textText:SetWidth(46)
  local tplus = ns.Button(right, "+", 28, 22, function() setText((ns.db.textScale or 1) + 0.05) end)
  tplus:SetPoint("LEFT", self.textText, "RIGHT", 8, 0)

  local function check(label, anchor, y, onChange)
    local cb = ns.Checkbox(right, label, false, onChange)
    cb:SetWidth(320)
    cb:SetHeight(22) -- 0.10.2: rows 24 apart so Display and Data fit the window
    cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
    return cb
  end
  self.lock = check("Lock window position", tl, -14, function(on)
    ns.db.locked = on
  end)
  self.esc = check("Close with Escape", self.lock, -2, function(on)
    ns.db.escClose = on
    ns.Window:ApplySettings()
  end)
  local resetPos = ns.Button(right, "Reset size and position", 172, 22, function()
    ns.db.pos = nil
    ns.Window:ResetSize() -- 0.16.1: the book's size is its scale
    ns.Window:ResetPosition()
    O:Refresh()
  end)
  resetPos:SetPoint("TOPLEFT", self.esc, "BOTTOMLEFT", 2, -6)

  local dsp = header(right, "Display", 18, -176)
  self.minimap = check("Show the minimap button", dsp, -12, function(on)
    ns.MinimapButton:SetHidden(not on)
  end)
  self.tips = check("Show item tooltips when hovering lists", self.minimap, -2, function(on)
    ns.db.tooltips = on
  end)
  self.hideDone = check("Hide completed quests", self.tips, -2, function(on)
    ns.db.hideCompleted = on
    local Q = ns.Quests
    if Q.hideBox then Q.hideBox:SetChecked(on) end
    if Q.tree then Q:BuildTree() end
  end)
  self.preview = check("Show the 3D preview beside the window", self.hideDone, -2, function(on)
    ns.db.preview = on
    if ns.Preview then ns.Preview:OnTab(ns.Window.current) end
  end)
  self.portraits = check("Show NPC portraits in lists and pages", self.preview, -2, function(on)
    ns.db.portraits = on
    ns:Print("NPC portraits " .. (on and "on" or "off") .. ". Lists redraw as you open them.")
  end)

  local dat = header(right, "Data", 18, -330)
  self.questie = check("Use the Questie database when it is installed", dat, -12, function(on)
    ns.db.useQuestie = on
    ns.Questie.ok = nil
    ns.Window:RefreshQuestie()
  end)
  self.localNames = check("Names in my language (ForeverDB_Locales, after /reload)", self.questie, -2, function(on)
    ns.db.localNames = on
    ns:Print("names in your language " .. (on and "on" or "off") .. ". Type /reload for it to take effect.")
  end)
  -- Entries the data knows almost nothing about (no name: "Item 239217"), and
  -- ones players never get (unused, test and developer-only: Data:IsUnobtainable).
  self.showAll = check("Show unnamed, unused and developer-only entries", self.localNames, -2, function(on)
    ns.db.showAll = on
    if ns.Items and ns.Items.tree and ns.Data.itemIndex then ns.Items:BuildTree() end
    if ns.Professions and ns.Professions.tree and ns.Data.itemIndex then ns.Professions:BuildTree() end
    if ns.Quests and ns.Quests.tree then ns.Quests:BuildTree() end
    if ns.Npcs and ns.Npcs.tree and ns.Data.npcIndex then ns.Npcs:BuildTree() end
  end)
  self.atlasLoot = check("Use AtlasLoot Forever for dungeon bosses and loot", self.showAll, -2, function(on)
    ns.db.atlasLoot = on
    ns.Data.dungeons = nil
    if ns.Dungeons and ns.Dungeons.tree then ns.Dungeons:Reload() end
    me:RefreshData()
  end)
  local resetFold = ns.Button(right, "Unfold everything", 150, 22, function()
    O.ResetFolds()
  end)
  -- Beside Reset size and position; what it does is in its tooltip.
  resetFold:SetPoint("LEFT", resetPos, "RIGHT", 8, 0)
  resetFold:HookScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Unfold everything"))
    GameTooltip:AddLine(ns.T("Forgets which list groups and page sections you opened or folded."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  resetFold:HookScript("OnLeave", ns.HideTooltip)

  -- Where the data comes from: library build, Questie database, names.
  -- (The window itself no longer shows these.) Left panel, under the key.
  self.dataLines = {}
  local anchor = header(left, "Data status", 18, -352)
  for i = 1, 4 do
    local row = CreateFrame("Frame", nil, left)
    row:SetSize(380, 16)
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, i == 1 and -12 or -2)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetSize(8, 8)
    row.dot:SetPoint("LEFT", 2, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", 0, 0)
    row.text:SetJustifyH("LEFT")
    self.dataLines[i] = row
    anchor = row
  end
  self.dataLines[2]:EnableMouse(true)
  self.dataLines[2]:SetScript("OnEnter", function(b)
    local Q = ns.Questie
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(Q:Available() and "Questie database connected" or "Questie database not detected")
    if Q.version then GameTooltip:AddLine("QuestieDB " .. Q.version, 0.64, 0.60, 0.52) end
    if not Q:Available() and Q.reason then GameTooltip:AddLine(Q.reason, 0.64, 0.60, 0.52, true) end
    GameTooltip:AddLine("Adds quest objectives, quests started by items and objects, breadcrumbs, reputation "
      .. "rewards, NPC services and more sources. Everything else works without it.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.dataLines[2]:SetScript("OnLeave", ns.HideTooltip)

  -- At the foot of the left column, inside its border (under the data
  -- status it ran past the panel's edge).
  local ver = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ver:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 16, 12)
  local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version"))
  ver:SetText("Archivum " .. tostring(v or "") .. "  ·  Comitê da Tocha")

  self.built = true
  return {
    onShow = function()
      ns.Window:SetStatus(ns.Data:Status())
      me:Refresh()
      me:RefreshData()
    end,
    onHide = function() me:StopCapture() end,
  }
end

-- ---------------------------------------------------------------------------
-- actions (also usable from elsewhere)

function O.SetScale(v)
  v = math.max(MIN_SCALE, math.min(MAX_SCALE, v))
  v = math.floor(v / STEP + 0.5) * STEP
  ns.db.scale = v
  ns.Window:ApplySettings()
  O:Refresh()
end

function O.Unbind()
  if not GetBindingKey then return end
  local keys = { GetBindingKey(BINDING) }
  for _, k in ipairs(keys) do SetBinding(k) end
  if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
end

function O.Bind(combo)
  if InCombatLockdown and InCombatLockdown() then return false end
  if not SetBinding then return false end
  O.Unbind()
  local ok = SetBinding(combo, BINDING)
  if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
  return ok and true or false
end

function O.ResetFolds()
  wipe(ns.db.open)
  wipe(ns.db.sections)
  for _, t in ipairs({ ns.Items, ns.Quests, ns.Npcs, ns.Professions, ns.Inspector }) do
    if t and t.tree then t.tree:Rebuild() end
    if t and t.detail and t.detail.tree then t.detail.tree:Rebuild() end
  end
  ns:Print("all groups and sections are back to their starting fold.")
end

ns.Window:RegisterTab("options", "Options", function(content)
  return O:Build(content)
end)
