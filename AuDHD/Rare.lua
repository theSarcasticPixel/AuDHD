-- Rare scanner: every rare you come across gets a short alert; a rare the route needs (the guide's or an extra quest's
-- goal, R.wanted) a loud one - raid-warning sound, a big message, the taskbar flashing and a /tar line in chat - for as
-- long as its quest needs it, whether or not you're on its step.
-- Where it looks: your target, mouseover and every enemy nameplate a few times a second (turn enemy nameplates on to
-- see them furthest), and the minimap's rare markers (vignettes) where the client has them. We can't target for you
-- (protected): the alert says where to look. Unit, nameplate and vignette APIs only: nothing protected.
local _, ns = ...
local R = {}
ns.rare = R

local isSecret = issecretvalue or function() return false end
local log = function(e, f) if ns.log then ns.log.add(e, f) end end
local REALERT = 300   -- seconds before the same rare (by GUID) alerts again

local function npcOfGuid(guid)
  if not guid or isSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

-- ------------------------------------------------------------------ the route's rares
-- The guide's goals that name a rare to kill or loot, and the objective mobs of your extra quests. Only where nothing
-- but rares gives it: an item ordinary mobs drop too (Vultros among the Fleshrippers) gets the every-rare alert. npc id
-- -> { n, q, starts }, worked out again when the guide or the extra quests change.
local needed, neededKey = {}, nil
local function isRare(id) return id and ns.rareData and ns.rareData[id] ~= nil end
local function onlyRares(ids)
  if #ids == 0 then return false end
  for _, id in ipairs(ids) do if not isRare(id) then return false end end
  return true
end
local function add(out, ids, q, starts)
  if not (q and onlyRares(ids)) then return end
  for _, id in ipairs(ids) do
    if not out[id] or (out[id].starts and not starts) then out[id] = { n = ns.rareData[id].n, q = q, starts = starts } end
  end
