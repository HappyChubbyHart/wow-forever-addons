-- 智能拾取：打开尸体时自动捡东西，背包快满时只捡值得捡的。
--   · 钱、任务物品：永远捡
--   · 能叠到已有那一堆上的（不占新格子）：永远捡
--   · 背包空格 ≥ 4：全部捡
--   · 背包只剩 1~3 格：不捡不值钱的灰色垃圾（整堆不到 1 银），其它照捡
--   · 背包满了：只捡不占格子的，剩下的留在尸体上并告诉你
--   · 按住 Shift 打开尸体：这一次不自动捡，你自己挑
-- 需要关掉游戏自带的“自动拾取”（否则游戏会抢先全捡），插件开启时会自动关，关闭时恢复。
local ADDON, ns = ...

local RESERVE = 4          -- 空格不少于这个数就全捡
local JUNK_VALUE = 100     -- 灰色垃圾整堆低于这个价（铜）算不值钱
local ITEM = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
local handled = false
local wanted = {}

local function freeSlots()
  local total = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local free, family = ns.try(C_Container.GetContainerNumFreeSlots, bag)
    if type(free) == "number" and (family == nil or family == 0) then total = total + free end
  end
  return total
end

-- 这件东西能不能叠到背包里已有的那一堆上（不占新格子）
local function stacksOnto(link, qty)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local maxStack = select(8, ns.try(getInfo, link))
  local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
  local have = ns.try(getCount, link)
  if type(maxStack) ~= "number" or type(have) ~= "number" or maxStack <= 1 or have <= 0 then return false end
  local partial = have % maxStack
  return partial > 0 and (partial + qty) <= maxStack
end

local function decide(slot, free)
  local slotType = ns.try(GetLootSlotType, slot)
  local _, name, qty, _, quality, locked, isQuest = ns.try(GetLootSlotInfo, slot)
  if locked then return false, name end
  if slotType ~= ITEM then return true, name end           -- 钱、货币
  if isQuest then return true, name end
  local link = ns.try(GetLootSlotLink, slot)
  qty = tonumber(qty) or 1
  if type(link) ~= "string" then return free > 0, name end
  if stacksOnto(link, qty) then return true, name, true end
  if free <= 0 then return false, name end
  if free >= RESERVE then return true, name end
  -- 背包快满了：挑着捡
  if (tonumber(quality) or 1) >= 1 then return true, name end
  if ns.Gear and ns.Gear.worthKeeping(link) then return true, name end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local price = select(11, ns.try(getInfo, link))
  if type(price) == "number" and price * qty >= JUNK_VALUE then return true, name end
  return false, name
end

local function onLoot()
  if handled or not (ns.db and ns.db.loot) then return end
  if IsShiftKeyDown and IsShiftKeyDown() then return end
  if not (GetNumLootItems and LootSlot and GetLootSlotInfo) then return end
  handled = true
  wanted = {}
  local free = freeSlots()
  local skipped, skippedSlots = {}, {}
  for slot = (GetNumLootItems() or 0), 1, -1 do
    local take, name, noSlot = decide(slot, free)
    if take then
      wanted[slot] = true
      -- 插件自己捡的，不算你点的（LootRoom.lua 只在你点的时候腾格子）
      ns.selfLoot = true
      ns.try(LootSlot, slot)
      ns.selfLoot = false
      local isItem = ns.try(GetLootSlotType, slot) == ITEM
      if isItem and not noSlot then free = free - 1 end
    elseif name then
      skipped[#skipped + 1] = name
      skippedSlots[#skippedSlots + 1] = slot
    end
  end
  if #skipped > 0 then
    local tail = ""
    if free <= 0 then
      local hint = ns.LootRoom and ns.LootRoom.preview and ns.try(ns.LootRoom.preview, skippedSlots)
      tail = "。背包满了：" .. (hint or "自己挑一件不要的拖到背包外面扔掉，再点要捡的那件")
    end
    ns.say(("背包只剩 %d 格，没捡：%s%s"):format(math.max(free, 0), table.concat(skipped, "、"), tail))
  end
end

ns.lootFree, ns.lootStacks = freeSlots, stacksOnto -- 给 LootRoom.lua 用

ns.on("LOOT_READY", onLoot)
ns.on("LOOT_OPENED", onLoot)
ns.on("LOOT_CLOSED", function() handled = false; wanted = {} end)
-- 拾取后绑定的东西会弹确认框；是我们决定要捡的就直接确认
ns.on("LOOT_BIND_CONFIRM", function(slot)
  if ns.db and ns.db.loot and wanted[slot] and ConfirmLootSlot then
    ConfirmLootSlot(slot)
    if StaticPopup_Hide then StaticPopup_Hide("LOOT_BIND") end
  end
end)

-- 游戏自带的自动拾取要关掉，否则它会抢先把所有东西都捡了
local function applyCVar()
  if not (ns.db and GetCVar and SetCVar) then return end
  if ns.db.loot then
    if ns.db.prevAutoLoot == nil then ns.db.prevAutoLoot = GetCVar("autoLootDefault") or "0" end
    pcall(SetCVar, "autoLootDefault", "0")
  elseif ns.db.prevAutoLoot ~= nil then
    pcall(SetCVar, "autoLootDefault", ns.db.prevAutoLoot)
    ns.db.prevAutoLoot = nil
  end
end
ns.Loot = { apply = applyCVar }
table.insert(ns.inits, applyCVar)
