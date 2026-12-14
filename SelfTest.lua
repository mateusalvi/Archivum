local ADDON, ns = ...

-- /archivum selftest: tries every client call the addon relies on and says what
-- works on this client, in a box the player can copy and send back.
--
--   PASS  works
--   WARN  missing or empty, but the addon has a fallback (or it depends on
--         what this character has seen or learned)
--   FAIL  missing or broken, and a feature will not work
--   INFO  facts about the client
--
-- The quick checks run at once; the item-data, link and model checks wait
-- for the client (a few seconds at most) and then the report opens.

local T = {}
ns.SelfTest = T

-- Classic ids that should exist on Forever. Each is checked against
-- ForeverDB first; a missing one is swapped for one picked from ForeverDB.
local SAMPLE = {
  npc = 448,              -- Hogger
  quest = 783,            -- A Threat Within
  spell = 2387,           -- Linen Cloak (Tailoring)
  object = 1731,          -- Copper Vein
  weapon = 25,            -- Worn Shortsword
  chest = 6096,           -- Apprentice's Shirt
  mounts = { 2414, 5656, 2411 }, -- horse bridles
  pets = { 8485, 4401 },  -- Cat Carrier, Mechanical Squirrel Box
}
local WAIT = 4      -- seconds a model gets to load
local TIMEOUT = 12  -- seconds before the report opens regardless (the search index can take a few)

local WEAPON = { [13] = true, [15] = true, [17] = true, [21] = true, [22] = true, [26] = true }
local CHEST = { [4] = true, [5] = true, [20] = true }

-- ---------------------------------------------------------------------------
-- report

-- The report is a list of sections; cur is the one lines go to. Checks that
-- answer later (item data, models, search) are wrapped with keep() so their
-- lines land in the section that started them, not at the end.
local sections, cur, counts

