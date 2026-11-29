-- Hearthing: while you cast your Hearthstone (or Astral Recall), the game's cast bar says where it takes you, how far
-- that is and how long the way there would take you without it, the text's shadow pulsing black to green and back.
-- Off by default (setting hearthBarOn, /audhd hearthbar on|off). With no cast bar to write on (an addon replacing
-- it), a line in chat instead. The inn and the time come from the engine (its inn for the bind location, its plan of
-- the way without the Hearthstone); without it, the town alone.
local _, ns = ...
local H = {}
ns.hearthBar = H
local isSecret = issecretvalue or function() return false end

local SPELLS = { [8690] = true, [556] = true }   -- Hearthstone, Astral Recall
local PULSE = 1.2                                -- seconds: black to green and back
local GREEN = { 0.1, 1, 0.2 }
local HEARTH_SECONDS = 15                        -- the cast and loading screen, as the engine prices a hearth

local function on() return AuDHDDB and AuDHDDB.hearthBarOn and true or false end

-- the game's cast bar and its text, or nil
local function bar()
  local b = _G.PlayerCastingBarFrame or _G.CastingBarFrame
  if not b then return nil end
  local t = b.Text or (b.GetName and b:GetName() and _G[b:GetName() .. "Text"])
  if not (t and t.SetText) then return nil end
  return b, t
end

-- 1240 -> "1,240"
local function thousands(n)
  local s, k = tostring(math.floor(n + 0.5)), 1
  while k > 0 do s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") end
  return s
end
local function duration(s)
  if s < 60 then return "under a minute" end
  local m = math.floor(s / 60 + 0.5)
  if m < 60 then return m .. " min" end
  return ("%d h %d min"):format(math.floor(m / 60), m % 60)
end

-- what the bind location is: { town, zone, yards ("other continent" as false), trip seconds }; nil when the game
-- won't say
function H.where()
  local town = GetBindLocation and GetBindLocation()
  if not town or isSecret(town) or town == "" then return nil end
  local w = { town = town }
  local E = AuDHDEngine
  local N, P = E and E.Nav, E and E.Compat
  local ok, inn = pcall(function() return N and N.BoundInn and N.BoundInn() end)
  if not (ok and type(inn) == "table") then return w end
  local info = inn.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(inn.map)
  if info and info.name and not isSecret(info.name) and info.name ~= town then w.zone = info.name end
  local c, X, Y
  if P and P.GetPlayerWorldPosition then
    local okP, a, b, d = pcall(P.GetPlayerWorldPosition)
    if okP then c, X, Y = a, b, d end
  end
  if c ~= nil and inn.c ~= nil and inn.wx and X then
    if c == inn.c then w.yards = math.sqrt((X - inn.wx) ^ 2 + (Y - inn.wy) ^ 2) else w.yards = false end
  end
  if N and N.EstimateTravel then
    local okT, s = pcall(N.EstimateTravel, nil, inn, nil, true)
    if okT and type(s) == "number" then w.trip = s end
  end
  return w
end

-- the words for it, longest first: the bar takes the first that fits
function H.lines(w)
  local far
  if w.yards == false then far = "other continent" elseif w.yards then far = thousands(w.yards) .. " yd" end
  local saves
  if w.trip then
    local cost = (AuDHDEngine and AuDHDEngine.Nav and AuDHDEngine.Nav.HEARTH_SECONDS) or HEARTH_SECONDS
    saves = w.trip > cost and ("saves " .. duration(w.trip - cost)) or "saves no time"
  end
  local function join(place, ...)
    local out = { place }
    for _, p in ipairs({ ... }) do out[#out + 1] = p end
    return table.concat(out, " - ")
  end
  local full = w.zone and (w.town .. ", " .. w.zone) or w.town
  local list = {}
  local function add(s) if list[#list] ~= s then list[#list + 1] = s end end
  add(join(full, far, saves))
  add(join(w.town, far, saves))
  add(join(w.town, far, saves and (saves:gsub("^saves ", ""))))
  add(join(w.town, far))
  return list
end

-- the cast bar's text while it lasts, its shadow as it was before
local shown, was
local pulser = ns.newFrame("HearthBar", "Frame")
pulser:Hide()
pulser.t = 0
pulser:SetScript("OnUpdate", function(self, elapsed)
  self.t = (self.t + elapsed) % PULSE
  local k = (1 - math.cos(self.t / PULSE * 2 * math.pi)) / 2
  if shown then shown:SetShadowColor(GREEN[1] * k, GREEN[2] * k, GREEN[3] * k, 1) end
end)
local function stop()
  pulser:Hide()
  if shown and was then
    shown:SetShadowColor(was[1], was[2], was[3], was[4])
    shown:SetShadowOffset(was[5], was[6])
  end
  shown, was = nil, nil
end

local function say(msg) print("|cff66ccffAuDHD|r: " .. msg) end
-- write it on the bar (after the game has written the spell's name there), else in chat
function H.start()
  local w = H.where()
  if not w then return end
  local lines = H.lines(w)
  C_Timer.After(0, function()
    local b, t = bar()
    if not (b and b:IsShown() and (b:GetAlpha() or 1) > 0) then
      say("hearthing to " .. lines[1])
      return
    end
    local room = (b:GetWidth() or 0) - 8
    local text = lines[#lines]
    for _, l in ipairs(lines) do
      t:SetText(l)
      if room <= 0 or (t:GetStringWidth() or 0) <= room then text = l break end
    end
    t:SetText(text)
    stop()
    local r, g, bl, a = t:GetShadowColor()
    local x, y = t:GetShadowOffset()
    was = { r or 0, g or 0, bl or 0, a or 1, x or 0, y or 0 }
    shown = t
    if (x or 0) == 0 and (y or 0) == 0 then t:SetShadowOffset(1, -1) end
    pulser.t = 0
    pulser:Show()
  end)
end

local events = ns.newFrame("HearthBar", "Frame")
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_SUCCEEDED" }) do
  events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, unit, _, spellID)
  if unit ~= "player" then return end
  if event == "UNIT_SPELLCAST_START" then
    if on() and spellID and not isSecret(spellID) and SPELLS[spellID] then H.start() end
  elseif shown then
    stop()
  end
end)

function H.command(rest)
  if rest == "off" then AuDHDDB.hearthBarOn = nil elseif rest == "on" then AuDHDDB.hearthBarOn = true end
  if not on() then stop() end
  return "where your hearth takes you, on the cast bar: " .. (on() and "on (/audhd hearthbar off)" or "off (/audhd hearthbar on)")
end
