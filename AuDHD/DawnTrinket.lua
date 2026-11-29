-- The Plaguelands: in Western or Eastern Plaguelands with no Argent Dawn trinket on (the Commission, a Seal or Rune of
-- the Dawn), a message on screen and in chat, with the one in your bags if you have one. Once each time you come into
-- the zone, and again if you take it off there. Off by default (setting dawnTrinketOn, /audhd dawn on|off).
local _, ns = ...
local D = {}
ns.dawnTrinket = D
local isSecret = issecretvalue or function() return false end

local ZONES = { [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands" }
-- Argent Dawn Commission, Seal of the Dawn, Rune of the Dawn, and Forever's Aspirant's, Initiate's, Squire's and
-- Knight's Seals of the Dawn
D.TRINKETS = { 12846, 13209, 19812, 236354, 236355, 236356, 236357, 236382, 236383, 236384, 236385, 236393, 236394,
  236395, 236396 }
local IS = {}
for _, id in ipairs(D.TRINKETS) do IS[id] = true end
local SLOTS = { 13, 14 }

local function on() return AuDHDDB and AuDHDDB.dawnTrinketOn and true or false end
local function say(msg) print("|cff66ccffAuDHD|r: " .. msg) end

-- the zone you're in (a town or cave inside it climbs to it), or nil
function D.zone()
  local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  for _ = 1, 6 do
    if not m or isSecret(m) then return nil end
    if ZONES[m] then return m end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    if not (info and info.mapType and info.mapType > 3) then return nil end
    m = info.parentMapID
  end
  return nil
end

function D.wearing()
  for _, slot in ipairs(SLOTS) do
    local id = GetInventoryItemID and GetInventoryItemID("player", slot)
    if id and not isSecret(id) and IS[id] then return true end
  end
  return false
end

-- one in your bags, or nil
local function inBags()
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  for _, id in ipairs(D.TRINKETS) do
    if count and (count(id) or 0) > 0 then
      return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id)) or "your Argent Dawn trinket"
    end
  end
  return nil
end

function D.message()
  local z = D.zone()
  if not z or D.wearing() then return nil end
  local bag = inBags()
  if bag then return ("%s: put on %s, it's in your bags"):format(ZONES[z], bag) end
  return ("%s: you have no Argent Dawn trinket on (the quest Argent Dawn Commission gives one)"):format(ZONES[z])
end

local told   -- the zone told about on this visit
function D.check()
  if not on() then told = nil return end
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  local z = D.zone()
  if not z then told = nil return end
  if D.wearing() then told = nil return end
  if told == z then return end
  local msg = D.message()
  if not msg then return end
  told = z
  UIErrorsFrame:AddMessage(msg, 1, 0.82, 0)
  say(msg)
  ns.playAlert(true)
end

local events = ns.newFrame("DawnTrinket", "Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_UNGHOST" }) do
  events:RegisterEvent(e)
end
events:SetScript("OnEvent", function() if on() then pcall(D.check) end end)

function D.command(rest)
  if rest == "off" then AuDHDDB.dawnTrinketOn = nil elseif rest == "on" then AuDHDDB.dawnTrinketOn = true end
  told = nil
  if on() then pcall(D.check) end
  return "a reminder in the Plaguelands with no Argent Dawn trinket on: " .. (on() and "on (/audhd dawn off)" or "off (/audhd dawn on)")
end
