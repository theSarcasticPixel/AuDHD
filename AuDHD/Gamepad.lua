local _, ns = ...
-- The game's controller interface (Options, Gamepad, Enable Gamepad UI). With it on, the game's own code opens, closes
-- and moves between its windows, menus, bags, popups and the chat box, and when addon code ran in that flow its next
-- protected call is blocked: the "AuDHD has been blocked" popup, again and again until a /reload, and no targeting,
-- action buttons or looting. So with it on AuDHD keeps to its own windows: it opens none of the game's menus, panels or
-- popups, nor the chat box, puts nothing in the Escape list and has no slash command. Nor does it touch the game's
-- controller window list (GamepadMode.FrameControlsManager) or set its flags on any frame: the game reads them in its
-- own code, and a flag an addon set carries the addon's taint into it. Its windows have a controller of their own
-- instead (the foot of this file).
local P = {}
ns.pad = P

-- read once, as the addon loads: the game reloads the interface when the style changes. The style is the answer, not
-- the CVar InputDeviceInterfaceStyle, which can stay on Gamepad while playing with the keyboard and mouse
local function readUI()
  local E = Enum and Enum.InputDeviceInterfaceType
  if not (E and E.Gamepad) then return false end
  local S = C_InputInterfaceStyle
  if S and S.GetCurrentStyle then
    local ok, style = pcall(S.GetCurrentStyle)
    return ok and style == E.Gamepad
  end
  local get = (C_CVar and C_CVar.GetCVar) or GetCVar
  return get and tonumber(get("InputDeviceInterfaceStyle")) == E.Gamepad or false
end
local padUI = readUI()
function P.ui() return padUI end
P.setUI = function(on) padUI = on and true or false end   -- (the smoke test)

