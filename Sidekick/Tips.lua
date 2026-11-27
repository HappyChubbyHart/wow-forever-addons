-- 贴心提醒：背包快满、装备快坏、升级之后该做什么。每种提醒都有间隔，不会刷屏。
local ADDON, ns = ...

local function banner(msg, r, g, b)
  ns.say(msg)
  if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(msg, r or 1, g or 0.8, b or 0.2) end
end

local function freeSlots()
  local total = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local free, family = ns.try(C_Container.GetContainerNumFreeSlots, bag)
    if type(free) == "number" and (family == nil or family == 0) then total = total + free end
  end
  return total
end

-- 背包快满：空格从 3 格以上掉到 2 格以下时提醒一次
local lastFree
ns.on("BAG_UPDATE_DELAYED", function()
  if not (ns.db and ns.db.tips) then return end
  local free = freeSlots()
  if lastFree and lastFree > 2 and free <= 2 and free > 0 then
    banner(("背包只剩 %d 格了，路过商人记得卖东西（输入 /sk bags 看哪些能卖）"):format(free), 1, 0.7, 0.2)
  end
  lastFree = free
end)

-- 装备快坏：最差的一件低于 20% 时提醒，修好之前每 5 分钟最多一次
local lastDurWarn = 0
ns.on("UPDATE_INVENTORY_DURABILITY", function()
  if not (ns.db and ns.db.tips) then return end
  local low
  for slot = 1, 18 do
    local cur, max = ns.try(GetInventoryItemDurability, slot)
    if type(cur) == "number" and type(max) == "number" and max > 0 then
      local p = cur / max
      if not low or p < low then low = p end
    end
  end
  if low and low < 0.2 and GetTime() - lastDurWarn > 300 then
    lastDurWarn = GetTime()
    banner(("装备快坏了（最差的一件只剩 %d%%），坏了属性会消失。找带铁砧图标的商人，打开就自动修"):format(low * 100), 1, 0.4, 0.3)
  end
end)

-- 升级：告诉你现在多了什么
ns.on("PLAYER_LEVEL_UP", function(level)
  if not (ns.db and ns.db.tips) or type(level) ~= "number" then return end
  ns.after(2, function()
    local parts = { ("升到 %d 级了！"):format(level) }
    if level >= 10 then parts[#parts + 1] = "有 1 点天赋可以加（按 N）" end
    if level % 2 == 0 then parts[#parts + 1] = "训练师那里有新技能可以学" end
    parts[#parts + 1] = "“下一步”窗口里有具体怎么做"
    banner(table.concat(parts, "，"), 0.3, 1, 0.3)
  end)
end)

-- 怪头上的血条（姓名板）：保持“一直显示”，不只在战斗中显示。
-- 血条上的任务图标是 Questie 画在姓名板上的，姓名板不显示，图标也跟着没有。
table.insert(ns.inits, function()
  if not (ns.db and ns.db.plates and GetCVar and SetCVar) then return end
  for name, want in pairs({ nameplateShowEnemies = "1", nameplateShowAll = "1" }) do
    if GetCVar(name) ~= want then pcall(SetCVar, name, want) end
  end
end)

-- 锁住第 1 排技能栏：不让 Shift+数字 / Shift+滚轮 把它翻到空白页（之前好几次“技能栏不见了”都是这个）
local function lockBar()
  if not (ns.db and ns.db.barlock) then return end
  if InCombatLockdown and InCombatLockdown() then return end
  local D = _G.Dominos
  local bar = D and D.Frame and D.Frame.Get and D.Frame:Get(1)
  if not (bar and bar.SetOffset and bar.GetOffset) then return end
  for _, k in ipairs({ "page2", "page3", "page4", "page5", "page6" }) do
    if bar:GetOffset(k) ~= nil then pcall(bar.SetOffset, bar, k, nil) end
  end
end
ns.on("PLAYER_ENTERING_WORLD", function() ns.after(3, lockBar) end)
ns.on("PLAYER_REGEN_ENABLED", function() ns.after(0.5, lockBar) end)
