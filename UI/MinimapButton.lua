local ADDON, ns = ...

-- Round button on the edge of the minimap, next to the addon-menu entry.
-- Left-click opens or closes the window, dragging moves it around the edge
-- (the angle is saved in ArchivumDB.minimap), and /archivum minimap hides
-- or shows it. Written by hand instead of with LibDBIcon so the addon stays
-- library-free; the textures and sizes follow LibDBIcon's retail layout.

local MB = {}
ns.MinimapButton = MB

local DEFAULT_ANGLE = 200 -- degrees, counter-clockwise from the right edge
local OUTSIDE = 5         -- how far the button's centre sits past the edge

local atan2 = math.atan2 or math.atan

local function settings()
  local db = ns.db or {}
  db.minimap = type(db.minimap) == "table" and db.minimap or {}
  local s = db.minimap
  if type(s.angle) ~= "number" then s.angle = DEFAULT_ANGLE end
  return s
end

-- Put the button on the minimap's edge at the saved angle. A square minimap
-- (some minimap addons make one) pushes the button out to the square's edge.
function MB:Place()
  local b = self.button
  if not b then return end
  local a = math.rad(settings().angle)
  local x, y = math.cos(a), math.sin(a)
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then
    local m = math.max(math.abs(x), math.abs(y))
    if m > 0 then x, y = x / m, y / m end
  end
  local w = Minimap:GetWidth() / 2 + OUTSIDE
  local h = Minimap:GetHeight() / 2 + OUTSIDE
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x * w, y * h)
end

-- While dragging: follow the cursor's angle around the minimap's centre.
local function follow()
  local mx, my = Minimap:GetCenter()
  local px, py = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  if not (mx and my and px and py and scale and scale > 0) then return end
  px, py = px / scale, py / scale
  settings().angle = math.deg(atan2(py - my, px - mx)) % 360
  MB:Place()
end

function MB:Create()
  if self.button or not Minimap then return end
  local b = CreateFrame("Button", "ArchivumMinimapButton", Minimap)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  if b.SetFixedFrameStrata then b:SetFixedFrameStrata(true) end
  if b.SetFixedFrameLevel then b:SetFixedFrameLevel(true) end
  b:SetSize(31, 31)
  b:RegisterForClicks("LeftButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture(136477) -- Interface\Minimap\UI-Minimap-ZoomButton-Highlight

  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(50, 50)
  border:SetTexture(136430) -- Interface\Minimap\MiniMap-TrackingBorder
  border:SetPoint("TOPLEFT", b, "TOPLEFT")

  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(24, 24)
  bg:SetTexture(136467) -- Interface\Minimap\UI-Minimap-Background
  bg:SetPoint("CENTER", b, "CENTER")

  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetTexture(ns.MEDIA .. "Icon")
  icon:SetPoint("CENTER", b, "CENTER")
  b.icon = icon

  b:SetScript("OnClick", function()
    ns.Window:Toggle()
  end)
  b:SetScript("OnEnter", function(self)
    if self.dragging then return end
    ns.LauncherTooltip(self, "ANCHOR_LEFT", {
      "Drag to move it around the minimap",
      "/archivum minimap hides this button",
    })
  end)
  b:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    GameTooltip:Hide()
    self:LockHighlight()
    self:SetScript("OnUpdate", follow)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self:UnlockHighlight()
    self.dragging = false
  end)

  self.button = b
  self:Place()
end

-- Show or hide the button to match the saved setting, creating it if needed.
function MB:Refresh()
  if settings().hide then
    if self.button then self.button:Hide() end
    return
  end
  self:Create()
  if self.button then
    self:Place()
    self.button:Show()
  end
end

function MB:IsHidden()
  return settings().hide and true or false
end

-- Options tab check box.
function MB:SetHidden(hide)
  settings().hide = hide and true or false
  self:Refresh()
end

-- /archivum minimap
function MB:Toggle()
  local s = settings()
  s.hide = not s.hide
  self:Refresh()
  if s.hide then
    ns:Print("minimap button hidden. /archivum minimap brings it back; the minimap's addon menu still works.")
  else
    ns:Print("minimap button shown.")
  end
end

-- Created at login, once saved variables are in and the minimap has its
-- final size.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
  MB:Refresh()
end)