-- a slash command: its function now, its names (names()) at login. Neither with the controller interface: the chat box
-- runs the command's function and then closes itself in its taint, and any command typed for the first time reads
-- every addon's entry in SlashCmdList, in theirs. The minimap button opens the settings then
local slashes = {}
function P.slash(key, fn, names)
  if padUI then return end
  SlashCmdList[key] = fn
  slashes[#slashes + 1] = { key, names }
end
local ev = ns.newFrame("Gamepad", "Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then
    for _, sl in ipairs(slashes) do
      for i, n in ipairs(sl[2]()) do _G["SLASH_" .. sl[1] .. i] = n end
    end
  elseif not P.logged then
    -- the style as read at load, and as the game says now (the log is running by then)
    P.logged = true
    if ns.log then ns.log.add("GAMEPAD_UI", { load = padUI, now = readUI() }) end
  end
end)

-- ------------------------------------------------------------------ what the controller interface can't have
-- Escape closes it (the game's list of windows Escape closes); not with the controller interface, whose menus read and
-- close that list: B closes it there
function P.escCloses(name)
  if P.ui() or not UISpecialFrames then return end
  for _, n in ipairs(UISpecialFrames) do if n == name then return end end
  table.insert(UISpecialFrames, name)
end
-- a gamepad button as a key ("PAD1", "PADDUP", "PADLSHOULDER"): never bound over with the controller interface
function P.padKey(key) return type(key) == "string" and ("-" .. key):find("%-PAD") ~= nil end

-- a frame of ours inside one of the game's windows: made on UIParent and then moved in (one made inside an open window
-- from addon code blocks its next close with the controller interface)
function P.inside(file, kind, name, parent, template)
  local f = ns.newFrame(file, kind, name, UIParent, template)
  f:SetParent(parent)
  return f
end

-- ------------------------------------------------------------------ AuDHD's own question box and list
-- (the game's popups and menus, shown from addon code, block its controller)
local function box(name)
  local f = ns.newFrame("Gamepad", "Frame", name, UIParent, "BackdropTemplate")
  f:SetWidth(320)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
  end
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.text:SetPoint("TOP", 0, -20)
  f.text:SetWidth(280)
  f.buttons = {}
  f:Hide()
  return f
end
local function button(f, i)
  local b = f.buttons[i]
  if b then return b end
  b = ns.newFrame("Gamepad", "Button", nil, f, "UIPanelButtonTemplate")
  b:SetSize(120, 22)
  f.buttons[i] = b
  return b
end
local asks = {}
-- a question: text, buttons = { { label, fn(typed) }, ... } (up to 3), opts: edit = true for a line to type in (each
-- button's fn gets its text), popup = true when it comes by itself (its own frame, so it never covers a question the
-- player asked for), tag (to put it away with P.askHide). Any button puts it away
function P.ask(text, buttons, opts)
  opts = opts or {}
  local name = opts.popup and "AuDHDPadAskPopup" or "AuDHDPadAsk"
  local f = asks[name]
  if not f then
    f = box(name)
    f.edit = ns.newFrame("Gamepad", "EditBox", nil, f, "InputBoxTemplate")
    f.edit:SetSize(240, 20)
    f.edit:SetAutoFocus(false)
    f.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    asks[name] = f
  end
  f.tag = opts.tag
  f.text:SetText(text)
  local h = math.ceil(f.text:GetStringHeight() or 14)
  f.edit:ClearAllPoints()
  f.edit:SetPoint("TOP", f.text, "BOTTOM", 0, -10)
  f.edit:SetText("")
  f.edit:SetShown(opts.edit and true or false)
  local n = math.min(#buttons, 3)
  local w = 120 * n + 8 * (n - 1)
  f:SetWidth(math.max(320, w + 40))
  for i = 1, 3 do
    local b, it = button(f, i), buttons[i]
    if it and i <= n then
      b:SetText(it[1])
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", f, "BOTTOM", -w / 2 + 128 * (i - 1), 18)
      b:SetScript("OnClick", function()
        local typed = f.edit:GetText()
        f:Hide()
        if it[2] then it[2](typed) end
      end)
      b:Show()
    else
      b:Hide()
    end
  end
  f:SetHeight(h + 76 + (opts.edit and 30 or 0))
  f:Show()
  return f
end
function P.askHide(tag)
  for _, f in pairs(asks) do if f.tag == tag and f:IsShown() then f:Hide() end end
end
-- a list to pick from (a menu, in AuDHD's own window): title, names, fn(name); a Cancel at the foot
local choose
function P.choose(title, names, fn)
  if not choose then choose = box("AuDHDPadChoose") end
  choose.text:SetText(title)
  local n = math.min(#names, 15)
  for i = 1, 16 do
    local b = button(choose, i)
    b:ClearAllPoints()
    b:SetWidth(200)
    if i <= n then
      b:SetText(names[i])
      b:SetPoint("TOP", choose, "TOP", 0, -40 - 24 * (i - 1))
      b:SetScript("OnClick", function() choose:Hide() fn(names[i]) end)
      b:Show()
    elseif i == n + 1 then
      b:SetText(CANCEL or "Cancel")
      b:SetPoint("TOP", choose, "TOP", 0, -46 - 24 * n)
      b:SetScript("OnClick", function() choose:Hide() end)
      b:Show()
    else
      b:Hide()
    end
  end
  choose:SetHeight(86 + 24 * n)
  choose:Show()
  return choose
end

-- ------------------------------------------------------------------ AuDHD's windows with the controller
-- Polestar's way (its UI/Gamepad.lua): while one of AuDHD's windows holds the controller, a frame of AuDHD's reads the
-- controller's buttons before the game does (OnGamePadButtonDown), keeps the ones the window uses and lets every other
-- go on to the game. The game's controller code never runs AuDHD's, and AuDHD never calls it. A window takes the
-- controller only when the player presses the button bound to "Use AuDHD's windows with the controller" (none unasked:
-- the settings' User Interface tab sets one), and never in a fight. Then the D-pad moves, A presses, X right-clicks,
-- left and right move a slider, LB and RB go to another AuDHD window, and B (or the button again) gives it back.
-- A secure button (a reminder that eats or casts, the quest item) can't be clicked from addon code: while the ring is on
-- one, A is bound to click it (an override binding of AuDHD's own frame) and the press goes on to the game, which clicks
-- it as the player's own. Only out of a fight and while the
-- game's controller binding stack holds nothing but its core set (no window, menu or chat box of the game's open:
-- binding a controller button then taints it), read from its fields, never called; cleared as the ring moves off.
BINDING_NAME_AUDHD_PADFOCUS = "Use AuDHD's windows with the controller"
local ACTION = "AUDHD_PADFOCUS"
local KEEP = { PAD1 = true, PAD2 = true, PAD3 = true, PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true,
  PADLSHOULDER = true, PADRSHOULDER = true }
local REPEAT = { PADDUP = true, PADDDOWN = true, PADDLEFT = true, PADDRIGHT = true }
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7,
  TOOLTIP = 8 }
local OWN = { AuDHDPadInput = true, AuDHDPadRing = true, AuDHDPadHints = true, AuDHDPadCapture = true,
  AuDHDPadWatch = true }
local chosen   -- the controller button set for it (below)
local nav = { eaten = {} }   -- win: the window holding the controller, focus: its widget, index: the focus's place
P.nav = nav                  -- (the smoke test)
local function fighting() return InCombatLockdown and InCombatLockdown() and true or false end

-- what a window's controller reaches: its shown, enabled buttons (and the buttons inside one: a reminder's close badge),
-- sliders and edit boxes, in the frame tree's order. A secure button only with a name (A clicks it through a binding)
local function kindOf(c) return c.GetObjectType and c:GetObjectType() end
local function secure(c) return (c.IsProtected and c:IsProtected()) and true or false end
P.secure = secure
local function tiny(c)
  local w, h = c:GetWidth(), c:GetHeight()
  return w and h and (w < 4 or h < 4)
end
local function collect(out, ...)
  for i = 1, select("#", ...) do
    local c = select(i, ...)
    if c and c.IsShown and c:IsShown() and (c:GetAlpha() or 1) > 0.05 and not tiny(c) then
      local kind = kindOf(c)
      if (kind == "Button" or kind == "CheckButton") and c:GetScript("OnClick") then
        if c:IsEnabled() and not (secure(c) and not c:GetName()) then out[#out + 1] = c end
        if c.GetChildren then collect(out, c:GetChildren()) end
      elseif secure(c) then
        -- (a secure frame's own parts, unclickable from here)
      elseif kind == "Slider" or kind == "EditBox" then
        if not c.IsEnabled or c:IsEnabled() then out[#out + 1] = c end
      elseif c.GetChildren then
        collect(out, c:GetChildren())
      end
    end
  end
  return out
end
P.collect = function(f) return collect({}, f) end

-- AuDHD's windows on screen, the topmost first: its named frames on UIParent with something to press
local function windows()
  local list = {}
  for _, e in ipairs(ns.frames) do
    local f = e.f
    local name = f.GetName and f:GetName()
    if name and not OWN[name] and f:GetParent() == UIParent and f:IsShown() and #collect({}, f) > 0 then
      list[#list + 1] = f
    end
  end
  table.sort(list, function(a, b)
    local sa, sb = STRATA[a:GetFrameStrata() or ""] or 3, STRATA[b:GetFrameStrata() or ""] or 3
    if sa ~= sb then return sa > sb end
    return (a:GetFrameLevel() or 0) > (b:GetFrameLevel() or 0)
  end)
  return list
end
P.windows = windows

local function rect(w)
  local l, b, wd, h = w:GetLeft(), w:GetBottom(), w:GetWidth(), w:GetHeight()
  if l and b and wd and h then return l, b, wd, h end
end
-- the nearest widget from `cur` in direction dx, dy (one of them 0): its distance that way plus twice how far it sits
-- off the line (Polestar's measure). Nil where the widgets have no places (the smoke test's frames): then the list's order
local function nearest(rows, cur, dx, dy)
  local l, b, w, h = rect(cur)
  if not l then return nil, true end
  local cx, cy = l + w / 2, b + h / 2
  local best, bestScore
  for _, o in ipairs(rows) do
    local ol, ob, ow, oh = rect(o)
    if o ~= cur and ol then
      local primary, off
      if dy ~= 0 then
        primary = dy > 0 and (ob + oh / 2 - cy) or (cy - ob - oh / 2)
        off = math.max(0, math.max(l, ol) - math.min(l + w, ol + ow))
      else
        primary = dx > 0 and (ol + ow / 2 - cx) or (cx - ol - ow / 2)
        off = math.max(0, math.max(b, ob) - math.min(b + h, ob + oh))
      end
      if primary > 1 then
        local score = primary + off * 2
        if not bestScore or score < bestScore then best, bestScore = o, score end
      end
    end
  end
  return best
end
-- a widget in a scrolled list: the list scrolled to show it
local function reveal(w)
  local sf = w:GetParent()
  while sf and kindOf(sf) ~= "ScrollFrame" do sf = sf:GetParent() end
  if not (sf and sf.GetScrollChild) then return end
  local child = sf:GetScrollChild()
  local top, wt, wb = child and child:GetTop(), w:GetTop(), w:GetBottom()
  if not (top and wt and wb) then return end
  local cur, view, most = sf:GetVerticalScroll() or 0, sf:GetHeight() or 0, sf:GetVerticalScrollRange() or 0
  local want
  if top - wt < cur then want = top - wt - 8 elseif top - wb > cur + view then want = top - wb - view + 8 end
  if want then sf:SetVerticalScroll(math.max(0, math.min(most, want))) end
end

local function indexOf(rows, w) for i, r in ipairs(rows) do if r == w then return i end end end

-- the gold ring round the focus, and the line of what the buttons do under the window
local function ring()
  if not nav.ring then
    local r = ns.newFrame("Gamepad", "Frame", "AuDHDPadRing", UIParent, "BackdropTemplate")
    r:SetFrameStrata("TOOLTIP")
    if r.SetBackdrop then
      r:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
      r:SetBackdropBorderColor(1, 0.82, 0, 1)
    end
    nav.ring = r
    local hints = ns.newFrame("Gamepad", "Frame", "AuDHDPadHints", UIParent, "BackdropTemplate")
    hints:SetFrameStrata("TOOLTIP")
    hints:SetClampedToScreen(true)
    if hints.SetBackdrop then
      hints:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      hints:SetBackdropColor(0, 0, 0, 0.9)
    end
    hints.text = hints:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hints.text:SetPoint("CENTER")
    nav.hints = hints
  end
  return nav.ring, nav.hints
end
local function paint()
  local r, hints = ring()
  local w = nav.focus
  if not (nav.win and w) then r:Hide() hints:Hide() return end
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", w, "TOPLEFT", -5, 5)
  r:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", 5, -5)
  r:Show()
  local kind = kindOf(w)
  local text = kind == "Slider" and "D-pad: move   Left/Right: change   B: done"
    or kind == "EditBox" and "D-pad: move   A: type here   B: done"
    or secure(w) and (nav.bound == w:GetName() and "D-pad: move   A: use   B: done"
      or "D-pad: move   A: not now (a game window is open)   B: done")
    or "D-pad: move   A: press   X: right-click   B: done"
  if #windows() > 1 then text = text .. "   LB/RB: other window" end
  hints.text:SetText(text)
  hints:SetSize((hints.text:GetStringWidth() or 300) + 20, 24)
  hints:ClearAllPoints()
  hints:SetPoint("TOP", nav.win, "BOTTOM", 0, -4)
  hints:Show()
end
-- A on a secure button: bound to click it, while the game's controller binding stack has only its core set (read, never
-- called) and out of a fight
local function padFree()
  local G = GamepadSharedUtility
  local m = G and rawget(G, "InputBindingManager")
  local stack = type(m) == "table" and rawget(m, "bindingSetStack")
  if type(stack) ~= "table" then return true end
  if rawget(m, "assumeCoreBindingsUsable") then return true end
  for _, set in ipairs(stack) do
    if not (type(set) == "table" and rawget(set, "treatBindsAsCore")) then return false end
  end
  return true
end
P.padFree = padFree
local binder
local function bindA(name)
  if name == nav.bound then return end
  if nav.bound then
    -- (cleared only when it's safe; a fight clears it at once, below)
    if fighting() or not padFree() then return end
    pcall(ClearOverrideBindings, binder)
    nav.bound = nil
  end
  if name and not fighting() and padFree() then
    if not binder then
      binder = ns.newFrame("Gamepad", "Frame", "AuDHDPadBinder", UIParent)
      -- a binding left for later (the game's window still open as the controller went back) is cleared once it can be
      local wait = 0
      binder:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < 0.2 or not nav.bound or nav.win then return end
        wait = 0
        bindA(nil)
      end)
    end
    if pcall(SetOverrideBindingClick, binder, false, "PAD1", name, "LeftButton") then nav.bound = name end
  end
end
local function syncA()
  local w = nav.win and nav.focus
  bindA(w and secure(w) and w:GetName() or nil)
end
P.syncA = syncA

local function focus(w)
  nav.focus = w
  if w then reveal(w) end
  syncA()
  paint()
end
-- the window's widgets, the focus kept on one still there (a page change, a list redrawn)
local function rows()
  local list = collect({}, nav.win)
  if not indexOf(list, nav.focus) then
    local w = list[math.min(#list, nav.index or 1)] or list[1]
    nav.index = w and indexOf(list, w)
    focus(w)
  end
  return list
end

local function pass(on)
  if nav.input and not fighting() then pcall(nav.input.SetPropagateKeyboardInput, nav.input, on and true or false) end
end
local function inputShown(on)
  if fighting() then return end
  local f = nav.input
  if not f then
    if not on then return end
    f = ns.newFrame("Gamepad", "Frame", "AuDHDPadInput", UIParent)
    f:SetAllPoints(UIParent)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    nav.input = f
    f:SetScript("OnGamePadButtonDown", function(_, key) P.down(key) end)
    f:SetScript("OnGamePadButtonUp", function(_, key) P.up(key) end)
    f:SetScript("OnUpdate", function(_, elapsed) P.tick(elapsed) end)
  end
  pass(true)
  f:SetShown(on)
  if f.EnableGamePadButton then pcall(f.EnableGamePadButton, f, on) end
end

-- the controller to `win` (an AuDHD window on screen), or back to the game (nil)
function P.hold(win)
  if win and fighting() then return false end
  nav.win, nav.focus, nav.index, nav.rep = win, nil, nil, nil
  if win then
    nav.eaten = {}
    inputShown(true)
    rows()
    paint()
  else
    syncA()
    paint()
    -- a button still down stays ours until it's let go (its release is the window's too)
    if not next(nav.eaten) then inputShown(false) end
  end
  return true
end
-- the bound button: the topmost AuDHD window takes the controller, or gives it back
function AuDHD_PadFocus()
  if nav.win then P.hold(nil) return end
  local list = windows()
  if list[1] then P.hold(list[1]) end
end
local function other(step)
  local list = windows()
  if #list < 2 then return end
  local i = indexOf(list, nav.win) or 1
  P.hold(list[(i - 1 + step) % #list + 1])
end

local function press(key)
  local list = rows()
  local w = nav.focus
  if key == "PAD2" then
    if w and kindOf(w) == "EditBox" and w:HasFocus() then w:ClearFocus() else P.hold(nil) end
  elseif key == "PADLSHOULDER" or key == "PADRSHOULDER" then
    other(key == "PADRSHOULDER" and 1 or -1)
  elseif not w then
    return
  elseif key == "PAD1" then
    local kind = kindOf(w)
    if secure(w) then return end   -- (bound: P.down let it go on to the game; not bound: nothing)
    if kind == "EditBox" then w:SetFocus() elseif kind ~= "Slider" then w:Click("LeftButton") end
  elseif key == "PAD3" then
    if kindOf(w) ~= "Slider" and kindOf(w) ~= "EditBox" and not secure(w) then w:Click("RightButton") end
  else
    local dx = key == "PADDLEFT" and -1 or key == "PADDRIGHT" and 1 or 0
    local dy = key == "PADDUP" and 1 or key == "PADDDOWN" and -1 or 0
    if dx ~= 0 and kindOf(w) == "Slider" then
      local lo, hi = w:GetMinMaxValues()
      local step = w:GetValueStep() or 0
      if step <= 0 then step = ((hi or 1) - (lo or 0)) / 20 end
      w:SetValue(math.max(lo or 0, math.min(hi or 1, (w:GetValue() or 0) + dx * step)))
      return
    end
    local target, unplaced = nearest(list, w, dx, dy)
    if unplaced then
      local i = indexOf(list, w) or 1
      target = list[i + ((dx > 0 or dy < 0) and 1 or -1)]
    end
    if target then
      nav.index = indexOf(list, target)
      focus(target)
    end
  end
  -- the press may have closed the window (its close button, a choice made)
  if nav.win and not nav.win:IsShown() then P.hold(nil) end
end

function P.down(key)
  -- (the chosen button gives the controller back even if it's one of these: the watcher, below, takes it)
  if not nav.win or not KEEP[key] or fighting() or key == chosen() then pass(true) return end
  -- A on a secure button bound to it: the game's, so the binding clicks it as the player's own press
  if key == "PAD1" and nav.focus and secure(nav.focus) and nav.bound == nav.focus:GetName() then pass(true) return end
  nav.eaten[key] = true
  pass(false)
  local ok, err = pcall(press, key)
  pass(false)   -- (the press may have set the frame up afresh: this press stays ours)
  if REPEAT[key] and nav.win then nav.rep, nav.wait = key, 0.4 end
  if not ok and ns.log then ns.log.add("PAD_ERROR", { key = key, err = tostring(err) }) end
end
function P.up(key)
  if not nav.eaten[key] then pass(true) return end
  nav.eaten[key] = nil
  pass(false)
  if nav.rep == key then nav.rep = nil end
  if not nav.win and not next(nav.eaten) then inputShown(false) end
end
-- the D-pad repeats while held (0.4s, then every 0.12s); the focus kept on a widget still there; the window gone,
-- the controller goes back
local since = 0
function P.tick(elapsed)
  if not nav.win then return end
  if not nav.win:IsShown() then P.hold(nil) return end
  if nav.rep then
    nav.wait = nav.wait - elapsed
    if nav.wait <= 0 then
      nav.wait = 0.12
      local ok = pcall(press, nav.rep)
      if not ok then nav.rep = nil end
    end
  end
  since = since + elapsed
  if since > 0.25 then
    since = 0
    if nav.focus and not nav.focus:IsVisible() then nav.focus = nil end
    rows()
    syncA()
    paint()
  end
end

-- a fight: the controller back to the game before the lockdown starts (nothing is taken in one)
local fight = ns.newFrame("Gamepad", "Frame")
fight:RegisterEvent("PLAYER_REGEN_DISABLED")
fight:SetScript("OnEvent", function()
  nav.eaten = {}
  P.hold(nil)
  inputShown(false)
  if nav.bound then pcall(ClearOverrideBindings, binder) nav.bound = nil end
end)

-- ------------------------------------------------------------------ the button for it
-- set by pressing it (the settings) and kept in AuDHD's settings, never in the game's bindings: the game won't take an
-- addon's binding into the controller interface's own set. A frame of AuDHD's reads every controller button and lets
-- each go on to the game; the chosen one, out of a fight, it keeps. The key binding (Bindings.xml) stays for the keyboard
local function padContext()
  local c = Enum and Enum.BindingContext and Enum.BindingContext.GamepadModeInGameCore
  if type(c) ~= "number" or not (C_KeyBindings and C_KeyBindings.IsBindingContextActive) then return nil end
  local ok, on = pcall(C_KeyBindings.IsBindingContextActive, c)
  return ok and on == true and c or nil
end
local function actionAt(key, ctx)
  if type(GetBindingAction) ~= "function" then return "" end
  local ok, a
  if ctx then ok, a = pcall(GetBindingAction, key, false, ctx) else ok, a = pcall(GetBindingAction, key) end
  return ok and type(a) == "string" and a or ""
end
function chosen() return AuDHDDB and P.padKey(AuDHDDB.padKey) and AuDHDDB.padKey or nil end
-- the controller button set for it (a list: none or one)
function P.boundKeys()
  local k = chosen()
  return k and { k } or {}
end
local NAMES = { PAD1 = "A", PAD2 = "B", PAD3 = "X", PAD4 = "Y", PADLSHOULDER = "LB", PADRSHOULDER = "RB",
  PADLTRIGGER = "LT", PADRTRIGGER = "RT", PADDUP = "D-pad up", PADDDOWN = "D-pad down", PADDLEFT = "D-pad left",
  PADDRIGHT = "D-pad right", PADLSTICK = "Left stick press", PADRSTICK = "Right stick press", PADBACK = "Back",
  PADFORWARD = "Start" }
function P.keyName(key)
  if NAMES[key] then return NAMES[key] end
  local ok, t = pcall(GetBindingText, key)
  return ok and type(t) == "string" and t ~= "" and t or key
end
-- what the game has on `key` now (in the bindings it would go in), by name; nil when nothing or this
function P.keyTaken(key)
  local a = actionAt(key, padContext())
  if a == "" or a == ACTION then return nil end
  return _G["BINDING_NAME_" .. a] or a
end
-- sets `key` (nil: none); false and why when it can't
function P.bind(key)
  if fighting() then return false, "Not in a fight: set it once the fight is over." end
  if not AuDHDDB then return false, "AuDHD's settings haven't loaded yet." end
  AuDHDDB.padKey = key
  return true
end
-- the watcher: every button goes on to the game but the chosen one, out of a fight. Kept only for its own press, given
-- back the frame after (a fight starting while it's held mustn't leave every button stuck with AuDHD)
local watch
local function letThrough()
  if watch and watch.kept and not fighting() then
    pcall(watch.SetPropagateKeyboardInput, watch, true)
    watch.kept = nil
  end
end
function P.watchDown(key)
  if key ~= chosen() or fighting() then return false end
  if watch then
    pcall(watch.SetPropagateKeyboardInput, watch, false)
    watch.kept = true
    C_Timer.After(0, letThrough)
  end
  AuDHD_PadFocus()
  return true
end
local function watchOn()
  if watch then return end
  watch = ns.newFrame("Gamepad", "Frame", "AuDHDPadWatch", UIParent)
  watch:SetSize(1, 1)
  watch:SetPoint("TOPLEFT")
  pcall(watch.SetPropagateKeyboardInput, watch, true)
  watch:SetScript("OnGamePadButtonDown", function(_, key) P.watchDown(key) end)
  watch:SetScript("OnGamePadButtonUp", letThrough)
  watch:RegisterEvent("PLAYER_REGEN_DISABLED")
  watch:SetScript("OnEvent", letThrough)
  if watch.EnableGamePadButton then pcall(watch.EnableGamePadButton, watch, true) end
  watch:Show()
end
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function() if not fighting() then watchOn() end end)
-- waits for a controller button (15s; Escape or the call again stops it): done(key), or done(nil) when stopped
local capture
function P.capture(done)
  if not capture then
    capture = ns.newFrame("Gamepad", "Frame", "AuDHDPadCapture", UIParent)
    capture:SetAllPoints(UIParent)
    capture:SetFrameStrata("FULLSCREEN_DIALOG")
    capture:Hide()
    local function stop(key)
      capture:Hide()
      if capture.EnableGamePadButton then pcall(capture.EnableGamePadButton, capture, false) end
      if capture.EnableKeyboard then pcall(capture.EnableKeyboard, capture, false) end
      local fn = capture.done
      capture.done = nil
      if fn then fn(key) end
    end
    capture.stop = stop
    capture:SetScript("OnGamePadButtonDown", function() end)   -- (held: the release names it)
    capture:SetScript("OnGamePadButtonUp", function(_, key) stop(key) end)
    capture:SetScript("OnKeyDown", function(self, key)
      if not fighting() then pcall(self.SetPropagateKeyboardInput, self, key ~= "ESCAPE") end
      if key == "ESCAPE" then stop(nil) end
    end)
    capture:SetScript("OnUpdate", function(self, elapsed)
      self.left = self.left - elapsed
      if self.left <= 0 or fighting() then stop(nil) end
    end)
  end
  if capture:IsShown() then capture.stop(nil) return false end
  if fighting() then return false end
  capture.done, capture.left = done, 15
  capture:Show()
  if capture.EnableGamePadButton then pcall(capture.EnableGamePadButton, capture, true) end
  if capture.EnableKeyboard then pcall(capture.EnableKeyboard, capture, true) end
  pcall(capture.SetPropagateKeyboardInput, capture, false)
  return true
end
