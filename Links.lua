local ADDON, ns = ...

-- Linking entries in chat (Shift-click a row, the page icon, or the Link
-- button on an Inspector page).
--
--   item, quest, recipe spell -> the game's own link; everyone can click it.
--   NPC, object               -> the game has no link for these, and the
--                                server strips hand-made |H links. We send
--                                readable text instead:
--                                    [Archivum: Hogger (NPC 448)]
--                                and a chat filter turns it back into a
--                                clickable link that opens the Inspector.
--                                Players without the addon see the text.
--
-- UNTESTED IN GAME: the "addon" link type and the SetItemRef event are used
-- as the retail client documents them.

local Links = {}
ns.Links = Links

local PREFIX = "addon:" .. ADDON .. ":"
local KIND_WORD = { npc = "NPC", object = "Object", zone = "Zone", faction = "Faction", set = "Set" }
local WORD_KIND = { npc = "npc", object = "object", zone = "zone", faction = "faction", set = "set" }
local LINK_COLOR = "ff7dc4ff"

local function isSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

-- ---------------------------------------------------------------------------
-- building links

local function hex(c)
  return string.format("ff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5))
end

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local function cachedItemLink(id)
  if not GetItemInfo then return nil end
  local ok, _, link = pcall(GetItemInfo, id)
  if ok and type(link) == "string" and not isSecret(link) then return link end
  return nil
end

local function builtItemLink(id)
  local item = ns.Data:Item(id)
  local col = ns.Quality[item and item.quality or 1] or ns.Quality[1]
  local name = item and item.name or ("Item " .. id)
  return "|c" .. hex(col) .. "|Hitem:" .. id .. "::::::::::::::|h[" .. name .. "]|h|r"
end

-- cb(link) once the client knows the item (or after a short wait).
local function itemLink(id, cb)
  local link = cachedItemLink(id)
  if link then return cb(link) end
  local done = false
  local function finish()
    if done then return end
    done = true
    cb(cachedItemLink(id) or builtItemLink(id))
  end
  if Item and Item.CreateFromItemID then
    local ok, it = pcall(Item.CreateFromItemID, Item, id)
    if ok and it and it.ContinueOnItemLoad and not (it.IsItemEmpty and it:IsItemEmpty()) then
      pcall(it.ContinueOnItemLoad, it, finish)
    end
  elseif C_Item and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
  C_Timer.After(1.5, finish)
end

local function questLink(id)
  local fns = { C_QuestLog and C_QuestLog.GetQuestLink, GetQuestLink }
  for _, fn in ipairs(fns) do
    if fn then
      local ok, link = pcall(fn, id)
      if ok and type(link) == "string" and link ~= "" and not isSecret(link) then return link end
    end
  end
  local q = ns.Data:Quest(id)
  local level = q and q.level or 0
  return "|cffffff00|Hquest:" .. id .. ":" .. level .. "|h[" .. ns.Data:Name("quest", id) .. "]|h|r"
end

local function spellLink(id)
  local fns = { C_Spell and C_Spell.GetSpellLink, GetSpellLink }
  for _, fn in ipairs(fns) do
    if fn then
      local ok, link = pcall(fn, id)
      if ok and type(link) == "string" and link ~= "" and not isSecret(link) then return link end
    end
  end
  return "|cff71d5ff|Hspell:" .. id .. ":0|h[" .. ns.Data.SpellName(id) .. "]|h|r"
end

-- The plain text sent for kinds the game cannot link.
function Links.Token(kind, id)
  return "[Archivum: " .. ns.Data:Name(kind, id) .. " (" .. KIND_WORD[kind] .. " " .. id .. ")]"
end

function Links.CanLink(kind)
  return kind == "item" or kind == "quest" or kind == "spell" or KIND_WORD[kind] ~= nil
end

-- cb(text): what goes into the chat box for an entry.
function Links.Make(kind, id, cb)
  if not id then return end
  if kind == "item" then
    itemLink(id, cb)
  elseif kind == "quest" then
    cb(questLink(id))
  elseif kind == "spell" then
    cb(spellLink(id))
  elseif KIND_WORD[kind] then
    cb(Links.Token(kind, id))
  end
end

-- ---------------------------------------------------------------------------
-- putting it in the chat box

-- True while a chat box is open for typing.
function Links.ChatOpen()
  local get = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
  if not get then return false end
  local ok, box = pcall(get)
  return ok and box ~= nil and box.IsShown and box:IsShown() or false
end

-- open: when no chat box is open, open one with the text in it (the Link
-- button); otherwise only an open box gets it (Shift-click, as in the game).
local function insertText(text, open)
  local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
  if insert then
    local ok, put = pcall(insert, text)
    if ok and put then return true end
  end
  local openChat = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
  if open and openChat then
    pcall(openChat, text)
    return true
  end
  return false
end

function Links.Insert(kind, id, open)
  if not Links.CanLink(kind) then return false end
  Links.Make(kind, id, function(text)
    if text then insertText(text, open) end
  end)
  return true
end

-- The game's "link in chat" click (Shift + left-click by default).
function Links.IsChatClick()
  if IsModifiedClick then
    local ok, v = pcall(IsModifiedClick, "CHATLINK")
    if ok then return v and true or false end
  end
  return IsShiftKeyDown() and true or false
end

-- kind, id behind a list row or an Inspector link.
function Links.FromNode(n)
  if not n then return nil end
  if n.link and n.link.kind then return n.link.kind, n.link.id end
  if n.kind == "spell" and n.spell then return "spell", n.spell end
  if n.kind and n.id then return n.kind, n.id end
  return nil
end

-- Shift-click handler for TreeList rows: true when the click was a link.
-- With no chat box open the click is an ordinary one.
function Links.TryRowLink(n)
  if not Links.IsChatClick() or not Links.ChatOpen() then return false end
  local kind, id = Links.FromNode(n)
  if not kind or not Links.CanLink(kind) then return false end
  return Links.Insert(kind, id)
end

-- ---------------------------------------------------------------------------
-- reading [Archivum: ...] in chat

local PATTERN = "%[Archivum: (.-) %((%a+) (%d+)%)%]"

local function rewrite(name, word, id)
  local kind = WORD_KIND[word:lower()]
  if not kind then return nil end
  return "|c" .. LINK_COLOR .. "|H" .. PREFIX .. kind .. ":" .. id .. "|h[" .. name .. "]|h|r"
end

local function filter(_, _, msg, ...)
  if type(msg) ~= "string" or isSecret(msg) then return false end
  if not msg:find("[Archivum: ", 1, true) then return false end
  local ok, out = pcall(string.gsub, msg, PATTERN, rewrite)
  if not ok or out == msg then return false end
  return false, out, ...
end

local EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER",
  "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_BN_WHISPER_INFORM", "CHAT_MSG_CHANNEL",
  "CHAT_MSG_COMMUNITIES_CHANNEL",
}

