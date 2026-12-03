local ADDON, ns = ...
local C = ns.C

local W = { tabs = {}, order = {} }
ns.Window = W

local WIDTH, HEIGHT = 960, 640
-- Tabs sit under the title bar, right of the crest; content starts under them
-- and ends above the status line.
-- The crest is 83 px (64 + 30%) from x = -8, so its right edge is at 75: the
-- first tab starts there and just touches it.
local CREST = 83
local TAB_LEFT, TAB_BOTTOM = -8 + CREST, 62
-- The tabs are drawn a little larger than the template (art, icon and text
-- scaled together, the same both ways). Their anchor offsets are given in
-- their own scale, so window distances are divided by it.
local TAB_SCALE = 1.15
local CONTENT_TOP, CONTENT_BOTTOM = 64, 26
-- Tabs anchored from the right edge, rightmost first.
local RIGHT_ORDER = { "options" }
local RIGHT_TABS = { options = 1 }
local TITLE = "Archivum  ·  Comitê da Tocha"
-- A small icon before each tab's name: what the tab holds.
local I = "Interface\\Icons\\"
local TAB_ICON = {
  items = I .. "INV_Misc_Bag_08", quests = I .. "INV_Misc_Note_01", npcs = I .. "INV_Misc_Head_Human_01",
  zones = I .. "INV_Misc_Map_01", factions = I .. "INV_BannerPVP_02",
  professions = I .. "Trade_BlackSmithing", dungeons = I .. "INV_Misc_Bone_HumanSkull_01",
  inspector = I .. "INV_Misc_Spyglass_03", options = I .. "INV_Misc_Gear_01",
  sets = I .. "INV_Sword_39", -- Thunderfury, Blessed Blade of the Windseeker
}
-- 64px icons with a border: crop to the picture (5..59) and draw it at
-- 16x16, the same scale both ways.
local function iconText(path)
  return "|T" .. path .. ":16:16:0:0:64:64:5:59:5:59|t "
end