end
local function goalMobs(g)
  local ids = {}
  if tonumber(g.npc) then ids[#ids + 1] = tonumber(g.npc) end
  for _, f in ipairs(type(g.fromNpcs) == "table" and g.fromNpcs or {}) do
    if tonumber(f.npc) then ids[#ids + 1] = tonumber(f.npc) end
  end
  return ids
end
local function fromGuide(out, guide)
  for _, step in ipairs(guide and guide.steps or {}) do
    local starts = {}   -- item -> the quest it starts, this step
    for _, g in ipairs(step.goals or {}) do
      if g.t == "accept" and g.item and g.quest then starts[g.item] = g.quest end
    end
    for _, g in ipairs(step.goals or {}) do
      if g.t == "kill" or g.t == "collect" then
        local q, isStart = tonumber(g.quest), false
        if not q and g.item and starts[g.item] then q, isStart = starts[g.item], true end
        add(out, goalMobs(g), q, isStart)
      end
    end
  end
end
local function fromExtras(out)
  local Q = AuDHDEngine and AuDHDEngine.QuestDB
  if not (Q and ns.extra and ns.extra.list) then return end
  for q in pairs(ns.extra.list()) do
    local r = Q.GetQuest(q)
    for _, o in ipairs(r and r.objectives or {}) do
      if o.kind == "kill" and o.id then
        add(out, { o.id }, q, false)
      elseif o.kind == "item" and o.id then
        local ids = {}
        for _, d in ipairs(Q.GetItemDroppers(o.id) or {}) do ids[#ids + 1] = d.id end
        add(out, ids, q, false)
      end
    end
    for _, item in ipairs(r and r.start and r.start.item or {}) do
      local ids = {}
      for _, d in ipairs(Q.GetItemDroppers(item) or {}) do ids[#ids + 1] = d.id end
      add(out, ids, q, true)
    end
  end
end
local function routeRares()
  local E = AuDHDEngine and AuDHDEngine.Engine
  local guide = E and E.GetGuide and E.GetGuide()
  local extras = {}
  for q in pairs(ns.extra and ns.extra.list and ns.extra.list() or {}) do extras[#extras + 1] = q end
  table.sort(extras)
  local key = tostring(guide and guide.id) .. "|" .. table.concat(extras, ",")
  if key ~= neededKey then
    neededKey, needed = key, {}
    fromGuide(needed, guide)
    fromExtras(needed)
  end
  return needed
end
R.routeRares = routeRares   -- (the smoke test)

-- a rare the route still needs: { n, q, starts } or nil. A quest it starts (an item it drops): until you have the quest
-- or it's done; a quest it's part of: while you're on it and it isn't finished.
local function wanted(npc)
  local w = routeRares()[npc]
  if not w then return nil end
  if C_QuestLog.IsQuestFlaggedCompleted(w.q) then return nil end
  local onIt = C_QuestLog.GetLogIndexForQuestID(w.q) ~= nil
  if w.starts then return not onIt and w or nil end
  if not onIt or C_QuestLog.IsComplete(w.q) then return nil end
  return w
end
R.wanted = wanted

local seen = {}   -- GUID -> when we alerted
local function mode()   -- all | route | off (route only with a guide to follow)
  local m = AuDHDDB.rares or "all"
  if m == "route" and not ns.guide then return "all" end
  return m
end

function R.alert(guid, npc, name, how)
  if mode() == "off" then return end
  local now = GetTime()
  if seen[guid] and now - seen[guid] < REALERT then return end
  local w = wanted(npc)
  if not w and mode() == "route" then return end
  seen[guid] = now
  name = name or (w and w.n) or "a rare"
  if w then
    local title = C_QuestLog.GetTitleForQuestID(w.q) or ("quest " .. w.q)
    local msg = ("RARE: %s - you need it for %s"):format(name, title)
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
      RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo.RAID_WARNING)
    else
      UIErrorsFrame:AddMessage(msg, 1, 0.3, 0.1)
    end
    ns.playAlert()
    if FlashClientIcon then FlashClientIcon() end
    print(("|cff66ccffAuDHD|r: |cffff4040%s|r (%s) - |cffffd100/tar %s|r"):format(msg, how, name))
  else
    UIErrorsFrame:AddMessage(("Rare: %s"):format(name), 1, 0.82, 0)
    ns.playAlert(true)
    print(("|cff66ccffAuDHD|r: rare nearby: |cffffd100%s|r (%s)"):format(name, how))
  end
  R.showButton(name ~= "a rare" and name or nil, npc)
  log("RARE_SEEN", { npc = npc, name = name, wanted = w and w.q or nil, how = how })
end

-- one unit: a live rare you could attack
local RARE = { rare = true, rareelite = true }
local function look(unit, how)
  if not UnitExists(unit) or UnitIsDead(unit) then return end
  local c = UnitClassification(unit)
  if isSecret(c) or not RARE[c] then return end
  if UnitCanAttack and not UnitCanAttack("player", unit) then return end
  local guid = UnitGUID(unit)
  local npc = npcOfGuid(guid)
  if npc then R.alert(guid, npc, UnitName(unit), how) end
end

function R.scan()
  pcall(look, "target", "your target")
  pcall(look, "mouseover", "under your mouse")
  if C_NamePlate and C_NamePlate.GetNamePlates then
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    for _, p in ipairs(ok and plates or {}) do
      local unit = p.namePlateUnitToken or (p.UnitFrame and p.UnitFrame.unit)
      if unit and not isSecret(unit) then pcall(look, unit, "nameplate") end
    end
  end
end

-- the minimap's markers: rares out of nameplate range, where the client has vignettes
function R.vignettes()
  if not (C_VignetteInfo and C_VignetteInfo.GetVignettes) then return end
  for _, vg in ipairs(C_VignetteInfo.GetVignettes() or {}) do
    local info = C_VignetteInfo.GetVignetteInfo(vg)
    local guid = info and info.objectGUID
    local npc = npcOfGuid(guid)
    if npc then R.alert(guid, npc, info.name, "on the minimap") end
  end
end

-- ------------------------------------------------------------------ near a rare's spawn point
-- : every rare's spawn points (RareData.lua). One pop-up per rare as you come within NEAR yards of one of its spawn
-- points; it can pop up again once you've been REARM yards from all of them. Rares far below your level (GREY levels)
-- only when the route needs them. None on a flight: only a rare actually seen (above) alerts then; one near where you
-- land pops up once you're off.
local NEAR, REARM, GREY = 100, 500, 8
local where      -- npc -> { { c, x, y } } its spawn points in world coordinates (worked out once)
local armed = {} -- npc -> false after its pop-up, until you're REARM yards away
local function spawnWorld()
  if where then return where end
  where = {}
  for npc, r in pairs(ns.rareData or {}) do
    local list = {}
    for _, g in ipairs(r.sp) do
      for k = 1, #g.p - 1, 2 do
        local c, x, y = ns.core.worldPos(g.m, g.p[k] / 100, g.p[k + 1] / 100)
        if c then list[#list + 1] = { c = c, x = x, y = y } end
      end
    end
    if #list > 0 then where[npc] = list end
  end
  return where
end
local COMPASS = { "N", "NW", "W", "SW", "S", "SE", "E", "NE" }
-- world X grows north, Y grows west
local function compass(dx, dy)
  local a = math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx)
  return COMPASS[math.floor((a / (2 * math.pi)) * 8 + 0.5) % 8 + 1]
end

function R.spawnPopup(npc, d, dir)
  local r = ns.rareData[npc]
  local w = wanted(npc)
  local lv = r.lv and (r.lv[1] == r.lv[2] and tostring(r.lv[1]) or (r.lv[1] .. "-" .. r.lv[2])) or "?"
  local msg = ("Rare spawn point %d yd %s: %s (%s%s)"):format(math.floor(d), dir, r.n, lv, r.e and " elite" or "")
  if w then msg = msg .. " - you need it for " .. (C_QuestLog.GetTitleForQuestID(w.q) or ("quest " .. w.q)) end
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
    RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo.RAID_WARNING)
  else
    UIErrorsFrame:AddMessage(msg, 1, 0.82, 0)
  end
  ns.playAlert(not w)
  print(("|cff66ccffAuDHD|r: |cffffd100%s|r - it may not be up"):format(msg))
  R.showButton(r.n, npc)
  log("RARE_SPAWN_NEAR", { npc = npc, name = r.n, d = math.floor(d), wanted = w and w.q or nil })
end

function R.checkSpawns()
  if mode() == "off" or not ns.rareData then return end
  if UnitOnTaxi and UnitOnTaxi("player") then R.buttonTick() return end
  local me = ns.core.playerWorld()
  if not me then return end
  local level = UnitLevel("player") or 1
  for npc, list in pairs(spawnWorld()) do
    local best, bx, by
    for _, s in ipairs(list) do
      if s.c == me.c then
        local dx, dy = s.x - me.x, s.y - me.y
        local d = math.sqrt(dx * dx + dy * dy)
        if not best or d < best then best, bx, by = d, dx, dy end
      end
    end
    if best and best <= NEAR and armed[npc] ~= false then
      local r = ns.rareData[npc]
      local w = wanted(npc)
      armed[npc] = false
      if (w or mode() ~= "route") and (w or not r.lv or r.lv[2] >= level - GREY) then R.spawnPopup(npc, best, compass(bx, by)) end
    elseif not best or best > REARM then
      armed[npc] = nil
    end
  end
  R.buttonTick()
end

-- ------------------------------------------------------------------ the target button
-- : a secure macro button - your click runs "/tar <name>", as if you typed it; the addon itself never targets. Secure
-- buttons can't be changed in combat: a rare found then gets its button when the fight ends. It stays until its x,
-- which closes it in combat too (a secure snippet hides it and drops the wheel's bindings).
-- Several near: each click targets one and
-- moves on to the next (not in combat: the button can't change then). Drag to move.
local button, wheel, wheelToggle, keysToggle, closer
-- the rares near you, in the order found: { npc, name, at }; the button targets list[idx], and each click moves it on
-- to the next
local list, idx, dirty = {}, 1, false

-- after a click: the macro ran on this press (down or up, by the game's "act on key down" setting): next rare, and
-- whether it found this one
local function clicked(self, down, sound)
  local onDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
  if (down and true or false) ~= (onDown and true or false) then return end
  local name = self.name
  if sound then PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
  R.nextButton()
  C_Timer.After(0.1, function() R.clickResult(name) end)
end

-- the mouse wheel: an unseen secure button with the same macro, the wheel bound to it while the rare button shows
-- (override bindings, owned by the x: its secure snippet clears them, in combat too; the wheel zooms again once it's
-- gone). Otherwise bindings can't change in combat: then after it.
local function wheelOn() return AuDHDDB.rareWheel and #list > 0 end
-- the action bar keys: while the button shows, each key bound to an action bar slot clicks an unseen secure button of
-- ours instead, whose macro is "/tar <rare>" then "/click" that slot's own button, so the spell still goes off, as if
-- every spell had /tar in front of it. Blizzard's action buttons are never touched (only clicked, as a macro would).
-- The keys come from the game's bindings at the time; bar addons with their own buttons aren't covered
local KEYBARS = {
  { "ACTIONBUTTON", "ActionButton" }, { "MULTIACTIONBAR1BUTTON", "MultiBarBottomLeftButton" },
  { "MULTIACTIONBAR2BUTTON", "MultiBarBottomRightButton" }, { "MULTIACTIONBAR3BUTTON", "MultiBarRightButton" },
  { "MULTIACTIONBAR4BUTTON", "MultiBarLeftButton" }, { "MULTIACTIONBAR5BUTTON", "MultiBar5Button" },
  { "MULTIACTIONBAR6BUTTON", "MultiBar6Button" }, { "MULTIACTIONBAR7BUTTON", "MultiBar7Button" },
}
local keyButtons = {}   -- an action button's name -> our button that targets, then clicks it
local function keysOn() return AuDHDDB.rareKeys and #list > 0 end
local function keyButton(target)
  local b = keyButtons[target]
  if b then return b end
  b = ns.newFrame("Rare", "Button", "AuDHDRareKey" .. target, UIParent, "SecureActionButtonTemplate")
  b:SetSize(1, 1)
  b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
  b:SetAlpha(0)
  b:EnableMouse(false)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  keyButtons[target] = b
  return b
end
-- { key, our button's name } for each key bound to an action bar slot whose button is there
function R.actionKeys()
  local out = {}
  if not GetBindingKey then return out end
  for _, bar in ipairs(KEYBARS) do
    for i = 1, 12 do
      local target = bar[2] .. i
      if _G[target] then
        for _, key in ipairs({ GetBindingKey(bar[1] .. i) }) do
          if not (ns.pad.ui() and ns.pad.padKey(key)) then out[#out + 1] = { key, target } end
        end
      end
    end
  end
  return out
end
local function lit(toggle, on)
  if not toggle then return end
  local label = toggle:GetFontString()
  if on then
    toggle:LockHighlight()
    if label then label:SetTextColor(0.25, 1, 0.25) end
  else
    toggle:UnlockHighlight()
    if label then label:SetTextColor(1, 0.82, 0) end
  end
end
function R.applyWheel()
  if not wheel then return end
  if InCombatLockdown() then dirty = true return end
  if ClearOverrideBindings and SetOverrideBindingClick then
    ClearOverrideBindings(closer)
    if wheelOn() then
      SetOverrideBindingClick(closer, true, "MOUSEWHEELUP", "AuDHDRareWheel")
      SetOverrideBindingClick(closer, true, "MOUSEWHEELDOWN", "AuDHDRareWheel")
    end
    if keysOn() then
      -- the slot's button acts on the press the game's "cast on key down" setting picks: /click sends that press
      local onDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
      local name = list[idx] and list[idx].name
      for _, kt in ipairs(R.actionKeys()) do
        local b = keyButton(kt[2])
        b:SetAttribute("macrotext", ("/tar %s\n/click %s LeftButton %s"):format(name, kt[2], onDown and "true" or "false"))
        SetOverrideBindingClick(closer, true, kt[1], "AuDHDRareKey" .. kt[2])
      end
    end
  end
  lit(wheelToggle, AuDHDDB.rareWheel)
  lit(keysToggle, AuDHDDB.rareKeys)
end

local function makeButton()
  if button then return button end
  button = ns.newFrame("Rare", "Button", "AuDHDRareButton", UIParent, "SecureActionButtonTemplate,BackdropTemplate")
  -- even gaps all round: the rare's face on the left, the buttons on the right, everything centred top to bottom
  button:SetSize(300, 44)
  if button.SetBackdrop then
    button:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                         tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    button:SetBackdropColor(0.25, 0, 0, 0.9)
  end
  local pos = AuDHDDB.rareButton
  if pos then button:SetPoint(pos.p, UIParent, pos.rp, pos.x, pos.y) else button:SetPoint("TOP", UIParent, "TOP", 0, -180) end
  button:RegisterForClicks("AnyUp", "AnyDown")
  button:SetAttribute("type", "macro")
  button:SetMovable(true)
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
  button:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    AuDHDDB.rareButton = { p = p, rp = rp, x = x, y = y }
  end)
  -- the rare's face: its model, zoomed to the head, in a dark frame; the skull while it loads or when the game can't
  -- show it
  button.face = CreateFrame("Frame", nil, button, "BackdropTemplate")
  button.face:SetSize(34, 34)
  button.face:SetPoint("LEFT", 5, 0)
  if button.face.SetBackdrop then
    button.face:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    button.face:SetBackdropColor(0, 0, 0, 0.8)
    button.face:SetBackdropBorderColor(0.8, 0.6, 0.2, 0.9)
  end
  button.icon = button.face:CreateTexture(nil, "ARTWORK")
  button.icon:SetSize(24, 24)
  button.icon:SetPoint("CENTER")
  button.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
  button.model = CreateFrame("PlayerModel", nil, button.face)
  button.model:SetPoint("TOPLEFT", 1, -1)
  button.model:SetPoint("BOTTOMRIGHT", -1, 1)
  button.model:Hide()
  button.text = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  button.text:SetPoint("LEFT", button.face, "RIGHT", 8, 0)
  button.text:SetPoint("RIGHT", -152, 0)
  button.text:SetJustifyH("LEFT")
  button.text:SetWordWrap(false)
  -- feel like a button: lit on hover, pressed in while held, a click sound, and under it whether the click found the
  -- rare
  local hl = button:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 3, -3)
  hl:SetPoint("BOTTOMRIGHT", -3, 3)
  hl:SetColorTexture(1, 0.8, 0.3, 0.18)
  button:HookScript("OnMouseDown", function(self)
    self.face:SetPoint("LEFT", 6, -1)
    if self.SetBackdropColor then self:SetBackdropColor(0.12, 0, 0, 0.95) end
  end)
  button:HookScript("OnMouseUp", function(self)
    self.face:SetPoint("LEFT", 5, 0)
    if self.SetBackdropColor then self:SetBackdropColor(0.25, 0, 0, 0.9) end
  end)
  button.status = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  button.status:SetPoint("TOP", button, "BOTTOM", 0, -4)
  -- the x: a secure click, so it can hide the (secure) button and clear the wheel's bindings in combat; the list
  -- empties after it
  local ok, close = pcall(ns.newFrame, "Rare", "Button", nil, button, "UIPanelCloseButtonNoScripts,SecureHandlerClickTemplate")
  if not ok then close = ns.newFrame("Rare", "Button", nil, button, "UIPanelCloseButton,SecureHandlerClickTemplate") end
  closer = close
  close:SetSize(24, 24)
  close:SetPoint("RIGHT", -8, 0)
  close:SetFrameRef("rare", button)
  close:SetAttribute("_onclick", [[ self:ClearBindings() self:GetFrameRef("rare"):Hide() ]])
  close:HookScript("OnClick", function() R.hideButton() end)
  -- the wheel toggle: on (lit, green) the mouse wheel targets too; again to go back to clicks only
  wheelToggle = ns.newFrame("Rare", "Button", nil, button, "UIPanelButtonTemplate")
  wheelToggle:SetSize(54, 24)
  wheelToggle:SetPoint("RIGHT", close, "LEFT", -6, 0)
  wheelToggle:SetText("Wheel")
  wheelToggle:SetScript("OnClick", function()
    AuDHDDB.rareWheel = not AuDHDDB.rareWheel or nil
    PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    local msg = AuDHDDB.rareWheel and "|cff40ff40Mouse wheel targets it too|r" or "|cffffd100Click only: the wheel zooms again|r"
    if InCombatLockdown() then msg = msg .. " |cffaaaaaa(after this fight)|r" end
    button.status:SetText(msg)
    R.applyWheel()
  end)
  wheelToggle:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Mouse wheel targeting", 1, 1, 1)
    GameTooltip:AddLine(AuDHDDB.rareWheel and "On: scrolling up or down targets the rare (and the next one), not the camera zoom, while this button shows. Click to turn off."
      or "Off: click to make scrolling up or down target the rare while this button shows.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  wheelToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- the keys toggle: on (lit, green) each action bar key targets the rare, then does its own spell
  keysToggle = ns.newFrame("Rare", "Button", nil, button, "UIPanelButtonTemplate")
  keysToggle:SetSize(54, 24)
  keysToggle:SetPoint("RIGHT", wheelToggle, "LEFT", -4, 0)
  keysToggle:SetText("Keys")
  keysToggle:SetScript("OnClick", function()
    AuDHDDB.rareKeys = not AuDHDDB.rareKeys or nil
    PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    local msg = AuDHDDB.rareKeys and "|cff40ff40Your action bar keys target it too|r" or "|cffffd100Your keys only cast again|r"
    if InCombatLockdown() then msg = msg .. " |cffaaaaaa(after this fight)|r" end
    button.status:SetText(msg)
    R.applyWheel()
  end)
  keysToggle:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Action bar keys target it", 1, 1, 1)
    GameTooltip:AddLine(AuDHDDB.rareKeys and "On: each key on your action bars targets the rare, then does its own spell, while this button shows. Click to turn off."
      or "Off: click to make each key on your action bars target the rare first, then do its own spell, while this button shows.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  keysToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Click: /tar " .. (self.name or ""), 1, 1, 1)
    if AuDHDDB.rareWheel then GameTooltip:AddLine("Mouse wheel: the same", 0.25, 1, 0.25) end
    if AuDHDDB.rareKeys then GameTooltip:AddLine("Action bar keys: the same, then their spell", 0.25, 1, 0.25) end
    if #list > 1 then GameTooltip:AddLine(("%d rares near: each click targets the next"):format(#list), 0.6, 0.8, 1) end
    GameTooltip:AddLine("Drag to move", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  button:SetScript("PostClick", function(self, _, down) clicked(self, down, true) end)
  button:Hide()
  -- what the wheel clicks: shown (a binding clicks only a shown button) but not seen
  wheel = ns.newFrame("Rare", "Button", "AuDHDRareWheel", UIParent, "SecureActionButtonTemplate")
  wheel:SetSize(1, 1)
  wheel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
  wheel:SetAlpha(0)
  wheel:EnableMouse(false)
  wheel:RegisterForClicks("AnyUp", "AnyDown")
  wheel:SetAttribute("type", "macro")
  wheel:SetScript("PostClick", function(self, _, down) clicked(self, down, false) end)
  return button
end

function R.applyButton()
  if InCombatLockdown() then dirty = true return end
  dirty = false
  if #list == 0 then
    if button then button:Hide() end
    R.applyWheel()
    return
  end
  if idx > #list then idx = 1 end
  local b = makeButton()
  local e = list[idx]
  b.name, wheel.name = e.name, e.name
  b:SetAttribute("macrotext", "/tar " .. e.name)
  wheel:SetAttribute("macrotext", "/tar " .. e.name)
  b.text:SetText(("Target %s%s"):format(e.name, #list > 1 and ("  |cffaaaaaa(%d/%d)|r"):format(idx, #list) or ""))
  R.showFace(b, e.npc)
  b:Show()
  R.applyWheel()
end
-- the rare's model in the face frame; the skull until it has loaded, and for good if it doesn't
function R.showFace(b, npc)
  if b.faceNpc == npc then return end
  b.faceNpc = npc
  b.model:Hide()
  b.icon:Show()
  if not npc then return end
  pcall(b.model.ClearModel, b.model)
  if not pcall(b.model.SetCreature, b.model, npc) then return end
  local tries = 0
  local function check()
    if b.faceNpc ~= npc then return end
    local ok, file = pcall(b.model.GetModelFileID, b.model)
    if ok and file and not isSecret(file) and file ~= 0 then
      pcall(b.model.SetPortraitZoom, b.model, 1)
      b.model:Show()
      b.icon:Hide()
    elseif tries < 10 then
      tries = tries + 1
      pcall(b.model.SetCreature, b.model, npc)
      C_Timer.After(0.3, check)
    end
  end
  C_Timer.After(0.1, check)
end
function R.showButton(name, npc)
  if not name then return end
  for _, e in ipairs(list) do
    if e.npc == npc or e.name == name then e.at = GetTime() return end
  end
  list[#list + 1] = { npc = npc, name = name, at = GetTime() }
  R.applyButton()
end
-- after a click (the macro has run): the next one
function R.nextButton()
  if #list > 1 then idx = idx % #list + 1 end
  R.applyButton()
end
-- under the button for a few seconds: targeted, or not found (not up, or out of range)
local statusToken = 0
function R.clickResult(name)
  if not (button and button.status and name) then return end
  local t = UnitExists("target") and UnitName("target")
  local got = t and not isSecret(t) and t == name
  button.status:SetText(got and ("|cff40ff40Targeted %s|r"):format(name) or ("|cffff6040%s isn't up nearby|r"):format(name))
  statusToken = statusToken + 1
  local mine = statusToken
  C_Timer.After(3, function() if statusToken == mine and button then button.status:SetText("") end end)
  return got
end
function R.hideButton()
  list, idx = {}, 1
  R.applyButton()
end
-- after combat: what waited. The button stays until its x, however long and however far you go
function R.buttonTick()
  if dirty then R.applyButton() end
end

function R.enable()
  local f = ns.newFrame("Rare", "Frame")
  for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "VIGNETTE_MINIMAP_UPDATED", "VIGNETTES_UPDATED", "PLAYER_REGEN_ENABLED" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_ENABLED" then pcall(R.buttonTick)
    elseif event == "NAME_PLATE_UNIT_ADDED" then pcall(look, unit, "nameplate")
    elseif event:find("^VIGNETTE") then pcall(R.vignettes)
    else pcall(R.scan) end
  end)
  local acc, n = 0, 0
  f:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    pcall(R.scan)
    n = n + 1
    if n % 2 == 0 then
      local ok, err = pcall(R.checkSpawns)
      if not ok then log("RARE_ERROR", { err = tostring(err) }) end
    end
  end)
end

-- /audhd rares all | route | off
function R.command(rest)
  if rest == "all" or (rest == "route" and ns.guide) or rest == "off" then AuDHDDB.rares = rest end
  if not ns.guide then return ("rare alerts: %s (/audhd rares all | off)"):format(mode()) end
  local names = {}
  for npc, w in pairs(routeRares()) do
    if wanted(npc) then names[#names + 1] = w.n end
  end
  table.sort(names)
  return ("rare alerts: %s (/audhd rares all | route | off); the route still needs: %s"):format(mode(),
    #names > 0 and table.concat(names, ", ") or "none")
end
