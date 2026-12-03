local ADDON, ns = ...

local W = { tabs = {}, order = {} }
ns.Window = W

-- 0.17: the window is an open book. A leather cover (gold tooling, brass
-- corner guards) holds two parchment pages split by the spine in the very
-- middle; the tabs are silk ribbon bookmarks hanging over the top of the
-- pages. The list of every tab fills the left page and its entry the right
-- one (ns.LIST_W, ns.SPINE_GAP).
--
-- The book has one size. It is laid out once, so cover, spine and pages
-- never stretch; the corner grip (and Options > Scale) scales it evenly.
--
-- Layout, in the book's own pixels:
local WIDTH, HEIGHT = 1060, 660
local SIDE, TOP, BOTTOM = 18, 56, 30   -- cover showing around the pages
local PAGE_W = (WIDTH - 2 * SIDE) / 2  -- 512: one parchment tile across
local PAGE_H = HEIGHT - TOP - BOTTOM
local OUTER, GUTTER = 16, 18           -- page margins: outer edge, at the spine
local RIBBON_ROOM = 40                 -- page top kept for the ribbons
local FOOT = 12                        -- page bottom margin
local TILE = 512                       -- ParchmentTile's own size
local MIN_SCALE, MAX_SCALE = 0.7, 1.4  -- as Options > Scale
W.WIDTH, W.HEIGHT, W.MIN_SCALE, W.MAX_SCALE = WIDTH, HEIGHT, MIN_SCALE, MAX_SCALE
-- Every tab's list fills the left page up to the spine's gutter; the entry
-- starts as far past the spine: the two come out the same width (478).
ns.LIST_W = PAGE_W - OUTER - GUTTER
ns.SPINE_GAP = 2 * GUTTER

