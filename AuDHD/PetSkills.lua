-- Hunter pet skills: a window of every skill (/audhd pets), its ranks with the pet level and training points, and
-- where each rank comes from: a pet trainer, the beasts that teach it when tamed (their family, level and zone), or
-- none known. Clicking a beast shows its spawn spots on the world map and points the arrow at the nearest, moving on
-- to the next as you reach each one; clicking it again (or Stop) puts the arrow back on the route. A tameable beast's
-- tooltip can say what it teaches (setting petTeachTips, off by default). Hunters only. Data: PetSkillData.lua
local _, ns = ...
local P = {}
ns.pets = P
local isSecret = issecretvalue or function() return false end

local REACHED = 30   -- yards: a spot this close counts as looked at, and the arrow moves on
local AIM = 2        -- seconds between looks at where you are, while the arrow is on a beast

local function say(msg) print("|cff66ccffAuDHD|r: " .. msg) end
local function hunter() return select(2, UnitClass("player")) == "HUNTER" end
local function tipsOn() return AuDHDDB and AuDHDDB.petTeachTips and true or false end

-- ------------------------------------------------------------------ what each beast teaches
local teaches, byId, byName
local function index()
  if teaches then return end
  teaches, byId, byName = {}, {}, {}
  for _, s in ipairs(ns.petSkills or {}) do
    for _, r in ipairs(s.ranks) do
      for _, b in ipairs(r.b or {}) do
        teaches[b] = teaches[b] or {}
        teaches[b][#teaches[b] + 1] = s.n .. " " .. r.r
      end
    end
  end
  for i, b in ipairs(ns.petBeasts or {}) do
    for _, id in ipairs(b.id or {}) do byId[id] = i end
    byName[b.n] = byName[b.n] or i
  end
end
-- "Bite 2, Furious Howl 1" for a beast (its index in ns.petBeasts)
function P.teaches(i)
  index()
  return teaches[i] and table.concat(teaches[i], ", ") or nil
end
-- the beast a unit is, by its npc ID (or its name when the game won't give the ID), or nil
function P.beastOf(unit)
  index()
  local guid = UnitGUID and UnitGUID(unit)
  if guid and not isSecret(guid) then
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" then return nil end
    id = tonumber(id)
    if id and byId[id] then return byId[id] end
  end
  local name = UnitName and UnitName(unit)
  if name and not isSecret(name) then
    local i = byName[name]
    if i and not ns.petBeasts[i].id then return i end
  end
  return nil
end

-- ------------------------------------------------------------------ the tooltip
function P.tooltip(tip, unit)
  if not (tipsOn() and hunter()) then return end
  if UnitIsPlayer and UnitIsPlayer(unit) then return end
  local i = P.beastOf(unit)
  local t = i and P.teaches(i)
  if not t then return end
  tip:AddLine("Teaches: " .. t, 0.4, 0.8, 1, true)
  tip:Show()
end
local function hookTooltip()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip)
      if tip ~= GameTooltip or not tip.GetUnit then return end
      local _, unit = tip:GetUnit()
      if unit and not isSecret(unit) then pcall(P.tooltip, tip, unit) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
      local _, unit = tip:GetUnit()
      if unit and not isSecret(unit) then pcall(P.tooltip, tip, unit) end
    end)
  end
end
hookTooltip()

-- ------------------------------------------------------------------ showing a beast: map pins and the arrow
local shown       -- the beast shown, its index
local mine        -- the arrow's target while it points at one of its spots
local looked = {} -- spots you've reached (their index), so the arrow moves on
local ticker
function P.shown() return shown and ns.petBeasts[shown] or nil, shown end
-- a beast's spots as { m, x, y } (x, y 0..100)
function P.spots(i)
  local b = ns.petBeasts[i]
  local out = {}
  local s = b and b.s or {}
  for k = 1, #s - 2, 3 do out[#out + 1] = { m = s[k], x = s[k + 1], y = s[k + 2] } end
  return out
end

local function worldOf(m, x, y)
  local ok, c, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
  if ok and pos then return c, pos:GetXY() end
end
local function here()
  local m = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if not m or isSecret(m) then return nil end
  local pos = C_Map.GetPlayerMapPosition(m, "player")
  if not pos then return nil end
  local x, y = pos:GetXY()
  if isSecret(x) then return nil end
  return worldOf(m, x, y)
