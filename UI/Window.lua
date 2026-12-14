local ADDON, ns = ...

local W = { tabs = {}, order = {} }
ns.Window = W

-- 0.16.1: the window is an open book. A leather cover (gold tooling, bronze
-- corner filigree) holds two pages (the game's spellbook page where the
-- client has it, else our parchment) split by the spine in the very
-- middle; the tabs are silk ribbon bookmarks hanging over the top of the
-- pages. The list of every tab fills the left page and its entry the right
-- one (ns.LIST_W, ns.SPINE_GAP).
--
-- The book has one size. It is laid out once, so cover, spine and pages
-- never stretch; the corner grip (and Options > Scale) scales it evenly.
--
-- Layout, in the book's own pixels:
-- Each page is the game's spellbook page drawn whole: as tall as the page
-- room, as wide as the art's own shape then makes it (810 x 646 once the
-- rows above its border are cut), so the two meet at the spine as the
-- spellbook's do.
local HEIGHT = 748
local SIDE, TOP, BOTTOM = 12, 38, 12   -- cover showing around the pages (the top holds the title band)
local GOLD_INSET = 9                   -- the cover's tooled gold line, in from its edges
local RIBBON_DROP = 6                  -- the ribbons' tops below the page's top
local PAGE_H = HEIGHT - TOP - BOTTOM   -- 698
-- Portrait pages matching the in-game Spellbook's ~0.88:1 page proportions
-- while keeping the whole page art (outer rim to spine fold).
local SQUEEZE = 0.70
local PAGE_W = math.floor(PAGE_H * 810 / 646 * SQUEEZE + 0.5) -- 613
local WIDTH = 2 * PAGE_W + 2 * SIDE    -- 1250
-- Page margins, inside the art's border: its outer edge, at the spine.
local OUTER, GUTTER = 38, 26
local RIBBON_ROOM = 59                 -- page top kept for the ribbons
local FOOT = 40                        -- page bottom margin, above its border
local TILE = 512                       -- ParchmentTile's own size
local MIN_SCALE, MAX_SCALE = 0.5, 2.0  -- as Options > Scale
local DEFAULT_BRIGHTNESS, MIN_BRIGHTNESS, MAX_BRIGHTNESS = 0.60, 0.40, 1.00
local DEFAULT_OPACITY, MIN_OPACITY, MAX_OPACITY = 0.95, 0.20, 1.00
local DARK_PAGE_AT = 0.65              -- <= 65% uses light text & native quality colours
local SEARCH_W, SEARCH_H = 320, 26     -- Search everything, centred in the title band
local SEARCH_X = math.floor(WIDTH / 2 - SEARCH_W / 2 + 0.5)
-- Title and search sit midway between the gold line and the ribbons' tops,
-- the same room above them as below.
local BAND_MID = (GOLD_INSET + 0.5 + TOP + RIBBON_DROP) / 2
W.WIDTH, W.HEIGHT, W.MIN_SCALE, W.MAX_SCALE = WIDTH, HEIGHT, MIN_SCALE, MAX_SCALE
W.DEFAULT_BRIGHTNESS, W.MIN_BRIGHTNESS, W.MAX_BRIGHTNESS, W.DARK_PAGE_AT =
  DEFAULT_BRIGHTNESS, MIN_BRIGHTNESS, MAX_BRIGHTNESS, DARK_PAGE_AT
W.DEFAULT_OPACITY, W.MIN_OPACITY, W.MAX_OPACITY = DEFAULT_OPACITY, MIN_OPACITY, MAX_OPACITY
-- Every tab's list fills the left page up to the spine's gutter; the entry
-- starts as far past the spine: the two come out the same width (549).
ns.LIST_W = PAGE_W - OUTER - GUTTER
ns.SPINE_GAP = 2 * GUTTER

