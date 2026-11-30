-- Notes: your own notes, kept for every character on the account (AccountData.lua's shared file). A note about a person
-- has a mark (good: they helped you; careful) and your text, shown under their name when you hover over them. A note
-- about no one goes in the notebook. Written in the Notes window (/note, /audhd notes), from a player's right-click
-- menu ("AuDHD note"), or with /note Name: text, which adds a line to that person's note.
-- Saved: AuDHDDB.notes = { people = { [name] = { mark = "good"|"careful"|nil, text, t } }, book = { { text, t } } }.
-- Names are Forever's "Name Surname" where the game gives the surname, else the first name alone
local _, ns = ...
local N = {}
ns.notes = N

local isSecret = issecretvalue or function() return false end
local MARKS = { good = { "Good", 0.25, 0.9, 0.25 }, careful = { "Careful", 1, 0.55, 0.1 } }
N.MARKS = MARKS
local MAX = 2000   -- letters in one note

local function store()
  local t = AuDHDDB.notes
  if type(t) ~= "table" then t = {}; AuDHDDB.notes = t end
  if type(t.people) ~= "table" then t.people = {} end
  if type(t.book) ~= "table" then t.book = {} end
  return t
end
local function clean(v) if v == nil or isSecret(v) or type(v) ~= "string" or v == "" then return nil end return v end
local function S() return ns.services end

-- a name as kept: spaces tidied, each word capitalised
function N.key(name)
  name = clean(name)
  if not name then return nil end
  return S() and S().cleanName(name) or name
end
-- a person's name from the game's two parts (first name, and the surname or realm Forever gives beside it)
function N.join(first, second)
  first, second = clean(first), clean(second)
  if not first then return nil end
  local realm = GetRealmName and clean(GetRealmName())
  if second and second ~= realm and not second:find("%d") then first = first .. " " .. second end
  return N.key(first)
end
-- the name a person's note is kept under, and the note: the same name, or the first names when either has no surname
function N.find(name)
  name = N.key(name)
  if not name then return nil end
  local people = store().people
  if people[name] then return name, people[name] end
  local same = S() and S().sameChar or function(a, b) return a:lower() == b:lower() end
  for k, v in pairs(people) do
    if same(k, name) then return k, v end
  end
  return nil
end
function N.ofUnit(unit)
  if not (UnitIsPlayer and UnitIsPlayer(unit)) or (UnitIsUnit and UnitIsUnit(unit, "player")) then return nil end
  local first, second
  if UnitFullName then first, second = UnitFullName(unit) end
  first = first or (UnitName and UnitName(unit))
  return N.join(first, second)
end

function N.markText(mark)
  local m = MARKS[mark]
  return m and ("|cff%02x%02x%02x%s|r"):format(math.floor(m[2] * 255), math.floor(m[3] * 255), math.floor(m[4] * 255), m[1]) or nil
end

-- a person's note: set, replaced, or (no text and no mark) removed. -> the name it's kept under
function N.setPerson(name, mark, text, was)
  name = N.key(name)
  if not name then return nil end
  local people = store().people
  if was and was ~= name then people[was] = nil end
  local old = N.find(name)
  if old and old ~= name then people[old] = nil end
  text = (text or ""):sub(1, MAX)
  if text:match("^%s*$") and not MARKS[mark] then people[name] = nil; return name end
  people[name] = { mark = MARKS[mark] and mark or nil, text = text, t = time and time() or 0 }
  return name
end
-- a line added to a person's note, keeping its mark
function N.add(name, line)
  local k, v = N.find(name)
  local text = v and v.text or ""
  if text ~= "" then text = text .. "\n" end
  return N.setPerson(k or name, v and v.mark, text .. line, k)
end
-- a notebook note: a new one (i nil) or the i-th changed; no text removes it. -> its place
function N.setBook(i, text)
  local book = store().book
  text = (text or ""):sub(1, MAX)
  if text:match("^%s*$") then
    if i and book[i] then table.remove(book, i) end
    return nil
  end
  if i and book[i] then
    book[i].text, book[i].t = text, time and time() or 0
    return i
  end
  book[#book + 1] = { text = text, t = time and time() or 0 }
  return #book
end

-- every note for the list: people by name, then the notebook newest first
function N.list()
  local out, db = {}, store()
  for name, v in pairs(db.people) do out[#out + 1] = { who = name, mark = v.mark, text = v.text or "" } end
  table.sort(out, function(a, b) return a.who < b.who end)
  local book = {}
  for i, v in ipairs(db.book) do book[#book + 1] = { book = i, text = v.text or "", t = v.t or 0 } end
  table.sort(book, function(a, b) return a.t > b.t end)
  for _, v in ipairs(book) do out[#out + 1] = v end
  return out
end

-- ------------------------------------------------------------------ the tooltip
local function firstLines(text, n)
  if #text > n then text = text:sub(1, n):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "..." end
  return text
end
function N.tooltip(tip, unit)
  local name = unit and N.ofUnit(unit)
  local _, v = N.find(name)
  if not v then return end
  local head = "|cff66ccffYour note|r"
  if v.mark then head = head .. ": " .. N.markText(v.mark) end
  tip:AddLine(head)
  if v.text and v.text ~= "" then tip:AddLine(firstLines(v.text, 200), 1, 1, 1, true) end
  tip:Show()
end
local function hookTooltip()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip)
      if tip ~= GameTooltip or not tip.GetUnit then return end
      local _, unit = tip:GetUnit()
      if unit and not isSecret(unit) then pcall(N.tooltip, tip, unit) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
      local _, unit = tip:GetUnit()
      if unit and not isSecret(unit) then pcall(N.tooltip, tip, unit) end
    end)
  end
end

-- ------------------------------------------------------------------ the window
local win
local ROWS, ROW_H = 9, 18
local editing, mark   -- the note open in the window, and the mark picked
local function markButtons()
  for k, b in pairs(win.marks) do
    if mark == k then b:LockHighlight() else b:UnlockHighlight() end
  end
end
local function edit(entry)
  editing = entry
  win.status:SetText("")
  win.who:SetText(entry and entry.who or "")
  mark = entry and entry.mark or nil
  win.text:SetText(entry and entry.text or "")
  win.delete:SetEnabled(entry ~= nil)
  markButtons()
end
local function rowText(e)
  local first = (e.text:match("^[^\n]*") or ""):gsub("|", "||")
  if e.who then
    local head = e.who
    if e.mark then head = N.markText(e.mark) .. " " .. head end
    return first ~= "" and (head .. "|cffaaaaaa: " .. first .. "|r") or head
  end
  return "|cffaaaaaaNote:|r " .. first
end
local function fill()
  local list = N.list()
  win.entries = list
  local off = FauxScrollFrame_GetOffset and FauxScrollFrame_GetOffset(win.scroll) or 0
  for i = 1, ROWS do
    local e, r = list[i + off], win.rows[i]
    if e then
      r.entry = e
      r.label:SetText(rowText(e))
      r:Show()
    else
      r.entry = nil
      r:Hide()
    end
  end
  if FauxScrollFrame_Update then FauxScrollFrame_Update(win.scroll, #list, ROWS, ROW_H) end
  win.empty:SetShown(#list == 0)
end
local function save()
  local e = editing
  local who = N.key(win.who:GetText())
  local text = win.text:GetText() or ""
  -- (a mark is about someone)
  if mark and not who then
    win.status:SetText("Add a player's name for a mark")
    return
  end
  -- (a different name, or none, makes a new note: the one you opened stays)
  if who then
    local k = N.find(who)
    local v
    k, v = N.find(N.setPerson(k or who, mark, text))
    edit(v and { who = k, mark = v.mark, text = v.text } or nil)
  else
    local i = N.setBook(e and e.book, text)
    edit(i and { book = i, text = text } or nil)
  end
  fill()
end
local function remove()
  local e = editing
  if e and e.who then N.setPerson(e.who, nil, "") elseif e and e.book then N.setBook(e.book, "") end
  edit(nil)
  fill()
end
local function build()
  local Sh = ns.share
  win = Sh.window("AuDHDNotes", 400, 500, "AuDHD Notes")
  local function text(parent, font, s, x, y)
    local t = parent:CreateFontString(nil, "OVERLAY", font)
    t:SetPoint("TOPLEFT", x, y)
    t:SetText(s)
    return t
  end
  -- the note: a click anywhere on it puts the cursor there (the box itself is only as tall as its text)
  text(win, "GameFontNormal", "Note", 16, -30)
  local bg = ns.newFrame("Notes", "Frame", nil, win, "InsetFrameTemplate")
  bg:SetPoint("TOPLEFT", 12, -46)
  bg:SetSize(376, 130)
  local scroll = ns.newFrame("Notes", "ScrollFrame", "AuDHDNotesTextScroll", win, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 18, -52)
  scroll:SetSize(342, 118)
  win.text = ns.newFrame("Notes", "EditBox", "AuDHDNotesText", scroll)
  win.text:SetMultiLine(true)
  win.text:SetMaxLetters(MAX)
  win.text:SetAutoFocus(false)
  win.text:SetFontObject("GameFontHighlight")
  win.text:SetWidth(336)
  win.text:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  if ScrollingEdit_OnCursorChanged then win.text:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged) end
  if ScrollingEdit_OnUpdate then win.text:SetScript("OnUpdate", function(self, el) ScrollingEdit_OnUpdate(self, el, scroll) end) end
  scroll:SetScrollChild(win.text)
  for _, f in ipairs({ bg, scroll }) do
    f:EnableMouse(true)
    f:SetScript("OnMouseDown", function() win.text:SetFocus() end)
  end
  -- the player it's about, and the mark
  text(win, "GameFontNormal", "Player (optional)", 16, -188)
  win.who = ns.newFrame("Notes", "EditBox", "AuDHDNotesWho", win, "InputBoxTemplate")
  win.who:SetSize(220, 20)
  win.who:SetPoint("TOPLEFT", 150, -184)
  win.who:SetAutoFocus(false)
  win.who:SetMaxLetters(60)
  win.who:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  win.who:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  local hint = text(win, "GameFontHighlightSmall", "Add a player's name and this note shows when you hover over them.", 16, -208)
  hint:SetWidth(370)
  hint:SetJustifyH("LEFT")
  win.marks = {}
  local x = 16
  for _, k in ipairs({ "good", "careful" }) do
    local m = MARKS[k]
    local b = ns.newFrame("Notes", "Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(90, 22)
    b:SetPoint("TOPLEFT", x, -226)
    b:SetText(m[1])
    local label = b:GetFontString()
    if label then label:SetTextColor(m[2], m[3], m[4]) end
    b:SetScript("OnClick", function() mark = (mark ~= k) and k or nil; win.status:SetText(""); markButtons() end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(k == "good" and "They were kind or helped you" or "Be careful with them", 1, 1, 1, 1, true)
      GameTooltip:AddLine("Needs a player's name. Click again to clear the mark", 0.7, 0.7, 0.7, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.marks[k] = b
    x = x + 96
  end
  local function button(label, w, onClick)
    local b = ns.newFrame("Notes", "Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
  end
  win.save = button("Save", 90, function() win.text:ClearFocus(); win.who:ClearFocus(); save() end)
  win.save:SetPoint("TOPLEFT", 16, -258)
  win.delete = button("Delete", 90, remove)
  win.delete:SetPoint("LEFT", win.save, "RIGHT", 6, 0)
  win.new = button("New note", 100, function() edit(nil); win.text:SetFocus() end)
  win.new:SetPoint("LEFT", win.delete, "RIGHT", 6, 0)
  win.status = text(win, "GameFontRedSmall", "", 16, -284)
  -- the list
  text(win, "GameFontNormal", "Your notes", 16, -300)
  local inset = ns.newFrame("Notes", "Frame", nil, win, "InsetFrameTemplate")
  inset:SetPoint("TOPLEFT", 12, -316)
  inset:SetSize(376, ROWS * ROW_H + 12)
  win.scroll = ns.newFrame("Notes", "ScrollFrame", "AuDHDNotesList", win, "FauxScrollFrameTemplate")
  win.scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 4, -6)
  win.scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 6)
  win.scroll:SetScript("OnVerticalScroll", function(self, v) FauxScrollFrame_OnVerticalScroll(self, v, ROW_H, fill) end)
  win.rows = {}
  for i = 1, ROWS do
    local r = ns.newFrame("Notes", "Button", nil, win)
    r:SetSize(340, ROW_H)
    r:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -6 - (i - 1) * ROW_H)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.label:SetAllPoints()
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r:SetScript("OnClick", function(self) if self.entry then edit(self.entry) end end)
    win.rows[i] = r
  end
  win.empty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.empty:SetPoint("TOPLEFT", 8, -8)
  win.empty:SetText("No notes yet")
end
-- the window, on a person's note when given a name (a new one if there's none)
function N.open(name)
  if not win then build() end
  local entry
  if name then
    local k, v = N.find(name)
    entry = { who = k or N.key(name), mark = v and v.mark, text = v and v.text or "" }
  end
  edit(entry)
  if entry and not N.find(entry.who) then editing = nil; win.delete:SetEnabled(false) end
  win:Show()
  fill()
  win.text:SetFocus()
end
N.window = function() return win end   -- (the smoke test)

-- ------------------------------------------------------------------ a player's right-click menu
local MENUS = { "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_FRIEND", "MENU_UNIT_TARGET",
  "MENU_UNIT_FOCUS", "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_GUILD", "MENU_UNIT_COMMUNITIES_GUILD_MEMBER" }
local function personOf(ctx)
  if type(ctx) ~= "table" then return nil end
  -- (a unit: a player other than you, never a creature)
  if ctx.unit and not isSecret(ctx.unit) and UnitExists and UnitExists(ctx.unit) then return N.ofUnit(ctx.unit) end
  local name, server = clean(ctx.name), clean(ctx.server)
  if name and not server and name:find("-", 1, true) then name, server = name:match("^([^%-]+)%-(.*)$") end
  local n = N.join(name, server)
  if n and S() and S().me and S().sameChar(n, S().me() or "") then return nil end
  return n
end
N.personOf = personOf
local function hookMenus()
  if ns.pad.ui() then return end   -- (the game's menus run it, in the controller interface's flow: Gamepad.lua)
  if not (type(Menu) == "table" and type(Menu.ModifyMenu) == "function") then
    if ns.log then ns.log.add("NOTES_NO_MENU", {}) end
    return
  end
  for _, tag in ipairs(MENUS) do
    pcall(Menu.ModifyMenu, tag, function(_, root, ctx)
      local who = personOf(ctx)
      if not who or not root then return end
      local _, v = N.find(who)
      root:CreateDivider()
      root:CreateButton(v and "AuDHD note (edit)" or "AuDHD note", function() N.open(who) end)
    end)
  end
end

-- ------------------------------------------------------------------ /note
-- /note: the window, on your target's note when you target a player. /note Name: text adds a line to their note.
-- /note Name opens theirs
function N.command(rest)
  rest = rest or ""
  if rest:match("^%s*$") then
    N.open(N.ofUnit("target"))
    return nil
  end
  local who, line = rest:match("^%s*([^:]+):%s*(.-)%s*$")
  if who and line ~= "" then
    local k = N.add(who, line)
    return k and ("added to your note on " .. k) or "who is that note for?"
  end
  N.open(N.key((rest:gsub(":", ""))))
  return nil
end
ns.pad.slash("AUDHDNOTE", function(input)
  local r = N.command(input)
  if r then print("|cff66ccffAuDHD|r: " .. r) end
end, function() return { "/note" } end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  pcall(hookTooltip)
  pcall(hookMenus)
end)
