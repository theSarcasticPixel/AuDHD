-- Paladins' seals.
-- On the target's nameplate: the seal on you, its icon and name, under the plate of the enemy you have targeted, or "No
-- seal" pulsing from dark to light red when none is on you. Our own frame on the plate: nothing protected (a forbidden
-- nameplate is left alone); no nameplate, nothing shown.
-- A seal is a spell named as one of the game's seals (in your language), or starting "Seal of" (seals the list doesn't
-- know). In a fight the game hides buff names: the seal is looked up by its spells, else the last seal known on you (a
-- read, or your own cast) counts until it runs out; "No seal" only when the game says none is on you.
-- Settings, User Interface; /audhd seal on|off
local _, ns = ...
local SL = {}
ns.seal = SL

local isSecret = issecretvalue or function() return false end
-- one spell of each seal: the name is the same for every rank
local SEALS = { 21084, 20375, 21082, 20164, 20165, 20166, 1037 }   -- Righteousness, Command, the Crusader, Justice, Light,
                                                                   -- Wisdom, Fury
-- every spell of those seals in Forever's client (its spell list, build 1.60.1.70532): in a fight the game hides buff
-- names from addons, but still answers whether a spell's aura is on you
local SEAL_IDS = {
  864, 3093, 3094, 20154, 20287, 20288, 20289, 20290, 20291, 20292, 20293, 21084, 25713, 25735, 25736, 25737, 25738, 25739,
  25740, 25741, 25742,                                                             -- Righteousness
  20162, 20305, 20306, 20307, 20308, 21082,                                        -- the Crusader
  20375, 20424, 20915, 20918, 20919, 20920,                                        -- Command
  20164,                                                                           -- Justice
  20165, 20167, 20333, 20334, 20340, 20347, 20348, 20349,                          -- Light
  1105, 3713, 7327, 20166, 20168, 20350, 20351, 20356, 20357,                      -- Wisdom
  1037, 20163, 20231, 20415, 20416, 20417, 20418, 20419, 20421, 20422, 20423, 20451, 20452, 20453, 20454, 1311647,
  1311649, 1311654, 1311656,                                                       -- Fury
}
local IS_SEAL = {}
for _, id in ipairs(SEAL_IDS) do IS_SEAL[id] = true end
local DURATION = 30                       -- seconds a seal lasts
local PULSE = 1.2                         -- seconds, dark red to light red and back
local DARK, LIGHT = { 0.45, 0, 0 }, { 1, 0.45, 0.45 }

local function on() return AuDHDDB and AuDHDDB.sealOn and true or false end
local function isPaladin() local _, c = UnitClass("player") return c == "PALADIN" end

local names
local function sealNames()
  if names then return names end
  local out, any = {}, false
  for _, id in ipairs(SEALS) do
    local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or GetSpellInfo and GetSpellInfo(id)
    if type(n) == "string" and n ~= "" then out[n], any = true, true end
  end
  if any then names = out end   -- (asked again until the game knows them)
  return out
end
local function isSeal(name)
  if type(name) ~= "string" or isSecret(name) then return false end
  return sealNames()[name] or name:find("^Seal of ") ~= nil
end

local function spellName(id) return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or GetSpellInfo and GetSpellInfo(id) end
local function spellIcon(id)
  return C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) or GetSpellTexture and GetSpellTexture(id)
end
local function plainTime(t) if not isSecret(t) and type(t) == "number" and t > 0 then return t end end
-- what the game says now: the seal's name, icon and when it runs out (nil: not said); false: no seal on you, for sure;
-- nil: it won't say (names hidden in a fight, or a read refused)
local function read()
  local blocked = false
  local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
  if get then
    local ok, name, icon, ends = pcall(function()
      for _, id in ipairs(SEAL_IDS) do
        local a = get(id)
        if a then return spellName(id), spellIcon(id), plainTime(a.expirationTime) end
      end
    end)
    if not ok then blocked = true elseif name then return name, icon, ends end
  end
  for i = 1, 40 do
    local name, icon, ends
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
      local ok, a = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
      if not ok then blocked = true break end
      if not a then break end
      name, icon, ends = a.name, a.icon, plainTime(a.expirationTime)
    elseif UnitBuff then
      local ok, n, ic, _, _, _, exp = pcall(UnitBuff, "player", i)
      if not ok then blocked = true break end
      if not n then break end
      name, icon, ends = n, ic, plainTime(exp)
    else
      break
    end
    if isSecret(name) then blocked = true elseif isSeal(name) then return name, icon, ends end
  end
  if blocked then return nil end
  return false
