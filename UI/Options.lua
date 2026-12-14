local ADDON, ns = ...
local C = ns.C

-- Options tab: the inspect shortcut and the open-window key (both rebindable
-- here), plus general settings. Everything is saved in ArchivumDB.
local O = {}
ns.Options = O

local BINDING = "ARCHIVUM_TOGGLE"
local MIN_SCALE, MAX_SCALE, STEP = 0.5, 2.0, 0.05
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
                        LMETA = true, RMETA = true, UNKNOWN = true }

local scaledFonts = {}
local function trackFont(fs, baseObj)
  if fs and baseObj then
    scaledFonts[#scaledFonts + 1] = { fs = fs, obj = baseObj }
    if ns.ScaleFont then ns.ScaleFont(fs, baseObj) end
  end
  return fs
end

local function header(parent, text, xOrAnchor, y)
  local fs = trackFont(parent:CreateFontString(nil, "OVERLAY", "GameFontNormal"), GameFontNormal)
  if type(xOrAnchor) == "number" then
    fs:SetPoint("TOPLEFT", xOrAnchor, y)
  else
    fs:SetPoint("TOPLEFT", xOrAnchor, "BOTTOMLEFT", 0, y)
  end
  fs:SetText(ns.T(text))
  local rule = parent:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
  rule:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
  rule:SetHeight(1)
  rule:SetColorTexture(0.78, 0.6, 0.17, 0.5)
  return fs
end

local function check(parent, label, anchor, y, onChange)
  local cb = ns.Checkbox(parent, label, false, onChange)
  trackFont(cb.label, GameFontHighlightSmall)
  cb:SetWidth(360)
  cb:SetHeight(22)
  cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  return cb
end

local function note(parent, text, anchor, y, width)
  local fs = trackFont(parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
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
  local notSet = ns.InkCodes and ns.InkCodes("|cff9d9d9d" .. ns.T("Not set") .. "|r") or ("|cff9d9d9d" .. ns.T("Not set") .. "|r")
  self.keyText:SetText(#keys > 0 and table.concat(keys, "  " .. ns.T("or") .. "  ") or notSet)
  self.scaleText:SetText(string.format("%d%%", math.floor((db.scale or 1) * 100 + 0.5)))
  self.textText:SetText(tostring(ns.TextSize()))
  local bright = ns.Window:PageBrightness()
  self.brightSlider:Set(bright)
  self.brightText:SetText(string.format("%d%%", math.floor(bright * 100 + 0.5)))
  local simple = ns.Window:SimpleUI()
  self.brightSlider:SetActive(not simple)
  self.brightLabel:SetAlpha(simple and 0.45 or 1)
  self.brightText:SetAlpha(simple and 0.45 or 1)
  local op = ns.Window:SimpleBgOpacity()
  self.opacitySlider:Set(op)
  self.opacityText:SetText(string.format("%d%%", math.floor(op * 100 + 0.5)))
  self.opacitySlider:SetActive(simple)
  self.opacityLabel:SetAlpha(simple and 1 or 0.45)
  self.opacityText:SetAlpha(simple and 1 or 0.45)
  self.lock:SetChecked(db.locked)
  self.esc:SetChecked(db.escClose ~= false)
  self.minimap:SetChecked(not ns.MinimapButton:IsHidden())
  self.tips:SetChecked(db.tooltips ~= false)
  self.tipHint:SetChecked(db.tipHint ~= false)
  self.hideDone:SetChecked(db.hideCompleted)
  self.preview:SetChecked(db.preview ~= false)
  self.localNames:SetChecked(db.localNames ~= false)
  self.portraits:SetChecked(db.portraits ~= false)
  self.simpleUI:SetChecked(db.simpleUI == true)
  self.showAll:SetChecked(db.showAll == true)
  self.questie:SetChecked(db.useQuestie ~= false)
  self.atlasLoot:SetChecked(db.atlasLoot ~= false)
  self.combatPause:SetChecked(db.pauseInCombat ~= false)
end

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

  -- Left page: Appearance & Window (what players customize most often).
  local left = ns.Page(content)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", 0, 0)
  left:SetWidth(ns.LIST_W)

  local app = header(left, "Appearance", 18, -16)

  local sl = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
  sl:SetPoint("TOPLEFT", app, "BOTTOMLEFT", 2, -16)
  sl:SetText(ns.T("Scale"))
  local minus = ns.Button(left, "-", 28, 22, function() O.SetScale((ns.db.scale or 1) - STEP) end)
  minus:SetPoint("LEFT", sl, "LEFT", 128, 0)
  self.scaleText = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), GameFontHighlight)
  self.scaleText:SetPoint("LEFT", minus, "RIGHT", 8, 0)
  self.scaleText:SetWidth(46)
  self.scaleText:SetJustifyH("CENTER")
  local plus = ns.Button(left, "+", 28, 22, function() O.SetScale((ns.db.scale or 1) + STEP) end)
  plus:SetPoint("LEFT", self.scaleText, "RIGHT", 8, 0)

  -- Text size of the lists & Options (integer point size), applied at once.
  local tl = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
  tl:SetPoint("TOPLEFT", sl, "BOTTOMLEFT", 0, -16)
  tl:SetText(ns.T("Text size"))
  local tminus = ns.Button(left, "-", 28, 22, function() O.SetTextSize(ns.TextSize() - 1) end)
  tminus:SetPoint("LEFT", tl, "LEFT", 128, 0)
  self.textText = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), GameFontHighlight)
  self.textText:SetPoint("LEFT", tminus, "RIGHT", 8, 0)
  self.textText:SetWidth(46)
  self.textText:SetJustifyH("CENTER")
  local tplus = ns.Button(left, "+", 28, 22, function() O.SetTextSize(ns.TextSize() + 1) end)
  tplus:SetPoint("LEFT", self.textText, "RIGHT", 8, 0)

  -- Book page brightness (60% default).
  local bl = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
  bl:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, -16)
  bl:SetText(ns.T("Page brightness"))
  self.brightLabel = bl
  self.brightSlider = ns.Slider(left, 140, ns.Window.MIN_BRIGHTNESS, ns.Window.MAX_BRIGHTNESS, 0.05,
    ns.Window:PageBrightness(), function(v) O.SetPageBrightness(v) end)
  self.brightSlider:SetPoint("LEFT", bl, "LEFT", 128, 0)
  self.brightSlider:HookScript("OnMouseUp", function(s, button)
    if not s.locked and button == "RightButton" then O.SetPageBrightness(ns.Window.DEFAULT_BRIGHTNESS) end
  end)
  self.brightSlider:SetScript("OnEnter", function(s)
    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Page brightness"))
    GameTooltip:AddLine(ns.T(s.locked
      and "Locked while Simple UI is enabled."
      or "Dims the book's pages (60% by default; 100% is full brightness). Right-click to reset."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.brightSlider:SetScript("OnLeave", ns.HideTooltip)
  self.brightText = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), GameFontHighlight)
  self.brightText:SetPoint("LEFT", self.brightSlider, "RIGHT", 8, 0)
  self.brightText:SetWidth(46)

  self.simpleUI = check(left, "Enable Simple UI", bl, -14, function(on)
    ns.db.simpleUI = on
    ns.Window:ApplySimpleUI()
    O:Refresh()
  end)

  -- Simple UI background opacity (locked unless Simple UI is enabled).
  local ol = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
  ol:SetPoint("TOPLEFT", self.simpleUI, "BOTTOMLEFT", 2, -10)
  ol:SetText(ns.T("Background opacity"))
  self.opacityLabel = ol
  self.opacitySlider = ns.Slider(left, 140, ns.Window.MIN_OPACITY, ns.Window.MAX_OPACITY, 0.05,
    ns.Window:SimpleBgOpacity(), function(v) O.SetSimpleOpacity(v) end)
  self.opacitySlider:SetPoint("LEFT", ol, "LEFT", 128, 0)
  self.opacitySlider:HookScript("OnMouseUp", function(s, button)
    if not s.locked and button == "RightButton" then O.SetSimpleOpacity(ns.Window.DEFAULT_OPACITY) end
  end)
  self.opacitySlider:SetScript("OnEnter", function(s)
    GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Background opacity"))
    GameTooltip:AddLine(ns.T(s.locked
      and "Locked until Enable Simple UI is checked."
      or "Adjusts the Simple UI background opacity (95% by default). Right-click to reset."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.opacitySlider:SetScript("OnLeave", ns.HideTooltip)
  self.opacityText = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), GameFontHighlight)
  self.opacityText:SetPoint("LEFT", self.opacitySlider, "RIGHT", 8, 0)
  self.opacityText:SetWidth(46)

  self.preview = check(left, "Show the 3D preview beside the window", ol, -14, function(on)
    ns.db.preview = on
    if ns.Preview then ns.Preview:OnTab(ns.Window.current) end
  end)
  self.portraits = check(left, "Show NPC portraits in lists and pages", self.preview, -2, function(on)
    ns.db.portraits = on
    ns:Print("NPC portraits " .. (on and "on" or "off") .. ". Lists redraw as you open them.")
  end)

  local win = header(left, "Window & Navigation", self.portraits, -18)
  self.minimap = check(left, "Show the minimap button", win, -12, function(on)
    ns.MinimapButton:SetHidden(not on)
  end)
  self.lock = check(left, "Lock window position", self.minimap, -2, function(on)
    ns.db.locked = on
  end)
  self.esc = check(left, "Close with Escape", self.lock, -2, function(on)
    ns.db.escClose = on
    ns.Window:ApplySettings()
  end)
  local resetPos = ns.Button(left, "Reset size and position", 172, 22, function()
    ns.db.pos = nil
    ns.Window:ResetSize()
    ns.Window:ResetPosition()
    O:Refresh()
  end)
  resetPos:SetPoint("TOPLEFT", self.esc, "BOTTOMLEFT", 2, -8)
  local resetFold = ns.Button(left, "Unfold everything", 150, 22, function()
    O.ResetFolds()
  end)
  resetFold:SetPoint("LEFT", resetPos, "RIGHT", 8, 0)
  resetFold:HookScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Unfold everything"))
    GameTooltip:AddLine(ns.T("Forgets which list groups and page sections you opened or folded."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  resetFold:HookScript("OnLeave", ns.HideTooltip)

  local ver = trackFont(left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), GameFontDisableSmall)
  ver:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 18, 12)
  local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version"))
  ver:SetText("Archivum " .. tostring(v or "") .. "  ·  Comitê da Tocha")

  -- Right page: Shortcuts, Gameplay & Integrations.
  local right = ns.Page(content)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", ns.SPINE_GAP, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 0)

  local h1 = header(right, "Shortcuts", 18, -16)
  local d1 = note(right, "Hold and click an item, quest, unit, map pin, or chat link to open it in Archivum.", h1, -10, 440)
  self.shortcutText = trackFont(right:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge"), GameFontHighlightLarge)
  self.shortcutText:SetPoint("TOPLEFT", d1, "BOTTOMLEFT", 0, -10)
  local change = ns.Button(right, "Change shortcut", 150, 24, function()
    me:StopCapture()
    ns.capturingShortcut = true
    me.mouseCap:Show()
    setKeyboardCapture(me.mouseCap, true)
  end)
  change:SetPoint("TOPLEFT", self.shortcutText, "BOTTOMLEFT", 0, -10)
  local def = ns.Button(right, "Default", 90, 24, function()
    me:StopCapture()
    local s = ns.DEFAULT_INSPECT
    ns.SetInspect(s.ctrl, s.shift, s.alt, s.button)
    me:Refresh()
  end)
  def:SetPoint("LEFT", change, "RIGHT", 8, 0)
  self.tipHint = trackFont(ns.Checkbox(right, "Hint on game tooltips", false, function(on)
    ns.db.tipHint = on
  end), nil)
  trackFont(self.tipHint.label, GameFontHighlightSmall)
  self.tipHint:SetWidth(180)
  self.tipHint:SetHeight(22)
  self.tipHint:SetPoint("LEFT", def, "RIGHT", 14, 0)

  -- The capture box: hold modifiers, click it with any mouse button.
  local cap = ns.TooltipPanel(right)
  cap:SetPoint("TOPLEFT", change, "BOTTOMLEFT", 0, -8)
  cap:SetSize(430, 64)
  cap:EnableMouse(true)
  cap:SetFrameLevel(right:GetFrameLevel() + 10)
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

  local openLbl = trackFont(right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
  openLbl:SetPoint("TOPLEFT", change, "BOTTOMLEFT", 0, -14)
  openLbl:SetText(ns.T("Open window key"))
  self.keyText = trackFont(right:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge"), GameFontHighlightLarge)
  self.keyText:SetPoint("TOPLEFT", openLbl, "BOTTOMLEFT", 0, -6)
  local setKey = ns.Button(right, "Set key", 150, 24, function()
    me:StopCapture()
    if InCombatLockdown and InCombatLockdown() then
      me.warn:SetText("Key bindings can't change during combat.")
      return
    end
    me.keyCap:Show()
    setKeyboardCapture(me.keyCap, true)
  end)
  setKey:SetPoint("TOPLEFT", self.keyText, "BOTTOMLEFT", 0, -8)
  local clear = ns.Button(right, "Clear", 90, 24, function()
    me:StopCapture()
    if InCombatLockdown and InCombatLockdown() then
      me.warn:SetText("Key bindings can't change during combat.")
      return
    end
    O.Unbind()
    me:Refresh()
  end)
  clear:SetPoint("LEFT", setKey, "RIGHT", 8, 0)

  local kcap = ns.TooltipPanel(right)
  kcap:SetPoint("TOPLEFT", setKey, "BOTTOMLEFT", 0, -8)
  kcap:SetSize(430, 52)
  kcap:SetFrameLevel(right:GetFrameLevel() + 10)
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

  local gp = header(right, "Gameplay & Lists", setKey, -16)
  self.tips = check(right, "Show item tooltips when hovering lists", gp, -10, function(on)
    ns.db.tooltips = on
  end)
  self.hideDone = check(right, "Hide completed quests", self.tips, -2, function(on)
    ns.db.hideCompleted = on
    local Q = ns.Quests
    if Q.hideBox then Q.hideBox:SetChecked(on) end
    if Q.tree then Q:BuildTree() end
  end)
  self.localNames = check(right, "Names in my language (ForeverDB_Locales, after /reload)", self.hideDone, -2, function(on)
    ns.db.localNames = on
    ns:Print("names in your language " .. (on and "on" or "off") .. ". Type /reload for it to take effect.")
  end)
  self.combatPause = check(right, "Pause background work in combat", self.localNames, -2, function(on)
    ns.db.pauseInCombat = on
  end)
  self.showAll = check(right, "Show unnamed, unused and developer-only entries", self.combatPause, -2, function(on)
    ns.db.showAll = on
    if ns.Items and ns.Items.tree and ns.Data.itemIndex then ns.Items:BuildTree() end
    if ns.Professions and ns.Professions.tree and ns.Data.itemIndex then ns.Professions:BuildTree() end
    if ns.Quests and ns.Quests.tree then ns.Quests:BuildTree() end
    if ns.Npcs and ns.Npcs.tree and ns.Data.npcIndex then ns.Npcs:BuildTree() end
    if ns.SetsTab and ns.SetsTab.tree then ns.SetsTab:BuildTree() end
    if ns.FactionsTab and ns.FactionsTab.tree then ns.FactionsTab:BuildTree() end
    if ns.Trainers and ns.Trainers.tree then ns.Trainers:BuildTree() end
    if ns.Classes and ns.Classes.tree then ns.Classes:BuildTree() end
  end)

  local dat = header(right, "Integrations & Data", self.showAll, -14)
  self.questie = check(right, "Use the Questie database when it is installed", dat, -10, function(on)
    ns.db.useQuestie = on
    ns.Questie.ok = nil
    ns.Window:RefreshQuestie()
  end)
  self.atlasLoot = check(right, "Use AtlasLoot Forever for dungeon bosses and loot", self.questie, -2, function(on)
    ns.db.atlasLoot = on
    ns.Data.dungeons = nil
    if ns.Dungeons and ns.Dungeons.tree then ns.Dungeons:Reload() end
    me:RefreshData()
  end)

  self.dataLines = {}
  local anchor = self.atlasLoot
  for i = 1, 4 do
    local row = CreateFrame("Frame", nil, right)
    row:SetSize(400, 16)
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, i == 1 and -8 or -2)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetSize(8, 8)
    row.dot:SetPoint("LEFT", 2, 0)
    row.text = trackFont(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), GameFontHighlightSmall)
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
    GameTooltip:SetText(ns.T(Q:Available() and "Questie database connected" or "Questie database not detected"))
    if Q.version then GameTooltip:AddLine("QuestieDB " .. Q.version, 0.64, 0.60, 0.52) end
    if not Q:Available() and Q.reason then GameTooltip:AddLine(Q.reason, 0.64, 0.60, 0.52, true) end
    GameTooltip:AddLine(ns.T("Adds quest objectives, quests started by items and objects, breadcrumbs, reputation "
      .. "rewards, NPC services and more sources. Everything else works without it."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  self.dataLines[2]:SetScript("OnLeave", ns.HideTooltip)

  self.warn = trackFont(right:CreateFontString(nil, "OVERLAY", "GameFontRedSmall"), GameFontRedSmall)
  self.warn:SetPoint("BOTTOMLEFT", 18, 12)
  self.warn:SetPoint("RIGHT", -18, 0)
  self.warn:SetJustifyH("LEFT")

  if ns.OnTextScale then
    ns.OnTextScale(function(_, sc)
      for _, e in ipairs(scaledFonts) do ns.ScaleFont(e.fs, e.obj, sc) end
    end)
  end

  if ns.OnPageTheme then
    ns.OnPageTheme(function() if me.built then me:Refresh() end end)
  end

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

function O.SetTextSize(v)
  local base, lo, hi = ns.TextSizeBounds()
  v = math.max(lo, math.min(hi, math.floor((tonumber(v) or base) + 0.5)))
  ns.db.textSize = v
  ns.db.textScale = v / base
  if O.built then O.textText:SetText(tostring(v)) end
  ns.ApplyTextScale()
end

function O.SetPageBrightness(v)
  local W = ns.Window
  v = math.max(W.MIN_BRIGHTNESS, math.min(W.MAX_BRIGHTNESS, tonumber(v) or W.DEFAULT_BRIGHTNESS))
  v = math.floor(v / STEP + 0.5) * STEP
  ns.db.pageBrightness = v
  W:ApplyPageBrightness()
  if O.built then
    O.brightSlider:Set(v)
    O.brightText:SetText(string.format("%d%%", math.floor(v * 100 + 0.5)))
  end
end

function O.SetSimpleOpacity(v)
  local W = ns.Window
  v = math.max(W.MIN_OPACITY, math.min(W.MAX_OPACITY, tonumber(v) or W.DEFAULT_OPACITY))
  v = math.floor(v / STEP + 0.5) * STEP
  ns.db.simpleBgOpacity = v
  W:ApplySimpleOpacity()
  if O.built then
    O.opacitySlider:Set(v)
    O.opacityText:SetText(string.format("%d%%", math.floor(v * 100 + 0.5)))
  end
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
  if ns.db.djOpen then wipe(ns.db.djOpen) end
  for _, t in ipairs({
    ns.Items, ns.Quests, ns.Npcs, ns.ZonesTab, ns.FactionsTab, ns.SetsTab,
    ns.Professions, ns.Classes, ns.Trainers, ns.Inspector,
  }) do
    if t and t.tree then t.tree:Rebuild() end
    if t and t.detail and t.detail.tree then t.detail.tree:Rebuild() end
  end
  if ns.Dungeons and ns.Dungeons.list then ns.Dungeons:BuildTree() end
  ns:Print(ns.T("all groups and sections are back to their starting fold."))
end

ns.Window:RegisterTab("options", "Options", function(content)
  return O:Build(content)
end)
