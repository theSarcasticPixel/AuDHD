-- One-click fishing: with a fishing pole in your hands, one click of your fishing mouse button (settings: right,
-- middle, button 4 or 5, or the space bar, which then doesn't jump while the pole is in your hands) on the world casts
-- Fishing; while your line is out the same click reels it in (the game's
-- "interact with target" on the bobber) and the catch is looted. One click, not a double click: easier on the hands. A
-- key for it can be set in the game's Key Bindings (AuDHD: Fish): the same key casts, then reels in.
-- Addons can't cast on their own: the button is bound to a hidden secure button running /cast. The right button is only
-- bound while nothing is under the cursor (a mob, an NPC, a chest: right-click still does what it always did), a long
-- press turns the camera instead of casting, and a secure handler drops the bindings the moment combat starts.
local _, ns = ...
local F = {}
ns.fishing = F
BINDING_HEADER_AUDHD = "AuDHD"
_G["BINDING_NAME_CLICK AuDHDFishCast:LeftButton"] = "Fish (cast, then reel in)"

local FISHING = 7620           -- Fishing (every rank has the same name)
local QUICK = 0.3              -- seconds: a press longer than this is the camera, not a cast
local MOVE = 12                -- pixels the cursor may move during a click
F.BUTTONS = { { "BUTTON2", "Right button" }, { "BUTTON3", "Middle button" }, { "BUTTON4", "Button 4" }, { "BUTTON5", "Button 5" },
  { "SPACE", "Space bar" } }

local castButton, owner, watcher, ticker
local down, fishingNow, lookStarted, bound

local function log(e, t) if ns.log then ns.log.add(e, t) end end
local function isOn() return not AuDHDDB.fishOff end
local function mouseKey() return AuDHDDB.fishButton or "BUTTON2" end
local function spellName()
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(FISHING) end
  return GetSpellInfo and GetSpellInfo(FISHING)
end
local function hasPole()
  local id = GetInventoryItemID("player", 16)
  if not id then return false end
  local info = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
  local classID, subID = select(6, info(id))
  return classID == 2 and subID == 20   -- a weapon: fishing pole
end
local function knowsFishing()
  local name = spellName()
  return name and (C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name) or GetSpellInfo and GetSpellInfo(name)) and true or false
end
local function ready() return isOn() and hasPole() and knowsFishing() and not InCombatLockdown() end

-- something the right button is for under the cursor: a unit, or an object the game shows a tooltip for
local function somethingThere()
  if UnitExists("mouseover") then return true end
  -- (a tooltip left fading after the cursor moved away doesn't count)
  return GameTooltip and GameTooltip:IsShown() and GameTooltip:GetOwner() == UIParent and GameTooltip:GetAlpha() >= 0.99 or false
end

-- the key you bound to AuDHD: Fish
local function fishKeys()
  return { GetBindingKey and GetBindingKey("CLICK AuDHDFishCast:LeftButton") }
end

-- what your fishing button (and key) do now; only touched when it changes
local held, reeling
local recast   -- the line is out but your key can't reach the bobber: the key casts a new line (setting, off by default)
local MOUSE = { BUTTON2 = "RightButton", BUTTON3 = "MiddleButton", BUTTON4 = "Button4", BUTTON5 = "Button5" }
local function keyName(k) return k:match(".*%-(.+)$") or k end   -- "SHIFT-F": F
-- a mouse button among the bindings that change (the fishing button, an AuDHD: Fish key): only then does a held mouse
-- button or a camera turn matter
local function usesMouse()
  if MOUSE[mouseKey()] then return true end
  for _, k in ipairs(fishKeys()) do if MOUSE[keyName(k)] then return true end end
  return false
end
-- any mouse button down, or the game turning the camera: the bindings stay as they are. The game's own camera turn (a
-- right press with a mob under the cursor) ends on the release of the binding it began with; swapping the right button
-- to the cast mid-turn swallowed that release and left the camera locked to the mouse, nothing clickable
local MOUSE_BUTTONS = { "LeftButton", "RightButton", "MiddleButton", "Button4", "Button5" }
local function anyButtonDown()
  if not IsMouseButtonDown then return false end
  for _, b in ipairs(MOUSE_BUTTONS) do if IsMouseButtonDown(b) then return true end end
  return false
end
local gameLook   -- the game began a camera turn on the right button while fishing
local function busyMouse()
  local looking = IsMouselooking and IsMouselooking()
  if looking and not lookStarted then
    if IsMouseButtonDown and IsMouseButtonDown("RightButton") then gameLook = true
    elseif gameLook then
      -- the right button is up and the camera still turns: the release went missing, so let go of it here
      gameLook = nil
      if MouselookStop then MouselookStop() end
      looking = false
    end
  elseif not looking then gameLook = nil end
  return looking or anyButtonDown()
