-- On a material's tooltip: the recipes it's used in and the profession skill each needs (RecipeUseData.lua). Your own
-- professions' first, lowest skill first ("?" where the data doesn't know it); the first few shown, the rest while Shift is held. Off by default
-- (AuDHDDB.recipeUseTips).
local _, ns = ...
local U = {}
ns.recipeUse = U

local SHOWN, MOST = 3, 30   -- lines without Shift; with Shift (the screen's height)

function U.on() return AuDHDDB and AuDHDDB.recipeUseTips and true or false end
function U.set(on) AuDHDDB.recipeUseTips = on or nil end

-- reagent item -> { { prof, skill, name } }, built the first time it's asked for
local byItem, builtFrom
local function index()
  if byItem and builtFrom == ns.recipeUses then return byItem end
  byItem, builtFrom = {}, ns.recipeUses
  for prof, body in pairs(ns.recipeUses or {}) do
    for skill, name, ids in body:gmatch("(%d+)\t([^\t\n]+)\t([^\n]+)") do
      local r = { prof, tonumber(skill), name }
      for id in ids:gmatch("%d+") do
        id = tonumber(id)
        local list = byItem[id]
        if not list then list = {} byItem[id] = list end
        list[#list + 1] = r
      end
    end
  end
  return byItem
end

-- the professions this character has: { [name] = true }, from the skills list
local function mine()
  local out = {}
  if not (GetNumSkillLines and GetSkillLineInfo) then return out end
  for i = 1, GetNumSkillLines() do
    local name, header = GetSkillLineInfo(i)
    if name and not header then out[name] = true end
  end
  return out
end

-- the lines for itemID: { { left, right, yours } }, and how many more there are. all: Shift held
function U.lines(itemID, all)
  local list = index()[itemID]
  if not list then return {}, 0 end
  local have = mine()
  local rows = {}
  for _, r in ipairs(list) do rows[#rows + 1] = r end
  table.sort(rows, function(a, b)
    local ma, mb = have[a[1]] and 1 or 2, have[b[1]] and 1 or 2
    if ma ~= mb then return ma < mb end
    -- (0: the data doesn't know the skill; those last)
    local sa, sb = a[2] > 0 and a[2] or 9999, b[2] > 0 and b[2] or 9999
    if sa ~= sb then return sa < sb end
    if a[1] ~= b[1] then return a[1] < b[1] end
    return a[3] < b[3]
  end)
  local out = {}
  for i = 1, math.min(#rows, all and MOST or SHOWN) do
    local r = rows[i]
    out[i] = { r[3], r[1] .. " " .. (r[2] > 0 and r[2] or "?"), have[r[1]] or false }
  end
  return out, #rows - #out
end

local function addLines(tooltip, data)
  if (tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip) or not U.on() then return end
  local id = data and data.id
  if not id then
    local _, link = tooltip:GetItem()
    if link and not (issecretvalue and issecretvalue(link)) then id = tonumber(link:match("item:(%d+)")) end
  end
  if not id then return end
  local lines, more = U.lines(id, IsShiftKeyDown and IsShiftKeyDown())
  if #lines == 0 then return end
  tooltip:AddLine("Used in", 1, 0.82, 0)
  for _, l in ipairs(lines) do
    if l[3] then tooltip:AddDoubleLine("  " .. l[1], l[2], 1, 1, 1, 1, 1, 1)
    else tooltip:AddDoubleLine("  " .. l[1], l[2], 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
  end
  if more > 0 then
    tooltip:AddLine(IsShiftKeyDown and IsShiftKeyDown() and ("  and %d more"):format(more) or ("  Shift: %d more"):format(more),
      0.6, 0.6, 0.6)
  end
end
U.addLines = addLines   -- (the smoke test)

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    local ok, err = pcall(addLines, tooltip, data)
    if not ok and ns.log then ns.log.add("TOOLTIP_ERROR", { err = tostring(err) }) end
  end)
else
  for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
    tip:HookScript("OnTooltipSetItem", function(tooltip) pcall(addLines, tooltip) end)
  end
end

-- Shift pressed or let go over an item: the tooltip drawn again, so the rest shows or hides
local f = ns.newFrame("RecipeUse", "Frame")
f:RegisterEvent("MODIFIER_STATE_CHANGED")
f:SetScript("OnEvent", function(_, _, key)
  if not U.on() or not (key == "LSHIFT" or key == "RSHIFT") then return end
  local tip = GameTooltip
  if not (tip:IsShown() and tip:GetItem()) then return end
  if tip.RefreshData then pcall(tip.RefreshData, tip) return end
  local owner = tip:GetOwner()
  local enter = owner and owner.GetScript and owner:GetScript("OnEnter")
  if enter then pcall(enter, owner) end
end)
