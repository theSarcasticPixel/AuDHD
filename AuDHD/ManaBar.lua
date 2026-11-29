-- Druids: in Cat or Bear Form the game's player frame shows energy or rage, not mana. A mana bar under it while the
-- druid's power isn't mana, so the mana to shift back and heal stays in sight. Off by default (setting druidManaOn,
-- /audhd druidmana on|off). With no player frame (an addon replacing it), nothing.
local _, ns = ...
local M = {}
ns.manaBar = M
local isSecret = issecretvalue or function() return false end

local MANA = 0   -- Enum.PowerType.Mana

local function on() return AuDHDDB and AuDHDDB.druidManaOn and true or false end
local function druid() return select(2, UnitClass("player")) == "DRUID" end

local bar
local function make()
  bar = ns.newFrame("ManaBar", "StatusBar", "AuDHDDruidManaBar", UIParent)
  bar:SetSize(119, 10)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetStatusBarColor(0, 0, 1)
  bar:SetFrameStrata("LOW")
  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.5)
  bar.text = bar:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
  bar.text:SetPoint("CENTER", 0, 0)
  bar:Hide()
end

-- under the game's mana (or energy, rage) bar on the player frame
local function place()
  local under = _G.PlayerFrameManaBar
  bar:ClearAllPoints()
  if under then
    bar:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -1)
    bar:SetPoint("TOPRIGHT", under, "BOTTOMRIGHT", 0, -1)
    return true
  end
  return false
end

-- shown while a druid's power isn't mana; the bar and its "now / most" kept up
function M.update()
  local want = on() and druid()
  local kind = want and UnitPowerType("player")
  if want and (kind == nil or isSecret(kind) or kind == MANA) then want = false end
  if not want then
    if bar then bar:Hide() end
    return
  end
  if not bar then make() end
  if not place() then bar:Hide() return end
  local now, most = UnitPower("player", MANA), UnitPowerMax("player", MANA)
  pcall(bar.SetMinMaxValues, bar, 0, most)
  pcall(bar.SetValue, bar, now)
  if isSecret(now) or isSecret(most) then
    bar.text:SetText("")
  else
    bar.text:SetText(("%d / %d"):format(now or 0, most or 0))
  end
  bar:Show()
end

local events = ns.newFrame("ManaBar", "Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "UNIT_DISPLAYPOWER", "UNIT_POWER_UPDATE",
  "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER" }) do
  events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, unit)
  if unit and unit ~= "player" then return end
  if not (on() and druid()) and not (bar and bar:IsShown()) then return end
  M.update()
end)

function M.command(rest)
  if rest == "off" then AuDHDDB.druidManaOn = nil elseif rest == "on" then AuDHDDB.druidManaOn = true end
  M.update()
  return "a mana bar in Cat and Bear Form (druids): " .. (on() and "on (/audhd druidmana off)" or "off (/audhd druidmana on)")
end