local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
-- What got hooked, for /archivum selftest.
Links.status = { filters = 0, events = #EVENTS, setItemRefEvent = false, setItemRefHook = false }
Links.filter = filter
if addFilter then
  for _, e in ipairs(EVENTS) do
    if pcall(addFilter, e, filter) then Links.status.filters = Links.status.filters + 1 end
  end
end

-- ---------------------------------------------------------------------------
-- clicking one

local lastClick, lastAt = nil, 0

local function onLink(link)
  if type(link) ~= "string" or isSecret(link) then return end
  local kind, id = link:match("^" .. PREFIX:gsub("%p", "%%%0") .. "(%a+):(%d+)")
  if not kind or not KIND_WORD[kind] then return end
  -- The event and the fallback hook can both fire for one click.
  if lastClick == link and GetTime() - lastAt < 0.2 then return end
  lastClick, lastAt = link, GetTime()
  id = tonumber(id)
  if Links.IsChatClick() and Links.ChatOpen() then
    insertText(Links.Token(kind, id))
  else
    ns.Inspector:Open(kind, id)
  end
end

if EventRegistry and EventRegistry.RegisterCallback then
  Links.status.setItemRefEvent = pcall(EventRegistry.RegisterCallback, EventRegistry, "SetItemRef",
    function(_, link) onLink(link) end, Links)
end
if SetItemRef then
  Links.status.setItemRefHook = pcall(hooksecurefunc, "SetItemRef", function(link) onLink(link) end)
end
Links.ParseLink = function(link)
  if type(link) ~= "string" then return nil end
  local kind, id = link:match("^" .. PREFIX:gsub("%p", "%%%0") .. "(%a+):(%d+)")
  return kind, tonumber(id)
end

-- Hovering one in chat says what it is.
local function hookFrame(cf)
  if not cf or cf.archivumHooked or not cf.HookScript then return end
  cf.archivumHooked = true
  cf:HookScript("OnHyperlinkEnter", function(frame, link)
    if type(link) ~= "string" or isSecret(link) or link:sub(1, #PREFIX) ~= PREFIX then return end
    local kind, id = link:sub(#PREFIX + 1):match("^(%a+):(%d+)")
    if not kind or not KIND_WORD[kind] then return end
    GameTooltip:SetOwner(frame, "ANCHOR_CURSOR")
    GameTooltip:SetText(ns.Data:Name(kind, tonumber(id)))
    GameTooltip:AddLine(KIND_WORD[kind] .. " " .. id, 0.64, 0.60, 0.52)
    GameTooltip:AddLine("Click to open it in Archivum", 1, 1, 1)
    GameTooltip:Show()
  end)
  cf:HookScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
end

local hooker = CreateFrame("Frame")
hooker:RegisterEvent("PLAYER_LOGIN")
hooker:SetScript("OnEvent", function()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do hookFrame(_G["ChatFrame" .. i]) end
end)
