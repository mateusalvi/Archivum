local ADDON, ns = ...
local C = ns.C

-- 0.16: the width of every tab's list pane (the tree on the left), the same
-- on all tabs so the page beside it never jumps when you switch.
-- 0.16.1 (the book): the list fills the left page and the entry the right
-- one; SPINE_GAP is the room between them, across the spine (Window.lua
-- lays the book out so both come out the same width).
ns.LIST_W = 478
ns.SPINE_GAP = 36

local BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8X8",
  edgeFile = "Interface\\Buttons\\WHITE8X8",
  edgeSize = 1,
}

local PLUS = "Interface\\Buttons\\UI-PlusButton-Up"
local MINUS = "Interface\\Buttons\\UI-MinusButton-Up"

-- ---------------------------------------------------------------------------
-- Native art. The client's own atlases and files are used when it has them
-- (checked once each, /archivum selftest lists them); our flat look otherwise.
local atlasCache, fileCache = {}, {}

function ns.AtlasInfo(name)
  local hit = atlasCache[name]
  if hit == nil then
    hit = false
    if C_Texture and C_Texture.GetAtlasInfo then
      local ok, info = pcall(C_Texture.GetAtlasInfo, name)
      if ok and type(info) == "table" and (info.file or info.filename) then hit = info end
    end
    atlasCache[name] = hit
  end
  return hit or nil
end

local probe
function ns.HasFile(path)
  local hit = fileCache[path]
  if hit == nil then
    probe = probe or UIParent:CreateTexture(nil, "BACKGROUND")
    local ok = pcall(probe.SetTexture, probe, path)
    local fid = ok and probe.GetTextureFileID and probe:GetTextureFileID()
    hit = ok and (not probe.GetTextureFileID or (tonumber(fid) or 0) > 0) or false
    probe:SetTexture(nil)
    fileCache[path] = hit
  end
  return hit
end

-- An atlas drawn across a frame wider than the art: the two caps keep their
-- width, the middle stretches (the Auction House buttons are 136px wide).
-- s = ns.Slice3(frame, layer, sub); s:Paint(atlas, inset) returns false
-- (and hides) when the client lacks the atlas.
function ns.Slice3(frame, layer, sub, blend)
  local s = {}
  for i = 1, 3 do
    s[i] = frame:CreateTexture(nil, layer, nil, sub)
    if blend then s[i]:SetBlendMode(blend) end
    s[i]:Hide()
  end
  function s:Paint(atlas, left, top, right, bottom, cap)
    local info = atlas and ns.AtlasInfo(atlas)
    if not info then
      self:Hide()
      return false
    end
    return self:PaintFile(info.file or info.filename, info.leftTexCoord or 0, info.rightTexCoord or 1,
      info.topTexCoord or 0, info.bottomTexCoord or 1, (info.width and info.width > 0) and info.width or 136,
      left, top, right, bottom, cap)
  end
  -- The same from a plain file: its texture coords and the art's pixel width.
  function s:PaintFile(file, L, R, T, B, w, left, top, right, bottom, cap, mode)
    cap = cap or 10
    if mode then
      for i = 1, 3 do self[i]:SetBlendMode(mode) end
    end
    local cu = (R - L) * math.min(cap, w / 2) / w
    local l, m, r = self[1], self[2], self[3]
    for i = 1, 3 do
      self[i]:SetTexture(file)
      self[i]:ClearAllPoints()
      self[i]:Show()
    end
    l:SetTexCoord(L, L + cu, T, B)
    m:SetTexCoord(L + cu, R - cu, T, B)
    r:SetTexCoord(R - cu, R, T, B)
    l:SetPoint("TOPLEFT", frame, "TOPLEFT", left or 0, -(top or 0))
    l:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", left or 0, bottom or 0)
    l:SetWidth(cap)
    r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(right or 0), -(top or 0))
    r:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(right or 0), bottom or 0)
    r:SetWidth(cap)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT")
    m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    return true
  end
  -- 0.10.5: the atlas at its own height times `scale` (the same factor both
  -- ways, never squashed), its top `top` px below the frame's; only the
  -- middle stretches, sideways. Retail's newer atlases are drawn at 2x
  -- (the Auction House button is 272x64 for a 136x32 button): scale 0.5.
  -- Returns the height drawn, or false when the client lacks the atlas.
  function s:PaintNative(atlas, left, top, right, cap, mode, scale)
    local info = atlas and ns.AtlasInfo(atlas)
    if not info then
      self:Hide()
      return false
    end
    scale = scale or 1
    local w = ((info.width and info.width > 0) and info.width or 136) * scale
    local h = math.floor(((info.height and info.height > 0) and info.height or 20) * scale + 0.5)
    -- The atlas's own slicing, when it declares one: its side margins are
    -- the caps (at the same scale), so corners stay whole.
    local m = ns.AtlasMargins(info)
    if m then cap = math.max(m.left, m.right) * scale end
    cap = math.min(cap or 12, math.floor(w / 2))
    -- PaintFile maps `cap` screen px to cap / w of the art: w is the art's
    -- width on screen, so the caps keep the same scale as the height.
    self:PaintFile(info.file or info.filename, info.leftTexCoord or 0, info.rightTexCoord or 1,
      info.topTexCoord or 0, info.bottomTexCoord or 1, w, left, top, right, 0, cap, mode)
    local l, r = self[1], self[3]
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", frame, "TOPLEFT", left or 0, -(top or 0))
    l:SetSize(cap, h)
    r:ClearAllPoints()
    r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(right or 0), -(top or 0))
    r:SetSize(cap, h)
    return h
  end
  function s:Hide()
    for i = 1, 3 do self[i]:Hide() end
  end
  return s
end

-- An atlas's slice margins (atlas px), when the client declares them:
-- { left, top, right, bottom }, or nil. Field names vary by client build.
function ns.AtlasMargins(info)
  local sd = type(info) == "table" and (info.sliceData or info.slice or info.nineSlice) or nil
  if type(sd) ~= "table" then return nil end
  local l = tonumber(sd.marginLeft or sd.left or sd[1])
  local t = tonumber(sd.marginTop or sd.top or sd[2])
  local r = tonumber(sd.marginRight or sd.right or sd[3])
  local b = tonumber(sd.marginBottom or sd.bottom or sd[4])
  if not (l and r) or (l <= 0 and r <= 0) then return nil end
  return { left = l, top = t or 0, right = r, bottom = b or 0 }
end

-- The first atlas of the list the client has, or nil.
function ns.FirstAtlas(...)
  for i = 1, select("#", ...) do
    local a = select(i, ...)
    if a and ns.AtlasInfo(a) then return a end
  end
  return nil
end

-- A flat dark rectangle with a 1px border.
function ns.Panel(parent, bg, border, name)
  local f = CreateFrame("Frame", name, parent, "BackdropTemplate")
  f:SetBackdrop(BACKDROP)
  local b = bg or C.panel
  f:SetBackdropColor(b[1], b[2], b[3], 1)
  local e = border or C.border
  f:SetBackdropBorderColor(e[1], e[2], e[3], 1)
  f.noInk = true -- dark: its text stays light on a book page (ns.InkPage)
  return f
end

-- ---------------------------------------------------------------------------
-- 0.4.0 classic look. Blizzard's own templates where the client has them
-- (each one falls back to the flat 0.3 widget when it does not), plus
-- textures of ours in Media: ParchmentTile, MetalGrain and Crest.
-- 0.16: the parchment is a seamless 512 px tile (crumpled paper, lit from
-- the top left), repeated at its own size instead of one picture stretched
-- over the pane, which blurred it; the aged edges are drawn apart (Vignette).

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local TILE = 512 -- ParchmentTile's own size in pixels
ns.TEX = {
  parchment = MEDIA .. "ParchmentTile",
  grain = MEDIA .. "MetalGrain",
  crest = MEDIA .. "Crest",
  leather = MEDIA .. "LeatherTile", -- 256 px seamless (0.17, the book's cover)
  ribbon = MEDIA .. "Ribbon",       -- 128 x 256 white silk, tinted per tab
  ribbonTrim = MEDIA .. "RibbonTrim", -- 128 x 256 carved brown side trim + notch shadow
  corner = MEDIA .. "CornerGuard",  -- 64 px brass guard, top-left (flipped)
  goldLineH = MEDIA .. "GoldLineH",  -- 256 x 8 tooled gold line, soft (0.17, the cover)
  goldLineV = MEDIA .. "GoldLineV",  -- 8 x 256, the same upright
}
ns.MORPHEUS = "Fonts\\MORPHEUS.TTF"

-- CreateFrame with a template, or nil when the client lacks it.
function ns.TryTemplate(kind, name, parent, template)
  local ok, f = pcall(CreateFrame, kind, name, parent, template)
  if ok and f then return f end
  return nil
end

-- Fine brushed-metal grain over a frame (tiled, very light).
function ns.AddGrain(frame, alpha, layer)
  local t = frame:CreateTexture(nil, layer or "BORDER", nil, 7)
  t:SetPoint("TOPLEFT", 3, -3)
  t:SetPoint("BOTTOMRIGHT", -3, 3)
  t:SetTexture(ns.TEX.grain, "REPEAT", "REPEAT")
  t:SetHorizTile(true)
  t:SetVertTile(true)
  t:SetAlpha(alpha or 0.5)
  frame.grain = t
  return t
end

-- Dark recessed panel, as behind the quest log list.
function ns.Inset(parent)
  local f = ns.TryTemplate("Frame", nil, parent, "InsetFrameTemplate")
  if not f then f = ns.Panel(parent, C.bg, C.line) end
  ns.AddGrain(f, 0.35)
  f.noInk = true
  return f
end

-- Parchment tiled over a texture's anchors, at the tile's own size.
local function tilePaper(t)
  t:SetTexture(ns.TEX.parchment, "REPEAT", "REPEAT")
  t:SetHorizTile(true)
  t:SetVertTile(true)
end

-- Aged edges: a soft brown shade fading in from each side of `frame` (inset
-- by `inset` px). Gradients, so they stretch with no loss; nothing when the
-- client can't draw a gradient.
local AGED = { 0.36, 0.2, 0.05 }
function ns.Vignette(frame, inset, depth, alpha, color)
  inset, depth, alpha, color = inset or 3, depth or 48, alpha or 0.22, color or AGED
  if not CreateColor then return end
  local dark, clear = CreateColor(color[1], color[2], color[3], alpha), CreateColor(color[1], color[2], color[3], 0)
  -- side, its anchors, orientation, min colour (left / bottom), max colour.
  local sides = {
    { "TOPLEFT", inset, -inset, "BOTTOMLEFT", inset, inset, "w", "HORIZONTAL", dark, clear },
    { "TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", -inset, inset, "w", "HORIZONTAL", clear, dark },
    { "TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, "h", "VERTICAL", clear, dark },
    { "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, "h", "VERTICAL", dark, clear },
  }
  for _, s in ipairs(sides) do
    local t = frame:CreateTexture(nil, "BORDER", nil, 7)
    t:SetPoint(s[1], s[2], s[3])
    t:SetPoint(s[4], s[5], s[6])
    if s[7] == "w" then t:SetWidth(depth) else t:SetHeight(depth) end
    t:SetColorTexture(1, 1, 1, 1)
    if not pcall(t.SetGradient, t, s[8], s[9], s[10]) then t:Hide() end
  end
end

-- Inset with aged parchment inside. f.ink = true tells children to use dark ink.
function ns.Parchment(parent)
  local f = ns.TryTemplate("Frame", nil, parent, "InsetFrameTemplate")
  if not f then f = ns.Panel(parent, C.bg, C.line) end
  local t = f:CreateTexture(nil, "BORDER", nil, 6)
  t:SetPoint("TOPLEFT", 3, -3)
  t:SetPoint("BOTTOMRIGHT", -3, 3)
  tilePaper(t)
  -- Old scroll edges: three linear fades stacked make a curve, darkest at
  -- the rim (a wide aged tone, then closer in, then a narrow burnt edge);
  -- where two sides meet the corners darken more.
  ns.Vignette(f, 3, 150, 0.22, { 0.46, 0.26, 0.06 })
  ns.Vignette(f, 3, 60, 0.27, { 0.30, 0.16, 0.04 })
  ns.Vignette(f, 3, 16, 0.40, { 0.20, 0.10, 0.02 })
  f.paper = t
  f.ink = true
  return f
end

-- 0.16.1: a pane on one of the book's pages. The window draws the paper (both
-- pages, the spine), so the pane itself is bare: it only says its children
-- write in ink (TreeList picks that up from its parent).
function ns.Page(parent)
  local f = CreateFrame("Frame", nil, parent)
  f.ink = true
  f.page = true
  return f
end

-- 0.16.1: text first written for the old dark list panes, made readable on
-- the page: near-white text becomes ink, the game's gold a header ink, grey
-- the muted ink. Coloured text (quality, red warnings) is left alone, and so
-- are text on buttons with art (their own label), edit boxes, and lists
-- that paint their own rows (a TreeList or a row list: they have .rows).
-- 0.16.1 / 0.16.3: text first written for the old dark list panes, made
-- readable on the page: near-white text becomes ink, the game's gold a header
-- ink, grey the muted ink. Remembers each FontString's semantic role so
-- re-running InkPage flips between dark ink (70%-100% brightness) and warm
-- light text (40%-65% brightness).
local function isGold(r, g, b) return r > 0.9 and g > 0.6 and g < 0.9 and b < 0.35 end
local function inkFont(fs)
  if fs.keepColor then return end
  local role = fs.inkRole
  if not role then
    local r, g, b = fs:GetTextColor()
    if isGold(r, g, b) then
      role = "header"
    elseif r > 0.6 and g > 0.6 and b > 0.6 then
      role = "text"
    elseif math.abs(r - g) < 0.08 and math.abs(g - b) < 0.08 and r >= 0.3 then
      role = "muted"
    end
    fs.inkRole = role or false
  end
  if role then
    local col = ns.INK[role]
    fs:SetTextColor(col[1], col[2], col[3])
    fs:SetShadowOffset(0, 0)
  end
end
function ns.InkPage(frame)
  if not frame or frame.rows or frame.noInk then return end
  local kind = frame.GetObjectType and frame:GetObjectType()
  if kind == "EditBox" or kind == "Slider" then return end
  local own = frame.GetFontString and frame:GetFontString() -- a button's label
  for _, r in ipairs({ frame:GetRegions() }) do
    if r:GetObjectType() == "FontString" and r ~= own then inkFont(r) end
  end
  -- A button's art and its own label stay; a check box row's label (a font
  -- string of its own on the row) is inked above.
  if kind == "Button" or kind == "CheckButton" then return end
  for _, c in ipairs({ frame:GetChildren() }) do ns.InkPage(c) end
end

-- Classic tooltip box (dark blue, silver rim).
function ns.TooltipPanel(parent)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  f:SetBackdropColor(0.04, 0.04, 0.11, 0.96)
  f:SetBackdropBorderColor(0.75, 0.75, 0.75, 1)
  f.noInk = true
  return f
end

-- Small dialog box (the Filters popup): dark with the gold dialog border.
function ns.DialogPanel(parent)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
  })
  -- The dialog background is see-through; a solid layer under it keeps the
  -- page behind from showing through the popup.
  local solid = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  solid:SetPoint("TOPLEFT", 6, -6)
  solid:SetPoint("BOTTOMRIGHT", -6, 6)
  solid:SetColorTexture(0.04, 0.04, 0.04, 1)
  f.noInk = true
  return f