-- Ribbons: the 128 x 256 silk drawn RIBBON_W wide, the same scale both
-- ways; only its lower end shows (cropped, never squeezed).
local RIBBON_W = 72 -- twelve tabs across the book: eleven from the left, Options at the right
local RIBBON_S = RIBBON_W / 128
local RIBBON_LEN, RIBBON_LEN_ON = 38, 48  -- how far a ribbon hangs (the open tab's longer)
local RIBBON_STEP = RIBBON_W + 6
local RIBBON_NOTCH = 22 * RIBBON_S        -- the V cut at its end
-- Tabs anchored from the right end of the row.
local RIGHT_TABS = { options = true }
local RIBBON_TINT = {
  items = { 0.62, 0.14, 0.10 }, quests = { 0.22, 0.40, 0.18 }, npcs = { 0.18, 0.30, 0.56 },
  zones = { 0.14, 0.42, 0.40 }, factions = { 0.42, 0.24, 0.52 }, sets = { 0.64, 0.46, 0.10 },
  professions = { 0.66, 0.32, 0.10 }, dungeons = { 0.40, 0.08, 0.12 }, inspector = { 0.26, 0.33, 0.42 },
  options = { 0.34, 0.31, 0.28 },
}
local DEFAULT_TINT = { 0.45, 0.30, 0.18 }

local TITLE = "Archivum"
local SUBTITLE = "Comitê da Tocha"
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
-- 14x14, the same scale both ways.
local function iconText(path)
  return "|T" .. path .. ":14:14:0:0:64:64:5:59:5:59|t "
end

-- Each tab module registers itself: builder(contentFrame) returns an api table
-- that may define onShow().
function W:RegisterTab(key, label, builder, icon)
  self.tabs[key] = { key = key, label = label, build = builder, icon = icon }
  self.order[#self.order + 1] = key
end

function W:ResetPosition()
  if ns.db then ns.db.size, ns.db.pos = nil, nil end
  if not self.frame then return end
  self.frame:ClearAllPoints()
  self.frame:SetPoint("CENTER")
end

-- ---------------------------------------------------------------------------
-- The book's art

local function tex(parent, layer, sub)
  return parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
end

-- A soft shade of `color` fading from `alpha` at one side to nothing, on
-- the anchors given (a gradient: it stretches with no loss).
local function fade(parent, layer, sub, orient, from, to, color, points)
  if not CreateColor then return end
  local t = tex(parent, layer, sub)
  for _, p in ipairs(points) do t:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
  t:SetColorTexture(1, 1, 1, 1)
  local c = color
  local a, b = CreateColor(c[1], c[2], c[3], from), CreateColor(c[1], c[2], c[3], to)
  if not pcall(t.SetGradient, t, orient, a, b) then t:Hide() end
  return t
end

-- The leather cover: tiled hide, darker towards its rim, a gold tooled line.
local function drawCover(f)
  local hide = tex(f, "BACKGROUND", -8)
  hide:SetAllPoints()
  hide:SetTexture(ns.TEX.leather, "REPEAT", "REPEAT")
  hide:SetHorizTile(true)
  hide:SetVertTile(true)
  ns.Vignette(f, 0, 26, 0.55, { 0.08, 0.04, 0.015 })
  local gold = { 0.84, 0.67, 0.31, 0.6 }
  for _, s in ipairs({
    { "TOPLEFT", 9, -9, "TOPRIGHT", -9, -9, "h" }, { "BOTTOMLEFT", 9, 9, "BOTTOMRIGHT", -9, 9, "h" },
    { "TOPLEFT", 9, -9, "BOTTOMLEFT", 9, 9, "w" }, { "TOPRIGHT", -9, -9, "BOTTOMRIGHT", -9, 9, "w" },
  }) do
    local t = tex(f, "BACKGROUND", 2)
    t:SetPoint(s[1], s[2], s[3])
    t:SetPoint(s[4], s[5], s[6])
    if s[7] == "h" then t:SetHeight(1) else t:SetWidth(1) end
    t:SetColorTexture(gold[1], gold[2], gold[3], gold[4])
  end
end

-- One page: the parchment tile at its own size (texture coordinates, so the
-- right page can start elsewhere in the tile and not repeat the left one),
-- shaded where it curves into the spine and along its other edges.
local SHADE = { 0.27, 0.15, 0.05 }
local function drawPage(f, left)
  local x = left and SIDE or (SIDE + PAGE_W)
  local p = tex(f, "BORDER", 0)
  p:SetPoint("TOPLEFT", x, -TOP)
  p:SetSize(PAGE_W, PAGE_H)
  p:SetTexture(ns.TEX.parchment, "REPEAT", "REPEAT")
  local u, v = left and 0 or 0.37, left and 0 or 0.41
  p:SetTexCoord(u, u + PAGE_W / TILE, v, v + PAGE_H / TILE)
  -- A band `w` px wide along one side of the page, darkest at that side.
  local function band(side, w, alpha, sub)
    local other = side == "LEFT" and "RIGHT" or "LEFT"
    -- HORIZONTAL gradients run from the left (first colour) to the right
    local from, to = alpha, 0
    if side == "RIGHT" then from, to = 0, alpha end
    fade(f, "BORDER", sub, "HORIZONTAL", from, to, SHADE, {
      { "TOP" .. side, p, "TOP" .. side, 0, 0 },
      { "BOTTOM" .. other, p, "BOTTOM" .. side, side == "LEFT" and w or -w, 0 },
    })
  end
  local spine = left and "RIGHT" or "LEFT"
  local outer = left and "LEFT" or "RIGHT"
  -- into the spine: a wide soft curve and a narrow deep fold
  band(spine, 90, 0.30, 3)
  band(spine, 22, 0.32, 3)
  -- the outer edge and the top and bottom
  band(outer, 40, 0.20, 2)
  band(outer, 10, 0.25, 2)
  fade(f, "BORDER", 2, "VERTICAL", 0, 0.16, SHADE, { { "TOPLEFT", p, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", p, "TOPRIGHT", 0, -26 } })
  fade(f, "BORDER", 2, "VERTICAL", 0.16, 0, SHADE, { { "TOPLEFT", p, "BOTTOMLEFT", 0, 26 }, { "BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0 } })
  -- the edges of the leaves under it, on the outer side
  for k = 1, 3 do
    local e = tex(f, "BORDER", 4)
    e:SetWidth(1)
    e:SetPoint("TOP" .. outer, p, "TOP" .. outer, (left and 1 or -1) * 2 * k, -k)
    e:SetPoint("BOTTOM" .. outer, p, "BOTTOM" .. outer, (left and 1 or -1) * 2 * k, k)
    e:SetColorTexture(0.59, 0.45, 0.24, 0.35)
  end
  return p
end

-- Brass guards over the cover's corners: one 64 px texture, flipped.
local CORNER = 48
local function drawCorners(holder)
  for _, c in ipairs({ { "TOPLEFT", 0, 1, 0, 1 }, { "TOPRIGHT", 1, 0, 0, 1 },
                       { "BOTTOMLEFT", 0, 1, 1, 0 }, { "BOTTOMRIGHT", 1, 0, 1, 0 } }) do
    local t = tex(holder, "OVERLAY", 5)
    t:SetSize(CORNER, CORNER)
    t:SetPoint(c[1])
    t:SetTexture(ns.TEX.corner)
    t:SetTexCoord(c[2], c[3], c[4], c[5])
  end
end

-- ---------------------------------------------------------------------------
-- Ribbon tabs

local function newRibbon(f, key, text, icon)
  local b = CreateFrame("Button", nil, f)
  b:SetWidth(RIBBON_W)
  b.key = key
  local tint = RIBBON_TINT[key] or DEFAULT_TINT
  b.silk = tex(b, "ARTWORK", 0)
  b.silk:SetAllPoints()
  b.silk:SetTexture(ns.TEX.ribbon)
  -- where it slips out from under the cover
  b.tuck = tex(b, "ARTWORK", 2)
  b.tuck:SetPoint("TOPLEFT")
  b.tuck:SetPoint("TOPRIGHT")
  b.tuck:SetHeight(3)
  b.tuck:SetColorTexture(0, 0, 0, 0.35)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.label:SetJustifyH("CENTER")
  b.label:SetWordWrap(false)
  b.label:SetText(text)
  b.label:SetShadowColor(0, 0, 0, 0.8)
  b.label:SetShadowOffset(1, -1)

  local hover = false
  function b:Paint()
    local len = self.lit and RIBBON_LEN_ON or RIBBON_LEN
    self:SetHeight(len)
    -- the lower `len` px of the silk at its drawn scale
    self.silk:SetTexCoord(0, 1, 1 - len / RIBBON_S / 256, 1)
    local k = (self.lit and 1.12 or 0.86) * (hover and 1.12 or 1)
    self.silk:SetVertexColor(math.min(1, tint[1] * k), math.min(1, tint[2] * k), math.min(1, tint[3] * k))
    -- the label sits in the ribbon's full width, above the notch
    self.label:ClearAllPoints()
    self.label:SetPoint("LEFT", self, "TOPLEFT", 4, -(len - RIBBON_NOTCH) / 2 - 1)
    self.label:SetPoint("RIGHT", self, "TOPRIGHT", -4, -(len - RIBBON_NOTCH) / 2 - 1)
    local c = self.lit and { 1, 0.93, 0.72 } or { 0.92, 0.84, 0.66 }
    self.label:SetTextColor(c[1], c[2], c[3])
  end
  function b:SetLit(on)
    self.lit = on and true or false
    self:Paint()
  end
  b:SetScript("OnEnter", function(self)
    hover = true
    self:Paint()
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText((icon and iconText(icon) or "") .. text)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    hover = false
    self:Paint()
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function()
    if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    W:SelectTab(key)
  end)
  b:Paint()
  return b
end

-- ---------------------------------------------------------------------------
-- Scale grip: drag the corner and the whole book scales evenly, its top-left
-- corner staying where it is. The scale is saved (Options > Scale shows it).

local function clampScale(s) return math.max(MIN_SCALE, math.min(MAX_SCALE, s)) end

-- f: the book (what scales); holder: the frame the grip is drawn on.
function W:AddScaleGrip(f, holder)
  local g = CreateFrame("Button", nil, holder or f)
  g:SetSize(16, 16)
  g:SetPoint("BOTTOMRIGHT", -CORNER + 6, 7)
  g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  local pct = g:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  pct:SetPoint("RIGHT", g, "LEFT", -4, 0)
  self.scaleText = pct
  local L, T -- the book's top-left, in UIParent units, while dragging
  local function follow()
    local es = UIParent:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx / es, cy / es
    -- the scale that puts the corner under the cursor, the same both ways
    local s = clampScale(math.min((cx - L) / WIDTH, (T - cy) / HEIGHT))
    f:SetScale(s)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", L / s, T / s)
    W:ShowScale()
  end
  g:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" or (ns.db and ns.db.locked) then return end
    local s = f:GetScale()
    L, T = f:GetLeft() * s, f:GetTop() * s
    g:SetScript("OnUpdate", follow)
  end)
  g:SetScript("OnMouseUp", function()
    if not g:GetScript("OnUpdate") then return end
    g:SetScript("OnUpdate", nil)
    local s = f:GetScale()
    if ns.db then
      ns.db.scale = math.floor(s * 100 + 0.5) / 100
      ns.db.pos = { "TOPLEFT", "BOTTOMLEFT", L / s, T / s }
    end
    if ns.Options and ns.Options.built and ns.Options.Refresh then ns.Options:Refresh() end
  end)
  g:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Drag to scale the book"))
    GameTooltip:AddLine(ns.T("It keeps its shape; Options > Reset size and position restores it."), 0.64, 0.60, 0.52, true)
    GameTooltip:Show()
  end)
  g:SetScript("OnLeave", ns.HideTooltip)
  self.grip = g
end

function W:ShowScale()
  if self.scaleText and self.frame then
    self.scaleText:SetText(string.format("%d%%", math.floor(self.frame:GetScale() * 100 + 0.5)))
  end
end

function W:ResetSize()
  if ns.db then ns.db.size, ns.db.scale = nil, nil end
  self:ApplySettings()
end

-- ---------------------------------------------------------------------------

function W:Create()
  if self.frame then return end

  local f = CreateFrame("Frame", "ArchivumFrame", UIParent)
  f:SetSize(WIDTH, HEIGHT)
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
  f.book = true
  self.frame = f
  self:ApplySettings()
  f:HookScript("OnHide", function()
    if ns.Options and ns.Options.built then ns.Options:StopCapture() end
  end)

  drawCover(f)
  drawPage(f, true)
  drawPage(f, false)
  -- the spine: the fold line where the pages meet
  local spine = tex(f, "BORDER", 6)
  spine:SetWidth(2)
  spine:SetPoint("TOP", f, "TOPLEFT", SIDE + PAGE_W, -TOP)
  spine:SetPoint("BOTTOM", f, "BOTTOMLEFT", SIDE + PAGE_W, BOTTOM)
  spine:SetColorTexture(0.24, 0.13, 0.05, 0.9)

  -- Things over the pages and ribbons: corner guards, title, close, grip.
  local top = CreateFrame("Frame", nil, f)
  top:SetAllPoints()
  top:SetFrameLevel(f:GetFrameLevel() + 30)
  drawCorners(top)

  local slot = ns.CrestSlot(top, 40)
  slot:SetPoint("TOPLEFT", 40, -8)
  slot:EnableMouse(true)
  slot:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Archivum")
    GameTooltip:AddLine(SUBTITLE, 0.64, 0.60, 0.52)
    GameTooltip:Show()
  end)
  slot:SetScript("OnLeave", ns.HideTooltip)
  local title = top:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  pcall(title.SetFont, title, ns.MORPHEUS, 20, "")
  title:SetPoint("LEFT", slot, "RIGHT", 10, 1)
  title:SetText(TITLE)
  title:SetTextColor(0.92, 0.76, 0.40)
  title:SetShadowColor(0, 0, 0, 1)
  title:SetShadowOffset(1, -1)
  local close = ns.TryTemplate("Button", nil, top, "UIPanelCloseButton")
    or ns.FlatButton(top, "X", 26, 24, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", -CORNER + 10, -12)
  close:SetScript("OnClick", function() f:Hide() end)
  f.CloseButton = close
  -- 0.16: Search everything in the title band.
  if ns.TopSearch then ns.TopSearch:Attach(top, WIDTH / 2 - 115, -18) end

  -- Status along the bottom of the cover.
  self.statusText = top:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.statusText:SetPoint("BOTTOMLEFT", CORNER + 4, 10)
  self.hintText = top:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.hintText:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
  self:RefreshHint()
  self:AddScaleGrip(f, top)
  self:ShowScale()

  -- Ribbons hang from under the cover over the top of the pages, left to
  -- right; Options on its own at the right end. Each tab's content fills
  -- both pages below them.
  local ribbons = CreateFrame("Frame", nil, f)
  ribbons:SetAllPoints()
  ribbons:SetFrameLevel(f:GetFrameLevel() + 20)
  local tabs, n = {}, 0
  for i, key in ipairs(self.order) do
    local tab = self.tabs[key]
    local text = ns.T(tab.label)
    local icon = tab.icon or TAB_ICON[key]
    -- 0.17: ribbons are narrow: the name only (the icon goes in its tooltip)
    local btn = newRibbon(ribbons, key, text, icon)
    if RIGHT_TABS[key] then
      btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(SIDE + 22), -TOP + 4)
    else
      btn:SetPoint("TOPLEFT", f, "TOPLEFT", SIDE + 22 + n * RIBBON_STEP, -TOP + 4)
      n = n + 1
    end
    tabs[i] = btn
    tab.button = btn
    tab.index = i

    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", SIDE + OUTER, -(TOP + RIBBON_ROOM))
    content:SetPoint("BOTTOMRIGHT", -(SIDE + OUTER), BOTTOM + FOOT)
    content:SetFrameLevel(f:GetFrameLevel() + 5)
    content:Hide()
    tab.content = content
  end
  f.Tabs = tabs
  f.numTabs = #tabs
end

-- Scale, Escape-to-close (the Options tab); the position lock is checked on drag.
function W:ApplySettings()
  local f = self.frame
  if not f or not ns.db then return end
  f:SetScale(clampScale(ns.db.scale or 1))
  self:ShowScale()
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
  -- Tell the tab being left (the Options tab stops listening for a new key).
  local prev = self.current and self.tabs[self.current]
  if prev and self.current ~= key and prev.api and prev.api.onHide then prev.api.onHide() end
  for k, tab in pairs(self.tabs) do
    local on = (k == key)
    tab.content:SetShown(on)
    tab.button:SetLit(on)
  end
  local tab = self.tabs[key]
  if not tab.api then
    tab.api = tab.build(tab.content) or {}
    -- 0.17: what was written for the old dark list panes, in ink on the page.
    ns.InkPage(tab.content)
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
