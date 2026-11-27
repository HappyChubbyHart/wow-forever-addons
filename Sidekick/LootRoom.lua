-- 背包满了还想捡：在拾取窗口里点那件东西的一瞬间，扔掉背包里最不值钱的一样东西，腾出一格再捡。
--   · 能扔的（和 /sk bags 背包检查的分组一样）：
--       “可以卖”那一组：灰色垃圾、不如身上的装备、杂物
--       “学了专业有用”那一组里的材料（布、肉、草药、鳞片……），一格整堆卖不到 1 银的
--   · 不扔：任务要用的（对照任务日志，比如赤脊山炖肉要的肉）、吃的喝的药水、炉石这种商人不收的、
--          比身上好的装备、你在背包检查里标了“留”的
--   · 挑上面能扔的里面最便宜的一格扔；要捡的东西卖的钱比它还少（而且不是任务要的、不是比身上好的装备）就不换
--   · 野外没有商人，只能扔掉，卖不了；游戏只允许在你点鼠标的那一下扔东西，所以要在你点捡的时候做
--   · 按住 Shift 点：这一次不扔
--   · /sk lootroom 开关
local ADDON, ns = ...

local L = {}
ns.LootRoom = L

local CHEAP_MAT = 100   -- 材料一格整堆低于这个价（铜）才扔

-- 安全调用，所有返回值都原样交回（物品售价是第 11 个返回值，不能截掉）
local function pass(ok, ...) if ok then return ... end end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return pass(pcall(fn, ...))
end
local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local function priceOf(link, n)
  local p = select(11, call(getInfo, link))
  if type(p) ~= "number" then return nil end
  return p * (n or 1)
end

-- 背包里能扔的东西里最便宜的一格
function L.cheapestJunk()
  if ns.Bags and ns.Bags.cheapestToDrop then return ns.Bags.cheapestToDrop(CHEAP_MAT) end
end

-- 要捡的这件值不值得换掉那件垃圾；返回 值不值, 名字, 链接, 原因
function L.worth(slot, junk)
  local _, name, qty, _, quality, locked, isQuest = call(GetLootSlotInfo, slot)
  if locked or not name then return false, name end
  local link = call(GetLootSlotLink, slot)
  if isQuest then return true, name, link, "任务物品" end
  if ns.Bags and ns.Bags.questNeeds and ns.Bags.questNeeds(name) then return true, name, link, "任务要用" end
  if type(link) == "string" and ns.Gear and ns.Gear.worthKeeping and ns.Gear.worthKeeping(link) then
    return true, name, link, "比身上的好"
  end
  local v = type(link) == "string" and priceOf(link, tonumber(qty) or 1) or nil
  if v == nil then
    -- 还没读到价钱：绿色以上的先当值钱
    return (tonumber(quality) or 1) >= 2, name, link
  end
  return v > (junk and junk.value or 0), name, link
end

local function itemText(e)
  return (e.link or e.name or "那件东西") .. (((e.count or 1) > 1) and ("×" .. e.count) or "")
end
L.itemText = itemText