end

local pageSheets = setmetatable({}, { __mode = "k" })
local function stylePageSheet(sheet)
  local dark = ns.DarkPages and ns.DarkPages()
  if dark then
    sheet:SetBackdropColor(0.03, 0.02, 0.01, 0.30)
    sheet:SetBackdropBorderColor(0.78, 0.60, 0.22, 0.42)
  else
    sheet:SetBackdropColor(0.32, 0.18, 0.04, 0.16)
    sheet:SetBackdropBorderColor(0.36, 0.2, 0.05, 0.55)
  end
  if sheet.shade and CreateColor then
    local sr, sg, sb, sa = 0.32, 0.18, 0.04, 0.18
    if dark then sr, sg, sb, sa = 0, 0, 0, 0.26 end
    local okG = pcall(sheet.shade.SetGradient, sheet.shade, "VERTICAL",
      CreateColor(sr, sg, sb, 0), CreateColor(sr, sg, sb, sa))
    sheet.shade:SetShown(okG and true or false)
  end
end

-- The sheet a page sits on, under its page tabs (callers anchor it), in
-- the pane's style: on parchment (ink) a darker leaf with an ink rim and a
-- soft shade under the tabs; on dark panes the game's inset.
function ns.PageSheet(parent, ink)
  local sheet
  if ink then
    sheet = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    sheet:SetBackdrop(BACKDROP)
    local shade = sheet:CreateTexture(nil, "ARTWORK")
    shade:SetPoint("TOPLEFT", 1, -1)
    shade:SetPoint("TOPRIGHT", -1, -1)
    shade:SetHeight(14)
    shade:SetColorTexture(1, 1, 1, 1)
    sheet.shade = shade
    stylePageSheet(sheet)
    pageSheets[sheet] = true
  else
    sheet = ns.TryTemplate("Frame", nil, parent, "InsetFrameTemplate")
    if not sheet then
      sheet = ns.Panel(parent, { 0.05, 0.05, 0.05 }, C.border)
      sheet:SetBackdropColor(0.05, 0.05, 0.05, 0.6)
    end
    sheet.noInk = true
  end
  return sheet
end

-- The Comitê da Tocha crest in an item-slot frame: parchment, gold rim.
function ns.CrestSlot(parent, size)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetSize(size, size)
  f:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  f:SetBackdropBorderColor(0.86, 0.66, 0.2, 1)
  local paper = f:CreateTexture(nil, "BACKGROUND")
  paper:SetPoint("TOPLEFT", 3, -3)
  paper:SetPoint("BOTTOMRIGHT", -3, 3)
  -- A piece of the tile at its own size (cropped, not squeezed).
  paper:SetTexture(ns.TEX.parchment)
  local part = math.min(1, (size - 6) / TILE)
  paper:SetTexCoord(0.25, 0.25 + part, 0.25, 0.25 + part)
  local shade = f:CreateTexture(nil, "BORDER")
  shade:SetAllPoints(paper)
  shade:SetColorTexture(0.3, 0.18, 0.05, 0.18)
  local crest = f:CreateTexture(nil, "ARTWORK")
  crest:SetPoint("TOPLEFT", 6, -6)
  crest:SetPoint("BOTTOMRIGHT", -6, 6)
  crest:SetTexture(ns.TEX.crest)
  f.crest = crest
  return f
end

-- Adaptive book-page palette (Option A):
--   Light pages (70%-100% brightness): deep jewel-tone & espresso inks tuned
--     by perceptual luminance so green, blue, purple and red pop on tan paper.
--   Dark pages  (40%-65% brightness):  warm vellum cream, gold headers and
--     Blizzard's vivid native item-quality colours on dark espresso vellum.
local INK_LIGHT = {
  text = { 0.09, 0.05, 0.02 },
  header = { 0.30, 0.12, 0.01 },
  link = { 0.46, 0.06, 0.02 },
  muted = { 0.26, 0.17, 0.07 },
}
local INK_DARK = {
  text = { 0.94, 0.89, 0.78 },
  header = { 1.00, 0.82, 0.24 },
  link = { 0.56, 0.82, 1.00 },
  muted = { 0.72, 0.64, 0.50 },
}
ns.INK = {
  text = { 0.09, 0.05, 0.02 },
  header = { 0.30, 0.12, 0.01 },
  link = { 0.46, 0.06, 0.02 },
  muted = { 0.26, 0.17, 0.07 },
}

function ns.DarkPages()
  if ns.db and ns.db.simpleUI then return true end
  local W = ns.Window
  local at = (W and W.DARK_PAGE_AT) or 0.65
  local b = (W and W.PageBrightness and W:PageBrightness())
    or (ns.db and tonumber(ns.db.pageBrightness)) or 0.60
  return b <= at + 0.001
end

function ns.SyncInkPalette()
  local src = ns.DarkPages() and INK_DARK or INK_LIGHT
  for k, c in pairs(src) do
    local dst = ns.INK[k]
    dst[1], dst[2], dst[3] = c[1], c[2], c[3]
  end
end
ns.SyncInkPalette()

function ns.Ink(c)
  if not c then return ns.INK.text end
  local r, g, b = c[1] or c.r or 1, c[2] or c.g or 1, c[3] or c.b or 1
  local nearWhite = r > 0.85 and g > 0.85 and b > 0.75
  local neutral = math.abs(r - g) < 0.09 and math.abs(g - b) < 0.09
  if ns.DarkPages() then
    if nearWhite then return ns.INK.text end
    if neutral then return ns.INK.muted end
    -- Lift deep tooltip blues (#0070dd), purples (#a335ee) and dark reds so
    -- they never sink into dark espresso pages.
    if b > 0.70 and r < 0.30 and g < 0.55 then return { 0.36, 0.68, 1.00 } end
    if b > 0.75 and r > 0.45 and g < 0.40 then return { 0.82, 0.54, 1.00 } end
    if r > 0.75 and g < 0.28 and b < 0.28 then return { 1.00, 0.38, 0.34 } end
    local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if lum < 0.38 then
      local lift = 0.38 - lum
      return { math.min(1, r + lift), math.min(1, g + lift), math.min(1, b + lift) }
    end
    return { r, g, b }
  end
  -- Light pages (70%-100%): perceptual-luminance deep jewel-tone inks.
  if nearWhite then return ns.INK.text end
  if neutral then return ns.INK.muted end
  if isGold(r, g, b) then return ns.INK.header end
  if g > r * 1.3 and g > b * 1.3 then return { 0.02, 0.27, 0.05 } end          -- Uncommon / skill green
  if b > r * 1.2 and b > g * 1.08 then return { 0.05, 0.18, 0.48 } end         -- Rare blue
  if r > 0.40 and b > 0.60 and b > g * 1.2 then return { 0.31, 0.07, 0.48 } end -- Epic purple
  if r > 0.85 and g >= 0.35 and g <= 0.68 and b < 0.25 then return { 0.50, 0.18, 0.01 } end -- Legendary / orange
  if r > 0.70 and g < 0.35 and b < 0.35 then return { 0.50, 0.05, 0.04 } end   -- Red warning
  local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
  local k = lum > 0.19 and (0.19 / lum) or 1
  return { r * k, g * k, b * k }
end

-- Rewrites inline |cAARRGGBB colour codes inside a string through ns.Ink so
-- status tags ("Known", "Your class can't use this", skill-up colours) match
-- the current light-page or dark-page polarity.
function ns.InkCodes(s)
  if type(s) ~= "string" or not s:find("|c", 1, true) then return s or "" end
  return (s:gsub("|c(%x%x)(%x%x%x%x%x%x)", function(a, rgb)
    local r = tonumber(rgb:sub(1, 2), 16) / 255
    local g = tonumber(rgb:sub(3, 4), 16) / 255
    local b = tonumber(rgb:sub(5, 6), 16) / 255
    local k = ns.Ink({ r, g, b })
    return string.format("|c%s%02x%02x%02x", a,
      math.floor(k[1] * 255 + 0.5), math.floor(k[2] * 255 + 0.5), math.floor(k[3] * 255 + 0.5))
  end))
end

local themeListeners = {}
function ns.OnPageTheme(fn)
  themeListeners[#themeListeners + 1] = fn
end

local inkDetails = setmetatable({}, { __mode = "k" })

-- Detail-pane header text (d.name, d.kind, d.req, d.empty) on parchment:
-- quest-title font for the name, adaptive ink, no shadows. No-op on dark panes.
function ns.InkDetail(d)
  if not d.ink then return end
  inkDetails[d] = true
  if d.name then
    d.name:SetFont(ns.MORPHEUS, 20, "")
    d.name:SetShadowOffset(0, 0)
  end
  local function ink(fs, c)
    if not fs then return end
    fs:SetShadowOffset(0, 0)
    fs:SetTextColor(c[1], c[2], c[3])
  end
  ink(d.kind, ns.INK.muted)
  ink(d.req, ns.INK.text)
  ink(d.empty, ns.INK.muted)
end

-- Colour the pane's name line; on parchment gold becomes dark brown, the
-- quality colours are darkened so they stay readable.
function ns.PaintName(d, col)
  col = col or C.text
  if d.ink then col = (col == C.gold) and ns.INK.header or ns.Ink(col) end
  d.name:SetTextColor(col[1], col[2], col[3])
end

-- 0.10.4: retail's modern red button ("128-RedButton" atlases, 128px tall
-- art: left cap 114px, right cap 292px, a tiled middle), when the client
-- has it. Each state is three textures; the caps scale with the height.
local RED = "128-RedButton"
function ns.ModernButtons()
  return ns.AtlasInfo(RED .. "-Left") and ns.AtlasInfo("_" .. RED .. "-Center") and ns.AtlasInfo(RED .. "-Right")
    and ns.AtlasInfo(RED .. "-Left-Pressed") and ns.AtlasInfo(RED .. "-Left-Disabled") and true or false
end

-- Native art is never stretched: the caps scale evenly with the button's
-- height, and on a button too narrow for both they are cropped (the left
-- cap keeps its left part, the right cap its right part), not squashed.
local function redSlices(b, suffix)
  local s = {}
  for i, part in ipairs({ RED .. "-Left", "_" .. RED .. "-Center", RED .. "-Right" }) do
    local t = b:CreateTexture(nil, "BACKGROUND")
    t:SetAtlas(part .. suffix, false)
    s[i] = t
  end
  s[2]:SetHorizTile(true)
  s.left, s.right = ns.AtlasInfo(RED .. "-Left" .. suffix), ns.AtlasInfo(RED .. "-Right" .. suffix)
  return s
end

-- Shows fraction f (0..1) of a cap, from its outer edge.
local function cropCap(t, info, f, fromRight)
  if not info then return end
  local L, R = info.leftTexCoord or 0, info.rightTexCoord or 1
  local T, B = info.topTexCoord or 0, info.bottomTexCoord or 1
  local cut = (R - L) * f
  t:SetTexture(info.file or info.filename)
  if fromRight then t:SetTexCoord(R - cut, R, T, B) else t:SetTexCoord(L, L + cut, T, B) end
end

local function modernButton(parent, w, h)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  local states = { normal = redSlices(b, ""), pushed = redSlices(b, "-Pressed"), disabled = redSlices(b, "-Disabled") }
  local function layout()
    local bh = b:GetHeight()
    local li, ri = states.normal.left, states.normal.right
    local ah = (li and li.height and li.height > 0) and li.height or 128
    local lw = bh * ((li and li.width and li.width > 0) and li.width or 114) / ah
    local rw = bh * ((ri and ri.width and ri.width > 0) and ri.width or 292) / ah
    local room = b:GetWidth()
    local fl, fr = 1, 1
    if lw + rw > room and room > 0 then
      local k = room / (lw + rw)
      fl, fr = k, k
      lw, rw = lw * k, rw * k
    end
    for _, s in pairs(states) do
      cropCap(s[1], s.left, fl, false)
      cropCap(s[3], s.right, fr, true)
      s[1]:ClearAllPoints()
      s[1]:SetPoint("TOPLEFT")
      s[1]:SetPoint("BOTTOMLEFT")
      s[1]:SetWidth(math.floor(lw))
      s[3]:ClearAllPoints()
      s[3]:SetPoint("TOPRIGHT")
      s[3]:SetPoint("BOTTOMRIGHT")
      s[3]:SetWidth(math.floor(rw))
      s[2]:ClearAllPoints()
      s[2]:SetPoint("TOPLEFT", s[1], "TOPRIGHT")
      s[2]:SetPoint("BOTTOMRIGHT", s[3], "BOTTOMLEFT")
    end
  end
  layout()
  b:SetScript("OnSizeChanged", layout)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("CENTER", 0, 1)
  b:SetFontString(fs)
  b:SetNormalFontObject(GameFontNormal)
  b:SetHighlightFontObject(GameFontHighlight)
  b:SetDisabledFontObject(GameFontDisable)
  b:SetPushedTextOffset(1, -1)
  b:SetHighlightAtlas(RED .. "-Highlight", "ADD")
  local function show(name)
    for k, s in pairs(states) do
      for i = 1, 3 do s[i]:SetShown(k == name) end
    end
  end
  local function sync(self)
    if not self:IsEnabled() then show("disabled")
    elseif self:GetButtonState() == "PUSHED" then show("pushed")
    else show("normal") end
  end
  b:HookScript("OnMouseDown", function(self) if self:IsEnabled() then show("pushed") end end)
  b:HookScript("OnMouseUp", sync)
  b:HookScript("OnHide", sync)
  b:HookScript("OnEnable", sync)
  b:HookScript("OnDisable", sync)
  -- LockHighlight keeps the hover glow on; pushed art follows SetButtonState.
  hooksecurefunc(b, "SetButtonState", sync)
  sync(b)
  return b
end

-- Red Blizzard button: retail's modern art, else UIPanelButtonTemplate,
-- else flat. primary is kept for old callers.
function ns.Button(parent, text, w, h, onClick, primary)
  local b = ns.ModernButtons() and modernButton(parent, w, h)
    or ns.TryTemplate("Button", nil, parent, "UIPanelButtonTemplate")
  if b then
    b:SetSize(w, h)
    b:SetText(ns.T(text))
    b.label = b:GetFontString()
    b:SetScript("OnClick", function(self, ...)
      if onClick then onClick(self, ...) end
    end)
    function b:SetLabel(t)
      self:SetText(ns.T(t))
    end
    -- Lit = a gold glow kept on (the Filters button while its popup is open).
    function b:SetLit(on)
      if on then self:LockHighlight() else self:UnlockHighlight() end
    end
    return b
  end
  return ns.FlatButton(parent, text, w, h, onClick, primary)
end

-- Flat button (0.3 look), the fallback.
function ns.FlatButton(parent, text, w, h, onClick, primary)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, h)
  b:SetBackdrop(BACKDROP)
  local fill = primary and C.gold or C.panel
  b:SetBackdropColor(fill[1], fill[2], fill[3], 1)
  b:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.label:SetPoint("CENTER")
  b.label:SetText(ns.T(text))
  if primary then
    b.label:SetTextColor(C.bg[1], C.bg[2], C.bg[3])
  else
    b.label:SetTextColor(C.text[1], C.text[2], C.text[3])
  end
  b:SetScript("OnEnter", function(self)
    self:SetBackdropBorderColor(C.gold[1], C.gold[2], C.gold[3], 1)
  end)
  b:SetScript("OnLeave", function(self)
    self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1)
  end)
  b:SetScript("OnClick", function(self, ...)
    if onClick then onClick(self, ...) end
  end)
  function b:SetLabel(t)
    self.label:SetText(ns.T(t))
  end
  function b:SetLit(on)
    local e = on and C.gold or C.border
    self:SetBackdropBorderColor(e[1], e[2], e[3], 1)
  end
  return b