-- Ribbons: the 128 x 256 silk drawn as wide as each ribbon's icon and
-- name need, the same scale both ways; only its lower end shows (cropped,
-- never squeezed). Laid out between the cover's corner pieces.
local RIBBON_LEN, RIBBON_LEN_ON = 43, 53  -- how far a ribbon hangs (the open tab's longer)
local RIBBON_GAP = 4                      -- between ribbons
local RIBBON_PAD = 7                      -- inside a ribbon, each side
local RIBBON_ICON = 14
local RIBBON_ICON_ONLY = RIBBON_ICON + 2 * RIBBON_PAD + 4
local RIBBON_MIN = 48
-- Tabs anchored from the right end of the row.
local RIGHT_TABS = { options = true }
local RIBBON_TINT = {
  items = { 0.62, 0.14, 0.10 }, quests = { 0.22, 0.40, 0.18 }, npcs = { 0.18, 0.30, 0.56 },
  zones = { 0.14, 0.42, 0.40 }, factions = { 0.42, 0.24, 0.52 }, sets = { 0.64, 0.46, 0.10 },
  professions = { 0.66, 0.32, 0.10 }, dungeons = { 0.40, 0.08, 0.12 }, inspector = { 0.26, 0.33, 0.42 },
  options = { 0.34, 0.31, 0.28 },
}
local DEFAULT_TINT = { 0.45, 0.30, 0.18 }

-- A small icon before each tab's name: what the tab holds.
local I = "Interface\\Icons\\"
local TAB_ICON = {
  items = I .. "INV_Misc_Bag_08", quests = I .. "INV_Misc_Note_01", npcs = I .. "INV_Misc_Head_Human_01",
  zones = I .. "INV_Misc_Map_01", factions = I .. "INV_BannerPVP_02",
  professions = I .. "Trade_BlackSmithing", dungeons = I .. "INV_Misc_Bone_HumanSkull_01",
  inspector = I .. "INV_Misc_Spyglass_03", options = I .. "INV_Misc_Gear_01",
  sets = I .. "INV_Sword_39", -- Thunderfury, Blessed Blade of the Windseeker
}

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

local function bookTex(t)
  if t then
    W.bookArt = W.bookArt or {}
    W.bookArt[#W.bookArt + 1] = t
  end
  return t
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
-- Its corners are rounded (ROUND px): the hide is laid in pieces, a cross
-- of straight bands and four corner squares cut round by a circle mask.
-- Each piece takes its part of the 256 px tile by texture coordinates, so
-- the grain runs on across them without a seam.
local ROUND = 5
local LEATHER = 256
local RIM_DEPTH, RIM_ALPHA = 18, 0.25     -- the darker rim (light: a dark one read as a grey band)
local RIM = { 0.08, 0.04, 0.015 }
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local function drawCover(f)
  local R = ROUND
  -- a piece of hide over (x0, y0)-(x1, y1), in the book's pixels from its top left
  local function hide(x0, y0, x1, y1)
    local t = bookTex(tex(f, "BACKGROUND", -8))
    t:SetPoint("TOPLEFT", x0, -y0)
    t:SetSize(x1 - x0, y1 - y0)
    t:SetTexture(ns.TEX.leather, "REPEAT", "REPEAT")
    t:SetTexCoord(x0 / LEATHER, x1 / LEATHER, y0 / LEATHER, y1 / LEATHER)
    return t
  end
  hide(R, 0, WIDTH - R, HEIGHT)          -- the middle, top to bottom
  hide(0, R, R, HEIGHT - R)              -- the left band
  hide(WIDTH - R, R, WIDTH, HEIGHT - R)  -- the right band
  -- the rim's shade along each side, between the corners
  local dark, clear
  if CreateColor then
    dark, clear = CreateColor(RIM[1], RIM[2], RIM[3], RIM_ALPHA), CreateColor(RIM[1], RIM[2], RIM[3], 0)
  end
  local function shade(x0, y0, x1, y1, orient, a, b)
    if not dark then return end
    local t = bookTex(tex(f, "BORDER", 7))
    t:SetPoint("TOPLEFT", x0, -y0)
    t:SetSize(x1 - x0, y1 - y0)
    t:SetColorTexture(1, 1, 1, 1)
    if not pcall(t.SetGradient, t, orient, a, b) then t:Hide() end
    return t
  end
  shade(0, R, RIM_DEPTH, HEIGHT - R, "HORIZONTAL", dark, clear)
  shade(WIDTH - RIM_DEPTH, R, WIDTH, HEIGHT - R, "HORIZONTAL", clear, dark)
  shade(R, 0, WIDTH - R, RIM_DEPTH, "VERTICAL", clear, dark)
  shade(R, HEIGHT - RIM_DEPTH, WIDTH - R, HEIGHT, "VERTICAL", dark, clear)
  -- the corners: a square of hide and the two shades crossing it, all cut
  -- by one circle as wide as the corner is round, centred at its inner corner
  if dark then
    local partial = CreateColor(RIM[1], RIM[2], RIM[3], RIM_ALPHA * (1 - R / RIM_DEPTH))
    for _, c in ipairs({ { 0, 0 }, { WIDTH - R, 0 }, { 0, HEIGHT - R }, { WIDTH - R, HEIGHT - R } }) do
      local x0, y0 = c[1], c[2]
      local left, top = x0 == 0, y0 == 0
      local pieces = { hide(x0, y0, x0 + R, y0 + R) }
      -- the side band's shade over this corner: darkest at the outer edge
      pieces[2] = shade(x0, y0, x0 + R, y0 + R, "HORIZONTAL", left and dark or partial, left and partial or dark)
      -- and the top or bottom band's (VERTICAL runs bottom to top)
      pieces[3] = shade(x0, y0, x0 + R, y0 + R, "VERTICAL", top and partial or dark, top and dark or partial)
      if f.CreateMaskTexture then
        local m = f:CreateMaskTexture()
        m:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetSize(2 * R, 2 * R)
        m:SetPoint("CENTER", f, "TOPLEFT", left and R or (WIDTH - R), -(top and R or (HEIGHT - R)))
        for _, t in ipairs(pieces) do
          if t then t:AddMaskTexture(m) end
        end
      end
    end
  end
  -- The tooled gold line, 9 px in: Media/GoldLineH and V, a 1 px core
  -- softly blurred, its strength wavering along it, tiled at their own
  -- size (8 px across, the core 4.5 px in). Each side starts elsewhere in
  -- the tile so the four don't waver alike.
  local G, GLINE, GTILE = GOLD_INSET, 8, 256
  local off = G + 0.5 - 4.5
  local lenH, lenV = WIDTH - 2 * G, HEIGHT - 2 * G
  for _, sd in ipairs({
    { "H", G, off, 0.00 }, { "H", G, HEIGHT - off - GLINE, 0.41 },
    { "V", off, G, 0.17 }, { "V", WIDTH - off - GLINE, G, 0.73 },
  }) do
    local t = bookTex(tex(f, "BACKGROUND", 2))
    t:SetPoint("TOPLEFT", sd[2], -sd[3])
    if sd[1] == "H" then
      t:SetSize(lenH, GLINE)
      t:SetTexture(ns.TEX.goldLineH, "REPEAT", "CLAMP")
      t:SetTexCoord(sd[4], sd[4] + lenH / GTILE, 0, 1)
    else
      t:SetSize(GLINE, lenV)
      t:SetTexture(ns.TEX.goldLineV, "CLAMP", "REPEAT")
      t:SetTexCoord(0, 1, sd[4], sd[4] + lenV / GTILE)
    end
  end
end

-- The game's spellbook page, where the client has it: its right-hand page,
-- and a left-hand one when there is one (else the right one mirrored).
local BOOK_RIGHT = { "spellbook-Page-Right-C60" }
local BOOK_LEFT = { "spellbook-Page-Left-C60" }
-- The solid dark grey background the art has outside its decorated border
-- (measured on a copy of it, 810 x 682): the rows above the border's
-- highest ornament are cut off; the rest of it, round the ornaments and in
-- the corners, is hidden by a mask made from the same copy
-- (Media/SpellbookPageMask, and mirrored for the left page): 512 px
-- drawn over 1024 of the copy's, the art in its top left corner.
local ART_W, ART_H = 810, 682
local ART_CUT = { top = 36 / ART_H, bottom = 0, outer = 0 }
local ART_MASK_SPAN = 1024 -- copy px the 512 px mask covers
local MASK_FILE = { [false] = "SpellbookPageMask", [true] = "SpellbookPageMaskMirror" }
local function firstAtlas(names)
  for _, n in ipairs(names) do
    local info = ns.AtlasInfo and ns.AtlasInfo(n)
    if info then return info, n end
  end
end

-- Paints `p` (PAGE_W x PAGE_H) with a spellbook page: scaled evenly to the
-- page's height, the spine side cut off where the art is wider (its outer
-- edge, with the page's own rim, stays). Returns false without the art.
local function spellbookPage(p, left)
  local info, mirror
  if left then
    info = firstAtlas(BOOK_LEFT)
    if not info then info, mirror = firstAtlas(BOOK_RIGHT), true end
  else
    info = firstAtlas(BOOK_RIGHT)
  end
  if not (info and info.width and info.height and info.width > 0 and info.height > 0) then return false end
  local l, r = info.leftTexCoord or 0, info.rightTexCoord or 1
  local t, b = info.topTexCoord or 0, info.bottomTexCoord or 1
  local L0, R0, T0, B0 = l, r, t, b
  -- the solid background is cut off (a right-hand page's outer edge is
  -- its right, a left-hand one's its left)
  local du, dv = r - l, b - t
  t, b = t + dv * ART_CUT.top, b - dv * ART_CUT.bottom
  if left and not mirror then l = l + du * ART_CUT.outer else r = r - du * ART_CUT.outer end
  local artW = info.width * (1 - ART_CUT.outer)
  local artH = info.height * (1 - ART_CUT.top - ART_CUT.bottom)
  local s = PAGE_H / artH
  local drawnW = artW * s * SQUEEZE
  if drawnW >= PAGE_W - 1 then
    -- keep as much as fills PAGE_W squeezed by SQUEEZE (all of it, give or
    -- take a pixel), from the outer edge
    local cut = (r - l) * math.min(1, PAGE_W / drawnW)
    if left and not mirror then
      r = l + cut          -- a left page's outer edge is its left
    else
      l = r - cut          -- a right page's is its right
    end
  else
    -- narrower than the page: fit the width, keep the top
    s = PAGE_W / artW
    b = t + (b - t) * PAGE_H / (artH * s)
  end
  p:SetTexture(info.file or info.filename)
  if mirror then p:SetTexCoord(r, l, t, b) else p:SetTexCoord(l, r, t, b) end
  -- The mask, laid so its copy of the art lines up with what is drawn: k
  -- screen px per copy px; the page's left edge is copy column `col`
  -- (counted in the mirrored copy for the left page), its top copy row `row`.
  -- The game's own left-hand page is the right one's mirror image: it takes
  -- the mirrored mask too, when it is the same size.
  local f = p:GetParent()
  local fits = not left or mirror
  if not fits then
    local right = firstAtlas(BOOK_RIGHT)
    fits = right and right.width == info.width and right.height == info.height or false
  end
  if f and f.CreateMaskTexture and fits then
    local k = s * info.width / ART_W             -- up and down
    local kx = PAGE_W / ((r - l) / (R0 - L0) * ART_W) -- across (squeezed)
    local col = (mirror and (R0 - r) or (l - L0)) / (R0 - L0) * ART_W
    local row = (t - T0) / (B0 - T0) * ART_H
    local m = f:CreateMaskTexture()
    m:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Media\\" .. MASK_FILE[left and true or false],
      "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetSize(ART_MASK_SPAN * kx, ART_MASK_SPAN * k)
    m:SetPoint("TOPLEFT", p, "TOPLEFT", -col * kx, row * k)
    p:AddMaskTexture(m)
    p.mask = m
  end
  return true
end

-- One page: the spellbook's, or the parchment tile at its own size (texture
-- coordinates, so the right page can start elsewhere in the tile and not
-- repeat the left one), shaded where it curves into the spine and along its
-- other edges.
local SHADE = { 0.27, 0.15, 0.05 }
local function drawPage(f, left)
  local x = left and SIDE or (SIDE + PAGE_W)
  local p = bookTex(tex(f, "BORDER", 0))
  p:SetPoint("TOPLEFT", x, -TOP)
  p:SetSize(PAGE_W, PAGE_H)
  local book = spellbookPage(p, left)
  if not book then
    p:SetTexture(ns.TEX.parchment, "REPEAT", "REPEAT")
    local u, v = left and 0 or 0.37, left and 0 or 0.41
    p:SetTexCoord(u, u + PAGE_W / TILE, v, v + PAGE_H / TILE)
  end
  W.spellbookArt = book and true or false
  -- A band `w` px wide along one side of the page, darkest at that side.
  local function band(side, w, alpha, sub)
    local other = side == "LEFT" and "RIGHT" or "LEFT"
    -- HORIZONTAL gradients run from the left (first colour) to the right
    local from, to = alpha, 0
    if side == "RIGHT" then from, to = 0, alpha end
    bookTex(fade(f, "BORDER", sub, "HORIZONTAL", from, to, SHADE, {
      { "TOP" .. side, p, "TOP" .. side, 0, 0 },
      { "BOTTOM" .. other, p, "BOTTOM" .. side, side == "LEFT" and w or -w, 0 },
    }))
  end
  local spine = left and "RIGHT" or "LEFT"
  local outer = left and "LEFT" or "RIGHT"
  -- into the spine: a wide soft curve and a narrow deep fold
  if not book then
    band(spine, 90, 0.30, 3)
    band(spine, 22, 0.32, 3)
  end
  -- The spellbook's page has its own rim and shading; the tile gets the
  -- outer edge, the top and bottom, and the leaves under it drawn here.
  if book then return p end
  band(outer, 40, 0.20, 2)
  band(outer, 10, 0.25, 2)
  bookTex(fade(f, "BORDER", 2, "VERTICAL", 0, 0.16, SHADE, { { "TOPLEFT", p, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", p, "TOPRIGHT", 0, -26 } }))
  bookTex(fade(f, "BORDER", 2, "VERTICAL", 0.16, 0, SHADE, { { "TOPLEFT", p, "BOTTOMLEFT", 0, 26 }, { "BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0 } }))
  -- the edges of the leaves under it, on the outer side
  W.pageEdges = W.pageEdges or {}
  for k = 1, 3 do
    local e = bookTex(tex(f, "BORDER", 4))
    e:SetWidth(1)
    e:SetPoint("TOP" .. outer, p, "TOP" .. outer, (left and 1 or -1) * 2 * k, -k)
    e:SetPoint("BOTTOM" .. outer, p, "BOTTOM" .. outer, (left and 1 or -1) * 2 * k, k)
    e:SetColorTexture(0.59, 0.45, 0.24, 0.35)
    W.pageEdges[#W.pageEdges + 1] = e
  end
  return p
end

-- The cover's corners: the bronze filigree of the game's Collections window
-- (Appearances), scaled evenly and flipped for each corner, flush with the
-- window's corners; where the
-- client hasn't got it, our brass guard (one 64 px texture drawn at 48, flipped).
local FILIGREE = "collections-background-corner"
local FILIGREE_AT = "TOPLEFT"     -- the corner the art is drawn for (seen in game)
local FILIGREE_INSET = 0          -- flush with the window's edges
local FILIGREE_SIZE = 40          -- its longer side
local CORNER = 48
local function drawCorners(holder)
  local info = ns.AtlasInfo and ns.AtlasInfo(FILIGREE)
  if info and not (info.width and info.width > 0 and info.height and info.height > 0) then info = nil end
  W.filigree = info and true or false
  for _, c in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
    local t = bookTex(tex(holder, "OVERLAY", 5))
    -- flip across whichever axes this corner differs from the art's own
    local flipH = (c:find("LEFT") ~= nil) ~= (FILIGREE_AT:find("LEFT") ~= nil)
    local flipV = (c:find("TOP") ~= nil) ~= (FILIGREE_AT:find("TOP") ~= nil)
    if info then
      local l, r = info.leftTexCoord or 0, info.rightTexCoord or 1
      local tp, b = info.topTexCoord or 0, info.bottomTexCoord or 1
      if flipH then l, r = r, l end
      if flipV then tp, b = b, tp end
      t:SetTexture(info.file or info.filename)
      t:SetTexCoord(l, r, tp, b)
      local k = FILIGREE_SIZE / math.max(info.width, info.height)
      t:SetSize(info.width * k, info.height * k)
      local x = c:find("LEFT") and FILIGREE_INSET or -FILIGREE_INSET
      local y = c:find("TOP") and -FILIGREE_INSET or FILIGREE_INSET
      t:SetPoint(c, x, y)
    else
      -- the brass guard's own art is the top-left corner
      local gl, gr = 0, 1
      local gt, gb = 0, 1
      if c:find("RIGHT") then gl, gr = 1, 0 end
      if c:find("BOTTOM") then gt, gb = 1, 0 end
      t:SetTexture(ns.TEX.corner)
      t:SetTexCoord(gl, gr, gt, gb)
      t:SetSize(CORNER, CORNER)
      t:SetPoint(c)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Ribbon tabs

local function newRibbon(f, key, text, icon)
  local b = CreateFrame("Button", nil, f)
  b.key = key
  b.w = RIBBON_MIN
  local tint = RIBBON_TINT[key] or DEFAULT_TINT
  b.silk = tex(b, "ARTWORK", 0)
  b.silk:SetAllPoints()
  b.silk:SetTexture(ns.TEX.ribbon)
  b.trim = tex(b, "ARTWORK", 1)
  b.trim:SetAllPoints()
  b.trim:SetTexture(ns.TEX.ribbonTrim)
  -- where it slips out from under the cover
  b.tuck = tex(b, "ARTWORK", 2)
  b.tuck:SetPoint("TOPLEFT")
  b.tuck:SetPoint("TOPRIGHT")
  b.tuck:SetHeight(3)
  b.tuck:SetColorTexture(0, 0, 0, 0.35)
  -- Simple UI tab background (game tooltip panel style, toggled in place of silk)
  local simple = ns.TooltipPanel(b)
  simple:SetAllPoints()
  simple:SetFrameLevel(b:GetFrameLevel())
  simple:EnableMouse(false)
  simple:Hide()
  b.simple = simple
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  if ns.ScaleFont and ns.TextScale then ns.ScaleFont(b.label, GameFontNormalSmall, ns.TextScale()) end
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.label:SetJustifyH("CENTER")
  b.label:SetWordWrap(false)
  b.label:SetText(text)
  b.label:SetShadowColor(0, 0, 0, 0.8)
  b.label:SetShadowOffset(1, -1)
  b.icon = tex(b, "OVERLAY", 1)
  b.icon:SetSize(RIBBON_ICON, RIBBON_ICON)
  b.icon:SetTexture(icon or (I .. "INV_Misc_QuestionMark"))
  b.icon:SetTexCoord(5 / 64, 59 / 64, 5 / 64, 59 / 64) -- the picture, not its border
  -- The width the icon and the whole name need.
  function b:FullWidth()
    return math.max(RIBBON_MIN, math.ceil(RIBBON_ICON + 3 + (self.label:GetStringWidth() or 0) + 2 * RIBBON_PAD))
  end
  -- full: icon and name; fixedW normalizes ribbon widths so every tab keeps the same art proportions.
  function b:Fit(full, fixedW)
    self.full = full and true or false
    if self.full then
      self.w = fixedW or self:FullWidth()
      local sc = ns.TextScale and ns.TextScale() or 1
      if ns.ScaleFont then ns.ScaleFont(self.label, GameFontNormalSmall, sc) end
      local maxTextW = self.w - RIBBON_ICON - 3 - 2 * RIBBON_PAD
      local tw = self.label:GetStringWidth() or 0
      if tw > maxTextW and maxTextW > 12 and self.label.SetFont and GameFontNormalSmall and GameFontNormalSmall.GetFont then
        local bf, bs, bfl = GameFontNormalSmall:GetFont()
        if bf and bs then
          local fitPt = math.max(7, math.floor(bs * sc * (maxTextW / tw) * 0.96))
          self.label:SetFont(bf, fitPt, bfl or "")
        end
      end
    else
      self.w = RIBBON_ICON_ONLY
    end
    self:SetWidth(self.w)
    self:Paint()
  end

  local hover = false
  function b:Paint()
    local isSimple = W:SimpleUI()
    local len = isSimple and 28 or (self.lit and RIBBON_LEN_ON or RIBBON_LEN)
    local sc = self.w / 128                -- the silk's drawn scale
    local notch = isSimple and 0 or (22 * sc) -- the V cut at the ribbon's end
    self:SetHeight(len)
    self.silk:SetShown(not isSimple)
    self.trim:SetShown(not isSimple)
    self.tuck:SetShown(not isSimple)
    self.simple:SetShown(isSimple)
    if isSimple then
      if self.lit then
        self.simple:SetBackdropColor(0.14, 0.14, 0.24, 0.98)
        self.simple:SetBackdropBorderColor(1.00, 0.82, 0.00, 1.00)
      elseif hover then
        self.simple:SetBackdropColor(0.09, 0.09, 0.18, 0.96)
        self.simple:SetBackdropBorderColor(0.90, 0.90, 0.90, 1.00)
      else
        self.simple:SetBackdropColor(0.04, 0.04, 0.11, 0.92)
        self.simple:SetBackdropBorderColor(0.55, 0.55, 0.55, 0.90)
      end
    else
      -- the lower `len` px of the silk and trim at their drawn scale
      local v0 = math.max(0, 1 - len / sc / 256)
      self.silk:SetTexCoord(0, 1, v0, 1)
      self.trim:SetTexCoord(0, 1, v0, 1)
      local k = (self.lit and 1.12 or 0.86) * (hover and 1.12 or 1)
      local cr, cg, cb = math.min(1, tint[1] * k), math.min(1, tint[2] * k), math.min(1, tint[3] * k)
      self.silk:SetVertexColor(cr, cg, cb)
      local tk = math.min(1, (self.lit and 1.00 or 0.88) * (hover and 1.08 or 1))
      self.trim:SetVertexColor(tk, tk, tk)
    end
    -- icon and name sit centred in the cloth above the beveled V-notch hem
    local y = isSimple and (-len / 2) or (-(len - notch - 5) / 2)
    self.icon:ClearAllPoints()
    self.label:ClearAllPoints()
    if self.full then
      local tw = math.min(self.w - RIBBON_ICON - 3 - 2 * RIBBON_PAD, math.ceil(self.label:GetStringWidth() or 0))
      local pad = math.max(RIBBON_PAD, math.floor((self.w - (RIBBON_ICON + 3 + tw)) / 2))
      self.icon:SetPoint("LEFT", self, "TOPLEFT", pad, y)
      self.label:SetPoint("LEFT", self.icon, "RIGHT", 3, 0)
      self.label:SetPoint("RIGHT", self, "TOPRIGHT", -pad, y)
      self.label:Show()
    else
      self.icon:SetPoint("CENTER", self, "TOP", 0, y)
      self.label:Hide()
    end
    self.icon:SetVertexColor(self.lit and 1 or 0.85, self.lit and 1 or 0.85, self.lit and 1 or 0.85)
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
  end)
  b:SetScript("OnLeave", function(self)
    hover = false
    self:Paint()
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

-- Within Options > Scale's range, and never so big the book leaves the screen.
local function clampScale(s)
  local top = MAX_SCALE
  if UIParent and UIParent.GetWidth then
    local w, h = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
    if w > 0 and h > 0 then top = math.min(top, 0.98 * w / WIDTH, 0.98 * h / HEIGHT) end
  end
  return math.max(math.min(MIN_SCALE, top), math.min(top, s))
end

-- f: the book (what scales); holder: the frame the grip is drawn on.
function W:AddScaleGrip(f, holder)
  local g = CreateFrame("Button", nil, holder or f)
  g:SetSize(16, 16)
  -- in the very corner, over the corner piece and the page
  g:SetPoint("BOTTOMRIGHT", -2, 2)
  g:SetFrameLevel((holder or f):GetFrameLevel() + 20)
  g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  -- the scale, shown while the grip is hovered or dragged (it sits over the page)
  local pct = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pct:SetPoint("BOTTOMRIGHT", g, "TOPLEFT", 0, 2)
  pct:SetShadowColor(0, 0, 0, 1)
  pct:SetShadowOffset(1, -1)
  pct:Hide()
  self.scaleText = pct
  local dragging, hovered = false, false
  local function showPct() pct:SetShown(dragging or hovered) end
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
    dragging = true
    showPct()
  end)
  g:SetScript("OnMouseUp", function()
    if not g:GetScript("OnUpdate") then return end
    g:SetScript("OnUpdate", nil)
    dragging = false
    showPct()
    local s = f:GetScale()
    if ns.db then
      ns.db.scale = math.floor(s * 100 + 0.5) / 100
      ns.db.pos = { "TOPLEFT", "BOTTOMLEFT", L / s, T / s }
    end
    if ns.Options and ns.Options.built and ns.Options.Refresh then ns.Options:Refresh() end
  end)
  g:SetScript("OnEnter", function(b)
    hovered = true
    showPct()
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.T("Drag to scale the book"))
    GameTooltip:AddLine(ns.T("It keeps its shape; Options > Reset size and position restores it."), 0.64, 0.60, 0.52, true)
    GameTooltip:Show()
  end)
  g:SetScript("OnLeave", function()
    hovered = false
    showPct()
    ns.HideTooltip()
  end)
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

  self.bookArt = {}
  -- Simple UI background: the game's own tooltip panel over the same book
  -- dimensions, with a subtle divider between the two panes.
  local simpleBg = ns.TooltipPanel(f)
  simpleBg:SetAllPoints()
  simpleBg:SetFrameLevel(f:GetFrameLevel())
  simpleBg:EnableMouse(false)
  local sdiv = simpleBg:CreateTexture(nil, "ARTWORK")
  sdiv:SetWidth(1)
  sdiv:SetPoint("TOP", simpleBg, "TOPLEFT", SIDE + PAGE_W, -TOP - 40)
  sdiv:SetPoint("BOTTOM", simpleBg, "BOTTOMLEFT", SIDE + PAGE_W, BOTTOM)
  sdiv:SetColorTexture(0.55, 0.55, 0.65, 0.45)
  simpleBg.div = sdiv
  simpleBg:Hide()
  self.simpleBg = simpleBg

  drawCover(f)
  self.pages = { drawPage(f, true), drawPage(f, false) }
  -- the spine: the fold line where the pages meet
  local spine = tex(f, "BORDER", 6)
  spine:SetWidth(2)
  spine:SetPoint("TOP", f, "TOPLEFT", SIDE + PAGE_W, -TOP)
  spine:SetPoint("BOTTOM", f, "BOTTOMLEFT", SIDE + PAGE_W, BOTTOM)
  spine:SetColorTexture(0.24, 0.13, 0.05, 0.9)
  spine:SetShown(not W.spellbookArt) -- the spellbook's pages have their own
  self.spine = spine
  self:ApplyPageBrightness()

  -- Things over the pages and ribbons: corner guards, title, close, grip.
  local top = CreateFrame("Frame", nil, f)
  top:SetAllPoints()
  top:SetFrameLevel(f:GetFrameLevel() + 30)
  drawCorners(top)

  -- The title band above the book: title on the left, Search everything
  -- centred, inspect hint on the right.
  local TITLE_TEX = "Interface\\AddOns\\Archivum\\Media\\Title.tga"
  local title = top:CreateTexture(nil, "OVERLAY")
  title:SetSize(112, 28)
  -- at the band's left, aligned with the left page margin (clear of the corner piece)
  title:SetPoint("LEFT", top, "TOPLEFT", SIDE + OUTER, -BAND_MID)
  title:SetTexture(TITLE_TEX)
  title:SetVertexColor(0.95, 0.85, 0.56)
  local glow = top:CreateTexture(nil, "ARTWORK", nil, -1)
  glow:SetPoint("CENTER", title, "CENTER", 0, 0)
  glow:SetSize(146, 36)
  glow:SetTexture("Interface\\AddOns\\Archivum\\Media\\TitleGlow.tga")
  glow:SetBlendMode("ADD")
  glow:SetVertexColor(1.0, 0.86, 0.45, 0.50)
  if glow.CreateAnimationGroup then
    local ag = glow:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(0.32)
    a1:SetToAlpha(0.68)
    a1:SetDuration(2.4)
    a1:SetSmoothing("IN_OUT")
    ag:Play()
  end
  local sweepBox = CreateFrame("Frame", nil, top)
  sweepBox:SetAllPoints(title)
  if sweepBox.SetClipsChildren then sweepBox:SetClipsChildren(true) end
  local sweep = sweepBox:CreateTexture(nil, "OVERLAY", nil, 1)
  sweep:SetPoint("CENTER", sweepBox, "LEFT", -24, 0)
  sweep:SetSize(22, 68)
  sweep:SetTexture("Interface\\Cooldown\\star4")
  sweep:SetBlendMode("ADD")
  sweep:SetVertexColor(1.0, 0.84, 0.42, 0.22)
  if sweep.SetRotation then sweep:SetRotation(-math.rad(45)) end
  if sweepBox.CreateMaskTexture and sweep.AddMaskTexture then
    local mask = sweepBox:CreateMaskTexture()
    mask:SetAllPoints(title)
    mask:SetTexture(TITLE_TEX, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    sweep:AddMaskTexture(mask)
  end
  if sweep.CreateAnimationGroup then
    local sg = sweep:CreateAnimationGroup()
    sg:SetLooping("NONE")
    local mv = sg:CreateAnimation("Translation")
    mv:SetOffset(160, 0)
    mv:SetDuration(4.8)
    mv:SetSmoothing("IN_OUT")
    local waitPending = false
    sg:SetScript("OnFinished", function()
      if waitPending then return end
      waitPending = true
      C_Timer.After(2 + math.random() * 3, function()
        waitPending = false
        if sweepBox:IsVisible() then sg:Play() end
      end)
    end)
    sweepBox:SetScript("OnShow", function()
      if not sg:IsPlaying() and not waitPending then sg:Play() end
    end)
    sg:Play()
  end
  local close = ns.TryTemplate("Button", nil, top, "UIPanelCloseButton")
    or ns.FlatButton(top, "X", 26, 24, function() f:Hide() end)
  close:SetPoint("TOPRIGHT", top, "TOPRIGHT", -4, -4)
  close:SetScript("OnClick", function() f:Hide() end)
  f.CloseButton = close
  -- 0.16: Search everything in the title band.
  if ns.TopSearch then ns.TopSearch:Attach(top, SEARCH_X, -(BAND_MID - SEARCH_H / 2), SEARCH_W, SEARCH_H) end

  -- The title band's other lines: the status between the title and the
  -- search box, the inspect hint right-aligned between the search box and close.
  local box = ns.TopSearch and ns.TopSearch.box
  self.statusText = top:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.statusText:SetPoint("LEFT", title, "RIGHT", 16, 0)
  self.statusText:SetJustifyH("LEFT")
  self.statusText:SetWordWrap(false)
  self.hintText = top:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.hintText:SetJustifyH("RIGHT")
  self.hintText:SetWordWrap(false)
  if box then
    self.statusText:SetPoint("RIGHT", box, "LEFT", -12, 0)
    self.hintText:SetPoint("LEFT", box, "RIGHT", 12, 0)
  else
    self.statusText:SetPoint("RIGHT", top, "TOPLEFT", SEARCH_X - 12, -BAND_MID)
    self.hintText:SetPoint("LEFT", top, "TOPLEFT", SEARCH_X + SEARCH_W + 12, -BAND_MID)
  end
  self.hintText:SetPoint("RIGHT", top, "TOPRIGHT", -42, -BAND_MID)
  self:RefreshHint()
  self:AddScaleGrip(f, top)
  self:ShowScale()

  -- Ribbons hang from under the cover over the top of the pages, left to
  -- right; Options on its own at the right end. Each tab's content fills
  -- both pages below them.
  local ribbons = CreateFrame("Frame", nil, f)
  ribbons:SetAllPoints()
  ribbons:SetFrameLevel(f:GetFrameLevel() + 20)
  local tabs = {}
  for i, key in ipairs(self.order) do
    local tab = self.tabs[key]
    local text = ns.T(tab.label)
    local icon = tab.icon or TAB_ICON[key]
    local btn = newRibbon(ribbons, key, text, icon)
    btn.right = RIGHT_TABS[key] and true or false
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
  self:LayoutRibbons()
  if ns.OnTextScale then
    ns.OnTextScale(function(_, sc)
      for _, b in ipairs(f.Tabs or {}) do
        if b.label and ns.ScaleFont then ns.ScaleFont(b.label, GameFontNormalSmall, sc) end
      end
      W:LayoutRibbons()
    end)
  end
  self:ApplySimpleUI()
end

function W:SimpleUI()
  return ns.db and ns.db.simpleUI == true or false
end

function W:SimpleBgOpacity()
  local v = ns.db and tonumber(ns.db.simpleBgOpacity) or DEFAULT_OPACITY
  return math.max(MIN_OPACITY, math.min(MAX_OPACITY, v))
end

function W:ApplySimpleOpacity()
  if not self.simpleBg then return end
  local a = self:SimpleBgOpacity()
  self.simpleBg:SetBackdropColor(0.04, 0.04, 0.11, a)
  if self.simpleBg.div then
    self.simpleBg.div:SetColorTexture(0.55, 0.55, 0.65, 0.45 * a)
  end
end

function W:ApplySimpleUI()
  local simple = self:SimpleUI()
  if self.simpleBg then
    self:ApplySimpleOpacity()
    self.simpleBg:SetShown(simple)
  end
  for _, t in ipairs(self.bookArt or {}) do
    t:SetShown(not simple)
  end
  if self.spine then
    self.spine:SetShown((not simple) and (not self.spellbookArt))
  end
  if self.frame and self.frame.Tabs then
    for _, b in ipairs(self.frame.Tabs) do b:Paint() end
  end
  if ns.ApplyPageTheme then ns.ApplyPageTheme() end
end

function W:PageBrightness()
  local v = ns.db and tonumber(ns.db.pageBrightness) or DEFAULT_BRIGHTNESS
  return math.max(MIN_BRIGHTNESS, math.min(MAX_BRIGHTNESS, v))
end

function W:ApplyPageBrightness()
  local b = self:PageBrightness()
  for _, p in ipairs(self.pages or {}) do
    p:SetVertexColor(b, b, b, 1)
  end
  for _, e in ipairs(self.pageEdges or {}) do
    e:SetColorTexture(0.59 * b, 0.45 * b, 0.24 * b, 0.35)
  end
  if self.spine then
    self.spine:SetColorTexture(0.24 * b, 0.13 * b, 0.05 * b, 0.9)
  end
  if ns.ApplyPageTheme then ns.ApplyPageTheme() end
end

-- Scale, page brightness, Escape-to-close (the Options tab); the position lock is checked on drag.
function W:ApplySettings()
  local f = self.frame
  if not f or not ns.db then return end
  f:SetScale(clampScale(ns.db.scale or 1))
  self:ShowScale()
  self:ApplyPageBrightness()
  self:ApplySimpleUI()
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

-- Ribbons: the left ones in a row, Options on its own at the right end.
-- Each shows its icon and name where they all
-- fit; where they don't (a long language), only the open tab's name shows.
function W:LayoutRibbons()
  local f = self.frame
  if not (f and f.Tabs and #f.Tabs > 0) then return end
  local x0, x1 = CORNER + 2, WIDTH - CORNER - 2
  local sc = ns.TextScale and ns.TextScale() or 1
  local left, right, maxW = {}, {}, 0
  for _, b in ipairs(f.Tabs) do
    if ns.ScaleFont then ns.ScaleFont(b.label, GameFontNormalSmall, sc) end
    maxW = math.max(maxW, b:FullWidth())
    if b.right then right[#right + 1] = b else left[#left + 1] = b end
  end
  local maxPerTab = math.floor((x1 - x0 - (#f.Tabs - 1) * RIBBON_GAP) / #f.Tabs)
  local uniformW = math.max(RIBBON_MIN, math.min(maxW, maxPerTab))
  local roomy = uniformW * #f.Tabs + (#f.Tabs - 1) * RIBBON_GAP <= x1 - x0
  local x = x0
  for _, b in ipairs(left) do
    b:Fit(roomy or b.lit, uniformW)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -TOP - RIBBON_DROP)
    x = x + b.w + RIBBON_GAP
  end
  x = x1
  for k = #right, 1, -1 do
    local b = right[k]
    b:Fit(roomy or b.lit, uniformW)
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", f, "TOPLEFT", x, -TOP - RIBBON_DROP)
    x = x - b.w - RIBBON_GAP
  end
  self.ribbonsRoomy = roomy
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
  if not self.ribbonsRoomy then self:LayoutRibbons() end
  local tab = self.tabs[key]
  if not tab.api then
    tab.api = tab.build(tab.content) or {}
    -- 0.16.1: what was written for the old dark list panes, in ink on the page.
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