end
-- a change that has to wait (a mouse button held, the camera turning) is tried again 10 times a second until it's made:
-- waiting for the next event left the key on reel with no line out
local waitTicker
local bind
local function waitOver()
  if waitTicker and waitTicker.Cancel then waitTicker:Cancel() end
  waitTicker = nil
end
local function waitFor(why)
  if waitTicker then return end
  log("FISH_WAIT", { why = why, now = bound and bound:match("^%l+") or "nothing" })
  waitTicker = C_Timer.NewTicker(0.1, function() bind() end)
end
function bind()
  if InCombatLockdown() or not owner then return waitOver() end
  -- (first: it also lets go of a camera turn whose release went missing)
  local busy = usesMouse() and busyMouse()
  local want
  if ready() then
    local key = mouseKey()
    if fishingNow and recast then
      if key ~= "BUTTON2" or not somethingThere() then want = "cast" end
    elseif fishingNow or reeling() then want = "reel"
    elseif key ~= "BUTTON2" or not somethingThere() then want = "cast" end
  end
  local tag = want and (want .. mouseKey()) or nil
  if tag == bound then return waitOver() end
  if held() then return waitFor("button held") end
  if busy then return waitFor(IsMouselooking and IsMouselooking() and "camera" or "mouse") end
  waitOver()
  bound = tag
  ClearOverrideBindings(owner)
  if want == "reel" then
    -- the line is out: reel in
    SetOverrideBinding(owner, true, mouseKey(), "INTERACTTARGET")
    for _, k in ipairs(fishKeys()) do SetOverrideBinding(owner, true, k, "INTERACTTARGET") end
  elseif want == "cast" then
    SetOverrideBindingClick(owner, true, mouseKey(), "AuDHDFishCast", "LeftButton")
  end
end

-- soft targeting on only while the line is out, so "interact with target" finds the bobber and nothing else, and its
-- search widened (all round you, 30 yards) so a bobber off to one side or far out is found too. The game saves these
-- settings, so the old values are kept in ours (AuDHDDB.fishSoftTarget, fishSoftWide) and put back when the line comes
-- in, as combat starts, at logout and at the next login (after a crash)
local WIDE = { SoftTargetInteractArc = 2, SoftTargetInteractRange = 30 }
local function softTarget(on)
  if not SetCVar or not GetCVar then return end
  if on then
    if not AuDHDDB.fishSoftTarget then
      local old = GetCVar("SoftTargetInteract")
      if old ~= nil and tonumber(old) ~= 3 then
        AuDHDDB.fishSoftTarget = old
        pcall(SetCVar, "SoftTargetInteract", "3")
      end
    end
    if not AuDHDDB.fishSoftWide then
      local old = {}
      for k, v in pairs(WIDE) do
        local was = GetCVar(k)
        if tonumber(was) and tonumber(was) < v then old[k] = was pcall(SetCVar, k, tostring(v)) end
      end
      AuDHDDB.fishSoftWide = next(old) and old or nil
    end
  elseif not InCombatLockdown() then
    if AuDHDDB.fishSoftTarget then
      pcall(SetCVar, "SoftTargetInteract", AuDHDDB.fishSoftTarget)
      AuDHDDB.fishSoftTarget = nil
    end
    if AuDHDDB.fishSoftWide then
      for k, v in pairs(AuDHDDB.fishSoftWide) do pcall(SetCVar, k, v) end
      AuDHDDB.fishSoftWide = nil
    end
  end
end

-- the bobber is what your key would interact with now: true, false, or nil when the game can't say (it has never named
-- the bobber as that target this session, so its "nothing" can't be believed)
local BOBBER = "35591"
local softWorks
local function bobberSeen()
  local ok, guid = pcall(UnitGUID, "softinteract")
  if not ok then return nil end
  if type(guid) == "string" and guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") == BOBBER then
    softWorks = true
    return true
  end
  if softWorks then return false end
  return nil
end
F.bobberSeen = bobberSeen   -- (the smoke test)
F.softTarget = softTarget