end

-- Check box with a label. onChange(checked). Blizzard's check box when the
-- client has it, inside a wider row so callers can size the clickable area.
-- The game's check box art without its template: the classic gold box
-- (files), else the modern minimal one (atlases), else nil.
local CB = "Interface\\Buttons\\UI-CheckBox-"
local function texOf(box, atlas, blend)
  local t = box:CreateTexture()
  t:SetAtlas(atlas)
  if blend then t:SetBlendMode(blend) end
  return t
end
local function nativeCheck(parent)
  if ns.HasFile(CB .. "Up") then
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetNormalTexture(CB .. "Up")
    box:SetPushedTexture(CB .. "Down")
    box:SetHighlightTexture(CB .. "Highlight", "ADD")
    box:SetCheckedTexture(CB .. "Check")
    box:SetDisabledCheckedTexture(CB .. "Check-Disabled")
    return box
  end
  if ns.AtlasInfo("checkbox-minimal") and ns.AtlasInfo("checkmark-minimal") then
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetNormalTexture(texOf(box, "checkbox-minimal"))
    box:SetPushedTexture(texOf(box, "checkbox-minimal"))
    box:SetHighlightTexture(texOf(box, "checkbox-minimal", "ADD"))
    box:SetCheckedTexture(texOf(box, "checkmark-minimal"))
    box:SetDisabledCheckedTexture(texOf(box, ns.FirstAtlas("checkmark-minimal-disabled", "checkmark-minimal")))
    return box
  end
  return nil
end
ns.NativeCheckKind = function()
  local t = ns.TryTemplate("CheckButton", nil, UIParent, "UICheckButtonTemplate")
  if t then
    t:Hide()
    return "UICheckButtonTemplate"
  end
  if ns.HasFile(CB .. "Up") then return "UI-CheckBox files" end
  if ns.AtlasInfo("checkbox-minimal") then return "checkbox-minimal atlas" end
  return nil
end

function ns.Checkbox(parent, text, checked, onChange)
  local box = ns.TryTemplate("CheckButton", nil, parent, "UICheckButtonTemplate") or nativeCheck(parent)
  if box then
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(170, 24)
    box:SetParent(row)
    box:SetSize(24, 24)
    box:ClearAllPoints()
    box:SetPoint("LEFT", -2, 0)
    local tt = box.Text or box.text
    if tt then tt:SetText("") end
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 2, 1)
    label:SetText(ns.T(text))
    box:SetChecked(checked and true or false)
    row.checked = checked and true or false
    local function changed()
      row.checked = box:GetChecked() and true or false
      if onChange then onChange(row.checked) end
    end
    box:SetScript("OnClick", changed)
    row:SetScript("OnClick", function()
      box:SetChecked(not box:GetChecked())
      changed()
    end)
    function row:SetChecked(v)
      self.checked = v and true or false
      box:SetChecked(self.checked)
    end
    row.box, row.label = box, label
    return row
  end
  return ns.FlatCheckbox(parent, text, checked, onChange)
end

function ns.FlatCheckbox(parent, text, checked, onChange)
  local cb = CreateFrame("Button", nil, parent)
  cb:SetSize(170, 24)
  local box = ns.Panel(cb, C.input, C.border)
  box:SetSize(16, 16)
  box:SetPoint("LEFT", 0, 0)
  local fill = box:CreateTexture(nil, "OVERLAY")
  fill:SetPoint("TOPLEFT", 3, -3)
  fill:SetPoint("BOTTOMRIGHT", -3, 3)
  fill:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
  local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", box, "RIGHT", 8, 0)
  label:SetText(ns.T(text))
  label:SetTextColor(C.text[1], C.text[2], C.text[3])
  cb.label = label
  cb.checked = checked and true or false
  local function paint()
    fill:SetShown(cb.checked)
  end
  paint()
  cb:SetScript("OnClick", function()
    cb.checked = not cb.checked
    paint()
    if onChange then onChange(cb.checked) end
  end)
  function cb:SetChecked(v)
    self.checked = v and true or false
    paint()
  end
  return cb
end

-- Horizontal value slider (Options): a recessed groove with a gold fill bar
-- and the client's slider/scrollbar knob (or a brass thumb fallback).
-- onChange(v) fires on user drag, click, or mouse wheel; s:Set(v) updates it
-- quietly from outside.
local SLIDER_THUMB = "Interface\\Buttons\\UI-SliderBar-Button-Horizontal"
function ns.Slider(parent, w, minV, maxV, step, value, onChange)
  local s = CreateFrame("Slider", nil, parent)
  s:SetSize(w, 20)
  s:SetOrientation("HORIZONTAL")
  s:EnableMouse(true)
  s:EnableMouseWheel(true)
  local ink = parent and parent.ink and true or false

  local rim = s:CreateTexture(nil, "BACKGROUND")
  rim:SetHeight(8)
  rim:SetPoint("LEFT", 4, 0)
  rim:SetPoint("RIGHT", -4, 0)
  local groove = s:CreateTexture(nil, "BORDER")
  groove:SetPoint("TOPLEFT", rim, "TOPLEFT", 1, -1)
  groove:SetPoint("BOTTOMRIGHT", rim, "BOTTOMRIGHT", -1, 1)
  local function paintTrack()
    if ink and not ns.DarkPages() then
      rim:SetColorTexture(0.36, 0.20, 0.05, 0.60)
      groove:SetColorTexture(0.12, 0.07, 0.02, 0.38)
    elseif ink then
      rim:SetColorTexture(0.78, 0.60, 0.22, 0.55)
      groove:SetColorTexture(0.05, 0.03, 0.01, 0.65)
    else
      rim:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
      groove:SetColorTexture(C.input[1], C.input[2], C.input[3], 0.9)
    end
  end
  paintTrack()
  if ink and ns.OnPageTheme then ns.OnPageTheme(paintTrack) end

  local thumb = s:CreateTexture(nil, "OVERLAY")
  if ns.AtlasInfo("Minimal_SliderBar_Thumb") then
    thumb:SetAtlas("Minimal_SliderBar_Thumb", true)
  elseif ns.HasFile(SLIDER_THUMB) then
    thumb:SetTexture(SLIDER_THUMB)
    thumb:SetSize(28, 28)
  elseif ns.HasFile("Interface\\Buttons\\UI-ScrollBar-Knob") then
    thumb:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    thumb:SetTexCoord(0.25, 0.75, 0.125, 0.875)
    thumb:SetSize(14, 20)
  else
    thumb:SetSize(10, 16)
    thumb:SetColorTexture(0.86, 0.68, 0.24, 1)
  end
  s:SetThumbTexture(thumb)

  local fill = s:CreateTexture(nil, "ARTWORK")
  fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
  fill:SetVertexColor(0.78, 0.58, 0.16, 0.90)
  fill:SetPoint("TOPLEFT", groove, "TOPLEFT")
  fill:SetPoint("BOTTOMLEFT", groove, "BOTTOMLEFT")
  fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)

  local function snap(v)
    v = math.max(minV, math.min(maxV, tonumber(v) or minV))
    if step and step > 0 then
      v = minV + math.floor((v - minV) / step + 0.5) * step
      v = math.max(minV, math.min(maxV, tonumber(string.format("%.4f", v)) or v))
    end
    return v
  end

  local function syncFill(v)
    fill:SetShown(v > minV + 0.0001)
  end

  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step or 0.05)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

  local init = snap(value)
  local last = init
  local quiet = false
  s:SetValue(init)
  syncFill(init)

  function s:Set(v)
    local sv = snap(v)
    last = sv
    quiet = true
    self:SetValue(sv)
    syncFill(sv)
    quiet = false
  end

  function s:SetActive(on)
    on = on and true or false
    self.locked = not on
    self:EnableMouse(true)
    self:EnableMouseWheel(on)
    self:SetAlpha(on and 1 or 0.45)
  end

  s:SetScript("OnValueChanged", function(self, v)
    if self.locked then
      quiet = true
      self:SetValue(last)
      syncFill(last)
      quiet = false
      return
    end
    local sv = snap(v)
    syncFill(sv)
    if quiet or sv == last then return end
    last = sv
    if onChange then onChange(sv) end
  end)

  s:SetScript("OnMouseWheel", function(self, delta)
    if self.locked then return end
    local st = step or 0.05
    local nv = snap((self:GetValue() or minV) + (delta > 0 and st or -st))
    self:SetValue(nv)
  end)

  return s
end