local function add(status, name, detail)
  if status ~= "INFO" then counts[status] = (counts[status] or 0) + 1 end
  cur[#cur + 1] = "[" .. status .. "] " .. name .. (detail and detail ~= "" and ("  -  " .. detail) or "")
end

local function section(title)
  cur = { "", "== " .. title .. " ==" }
  sections[#sections + 1] = cur
end

local function keep(fn)
  local mine = cur
  return function(...)
    local saved = cur
    cur = mine
    local ok, err = pcall(fn, ...)
    cur = saved
    if not ok then
      local s = saved
      cur = mine
      add("FAIL", "selftest check crashed", tostring(err))
      cur = s
    end
  end
end

-- "C_Item.GetItemInfo" -> the value, or nil.
local function lookup(path)
  local v = _G
  for part in path:gmatch("[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

-- One API name: PASS when present; FAIL when required, else WARN.
local function api(path, required, why)
  local present = type(lookup(path)) == "function"
  add(present and "PASS" or (required and "FAIL" or "WARN"), path, present and "present" or ("missing" .. (why and (", " .. why) or "")))
  return present
end

-- First of several names that exists.
local function anyApi(label, paths, required, why)
  for _, p in ipairs(paths) do
    if type(lookup(p)) == "function" then
      add("PASS", label, p)
      return true
    end
  end
  add(required and "FAIL" or "WARN", label, "none of " .. table.concat(paths, ", ") .. (why and (", " .. why) or ""))
  return false
end

local function method(obj, name, label, required)
  local present = obj and type(obj[name]) == "function"
  add(present and "PASS" or (required and "FAIL" or "WARN"), label .. ":" .. name, present and "present" or "missing")
  return present
end

local function str(v)
  if v == nil then return "nil" end
  if issecretvalue and issecretvalue(v) then return "<secret>" end
  return tostring(v)
end

-- Printable link: |c..|H..|h[Name]|h|r -> "[Name] (item:25...)".
local function showLink(link)
  if type(link) ~= "string" then return str(link) end
  local target, text = link:match("|H(.-)|h(.-)|h")
  if not target then return link end
  return text .. " (" .. target:sub(1, 40) .. ")"
end

-- ---------------------------------------------------------------------------
-- samples

local function itemOk(id)
  return id and ns.Data:Item(id) ~= nil
end

local function pickItem(slots)
  local t = ns.Data:Table("item")
  if not t then return nil end
  local n = 0
  for k in pairs(t) do
    local id = tonumber(k)
    local it = id and ns.Data:Item(id)
    if it and slots[it.inventoryType] and (it.quality or 0) >= 1 then return id end
    n = n + 1
    if n > 6000 then break end
  end
end

-- ---------------------------------------------------------------------------
-- async bookkeeping

local pending, finished, holder

local function finish()
  if finished then return end
  finished = true
  if holder then holder:Hide() end
  local head = string.format("Archivum selftest: %d pass, %d warn, %d fail",
    counts.PASS or 0, counts.WARN or 0, counts.FAIL or 0)
  local lines = { head }
  local problems = {}
  for _, sec in ipairs(sections) do
    for _, l in ipairs(sec) do
      if l:find("^%[FAIL%]") or l:find("^%[WARN%]") then
        problems[#problems + 1] = l .. "  (" .. (sec[2] or ""):gsub("^== ", ""):gsub(" ==$", "") .. ")"
      end
    end
  end
  if #problems > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "== To look at =="
    for _, l in ipairs(problems) do lines[#lines + 1] = l end
  end
  for _, sec in ipairs(sections) do
    for _, l in ipairs(sec) do lines[#lines + 1] = l end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "End of report."
  ns:Print(head .. ". The full report is in the box.")
  ns.Data:ShowCopyBox(table.concat(lines, "\n"))
  T.running = false
end

local function startTask()
  pending = pending + 1
  local done = false
  return function()
    if done then return end
    done = true
    pending = pending - 1
    if pending == 0 then finish() end
  end
end

-- An invisible frame for model checks. It is shown at alpha 0 on purpose:
-- the preview panel loads models the same way before it reveals itself.
local function getHolder()
  if not holder then
    holder = CreateFrame("Frame", nil, UIParent)
    holder:SetSize(128, 128)
    holder:SetPoint("BOTTOMLEFT", 0, 0)
    holder:EnableMouse(false)
  end
  holder:SetAlpha(0)
  holder:Show()
  return holder
end

-- label, frame type, setup(model) -> PASS once GetModelFileID reports a model.
-- opts.retry(model) is called again while waiting; opts.soft makes a
-- failure a WARN with opts.why; opts.after(model) runs once it loaded.
local function probeModel(label, frameType, setup, opts)
  opts = opts or {}
  local done = startTask()
  local ok, m = pcall(CreateFrame, frameType, nil, getHolder())
  if not ok or not m then
    add("FAIL", label, "cannot create a " .. frameType)
    return done()
  end
  m:SetAllPoints()
  m:EnableMouse(false)
  m:Show()
  local loadedEvent = false
  pcall(m.SetScript, m, "OnModelLoaded", function() loadedEvent = true end)
  local okSet, err = pcall(setup, m)
  if not okSet then
    add("FAIL", label, "call failed: " .. str(err))
    m:Hide()
    return done()
  end
  local t, nextRetry = 0, 0.8
  local wrapped
  local function check()
    if finished then return end
    local okF, fid = pcall(m.GetModelFileID, m)
    local has = okF and type(fid) == "number" and fid > 0
    if has or (loadedEvent and not (okF and fid == nil)) then
      add("PASS", label, string.format("model loaded in %.1fs%s%s", t, has and (" (file " .. fid .. ")") or "",
        loadedEvent and ", OnModelLoaded fired" or ""))
      if opts.after then pcall(opts.after, m) end
      m:Hide()
      return done()
    end
    t = t + 0.2
    if opts.retry and t >= nextRetry then
      nextRetry = nextRetry + 1.2
      pcall(opts.retry, m)
    end
    if t > WAIT then
      add(opts.soft and "WARN" or "FAIL", label, "no model after " .. WAIT .. "s"
        .. (okF and "" or " (GetModelFileID missing)") .. (opts.why and (": " .. opts.why) or ""))
      m:Hide()
      return done()
    end
    C_Timer.After(0.2, wrapped)
  end
  wrapped = keep(check)
  C_Timer.After(0.05, wrapped)
end

-- fn() once the client has the item (or after a wait).
local function whenItemLoaded(id, fn)
  fn = keep(fn)
  local done = startTask()
  local called = false
  local function go(loaded)
    if called then return end
    called = true
    if not finished then pcall(fn, loaded) end
    done()
  end
  if Item and Item.CreateFromItemID then
    local ok, it = pcall(Item.CreateFromItemID, Item, id)
    if ok and it and it.ContinueOnItemLoad and not (it.IsItemEmpty and it:IsItemEmpty()) then
      pcall(it.ContinueOnItemLoad, it, function() go(true) end)
    end
  elseif C_Item and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
  C_Timer.After(3, function() go(false) end)
end

-- ---------------------------------------------------------------------------
-- checks

local function clientInfo()
  section("Client")
  local okB, version, build, date, toc = pcall(GetBuildInfo)
  if okB then add("INFO", "Game", str(version) .. " build " .. str(build) .. " (" .. str(date) .. "), interface " .. str(toc)) end
  local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local v = meta and select(2, pcall(meta, ADDON, "Version"))
  add("INFO", "Archivum", str(v))
  add("INFO", "Locale", GetLocale and str(GetLocale()) or "?")
  add("INFO", "ForeverDB", ns.Data:Status())
  add("INFO", "Questie database", ns.Questie:Available() and "connected" or "not detected")
  add("INFO", "Secret values (Midnight)", issecretvalue and "issecretvalue present" or "not on this client")
  local db = ns.Data:Table("item")
  add(db and "PASS" or "FAIL", "ForeverDB item table", db and "loaded" or "not loaded: most checks below use fallbacks")
end

local function chatChecks(s)
  section("Chat links")
  anyApi("Insert a link in the chat box", { "ChatFrameUtil.InsertLink", "ChatEdit_InsertLink" }, true)
  anyApi("Open a chat box", { "ChatFrameUtil.OpenChat", "ChatFrame_OpenChat" }, false, "Link in Chat cannot open one")
  anyApi("Find the open chat box", { "ChatFrameUtil.GetActiveWindow", "ChatEdit_GetActiveWindow" }, true,
    "Shift-click linking stays off")
  api("IsModifiedClick", false, "plain Shift is used")
  local st = ns.Links.status or {}
  add(st.filters > 0 and "PASS" or "FAIL", "Chat filters for [Archivum: ...] text",
    st.filters .. " of " .. str(st.events) .. " chat events")
  add((st.setItemRefEvent or st.setItemRefHook) and "PASS" or "FAIL", "Clicking an Archivum link",
    "SetItemRef event " .. (st.setItemRefEvent and "yes" or "no") .. ", SetItemRef hook " .. (st.setItemRefHook and "yes" or "no"))

  -- Round trip: the text another player sends, as our filter rewrites it.
  local token = ns.Links.Token("npc", s.npc)
  local okF, _, out = pcall(ns.Links.filter, nil, "CHAT_MSG_SAY", "kill " .. token .. " first")
  local target = okF and type(out) == "string" and out:match("|H(.-)|h")
  local kind, id = ns.Links.ParseLink(target)
  add((kind == "npc" and id == s.npc) and "PASS" or "FAIL", "Archivum text -> clickable link",
    token .. " -> " .. (target or "unchanged"))

  local quest = startTask()
  ns.Links.Make("quest", s.quest, keep(function(link)
    local native = (C_QuestLog and C_QuestLog.GetQuestLink) or GetQuestLink
    local okN, nl = false, nil
    if native then okN, nl = pcall(native, s.quest) end
    local fromGame = okN and type(nl) == "string" and nl ~= ""
    add(type(link) == "string" and link:find("|Hquest:", 1, true) and "PASS" or "FAIL", "Quest link " .. s.quest,
      showLink(link) .. (fromGame and ", from the game" or ", built by Archivum (the game gave none)"))
    quest()
  end))
  local spell = startTask()
  ns.Links.Make("spell", s.spell, keep(function(link)
    add(type(link) == "string" and link:find("|Hspell:", 1, true) and "PASS" or "FAIL", "Recipe link " .. s.spell, showLink(link))
    spell()
  end))
  local item = startTask()
  ns.Links.Make("item", s.weapon, keep(function(link)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local okG, _, gl = false, nil, nil
    if get then okG, _, gl = pcall(get, s.weapon) end
    local fromGame = okG and type(gl) == "string"
    add(type(link) == "string" and link:find("|Hitem:", 1, true) and (fromGame and "PASS" or "WARN") or "FAIL",
      "Item link " .. s.weapon, showLink(link) .. (fromGame and ", from the game" or ", built by Archivum (item not cached)"))
    item()
  end))
  add("INFO", "NPC / object text", ns.Links.Token("npc", s.npc) .. "  " .. ns.Links.Token("object", s.object))
end

local function templateChecks()
  section("Window art and Inspector page tabs")
  if not T.templates then
    T.templates = {}
    local h = getHolder()
    local tab = ns.TryTemplate("Button", "ArchivumSelfTestTab", h, "PanelTopTabButtonTemplate")
    T.templates.topTab = tab ~= nil
    if tab then
      tab:SetText("Sources (6)")
      T.templates.tabResize = PanelTemplates_TabResize and pcall(PanelTemplates_TabResize, tab, 0) or false
      tab:Hide()
    end
    local pf = ns.TryTemplate("Frame", "ArchivumSelfTestFrame", h, "PortraitFrameTemplate")
    T.templates.portrait = pf ~= nil
    if pf then
      T.templates.nineSlice = pf.NineSlice and NineSliceUtil and NineSliceUtil.ApplyLayoutByName
        and pcall(NineSliceUtil.ApplyLayoutByName, pf.NineSlice, "ButtonFrameTemplateNoPortrait") or false
      T.templates.closeButton = pf.CloseButton ~= nil
      pf:Hide()
    end
    local b = ns.TryTemplate("Button", nil, h, "UIPanelButtonTemplate")
    T.templates.button = b ~= nil
    if b then b:Hide() end
    local sc = ns.TryTemplate("ScrollFrame", nil, h, "UIPanelScrollFrameTemplate")
    T.templates.scroll = sc ~= nil
    if sc then sc:Hide() end
  end
  local tp = T.templates
  add(tp.topTab and "PASS" or "WARN", "PanelTopTabButtonTemplate", tp.topTab and "created" or "missing: page tabs use flat buttons")
  if tp.topTab then add(tp.tabResize and "PASS" or "WARN", "PanelTemplates_TabResize", tp.tabResize and "ok" or "failed: tab widths may be off") end
  for _, fn in ipairs({ "PanelTemplates_SetTab", "PanelTemplates_EnableTab", "PanelTemplates_DisableTab" }) do
    api(fn, false, "page tabs still work, only the look changes")
  end
  add(tp.portrait and "PASS" or "WARN", "PortraitFrameTemplate", tp.portrait and "created" or "missing: window and preview use the flat look")
  if tp.portrait then
    add(tp.nineSlice and "PASS" or "WARN", "NineSlice layout ButtonFrameTemplateNoPortrait", tp.nineSlice and "applied" or "failed")
    add(tp.closeButton and "PASS" or "WARN", "Frame close button", tp.closeButton and "present" or "missing")
  end
  add(tp.button and "PASS" or "WARN", "UIPanelButtonTemplate", tp.button and "created" or "missing: flat buttons")
  -- 0.10.4: retail's modern art.
  add(ns.ModernButtons() and "PASS" or "INFO", "Modern red buttons", ns.ModernButtons()
    and "128-RedButton atlases (used for every button)" or "missing: UIPanelButtonTemplate is used")
  add(ns.ModernScrollBar() and "PASS" or "INFO", "Modern scroll bars", ns.ModernScrollBar()
    and ("minimal-scrollbar atlases, arrows " .. (ns.FirstAtlas("minimal-scrollbar-arrow-top",
      "minimal-scrollbar-small-arrow-top") and "yes" or "no"))
    or "missing: classic scroll bars")
  add(tp.scroll and "PASS" or "WARN", "UIPanelScrollFrameTemplate", tp.scroll and "created" or "missing: this box will not scroll")
  -- 0.10.1: lists and the Filters popup in the game's own art.
  local nav = {}
  -- With each atlas's size, so the drawing can be checked against it.
  local NAVS = { "auctionhouse-nav-button", "auctionhouse-nav-button-secondary", "auctionhouse-nav-button-select",
                 "auctionhouse-nav-button-highlight", "auctionhouse-nav-button-secondary-select",
                 "auctionhouse-nav-button-secondary-highlight" }
  for _, a in ipairs(NAVS) do
    local info = ns.AtlasInfo(a)
    if info then
      local short = a:gsub("auctionhouse%-nav%-button%-?", "")
      nav[#nav + 1] = (short ~= "" and short or "base") .. " " .. tostring(info.width) .. "x" .. tostring(info.height)
    end
  end
  add(#nav >= 2 and "PASS" or "WARN", "Category button art", #nav > 0
    and (#nav .. " of " .. #NAVS .. " atlases (" .. table.concat(nav, ", ") .. ")")
    or "none: list groups keep the flat look")
  -- 0.10.7: what each native atlas declares besides its texture coords
  -- (tiling, slice margins), so the drawing can follow it.
  -- Size, tiling and any slice data; the name and rawSize (a vector object
  -- that repeats the size) are left out.
  local SKIP = { file = true, filename = true, leftTexCoord = true, rightTexCoord = true, topTexCoord = true,
                 bottomTexCoord = true, width = true, height = true, elementName = true, rawSize = true,
                 tilesHorizontally = true, tilesVertically = true }
  local function describeInfo(info)
    local bits = { tostring(info.width) .. "x" .. tostring(info.height) }
    if info.tilesHorizontally then bits[#bits + 1] = "tiles across" end
    if info.tilesVertically then bits[#bits + 1] = "tiles down" end
    local m = ns.AtlasMargins(info)
    if m then bits[#bits + 1] = ("slices %d/%d/%d/%d"):format(m.left, m.top, m.right, m.bottom) end
    local keys = {}
    for k, v in pairs(info) do
      if not SKIP[k] and type(v) ~= "function" and type(v) ~= "table" then keys[#keys + 1] = tostring(k) end
    end
    table.sort(keys)
    for _, k in ipairs(keys) do bits[#bits + 1] = k .. "=" .. tostring(info[k]) end
    return table.concat(bits, ", ")
  end
  local ART = { "auctionhouse-nav-button", "auctionhouse-nav-button-select", "auctionhouse-nav-button-secondary",
                "auctionhouse-nav-button-secondary-select", "auctionhouse-ui-row-select", "128-RedButton-Left",
                "_128-RedButton-Center", "minimal-scrollbar-track-top", "!minimal-scrollbar-track-middle",
                "minimal-scrollbar-thumb-top" }
  for _, a in ipairs(ART) do
    local info = ns.AtlasInfo(a)
    add("INFO", "Atlas " .. a, info and describeInfo(info) or "missing")
  end
  -- A list group painted for real: the sizes its textures got.
  local okT, tree = pcall(ns.TreeList, getHolder(), { rowH = 24 })
  if okT and tree then
    tree:SetSize(300, 120)
    tree:SetPoint("TOPLEFT")
    tree:SetNodes({ { key = "st:g", label = "Test", children = { { key = "st:c", label = "x" } }, startOpen = true } })
    if tree.Refresh then tree:Refresh() end
    local row = tree.rows and tree.rows[1]
    local function sz(s)
      if not (s and s[2] and s[2]:IsShown()) then return "hidden" end
      local m = s[2].GetTextureSliceMargins and select(1, s[2]:GetTextureSliceMargins())
      return string.format("cap %dx%d, middle %dx%d%s", s[1]:GetWidth() or 0, s[1]:GetHeight() or 0,
        s[2]:GetWidth() or 0, s[2]:GetHeight() or 0, m and (" slice " .. tostring(m)) or "")
    end
    add(row and "INFO" or "WARN", "Painted list group", row and ("row " .. math.floor(row:GetHeight() or 0)
      .. ", button " .. sz(row.nav) .. "; open rim " .. sz(row.navSel)) or "no row")
    tree:Hide()
  end
  add(ns.ClassicNav() and "PASS" or "INFO", "Classic filter button art", ns.ClassicNav()
    and "UI-AuctionFrame-FilterBg and UI-Character-Tab-Highlight (fallback when the atlas above is missing)"
    or "missing")
  local rowArt = ns.AtlasInfo("auctionhouse-ui-row-select") and ns.AtlasInfo("auctionhouse-ui-row-highlight")
  add(rowArt and "PASS" or "WARN", "List row art", rowArt and "auctionhouse-ui-row select and highlight"
    or "missing: rows keep the gold wash")
  local knob = ns.HasFile("Interface\\Buttons\\UI-ScrollBar-Knob")
  local arrows = ns.TryTemplate("Button", nil, getHolder(), "UIPanelScrollUpButtonTemplate") and "template"
    or (ns.HasFile("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up") and "files") or nil
  add((knob and arrows) and "PASS" or "WARN", "Scroll bar art", "knob " .. (knob and "yes" or "no")
    .. ", arrows " .. (arrows or "no"))
  local check = ns.NativeCheckKind()
  add(check and "PASS" or "WARN", "Check box art", check or "none: flat check boxes")
  local input = ns.TryTemplate("EditBox", nil, getHolder(), "InputBoxTemplate") and "InputBoxTemplate"
    or (ns.HasFile("Interface\\Common\\Common-Input-Border") and "Common-Input-Border files") or nil
  add(input and "PASS" or "WARN", "Input box art", input or "none: flat input boxes")
end

local function previewChecks(s)
  section("3D preview: API")
  local h = getHolder()
  local okD, dress = pcall(CreateFrame, "DressUpModel", nil, h)
  add(okD and dress and "PASS" or "FAIL", "CreateFrame DressUpModel", okD and dress and "ok" or str(dress))
  if okD and dress then
    for _, m in ipairs({ "SetUnit", "TryOn", "Undress", "SetItemAppearance", "GetModelFileID", "SetFacing",
                         "SetCamDistanceScale", "ClearModel" }) do
      method(dress, m, "DressUpModel", m == "SetUnit" or m == "TryOn")
    end
    add(pcall(dress.SetScript, dress, "OnModelLoaded", function() end) and "PASS" or "WARN",
      "DressUpModel OnModelLoaded script", "the preview also polls, so this is optional")
    dress:Hide()
  end
  local okP, pm = pcall(CreateFrame, "PlayerModel", nil, h)
  add(okP and pm and "PASS" or "FAIL", "CreateFrame PlayerModel", okP and pm and "ok" or str(pm))
  if okP and pm then
    method(pm, "SetCreature", "PlayerModel", true)
    method(pm, "SetDisplayInfo", "PlayerModel", true)
    method(pm, "GetDisplayInfo", "PlayerModel", false)
    pm:Hide()
  end
  api("SetPortraitTextureFromCreatureDisplayID", false, "no flat NPC portraits from a display id")
  api("Model_ApplyUICamera", false, "transmog views use the default camera")
  api("C_Item.IsDressableItemByID", false)
  api("C_TransmogCollection.GetItemInfo", false, "weapons show in your hand instead of alone")
  api("C_TransmogCollection.GetAppearanceCameraID", false)
  api("C_TransmogCollection.GetAppearanceCameraIDBySource", false)
  api("C_MountJournal.GetMountFromItem", false, "no mount previews")
  api("C_MountJournal.GetMountInfoExtraByID", false)
  api("C_PetJournal.GetPetInfoByItemID", false, "no companion previews")
  anyApi("Recipe output", { "C_TradeSkillUI.GetRecipeOutputItemData", "C_TradeSkillUI.GetRecipeSchematic" }, false,
    "no previews for recipes")

  section("3D preview: data")
  -- Mount and pet items.
  -- Mount and pet items, the way the preview finds them (the journal's item
  -- lookup, else the spell the item teaches).
  local mount, mountDisplay
  for _, id in ipairs(SAMPLE.mounts) do
    local m = ns.Preview.MountOf(id)
    if m then
      mount = id
      if C_MountJournal.GetMountInfoExtraByID then
        local ok2, d = pcall(C_MountJournal.GetMountInfoExtraByID, m)
        if ok2 and type(d) == "number" and d > 0 then mountDisplay = d end
      end
      add(mountDisplay and "PASS" or "WARN", "Mount item " .. id, "mount " .. m .. ", display " .. str(mountDisplay)
        .. ", spells " .. table.concat(ns.Data:ItemSpells(id), "/"))
      break
    end
  end
  if not mount then
    add("FAIL", "Mount items", "none of " .. table.concat(SAMPLE.mounts, ", ") .. " resolves to a mount (spells "
      .. table.concat(ns.Data:ItemSpells(SAMPLE.mounts[1]), "/") .. ")")
  end
  local petFound
  for _, id in ipairs(SAMPLE.pets) do
    local display, creature = ns.Preview.PetModel(id)
    if display or creature then
      petFound = true
      add(display and "PASS" or "WARN", "Pet item " .. id, "display " .. str(display) .. ", creature " .. str(creature)
        .. (display and "" or " (creature id only: loads once seen)"))
      break
    end
  end
  if not petFound then
    add("FAIL", "Pet items", "none of " .. table.concat(SAMPLE.pets, ", ") .. " resolves to a companion (spells "
      .. table.concat(ns.Data:ItemSpells(SAMPLE.pets[1]), "/") .. ")")
  end
  -- Recipe output.
  local T2 = C_TradeSkillUI
  if T2 and T2.GetRecipeOutputItemData then
    local ok, d = pcall(T2.GetRecipeOutputItemData, s.spell)
    local out = ok and type(d) == "table" and d.itemID
    add(out and "PASS" or "WARN", "Recipe " .. s.spell .. " output", out and ("item " .. out)
      or "nothing: the client may only know recipes this character has seen")
  end
  local taught = ns.Data:TaughtSpell(s.recipeItem or 0)
  if s.recipeItem then add(taught and "PASS" or "WARN", "Recipe item " .. s.recipeItem .. " teaches", str(taught)) end
  -- Preview plans.
  local function plan(kind, id)
    local p = ns.Preview.Resolve(kind, id)
    return p and (p.model .. (p.appearance and (" appearance " .. p.appearance) or "")) or "nothing to show"
  end
  add("INFO", "Preview for NPC " .. s.npc, plan("npc", s.npc))
  add("INFO", "Preview for quest " .. s.quest, plan("quest", s.quest))
  add("INFO", "Preview for object " .. s.object, plan("object", s.object) .. " (expected: objects have none)")

  -- Item data needs the client's cache: wait for it.
  for _, which in ipairs({ { "weapon", s.weapon }, { "chest", s.chest } }) do
    local label, id = which[1], which[2]
    whenItemLoaded(id, function(loaded)
      local name = ns.Data:Name("item", id)
      add(loaded and "PASS" or "WARN", "Item " .. id .. " (" .. label .. ") data", loaded and (name .. " loaded") or "not loaded in 3s")
      if C_Item and C_Item.IsDressableItemByID then
        local ok, v = pcall(C_Item.IsDressableItemByID, id)
        add(ok and v and "PASS" or "WARN", "Item " .. id .. " dressable", str(v))
      end
      local appearance, source
      if C_TransmogCollection and C_TransmogCollection.GetItemInfo then
        local ok
        ok, appearance, source = pcall(C_TransmogCollection.GetItemInfo, id)
        if not ok then appearance, source = nil, nil end
        add(appearance and "PASS" or "WARN", "Item " .. id .. " transmog", "appearance " .. str(appearance) .. ", source " .. str(source))
      end
      local p = ns.Preview.Resolve("item", id)
      add(p and p.model == "wear" and "PASS" or "WARN", "Preview plan for item " .. id,
        p and (p.model .. (p.weapon and ", weapon" or ", armor")) or "nothing to show")
      local _, cls = UnitClass("player")
      add("INFO", "Item " .. id .. " usable by your " .. str(cls), str(ns.Progress.ItemUsable(id)))
      if label == "weapon" and appearance then
        probeModel("Model: weapon appearance alone (Transmog)", "DressUpModel", function(m)
          m:SetItemAppearance(appearance)
        end)
      end
      if label == "chest" then
        probeModel("Model: your character wearing item " .. id .. " (Dressing Room)", "DressUpModel", function(m)
          m:SetUnit("player")
          C_Timer.After(0.1, function() pcall(m.TryOn, m, "item:" .. id) end)
        end)
      end
    end)
  end

  -- 0.16: flat portraits. ForeverDB has no display ids, so a loaded model
  -- is asked for its own (GetDisplayInfo); the id is then drawn flat with
  -- SetPortraitTextureFromCreatureDisplayID, as list rows would.
  local function flat(label, display)
    local fn = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
    if type(fn) ~= "function" then
      return add("WARN", "Flat portrait: " .. label, "SetPortraitTextureFromCreatureDisplayID missing")
    end
    local tex = getHolder():CreateTexture(nil, "ARTWORK")
    tex:SetSize(64, 64)
    local ok, err = pcall(fn, tex, display)
    local file = ok and (tex.GetTextureFileID and tex:GetTextureFileID() or tex:GetTexture()) or nil
    add(ok and file and "PASS" or (ok and "WARN" or "FAIL"), "Flat portrait: " .. label .. " (display " .. display .. ")",
      ok and ("texture " .. str(file)) or ("call failed: " .. str(err)))
    tex:Hide()
  end
  local function displayOf(label)
    return function(m)
      local okI, d = pcall(m.GetDisplayInfo, m)
      d = okI and tonumber(d) or nil
      add(d and d > 0 and "PASS" or "WARN", label .. ": display id read back",
        d and d > 0 and ("display " .. d) or "GetDisplayInfo gave " .. str(okI and d or "an error"))
      if d and d > 0 then flat(label, d) end
    end
  end

  -- NPCs: a unit model always loads; a creature id only once the client has
  -- seen that creature (ForeverDB has no display ids to fall back on).
  local tid
  if UnitExists("target") and not UnitIsPlayer("target") then
    local guid = UnitGUID("target")
    if type(guid) == "string" and not (issecretvalue and issecretvalue(guid)) then
      local kind, _, _, _, _, id = strsplit("-", guid)
      if kind == "Creature" or kind == "Vehicle" then tid = tonumber(id) end
    end
  end
  if tid then
    probeModel("Model: your target (SetUnit)", "PlayerModel", function(m) m:SetUnit("target") end)
    probeModel("Model: your target's creature id " .. tid .. " (SetCreature)", "PlayerModel", function(m)
      m:SetCreature(tid)
    end, { retry = function(m) m:SetCreature(tid) end, after = displayOf("target " .. tid) })
  else
    add("INFO", "Model: NPC you target", "no NPC targeted: target one and run again to test a creature you have seen")
  end
  probeModel("Model: NPC " .. s.npc .. " by creature id (SetCreature)", "PlayerModel", function(m)
    m:SetCreature(s.npc)
  end, { retry = function(m) m:SetCreature(s.npc) end, soft = true, after = displayOf("NPC " .. s.npc),
         why = "expected when this character has never seen it; the preview then stays closed" })
  if mountDisplay then
    probeModel("Model: mount by display id (SetDisplayInfo)", "PlayerModel", function(m)
      m:SetDisplayInfo(mountDisplay)
    end)
    flat("mount", mountDisplay)
  end
end

local function namesAndSearch(s)
  section("Names in your language")
  add("INFO", "Locale data", ns.Data:LocaleStatus())
  local loc = GetLocale and GetLocale() or "enUS"
  if loc ~= "enUS" and loc ~= "enGB" then
    local L = _G.ForeverDBLocale
    add(type(L) == "table" and "PASS" or (ns.db.localNames == false and "WARN" or "FAIL"), "ForeverDBLocale",
      type(L) == "table" and "loaded" or "missing: names stay in English")
    local npc = ns.Data:Name("npc", s.npc)
    add("INFO", "NPC " .. s.npc .. " is shown as", npc)
  end

  section("Search everything")
  local done = startTask()
  local t0 = debugprofilestop and debugprofilestop() or 0
  ns.Data:EnsureSearchIndex(keep(function(list)
    if finished then return done() end
    local ms = debugprofilestop and (debugprofilestop() - t0) or 0
    add(#list > 0 and "PASS" or "FAIL", "Search index", #list .. " names, built in " .. string.format("%.0f", ms) .. " ms (in the background)")
    local name = ns.Data:Name("npc", s.npc)
    local q = name:sub(1, math.min(5, #name))
    local t1 = debugprofilestop and debugprofilestop() or 0
    local hits, totals = ns.Data:Search(q, 40)
    local ms2 = debugprofilestop and (debugprofilestop() - t1) or 0
    local found = false
    for _, e in ipairs(hits and hits.npc or {}) do
      if e.id == s.npc then found = true end
    end
    local sum = 0
    for _, n in pairs(totals or {}) do sum = sum + n end
    add(found and "PASS" or "FAIL", "Search \"" .. q .. "\"", sum .. " matches in " .. string.format("%.1f", ms2)
      .. " ms, NPC " .. s.npc .. (found and " found" or " NOT found"))
    done()
  end))
end

local function mapChecks(s)
  section("Archivum map window")
  api("C_Map.GetMapArtLayers", true, "the Archivum map shows an empty board")
  api("C_Map.GetMapArtLayerTextures", true, "the Archivum map shows an empty board")
  api("C_Map.GetPlayerMapPosition", false, "no 'you' arrow on the map")
  -- Elwynn Forest's art: layers and tiles.
  local ok, layers = false, nil
  if C_Map and C_Map.GetMapArtLayers then ok, layers = pcall(C_Map.GetMapArtLayers, 1429) end
  local L = ok and type(layers) == "table" and layers[1]
  if L then
    local okT, files = pcall(C_Map.GetMapArtLayerTextures, 1429, 1)
    local n = okT and type(files) == "table" and #files or 0
    add(n > 0 and "PASS" or "FAIL", "Map art for Elwynn Forest (1429)", string.format("layer %sx%s, tiles %sx%s, %d textures",
      str(L.layerWidth), str(L.layerHeight), str(L.tileWidth), str(L.tileHeight), n))
  else
    add("FAIL", "Map art for Elwynn Forest (1429)", "no layers")
  end
  local f = getHolder()
  add(f.CreateMaskTexture and "PASS" or "WARN", "Round pins (CreateMaskTexture)", f.CreateMaskTexture and "present" or "missing: square pins")
  add(#ns.Data:ZoneList() > 0 and "PASS" or "FAIL", "Zones in ForeverDB", #ns.Data:ZoneList() .. " zone and city maps")
  local TT = _G.TomTom
  add("INFO", "TomTom", (type(TT) == "table" and type(TT.AddWaypoint) == "function") and "installed: waypoints go to TomTom"
    or "not installed: waypoints use the game's own pin")
  api("C_Map.SetUserWaypoint", false, "no waypoint without TomTom")
  api("UiMapPoint.CreateFromCoordinates", false)
  api("C_SuperTrack.SetSuperTrackedUserWaypoint", false, "no tracking arrow")
  api("C_Map.CanSetUserWaypointOnMap", false)

  local regions = ns.Data:MapRegions()
  add(regions.count > 0 and "PASS" or "FAIL", "Map bounds (umaa)", regions.count .. " maps, " .. #regions.zones .. " zones")
  local pts = {}
  ns.Data:SpawnPoints("c", s.npc, pts, {}, 50)
  local ui, u, v
  if pts[1] then ui, u, v = ns.Data:ZoneMapAt(pts[1].map, pts[1].x, pts[1].y) end
  add(pts[1] and ui and "PASS" or "WARN", "NPC " .. s.npc .. " spawns", #pts .. " spots"
    .. (ui and string.format(", first in %s at %.1f, %.1f", ns.Data:UiMapName(ui), u * 100, v * 100) or ""))
  -- An item with droppers: VanCleef's best drop (The Deadmines).
  local drop = (ns.Data:Relation("drop").byEntity[639] or {})[1]
  if drop then
    add("INFO", "Show on Map for item " .. drop .. " (" .. ns.Data:Name("item", drop) .. ")",
      ns.MapPins:Count("item", drop) .. " spots")
  end
  add("INFO", "Show on Map for quest " .. s.quest, ns.MapPins:Count("quest", s.quest) .. " spots")

  -- Our coordinates against the game's, where you stand.
  local okP, px, py, _, inst = false, nil, nil, nil, nil
  if UnitPosition then okP, px, py, _, inst = pcall(UnitPosition, "player") end
  local here = C_Map and C_Map.GetBestMapForUnit and select(2, pcall(C_Map.GetBestMapForUnit, "player"))
  if not (okP and type(px) == "number" and type(here) == "number") then
    add("WARN", "Coordinates check", "your position isn't available here (instance or restricted); try in the open world")
  elseif not (C_Map.GetPlayerMapPosition) then
    add("WARN", "Coordinates check", "C_Map.GetPlayerMapPosition missing")
  else
    local okG, pos = pcall(C_Map.GetPlayerMapPosition, here, "player")
    local gx, gy
    if okG and pos and pos.GetXY then gx, gy = pos:GetXY() end
    local mu, mv = ns.Data:MapPos(here, inst, px, py)
    if not gx then
      add("WARN", "Coordinates check", "the game gave no map position on map " .. here)
    elseif not mu then
      add("FAIL", "Coordinates check", "ForeverDB has no bounds for map " .. here .. " (" .. ns.Data:UiMapName(here) .. ")")
    else
      local d = math.max(math.abs(mu - gx), math.abs(mv - gy))
      add(d < 0.01 and "PASS" or "FAIL", "Coordinates check",
        string.format("%s: game %.1f, %.1f / Archivum %.1f, %.1f", ns.Data:UiMapName(here), gx * 100, gy * 100, mu * 100, mv * 100))
    end
  end
end

local function progressChecks(s)
  section("Your character")
  local P = ns.Progress
  anyApi("Quest completion", { "C_QuestLog.IsQuestFlaggedCompleted", "IsQuestFlaggedCompleted" }, true,
    "no Done marks")
  add("INFO", "Quest " .. s.quest .. " done", tostring(P.QuestDone(s.quest)))
  anyApi("Known spells", { "IsPlayerSpell", "C_SpellBook.IsSpellKnown", "IsSpellKnown" }, true, "no 'You know this recipe'")
  anyApi("Profession ranks", { "GetProfessions", "GetNumSkillLines" }, false, "no 'You can learn this'")
  local skills = {}
  for id, rank in pairs(P.Skills()) do skills[#skills + 1] = (ns.Data.SKILLS[id] or ("skill " .. id)) .. " " .. rank end
  table.sort(skills)
  add(#skills > 0 and "PASS" or "WARN", "Your professions", #skills > 0 and table.concat(skills, ", ")
    or "none found (none learned, or the call gives nothing here)")
  local rtext = P.Recipe(s.spell, 197, 1)
  add("INFO", "Recipe " .. s.spell .. " for you", rtext and rtext:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or "nil")
  api("C_PlayerInfo.CanUseItem", false, "class check uses armour and weapon rules only")
  add("INFO", "Gear usable by your class", "checked once item data has loaded, see 3D preview: data")
end

local function dungeonChecks()
  section("Dungeons and raids")
  local list = ns.Data:Dungeons()
  local withResidents, raids = 0, 0
  for _, d in ipairs(list) do
    if #d.residents > 0 then withResidents = withResidents + 1 end
    if d.raid then raids = raids + 1 end
  end
  add(withResidents > 0 and "PASS" or "FAIL", "Instances", #list .. " (" .. raids .. " raids), "
    .. withResidents .. " with NPCs in ForeverDB")
  -- 0.10.0 journal: AtlasLoot Forever tables, journal art, lockouts.
  local joined = ns.Data:AttachAtlasLoot()
  local st = ns.Data:AtlasLootState()
  if joined then
    local custom = 0
    for _, d in ipairs(list) do
      if d.custom then custom = custom + 1 end
    end
    add("PASS", "AtlasLoot Forever", joined .. " loot tables joined, " .. custom .. " instances only AtlasLoot knows")
  else
    add(st == "missing" and "INFO" or "WARN", "AtlasLoot Forever", st .. " (bosses come from ForeverDB alone)")
  end
  -- 0.10.8: instances split into wings (folding cards in the journal).
  local wings = {}
  for _, d in ipairs(list) do
    if d.wingOf then
      local n = d.wingOf.name
      wings[n] = (wings[n] or 0) + 1
    end
  end
  local wl = {}
  for n, c in pairs(wings) do wl[#wl + 1] = n .. " " .. c end
  table.sort(wl)
  add(#wl > 0 and "PASS" or "INFO", "Dungeon wings", #wl > 0 and table.concat(wl, ", ") or "none (needs AtlasLoot Forever)")
  local W = ns.Window
  if W.frame and W.frame.Tabs then
    add(W.tabsSqueezed and "INFO" or "PASS", "Window tabs", #W.frame.Tabs .. " tabs, "
      .. (W.tabsSqueezed and "narrowed to fit the window" or "all at full width"))
  end
  local tex = getHolder():CreateTexture()
  local artOk, artName = ns.Dungeons.SetArt(tex, { map = 36 })
  add(artOk and "PASS" or "WARN", "Journal art", artOk and ("UI-EJ-DUNGEONBUTTON-" .. artName)
    or "the client has none; banners stay plain")
  -- 0.16: New in WoW Forever (src bits) and the Overview map.
  local newN, newSample = 0, {}
  local bitsN = ns.Data:SourceBits("npc")
  if bitsN then
    for id in pairs(bitsN) do
      if ns.Data:IsNewInForever("npc", id) then
        newN = newN + 1
        if #newSample < 4 and ns.Data:ForeverNote("npc", id) then
          newSample[#newSample + 1] = ns.Data:Name("npc", id) .. " (" .. ns.Data:ForeverNote("npc", id) .. ")"
        end
      end
    end
  end
  add(bitsN and newN > 0 and "PASS" or "WARN", "New in WoW Forever",
    bitsN and (newN .. " NPCs only Forever's sources list; Hogger new: " .. tostring(ns.Data:IsNewInForever("npc", 448))
      .. (#newSample > 0 and ("; e.g. " .. table.concat(newSample, ", ")) or ""))
      or "no source bits (ForeverDB_Full missing?)")
  if ns.MapPins and ns.MapPins.MiniMap then
    local okM, mm = pcall(ns.MapPins.MiniMap, ns.MapPins, getHolder())
    if okM and mm then
      mm:SetSize(320, 30)
      local okS, has = pcall(mm.SetEntry, mm, "npc", 448)
      add(okS and has and "PASS" or "FAIL", "Overview map for NPC 448", okS and (has and (mm.head.text:GetText() or "")
        or "no spots") or ("error: " .. str(has)))
      -- Explored areas over the art (C_MapExplorationInfo), for the zone
      -- you are in and Duskwood (Hogger's map above).
      local getE = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
      if getE then
        local function count(ui)
          local okE, areas = pcall(getE, ui)
          if not (okE and type(areas) == "table") then return "error" end
          local n = 0
          for _, e in ipairs(areas) do if not e.isShownByMouseOver then n = n + 1 end end
          return n
        end
        local here = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local drawn = 0
        for _, t in ipairs(mm.explored or {}) do if t:IsShown() then drawn = drawn + 1 end end
        add("INFO", "Explored areas on maps", "your zone " .. str(here) .. ": " .. str(here and count(here) or "?")
          .. " areas; Duskwood (1431): " .. str(count(1431)) .. "; Overview map drew " .. drawn .. " overlay tiles")
      else
        add("WARN", "Explored areas on maps", "C_MapExplorationInfo missing: maps show the unexplored art only")
      end
      mm:Hide()
    else
      add("FAIL", "Overview map", "could not build: " .. str(mm))
    end
  end
  -- 0.16.1: the book's pages: the game's spellbook page, or our parchment.
  if ns.Window and ns.Window.frame then
    local pr = ns.AtlasInfo and ns.AtlasInfo("spellbook-Page-Right-C60")
    local pl = ns.AtlasInfo and ns.AtlasInfo("spellbook-Page-Left-C60")
    local function dims(i) return i and (str(i.width) .. "x" .. str(i.height)) or "none" end
    add("INFO", "Book pages", (ns.Window.spellbookArt and "the game's spellbook page"
      or "the parchment tile (the client has no spellbook-Page-Right-C60 atlas)")
      .. "; right " .. dims(pr) .. ", left " .. dims(pl))
    local fi = ns.AtlasInfo and ns.AtlasInfo("collections-background-corner")
    add("INFO", "Book corners", ns.Window.filigree
      and ("the Collections window's filigree, " .. str(fi and fi.width) .. "x" .. str(fi and fi.height))
      or "our brass guards (no collections-background-corner atlas)")
  end
  if ns.Window and ns.Window.PageBrightness then
    local b = ns.Window:PageBrightness()
    local okB = b >= ns.Window.MIN_BRIGHTNESS and b <= ns.Window.MAX_BRIGHTNESS
    add(okB and "PASS" or "FAIL", "Book page brightness", string.format("%d%% (%s, %dx%d, list %dpx)",
      math.floor(b * 100 + 0.5), ns.DarkPages and ns.DarkPages() and "dark pages / light ink" or "light pages / dark ink",
      ns.Window.WIDTH or 0, ns.Window.HEIGHT or 0, ns.LIST_W or 0))
    add("INFO", "Simple UI", (ns.Window.SimpleUI and ns.Window:SimpleUI())
      and ("on (opacity " .. math.floor((ns.Window:SimpleBgOpacity() or 0.95) * 100 + 0.5) .. "%)")
      or "off (default)")
  end
  if ns.Ink and ns.DarkPages and ns.db then
    local savedB = ns.db.pageBrightness
    ns.db.pageBrightness = 0.85
    if ns.ApplyPageTheme then ns.ApplyPageTheme(true) end
    local lg = ns.Ink(ns.Quality[2]) -- Uncommon green on light page
    local lightLum = 0.2126 * lg[1] + 0.7152 * lg[2] + 0.0722 * lg[3]
    ns.db.pageBrightness = 0.45
    if ns.ApplyPageTheme then ns.ApplyPageTheme(true) end
    local dg = ns.Ink(ns.Quality[2]) -- Uncommon green on dark page
    local darkLum = 0.2126 * dg[1] + 0.7152 * dg[2] + 0.0722 * dg[3]
    ns.db.pageBrightness = savedB
    if ns.ApplyPageTheme then ns.ApplyPageTheme(true) end
    add((lightLum < 0.24 and darkLum > 0.50) and "PASS" or "FAIL", "Adaptive ink contrast",
      string.format("green lum: light page %.2f, dark page %.2f", lightLum, darkLum))
  end
  if ns.TextSize and ns.TextSizeBounds then
    local base, lo, hi = ns.TextSizeBounds()
    local curSz = ns.TextSize()
    local okSz = curSz == math.floor(curSz) and curSz >= lo and curSz <= hi
    add(okSz and "PASS" or "FAIL", "List text size", string.format("%d (default %d, range %d-%d)", curSz, base, lo, hi))
  end
  if ns.Slider then
    local heardS
    local okS, sl = pcall(ns.Slider, getHolder(), 140, 0.4, 1.0, 0.05, 0.7, function(v) heardS = v end)
    if okS and sl then
      sl:Set(0.55)
      local got = math.floor((sl:GetValue() or 0) * 100 + 0.5)
      sl:SetValue(0.85)
      local fired = heardS and math.floor(heardS * 100 + 0.5) or nil
      sl:Hide()
      add((got == 55 and fired == 85) and "PASS" or "FAIL", "Options slider widget",
        "quiet Set -> " .. str(got) .. "%, change -> " .. str(fired) .. "%")
    else
      add("FAIL", "Options slider widget", str(sl))
    end
  end
  -- 0.16: the game's dungeon journal, read once per client build for the
  -- art and boss icons ForeverDB lacks.
  local okJ, jt = pcall(ns.Data.Journal, ns.Data)
  local jn, jb = 0, 0
  if okJ and type(jt) == "table" then
    for _, e in pairs(jt) do
      jn = jn + 1
      for _ in pairs(type(e.bosses) == "table" and e.bosses or {}) do jb = jb + 1 end
    end
  end
  if jn > 0 then
    add("PASS", "Dungeon journal", jn .. " instances matched, " .. jb .. " boss icons")
  else
    -- (Forever's client ships an empty journal: nothing to fix there.)
    local empty = (ns.Data.journalWhy or ""):find("journal is empty", 1, true)
    add(empty and "INFO" or "WARN", "Dungeon journal", (not okJ and ("error: " .. str(jt)))
      or (ns.Data.journalError and ("error: " .. ns.Data.journalError))
      or (not rawget(_G, "EJ_GetInstanceByIndex") and "no EJ_GetInstanceByIndex in this client")
      or ns.Data.journalWhy
      or "no instance matched (EJ_GetNumTiers " .. str(rawget(_G, "EJ_GetNumTiers") and select(2, pcall(rawget(_G, "EJ_GetNumTiers")))) .. ")")
  end
  add((GetNumSavedInstances and GetSavedInstanceInfo) and "PASS" or "WARN", "Lockout calls",
    GetNumSavedInstances and (select(2, pcall(GetNumSavedInstances)) or 0) .. " saved instances" or "missing")
  for _, d in ipairs(list) do
    if d.map == 36 then -- The Deadmines
      local det = ns.Data:DungeonDetail(d)
      local names, vc = {}, false
      for _, b in ipairs(det.bosses) do
        names[#names + 1] = b.name
        if b.id == 639 then vc = true end
      end
      add(vc and "PASS" or "FAIL", d.name .. " bosses", #det.bosses .. ": " .. table.concat(names, ", "))
      if det.atlas then
        local first = det.bosses[1]
        local loot = 0
        for _, b in ipairs(det.bosses) do loot = loot + #b.loot end
        add((first and first.display) and "PASS" or "WARN", d.name .. " journal",
          "first " .. tostring(first and first.name) .. " (display " .. tostring(first and first.display) .. "), "
          .. loot .. " loot rows, " .. #det.extras .. " extra tables")
      end
      add(#det.quests > 0 and "PASS" or "WARN", d.name .. " quests", #det.quests .. " found")
      add(d.entrance and "PASS" or "WARN", d.name .. " entrance", d.entrance
        and string.format("%s %.1f, %.1f", ns.Data:UiMapName(d.entrance.ui), d.entrance.u * 100, d.entrance.v * 100) or "unknown")
    end
  end
end

-- 0.8.1: hover cards on link rows, and pins that really land on the map.
local function uiChecks(s)
  section("Hover cards and map pins")
  -- A link row as a page builds it (an NPC under Sold by, say).
  local onEnter, onLeave = ns.ItemHoverOpts()
  local row = getHolder()
  local cards = {}
  for _, k in ipairs({ { "npc", s.npc }, { "quest", s.quest }, { "object", s.object }, { "zone", 1429 } }) do
    GameTooltip:Hide()
    local ok, err = pcall(onEnter, { key = "t", label = "t", link = { kind = k[1], id = k[2] } }, row)
    local lines = GameTooltip:IsShown() and GameTooltip:NumLines() or 0
    cards[#cards + 1] = k[1] .. " " .. (ok and (lines .. " lines") or ("error " .. str(err)))
    add(ok and lines > 0 and "PASS" or "FAIL", "Hover card: " .. k[1] .. " " .. k[2], ok and (lines .. " lines") or str(err))
  end
  pcall(onLeave)
  GameTooltip:Hide()

  -- The Archivum map on NPC 448: pins placed, sized, shown.
  local opened = ns.MapPins:Show("npc", s.npc)
  local win = ns.MapPins.win
  if not (opened and win) then
    add("FAIL", "Archivum map for NPC " .. s.npc, "did not open")
    return
  end
  local done = startTask()
  C_Timer.After(0.2, keep(function()
    local shown, sized, inside = 0, 0, 0
    local mw, mh = win.map:GetWidth(), win.map:GetHeight()
    for _, pin in ipairs(ns.MapPins.mapPins or {}) do
      if pin:IsShown() then
        shown = shown + 1
        if pin:IsVisible() and (pin:GetWidth() or 0) > 0 then sized = sized + 1 end
        if pin.u and pin.u >= 0 and pin.u <= 1 and pin.v >= 0 and pin.v <= 1 then inside = inside + 1 end
      end
    end
    add(shown > 0 and sized == shown and inside == shown and "PASS" or "FAIL", "Archivum map pins for NPC " .. s.npc,
      string.format("%d placed, %d visible with size, %d inside the map (map %dx%d, zone %s)", shown, sized, inside,
        mw or 0, mh or 0, ns.Data:UiMapName(ns.MapPins.zoneUi or 0)))
    ns.MapPins:Clear()
    done()
  end))
end

-- Next release: section preview lists, the tree's gold rim, faction names.
local function plain(t)
  return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local stTree, stList, heard -- reused between runs
local function sectionChecks(s)
  section("0.11.0: section preview, shortcut to tabs, list rim, faction names")
  -- Factions the character hasn't met get their name from the addon.
  local names = {}
  local okNames = true
  for _, id in ipairs({ 47, 54, 69, 72, 890 }) do
    local n = ns.Questie.FactionName(id)
    if n == "Faction " .. id then okNames = false end
    names[#names + 1] = id .. "=" .. n
  end
  add(okNames and "PASS" or "FAIL", "Faction names", table.concat(names, ", "))

  -- The gold rim: open A, then C; only C (the last click) stays lit, and
  -- the tab hears about the group.
  heard = nil
  stTree = stTree or ns.TreeList(getHolder(), { onGroup = function(n) heard = n.key end })
  local tree = stTree
  tree.open, tree.focusKey = {}, nil
  tree:Show()
  tree:SetSize(300, 200)
  local A = { key = "st:A", label = "A", children = { { key = "st:A/B", label = "B", children = {
    { key = "st:a1", label = "a1" } } } } }
  local Cn = { key = "st:C", label = "C", children = { { key = "st:c1", label = "c1" } } }
  tree:SetNodes({ A, Cn })
  tree:OnRowClick({ entry = { node = A } })
  local litA = tree.focusPath["st:A"] and true or false
  tree:OnRowClick({ entry = { node = Cn } })
  local okRim = litA and tree.focusPath["st:C"] and not tree.focusPath["st:A"] and heard == "st:C"
  add(okRim and "PASS" or "FAIL", "List rim follows the last click",
    "A lit after its click: " .. tostring(litA) .. ", after C: A " .. tostring(tree.focusPath["st:A"] or false)
    .. ", C " .. tostring(tree.focusPath["st:C"] or false) .. ", group heard: " .. str(heard))

  -- The shortcut's target: unfold B (closed under A) and select a1.
  tree.open = {}
  local revealed = tree:Reveal("st:a1")
  local okRev = revealed and tree.open["st:A"] and tree.open["st:A/B"] and tree.selectedKey == "st:a1"
  add(okRev and "PASS" or "FAIL", "List reveals an entry", "found " .. tostring(revealed) .. ", A open "
    .. tostring(tree.open["st:A"] or false) .. ", B open " .. tostring(tree.open["st:A/B"] or false)
    .. ", selected " .. str(tree.selectedKey))
  tree:Hide()

  -- Where the shortcut sends each kind: its tab, objects to the Inspector.
  if ns.EntryTabFor then
    local tabNames = { [ns.Items or 0] = "Items", [ns.Quests or 0] = "Quests", [ns.Npcs or 0] = "NPCs",
                    [ns.ZonesTab or 0] = "Zones", [ns.FactionsTab or 0] = "Factions" }
    local got, okTabs = {}, true
    for _, k in ipairs({ { "item", s.weapon, "Items" }, { "quest", s.quest, "Quests" }, { "npc", s.npc, "NPCs" },
                         { "zone", 1429, "Zones" }, { "faction", 72, "Factions" }, { "object", s.object, "Inspector" } }) do
      local t = ns.EntryTabFor(k[1], k[2])
      local name = t and tabNames[t] or "Inspector"
      if name ~= k[3] then okTabs = false end
      got[#got + 1] = k[1] .. " -> " .. name
    end
    add(okTabs and "PASS" or "FAIL", "Shortcut opens on the entry's tab", table.concat(got, ", "))
  else
    add("FAIL", "Shortcut opens on the entry's tab", "ns.EntryTabFor missing")
  end

  -- The list itself: headers for sub-groups, one row per entry.
  if not ns.SectionList then
    add("FAIL", "Section list", "ns.SectionList missing")
    return
  end
  stList = stList or ns.SectionList(getHolder())
  local L = stList
  L:Show()
  L:SetSize(500, 400)
  L:SetGroup({ key = "st:G", label = "G", count = 3, children = {
    { key = "st:G/1", label = "One", count = 2, children = {
      { key = "item:" .. s.weapon, kind = "item", id = s.weapon, label = "w" },
      { key = "quest:" .. s.quest, kind = "quest", id = s.quest, label = "q" } } },
    { key = "npc:" .. s.npc, kind = "npc", id = s.npc, label = "n" } } }, "path")
  local heads, rows = 0, 0
  for _, e in ipairs(L.flat) do
    if e.header then heads = heads + 1 else rows = rows + 1 end
  end
  add(heads == 1 and rows == 3 and "PASS" or "FAIL", "Section list layout", heads .. " header(s), " .. rows .. " rows")
  L:Hide()

  local wired = {}
  for _, t in ipairs({ { "Items", ns.Items }, { "Professions", ns.Professions }, { "Quests", ns.Quests },
                       { "NPCs", ns.Npcs }, { "Zones", ns.ZonesTab }, { "Factions", ns.FactionsTab } }) do
    wired[#wired + 1] = t[1] .. (t[2] and t[2].section and " yes" or " not built yet")
  end
  add("INFO", "Section list on tabs", table.concat(wired, ", ") .. " (a tab builds it when first opened)")

  -- Row text, read from tooltips the way a row does.
  add("INFO", "Tooltips read through", ns.SectionTooltipSource())
  local fmt = type(_G.ITEM_MIN_LEVEL) == "string" and _G.ITEM_MIN_LEVEL or "Requires Level %d"
  local sample = string.format(fmt, 10)
  add(sample:find(ns.SectionRequiresPattern()) and "PASS" or "FAIL", "Required level line", "'" .. sample .. "'")
  local rowText = ns.SectionEntryText
  for _, k in ipairs({ { "npc", s.npc }, { "quest", s.quest }, { "zone", 1429 } }) do
    local ok, e = pcall(rowText, { kind = k[1], id = k[2], label = "?" })
    add(ok and e.line2 ~= "" and "PASS" or "FAIL", "Row text: " .. k[1] .. " " .. k[2],
      ok and (plain(e.name) .. "  |  " .. plain(e.line2)) or str(e))
  end
  -- A recipe's text needs the item it makes: wait for that item.
  local function recipeRow(loaded)
    local okS, es = pcall(rowText, { kind = "spell", spell = s.spell, label = "?" })
    add(okS and es.native and "PASS" or (loaded and "FAIL" or "WARN"), "Row text: recipe " .. s.spell,
      okS and (plain(es.name) .. "  |  " .. plain(es.line2)) or str(es))
  end
  local recipeMade = ns.Data:RecipeOutput(s.spell)
  if recipeMade then whenItemLoaded(recipeMade, recipeRow) else recipeRow(false) end
  whenItemLoaded(s.weapon, function(loaded)
    local ok, e = pcall(rowText, { kind = "item", id = s.weapon, label = "?" })
    if not ok then return add("FAIL", "Row text: item " .. s.weapon, str(e)) end
    add(e.native and e.line2 ~= "" and "PASS" or (loaded and "FAIL" or "WARN"), "Row text: item " .. s.weapon,
      (e.native and "from the game" or "from the data (item not loaded)") .. ": " .. plain(e.name) .. "  [" .. plain(e.right1)
      .. "]  |  " .. plain(e.line2) .. "  [" .. plain(e.right2) .. "]")
  end)
end


-- 0.12.0: the entry header (tooltip text by the icon), Overview previews of
-- the other pages, the new cross-links, and back / forward across tabs.

-- Runs fn(value) once cond() returns a value, or fn(nil) after secs.
local function whenReady(cond, secs, fn)
  fn = keep(fn)
  local done = startTask()
  local waited = 0
  local function poll()
    if finished then return done() end
    local ok, v = pcall(cond)
    if (ok and v) or waited >= secs then
      pcall(fn, ok and v or nil)
      return done()
    end
    waited = waited + 0.25
    C_Timer.After(0.25, poll)
  end
  poll()
end

local function findSec(nodes, sec)
  for _, n in ipairs(nodes or {}) do
    if n.key == "s:" .. sec then return n end
  end
end

local stBody, stHeadPane, stPageTree, stBar -- reused between runs
local function v012Checks(s)
  section("0.12.0: entry header, Overview previews, cross-links, back / forward")

  -- The header's text: card lines for NPCs, quests and zones.
  for _, k in ipairs({ { "npc", s.npc }, { "quest", s.quest }, { "zone", 1429 } }) do
    local ok, lines = pcall(ns.EntryTip, k[1], k[2])
    local got = ok and type(lines) == "table" and #lines or 0
    add(got > 0 and "PASS" or "FAIL", "Header text: " .. k[1] .. " " .. k[2],
      ok and (got .. " lines" .. (got > 0 and (": " .. plain(lines[1][1])) or "")) or str(lines))
  end
  -- A recipe's tooltip needs the item it makes: wait for that item first.
  local function spellCheck(loaded)
    local okSp, spLines, spNative = pcall(ns.EntryTip, "spell", s.spell)
    add(okSp and #spLines > 0 and spNative and "PASS" or (loaded and "FAIL" or "WARN"), "Header text: recipe " .. s.spell,
      okSp and (#spLines .. " lines, " .. (spNative and "complete" or "made item not loaded yet")
        .. (spLines[1] and (", first: " .. plain(spLines[1][1])) or "")) or str(spLines))
  end
  local madeItem = ns.Data:RecipeOutput(s.spell)
  if madeItem then whenItemLoaded(madeItem, spellCheck) else spellCheck(false) end
  whenItemLoaded(s.weapon, function(loaded)
    local ok, lines, native = pcall(ns.EntryTip, "item", s.weapon)
    if not ok then return add("FAIL", "Header text: item " .. s.weapon, str(lines)) end
    local name = ns.Data:Name("item", s.weapon)
    local noName = not (lines[1] and plain(lines[1][1]) == name)
    add(native and #lines > 0 and noName and "PASS" or (loaded and "FAIL" or "WARN"), "Header text: item " .. s.weapon,
      (native and "from the game" or "from the data (item not loaded)") .. ", " .. #lines .. " lines, name left out: "
      .. tostring(noName) .. (lines[1] and (", first: " .. plain(lines[1][1])) or ""))
  end)

  -- The header widget: lines laid out, two columns when long, never shorter than the icon.
  if not ns.EntryHeader then
    add("FAIL", "Entry header", "ns.EntryHeader missing")
  else
    stBody = stBody or CreateFrame("Frame", nil, getHolder())
    stBody:SetSize(560, 300)
    stBody:SetPoint("BOTTOMLEFT")
    stBody:Show()
    if not stHeadPane then
      stHeadPane = {}
      ns.EntryHeader(stBody, stHeadPane)
    end
    local h = stHeadPane.header
    h:SetEntry({ kind = "npc", id = s.npc, name = "Header test", portrait = nil })
    local shown = 0
    for i = 1, #h.L do if h.L[i]:IsShown() then shown = shown + 1 end end
    add(shown > 0 and h:GetHeight() >= 64 and "PASS" or "FAIL", "Entry header lays out",
      shown .. " lines shown, height " .. math.floor(h:GetHeight() + 0.5))
    local many = {}
    for i = 1, 12 do many[i] = { "Line " .. i .. " of a long tooltip, long enough to wrap twice in one column", { 1, 1, 1 } } end
    h.lines = many
    h:Layout()
    local l1, l12 = h.L[1]:GetLeft(), h.L[12]:GetLeft()
    local two = h.L[12]:IsShown() and l1 and l12 and l12 > l1 + 50
    add(two and "PASS" or "FAIL", "Entry header: long tooltip in two columns",
      "line 12 at x " .. str(l12 and math.floor(l12)) .. ", line 1 at x " .. str(l1 and math.floor(l1)))
    stBody:Hide()
    local wired = {}
    for _, t in ipairs({ { "Items", ns.Items }, { "Professions", ns.Professions }, { "Quests", ns.Quests },
                         { "NPCs", ns.Npcs }, { "Zones", ns.ZonesTab }, { "Factions", ns.FactionsTab } }) do
      local d = t[2] and rawget(t[2], "detail")
      wired[#wired + 1] = t[1] .. (d and (d.header and " yes" or " NO") or " not built yet")
    end
    add("INFO", "Header on tabs", table.concat(wired, ", ") .. " (a tab builds it when first opened)")
  end

  -- describe() for a pane with the header: no item details, the id in the footer.
  local okD, infoH, nodesH = pcall(ns.Describe, "item", s.weapon, true)
  local okI, _, nodesI = pcall(ns.Describe, "item", s.weapon)
  if okD and okI then
    local paneOk = not findSec(nodesH, "details") and findSec(nodesI, "details") and tostring(infoH.foot):find("^Item ")
    add(paneOk and "PASS" or "FAIL", "Item details move to the header and footer",
      "pane DETAILS: " .. tostring(findSec(nodesH, "details") ~= nil) .. ", Inspector DETAILS: "
      .. tostring(findSec(nodesI, "details") ~= nil) .. ", footer: " .. str(infoH.foot))
  else
    add("FAIL", "Item details move to the header and footer", str(okD and nodesI or infoH))
  end

  -- Overview previews: a section of another page shows 3 rows and "See all".
  stPageTree = stPageTree or ns.TreeList(getHolder(), {})
  stPageTree:SetSize(400, 200)
  stBar = stBar or ns.PageBar(getHolder(), stPageTree)
  local kids = {}
  for i = 1, 5 do kids[i] = { key = "st:d" .. i, label = "d" .. i } end
  local saved = ns.db.inspPage and ns.db.inspPage.item
  stBar:ShowEntry("item", {
    { key = "s:details", section = true, label = "DETAILS", count = 1, children = { { label = "x" } } },
    { key = "s:drop", section = true, label = "DROPPED BY", count = 5, children = kids },
    { key = "s:reward", section = true, label = "REWARD FROM", count = 1, children = { { key = "st:r1", label = "r1" } } },
  })
  local over = stBar.pages and stBar.pages[1] and stBar.pages[1].nodes or {}
  local pvDrop, pvRew
  for _, n in ipairs(over) do
    if n.key == "pv:s:drop" then pvDrop = n end
    if n.key == "pv:s:reward" then pvRew = n end
  end
  local runRow = pvDrop and pvDrop.children[#pvDrop.children]
  local okPv = pvDrop and #pvDrop.children == 4 and runRow.run and pvRew and #pvRew.children == 1
  add(okPv and "PASS" or "FAIL", "Overview previews the other pages",
    "drop preview " .. (pvDrop and (#pvDrop.children .. " rows") or "missing") .. ", reward preview "
    .. (pvRew and (#pvRew.children .. " rows") or "missing"))
  if runRow and runRow.run then
    stPageTree:OnRowClick({ entry = { node = runRow } })
    add(stBar.index == 2 and "PASS" or "FAIL", "\"See all\" opens its page", "page now " .. str(stBar.index))
  end
  stBar:Clear()
  if ns.db.inspPage then ns.db.inspPage.item = saved end

  -- Routing: recipes to Professions, dungeons to Dungeons.
  local dg
  for _, d in ipairs(ns.Data:Dungeons()) do
    if d.entrance then dg = d break end
  end
  local okSpell = ns.EntryTabFor("spell", s.spell) == ns.Professions
  local okDng = dg and ns.EntryTabFor("dungeon", dg.key) == ns.Dungeons
  add(okSpell and (okDng or not dg) and "PASS" or "FAIL", "Recipe and dungeon links open on their tabs",
    "recipe " .. s.spell .. " -> " .. (okSpell and "Professions" or "other") .. ", " .. (dg and (dg.key .. " -> "
    .. (okDng and "Dungeons" or "other")) or "no dungeon with an entrance"))

  -- Zone page: dungeon entrances are links now.
  if dg then
    local ok, _, zn = pcall(ns.Describe, "zone", dg.entrance.ui, true)
    local sec = ok and findSec(zn, "zdungeons")
    local first = sec and sec.children[1]
    add(first and first.link and first.link.kind == "dungeon" and "PASS" or "FAIL", "Zone page links its dungeons",
      sec and (#sec.children .. " entrances, first: " .. plain(first.label)) or str(ok and "no entrance section" or zn))
  end

  -- Trainer page: the profession's recipes.
  local info = ns.Data:RecipeInfo(s.spell)
  local trainer = info and (ns.Data:ProfessionTrainers()[info.skill] or {})[1]
  if trainer then
    local ok, _, tn = pcall(ns.Describe, "npc", trainer, true)
    local sec = ok and findSec(tn, "teaches")
    add(sec and sec.count > 0 and "PASS" or "FAIL", "Trainer page lists recipes",
      ns.Data:Name("npc", trainer) .. ": " .. (sec and (sec.count .. " recipes") or "none"))
  else
    add("WARN", "Trainer page lists recipes", "no trainer known for recipe " .. s.spell)
  end
  local learn = ns.Data:RecipeItemsFor(s.spell)
  add("INFO", "Recipe items teaching " .. s.spell, #learn .. (learn[1] and (" (first " .. learn[1] .. ")") or ""))

  -- History: a visit after stepping back drops the forward entries.
  local N = ns.Nav
  if N then
    local list, pos = N.list, N.pos
    N.list, N.pos = {}, 0
    N:Visit("item", 1)
    N:Visit("item", 2)
    N:Visit("item", 2)
    N.pos = 1
    N:Visit("quest", 3)
    local okNav = #N.list == 2 and N.list[2].kind == "quest" and N.pos == 2
    add(okNav and "PASS" or "FAIL", "Back / forward history", #N.list .. " entries, at " .. N.pos)
    N.list, N.pos = list, pos
    N:Update()
  else
    add("FAIL", "Back / forward history", "ns.Nav missing")
  end


  -- Faction rewards: items needing reputation and the vendors selling them.
  local okF, fr = pcall(ns.Data.FactionRewards, ns.Data)
  if not okF then
    add("FAIL", "Faction rewards", str(fr))
  else
    local facs, items, vendors, best = 0, 0, 0, nil
    for f, e in pairs(fr.byFaction) do
      facs, items, vendors = facs + 1, items + #e.items, vendors + #e.vendors
      if #e.vendors > 0 and (not best or #e.items > #fr.byFaction[best].items) then best = f end
    end
    add(facs > 0 and "PASS" or "FAIL", "Faction rewards", facs .. " factions, " .. items .. " items, " .. vendors .. " quartermasters")
    if best then
      local e = fr.byFaction[best]
      local ok1, _, fn = pcall(ns.Describe, "faction", best, true)
      local secR, secV = ok1 and findSec(fn, "frewards"), ok1 and findSec(fn, "fvendors")
      local ok2, _, inodes = pcall(ns.Describe, "item", e.items[1], true)
      local ok3, _, nnodes = pcall(ns.Describe, "npc", e.vendors[1], true)
      local irep, nqm = ok2 and findSec(inodes, "irep"), ok3 and findSec(nnodes, "nqm")
      add(secR and secV and irep and nqm and "PASS" or "FAIL", "Reputation links",
        ns.Data:Name("faction", best) .. ": rewards " .. tostring(secR and secR.count) .. ", quartermasters "
        .. tostring(secV and secV.count) .. "; item " .. e.items[1] .. " links it: " .. tostring(irep ~= nil)
        .. "; vendor " .. ns.Data:Name("npc", e.vendors[1]) .. " links it: " .. tostring(nqm ~= nil))
    end
  end
  -- Recipes <-> items, read from the game in slices.
  whenReady(function() return ns.Data:RecipeIndex() end, 8, function(idx)
    if not idx then return add("WARN", "Recipe index", "still reading after 8s") end
    if not idx.api then return add("WARN", "Recipe index", "C_TradeSkillUI.GetRecipeSchematic missing: no crafted-with / reagent-in links") end
    local outs, reag = 0, 0
    for _ in pairs(idx.byOutput) do outs = outs + 1 end
    for _ in pairs(idx.byReagent) do reag = reag + 1 end
    add(idx.read > 0 and outs > 0 and "PASS" or "FAIL", "Recipe index",
      idx.read .. " of " .. idx.spells .. " recipes read, " .. outs .. " made items, " .. reag .. " reagents")
    local out = idx.output[s.spell]
    local r1 = (ns.Reagents(s.spell) or {})[1]
    local inUsed = false
    for _, sp in ipairs(r1 and idx.byReagent[r1.item] or {}) do
      if sp == s.spell then inUsed = true end
    end
    add(out and inUsed and "PASS" or "WARN", "Recipe " .. s.spell .. " cross-links",
      "makes " .. str(out and ns.Data:Name("item", out)) .. ", reagent " .. str(r1 and ns.Data:Name("item", r1.item))
      .. " lists it: " .. tostring(inUsed))
    if out then
      local ok, _, made = pcall(ns.Describe, "item", out, true)
      local sec = ok and findSec(made, "icraft")
      add(sec and "PASS" or "FAIL", "Item page: crafted with", ns.Data:Name("item", out) .. ": "
        .. (sec and (sec.count .. " recipe(s)") or "missing"))
    end
  end)
end

-- 0.13.0: vendor reputation items, reputation bars, quest states, empty
-- list hints, zone levels; and a report of what the data is missing.
local stRepTree, stRepBar, stEmptyTree -- reused between runs
local function v013Checks(s)
  section("0.13.0: vendor reputation items, reputation bars, quest states, hints")

  -- The tooltip line that says what reputation a vendor item needs.
  local fmt = type(_G.ITEM_REQ_REPUTATION) == "string" and _G.ITEM_REQ_REPUTATION or "Requires %s - %s"
  local sampleName = ns.Questie.FactionName(72)
  local standing = _G.FACTION_STANDING_LABEL6 or "Honored"
  local line = fmt:gsub("%%%d?%$?s", sampleName, 1):gsub("%%%d?%$?s", standing, 1)
  local fid, rank = ns.Data:ParseRepLine(line)
  add(fid == 72 and rank == 5 and "PASS" or "FAIL", "Reputation line read from tooltips",
    "'" .. line .. "' -> faction " .. str(fid) .. ", standing " .. str(rank))
  local st = ns.Data:RepScanState()
  local scan = ns.Data:RepScanData() or {}
  local found = 0
  for _, e in pairs(scan) do
    if type(e) == "table" then found = found + 1 end
  end
  local repSection = ns.Cache.root and ns.Cache.root.sections.rep
  add("INFO", "Vendor items read for reputation",
    (st.running and ("reading: " .. st.done .. " of " .. st.total) or "idle") .. ", " .. found .. " need a reputation"
    .. (type(repSection) == "table" and repSection.complete and " (all vendor items read)" or ""))
  for _, l in ipairs(ns.Cache:Report()) do add("INFO", "Local cache", l) end
  local pre = ns.Data:PreloadState()
  local warm = ns.Data:WarmUpState()
  add(#(warm.errors or {}) > 0 and "WARN" or "INFO", "First-open warm-up",
    (warm.running and ("running: " .. warm.label .. " (" .. warm.step .. "/" .. warm.total .. ")"))
    or (warm.done and "done" or "not started (opens with the window)")
    .. (#(warm.errors or {}) > 0 and (": " .. table.concat(warm.errors, "; ")) or ""))
  add("INFO", "Item preload", (pre.total == 0 and "not started yet (after the warm-up)")
    or ((pre.running and "running: " or (pre.done and "done: " or "finishing: ")) .. (pre.asked + pre.cached) .. " of " .. pre.total
      .. " (" .. pre.cached .. " already loaded, " .. pre.asked .. " asked for)"))
  local unresolved = {}
  for _, e in pairs(scan) do
    if type(e) == "table" and (tonumber(e[1]) or 0) <= 0 and e[3] and not ns.Data:FactionIdByName(e[3]) then
      unresolved[e[3]] = true
    end
  end
  local un = {}
  for k in pairs(unresolved) do un[#un + 1] = k end
  if #un > 0 then add("WARN", "Reputation names not matched to a faction", table.concat(un, ", ")) end
  -- The mount journal may not be ready right after login: wait for it.
  whenReady(function()
    local m = ns.Data:FactionRewards().mounts
    return m and m.mounts > 0 and m
  end, 8, function(ms)
    ms = ms or ns.Data:FactionRewards().mounts
    add(ms and ms.matched > 0 and "PASS" or "FAIL", "Vendor mounts as faction rewards", ms and (ms.vendor .. " vendor items, "
      .. ms.mounts .. " mounts in the journal, " .. ms.matched .. " matched to a faction"
      .. (#ms.sample > 0 and (" (" .. table.concat(ms.sample, ", ") .. ")") or "")) or "no count")
  end)
  -- Mounts: what their tooltips say, and who sells them.
  for _, mid in ipairs(SAMPLE.mounts) do
    whenItemLoaded(mid, function(loaded)
      local lines = ns.TipLines("GetItemByID", mid, "SetHyperlink", "item:" .. mid)
      local req, fidM = {}, nil
      for i = 2, #lines do
        local t = lines[i][1]
        if t:find("Requires") or t:find(" %- ") then req[#req + 1] = plain(t) end
        local f2 = ns.Data:ParseRepLine(t)
        if f2 then fidM = f2 end
      end
      local sellers = ns.Data:Relation("vend").byKey[mid] or {}
      local jname = "none"
      if C_MountJournal and C_MountJournal.GetMountFromItem then
        local okM, mjid = pcall(C_MountJournal.GetMountFromItem, mid)
        local okN, mn = pcall(C_MountJournal.GetMountInfoByID, okM and mjid or 0)
        if okM and mjid then jname = tostring(okN and mn or ("mount " .. mjid)) end
      end
      local fr = ns.Data:FactionRewards().item[mid]
      add((fidM or fr) and "PASS" or (loaded and "WARN" or "INFO"), "Mount " .. mid .. " " .. ns.Data:Name("item", mid),
        "journal: " .. jname .. "; tooltip: " .. (#req > 0 and table.concat(req, " | ") or "no Requires line") .. "; sold by " .. #sellers
        .. "; in rewards: " .. (fr and (ns.Data:Name("faction", fr.faction) .. " " .. str(ns.Data.StandingName(fr.rank))) or "no"))
    end)
  end

  -- Your standing as a bar.
  local met
  for _, id in ipairs({ 72, 76, 47, 68, 69, 81, 54, 530, 21 }) do
    if ns.Progress.RepInfo(id) then met = id break end
  end
  if met then
    local r = ns.Progress.RepInfo(met)
    add(r.reaction >= 1 and r.reaction <= 8 and r.frac >= 0 and r.frac <= 1 and "PASS" or "FAIL", "Your reputation",
      ns.Data:Name("faction", met) .. ": " .. r.label .. " " .. r.value .. " / " .. r.max .. " (" .. math.floor(r.frac * 100) .. "%)")
    stRepBar = stRepBar or ns.RepBar(getHolder(), 200, 15)
    stRepBar:SetPoint("BOTTOMLEFT")
    stRepBar:SetRep(r)
    local c = ns.Progress.StandingColor(r.reaction)
    add(stRepBar:IsShown() and stRepBar.fill:GetWidth() >= 1 and "PASS" or "FAIL", "Reputation bar",
      "fill " .. math.floor(stRepBar.fill:GetWidth()) .. " of 198 px, colour " .. string.format("%.2f %.2f %.2f", c[1], c[2], c[3])
      .. ", text '" .. str(stRepBar.text:GetText()) .. "'")
    stRepBar:Hide()
    stRepTree = stRepTree or ns.TreeList(getHolder(), {})
    stRepTree:SetSize(400, 100)
    stRepTree:Show()
    stRepTree:SetNodes({ { key = "st:rep", label = "rep", kind = "faction", id = met, rep = r } })
    local row = stRepTree.rows[1]
    add(row and row.rep and row.rep:IsShown() and "PASS" or "FAIL", "Factions list row shows the bar",
      row and row.rep and "bar on the row" or "no bar")
    stRepTree:Hide()
  else
    add("WARN", "Your reputation", "no faction met among the main cities (can't test the bar)")
  end
  local hated, exalted = ns.Progress.StandingColor(1), ns.Progress.StandingColor(8)
  add(hated[1] > hated[2] and exalted[2] > exalted[1] and "PASS" or "FAIL", "Standing colours red to green",
    string.format("hated %.2f %.2f %.2f, exalted %.2f %.2f %.2f", hated[1], hated[2], hated[3], exalted[1], exalted[2], exalted[3]))

  -- Quest states.
  local stateCounts = {}
  for _, q in ipairs(ns.Data:BuildQuestIndex() or {}) do
    local qs = ns.Progress.QuestState(q.id, q)
    stateCounts[qs] = (stateCounts[qs] or 0) + 1
  end
  local inLog = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and select(2, pcall(C_QuestLog.GetNumQuestLogEntries))
  local parts = {}
  for _, k in ipairs({ "done", "active", "available", "locked", "high" }) do parts[#parts + 1] = k .. " " .. (stateCounts[k] or 0) end
  add((stateCounts.available or 0) + (stateCounts.done or 0) > 0 and "PASS" or "FAIL", "Quest states", table.concat(parts, ", ")
    .. (inLog and ("; quest log has " .. tostring(inLog) .. " lines (with headers)") or ""))
  add("INFO", "Quest " .. s.quest .. " for you", str(ns.Progress.QuestStateText(ns.Progress.QuestState(s.quest))))

  -- An empty list says why.
  stEmptyTree = stEmptyTree or ns.TreeList(getHolder(), {})
  stEmptyTree:SetSize(300, 100)
  stEmptyTree:Show()
  stEmptyTree:SetNodes({})
  stEmptyTree:SetEmpty(ns.ListHint("zzzz"))
  local fs = stEmptyTree.emptyFs
  add(fs and fs:IsShown() and "PASS" or "FAIL", "Empty list hint", fs and plain(fs:GetText()):gsub("\n", " / ") or "none")
  stEmptyTree:Hide()
end


-- 0.14.0: the Classes and Trainers tabs.
-- 0.15.1: item sets from the game, item spells, shared appearances, and
-- the racial mounts without the test vendors' copies.
local function v0151Checks()
  section("0.15.1: Item sets, item spells, appearances")
  local sets = ns.Data:ItemSets()
  local n, pieces = 0, 0
  for _, s in pairs(sets) do
    n = n + 1
    pieces = pieces + #s.items
  end
  add(n > 0 and ns.Data.setsFromClient and "PASS" or (n > 0 and "WARN" or "FAIL"), "Item sets",
    n .. " sets, " .. pieces .. " pieces, from " .. (ns.Data.setsFromClient and "the game (C_LootJournal)" or "ForeverDB tset"))
  local set = ns.Data:SetOfItem(10399)
  local s = set and ns.Data:ItemSet(set)
  add(s and "PASS" or "FAIL", "Blackened Defias Armor's set", s and (s.name .. " (" .. set .. "), " .. #s.items .. " pieces") or "none")
  local bonus, ready = ns.Data:SetBonuses(set or 0)
  add(ready and #bonus > 0 and "PASS" or "WARN", "Set bonuses from the tooltip",
    ready and (#bonus .. " lines" .. (bonus[1] and (": " .. bonus[1][1]) or "")) or "piece still loading")
  local sp = ns.ItemSpell(118)
  add(sp and "PASS" or "WARN", "Item spell", "Minor Healing Potion -> " .. str(sp) .. (sp and (" " .. ns.Data.SpellName(sp)) or ""))
  local same = ns.SameAppearance(25)
  add(#same > 0 and "PASS" or "WARN", "Same appearance", "Worn Shortsword shares its look with " .. #same .. " item(s)"
    .. (same[1] and (": " .. same[1]) or ""))
  whenReady(function()
    return ns.SpellDescription(133)
  end, 3, function(desc)
    add(desc and "PASS" or "WARN", "Spell description", desc and desc:sub(1, 60) or "none yet")
  end)
  local hogSpells = ns.Data:NpcSpells(448)
  add(#hogSpells > 0 and "PASS" or "WARN", "NPC abilities (448)", #hogSpells .. " spells")
  local anvilFocus = ns.Data:ObjectFocus(1752)
  add(anvilFocus and "PASS" or "WARN", "Object focus (1752)", anvilFocus or "none")
  -- Racial mounts: one per mount, none from the test vendors.
  local FR = ns.Data:FactionRewards()
  local sw = FR.byFaction[72]
  local names, dup = {}, 0
  for _, item in ipairs(sw and sw.items or {}) do
    local nm = ns.Data:Name("item", item)
    if names[nm] then dup = dup + 1 end
    names[nm] = true
  end
  add(dup == 0 and "PASS" or "FAIL", "Stormwind rewards without duplicates",
    (sw and #sw.items or 0) .. " items, " .. dup .. " repeated names")
  -- 0.15.2 Needed for: Tough Wolf Meat (750) is collected for Wolves Across
  -- the Border (33), 8 of them.
  local okN, need = pcall(ns.Data.ItemNeededFor, ns.Data, 750)
  local q33
  for _, e in ipairs(okN and need or {}) do
    if e.quest == 33 then q33 = e end
  end
  add(q33 and q33.count == 8 and "PASS" or (q33 and "WARN" or "FAIL"), "Needed for: Tough Wolf Meat",
    okN and (#need .. " quest(s); quest 33 " .. (q33 and ("needs " .. str(q33.count)) or "missing")) or str(need))
  local nIdx, nAmt, nAll = 0, 0, 0
  for item in pairs(ns.Data:QuestCollectIndex()) do
    nIdx = nIdx + 1
    if nIdx <= 40 then
      for _, e in ipairs(ns.Data:ItemNeededFor(item)) do
        nAll = nAll + 1
        if e.count or e.how == "source" then nAmt = nAmt + 1 end
      end
    end
  end
  add(nIdx > 0 and "PASS" or "FAIL", "Needed for: amounts",
    nIdx .. " items are quest objectives; amount known for " .. nAmt .. " of " .. nAll .. " quests on a sample of 40 items")
end

local function v014Checks()
  section("0.14.0: Classes and Trainers tabs")
  local okC, CS = pcall(ns.Data.ClassSpells, ns.Data)
  if not okC then return add("FAIL", "Class abilities", str(CS)) end
  local parts, total = {}, 0
  for _, c in ipairs(ns.Data.CLASSES) do
    local e = CS.byClass[c.id]
    local n = e and e.count or 0
    total = total + n
    local trees = {}
    for _, tr in ipairs(e and e.trees or {}) do trees[#trees + 1] = #tr.abilities end
    parts[#parts + 1] = c.name .. " " .. n .. " (" .. table.concat(trees, "/") .. ")"
  end
  add(total > 0 and "PASS" or "FAIL", "Class abilities", total .. ": " .. table.concat(parts, ", "))
  local fb = CS.ability[133]
  add(fb and fb.class == 8 and "PASS" or "FAIL", "Fireball is a Mage ability",
    fb and (fb.name .. ", " .. #fb.ranks .. " ranks, first at level " .. str(fb.level)) or "not found")
  local lv = ns.Data.SpellLevel(133)
  add(lv and "PASS" or "WARN", "Level an ability is learned at",
    lv and ("Fireball (133): " .. lv .. "; " .. (ns.Data.SpellRank(133) or "no rank text")) or
    "the client has no GetSpellLevelLearned: abilities are sorted by id, trainers aren't filtered by level")
  local mount = CS.ability[33388] or CS.ability[33391]
  add(not mount and "PASS" or "FAIL", "Riding and other non-class skills stay out", mount and "a riding spell got in" or "none in the list")

  local ct = ns.Data:ClassTrainers()
  local tparts, tt = {}, 0
  for _, c in ipairs(ns.Data.CLASSES) do
    local n = #(ct[c.id] or {})
    tt = tt + n
    tparts[#tparts + 1] = c.name .. " " .. n
  end
  add(tt > 0 and "PASS" or "FAIL", "Class trainers", tt .. ": " .. table.concat(tparts, ", "))
  local first
  for _, list in pairs(ct) do
    first = list[1]
    if first then break end
  end
  if first then
    local ok, _, nodes = pcall(ns.Describe, "npc", first, true)
    local sec
    for _, n in ipairs(ok and nodes or {}) do
      if n.key == "s:cteaches" then sec = n end
    end
    add(sec and sec.count > 0 and "PASS" or "FAIL", "Class trainer page lists abilities",
      ns.Data:Name("npc", first) .. " (up to " .. str(ns.Data:TrainerCap(first)) .. "): "
      .. (sec and (sec.count .. " abilities") or "none"))
  end
  add(ns.EntryTabFor("spell", 133) == ns.Classes and ns.EntryTabFor("spell", 2387) == ns.Professions and "PASS" or "FAIL",
    "Spell links open on their tab", "Fireball -> " .. (ns.EntryTabFor("spell", 133) == ns.Classes and "Classes" or "other")
    .. ", Linen Cloak -> " .. (ns.EntryTabFor("spell", 2387) == ns.Professions and "Professions" or "other"))
  local spf = ns.Data:Table("spf")
  local wm = 0
  for _ in pairs(spf and type(spf.WeaponMasters) == "table" and spf.WeaponMasters or {}) do wm = wm + 1 end
  add("INFO", "Weapon masters", tostring(wm))
  add("INFO", "Tabs built", "Classes " .. (rawget(ns.Classes or {}, "tree") and "yes" or "not yet")
    .. ", Trainers " .. (rawget(ns.Trainers or {}, "tree") and "yes" or "not yet") .. " (a tab builds when first opened)")
end
-- What ForeverDB is missing, so it can be filled in: counts and a few ids.
local function dataGaps()
  section("Data gaps")
  local D = ns.Data
  local function report(name, n, total, ids, note)
    add("INFO", name, n .. " of " .. total .. (#ids > 0 and (" (e.g. " .. table.concat(ids, " ") .. ")") or "")
      .. (note and ("; " .. note) or ""))
  end
  local function sample(ids, id)
    if #ids < 6 then ids[#ids + 1] = tostring(id) end
  end
  -- Items: no name or no icon in the library (the game may still know them).
  local noName, noIcon, items, nn, ni = 0, 0, 0, {}, {}
  for k, r in pairs(D:Table("item") or {}) do
    items = items + 1
    if type(r) == "table" then
      if type(r.name or r[1]) ~= "string" then noName = noName + 1 sample(nn, k) end
      if not (r.icon or r[8]) then noIcon = noIcon + 1 sample(ni, k) end
    end
  end
  report("Items without a name", noName, items, nn, "hidden from lists unless Options shows all")
  report("Items without an icon", noIcon, items, ni, "the game fills most once the item loads")
  -- Quests: no zone, no one who gives them.
  local qs, noZone, noGiver, qz, qg = 0, 0, 0, {}, {}
  for _, q in ipairs(D:BuildQuestIndex() or {}) do
    qs = qs + 1
    if not (type(q.zone) == "number" and q.zone > 0) then noZone = noZone + 1 sample(qz, q.id) end
    local qq = q.questie
    if #(q.giver or {}) == 0 and not (qq and (#qq.startObjects > 0 or #qq.startItems > 0)) then
      noGiver = noGiver + 1
      sample(qg, q.id)
    end
  end
  report("Quests without a zone", noZone, qs, qz)
  report("Quests with no giver, object or item that starts them", noGiver, qs, qg)
  -- NPCs and objects: no spawn position, no level.
  local spw = D:Table("spw") or {}
  local npcs, noSpawn, noLevel, ns1, nl = 0, 0, 0, {}, {}
  for k, r in pairs(D:Table("npc") or {}) do
    npcs = npcs + 1
    local id = tonumber(k)
    if id and not spw["c" .. id] then noSpawn = noSpawn + 1 sample(ns1, id) end
    if type(r) == "table" and (tonumber(r.minLv or r[3]) or 0) <= 0 then noLevel = noLevel + 1 sample(nl, k) end
  end
  report("NPCs without a spawn position", noSpawn, npcs, ns1, "no map pin, location unknown")
  report("NPCs without a level", noLevel, npcs, nl)
  local objs, oNo, os1 = 0, 0, {}
  for k in pairs(D:Table("obj") or {}) do
    objs = objs + 1
    local id = tonumber(k)
    if id and not spw["o" .. id] then oNo = oNo + 1 sample(os1, id) end
  end
  report("Objects without a spawn position", oNo, objs, os1)
  -- Zones, dungeons, factions.
  local zs, zNo, zn = 0, 0, {}
  for _, z in ipairs(D:ZoneList()) do
    zs = zs + 1
    if not D:ZoneLevels(z.ui) then zNo = zNo + 1 sample(zn, z.name) end
  end
  report("Zones without a level range", zNo, zs, zn)
  local ds, dNo, dn = 0, 0, {}
  for _, d in ipairs(D:Dungeons()) do
    ds = ds + 1
    if (d.maxLevel or 0) <= 0 then dNo = dNo + 1 sample(dn, d.name) end
  end
  report("Dungeons without a level range", dNo, ds, dn)
  local fs, fNo, fn = 0, 0, {}
  for id in pairs(D:FactionQuests()) do
    fs = fs + 1
    if D:FactionName(id) == "Faction " .. id then fNo = fNo + 1 sample(fn, id) end
  end
  report("Factions without a name", fNo, fs, fn, "add them to Questie.lua FACTION_NAMES")
end
-- 0.9.0: quest text, reagents, prices, UI language.
-- 0.10.8: the wider inspect shortcut, the new tabs, pins, dungeon search.
local function v108Checks()
  section("0.10.8: inspect shortcut, new tabs, pins")
  anyApi("Tooltip data", { "GameTooltip.GetPrimaryTooltipData", "GameTooltip.GetTooltipData" }, false,
    "the shortcut falls back to the item and unit accessors")
  local TDT = Enum and Enum.TooltipDataType
  local types = {}
  for _, k in ipairs({ "Item", "Unit", "Object", "Quest" }) do
    types[#types + 1] = k .. "=" .. (TDT and TDT[k] ~= nil and str(TDT[k]) or "missing")
  end
  add(TDT and "PASS" or "WARN", "Tooltip data types", table.concat(types, ", "))
  api("TooltipDataProcessor.AddTooltipPostCall", false, "the tooltip hint uses the old tooltip events instead")
  anyApi("Bag slot item", { "C_Container.GetContainerItemID" }, false, "bag slots go by tooltip only")
  anyApi("Quest log entry", { "C_QuestLog.GetInfo", "GetQuestLogTitle" }, false, "quest log rows go by questID only")
  anyApi("Reputation row", { "C_Reputation.GetFactionDataByIndex", "GetFactionInfo" }, false, "reputation rows not found")
  api("C_Map.GetMapInfoAtPosition", false, "the world map opens the shown map, not the zone under the cursor")
  local wm = rawget(_G, "WorldMapFrame")
  add(wm and wm.ScrollContainer and wm.ScrollContainer.GetNormalizedCursorPosition and "PASS" or "WARN",
    "World map cursor", (wm and wm.ScrollContainer) and "ScrollContainer found" or "no WorldMapFrame.ScrollContainer")
  local mc = rawget(_G, "MinimapCluster")
  local zt = (mc and (mc.ZoneTextButton or mc.ZoneText)) or rawget(_G, "MinimapZoneTextButton")
  local ztName = zt and zt.GetName and zt:GetName() or (zt and "unnamed frame")
  add(zt and "PASS" or "WARN", "Minimap zone text", zt and str(ztName) or "not found")
  api("GetQuestID", false, "the quest window opens its NPC instead of the quest")
  local P = ns.InspectParse
  if P then
    local k1, i1 = P.link("|cffffffff|Hitem:2589::::::::::::::|h[Linen Cloth]|h|r")
    local k2, i2 = P.link("|cffffff00|Hquest:176:10|h[Wanted]|h|r")
    add((k1 == "item" and i1 == 2589 and k2 == "quest" and i2 == 176) and "PASS" or "FAIL", "Link parser",
      str(k1) .. " " .. str(i1) .. ", " .. str(k2) .. " " .. str(i2))
  else
    add("FAIL", "Link parser", "ns.InspectParse missing")
  end

  for _, t in ipairs({ { "zones", ns.ZonesTab }, { "factions", ns.FactionsTab } }) do
    local B = t[2]
    if not (B and ns.Window.tabs[t[1]]) then
      add("FAIL", "Tab " .. t[1], "not registered")
    else
      local ok, nodes, shown = pcall(B.spec.nodes, "", B)
      if not ok then
        add("FAIL", "Tab " .. t[1], str(nodes))
      elseif not nodes then
        add("INFO", "Tab " .. t[1], "still loading (factions wait for the search list)")
      else
        local groups = {}
        for _, g in ipairs(nodes) do groups[#groups + 1] = g.label .. " " .. (g.count or 0) end
        add(shown > 0 and "PASS" or "WARN", "Tab " .. t[1], shown .. " entries: " .. table.concat(groups, ", "))
      end
    end
  end
  add("INFO", "Favorites", tostring(#(ns.db.pins or {})))
  local on, off = ns.AtlasInfo("auctionhouse-icon-favorite"), ns.AtlasInfo("auctionhouse-icon-favorite-off")
  add((on and off) and "PASS" or "INFO", "Favorite star art", (on and off)
    and ("auctionhouse-icon-favorite " .. str(on.width) .. "x" .. str(on.height))
    or "Auction House star missing; the raid star icon is used")
  local hasDungeon = false
  for _, k in ipairs(ns.Data.SEARCH_KINDS) do
    if k == "dungeon" then hasDungeon = true end
  end
  add(hasDungeon and "PASS" or "FAIL", "Search finds dungeons", hasDungeon and "yes" or "no")
  add(ns.db.tipHint == false and "INFO" or "PASS", "Tooltip hint", ns.db.tipHint == false and "off" or "on")
end

-- What the data holds for the next features (planning, no behaviour).
local function nextDataChecks()
  section("Data for the next features")
  local D = ns.Data
  local function size(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
  end

  -- Zone level ranges (0.13: the client has none for Forever's maps, so
  -- they come from each zone's quests, else its NPCs).
  local withLv, total, sample, from = 0, 0, {}, {}
  for _, z in ipairs(D:ZoneList()) do
    total = total + 1
    local lo, hi, src = D:ZoneLevels(z.ui)
    if lo then
      withLv = withLv + 1
      from[src] = (from[src] or 0) + 1
      if #sample < 4 then sample[#sample + 1] = z.name .. " " .. lo .. "-" .. hi end
    end
  end
  local srcs = {}
  for k, v in pairs(from) do srcs[#srcs + 1] = k .. " " .. v end
  add(withLv >= total * 0.8 and "PASS" or "WARN", "Zone levels",
    withLv .. " of " .. total .. " zones (from " .. table.concat(srcs, ", ") .. ")"
    .. (#sample > 0 and (": " .. table.concat(sample, ", ")) or ""))
  local dl = 0
  for _, d in ipairs(D:Dungeons()) do
    if (d.maxLevel or 0) > 0 then dl = dl + 1 end
  end
  add("INFO", "Dungeon levels", dl .. " of " .. #D:Dungeons() .. " instances have a level range")

  -- Faction rewards: AtlasLoot Forever's Factions module, else item minFaction.
  local AL = rawget(_G, "AtlasLoot")
  local idb = type(AL) == "table" and AL.ItemDB
  local FM = "AtlasLootClassic_Factions"
  if type(idb) == "table" and type(idb.Storage) == "table" then
    if not idb.Storage[FM] and not (InCombatLockdown and InCombatLockdown()) then
      if type(AL.Loader) == "table" and AL.Loader.LoadModule then pcall(AL.Loader.LoadModule, AL.Loader, FM) end
      if not idb.Storage[FM] and C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, FM) end
    end
    local store = idb.Storage[FM]
    if type(store) == "table" then
      local facs, items, ids = 0, 0, {}
      for _, c in pairs(store) do
        if type(c) == "table" and tonumber(c.FactionID) and type(c.items) == "table" then
          facs = facs + 1
          if #ids < 12 then ids[#ids + 1] = tostring(c.FactionID) end
          for _, tier in ipairs(c.items) do
            for _, set in pairs(type(tier) == "table" and tier or {}) do
              if type(set) == "table" then
                for _, e in ipairs(set) do
                  if type(e) == "table" and type(e[2]) == "number" then items = items + 1 end
                end
              end
            end
          end
        end
      end
      add(facs > 0 and "PASS" or "WARN", "AtlasLoot faction rewards",
        facs .. " factions, " .. items .. " items (ids " .. table.concat(ids, " ") .. ")")
    else
      add("WARN", "AtlasLoot faction rewards", FM .. " did not load")
    end
  else
    add("INFO", "AtlasLoot faction rewards", "AtlasLoot not loaded")
  end
  local it, mf, mfs = D:Table("item"), 0, {}
  for _, r in pairs(it or {}) do
    local f = type(r) == "table" and tonumber(r.minFaction or r[13])
    if f and f > 0 then
      mf = mf + 1
      mfs[f] = true
    end
  end
  add("INFO", "Item minFaction (ForeverDB)", mf .. " items, " .. size(mfs) .. " factions")

  -- Vendors: quartermasters by their title.
  local npcT, vend = D:Table("npc"), D:Table("vend")
  local qm, qmItems, subs = 0, 0, {}
  for k, r in pairs(npcT or {}) do
    local sub = type(r) == "table" and (r.sub or r[2])
    if type(sub) == "string" and (sub:find("Quartermaster") or sub:find("Supplies")) then
      qm = qm + 1
      local v = vend and (vend[k] or vend[tonumber(k) or 0])
      if type(v) == "table" then qmItems = qmItems + #v end
      if #subs < 4 then subs[#subs + 1] = sub end
    end
  end
  add("INFO", "Quartermasters", qm .. " NPCs selling " .. qmItems .. " items (" .. table.concat(subs, "; ") .. ")")
  add("INFO", "Vendors", size(vend) .. " NPCs with a vendor list")

  -- Fishing and objects.
  add(size(D:Table("fish")) > 0 and "PASS" or "INFO", "Fishing loot", size(D:Table("fish")) .. " zones (ForeverDB fish)")
  local objT = D:Table("obj")
  local herbNames, nodes, chests, herbs = {}, 0, 0, 0
  for _, r in pairs(it or {}) do
    if type(r) == "table" and tonumber(r.class or r[5]) == 7 and tonumber(r.subclass or r[6]) == 9 then
      local n = r.name or r[1]
      if type(n) == "string" then herbNames[n] = true end
    end
  end
  for _, r in pairs(objT or {}) do
    local n = type(r) == "table" and r[1] or r
    if type(n) == "string" then
      if n:find("Vein") or n:find("Deposit") then nodes = nodes + 1
      elseif n:find("Chest") or n:find("Strongbox") or n:find("Coffer") or n:find("Footlocker") then chests = chests + 1
      elseif herbNames[n] then herbs = herbs + 1 end
    end
  end
  add("INFO", "Objects by name", size(objT) .. " objects: " .. nodes .. " mining nodes, " .. herbs .. " herbs, "
    .. chests .. " chests (named like them), " .. size(D:Table("odrop")) .. " with loot")

  -- Spells: what the client and the data offer.
  anyApi("Spell book", { "C_SpellBook.GetNumSpellBookSkillLines", "GetNumSpellTabs" }, false)
  anyApi("Spell info", { "C_Spell.GetSpellInfo", "GetSpellInfo" }, false)
  anyApi("Talents", { "GetNumTalentTabs", "C_ClassTalents.GetActiveConfigID" }, false)
  local trainClasses = {}
  for k in pairs(D:Table("train") or {}) do trainClasses[#trainClasses + 1] = tostring(k) end
  table.sort(trainClasses)
  add("INFO", "Trainer data", size(D:Table("sla")) .. " profession abilities, class trainers for: "
    .. (#trainClasses > 0 and table.concat(trainClasses, ", ") or "none"))
end

local function v09Checks(s)
  section("Quest text, reagents, prices")
  local okFull = ns.Data:LoadFull()
  add(okFull and "PASS" or "WARN", "Full data library (quest text)", okFull and "loaded" or "not loaded: no quest descriptions")
  local qt = ns.Data:QuestText(s.quest)
  add(qt and qt.description and "PASS" or "WARN", "Quest " .. s.quest .. " text",
    qt and qt.description and (#qt.description .. " characters of description") or "none")
  local reag = ns.Reagents(2963)
  local parts = {}
  for _, r in ipairs(reag) do parts[#parts + 1] = r.count .. "x " .. ns.Data:Name("item", r.item) end
  add(#reag > 0 and "PASS" or "WARN", "Reagents of Bolt of Linen Cloth (2963)", #reag > 0 and table.concat(parts, ", ")
    or "none: the game may only know reagents of recipes this character has seen")
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local sell = getInfo and select(12, pcall(getInfo, s.weapon)) or nil
  if type(sell) == "number" then
    add("PASS", "Sell price of item " .. s.weapon, sell .. " copper")
  else
    -- Not a fault: the client had not loaded the item yet. Ask for it so the
    -- next run has it.
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, s.weapon) end
    add("INFO", "Sell price of item " .. s.weapon, "item not loaded yet (requested, run again)")
  end
  add("INFO", "Addon language", (GetLocale and GetLocale() or "?") .. ": \"Items\" reads \"" .. ns.T("Items") .. "\"")
end

local function pageChecks()
  section("Zone, faction and item set pages")
  local z = ns.Data:Zone(1429)
  if z then
    local c = ns.Data:ZoneContents(1429)
    add(#c.quests > 0 and "PASS" or "FAIL", "Zone " .. z.name, #c.quests .. " quests, " .. #c.npcs .. " NPCs, "
      .. #c.objects .. " objects (area " .. str(z.area) .. ")")
  else
    add("FAIL", "Zone 1429 (Elwynn Forest)", "not found in umaa / umap")
  end
  local fq, n = ns.Data:FactionQuests(), 0
  for _ in pairs(fq) do n = n + 1 end
  add(n > 0 and "PASS" or (ns.Questie:Available() and "FAIL" or "WARN"), "Factions with quest reputation",
    n .. (ns.Questie:Available() and "" or " (needs the Questie database)"))
  local sets = 0
  for _ in pairs(ns.Data:ItemSets()) do sets = sets + 1 end
  add(sets > 0 and "PASS" or "WARN", "Item sets", sets .. " in ForeverDB")
  local rs = ns.Data:RecipeSpells()[197] or {}
  for _, r in ipairs(rs) do
    if r.id == 2963 then -- Bolt of Linen Cloth: 25 / 50
      add((r.yellowAt == 25 and r.greyAt == 50) and "PASS" or "WARN", "Recipe colours (Bolt of Linen Cloth)",
        "yellow " .. r.yellowAt .. ", green " .. math.floor((r.yellowAt + r.greyAt) / 2) .. ", grey " .. r.greyAt)
    end
  end
end


-- ---------------------------------------------------------------------------
-- 0.16: portraits while scrolling, the path that crashed the game (a model
-- asked to zoom before its creature had loaded). A real NPC list (the same
-- TreeList and PortraitPool the NPCs tab uses) is built out of sight and
-- scrolled from code.
--
-- Normal selftest: only NPCs whose display id is known (flat portraits, no
-- 3D models), a few steps: does a portrait follow its NPC instead of being
-- redrawn?
-- Stress (/archivum selftest stress): hundreds of NPCs, seen and never seen,
-- fast scrolling with jumps and pauses. Every portrait model is guarded while
-- it runs: a zoom or freeze on a model with nothing loaded is blocked and
-- counted (FAIL) instead of reaching the game.

local GUARDED = { "SetPortraitZoom", "FreezeAnimation", "SetAnimation", "SetPaused", "SetCamDistanceScale" }

local function portraitChecks(_, hard)
  section(hard and "Stress: NPC portraits while scrolling" or "Stability: NPC portraits")
  if not (ns.TreeList and ns.PortraitPool and ns.NpcPortrait) then
    return add("FAIL", "Portrait pool", "missing")
  end
  local npcT = ns.Data:Table("npc")
  if type(npcT) ~= "table" then return add("WARN", "Portraits", "no NPC table loaded") end

  -- NPCs to list: normal mode only flat ones; stress mode a mix.
  local ids, known, want = {}, 0, hard and 400 or 60
  for k in pairs(npcT) do
    local id = tonumber(k)
    if id then
      local d = ns.Data:NpcDisplay(id)
      if hard or d then
        ids[#ids + 1] = id
        if d then known = known + 1 end
      end
      if #ids >= want then break end
    end
  end
  if #ids < 20 then
    return add("INFO", "Portraits", #ids .. " NPCs with a learned display id: browse the NPCs tab for a while, then run this again")
  end
  table.sort(ids)
  add("INFO", "Portrait sample", #ids .. " NPCs, " .. known .. " with a learned display id"
    .. (hard and (", " .. (#ids - known) .. " drawn as 3D models (some never seen by this client)") or ""))

  local done = startTask()
  local box = CreateFrame("Frame", nil, getHolder())
  box:SetSize(320, 24 * 14)
  box:SetPoint("BOTTOMLEFT", 0, 0)
  local okT, tree = pcall(ns.TreeList, box, { staticPortraits = true })
  if not okT or not tree then
    add("FAIL", "Test list", "could not build: " .. str(tree))
    return done()
  end
  tree:SetAllPoints()
  local nodes = {}
  for i, id in ipairs(ids) do
    nodes[i] = { key = "st:p:" .. id, label = "NPC " .. id, kind = "npc", id = id }
  end

  -- Instruments: draws and errors per portrait, guarded model calls.
  local draws, errors, lastErr, blocked, models, blockedName = 0, 0, nil, 0, 0, nil
  local function wrapPortraits()
    local pool = tree.portraits
    if not pool then return end
    for _, p in ipairs(pool.all) do
      if not p.stWrapped then
        p.stWrapped = true
        local orig = p.Draw
        p.Draw = function(me, npc)
          draws = draws + 1
          local ok, err = pcall(orig, me, npc)
          if not ok then errors, lastErr = errors + 1, err end
        end
      end
    end
  end
  if hard then
    ns.PortraitModelHook = function(m)
      models = models + 1
      for _, name in ipairs(GUARDED) do
        local orig = m[name]
        if type(orig) == "function" then
          m[name] = function(me, ...)
            local okF, fid = pcall(me.GetModelFileID, me)
            if not (okF and type(fid) == "number" and fid > 0) then
              blocked, blockedName = blocked + 1, name
              return
            end
            return orig(me, ...)
          end
        end
      end
    end
  end

  local visible
  local function show(offset)
    tree.offset = offset
    tree:Refresh()
    wrapPortraits()
  end
  -- Every shown row's portrait holds that row's NPC (drawn, or queued).
  local function rowsRight()
    local bad, shown = 0, 0
    for _, row in ipairs(tree.rows) do
      if row:IsShown() and row.entry then
        shown = shown + 1
        local id = row.entry.node.id
        local p = row.portrait
        if not (p and p:IsShown() and (p.npc == id or p.want == id)) then bad = bad + 1 end
      end
    end
    return bad, shown
  end

  local function finishTest()
    ns.PortraitModelHook = nil
    tree:Hide()
    box:Hide()
    done()
  end

  -- The steps, each after the last one's wait (seconds).
  local steps, i = {}, 0
  local mark, slow = nil, 0
  local function step(wait, fn) steps[#steps + 1] = { wait = wait, fn = fn } end
  -- Every shown row's portrait drawn for its NPC (nothing left queued).
  local function drawn()
    for _, row in ipairs(tree.rows) do
      if row:IsShown() and row.entry then
        local p = row.portrait
        if not (p and p.npc == row.entry.node.id and not p.want) then return false end
      end
    end
    return true
  end
  -- A step that waits until the list has drawn (up to 5 s: the rest of the
  -- selftest may be busy in the background), then a moment more.
  local function settle()
    steps[#steps + 1] = { wait = 0.1, fn = function() end, untilFn = drawn, limit = 5 }
  end
  local function runNext()
    if finished then return finishTest() end
    i = i + 1
    local st = steps[i]
    if not st then return finishTest() end
    local ok, err = pcall(st.fn)
    if not ok then
      add("FAIL", "Portrait test step " .. i, str(err))
      return finishTest()
    end
    if st.untilFn then
      local t0 = GetTime()
      local function poll()
        if finished then return finishTest() end
        local okU, yes = pcall(st.untilFn)
        if (okU and yes) or GetTime() - t0 > st.limit then
          if not (okU and yes) then slow = slow + 1 end
          return C_Timer.After(st.wait, keep(runNext))
        end
        C_Timer.After(0.05, keep(poll))
      end
      return poll()
    end
    C_Timer.After(st.wait, keep(runNext))
  end

  -- (A step runs its function, then waits: each count starts after the
  -- previous screen has finished drawing.)
  step(0, function()
    tree:SetNodes(nodes)
    show(0)
    visible = 0
    for _, row in ipairs(tree.rows) do if row:IsShown() then visible = visible + 1 end end
  end)
  settle()
  step(0, function() -- first screen drawn
    mark = draws
    show(1)
  end)
  settle()
  step(0, function()
    local d = draws - mark
    add(d <= 1 and "PASS" or "FAIL", "Scroll one line redraws one portrait",
      d .. " redrawn of " .. visible .. " rows (the rest moved with their NPC)")
    mark = draws
    show(0)
  end)
  settle()
  step(0, function()
    local d = draws - mark
    add(d == 0 and "PASS" or "FAIL", "Scroll back redraws none", d .. " redrawn")
    local bad, shown = rowsRight()
    add(bad == 0 and "PASS" or "FAIL", "Each row shows its own NPC", (shown - bad) .. " of " .. shown .. " rows")
  end)

  if hard then
    -- Fast scrolling: a new position every frame for ~2.5 s, with jumps.
    local frames, maxOff, during, spent
    step(0, function()
      mark = draws
      maxOff = math.max(1, #ids - visible)
      frames = 0
    end)
    local function scrollBurst(n, label)
      step(0, function()
        local f = CreateFrame("Frame")
        local left, off = n, tree.offset
        local t0, s0 = draws, GetTime()
        f:SetScript("OnUpdate", function(me)
          left = left - 1
          frames = frames + 1
          -- The list moves every frame (a pause would rightly let it draw):
          -- a jump now and then (the scroll bar dragged), else 1-3 lines,
          -- turning back at either end.
          local was = off
          if left % 25 == 0 then
            off = math.random(0, maxOff)
          else
            off = math.max(0, math.min(maxOff, off + math.random(1, 3) * (math.random(2) == 1 and -1 or 1)))
          end
          if off == was then off = (off > 0) and off - 1 or math.min(maxOff, off + 1) end
          local ok, err = pcall(show, off)
          if not ok then errors, lastErr = errors + 1, err end
          if left <= 0 then
            me:SetScript("OnUpdate", nil)
            during = (during or 0) + (draws - t0)
            spent = (spent or 0) + (GetTime() - s0)
            if label then add("INFO", label, n .. " frames") end
          end
        end)
      end)
      step(n / 20 + 0.5, function() end) -- let the burst run (20+ fps)
    end
    scrollBurst(150, nil)
    step(0, function()
      -- Below ~12 fps a single frame outlasts the pause the list waits for,
      -- and drawing between frames is right.
      local ms = frames > 0 and math.floor((spent or 0) * 1000 / frames + 0.5) or 0
      add(((during or 0) <= 3 or ms >= 80) and "PASS" or "WARN", "No drawing while the list moves",
        (during or 0) .. " portraits drawn during " .. frames .. " frames of scrolling (" .. ms .. " ms a frame)")
    end)
    step(1.5, function()
      local bad, shown = rowsRight()
      add(bad == 0 and "PASS" or "FAIL", "After fast scrolling, each row shows its own NPC", (shown - bad) .. " of " .. shown .. " rows")
    end)
    -- Scroll, stop, scroll: drawing and moving mixed, models loading meanwhile.
    for _ = 1, 6 do
      scrollBurst(12, nil)
      step(0.25, function() end)
    end
    step(2.5, function() -- unseen creatures answer within a couple of seconds
      local bad, shown = rowsRight()
      add(bad == 0 and "PASS" or "FAIL", "Scroll-stop-scroll, rows still right", (shown - bad) .. " of " .. shown .. " rows")
      add(blocked == 0 and "PASS" or "FAIL", "No model call before its creature loaded",
        blocked == 0 and (models .. " models watched, 0 early calls")
          or (blocked .. " early calls blocked (last: " .. str(blockedName) .. "): this would crash the game"))
      local pool = tree.portraits
      add("INFO", "Portraits", draws .. " drawn in all, " .. (pool and #pool.all or 0) .. " portrait frames, "
        .. models .. " 3D models made, " .. frames .. " frames scrolled")
    end)
  end

  step(0, function()
    if slow > 0 then
      add("WARN", "Portraits drawn in time", slow .. " screen(s) not finished drawing within 5 s (counts above may be off)")
    end
    add(errors == 0 and "PASS" or "FAIL", "Portrait errors", errors == 0 and "none" or (errors .. ", last: " .. str(lastErr)))
  end)
  runNext()
end
-- ---------------------------------------------------------------------------

-- mode "stress": only the client facts and the portrait stress test, which
-- takes about half a minute.
function T:Run(mode)
  if self.running then
    ns:Print("selftest is already running.")
    return
  end
  local stress = mode == "stress"
  self.running = true
  sections, cur, counts, pending, finished = {}, {}, { PASS = 0, WARN = 0, FAIL = 0 }, 0, false
  ns:Print(stress and "running the stress test (about 30 seconds, the game may stutter)..."
    or "running selftest (a few seconds)...")

  local s = {
    npc = SAMPLE.npc, quest = SAMPLE.quest, spell = SAMPLE.spell, object = SAMPLE.object,
    weapon = itemOk(SAMPLE.weapon) and SAMPLE.weapon or (pickItem(WEAPON) or SAMPLE.weapon),
    chest = itemOk(SAMPLE.chest) and SAMPLE.chest or (pickItem(CHEST) or SAMPLE.chest),
  }
  -- A recipe item for TaughtSpell: the first item whose ieff spell is a profession one.
  local ieff = ns.Data:Table("ieff")
  if ieff then
    local n = 0
    for k in pairs(ieff) do
      local id = tonumber(k)
      if id and ns.Data:TaughtSpell(id) then s.recipeItem = id break end
      n = n + 1
      if n > 4000 then break end
    end
  end

  -- Hold one task open until every check has been queued.
  local queued = startTask()
  local steps = {
    { "client", clientInfo }, { "chat", chatChecks }, { "templates", templateChecks }, { "preview", previewChecks },
    { "names and search", namesAndSearch }, { "map", mapChecks },
    { "character", progressChecks }, { "dungeons", dungeonChecks }, { "pages", pageChecks }, { "0.9 pages", v09Checks }, { "hover and pins", uiChecks },
    { "0.10.8", v108Checks }, { "section preview", sectionChecks }, { "0.12", v012Checks },
    { "0.13", v013Checks }, { "0.14", v014Checks }, { "0.15.1", v0151Checks },
    { "next data", nextDataChecks }, { "data gaps", dataGaps },
    { "portraits", function(st) portraitChecks(st, false) end },
  }
  if stress then
    steps = { { "client", clientInfo }, { "portrait stress", function(st) portraitChecks(st, true) end } }
  end
  for _, step in ipairs(steps) do
    local ok, err = pcall(step[2], s)
    if not ok then add("FAIL", "selftest step '" .. step[1] .. "' crashed", str(err)) end
  end
  local limit = stress and 60 or TIMEOUT
  C_Timer.After(limit, function()
    if not finished then
      add("WARN", "selftest", "some checks did not answer in " .. limit .. "s")
      finish()
    end
  end)
  queued()
end