end
-- the nearest spot not looked at yet on your continent (all looked at: round again), else the first
local function nearest()
  local spots = P.spots(shown)
  if #spots == 0 then return nil end
  local c, px, py = here()
  local best, bd
  for pass = 1, 2 do
    for k, s in ipairs(spots) do
      if not looked[k] then
        local c2, x, y = worldOf(s.m, s.x / 100, s.y / 100)
        if c and c2 == c then
          local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
          if d < REACHED then looked[k] = true
          elseif not bd or d < bd then best, bd = k, d end
        end
      end
    end
    if best or not c then break end
    looked = {}
  end
  return spots[best or 1]
end
local function stopArrow()
  if mine and ns.core and ns.core.override == mine then ns.core.override = nil end
  mine = nil
  if ticker then ticker:Cancel() ticker = nil end
end
function P.aim()
  if not mine then return end
  if ns.core.override ~= mine then stopArrow() P.refresh() return end   -- closed with the arrow's X, or another errand took it
  local s = nearest()
  if s and not (mine.m == s.m and mine.x == s.x and mine.y == s.y) then
    mine = { m = s.m, x = s.x, y = s.y, t = "Tame: " .. ns.petBeasts[shown].n }
    ns.core.override = mine
  end
end
local function redraw()
  if ns.routemap and ns.routemap.refresh then pcall(ns.routemap.refresh) end
end

function P.stop()
  stopArrow()
  shown, looked = nil, {}
  redraw()
  P.refresh()
end
-- show a beast (its index); the same one again stops
function P.show(i)
  if shown == i then P.stop() return end
  stopArrow()
  shown, looked = i, {}
  local b = ns.petBeasts[i]
  if #P.spots(i) == 0 then
    say(("no spawn spot known for %s: look in %s"):format(b.n, b.z))
  elseif ns.arrow and ns.core then
    mine = { t = "Tame: " .. b.n }
    ns.core.override = mine
    pcall(P.aim)
    ticker = C_Timer.NewTicker(AIM, function() pcall(P.aim) end)
  end
  redraw()
  P.refresh()
end

-- ------------------------------------------------------------------ the window
local win, skillRows, lineRows = nil, {}, {}
local view = { skill = 1 }
local function colourOf(lv)
  local top = tonumber(tostring(lv):match("(%d+)$"))
  if GetQuestDifficultyColor and top then
    local c = GetQuestDifficultyColor(top)
    if c then return ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
  end
  return "ffffff"
end
local function fillSkills()
  local y = 0
  for i, s in ipairs(ns.petSkills or {}) do
    local r = skillRows[i]
    if not r then
      r = ns.newFrame("PetSkills", "Button", nil, win.list)
      r:SetSize(150, 20)
      r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      r.sel = r:CreateTexture(nil, "BACKGROUND")
      r.sel:SetAllPoints()
      r.sel:SetColorTexture(1, 0.82, 0, 0.15)
      r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      r.name:SetPoint("LEFT", 4, 0)
      r.name:SetWidth(142)
      r.name:SetJustifyH("LEFT")
      r:SetScript("OnClick", function(self) view.skill = self.i P.refresh() end)
      skillRows[i] = r
    end
    r.i = i
    r:SetPoint("TOPLEFT", 0, y)
    r.name:SetText(s.n)
    if i == view.skill then r.sel:Show() else r.sel:Hide() end
    r:Show()
    y = y - 20
  end
  win.list:SetHeight(math.max(10, -y))
end
local function line(i)
  local r = lineRows[i]
  if r then return r end
  r = ns.newFrame("PetSkills", "Button", nil, win.page)
  r:SetSize(380, 16)
  r.sel = r:CreateTexture(nil, "BACKGROUND")
  r.sel:SetAllPoints()
  r.sel:SetColorTexture(1, 0.82, 0, 0.15)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 4, 0)
  r.text:SetWidth(372)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(false)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r:SetScript("OnClick", function(self) if self.beast then P.show(self.beast) end end)
  lineRows[i] = r
  return r