-- 打开尸体时背包已经满了：告诉你点哪件会扔掉什么（Loot.lua 用）
function L.preview(slots)
  if not (ns.db and ns.db.lootroom) then return nil end
  local junk = L.cheapestJunk()
  if not junk then
    return "包里也没有能扔的便宜东西：自己挑一件拖到背包外面扔掉，再点要捡的那件"
  end
  local yes = {}
  for _, s in ipairs(slots) do
    local ok, name = L.worth(s, junk)
    if ok and name then yes[#yes + 1] = name end
  end
  if #yes == 0 then
    return ("这些都不比你包里最便宜的 %s（%s）值钱，就不捡了"):format(itemText(junk), ns.coins(junk.value or 0))
  end
  return ("在拾取窗口里点一下 %s，小帮手会扔掉 %s（只值 %s）腾出一格，再帮你捡起来"):format(
    table.concat(yes, " 或 "), itemText(junk), ns.coins(junk.value or 0))
end

local lastSlot, lastTime

local function onLootClick(slot)
  if not (ns.db and ns.db.lootroom) then return end
  if IsShiftKeyDown and IsShiftKeyDown() then return end
  slot = slot or (LootFrame and LootFrame.selectedSlot)
  if not slot then return end
  -- 同一下点击只处理一次（LootSlot 钩子和拾取窗口的事件都会来）
  local now = GetTime and GetTime() or 0
  if lastSlot == slot and lastTime == now then return end
  lastSlot, lastTime = slot, now
  if not call(LootSlotHasItem, slot) then return end
  local ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
  if call(GetLootSlotType, slot) ~= ITEM then return end
  local free = ns.lootFree and ns.lootFree() or 1
  if free > 0 then return end
  local link = call(GetLootSlotLink, slot)
  local qty = select(3, call(GetLootSlotInfo, slot))
  if type(link) == "string" and ns.lootStacks and ns.lootStacks(link, tonumber(qty) or 1) then return end
  ns.lootRoomAt = now
  local junk = L.cheapestJunk()
  if not junk then
    ns.say("背包满了，包里也没有能扔的便宜东西（任务要用的、吃的喝的、比身上好的都不扔）。自己挑一件拖到背包外面扔掉，再点一次要捡的东西")
    return
  end
  local ok, name = L.worth(slot, junk)
  if not ok then
    ns.say(("背包满了。%s 还没你包里最便宜的 %s（%s）值钱，就不换了"):format(name or "这件", itemText(junk), ns.coins(junk.value or 0)))
    return
  end
  -- 扔掉那件（必须在这一下点击里做）
  if GetCursorInfo and GetCursorInfo() then ClearCursor() end
  call(C_Container.PickupContainerItem, junk.bag, junk.slot)
  local ctype, cid = call(GetCursorInfo)
  if ctype ~= "item" or cid ~= junk.id then
    ClearCursor()
    ns.say(("背包满了，插件这次没拿起 %s：自己把它拖到背包外面扔掉，再点一次要捡的东西"):format(itemText(junk)))
    return
  end
  call(DeleteCursorItem)
  if GetCursorInfo and GetCursorInfo() then
    -- 没扔成（游戏拦下了）：放回原处，告诉你自己扔
    ClearCursor()
    ns.say(("背包满了，插件这次没能扔掉 %s：自己把它拖到背包外面扔掉，再点一次要捡的东西"):format(itemText(junk)))
    return
  end
  ns.say(("背包满了：扔掉了 %s（只值 %s），去捡 %s"):format(itemText(junk), ns.coins(junk.value or 0), name or "那件东西"))
  -- 格子空出来以后再捡一次
  local tries = 0
  local function retry()
    tries = tries + 1
    if not (LootFrame and LootFrame:IsShown()) then return end
    if not call(LootSlotHasItem, slot) then return end
    if (ns.lootFree and ns.lootFree() or 0) > 0 then
      ns.selfLoot = true
      call(LootSlot, slot)
      ns.selfLoot = false
    elseif tries < 15 then
      ns.after(0.15, retry)
    end
  end
  ns.after(0.15, retry)
end

local function safe(slot)
  local ok, err = pcall(onLootClick, slot)
  if not ok then
    ns.fail("lootroom", err)
    ns.say("背包满了，腾格子时出错了（截图发给 CC 看）：" .. tostring(err))
  end
end

table.insert(ns.inits, function()
  -- 你点拾取窗口里的东西 → 游戏调用 LootSlot，再发 “LootFrame.ItemLooted”。两个都接上，哪个先到用哪个
  if hooksecurefunc and LootSlot then
    hooksecurefunc("LootSlot", function(slot)
      if ns.selfLoot then return end   -- 插件自己捡的（打开尸体时自动捡）不算你点的
      safe(slot)
    end)
  end
  if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("LootFrame.ItemLooted", function() safe(LootFrame and LootFrame.selectedSlot) end, ns)
  end
end)