-- The game's single-line input box (InputBoxTemplate, or its art), sized
-- by the caller's anchors. The border reaches 5px left of the text.
local INPUT = "Interface\\Common\\Common-Input-Border"
function ns.InputBox(parent)
  local eb = ns.TryTemplate("EditBox", nil, parent, "InputBoxTemplate")
  if not eb then
    eb = CreateFrame("EditBox", nil, parent)
    if ns.HasFile(INPUT) then
      local l = eb:CreateTexture(nil, "BACKGROUND")
      l:SetTexture(INPUT)
      l:SetTexCoord(0, 0.0625, 0, 0.625)
      l:SetSize(8, 20)
      l:SetPoint("LEFT", -5, 0)
      local r = eb:CreateTexture(nil, "BACKGROUND")
      r:SetTexture(INPUT)
      r:SetTexCoord(0.9375, 1, 0, 0.625)
      r:SetSize(8, 20)
      r:SetPoint("RIGHT", 0, 0)
      local m = eb:CreateTexture(nil, "BACKGROUND")
      m:SetTexture(INPUT)
      m:SetTexCoord(0.0625, 0.9375, 0, 0.625)
      m:SetPoint("TOPLEFT", l, "TOPRIGHT")
      m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    else
      local bg = ns.Panel(eb, C.input, C.border)
      bg:SetPoint("TOPLEFT", -5, 0)
      bg:SetPoint("BOTTOMRIGHT", 0, 0)
      bg:SetFrameLevel(math.max(0, eb:GetFrameLevel() - 1))
    end
  end
  eb:SetAutoFocus(false)
  eb:SetFontObject("ChatFontNormal")
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return eb
end

-- Search box with placeholder text. onChange(text) fires on user typing.
-- Blizzard's rounded search box (magnifier + clear button) when available.
function ns.SearchBox(parent, h, placeholder, onChange)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetHeight(h)
  local eb = ns.TryTemplate("EditBox", nil, holder, "SearchBoxTemplate")
  if eb then
    eb:SetPoint("TOPLEFT", 8, 0)
    eb:SetPoint("BOTTOMRIGHT", 0, 0)
    eb:SetAutoFocus(false)
    if eb.Instructions then eb.Instructions:SetText(ns.T(placeholder)) end
    eb:HookScript("OnTextChanged", function(self, user)
      if user and onChange then onChange(self:GetText()) end
    end)
    -- The clear button empties the box without a "user" flag: report it too.
    if eb.clearButton then
      eb.clearButton:HookScript("OnClick", function()
        if onChange then onChange("") end
      end)
    end
    holder.edit = eb
    return holder
  end
  holder:Hide()
  return ns.FlatSearchBox(parent, h, placeholder, onChange)
end

function ns.FlatSearchBox(parent, h, placeholder, onChange)
  local p = ns.Panel(parent, C.input, C.border)
  p:SetHeight(h)
  local eb = CreateFrame("EditBox", nil, p)
  eb:SetPoint("TOPLEFT", 8, 0)
  eb:SetPoint("BOTTOMRIGHT", -8, 0)
  eb:SetAutoFocus(false)
  eb:SetFontObject("GameFontHighlightSmall")
  local ph = eb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ph:SetPoint("LEFT", 0, 0)
  ph:SetText(ns.T(placeholder))
  eb:SetScript("OnTextChanged", function(self, user)
    ph:SetShown(self:GetText() == "")
    if user and onChange then onChange(self:GetText()) end
  end)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  p.edit = eb
  return p
end

-- ---------------------------------------------------------------------------
-- Item tooltip: the game's own tooltip for an item id. Falls back to a plain
-- name/level tooltip when the client cannot build one (item not cached yet).
function ns.ShowItemTooltip(owner, id, anchor)
  if not id then return end
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
  if not ok or (GameTooltip.NumLines and GameTooltip:NumLines() == 0) then
    local item = ns.Data and ns.Data:Item(id)
    local col = item and ns.Quality[item.quality] or ns.Quality[1]
    GameTooltip:ClearLines()
    GameTooltip:AddLine(item and item.name or ("Item " .. id), col[1], col[2], col[3])
    if item then
      if item.itemLevel > 0 then GameTooltip:AddLine("Item Level " .. item.itemLevel, 1, 0.82, 0) end
      if item.level > 0 then GameTooltip:AddLine("Requires Level " .. item.level, 1, 1, 1) end
    end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  GameTooltip:Show()
end