end
local function fillPage()
  local s = (ns.petSkills or {})[view.skill]
  local n, y = 0, 0
  local function add(text, font, beast, gap)
    n = n + 1
    local r = line(n)
    y = y - (gap or 0)
    r:SetPoint("TOPLEFT", 0, y)
    r.text:SetFontObject(font)
    r.text:SetText(text)
    r.beast = beast
    local hl = r.GetHighlightTexture and r:GetHighlightTexture()
    if hl then hl:SetAlpha(beast and 1 or 0) end
    r:EnableMouse(beast and true or false)
    if beast and beast == shown then r.sel:Show() else r.sel:Hide() end
    r:Show()
    y = y - 16
  end
  if s then
    if s.fams and s.fams ~= "" then add("|cffaaaaaaLearned by: " .. s.fams .. "|r", GameFontHighlightSmall) end
    for k, r in ipairs(s.ranks) do
      add(("%s %d  |cffaaaaaapet level %d, %d TP|r"):format(s.n, r.r, r.lv, r.tp), GameFontNormal, nil, (k > 1 or (s.fams or "") ~= "") and 6 or 0)
      if r.trainer then add("   From a pet trainer", GameFontHighlightSmall) end
      if r.none then add("   |cffaaaaaaNo known source|r", GameFontHighlightSmall) end
      for _, i in ipairs(r.b or {}) do
        local b = ns.petBeasts[i]
        local where = #P.spots(i) > 0 and "" or "  |cff888888no spot known|r"
        add(("   |cff%s%s|r  |cffaaaaaa%s, level %s, %s|r%s"):format(colourOf(b.lv), b.n, b.fam, b.lv, b.z, where), GameFontHighlightSmall, i)
      end
    end
  end
  for i = n + 1, #lineRows do lineRows[i]:Hide() end
  win.page:SetHeight(math.max(10, -y))
  local b = P.shown()
  if b then
    local k = #P.spots(shown)
    if k == 0 then
      win.status:SetText(("%s: no spot known, look in %s"):format(b.n, b.z))
    elseif ns.routemap then
      win.status:SetText(("%s: %d spot%s on your map%s"):format(b.n, k, k == 1 and "" or "s", mine and ", the arrow points at the nearest" or ""))
    else
      win.status:SetText(("%s: in %s"):format(b.n, b.z))
    end
    win.stop:Show()
  else
    win.status:SetText("Click a beast to see where it spawns")
    win.stop:Hide()
  end
end
function P.refresh()
  if win and win:IsShown() then fillSkills() fillPage() end
end
local function create()
  win = ns.share.window("AuDHDPetSkills", 600, 470, "Pet skills")
  win:SetFrameStrata("MEDIUM")
  local scroll = ns.newFrame("PetSkills", "ScrollFrame", "AuDHDPetSkillsList", win, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -30)
  scroll:SetSize(152, 400)
  win.list = ns.newFrame("PetSkills", "Frame", nil, scroll)
  win.list:SetSize(150, 10)
  scroll:SetScrollChild(win.list)
  local ps = ns.newFrame("PetSkills", "ScrollFrame", "AuDHDPetSkillsPage", win, "UIPanelScrollFrameTemplate")
  ps:SetPoint("TOPLEFT", 190, -30)
  ps:SetSize(382, 390)
  win.page = ns.newFrame("PetSkills", "Frame", nil, ps)
  win.page:SetSize(380, 10)
  ps:SetScrollChild(win.page)
  win.status = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.status:SetPoint("BOTTOMLEFT", 192, 16)
  win.status:SetWidth(300)
  win.status:SetJustifyH("LEFT")
  win.stop = ns.newFrame("PetSkills", "Button", nil, win, "UIPanelButtonTemplate")
  win.stop:SetSize(70, 22)
  win.stop:SetPoint("BOTTOMRIGHT", -12, 10)
  win.stop:SetText("Stop")
  win.stop:SetScript("OnClick", function() P.stop() end)
  win:SetScript("OnShow", function() P.refresh() end)
end
function P.toggle()
  if not win then create() end
  if win:IsShown() then win:Hide() else win:Show() end
end
P.window = function() return win end   -- (the smoke test)

function P.command(rest)
  rest = rest or ""
  local tips = rest:match("^tips%s*(%a*)$")
  if tips then
    if tips == "off" then AuDHDDB.petTeachTips = nil elseif tips == "on" then AuDHDDB.petTeachTips = true end
    return "what a beast teaches, on its tooltip: " .. (tipsOn() and "on (/audhd pets tips off)" or "off (/audhd pets tips on)")
  end
  if rest == "stop" then P.stop() return "pet skills: nothing shown on the map" end
  if not hunter() then return "pet skills are for hunters" end
  P.toggle()
  return nil
end