-- Each tab module registers itself: builder(contentFrame) returns an api table
-- that may define onShow().
function W:RegisterTab(key, label, builder, icon)
  self.tabs[key] = { key = key, label = label, build = builder, icon = icon }
  self.order[#self.order + 1] = key
end

function W:ResetPosition()
  if ns.db then ns.db.size = nil end
  if not self.frame then return end
  self.frame:SetSize(WIDTH, HEIGHT)
  self.frame:ClearAllPoints()
  self.frame:SetPoint("CENTER")
end

-- The window: Blizzard's portrait frame (metal rim, rivets, title bar and
-- close button) when the client has it, the flat 0.3 panel otherwise.
local function makeFrame()
  local f = ns.TryTemplate("Frame", "ArchivumFrame", UIParent, "PortraitFrameTemplate")
  if f then
    if f.SetTitle then
      f:SetTitle(TITLE)
    elseif f.TitleText then
      f.TitleText:SetText(TITLE)
    end
    -- Our crest goes in an item-slot square instead of the round portrait:
    -- hide the portrait and swap the ringed corner for the square one.
    if f.PortraitContainer then f.PortraitContainer:Hide() end
    if f.portrait then f.portrait:Hide() end
    if f.NineSlice and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
      pcall(NineSliceUtil.ApplyLayoutByName, f.NineSlice, "ButtonFrameTemplateNoPortrait")
    end
    f.templated = true
    return f
  end

  f = ns.Panel(UIParent, C.bg, C.border, "ArchivumFrame")
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOP", 0, -8)
  title:SetText(TITLE)
  local close = ns.TryTemplate("Button", nil, f, "UIPanelCloseButton")
    or ns.FlatButton(f, "X", 26, 24, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", 2, 2)
  f.CloseButton = close
  return f
end

function W:Create()
  if self.frame then return end

  local f = makeFrame()
  local size = ns.db and ns.db.size
  f:SetSize(size and size[1] or WIDTH, size and size[2] or HEIGHT)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(fr) if not (ns.db and ns.db.locked) then fr:StartMoving() end end)
  f:SetScript("OnDragStop", function(fr)
    fr:StopMovingOrSizing()
    local p, _, rp, x, y = fr:GetPoint()
    if ns.db then ns.db.pos = { p, rp, x, y } end
  end)
  f:ClearAllPoints()
  local pos = ns.db and ns.db.pos
  if pos then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    f:SetPoint("CENTER")
  end
  self.frame = f
  self:ApplySettings()
  f:HookScript("OnHide", function()
    if ns.Options and ns.Options.built then ns.Options:StopCapture() end
  end)
  ns.AddGrain(f, 0.25, "BACKGROUND")
  self:AddResizeGrip(f)

  -- Crest in an item slot, over the frame's top-left corner.
  local slot = ns.CrestSlot(f, CREST)
  slot:SetPoint("TOPLEFT", -8, 10)
  -- Above the border art (the NineSlice is a child frame drawn high).
  local top = f:GetFrameLevel()
  if f.NineSlice then top = math.max(top, f.NineSlice:GetFrameLevel()) end
  slot:SetFrameLevel(top + 10)
  slot:EnableMouse(true)
  slot:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Archivum")
    GameTooltip:AddLine("Comitê da Tocha", 0.64, 0.60, 0.52)
    GameTooltip:Show()
  end)
  slot:SetScript("OnLeave", ns.HideTooltip)
  -- 0.16: Search everything in the title bar, beside the crest.
  if ns.TopSearch then ns.TopSearch:Attach(f, TAB_LEFT + 6) end


  -- Status line along the bottom edge.
  self.statusText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.statusText:SetPoint("BOTTOMLEFT", 14, 9)
  self.hintText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.hintText:SetPoint("BOTTOMRIGHT", -14, 9)
  self:RefreshHint()

  -- Tabs along the top, under the title bar and right of the crest
  -- (PanelTopTabButtonTemplate), and their content frames.
  -- Options sits on its own at the right end of the row; the rest run left
  -- to right from the crest. A tab may carry an icon (tab.icon, a texture).
  local tabs = {}
  local prev
  local rightBtn = {}
  for i, key in ipairs(self.order) do
    local tab = self.tabs[key]
    local text = ns.T(tab.label)
    local icon = tab.icon or TAB_ICON[key]
    if icon then text = iconText(icon) .. text end
    -- Options sits apart, at the right end of the row.
    local right = RIGHT_TABS[key] ~= nil
    local btn = ns.TryTemplate("Button", "ArchivumFrameTab" .. i, f, "PanelTopTabButtonTemplate")
    if btn then
      btn:SetID(i)
      btn:SetText(text)
      if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, btn, 0) end
      btn:SetScript("OnClick", function()
        if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
        W:SelectTab(key)
      end)
      if right then
        rightBtn[key] = btn
      elseif not prev then
        btn:SetPoint("BOTTOMLEFT", f, "TOPLEFT", TAB_LEFT / TAB_SCALE, -TAB_BOTTOM / TAB_SCALE)
      else
        btn:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 3, 0)
      end
      btn.templated = true
    else
      btn = ns.FlatButton(f, text, 96, 28, function() W:SelectTab(key) end)
      if right then
        rightBtn[key] = btn
      elseif not prev then
        btn:SetPoint("BOTTOMLEFT", f, "TOPLEFT", TAB_LEFT / TAB_SCALE, -TAB_BOTTOM / TAB_SCALE)
      else
        btn:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 4, 0)
      end
    end
    btn:SetScale(TAB_SCALE)
    if not right then prev = btn end
    tabs[i] = btn
    tab.button = btn
    tab.index = i

    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 10, -CONTENT_TOP)
    content:SetPoint("BOTTOMRIGHT", -8, CONTENT_BOTTOM)
    content:Hide()
    tab.content = content
  end
  -- The right-hand group, right to left (RIGHT_TABS order).
  local anchor
  for _, key in ipairs(RIGHT_ORDER) do
    local btn = rightBtn[key]
    if btn then
      if anchor then
        btn:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -3, 0)
      else
        btn:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -24 / TAB_SCALE, -TAB_BOTTOM / TAB_SCALE)
      end
      anchor = btn
    end
  end
  f.Tabs = tabs
  f.numTabs = #tabs
  self.rightTab = anchor
  self:FitTabs()
  f:HookScript("OnSizeChanged", function() W:FitTabs() end)