end
-- the seal last known on you (seen by a read or your own cast) and when it runs out (GetTime)
local known = { ends = 0 }
local recheckAt
local recheck
-- the seal on you: its name and icon, or nil. When the game won't say: the last seal known on you, until it runs out
function SL.current()
  local name, icon, ends = read()
  local now = GetTime()
  if name then
    if not ends then ends = (known.name == name and known.ends > now) and known.ends or now + DURATION end
    known.name, known.icon, known.ends = name, icon, ends
    return name, icon
  end
  if name == false then known.ends = 0 return nil end
  if known.ends > now then
    -- (looked at again once it runs out: a fight can go on with nothing else changing)
    if recheckAt ~= known.ends and C_Timer and C_Timer.After then
      recheckAt = known.ends
      C_Timer.After(known.ends - now + 0.1, function() recheckAt = nil if recheck then recheck() end end)
    end
    return known.name, known.icon
  end
end
-- your own seal cast: on you for its length, whatever the game says of your buffs
function SL.cast(id)
  if isSecret(id) or not IS_SEAL[id] then return false end
  known.name, known.icon, known.ends = spellName(id), spellIcon(id), GetTime() + DURATION
  return true
end

-- ------------------------------------------------------------------ the nameplate
local function plateFor(unit)
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
  local ok, p = pcall(C_NamePlate.GetNamePlateForUnit, unit)
  if not ok or not p or isSecret(p) or (p.IsForbidden and p:IsForbidden()) then return nil end
  return p
end

local box
local function pulse(self, elapsed)
  self.t = (self.t + elapsed) % PULSE
  local k = (1 - math.cos(self.t / PULSE * 2 * math.pi)) / 2
  self.text:SetTextColor(DARK[1] + (LIGHT[1] - DARK[1]) * k, DARK[2] + (LIGHT[2] - DARK[2]) * k, DARK[3] + (LIGHT[3] - DARK[3]) * k)
end
local function make()
  box = ns.newFrame("Seal", "Frame", "AuDHDSealPlate", UIParent)
  box:SetSize(160, 16)
  box.icon = box:CreateTexture(nil, "ARTWORK")
  box.icon:SetSize(14, 14)
  box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  box.t = 0
end

function SL.update()
  local plate = on() and isPaladin() and UnitExists("target") and UnitCanAttack("player", "target") and plateFor("target")
  if not plate then
    if box then box:Hide() end
    return
  end
  if not box then make() end
  if box.plate ~= plate then
    box.plate = plate
    box:SetParent(plate)
    box:ClearAllPoints()
    box:SetPoint("TOP", plate, "BOTTOM", 0, 4)
  end
  local name, tex = SL.current()
  box.text:ClearAllPoints()
  if name then
    box.icon:SetTexture(tex)
    box.icon:Show()
    box.text:SetText(name)
    box.text:SetTextColor(1, 0.82, 0)
    box.text:SetPoint("CENTER", 8, 0)
    box.icon:ClearAllPoints()
    box.icon:SetPoint("RIGHT", box.text, "LEFT", -3, 0)
    box:SetScript("OnUpdate", nil)
  else
    box.icon:Hide()
    box.text:SetText("No seal")
    box.text:SetPoint("CENTER")
    box.t = 0
    box:SetScript("OnUpdate", pulse)
    pulse(box, 0)
  end
  box.sealName = name   -- (the smoke test)
  box:Show()
end
SL.box = function() return box end   -- (the smoke test)

-- /audhd seal on | off
function SL.command(rest)
  rest = (rest or ""):lower()
  if rest == "off" then AuDHDDB.sealOn = nil elseif rest == "on" then AuDHDDB.sealOn = true end
  pcall(SL.update)
  return "your seal on the target's nameplate: " .. (AuDHDDB.sealOn and "on (/audhd seal off)" or "off (/audhd seal on)")
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_TARGET_CHANGED", "UNIT_AURA", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "UNIT_FACTION", "UNIT_SPELLCAST_SUCCEEDED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, unit, _, spellID)
  if event == "UNIT_FACTION" and unit ~= "target" then return end
  if event == "UNIT_AURA" and unit ~= "player" then return end
  if event == "UNIT_SPELLCAST_SUCCEEDED" and not (unit == "player" and SL.cast(spellID)) then return end
  pcall(SL.update)
end)
function recheck() pcall(SL.update) end
SL.auraChanged = recheck   -- (the smoke test)