-- The tooltip of an item as one coloured text block, for showing it inline.
-- Returns text, native (true when it came from the game's own tooltip data).
function ns.ItemTooltipText(id)
  local function hex(c, def)
    local r = c and (c.r or c[1]) or def[1]
    local g = c and (c.g or c[2]) or def[2]
    local b = c and (c.b or c[3]) or def[3]
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
  end
  if C_TooltipInfo and C_TooltipInfo.GetItemByID then
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    if ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0 then
      local out = {}
      for _, ln in ipairs(data.lines) do
        local left = ln.leftText
        if type(left) == "string" and left ~= "" then
          local text = hex(ln.leftColor, { 1, 1, 1 }) .. left .. "|r"
          if type(ln.rightText) == "string" and ln.rightText ~= "" then
            text = text .. "    " .. hex(ln.rightColor, { 1, 1, 1 }) .. ln.rightText .. "|r"
          end
          out[#out + 1] = text
        end
      end
      if #out > 0 then return table.concat(out, "\n"), true end
    end
  end
  -- Fallback from the data library.
  local item = ns.Data:Item(id)
  if not item then return "Item " .. id, false end
  local det = ns.Data:ItemDetail(id)
  local col = ns.Quality[item.quality] or ns.Quality[1]
  local out = { hex(col, col) .. item.name .. "|r" }
  if item.itemLevel > 0 then out[#out + 1] = "|cffffd100Item Level " .. item.itemLevel .. "|r" end
  local kind = {}
  if det.slot then kind[#kind + 1] = det.slot end
  if item.subName then kind[#kind + 1] = item.subName elseif item.typeName then kind[#kind + 1] = item.typeName end
  if #kind > 0 then out[#out + 1] = table.concat(kind, "    ") end
  if item.level > 0 then out[#out + 1] = "Requires Level " .. item.level end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return table.concat(out, "\n"), false
end

function ns.HideTooltip()
  GameTooltip:Hide()
end

-- Item id behind a tree node, if it is an item (list row or Inspector link).
function ns.NodeItemId(n)
  if not n then return nil end
  if n.kind == "item" and n.id then return n.id end
  if n.link and n.link.kind == "item" then return n.link.id end
  return nil
end

-- onEnter/onLeave pair for TreeLists: items get the game's item tooltip,
-- recipes the spell's, and every other entry (NPC, quest, object, zone,
-- dungeon, faction, set) a short card of its own (ns.ShowEntryCard).
function ns.ItemHoverOpts()
  return function(n, row)
    if ns.db and ns.db.tooltips == false then return end
    if n and n.spell then
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      if not pcall(GameTooltip.SetSpellByID, GameTooltip, n.spell) then GameTooltip:SetText(n.label or "") end
      GameTooltip:Show()
      return
    end
    local id = ns.NodeItemId(n)
    if id then
      ns.ShowItemTooltip(row, id, "ANCHOR_RIGHT")
      return
    end
    if n and ns.ShowEntryCard and ns.Links then
      if n.dungeon then return ns.ShowEntryCard(row, "dungeon", n.dungeon) end
      -- Two values: "a and f()" would keep only the first.
      local kind, eid = ns.Links.FromNode(n)
      if kind and eid then ns.ShowEntryCard(row, kind, eid) end
    end
  end, function() ns.HideTooltip() end
end

-- NPC portrait, like the target frame's: a face-zoomed model of the
-- creature. p:Set(npcId) shows it; when the NPC is your target, mouseover
-- or focus the game's own 2D portrait is used. A creature the client has
-- never seen shows the fallback icon underneath. p:Set(nil) hides it.
-- 0.16: static = true (the NPCs tab's list) draws a flat portrait from the
-- creature's display id once Archivum has learned it (Data:NpcDisplay);
-- until then the model is held still on its first frame, and as it loads it
-- tells its display id, so the row turns flat and stays so next time.
local NPC_FALLBACK = "Interface\\Icons\\INV_Misc_Head_Human_01"

local function holdStill(m)
  if pcall(m.FreezeAnimation, m, 0, 0, 0) then return end
  pcall(m.SetAnimation, m, 0)
  pcall(m.SetPaused, m, true)
end

local function unitShowing(npc)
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

-- A flat portrait from the creature's known display id; false when there is
-- none (or the client can't draw one).
local function drawFlat(p, npc)
  local fn = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
  local d = type(fn) == "function" and ns.Data:NpcDisplay(npc)
  if not d or not pcall(fn, p.flat, d) then return false end
  p.flat:Show()
  if p.model then p.model:Hide() end
  p.bg:SetColorTexture(0.05, 0.05, 0.05, 1)
  return true
end

-- 0.16: still portraits (list rows, section pages) don't draw while the list
-- moves. Set() blanks the row and queues it; once no row has changed for a
-- moment the queue draws a few rows a frame, newest scroll position only.
-- Their model is made only when a row first needs one: a row whose display
-- id is known never does.
local QUIET, PER_FRAME = 0.08, 3
local queue, lastSet, runner = {}, 0, nil

local function pump()
  if not runner then
    runner = CreateFrame("Frame")
    runner:SetScript("OnUpdate", function(self)
      if GetTime() - lastSet < QUIET then return end
      local drawn = 0
      while drawn < PER_FRAME do
        local p = table.remove(queue, 1)
        if not p then return self:Hide() end
        p.queued = false
        local want = p.want
        if want and p:IsVisible() then
          p.want = nil
          p:Draw(want)
          drawn = drawn + 1
        end
      end
    end)
  end
  runner:Show()
end

local function enqueue(p)
  if not p.queued then
    p.queued = true
    queue[#queue + 1] = p
  end
  pump()
end

function ns.NpcPortrait(parent, static)
  local p = CreateFrame("Frame", nil, parent)
  p.static = static and true or false
  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  p.bg:SetTexture(NPC_FALLBACK)
  p.flat = p:CreateTexture(nil, "ARTWORK")
  p.flat:SetAllPoints()
  p.flat:Hide()

  local function makeModel()
    if p.model ~= nil then return p.model end
    local ok, m = pcall(CreateFrame, "PlayerModel", nil, p)
    if not (ok and m) then
      p.model = false
      return false
    end
    m:SetAllPoints()
    m:EnableMouse(false)
    -- (The selftest's stress mode guards each new model through this.)
    if ns.PortraitModelHook then pcall(ns.PortraitModelHook, m) end
    pcall(m.SetScript, m, "OnModelLoaded", function(self)
      local npc = p.npc
      local okD, d = pcall(self.GetDisplayInfo, self)
      if okD and npc then ns.Data:SaveNpcDisplay(npc, d) end
      if p.static and npc and drawFlat(p, npc) then return end
      pcall(self.SetPortraitZoom, self, 1)
      if p.static then holdStill(self) end
      p.bg:SetColorTexture(0.05, 0.05, 0.05, 1)
    end)
    p.model = m
    return m
  end
  if p.static then
    p:SetScript("OnShow", function(self) if self.want then enqueue(self) end end)
  else
    makeModel()
  end

  -- Blank: only the fallback icon.
  local function blank()
    p.bg:SetTexture(NPC_FALLBACK)
    p.flat:Hide()
    if p.model then p.model:Hide() end
  end

  function p:Set(npc)
    if ns.db and ns.db.portraits == false then npc = nil end
    if not npc then
      self.npc, self.want = nil, nil
      return self:Hide()
    end
    self:Show()
    if self.npc == npc and not self.want then return end
    if self.static then
      -- (A row hidden before its turn keeps its wish and is queued again.)
      if self.want ~= npc then
        self.npc, self.want = nil, npc
        blank()
        lastSet = GetTime()
      end
      return enqueue(self)
    end
    self:Draw(npc)
  end

  function p:Draw(npc)
    self.npc = npc
    blank()
    local unit = unitShowing(npc)
    if unit and SetPortraitTexture then
      self.flat:Show()
      SetPortraitTexture(self.flat, unit)
      return
    end
    if self.static and drawFlat(self, npc) then return end
    local m = makeModel()
    if m then
      m:Show()
      pcall(m.ClearModel, m)
      pcall(m.SetCreature, m, npc)
      -- Zoom and freeze wait for OnModelLoaded: on a model that has nothing
      -- loaded yet (a new one, or a creature still on its way) they crash
      -- the game (0.16, SetPortraitZoom right after SetCreature).
    end
  end
  return p
end

-- 0.16: portraits that follow their NPC, not the row. A list reuses its row
-- frames as it scrolls, so one line down hands every row the next NPC; with
-- a portrait per row each one redrew. Here a list asks for its rows'
-- portraits in one pass (Begin, Want per row, Finish): an NPC already drawn
-- keeps its portrait, which only moves to the row now showing it; only NPCs
-- new on screen take a free portrait (one never used, then the longest
-- unused). Portraits that scroll away stay drawn for a while, so scrolling
-- back is free too.
function ns.PortraitPool(size, static)
  local pool = { all = {}, byNpc = {}, wants = {}, pass = 0, open = false }

  local function attach(p, row, x)
    if row.portrait and row.portrait ~= p then
      row.portrait:Hide()
      row.portrait.row = nil
    end
    if p.row and p.row ~= row then p.row.portrait = nil end
    row.portrait, p.row, p.pass = p, row, pool.pass
    if p:GetParent() ~= row then p:SetParent(row) end
    p:SetFrameLevel(row:GetFrameLevel() + 2)
    p:ClearAllPoints()
    p:SetPoint("LEFT", row, "LEFT", x, 0)
  end

  local function release(row)
    local p = row.portrait
    if p then
      p:Hide()
      p.row, row.portrait = nil, nil
    end
  end

  local function new(row)
    local p = ns.NpcPortrait(row, static)
    p:SetSize(size, size)
    p.used = 0
    pool.all[#pool.all + 1] = p
    return p
  end

  -- A portrait for an NPC new on screen: one holding nothing, else (while the
  -- pool is small) a new one, else the longest unused that no row wants now.
  local function free(row, wanted)
    local best
    for _, q in ipairs(pool.all) do
      if q.pass ~= pool.pass and not (q.key and wanted[q.key]) then
        if not q.key then return q end
        if not best or q.used < best.used then best = q end
      end
    end
    if best and #pool.all >= pool.cap then return best end
    return new(row)
  end

  local function give(row, npc, x, wanted)
    local p = pool.byNpc[npc]
    if not (p and p.pass ~= pool.pass) then
      p = free(row, wanted)
      if p.key and pool.byNpc[p.key] == p then pool.byNpc[p.key] = nil end
      p.key = npc
      pool.byNpc[npc] = p
    end
    p.used = GetTime()
    attach(p, row, x)
    p:Set(npc)
  end

  -- visible: how many rows the list shows; the pool keeps up to three
  -- screens' worth of portraits.
  function pool:SetSize(sz)
    size = sz
    for _, p in ipairs(self.all) do p:SetSize(sz, sz) end
  end

  function pool:Begin(visible)
    self.pass = self.pass + 1
    self.cap = math.max(12, (visible or 10) * 3)
    self.open = true
    wipe(self.wants)
  end

  -- npc = nil: the row shows no portrait.
  function pool:Want(row, npc, x)
    if not self.open then
      self.pass = self.pass + 1
      self.cap = self.cap or 30
      if npc then give(row, npc, x or 0, { [npc] = true }) else release(row) end
      return
    end
    self.wants[#self.wants + 1] = { row = row, npc = npc, x = x or 0 }
  end

  -- rows: every row of the list, so rows that showed nothing this pass let
  -- go of their portrait.
  function pool:Finish(rows)
    self.open = false
    local wanted, seen = {}, {}
    for _, w in ipairs(self.wants) do
      if w.npc then wanted[w.npc] = true end
      seen[w.row] = true
    end
    -- First the NPCs that already have a portrait, so none is taken from
    -- under them; then the new ones.
    local later = {}
    for _, w in ipairs(self.wants) do
      local p = w.npc and self.byNpc[w.npc]
      if p and p.pass ~= self.pass then
        give(w.row, w.npc, w.x, wanted)
      elseif w.npc then
        later[#later + 1] = w
      else
        release(w.row)
      end
    end
    for _, w in ipairs(later) do give(w.row, w.npc, w.x, wanted) end
    for _, row in ipairs(rows or {}) do
      if not seen[row] then release(row) end
    end
  end

  return pool
end


-- List text size from Options (an integer point size, e.g. 8 .. 16 around the
-- client's base list font size; migrates legacy fractional textScale).
function ns.BaseTextSize()
  local s = GameFontHighlightSmall and GameFontHighlightSmall.GetFont and select(2, GameFontHighlightSmall:GetFont())
  s = tonumber(s) and math.floor(s + 0.5) or 10
  return (s >= 6 and s <= 24) and s or 10
end

function ns.TextSizeBounds()
  local base = ns.BaseTextSize()
  return base, math.max(8, base - 2), base + 6
end

function ns.TextSize()
  local base, lo, hi = ns.TextSizeBounds()
  local sz = ns.db and tonumber(ns.db.textSize)
  if sz then
    sz = math.floor(sz + 0.5)
  else
    local legacy = ns.db and tonumber(ns.db.textScale)
    sz = legacy and math.floor(base * legacy + 0.5) or math.min(hi, base + 2)
  end
  return math.max(lo, math.min(hi, sz))
end

function ns.TextScale()
  return ns.TextSize() / ns.BaseTextSize()
end

function ns.ScaleFont(fs, baseObj, scale)
  if not (fs and baseObj and baseObj.GetFont) then return end
  local bf, bs, bfl = baseObj:GetFont()
  if bf and bs then
    fs:SetFont(bf, math.floor(bs * (scale or ns.TextScale()) + 0.5), bfl or "")
  end
end

-- 0.16.2: every list made so far (weak), so a new text size applies at once.
local treeLists = setmetatable({}, { __mode = "k" })
local textListeners = {}
function ns.OnTextScale(fn)
  textListeners[#textListeners + 1] = fn
end
function ns.ApplyTextScale()
  for list in pairs(treeLists) do list:ApplyTextScale() end
  local sz, sc = ns.TextSize(), ns.TextScale()
  for _, fn in ipairs(textListeners) do pcall(fn, sz, sc) end
end

-- 0.16.3: live repaint when Page brightness crosses the light/dark threshold.
local lastDarkPages = ns.DarkPages()
function ns.ApplyPageTheme(force)
  local dark = ns.DarkPages()
  if not force and dark == lastDarkPages then return end
  lastDarkPages = dark
  ns.SyncInkPalette()
  for sheet in pairs(pageSheets) do stylePageSheet(sheet) end
  for d in pairs(inkDetails) do ns.InkDetail(d) end
  if ns.Window and ns.Window.tabs then
    for _, tab in pairs(ns.Window.tabs) do
      if tab.api and tab.content then ns.InkPage(tab.content) end
    end
  end
  for list in pairs(treeLists) do
    if list.ApplyPageTheme then list:ApplyPageTheme() end
  end
  for _, fn in ipairs(themeListeners) do pcall(fn, dark) end
end

-- A red button that cycles through choices on click (right-click goes back).
-- choices = { { key, label }, ... }; get() returns the current key;
-- set(key) stores it and redraws whatever depends on it.
-- 0.16: opts (optional table):
--   menu = true: a click opens the game's own menu of every choice (long
--     lists, the Items sort), where the client has MenuUtil; without it the
--     click cycles as before.
--   flip = { get = fn() -> "asc"|"desc", toggle = fn() }: right-click turns
--     the order around instead of stepping back; an arrow on the button
--     shows which way it runs.
local function hasMenu() return MenuUtil and MenuUtil.CreateContextMenu and true or false end

function ns.CycleButton(parent, w, h, choices, get, set, tip, opts)
  opts = opts or {}
  local menu, flip = opts.menu, opts.flip
  local b
  local function index()
    local k = get()
    for i, c in ipairs(choices) do
      if c[1] == k then return i end
    end
    return 1
  end
  local function tick()
    if SOUNDKIT and PlaySound then pcall(PlaySound, SOUNDKIT.U_CHAT_SCROLL_BUTTON) end
  end
  b = ns.Button(parent, "", w, h, function(_, button)
    if button == "RightButton" and flip then
      flip.toggle()
      b:Refresh()
      return tick()
    end
    if menu and button ~= "RightButton" and hasMenu() then
      local ok = pcall(MenuUtil.CreateContextMenu, b, function(_, root)
        if tip and root.CreateTitle then root:CreateTitle(tip) end
        for _, c in ipairs(choices) do
          root:CreateRadio(ns.T(c[2]), function() return get() == c[1] end, function()
            set(c[1])
            b:Refresh()
          end)
        end
      end)
      if ok then return end
    end
    local i = index() + ((button == "RightButton") and -1 or 1)
    if i > #choices then i = 1 elseif i < 1 then i = #choices end
    set(choices[i][1])
    b:Refresh()
    tick()
  end)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  if flip then
    -- The game's column-header sort arrow (points down), at its own 9x16;
    -- flipped on its texture for ascending.
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    b.arrow:SetSize(9, 16)
    b.arrow:SetPoint("RIGHT", -6, 0)
  end
  function b:Refresh()
    self:SetLabel(choices[index()][2])
    if self.arrow then
      if flip.get() == "asc" then self.arrow:SetTexCoord(0, 0.5625, 1, 0)
      else self.arrow:SetTexCoord(0, 0.5625, 0, 1) end
    end
  end
  if tip then
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(tip)
      for i, c in ipairs(choices) do
        local on = i == index()
        GameTooltip:AddLine((on and "> " or "   ") .. c[2], on and 1 or 0.64, on and 0.82 or 0.60, on and 0 or 0.52)
      end
      if flip then
        GameTooltip:AddLine(flip.get() == "asc" and "Ascending" or "Descending", 1, 0.82, 0)
      end
      local first = (menu and hasMenu()) and "Click to choose" or "Click for the next"
      local second = flip and "right-click to reverse the order" or "right-click for the previous"
      GameTooltip:AddLine(first .. ", " .. second, 0.64, 0.60, 0.52)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", ns.HideTooltip)
  end
  b:Refresh()
  return b
end

-- 0.13: a reputation bar like the character pane's: the standing's colour
-- over a dark track, "Honored  1200 / 12000" on it. bar:SetRep(info) takes
-- ns.Progress.RepInfo(id); nil hides it.
function ns.RepBar(parent, w, h)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(w, h)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(0, 0, 0, 0.6)
  b.fill = b:CreateTexture(nil, "ARTWORK")
  b.fill:SetPoint("TOPLEFT", 1, -1)
  b.fill:SetPoint("BOTTOMLEFT", 1, 1)
  b.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
  b.edge = b:CreateTexture(nil, "BORDER")
  b.edge:SetPoint("TOPLEFT", -1, 1)
  b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
  b.edge:SetColorTexture(0.35, 0.30, 0.22, 0.9)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER", 0, 0)
  b.text:SetWordWrap(false)
  function b:SetRep(info, short)
    if not info then return self:Hide() end
    local c = ns.Progress.StandingColor(info.reaction)
    self.fill:SetVertexColor(c[1], c[2], c[3], 0.95)
    self.fill:SetWidth(math.max(1, (self:GetWidth() - 2) * info.frac))
    if short or info.exalted or info.max <= 0 then
      self.text:SetText(info.label)
    else
      self.text:SetText(info.label .. "  " .. info.value .. " / " .. info.max)
    end
    self:Show()
  end
  b:SetScript("OnSizeChanged", function(self)
    if self.last then self:SetRep(self.last.info, self.last.short) end
  end)
  local set = b.SetRep
  function b:SetRep(info, short)
    self.last = info and { info = info, short = short } or nil
    return set(self, info, short)
  end
  b:Hide()
  return b
end

-- Drop chance (out of 10000) as a 0..1 bar length on a log scale (0.01% ..
-- 100%) and a colour: green 25%+, yellow 5%+, orange 1%+, red below.
function ns.ChanceBar(per10000)
  local p = (per10000 or 0) / 100
  if p <= 0 then return 0, { 0.5, 0.5, 0.5 } end
  local f = (math.log10(p) + 2) / 4
  f = math.max(0.06, math.min(1, f))
  local col
  if p >= 25 then col = { 0.30, 0.85, 0.35 }
  elseif p >= 5 then col = { 1.00, 0.82, 0.00 }
  elseif p >= 1 then col = { 1.00, 0.50, 0.15 }
  else col = { 0.90, 0.25, 0.20 } end
  return f, col
end

-- ---------------------------------------------------------------------------
-- TreeList: folding list that only draws the rows that fit on screen.
--
-- Nodes are plain tables:
--   key      unique string (used for open/closed state and selection)
--   label    text
--   children array of nodes  -> makes it a folding group
--   count    shown on the right of a group
--   startOpen true -> a group that is open until the user folds it
--   header   true -> a small gold section title, not clickable
--   muted    true -> grey text line, not special otherwise
--   link     any value; leaf click calls opts.onSelect(node)
--   icon     texture path or file id
--   color    {r,g,b}
--   right    text shown on the right of a leaf
--
-- opts: open (table, persisted open state), rowH, onSelect(node),
--       onEnter(node, row) / onLeave(node, row) for hover
-- Vertical scroll bar on the right edge of `owner`, in the classic style:
-- arrow buttons and the round knob, on a dark track. onValue(v) when it
-- moves; onStep(-1 / 1) from the arrows. Width 16.
local SB_KNOB = "Interface\\Buttons\\UI-ScrollBar-Knob"
local SB_UP = "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-"
local SB_DOWN = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-"

local function arrowButton(sb, files, template)
  local b = ns.TryTemplate("Button", nil, sb, template)
  if not b and ns.HasFile(files .. "Up") then
    b = CreateFrame("Button", nil, sb)
    b:SetNormalTexture(files .. "Up")
    b:SetPushedTexture(files .. "Down")
    b:SetDisabledTexture(files .. "Disabled")
    b:SetHighlightTexture(files .. "Highlight", "ADD")
  end
  if b then b:SetSize(16, 16) end
  return b
end

-- 0.10.4: retail's minimal scroll bar (thin rounded track and thumb, small
-- arrows) when the client has it; the classic bar above otherwise.
local MIN = "minimal-scrollbar-"
function ns.ModernScrollBar()
  return ns.AtlasInfo(MIN .. "track-top") and ns.AtlasInfo(MIN .. "track-bottom")
    and ns.FirstAtlas(MIN .. "thumb-middle", MIN .. "small-thumb-middle") and true or false
end

local function minimalArrow(sb, dir)
  local a = ns.FirstAtlas(MIN .. "arrow-" .. dir, MIN .. "small-arrow-" .. dir)
  if not a then return nil end
  local b = CreateFrame("Button", nil, sb)
  b:SetSize(16, 16)
  local function tex(atlas)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetAtlas(atlas, true)
    t:SetPoint("CENTER")
    return t
  end
  local normal = tex(a)
  local over = ns.AtlasInfo(a .. "-over") and tex(a .. "-over") or nil
  local down = ns.AtlasInfo(a .. "-down") and tex(a .. "-down") or nil
  local function paint(self, pressed)
    local on = self:IsEnabled()
    local hot = on and self:IsMouseOver()
    local useDown = on and pressed and down
    local useOver = hot and not pressed and over
    normal:SetShown(not (useDown or useOver))
    normal:SetAlpha(on and 1 or 0.4)
    if over then over:SetShown(useOver and true or false) end
    if down then down:SetShown(useDown and true or false) end
  end
  b:SetScript("OnEnter", function(self) paint(self) end)
  b:SetScript("OnLeave", function(self) paint(self) end)
  b:SetScript("OnMouseDown", function(self) paint(self, true) end)
  b:SetScript("OnMouseUp", function(self) paint(self) end)
  b:SetScript("OnEnable", function(self) paint(self) end)
  b:SetScript("OnDisable", function(self) paint(self) end)
  paint(b)
  return b
end

-- Three textures stacked top to bottom inside `box`: caps at their native
-- atlas size, the middle (made to repeat) filling between, as wide as the
-- caps. Returns them, or nil.
local function stack3(frame, box, layer, top, mid, bottom)
  if not (ns.AtlasInfo(top) and ns.AtlasInfo(mid) and ns.AtlasInfo(bottom)) then return nil end
  local t = { frame:CreateTexture(nil, layer), frame:CreateTexture(nil, layer), frame:CreateTexture(nil, layer) }
  t[1]:SetAtlas(top, true)
  t[2]:SetAtlas(mid, false)
  t[3]:SetAtlas(bottom, true)
  if mid:sub(1, 1) == "!" then t[2]:SetVertTile(true) end
  t[1]:SetPoint("TOP", box, "TOP")
  t[3]:SetPoint("BOTTOM", box, "BOTTOM")
  t[2]:SetPoint("TOPLEFT", t[1], "BOTTOMLEFT")
  t[2]:SetPoint("BOTTOMRIGHT", t[3], "TOPRIGHT")
  return t
end

-- An atlas's native width, or `default`.
local function atlasW(atlas, default)
  local info = ns.AtlasInfo(atlas)
  return (info and info.width and info.width > 0) and info.width or default
end

function ns.ScrollBar(owner, onValue, onStep)
  local sb = CreateFrame("Slider", nil, owner)
  sb:SetWidth(16)
  sb:SetOrientation("VERTICAL")
  local modern = ns.ModernScrollBar()
  local up, down
  if modern then
    up, down = minimalArrow(sb, "top"), minimalArrow(sb, "bottom")
    if not (up and down) then
      if up then up:Hide() end
      if down then down:Hide() end
      up, down = nil, nil
    end
  else
    up = arrowButton(sb, SB_UP, "UIPanelScrollUpButtonTemplate")
    down = arrowButton(sb, SB_DOWN, "UIPanelScrollDownButtonTemplate")
  end
  local pad = (up and down) and 16 or 0
  sb:SetPoint("TOPRIGHT", owner, "TOPRIGHT", 0, -pad)
  sb:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, pad)
  if up and down then
    up:ClearAllPoints()
    up:SetPoint("BOTTOM", sb, "TOP", 0, 0)
    down:ClearAllPoints()
    down:SetPoint("TOP", sb, "BOTTOM", 0, 0)
    up:SetScript("OnClick", function() onStep(-1) end)
    down:SetScript("OnClick", function() onStep(1) end)
    sb.up, sb.down = up, down
  elseif up then up:Hide() elseif down then down:Hide() end
  if modern then
    -- Track and thumb in the minimal art; the slider's own thumb texture is
    -- an invisible box the three thumb pieces fill.
    local groove = sb:CreateTexture(nil, "BACKGROUND")
    groove:SetPoint("TOP")
    groove:SetPoint("BOTTOM")
    groove:SetWidth(atlasW(MIN .. "track-top", 8))
    groove:SetColorTexture(0, 0, 0, 0)
    stack3(sb, groove, "BACKGROUND", MIN .. "track-top", "!" .. MIN .. "track-middle", MIN .. "track-bottom")
    local base = ns.AtlasInfo(MIN .. "thumb-middle") and (MIN .. "thumb-") or (MIN .. "small-thumb-")
    local thumb = sb:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(atlasW(base .. "top", 8), 36)
    thumb:SetColorTexture(0, 0, 0, 0)
    sb:SetThumbTexture(thumb)
    local pieces = stack3(sb, thumb, "OVERLAY", base .. "top", base .. "middle", base .. "bottom")
    if not pieces then thumb:SetColorTexture(C.border[1], C.border[2], C.border[3], 1) end
    -- Brighter under the pointer, as the game's own.
    local function lit(on)
      for _, p in ipairs(pieces or {}) do p:SetAlpha(on and 1 or 0.8) end
    end
    lit(false)
    sb:SetScript("OnEnter", function() lit(true) end)
    sb:SetScript("OnLeave", function() lit(false) end)
  else
  -- Track: a dark groove, narrower than the knob.
  local track = sb:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("TOP", 0, 2)
  track:SetPoint("BOTTOM", 0, -2)
  track:SetWidth(10)
  track:SetColorTexture(0, 0, 0, 0.45)
  local thumb = sb:CreateTexture(nil, "OVERLAY")
  if ns.HasFile(SB_KNOB) then
    thumb:SetTexture(SB_KNOB)
    -- The 32x32 file's knob, 16x24 px of it shown at 1:1.
    thumb:SetTexCoord(0.25, 0.75, 0.125, 0.875)
    thumb:SetSize(16, 24)
  else
    track:SetWidth(8)
    thumb:SetSize(8, 36)
    thumb:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)
  end
  sb:SetThumbTexture(thumb)
  end
  sb:SetMinMaxValues(0, 0)
  sb:SetValueStep(1)
  sb:SetValue(0)
  sb:SetScript("OnValueChanged", function(_, v) onValue(v) end)
  -- Arrows grey out at the ends.
  function sb:SyncArrows()
    if not self.up then return end
    local lo, hi = self:GetMinMaxValues()
    local v = self:GetValue()
    if v <= lo then self.up:Disable() else self.up:Enable() end
    if v >= hi then self.down:Disable() else self.down:Enable() end
  end
  return sb
end

-- Auction House category art for TreeList groups, by depth (top, second,
-- third level); "-select" marks an open group, "-highlight" the hover.
local NAV = "auctionhouse-nav-button"
-- 0.10.5: drawn as retail's Auction House does. Each atlas keeps its own
-- pixel height (the button art is ~31px: a 20px button plus its shadow),
-- only the middle stretches sideways. Top level: the base button, gold
-- text; lower levels: the "secondary" button, white text, indented.
-- Retail ships these at 2x (base 272x64, select 264x42 for a 20px button):
-- art at least twice the button's height is drawn at half size, evenly.
local function navScale(atlas)
  local info = atlas and ns.AtlasInfo(atlas)
  return (info and (info.height or 0) >= 40) and 0.5 or 1
end

local function navAtlas(depth, suffix)
  suffix = suffix or ""
  if depth > 0 then
    return ns.FirstAtlas(NAV .. "-secondary" .. suffix, NAV .. suffix)
  end
  return ns.FirstAtlas(NAV .. suffix)
end
local NAV_H = 20 -- the button's own height inside the art
-- Hover glow per level: retail lights a sub-category with the select rim.
local function navHover(depth)
  if depth > 0 then return ns.FirstAtlas(NAV .. "-secondary-highlight", NAV .. "-select"), "ADD" end
  return ns.FirstAtlas(NAV .. "-highlight"), "BLEND"
end
-- 0.10.3: the classic Auction House filter buttons fit closer (flat 20px
-- bar, gold tab glow); the atlas above is the fallback.
local CLASSIC_NAV = "Interface\\AuctionFrame\\UI-AuctionFrame-FilterBg"
local CLASSIC_HL = "Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight"
function ns.ClassicNav()
  return ns.HasFile(CLASSIC_NAV) and ns.HasFile(CLASSIC_HL)
end
local ROW_HL = "auctionhouse-ui-row-highlight"
local ROW_SEL = "auctionhouse-ui-row-select"

-- ---------------------------------------------------------------------------
-- Favourites: a star on list entries. ns.db.pins = { { kind =, id = } }.
-- Starred entries go to the top of their list (alphabetically); the
-- Inspector lists them all under Favorites.

local pinSet
local starTrees = setmetatable({}, { __mode = "k" })

local function pinKey(kind, id) return kind .. ":" .. tostring(id) end

function ns.CanPin(kind, id)
  return kind ~= nil and id ~= nil and type(id) ~= "table" and ns.KIND_LABEL ~= nil and ns.KIND_LABEL[kind] ~= nil
end

function ns.IsPinned(kind, id)
  if not ns.CanPin(kind, id) or not ns.db then return false end
  if not pinSet then
    pinSet = {}
    for _, p in ipairs(ns.db.pins or {}) do pinSet[pinKey(p.kind, p.id)] = true end
  end
  return pinSet[pinKey(kind, id)] == true
end

function ns.TogglePin(kind, id)
  if not ns.CanPin(kind, id) or not ns.db then return end
  ns.db.pins = ns.db.pins or {}
  local found
  for i, p in ipairs(ns.db.pins) do
    if p.kind == kind and p.id == id then found = i end
  end
  if found then
    table.remove(ns.db.pins, found)
  else
    ns.db.pins[#ns.db.pins + 1] = { kind = kind, id = id }
  end
  pinSet = nil
  for t in pairs(starTrees) do t:Resort() end
  if ns.Inspector and ns.Inspector.RefreshHistory then ns.Inspector:RefreshHistory() end
end

-- The Auction House favourite star (native size), else the raid star icon.
local STAR_ON, STAR_OFF = "auctionhouse-icon-favorite", "auctionhouse-icon-favorite-off"
local STAR_FILE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"

local function paintStar(s, on)
  local t = s.tex
  local atlas = on and STAR_ON or STAR_OFF
  t:ClearAllPoints()
  t:SetPoint("CENTER")
  local info = ns.AtlasInfo(atlas)
  if info then
    -- The atlas is drawn large; fit it in 14px, the same scale both ways.
    t:SetAtlas(atlas)
    local w, h = info.width or 14, info.height or 14
    local k = 14 / math.max(w, h, 1)
    t:SetSize(math.floor(w * k + 0.5), math.floor(h * k + 0.5))
    t:SetDesaturated(false)
    t:SetAlpha(on and 1 or 0.55)
  else
    t:SetTexture(STAR_FILE)
    t:SetTexCoord(0, 1, 0, 1)
    t:SetSize(14, 14)
    t:SetDesaturated(not on)
    t:SetAlpha(on and 1 or 0.3)
  end
end

local function byLabel(a, b) return (a.label or "") < (b.label or "") end

function ns.TreeList(parent, opts)
  opts = opts or {}
  local SCALE = ns.TextScale()
  local ROW_H = math.floor((opts.rowH or 24) * SCALE + 0.5)
  local ICON_SZ = math.max(14, math.floor(18 * SCALE + 0.5))
  local TOGGLE_SZ = math.max(12, math.floor(14 * SCALE + 0.5))
  local STAR_SZ = math.max(14, math.floor(16 * SCALE + 0.5))
  local self = CreateFrame("Frame", nil, parent)
  treeLists[self] = true
  self.open = opts.open or {}
  -- 0.16.1: a list on a book page writes in ink unless told otherwise.
  if opts.ink == nil and parent and parent.ink then opts.ink = true end
  self.ink = opts.ink and true or false
  self.nodes = {}
  self.flat = {}
  self.rows = {}
  self.offset = 0
  self.selectedKey = nil
  -- The last clicked group or entry: only groups on its path get the gold
  -- "selected" rim, so a group opened earlier doesn't stay lit.
  self.focusKey = nil
  self.focusPath = {}
  self.forceOpen = false

  local sb = ns.ScrollBar(self, function(v)
    if self.syncing then return end
    self.offset = math.floor(v + 0.5)
    self:Refresh()
  end, function(delta)
    self.offset = self.offset + delta * 3
    self:Refresh()
  end)
  self.scrollbar = sb

  -- 0.16: a frame that scrolls with the rows, above the first one (the
  -- Overview page's map; SetHeader). It takes whole row slots at the top of
  -- the list, so the list still scrolls a row at a time: rows in its slots
  -- stay hidden until it scrolls away. Clipped to the list, clear of the
  -- scroll bar.
  local clip = CreateFrame("Frame", nil, self)
  clip:SetPoint("TOPLEFT")
  clip:SetPoint("BOTTOMRIGHT", -20, 0)
  if clip.SetClipsChildren then clip:SetClipsChildren(true) end
  self.headerClip = clip
  local HEADER_GAP = 8
  local header -- SetHeader
  local function headerRows()
    local hdr = header
    if not hdr then return 0 end
    return math.ceil(((hdr:GetHeight() or 0) + HEADER_GAP) / ROW_H)
  end

  -- Entries get the Auction House results-row glow (not on parchment).
  local skinRows = (not opts.ink) and ns.AtlasInfo(ROW_SEL) and ns.AtlasInfo(ROW_HL) and true or false

  local function styleRowTheme(r)
    if skinRows then return end
    local dark = ns.DarkPages()
    if opts.ink and not dark then
      -- Light parchment: darken the selected row with a warm sepia wash so
      -- green and coloured ink gains contrast instead of washing out in yellow.
      r.sel:SetColorTexture(1, 1, 1, 1)
      local okG = CreateColor and pcall(r.sel.SetGradient, r.sel, "HORIZONTAL",
        CreateColor(0.32, 0.16, 0.02, 0.22), CreateColor(0.32, 0.16, 0.02, 0.03))
      if not okG then r.sel:SetColorTexture(0.32, 0.16, 0.02, 0.16) end
      r.bar:SetColorTexture(0.48, 0.22, 0.02, 1)
      if r.hl then r.hl:SetColorTexture(0.32, 0.16, 0.02, 0.10) end
    else
      r.sel:SetColorTexture(1, 1, 1, 1)
      local okG = CreateColor and pcall(r.sel.SetGradient, r.sel, "HORIZONTAL",
        CreateColor(1, 0.82, 0, 0.24), CreateColor(1, 0.82, 0, 0.03))
      if not okG then r.sel:SetColorTexture(C.select[1], C.select[2], C.select[3], 1) end
      r.bar:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
      if r.hl then r.hl:SetColorTexture(1, 1, 1, 0.06) end
    end
  end

  local function makeRow(i)
    local r = CreateFrame("Button", nil, self)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", -20, -(i - 1) * ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    -- Section band (a stat-box header): tinted strip with a thin rule under it.
    r.band = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.band:SetPoint("TOPLEFT", 0, -2)
    r.band:SetPoint("BOTTOMRIGHT", 0, 1)
    r.rule = r:CreateTexture(nil, "BORDER")
    r.rule:SetPoint("BOTTOMLEFT", 0, 1)
    r.rule:SetPoint("BOTTOMRIGHT", 0, 1)
    r.rule:SetHeight(1)
    -- Selection wash + left bar (styled per light/dark page mode).
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints()
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetWidth(3)
    r.bar:SetPoint("TOPLEFT")
    r.bar:SetPoint("BOTTOMLEFT")
    r.toggle = r:CreateTexture(nil, "ARTWORK")
    r.toggle:SetSize(TOGGLE_SZ, TOGGLE_SZ)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ICON_SZ, ICON_SZ)
    if opts.stars then
      -- Its own button, so a click on the star doesn't open the entry.
      local s = CreateFrame("Button", nil, r)
      s:SetSize(STAR_SZ, STAR_SZ)
      s.tex = s:CreateTexture(nil, "OVERLAY")
      s:SetScript("OnClick", function()
        local n = r.entry and r.entry.node
        if n then ns.TogglePin(n.kind, n.id) end
      end)
      s:SetScript("OnEnter", function(b)
        local n = r.entry and r.entry.node
        if not n then return end
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.T(ns.IsPinned(n.kind, n.id) and "Remove from favorites" or "Add to favorites"))
        GameTooltip:Show()
      end)
      s:SetScript("OnLeave", ns.HideTooltip)
      r.star = s
    end
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.right:SetPoint("RIGHT", -8, 0)
    r.right:SetJustifyH("RIGHT")
    if SCALE ~= 1 then
      local f, s, fl = r.right:GetFont()
      if f and s then r.right:SetFont(f, math.floor(s * SCALE + 0.5), fl) end
    end
    -- Drop-chance bar under the percentage (n.chance, out of 10000).
    r.cbarBg = r:CreateTexture(nil, "BORDER", nil, 2)
    r.cbarBg:SetHeight(3)
    r.cbarBg:SetWidth(48)
    r.cbarBg:SetPoint("BOTTOMRIGHT", -8, 2)
    r.cbarBg:SetColorTexture(0, 0, 0, 0.45)
    r.cbar = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.cbar:SetHeight(3)
    r.cbar:SetPoint("BOTTOMLEFT", r.cbarBg, "BOTTOMLEFT")
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    r.hl = hl
    styleRowTheme(r)
    -- Native skin: category buttons for groups, the results-row glow for
    -- entries (Auction House art), when the client has it.
    r.nav = ns.Slice3(r, "BACKGROUND", 2)
    r.navSel = ns.Slice3(r, "BORDER", 1)
    r.navHl = ns.Slice3(r, "HIGHLIGHT", 1, "ADD")
    r.rowHl = r:CreateTexture(nil, "HIGHLIGHT", nil, 1)
    r.rowHl:SetAllPoints()
    r.rowHl:Hide()
    if skinRows then
      r.sel:SetAtlas(ROW_SEL)
      r.sel:SetVertexColor(1, 1, 1, 1)
      r.rowHl:SetAtlas(ROW_HL)
      r.rowHl:SetBlendMode("ADD")
    end
    r:SetScript("OnClick", function(btn) self:OnRowClick(btn) end)
    r:SetScript("OnEnter", function(btn)
      local e = btn.entry
      if e and opts.onEnter then opts.onEnter(e.node, btn) end
    end)
    r:SetScript("OnLeave", function(btn)
      if opts.onLeave then opts.onLeave(btn.entry and btn.entry.node, btn) end
    end)
    return r
  end

  -- Open state: stored true/false; never touched means the node's startOpen.
  local function isOpen(n)
    if self.forceOpen then return true end
    local v = self.open[n.key]
    if v == nil then return n.startOpen and true or false end
    return v and true or false
  end

  -- Keys of the focused node and every group above it.
  local function findPath(nodes, key, acc)
    for _, n in ipairs(nodes) do
      if n.key == key then
        acc[#acc + 1] = n.key
        return true
      end
      if n.children and findPath(n.children, key, acc) then
        if n.key ~= nil then acc[#acc + 1] = n.key end
        return true
      end
    end
    return false
  end
  local function updateFocus()
    local set, key = {}, self.focusKey
    if key ~= nil then
      local acc = {}
      if findPath(self.nodes, key, acc) then
        for _, k in ipairs(acc) do set[k] = true end
      end
    end
    self.focusPath = set
  end

  local function walk(nodes, depth, out)
    for _, n in ipairs(nodes) do
      out[#out + 1] = { node = n, depth = depth }
      if n.children and isOpen(n) then
        walk(n.children, depth + 1, out)
      end
    end
  end

  function self:Paint(row, e)
    local n, depth = e.node, e.depth
    row.entry = e
    local isGroup = n.children ~= nil
    local opened = isGroup and isOpen(n)
    local lit = opened and n.key ~= nil and self.focusPath[n.key] and true or false
    local selected = (not isGroup) and (not n.header) and n.key ~= nil and self.selectedKey == n.key

    local ink = opts.ink
    -- Groups are category buttons (Auction House art), indented by depth;
    -- an open category gets the gold "selected" rim, sections excepted
    -- (they start open). Parchment keeps its own look.
    local nav, inset = false, math.min(depth, 2) * 10
    -- 0.10.4: retail's Auction House category buttons first (the modern
    -- look); the classic filter bar only where the client lacks them.
    if isGroup and not ink and not navAtlas(depth) and ns.ClassicNav() then
      -- The classic Auction House filter button (20px), its tab glow for
      -- hover and, kept lit, for an open group.
      -- At its native 20px height, centred in the row (never squashed).
      local pT = math.max(0, math.floor((ROW_H - 20) / 2))
      local pB = math.max(0, ROW_H - 20 - pT)
      nav = row.nav:PaintFile(CLASSIC_NAV, 0, 0.53125, 0, 0.625, 136, inset, pT, 0, pB, 8)
      if lit and not n.section then
        row.navSel:PaintFile(CLASSIC_HL, 0, 1, 0, 1, 128, inset, pT, 0, pB, 12, "ADD")
      else
        row.navSel:Hide()
      end
      row.navHl:PaintFile(CLASSIC_HL, 0, 1, 0, 1, 128, inset, pT, 0, pB, 12, "ADD")
    elseif isGroup and not ink then
      -- The 20px button centred in the row; the art starts at its top, its
      -- shadow runs below. Retail offsets: base art 2px left of the button
      -- and 4px past its right, secondary art 1px in.
      local top = math.max(0, math.floor((ROW_H - NAV_H) / 2))
      local artL = depth == 0 and (inset - 2) or (inset + 1)
      local base = navAtlas(depth)
      nav = row.nav:PaintNative(base, artL, top, -4, 12, nil, navScale(base)) and true or false
      if nav then
        -- Rim (open group) and hover glow: their own height (same scale),
        -- on the button's top. Retail places them on the visible bar: 1px
        -- past it each side at the top level; on lower levels the secondary
        -- art's bar starts 10px in (its left is empty), so they do too.
        local function overlay(s, atlas, mode)
          local info = atlas and ns.AtlasInfo(atlas)
          local k = navScale(atlas)
          local h = info and math.floor((info.height or NAV_H) * k + 0.5) or NAV_H
          local l, r = inset - 1, -1
          if depth > 0 then l, r = inset + 10, 0 end
          local y = top + math.floor((NAV_H - h) / 2 + 0.5)
          if not (atlas and s:PaintNative(atlas, l, y, r, 12, mode, k)) then
            s:Hide()
          end
        end
        overlay(row.navSel, (lit and not n.section) and navAtlas(depth, "-select") or nil, "BLEND")
        overlay(row.navHl, navHover(depth))
      end
    end
    if not nav then
      row.nav:Hide()
      row.navSel:Hide()
      row.navHl:Hide()
    end
    row.hl:SetShown(not nav and not (skinRows and not isGroup))
    row.rowHl:SetShown(skinRows and not isGroup)
    local band = isGroup and depth == 0 and n.section and not nav
    row.bg:SetColorTexture(0, 0, 0, 0)
    if band then
      if ink and ns.DarkPages() then
        row.band:SetColorTexture(0, 0, 0, 0.24)
        row.rule:SetColorTexture(0.85, 0.68, 0.24, 0.45)
      elseif ink then
        row.band:SetColorTexture(0.36, 0.2, 0.05, 0.14)
        row.rule:SetColorTexture(0.36, 0.2, 0.05, 0.45)
      else
        row.band:SetColorTexture(0.16, 0.16, 0.16, 0.85)
        row.rule:SetColorTexture(0.78, 0.6, 0.17, 0.55)
      end
    end
    row.band:SetShown(band and true or false)
    row.rule:SetShown(band and true or false)
    row.sel:SetShown(selected)
    row.bar:SetShown(selected and not skinRows)

    -- Fonts: quest-log headers for top groups, Morpheus for parchment sections.
    -- Always set from the base size: once SetFont has run on a font string
    -- its own font overrides SetFontObject, so scaling what GetFont returns
    -- grew the text again on every repaint.
    if band and ink then
      local okM, setM = pcall(row.text.SetFont, row.text, ns.MORPHEUS, math.floor(15 * SCALE + 0.5), "")
      if not (okM and setM ~= false) then
        local bf, bs, bfl = GameFontNormal:GetFont()
        if bf and bs then row.text:SetFont(bf, math.floor(bs * SCALE + 0.5), bfl or "") end
      end
      row.text:SetShadowOffset(0, 0)
    else
      -- Category buttons take retail's small gold font; other headers the
      -- quest-log one.
      local obj = (isGroup and depth == 0)
        and ((nav and not n.section) and GameFontNormalSmall or GameFontNormal)
        or GameFontHighlightSmall
      local bf, bs, bfl = obj:GetFont()
      if bf and bs then
        row.text:SetFont(bf, math.floor(bs * SCALE + 0.5), bfl or "")
      else
        row.text:SetFontObject(obj)
      end
      row.text:SetShadowOffset(ink and 0 or 1, ink and 0 or -1)
    end
    row.right:SetShadowOffset(ink and 0 or 1, ink and 0 or -1)

    local left = 6 + depth * 16
    if nav and not n.section then
      -- Category buttons have no +/-: the gold rim marks the open ones on
      -- the path of the last click.
      row.toggle:Hide()
      -- Retail's text offsets: 8px on a top-level button, 18px on a lower
      -- one (its bar starts 10px in).
      left = inset + (depth == 0 and 8 or 18)
    elseif isGroup then
      row.toggle:ClearAllPoints()
      row.toggle:SetPoint("LEFT", left, 0)
      row.toggle:SetTexture(opened and MINUS or PLUS)
      row.toggle:Show()
      left = left + 18
    else
      row.toggle:Hide()
    end
    -- The favourite star, before the icon.
    if row.star then
      -- n.pinGroup: a group that is an entry itself (an item set) can be starred.
      if (not isGroup or n.pinGroup) and not n.header and not n.muted and ns.CanPin(n.kind, n.id) then
        row.star:ClearAllPoints()
        row.star:SetPoint("LEFT", left - 2, 0)
        paintStar(row.star, ns.IsPinned(n.kind, n.id))
        row.star:Show()
        left = left + 16
      else
        row.star:Hide()
      end
    end
    -- NPC rows get a little portrait (Options can turn them off).
    local pid = (not isGroup) and (n.portrait or (n.kind == "npc" and n.id)
      or (n.link and n.link.kind == "npc" and n.link.id)) or nil
    if pid and not (ns.db and ns.db.portraits == false) then
      -- (The portrait follows its NPC from row to row: PortraitPool.)
      self.portraits = self.portraits or ns.PortraitPool(ICON_SZ, opts.staticPortraits)
      self.portraits:Want(row, pid, left)
      row.icon:Hide()
      left = left + ICON_SZ + 4
    else
      if self.portraits then self.portraits:Want(row, nil) end
      if n.icon then
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", left, 0)
        row.icon:SetTexture(n.icon)
        row.icon:Show()
        left = left + ICON_SZ + 4
      else
        row.icon:Hide()
      end
    end

    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", left, 0)
    row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)

    local col = n.color
    if ink then
      if col == C.link then
        col = ns.INK.link
      elseif col == C.gold then
        col = ns.INK.header
      elseif col then
        col = ns.Ink(col)
      elseif n.header or (isGroup and depth == 0) then
        col = ns.INK.header
      elseif n.muted then
        col = ns.INK.muted
      elseif isGroup and ns.DarkPages() then
        col = C.subhead
      else
        col = ns.INK.text
      end
    elseif not col then
      if n.header or (isGroup and depth == 0) then
        col = C.gold
      elseif n.muted then
        col = C.muted
      elseif nav then
        col = C.text -- white on the lower category buttons, as in the Auction House
      elseif isGroup then
        col = C.subhead
      else
        col = C.text
      end
    end
    local tx = ink and ns.InkCodes or tostring
    row.text:SetTextColor(col[1], col[2], col[3])
    row.text:SetText(tx(n.label or ""))
    local rc = ink and ns.INK.muted or C.muted
    row.right:SetTextColor(rc[1], rc[2], rc[3])
    if isGroup then
      -- A group that is an entry (an item set) keeps its own line.
      row.right:SetText(tx(n.right or tostring(n.count or "")))
    else
      row.right:SetText(tx(n.right or ""))
    end
    -- 0.13: your reputation as a bar (Factions list).
    local rep = (not isGroup) and n.rep
    if rep then
      if not row.rep then
        row.rep = ns.RepBar(row, 120, 12)
        row.rep:SetPoint("RIGHT", -8, 0)
      end
      row.rep:SetRep(rep, true)
      row.right:SetText("")
      row.text:SetPoint("RIGHT", row.rep, "LEFT", -6, 0)
    elseif row.rep then
      row.rep:Hide()
    end
    local hasBar = (not isGroup) and type(n.chance) == "number" and n.chance > 0
    row.right:ClearAllPoints()
    row.right:SetPoint("RIGHT", -8, hasBar and 2 or 0)
    row.cbarBg:SetShown(hasBar)
    row.cbar:SetShown(hasBar)
    if hasBar then
      local f, bc = ns.ChanceBar(n.chance)
      row.cbar:SetWidth(math.max(1, 48 * f))
      row.cbar:SetColorTexture(bc[1], bc[2], bc[3], 0.9)
    end
  end

  function self:ApplyPageTheme()
    for _, r in ipairs(self.rows) do styleRowTheme(r) end
    if opts.ink and self.emptyFs then
      self.emptyFs:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
    end
    self:Refresh()
  end

  -- 0.16.2: Options > Text size, live: rows take the new height and fonts
  -- (Paint sets the row text from its base size), then repaint.
  function self:ApplyTextScale()
    local s = ns.TextScale()
    if s == SCALE then return end
    SCALE = s
    ROW_H = math.floor((opts.rowH or 24) * SCALE + 0.5)
    ICON_SZ = math.max(14, math.floor(18 * SCALE + 0.5))
    TOGGLE_SZ = math.max(12, math.floor(14 * SCALE + 0.5))
    STAR_SZ = math.max(14, math.floor(16 * SCALE + 0.5))
    if self.portraits and self.portraits.SetSize then self.portraits:SetSize(ICON_SZ) end
    local rf, rs, rfl = GameFontDisableSmall:GetFont()
    for i, r in ipairs(self.rows) do
      r:SetHeight(ROW_H)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      r:SetPoint("TOPRIGHT", -20, -(i - 1) * ROW_H)
      r.icon:SetSize(ICON_SZ, ICON_SZ)
      r.toggle:SetSize(TOGGLE_SZ, TOGGLE_SZ)
      if r.star then r.star:SetSize(STAR_SZ, STAR_SZ) end
      if rf and rs then r.right:SetFont(rf, math.floor(rs * SCALE + 0.5), rfl or "") end
    end
    if self.emptyFs then
      local ef, es, efl = GameFontDisable:GetFont()
      if ef and es then self.emptyFs:SetFont(ef, math.floor(es * SCALE + 0.5), efl or "") end
    end
    self:Refresh()
  end

  function self:Refresh()
    local h = self:GetHeight() or 0
    local visible = math.max(1, math.floor(h / ROW_H))
    while #self.rows < visible do
      self.rows[#self.rows + 1] = makeRow(#self.rows + 1)
    end
    local total = #self.flat
    local hdrRows = headerRows()
    local maxOff = math.max(0, hdrRows + total - visible)
    if self.offset > maxOff then self.offset = maxOff end
    if self.offset < 0 then self.offset = 0 end

    self.syncing = true
    sb:SetMinMaxValues(0, maxOff)
    sb:SetValue(self.offset)
    self.syncing = false
    sb:SetShown(maxOff > 0)
    sb:SyncArrows()

    local hdr = header
    if hdr then
      local top = self.offset * ROW_H
      hdr:ClearAllPoints()
      hdr:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, top)
      hdr:SetPoint("TOPRIGHT", clip, "TOPRIGHT", 0, top)
      hdr:SetShown(self.offset < hdrRows)
    end

    if self.portraits then self.portraits:Begin(visible) end
    for i = 1, #self.rows do
      local row = self.rows[i]
      local e = self.flat[self.offset + i - hdrRows]
      if e and i <= visible then
        self:Paint(row, e)
        row:Show()
      else
        row.entry = nil
        row:Hide()
      end
    end
    if self.portraits then self.portraits:Finish(self.rows) end
    -- 0.13: a hint where the list is empty (SetEmpty).
    if total == 0 and self.emptyText then
      if not self.emptyFs then
        self.emptyFs = self:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        self.emptyFs:SetJustifyH("CENTER")
        self.emptyFs:SetSpacing(3)
        local ef, es, efl = GameFontDisable:GetFont()
        if ef and es then self.emptyFs:SetFont(ef, math.floor(es * SCALE + 0.5), efl or "") end
        if opts.ink then
          self.emptyFs:SetTextColor(ns.INK.muted[1], ns.INK.muted[2], ns.INK.muted[3])
          self.emptyFs:SetShadowOffset(0, 0)
        end
      end
      -- under the header, if any
      local y = -24 - math.max(0, hdrRows - self.offset) * ROW_H
      self.emptyFs:ClearAllPoints()
      self.emptyFs:SetPoint("TOPLEFT", 16, y)
      self.emptyFs:SetPoint("TOPRIGHT", -16, y)
      self.emptyFs:SetText(self.emptyText)
      self.emptyFs:SetShown(y > -(h - 12))
    elseif self.emptyFs then
      self.emptyFs:Hide()
    end
  end

  -- 0.13: text shown while the list has no rows (nil: none).
  function self:SetEmpty(text)
    self.emptyText = text
    self:Refresh()
  end

  function self:Rebuild()
    local out = {}
    updateFocus()
    walk(self.nodes, 0, out)
    self.flat = out
    self:Refresh()
  end

  -- Starred entries first in every list (alphabetically), the rest in their
  -- own order; a group with keepOrder (history) is left as it is. The first
  -- order of each list is kept, so an entry unstarred goes back to its place.
  local orig = setmetatable({}, { __mode = "k" })
  local written = setmetatable({}, { __mode = "k" })
  local function changedOutside(arr)
    local w = written[arr]
    if not w or #w ~= #arr then return true end
    for i = 1, #arr do
      if w[i] ~= arr[i] then return true end
    end
    return false
  end
  local function pinSort(arr)
    local base = orig[arr]
    -- The tab re-sorted or refilled this list itself: take its new order.
    if base and changedOutside(arr) then base = nil end
    if not base then
      base = {}
      for i, n in ipairs(arr) do base[i] = n end
      orig[arr] = base
    end
    local pinned, rest = {}, {}
    for _, n in ipairs(base) do
      if n.children then
        if not n.keepOrder then pinSort(n.children) end
        rest[#rest + 1] = n
      elseif ns.IsPinned(n.kind, n.id) then
        pinned[#pinned + 1] = n
      else
        rest[#rest + 1] = n
      end
    end
    table.sort(pinned, byLabel)
    local i = 0
    for _, n in ipairs(pinned) do i = i + 1; arr[i] = n end
    for _, n in ipairs(rest) do i = i + 1; arr[i] = n end
    local w = {}
    for k = 1, #arr do w[k] = arr[k] end
    written[arr] = w
  end

  function self:Resort()
    if opts.stars then pinSort(self.nodes) end
    self:Rebuild()
  end

  function self:SetNodes(nodes)
    self.nodes = nodes or {}
    if opts.stars then pinSort(self.nodes) end
    self:Rebuild()
  end
  if opts.stars then starTrees[self] = true end

  function self:SetSelected(key)
    self.selectedKey = key
    if key ~= nil then self.focusKey = key end
    updateFocus()
    self:Refresh()
  end

  -- Unfolds the groups above the entry with this key, selects it and
  -- scrolls it into the middle. False when the tree doesn't hold it (a
  -- search or filter hides it).
  function self:Reveal(key)
    local acc = {}
    if key == nil or not findPath(self.nodes, key, acc) then return false end
    for i = 2, #acc do self.open[acc[i]] = true end
    self.selectedKey = key
    self.focusKey = key
    self:Rebuild()
    for i, e in ipairs(self.flat) do
      if e.node.key == key then
        local visible = math.max(1, math.floor((self:GetHeight() or 0) / ROW_H))
        self.offset = math.max(0, i + headerRows() - math.floor(visible / 2) - 1)
        break
      end
    end
    self:Refresh()
    return true
  end

  -- The node with this key anywhere in the tree, or nil.
  function self:Find(key)
    local function findNode(nodes)
      for _, n in ipairs(nodes or {}) do
        if n.key == key then return n end
        local hit = n.children and findNode(n.children)
        if hit then return hit end
      end
    end
    return key ~= nil and findNode(self.nodes) or nil
  end

  function self:ScrollToTop()
    self.offset = 0
    self:Refresh()
  end

  -- 0.16: frame (or nil) shown above the first row, scrolling with the list.
  -- The list takes it into its clip frame and places it; call again (or
  -- Refresh) when its height changes.
  function self:SetHeader(frame)
    if header and header ~= frame then header:Hide() end
    header = frame
    if frame and frame:GetParent() ~= clip then frame:SetParent(clip) end
    self:Refresh()
  end

  function self:OnRowClick(btn)
    local e = btn.entry
    if not e then return end
    local n = e.node
    if n.children then
      local cur = self.open[n.key]
      if cur == nil then cur = n.startOpen and true or false end
      self.open[n.key] = not cur
      -- 0.16: folding a group folds every group under it too, so it opens
      -- again on its first level only.
      if cur then
        local function fold(kids)
          for _, c in ipairs(kids) do
            if c.children then
              if c.key then self.open[c.key] = false end
              fold(c.children)
            end
          end
        end
        fold(n.children)
      end
      self.focusKey = n.key
      -- A tab that previews groups (opts.onGroup) shows the group now, so
      -- no entry stays selected.
      if opts.onGroup then self.selectedKey = nil end
      self:Rebuild()
      if opts.onGroup then opts.onGroup(n) end
    elseif n.header then
      return
    elseif n.run then
      -- An action row ("See all" on the Overview page).
      n.run()
    else
      -- Shift-click (the game's chat-link click) puts the entry in chat.
      if opts.chatLink ~= false and ns.Links and ns.Links.TryRowLink(n) then return end
      if n.key then
        self.selectedKey = n.key
        self.focusKey = n.key
      end
      updateFocus()
      self:Refresh()
      if opts.onSelect then opts.onSelect(n) end
    end
  end

  self:EnableMouseWheel(true)
  self:SetScript("OnMouseWheel", function(_, delta)
    self.offset = self.offset - delta * 3
    self:Refresh()
  end)
  self:SetScript("OnSizeChanged", function() self:Refresh() end)

  return self
end

-- ---------------------------------------------------------------------------
-- LineList: a stack of text lines for detail panes.
-- lines = { { text = "...", kind = "header" | "muted" | nil, color = {r,g,b} } }
function ns.LineList(parent, anchor, maxLines)
  local L = { fs = {} }
  for i = 1, maxLines do
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    if i == 1 then
      fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
    else
      fs:SetPoint("TOPLEFT", L.fs[i - 1], "BOTTOMLEFT", 0, -5)
    end
    fs:SetPoint("RIGHT", parent, "RIGHT", -20, 0)
    L.fs[i] = fs
  end
  function L:Set(lines)
    for i = 1, #self.fs do
      local fs, ln = self.fs[i], lines[i]
      if ln then
        local c = ln.color
        if not c then
          if ln.kind == "header" then
            c = C.gold
          elseif ln.kind == "muted" then
            c = C.muted
          else
            c = C.text
          end
        end
        fs:SetText(ln.text or "")
        fs:SetTextColor(c[1], c[2], c[3])
        fs:Show()
      else
        fs:SetText("")
        fs:Hide()
      end
    end
  end
  return L
end

-- 0.13: the hint an empty tab list shows. filter: the search text; extra:
-- why else it could be empty (the Filters popup, a check box).
function ns.ListHint(filter, extra)
  if filter and filter ~= "" then
    return string.format(ns.T("Nothing matches \"%s\"."), filter) .. "\n"
      .. ns.T("Try fewer letters, or Search everything in the Inspector.")
  end
  if extra then return extra end
  return ns.T("Nothing to show yet.")
end