end

-- The tab row runs from the crest to the Options tab. When the window (or a
-- longer translation) leaves too little room, every tab gets the same
-- narrower width (the template shortens its label); otherwise each takes its
-- natural width.
function W:FitTabs()
  local f = self.frame
  if not (f and f.Tabs and PanelTemplates_TabResize) then return end
  local left = {}
  for _, key in ipairs(self.order) do
    local tab = self.tabs[key]
    if tab.button and tab.button.templated and not RIGHT_TABS[key] then left[#left + 1] = tab.button end
  end
  if #left == 0 then return end
  for _, b in ipairs(left) do pcall(PanelTemplates_TabResize, b, 0) end
  -- In window units: a tab's own width times its scale.
  local S = TAB_SCALE
  local rightW = self.rightTab and self.rightTab:GetWidth() * S or 0
  local room = f:GetWidth() - TAB_LEFT - 24 - rightW - 8 - 3 * S * (#left - 1)
  local need = 0
  for _, b in ipairs(left) do need = need + b:GetWidth() * S end
  self.tabsSqueezed = need > room
  if need > room then
    local each = math.floor(room / #left / S)
    for _, b in ipairs(left) do pcall(PanelTemplates_TabResize, b, 0, each) end
    -- The template won't draw a tab narrower than its side art, so a very
    -- narrow window would push the row under the right-hand tabs. Raise the
    -- minimum width to what the squeezed row really takes.
    local got = 0
    for _, b in ipairs(left) do got = got + b:GetWidth() * S end
    if got > room + 0.5 then self:RaiseMinWidth(math.ceil(f:GetWidth() + got - room)) end
  end
end

-- Drag the bottom-right corner to resize; lists and panes follow (they are
-- anchored to the window's edges). The size is saved.
local MIN_W, MIN_H, MAX_W, MAX_H = 860, 560, 1700, 1150

local function applyBounds(f, minW)
  if f.SetResizeBounds then
    f:SetResizeBounds(minW, MIN_H, MAX_W, MAX_H)
  elseif f.SetMinResize then
    f:SetMinResize(minW, MIN_H)
    if f.SetMaxResize then f:SetMaxResize(MAX_W, MAX_H) end
  end
end

-- Only ever raises the minimum (FitTabs measures what the tab row needs);
-- a window already narrower than that grows to fit.
function W:RaiseMinWidth(w)
  local f = self.frame
  w = math.min(MAX_W, w)
  if not f then return end
  if w > (self.minW or MIN_W) then
    self.minW = w
    applyBounds(f, w)
  end
  if f:GetWidth() < self.minW then f:SetWidth(self.minW) end
end

function W:AddResizeGrip(f)
  f:SetResizable(true)
  applyBounds(f, self.minW or MIN_W)
  local g = CreateFrame("Button", nil, f)
  g:SetSize(16, 16)
  g:SetPoint("BOTTOMRIGHT", -4, 4)
  g:SetFrameLevel(f:GetFrameLevel() + 20)
  g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  g:SetScript("OnMouseDown", function(_, button)
    if button == "LeftButton" and not (ns.db and ns.db.locked) then f:StartSizing("BOTTOMRIGHT") end
  end)
  g:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    if ns.db then ns.db.size = { math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) } end
  end)
  g:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Drag to resize")
    GameTooltip:AddLine("Options > Reset position also restores the size.", 0.64, 0.60, 0.52)
    GameTooltip:Show()
  end)
  g:SetScript("OnLeave", ns.HideTooltip)
  self.grip = g
end

function W:ResetSize()
  if ns.db then ns.db.size = nil end
  if self.frame then self.frame:SetSize(WIDTH, HEIGHT) end
end

-- Scale, Escape-to-close (the Options tab); the position lock is checked on drag.
function W:ApplySettings()
  local f = self.frame
  if not f or not ns.db then return end
  f:SetScale(ns.db.scale or 1)
  local at
  for i, name in ipairs(UISpecialFrames) do
    if name == "ArchivumFrame" then at = i end
  end
  if ns.db.escClose ~= false then
    if not at then tinsert(UISpecialFrames, "ArchivumFrame") end
  elseif at then
    table.remove(UISpecialFrames, at)
  end
end

function W:RefreshHint()
  if not self.hintText then return end
  self.hintText:SetText("|cffffd100" .. ns.InspectText() .. "|r an item, quest, unit, NPC or object to inspect it")
end

-- Data library and Questie status now live in the Options tab (Data); the
-- window only says when there is no data at all.
function W:RefreshQuestie()
  if ns.Options and ns.Options.RefreshData then ns.Options:RefreshData() end
end

-- 0.16: the first-open warm-up's progress, else why there is no data (the
-- reason itself, not only "see Options").
function W:SetStatus()
  if not self.statusText then return end
  local warm = ns.Data and ns.Data:WarmUpState()
  if warm and warm.running then
    self.statusText:SetText(string.format("%s %s... (%d/%d)", ns.T("Preparing Archivum:"), ns.T(warm.label),
      warm.step, warm.total))
    return
  end
  local problem = ns.Data and ns.Data:Problem()
  self.statusText:SetText(problem and ("|cffff6060" .. problem .. "|r") or "")