-- the splash louder while a pole is in your hands: sound effects up to the splash volume (the settings' slider, 100% by
-- default), music and the
-- ambience (the water's own noise) down to a third, sound kept on with the game in the background. What they were is
-- saved, so a crash with the pole out still puts them back at the next login.
local LOUD = { Sound_EnableAllSound = function() return "1" end, Sound_EnableSFX = function() return "1" end,
               Sound_EnableSoundWhenGameIsInBG = function() return "1" end, Sound_SFXVolume = function() return ("%.2f"):format(F.volume() / 100) end,
               Sound_MusicVolume = function(v) return ("%.2f"):format((tonumber(v) or 0) / 3) end,
               Sound_AmbienceVolume = function(v) return ("%.2f"):format((tonumber(v) or 0) / 3) end }
local function loud(on)
  if not SetCVar or not GetCVar then return end
  if on then
    if AuDHDDB.fishSound then return end
    local old = {}
    for k, f in pairs(LOUD) do
      local v = GetCVar(k)
      if v ~= nil then old[k] = v pcall(SetCVar, k, f(v)) end
    end
    AuDHDDB.fishSound = old
  elseif AuDHDDB.fishSound then
    for k, v in pairs(AuDHDDB.fishSound) do pcall(SetCVar, k, v) end
    AuDHDDB.fishSound = nil
  end
end

-- your fishing skill: { rank, rank with the lure's bonus }, from the skill list. The list only has the skills under
-- open headers: a collapsed "Secondary Skills" hid Fishing, read as no skill, and no lure ever went on. Closed headers
-- are opened for the read and closed again.
local reopening = 0   -- (until then, SKILL_LINES_CHANGED is our own opening and closing)
local FISHING_LINE = 356
local function skill()
  -- the professions list first: Fishing is skill line 356 whatever the language
  if GetProfessions and GetProfessionInfo then
    local fish = select(4, GetProfessions())
    if fish then
      local _, _, rank, _, _, _, line, mod = GetProfessionInfo(fish)
      if rank and (line == nil or line == FISHING_LINE) then return rank, rank + (mod or 0) end
    end
  end
  local want = spellName()
  if not (GetNumSkillLines and GetSkillLineInfo) or not want then return nil end
  local function find()
    for i = 1, GetNumSkillLines() do
      local name, header, _, rank, _, mod = GetSkillLineInfo(i)
      if not header and name == want then return rank, rank + (mod or 0) end
    end
  end
  local rank, total = find()
  if rank or not (ExpandSkillHeader and CollapseSkillHeader) then return rank, total end
  local opened = {}
  for i = GetNumSkillLines(), 1, -1 do
    local name, header, expanded = GetSkillLineInfo(i)
    if header and not expanded then opened[#opened + 1] = name ExpandSkillHeader(i) end
  end
  if #opened == 0 then return nil end
  reopening = GetTime() + 1
  rank, total = find()
  for _, h in ipairs(opened) do
    for i = 1, GetNumSkillLines() do
      local name, header = GetSkillLineInfo(i)
      if header and name == h then CollapseSkillHeader(i) break end
    end
  end
  return rank, total
end

-- lures: the biggest bonus your skill can use (the game's skill needed to put each one on)
local LURES = {
  { 6533, 100, 100 },   -- Aquadynamic Fish Attractor: +100, needs 100
  { 6532, 75, 100 },    -- Bright Baubles: +75, needs 100
  { 7307, 75, 100 },    -- Flesh Eating Worm: +75, needs 100
  { 6811, 50, 50 },     -- Aquadynamic Fish Lens: +50, needs 50
  { 6530, 50, 50 },     -- Nightcrawlers: +50, needs 50
  { 6529, 25, 0 },      -- Shiny Bauble: +25, any skill
}
local function count(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  return GetItemCount and GetItemCount(id) or 0
end
-- one you can use: not above your level (FishGear's check)
local function usable(id) return not (ns.fishGear and ns.fishGear.canUse) or ns.fishGear.canUse(id) end
-- the lure to put on now: none when the pole has one, or none is in your bags
local function lureToUse()
  if AuDHDDB.fishLureOff or not GetWeaponEnchantInfo then return nil end
  if GetWeaponEnchantInfo() then return nil end   -- the main hand (the pole) has one
  local rank = skill()
  if not rank then
    -- the skill can't be read: the lure that needs the least (the game says no if it's too much)
    for i = #LURES, 1, -1 do if count(LURES[i][1]) > 0 and usable(LURES[i][1]) then return LURES[i][1] end end
    return nil
  end
  for _, l in ipairs(LURES) do
    if rank >= l[3] and count(l[1]) > 0 and usable(l[1]) then return l[1] end
  end
end

-- a long press or a drag isn't a cast: the click goes through with nothing to do (attributes can change in PreClick
-- out of combat; the bindings are gone in combat anyway)
local function quickClick()
  if not down then return true end
  local x, y = GetCursorPosition()
  return GetTime() - down.t <= QUICK and (x - down.x) ^ 2 + (y - down.y) ^ 2 <= MOVE ^ 2
end

local function make()
  castButton = CreateFrame("Button", "AuDHDFishCast", UIParent, "SecureActionButtonTemplate")
  castButton:RegisterForClicks("AnyUp")
  -- on the release, whatever "cast on key down" is set to (else the game drops the release: nothing happens)
  castButton:SetAttribute("useOnKeyDown", false)
  castButton:SetAttribute("type", "macro")
  castButton:SetScript("PreClick", function(self)
    if InCombatLockdown() then return end
    -- nothing while something is being cast (the lure going on: a second click mustn't cut it short)
    local busy = UnitCastingInfo and UnitCastingInfo("player")
    self:SetAttribute("type", quickClick() and not busy and "macro" or nil)
    -- +fishing food in your bags and its buff not on you: this click eats it (nothing while you're still eating); then
    -- no lure on the pole and one in your bags: this click puts it on; then the cast
    local food = ns.fishGear and ns.fishGear.food()
    if food == "wait" then self:SetAttribute("type", nil) return end
    local lure = not food and lureToUse()
    local name = spellName()
    if food then self:SetAttribute("macrotext", "/use item:" .. food)
    elseif lure then self:SetAttribute("macrotext", "/use item:" .. lure .. "\n/use 16")
    elseif name then self:SetAttribute("macrotext", "/cast " .. name) end
  end)
  castButton:SetScript("PostClick", function(self)
    if not InCombatLockdown() then self:SetAttribute("type", "macro") end
  end)
  -- shown (a hidden button may not take the click) but invisible and out of the mouse's way
  castButton:SetSize(1, 1)
  castButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
  castButton:SetAlpha(0)
  castButton:EnableMouse(false)
  owner = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
  owner:SetAttribute("_onstate-combat", [[ if newstate == "on" then self:ClearBindings() end ]])
  RegisterStateDriver(owner, "combat", "[combat] on; off")
end

-- the cast: the spell's name in your language
local function setMacro()
  local name = spellName()
  if name and castButton and not InCombatLockdown() then castButton:SetAttribute("macrotext", "/cast " .. name) end
end

local function buttonName(b)
  return ({ RightButton = "BUTTON2", MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" })[b]
end

-- the camera turn we started on a held right button ends when the button is up, read from the button itself 20 times a
-- second: the game may not send the release while the camera turns, and the binding may have changed since
local lookTicker
local function releaseLook()
  if lookTicker then if lookTicker.Cancel then lookTicker:Cancel() end lookTicker = nil end
  if lookStarted then lookStarted = nil if IsMouselooking() then MouselookStop() end end
end
local function startLook()
  MouselookStart() lookStarted = true
  if lookTicker then return end
  lookTicker = C_Timer.NewTicker(0.05, function()
    if not IsMouseButtonDown("RightButton") then releaseLook() down = nil end
  end)
end

-- your fishing button is held down now: its binding stays as it is until you let go
function held()
  return (down or lookStarted) and IsMouseButtonDown(MOUSE[mouseKey()]) or false
end

-- The line just came in (a catch, or the line pulled in early): your fishing key stays on reel until you let go of it
-- and the catch is looted. The reel is on the key's press; put straight back to the cast, its release cast a new line,
-- which could cut the loot off. The game says whether a key is down (IsKeyDown); without that the key waits WAIT
-- seconds. Never longer than LONGEST.
local WAIT, LOOT_WAIT, LONGEST = 1, 0.3, 3
local reelEnd, reelLast, looting, caught, lineAt, lineSecs, waitBy, reelTicker
-- one of your fishing keys down now (the AuDHD: Fish keys, the space bar as the fishing button); nil: the game can't tell
local function keyHeld()
  local list = fishKeys()
  if not MOUSE[mouseKey()] then list[#list + 1] = mouseKey() end
  for _, k in ipairs(list) do
    local b, isDown = MOUSE[keyName(k)], nil
    if b then isDown = IsMouseButtonDown(b)
    else
      if type(IsKeyDown) ~= "function" then return nil end
      local ok, d = pcall(IsKeyDown, keyName(k))
      if not ok then return nil end
      isDown = d
    end
    if isDown then return true end
  end
  return false
end
function reeling()
  if not reelEnd then return false end
  local now = GetTime()
  if now >= reelLast then return false end
  return looting or now < reelEnd or keyHeld() == true
end
-- the wait over: what the line did, for the log
local function reelDone()
  log("FISH_IN", { secs = lineSecs, looted = caught and "yes" or "no", wait = waitBy })
  reelEnd, looting, caught = nil, nil, nil
end
local function reelTick()
  if not reelEnd or reeling() then return end
  if reelTicker and reelTicker.Cancel then reelTicker:Cancel() end
  reelTicker = nil
  reelDone()
  bind()
end
local function lineIn()
  local now = GetTime()
  local canTell = keyHeld() ~= nil
  reelEnd, reelLast = now + (canTell and LOOT_WAIT or WAIT), now + LONGEST
  waitBy = canTell and "key" or "timer"
  lineSecs = lineAt and math.floor(now - lineAt + 0.5) or nil
  if not reelTicker then reelTicker = C_Timer.NewTicker(0.05, reelTick) end
end
F.reeling = function() return reeling() end   -- (the smoke test)

-- your fishing key's presses while the line is out or just in, or while it's on reel with no line out, for the log
-- (passed on to the game as always)
local function onReel() return bound ~= nil and bound:find("^reel") ~= nil end
local SEEN = { [true] = "yes", [false] = "no" }
local function logPress(key)
  if fishingNow or reelEnd or onReel() then
    log("FISH_PRESS", { key = key, line = fishingNow and "out" or reelEnd and "in" or "none", bobber = SEEN[bobberSeen()] or "?",
      does = bound and bound:match("^%l+") or "nothing" })
  end
end

-- The line out a second, and your key unable to reach the bobber for half a second (the game names no bobber as its
-- target: too far, or something else in the way): out of reach. With the recast setting on, the key casts a new line
-- instead of doing nothing, back to the reel the moment the bobber can be reached again; with the chime on
-- (AuDHDDB.fishFarChime), your reminder sound plays, once a line
local RECAST_AFTER, RECAST_MISS = 1, 0.5
local missSince, lineTicker, lineGUID, chimed
local function recastOn() return AuDHDDB.fishRecast and true or false end
local function chimeOn() return AuDHDDB.fishFarChime and true or false end
local function lineWatch()
  if not fishingNow then return end
  local now = GetTime()
  if bobberSeen() == false then missSince = missSince or now else missSince = nil end
  local out = missSince ~= nil and now - missSince >= RECAST_MISS and now - (lineAt or now) >= RECAST_AFTER
  if out and not chimed then
    chimed = true
    log("FISH_FAR", { secs = math.floor(now - (lineAt or now) + 0.5) })
    if chimeOn() and ns.sound then ns.sound.play() end
  end
  local far = recastOn() and out
  if far ~= recast then
    recast = far
    bind()
  end
end
local function lineWatchOff()
  if lineTicker and lineTicker.Cancel then lineTicker:Cancel() end
  lineTicker, missSince, recast, chimed = nil, nil, false, nil
end
local keys = ns.newFrame("Fishing", "Frame", nil, UIParent)
keys:EnableKeyboard(true)
if keys.SetPropagateKeyboardInput then keys:SetPropagateKeyboardInput(true) end
keys:SetScript("OnKeyDown", function(_, key)
  if not (fishingNow or reelEnd or onReel()) then return end
  local list = fishKeys()
  list[#list + 1] = mouseKey()
  for _, k in ipairs(list) do if keyName(k) == key then return logPress(key) end end
end)

local function mouse(e, button)
  if buttonName(button) ~= mouseKey() then return end
  if e == "GLOBAL_MOUSE_UP" then
    -- (the cast button's PreClick has read the press by now)
    C_Timer.After(0, function() down = nil bind() end)
    return releaseLook()
  end
  if not bound then return end
  logPress(mouseKey())
  local x, y = GetCursorPosition()
  local t = GetTime()
  down = { t = t, x = x, y = y }
  -- held: turn the camera (the button is bound to the cast, which would stop the right button turning it)
  if mouseKey() == "BUTTON2" then
    C_Timer.After(QUICK, function()
      if down and down.t == t and IsMouseButtonDown("RightButton") and not IsMouselooking() then startLook() end
    end)
  end
end

local showZone, showLevels
local function watch()
  loud(not AuDHDDB.fishLoudOff and hasPole())
  if showZone then showZone() end
  local want = ready()
  for _, e in ipairs({ "GLOBAL_MOUSE_DOWN", "GLOBAL_MOUSE_UP", "UPDATE_MOUSEOVER_UNIT" }) do
    if want then watcher:RegisterEvent(e) else watcher:UnregisterEvent(e) end
  end
  if want then setMacro() else fishingNow = nil end
  softTarget(want and fishingNow)
  -- the right button: re-checked as the cursor moves over things (objects don't send an event)
  if want and mouseKey() == "BUTTON2" then
    if not ticker then ticker = C_Timer.NewTicker(0.1, bind) end
  elseif ticker then
    if ticker.Cancel then ticker:Cancel() end
    ticker = nil
  end
  bind()
end

local function isFishingCast(unit, spellID)
  if unit ~= "player" then return false end
  local name = spellID and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID) or GetSpellInfo and GetSpellInfo(spellID))
  return name ~= nil and name == spellName()
end

watcher = ns.newFrame("Fishing", "Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED",
                     "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "LOOT_READY", "LOOT_CLOSED", "UPDATE_BINDINGS", "PLAYER_LOGOUT",
                     "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "SKILL_LINES_CHANGED" }) do
  watcher:RegisterEvent(e)
end
watcher:SetScript("OnEvent", function(_, e, a, b, c)
  if e == "GLOBAL_MOUSE_DOWN" or e == "GLOBAL_MOUSE_UP" then return mouse(e, a) end
  if e == "UPDATE_MOUSEOVER_UNIT" then return bind() end
  if e == "SKILL_LINES_CHANGED" and GetTime() < reopening then return end
  if e == "ZONE_CHANGED_NEW_AREA" or e == "ZONE_CHANGED" or e == "ZONE_CHANGED_INDOORS" or e == "SKILL_LINES_CHANGED" then
    return showLevels()
  end
  if e == "PLAYER_LOGIN" then loud(false) softTarget(false) make() showLevels() return watch() end   -- (put back what a crash left)
  if e == "PLAYER_LOGOUT" then loud(false) return softTarget(false) end
  if not owner then return end
  if e == "UNIT_SPELLCAST_CHANNEL_START" then
    if isFishingCast(a, c) then
      if reelEnd then reelDone() end
      lineWatchOff()
      fishingNow, lineAt, caught, looting, lineGUID = true, GetTime(), nil, nil, b softTarget(true) bind()
      log("FISH_CAST", { arc = GetCVar and GetCVar("SoftTargetInteractArc"), range = GetCVar and GetCVar("SoftTargetInteractRange") })
      if recastOn() or chimeOn() then lineTicker = C_Timer.NewTicker(0.1, lineWatch) end
    end
    return
  end
  if e == "UNIT_SPELLCAST_CHANNEL_STOP" then
    -- (a new line cast over the old one: the old one's stop may come after the new one's start)
    local old = type(b) == "string" and b ~= "" and type(lineGUID) == "string" and lineGUID ~= "" and b ~= lineGUID
    if fishingNow and isFishingCast(a, c) and not old then lineWatchOff() fishingNow = nil softTarget(false) lineIn() bind() end
    return
  end
  if e == "LOOT_READY" then
    -- the catch: looted for you (the reel was one click; no loot window to click through)
    if isOn() and IsFishingLoot and IsFishingLoot() then
      looting, caught = true, true   -- (the loot may come before the line is in)
      for i = GetNumLootItems(), 1, -1 do LootSlot(i) end
    end
    return
  end
  if e == "LOOT_CLOSED" then looting = nil return end
  if e == "PLAYER_REGEN_DISABLED" then   -- (the secure handler cleared them)
    fishingNow, bound, down, reelEnd, looting = nil, nil, nil, nil, nil
    waitOver() lineWatchOff() releaseLook() softTarget(false) return
  end
  watch()
end)

-- the fishing skill each zone needs before fish stop getting away (the classic game's values; lakes in cities and
-- starting zones are the easiest). By the map's ID.
local ZONE_SKILL = {
  [1411] = 25, [1412] = 25, [1420] = 25, [1426] = 25, [1429] = 25, [1438] = 25,                 -- starting zones
  [1453] = 25, [1454] = 25, [1455] = 25, [1456] = 25, [1457] = 25, [1458] = 25,                 -- cities
  [1413] = 75, [1421] = 75, [1432] = 75, [1436] = 75, [1439] = 75,                              -- Barrens, Silverpine, Loch Modan, Westfall, Darkshore
  [1424] = 150, [1431] = 150, [1433] = 150, [1437] = 150, [1440] = 150, [1442] = 150,           -- Hillsbrad, Duskwood, Redridge, Wetlands, Ashenvale, Stonetalon
  [1416] = 225, [1417] = 225, [1434] = 225, [1435] = 225, [1441] = 225, [1443] = 225, [1445] = 225, -- Alterac, Arathi, Stranglethorn, Swamp of Sorrows, Thousand Needles, Desolace, Dustwallow
  [1422] = 300, [1425] = 300, [1444] = 300, [1446] = 300, [1447] = 300, [1448] = 300, [1449] = 300, [1450] = 300, -- W. Plaguelands, Hinterlands, Feralas, Tanaris, Azshara, Felwood, Un'Goro, Moonglade
  [1423] = 330, [1428] = 330, [1430] = 330, [1451] = 330, [1452] = 330,                         -- E. Plaguelands, Burning Steppes, Deadwind, Silithus, Winterspring
}
F.ZONE_SKILL = ZONE_SKILL
-- a zone's map, also from a smaller map inside it (a cave, a town)
local function zoneSkill(mapID)
  for _ = 1, 4 do
    if not mapID then return nil end
    if ZONE_SKILL[mapID] then return ZONE_SKILL[mapID] end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    mapID = info and info.parentMapID
  end
end
-- The zone's number in the colours of a quest's difficulty, from your skill without a lure: red: too high even with the
-- best lure you have; orange: fine with a lure in your bags (or the one on the pole); yellow: about your skill; green:
-- below it, fewer skill-ups; grey: far below, none. (GREEN and GREY are how far your skill is past the zone's: a guess,
-- to be checked in game.)
local GREEN, GREY = 25, 75
local function bestLure(rank)
  for _, l in ipairs(LURES) do
    if rank >= l[3] and count(l[1]) > 0 then return l[2] end
  end
  return 0
end
F.bestLure = bestLure
function F.isLure(id)
  for _, l in ipairs(LURES) do if l[1] == id then return true end end
  return false
end
local function levelColor(need, rank, total)
  local reach = rank + math.max(total - rank, bestLure(rank))
  if reach < need then return "|cffff1919", "too high" end
  if rank < need then return "|cffff8040", "lure needed" end
  if rank < need + GREEN then return "|cffffff00", "on par" end
  if rank < need + GREY then return "|cff40bf40", "fewer skill-ups" end
  return "|cff9d9d9d", "no skill-ups"
end
F.levelColor = levelColor
-- "Fishing: 75 (you: 68)", the 75 coloured as above
local function levelText(need)
  if not need then return nil end
  local rank, total = skill()
  if not rank then return ("Fishing: %d"):format(need) end
  local color = levelColor(need, rank, total)
  return ("Fishing: %s%d|r (you: %d%s)"):format(color, need, total, total ~= rank and " with lure" or "")
end

-- under the minimap, while a pole is in your hands (setting "fishZoneOff")
local zoneLabel, zoneValue
function showZone()
  if not zoneLabel then
    zoneLabel = ns.newFrame("Fishing", "Frame", nil, UIParent)
    zoneLabel:SetSize(200, 16)
    zoneLabel:SetPoint("TOP", Minimap, "BOTTOM", 0, -22)
    zoneLabel.text = zoneLabel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    zoneLabel.text:SetAllPoints(zoneLabel)
  end
  local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local text = not AuDHDDB.fishZoneOff and hasPole() and levelText(zoneSkill(mapID)) or nil
  zoneValue = text
  zoneLabel.text:SetText(text or "")
  zoneLabel:SetShown(text ~= nil)
end
F.zoneText = function() return zoneValue end

-- the top right corner of the world map, for the zone it shows (pole or not; setting "fishMapOff")
local mapLabel, mapValue
local function showMap()
  local wm = WorldMapFrame
  if not wm then return end
  if not mapLabel then
    local sc = wm.ScrollContainer
    local parent = sc and sc.GetFrameLevel and sc or wm
    mapLabel = ns.newFrame("Fishing", "Frame", nil, parent)
    mapLabel:SetSize(240, 20)
    mapLabel:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -8)
    mapLabel:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
    mapLabel.text = mapLabel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mapLabel.text:SetPoint("TOPRIGHT")
    mapLabel.text:SetJustifyH("RIGHT")
    -- the map can change while open (zooming out, the dropdown): looked at again 4 times a second
    local last, wait = nil, 0
    mapLabel:SetScript("OnUpdate", function(_, dt)
      wait = wait - dt
      if wait > 0 then return end
      wait = 0.25
      local id = wm.GetMapID and wm:GetMapID()
      if id ~= last then last = id showMap() end
    end)
    mapLabel.last = function() last = nil end
  end
  local id = not AuDHDDB.fishMapOff and wm.GetMapID and wm:GetMapID()
  local text = id and levelText(zoneSkill(id)) or nil
  mapValue = text
  mapLabel.text:SetText(text or "")
  mapLabel.text:SetShown(text ~= nil)
end
F.mapText = function() return mapValue end

function showLevels() showZone() showMap() end

-- what one-click fishing sees now: which part is missing when a click does nothing
local function status()
  local id = GetInventoryItemID("player", 16)
  local item = id and (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or GetItemInfo and GetItemInfo(id)) or nil
  local parts = {
    "on: " .. (isOn() and "yes" or "no"),
    "pole: " .. (hasPole() and "yes" or "no") .. (item and (" (" .. item .. ")") or id and "" or " (nothing in the main hand)"),
    "Fishing spell: " .. (knowsFishing() and "yes" or "no") .. " (" .. tostring(spellName()) .. ")",
    "button: " .. mouseKey(),
    "now: " .. (bound and bound:gsub("BUTTON%d", "") or "nothing bound") .. (fishingNow and ", line out" or ""),
    "in combat: " .. (InCombatLockdown() and "yes" or "no"),
    "skill: " .. tostring(skill() or "can't read it"),
    "lure: " .. (AuDHDDB.fishLureOff and "off" or (GetWeaponEnchantInfo and GetWeaponEnchantInfo()) and "one on the pole"
      or (function() local id = lureToUse() return id and ("item " .. id .. " next click") or "none in the bags" end)()),
    "recast when the bobber is out of reach: " .. (recastOn() and "on" or "off"),
    "chime when the bobber is out of reach: " .. (chimeOn() and "on" or "off"),
    "food: " .. (AuDHDDB.fishFoodOff and "off" or tostring(ns.fishGear and ns.fishGear.food() or "none to have now")),
    "gear: " .. (AuDHDDB.fishGearOff and "off" or "on") .. (ns.fishGear and ns.fishGear.busy() and ", swapping" or ""),
    "set up: " .. (owner and castButton and "yes" or "no") .. ", cast: " .. tostring(castButton and castButton:GetAttribute("macrotext")),
  }
  if mouseKey() == "BUTTON2" and somethingThere() then parts[#parts + 1] = "the right button is left alone: something is under the cursor" end
  return "fishing: " .. table.concat(parts, "; ")
end

-- /audhd fish [on|off|right|middle|4|5|status|go|loud on|off|volume <10-100>|lure on|off|zone on|off|map on|off|gear on|off|
-- food on|off|button on|off|recast on|off]
function F.command(arg)
  arg = (arg or ""):lower()
  if arg == "status" then return status() end
  local vol = tonumber(arg:match("^volume%s*(%d+)$"))
  if vol then
    vol = math.max(10, math.min(100, vol))
    AuDHDDB.fishVolume = vol ~= 100 and vol or nil
    -- already loud: just the new level (what to put back stays what it was)
    if AuDHDDB.fishSound and SetCVar then pcall(SetCVar, "Sound_SFXVolume", ("%.2f"):format(vol / 100)) end
    return ("splash volume %d%%"):format(vol)
  end
  if arg == "go" then
    if ns.fishGear then ns.fishGear.go() end
    return "fishing gear: swapping"
  end
  for word, key in pairs({ lure = "fishLureOff", zone = "fishZoneOff", map = "fishMapOff", gear = "fishGearOff",
                           food = "fishFoodOff", button = "fishBtnOff" }) do
    local v = arg:match("^" .. word .. "%s*(%a*)$")
    if v then
      if v == "on" or v == "off" then AuDHDDB[key] = v == "off" or nil end
      showLevels()
      if ns.fishGear then ns.fishGear.check() ns.fishGear.show() end
      return ("fishing %s: %s"):format(word, AuDHDDB[key] and "off" or "on")
    end
  end
  local rc = arg:match("^recast%s*(%a*)$")
  if rc then
    if rc == "on" or rc == "off" then AuDHDDB.fishRecast = rc == "on" or nil end
    return "a new cast when the bobber is out of reach: " .. (recastOn() and "on" or "off")
  end
  local ch = arg:match("^chime%s*(%a*)$")
  if ch then
    if ch == "on" or ch == "off" then AuDHDDB.fishFarChime = ch == "on" or nil end
    return "a chime when the bobber is out of reach: " .. (chimeOn() and "on" or "off")
  end
  local l = arg:match("^loud%s*(%a*)$")
  if l then
    if l == "on" or l == "off" then AuDHDDB.fishLoudOff = l == "off" or nil end
    if owner then watch() end
    return "louder splash with a pole: " .. (AuDHDDB.fishLoudOff and "off" or "on")
  end
  if arg == "on" or arg == "off" then AuDHDDB.fishOff = arg == "off" or nil end
  local pick = ({ right = "BUTTON2", middle = "BUTTON3", ["4"] = "BUTTON4", ["5"] = "BUTTON5", space = "SPACE" })[arg]
  if pick then AuDHDDB.fishButton = pick ~= "BUTTON2" and pick or nil end
  if owner then bound = nil watch() end
  local name
  for _, b in ipairs(F.BUTTONS) do if b[1] == mouseKey() then name = b[2] end end
  local state = isOn() and ("on, " .. name:lower()) or "off"
  if isOn() and not hasPole() then return "one-click fishing " .. state .. " (it works while a fishing pole is equipped)" end
  return "one-click fishing " .. state
end
function F.isOn() return isOn() end
function F.isLoud() return not AuDHDDB.fishLoudOff end
function F.volume() return AuDHDDB.fishVolume or 100 end
function F.lureOn() return not AuDHDDB.fishLureOff end
function F.zoneOn() return not AuDHDDB.fishZoneOff end
function F.mapOn() return not AuDHDDB.fishMapOff end
function F.foodOn() return not AuDHDDB.fishFoodOff end
function F.gearOn() return not AuDHDDB.fishGearOff end
function F.goButtonOn() return not AuDHDDB.fishBtnOff end
function F.recastOn() return recastOn() end
function F.chimeOn() return chimeOn() end
function F.button() return mouseKey() end
