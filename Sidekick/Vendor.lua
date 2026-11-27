-- 打开商人：自动卖灰色垃圾、自动修理。
-- 做法参考 Leatrix Plus、Scrap、Dejunk，取它们各自最稳妥的部分：
--   · 只卖灰色、有售价的东西；灰色装备如果比身上的好就留着（别的插件不看这个）
--   · 一次最多卖 12 件 —— 商人的“购回”页正好能放 12 件，卖错了都能买回来
--   · 每 0.2 秒卖一件，卖完再核对背包，只报真正卖掉的钱
--   · 按住 Shift 打开商人：这一次什么都不做
local ADDON, ns = ...

local MAX_PER_VISIT = 12
local running = false
local open = false

local function buildList()
  local list, kept, more = {}, 0, 0
  if not (C_Container and C_Container.GetContainerNumSlots) then return list, kept, more end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for bag = 0, 4 do
    for slot = 1, (ns.try(C_Container.GetContainerNumSlots, bag) or 0) do
      local it = ns.try(C_Container.GetContainerItemInfo, bag, slot)
      if type(it) == "table" and it.quality == 0 and not it.hasNoValue and not it.isLocked
         and type(it.hyperlink) == "string" and it.itemID then
        local price = select(11, ns.try(getInfo, it.hyperlink))
        if type(price) == "number" and price > 0 then
          if ns.Bags and ns.Bags.isKept and ns.Bags.isKept(it.itemID) then
            -- 你在背包检查里标了“留”
          elseif ns.Gear and ns.Gear.worthKeeping(it.hyperlink) then
            kept = kept + 1
          elseif #list < MAX_PER_VISIT then
            list[#list + 1] = { bag = bag, slot = slot, id = it.itemID, link = it.hyperlink,
                                value = price * (it.stackCount or 1) }
          else
            more = more + 1
          end
        end
      end
    end
  end
  return list, kept, more
end

local function stillThere(entry)
  local it = ns.try(C_Container.GetContainerItemInfo, entry.bag, entry.slot)
  return type(it) == "table" and it.itemID == entry.id
end

local function repair()
  if not (ns.db and ns.db.repair) then return end
  if not open or not (CanMerchantRepair and CanMerchantRepair()) then return end
  local cost, canRepair = GetRepairAllCost()
  if not canRepair or not cost or cost <= 0 then return end
  local money = GetMoney() or 0
  if money >= cost then
    RepairAllItems()
    ns.say("装备全部修好了，花了 " .. ns.coins(cost))
  else
    ns.say(("钱不够修理：要 %s，你只有 %s"):format(ns.coins(cost), ns.coins(money)))
  end
end

local function finish(list, kept, more, manual)
  local sold, total = 0, 0
  for _, entry in ipairs(list) do
    if entry.tried and not stillThere(entry) then
      sold = sold + 1
      total = total + entry.value
    end
  end
  local what = manual and "东西" or "垃圾"
  if sold > 0 then
    ns.say(("卖掉了 %d 件%s，共 %s。卖错了可以点商人窗口下面的“购回”买回来%s"):format(sold, what, ns.coins(total),
      (sold > MAX_PER_VISIT) and "（购回页只留最后 12 件）" or ""))
  end
  if more > 0 then
    ns.say(("还有 %d 件%s没卖（一次最多卖 %d 件）。%s"):format(more, what, MAX_PER_VISIT,
      manual and "再点一次按钮继续卖" or "关掉商人再打开一次就会继续卖"))
  end
  if kept > 0 then ns.say(("有 %d 件灰色装备比身上的好，没有卖，留给你换上"):format(kept)) end
  running = false
  if not manual then repair() end
  if ns.Bags then ns.Bags.refresh() end
end

local function sellNext(list, i, kept, more, manual)
  if not open or i > #list then
    -- 等最后一件从背包里消失再核对
    ns.after(0.8, function() finish(list, kept, more, manual) end)
    return
  end
  local entry = list[i]
  if stillThere(entry) then
    entry.tried = true
    C_Container.UseContainerItem(entry.bag, entry.slot)
  end
  ns.after(0.2, function() sellNext(list, i + 1, kept, more, manual) end)
end

-- 给“背包检查”面板的按钮用：卖掉面板里“可以卖”那一组（一次最多 12 件）
ns.Vendor = {}
function ns.Vendor.isOpen()
  -- 插件重载时商人窗口可能已经开着，这时没收到“打开商人”的通知，所以直接看窗口
  if MerchantFrame and MerchantFrame:IsShown() then open = true end
  return open
end
function ns.Vendor.isBusy() return running end
function ns.Vendor.sellEntries(entries)
  if not open or running or #entries == 0 then return false end
  local list = {}
  for i = 1, #entries do
    local e = entries[i]
    list[i] = { bag = e.bag, slot = e.slot, id = e.id, value = e.value or 0 }
  end
  running = true
  sellNext(list, 1, 0, #entries - #list, true)
  return true
end

ns.on("MERCHANT_SHOW", function()
  open = true
  if not ns.db or running then return end
  if not (ns.db.sell or ns.db.repair) then return end
  if IsShiftKeyDown and IsShiftKeyDown() then
    ns.say("你按着 Shift，这一次不自动卖、不自动修")
    return
  end
  running = true
  ns.after(0.3, function()
    if not open then running = false return end
    if ns.db.sell then
      local list, kept, more = buildList()
      if #list > 0 or kept > 0 then
        sellNext(list, 1, kept, more)
        return
      end
    end
    running = false
    repair()
  end)
end)

ns.on("MERCHANT_CLOSED", function()
  open = false
  if ns.Bags then ns.Bags.refresh() end
  ns.after(3, function() if not open then running = false end end)
end)