end

function W:SelectTab(key)
  if not self.tabs[key] then key = self.order[1] end
  local f = self.frame
  -- Tell the tab being left (the Options tab stops listening for a new key).
  local prev = self.current and self.tabs[self.current]
  if prev and self.current ~= key and prev.api and prev.api.onHide then prev.api.onHide() end
  for k, tab in pairs(self.tabs) do
    local on = (k == key)
    tab.content:SetShown(on)
    if not tab.button.templated then
      local fill = on and C.select or C.panel
      local tc = on and C.gold or C.text
      tab.button:SetBackdropColor(fill[1], fill[2], fill[3], 1)
      tab.button.label:SetTextColor(tc[1], tc[2], tc[3])
    end
  end
  local tab = self.tabs[key]
  if tab.button.templated and PanelTemplates_SetTab then
    pcall(PanelTemplates_SetTab, f, tab.index)
  end
  if not tab.api then
    tab.api = tab.build(tab.content) or {}
  end
  if tab.api.onShow then tab.api.onShow() end
  if ns.db then ns.db.tab = key end
  self.current = key
  -- The 3D preview follows whatever this tab is showing (or closes).
  if ns.Preview then ns.Preview:OnTab(key) end
end

function W:Show(key)
  -- Opening the window is a good moment to retry a ForeverDB that failed to load.
  if ns.Data then ns.Data:Retry() end
  self:Create()
  self:RefreshQuestie()
  self.frame:Show()
  self:SelectTab(key or (ns.db and ns.db.tab) or "items")
  -- 0.16: the first open of a session loads and indexes everything.
  W.onWarmUp = W.onWarmUp or function() W:SetStatus() end
  if ns.Data then ns.Data:WarmUp(W.onWarmUp) end
  self:SetStatus()
end

function W:Toggle()
  if self.frame and self.frame:IsShown() then
    self.frame:Hide()
  else
    self:Show()
  end
end
