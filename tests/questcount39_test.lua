-- Sidekick 1.9.1 LootRoom：背包满了点拾取窗口里的东西，扔掉最便宜的垃圾或几个铜的材料
local AD = arg[1]
local widget
widget = function() local w = { _scripts = {} } return setmetatable(w, { __index = function(t, k)
  if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end
  if tostring(k):match("^Create") then return function() return widget() end end
  return function() end end }) end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget(); GameTooltip = widget(); UISpecialFrames = {}
TIMERS = {}
C_Timer = { After = function(_, f) TIMERS[#TIMERS + 1] = f end }
local function runT() for _ = 1, 30 do local t = TIMERS; TIMERS = {}; if #t == 0 then return end for _, f in ipairs(t) do f() end end end
LOG = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end LOG[#LOG + 1] = table.concat(t, " ") end
SlashCmdList = {}
-- hooksecurefunc：和游戏一样，先跑原来的函数，再跑钩子
function hooksecurefunc(name, hook) local orig = _G[name]; _G[name] = function(...) orig(...); hook(...) end end
SHIFT = false
function IsShiftKeyDown() return SHIFT end
T = 1
function GetTime() return T end
function UnitClass() return "圣骑士", "PALADIN" end
Enum = { LootSlotType = { Item = 1, Money = 2 } }
NUM_BAG_SLOTS = 0
ERR_INV_FULL = "背包已满"
-- 物品：名字、品质、单价（铜）、大类、小类
ITEMS = {
  [101] = { "亚麻布", 1, 13, 7, 5 },
  [102] = { "大块的野猪獠牙", 1, 2, 7, 8 },   -- 赤脊山炖肉要
  [103] = { "硬肉干", 1, 1, 0, 5 },
  [104] = { "炉石", 1, 0, 15, 0 },
  [105] = { "鱼人的眼睛", 1, 5, 7, 8 },
  [106] = { "毛料", 1, 33, 7, 5 },
  [107] = { "破损的尖牙", 0, 60, 15, 0 },
  [108] = { "比身上差的绿装", 2, 500, 4, 1, "INVTYPE_CHEST" },
  [201] = { "破损的长棍", 0, 37, 2, 10, "INVTYPE_2HWEAPON" },
  [202] = { "破烂的毛皮", 0, 5, 15, 0 },
  [203] = { "绿色护腕", 2, 800, 4, 1, "INVTYPE_WRIST" },
  [205] = { "脆蜘蛛肉", 1, 1, 7, 8 },          -- 赤脊山炖肉要
}
local function link(id) return "|Hitem:" .. id .. "|h[" .. ITEMS[id][1] .. "]|h" end
local function idOf(l) return tonumber(tostring(l):match("item:(%d+)")) end
C_Item = { GetItemInfo = function(l) local id = idOf(l); local it = ITEMS[id]; if not it then return nil end
  return it[1], link(id), it[2], 20, 1, "", "", 20, it[6] or "", 0, it[3], it[4], it[5] end,
  GetItemCount = function() return 0 end }
C_QuestLog = {
  GetNumQuestLogEntries = function() return 1, 39 end,  -- 跟游戏一样返回两个数：显示的行数、任务数（他有 39 个）
  GetInfo = function(i) return { questID = 1, title = "赤脊山炖肉" } end,
  GetQuestObjectives = function() return { { text = "大块的野猪獠牙: 3/5" }, { text = "脆蜘蛛肉: 2/5" } } end,
}
BAG = {}
C_Container = {
  GetContainerNumSlots = function(b) if b == 0 then return #BAG end return 0 end,
  GetContainerNumFreeSlots = function(b) if b ~= 0 then return 0, 0 end local f = 0 for _, x in ipairs(BAG) do if not x.id then f = f + 1 end end return f, 0 end,
  GetContainerItemInfo = function(bag, s) local b = BAG[s] if bag ~= 0 or not b or not b.id then return nil end
    return { itemID = b.id, quality = ITEMS[b.id][2], hyperlink = link(b.id), stackCount = b.n, isLocked = false, hasNoValue = ITEMS[b.id][3] == 0 } end,
  GetContainerItemQuestInfo = function() return { isQuestItem = false } end,
  PickupContainerItem = function(bag, s) CURSOR = { s = s, id = BAG[s].id } end,
}
CURSOR = nil
function GetCursorInfo() if CURSOR then return "item", CURSOR.id end end
function ClearCursor() CURSOR = nil end
DELETED = {}
function DeleteCursorItem() DELETED[#DELETED + 1] = ITEMS[CURSOR.id][1] .. "×" .. BAG[CURSOR.s].n; BAG[CURSOR.s] = {}; CURSOR = nil end
-- 拾取窗口
LOOT = {}
LootFrame = { IsShown = function() return true end }
function LootSlotHasItem(s) return LOOT[s] ~= nil end
function GetLootSlotType(s) return LOOT[s] and 1 or 0 end
function GetLootSlotInfo(s) local l = LOOT[s] if not l then return nil end return nil, ITEMS[l.id][1], l.n, nil, ITEMS[l.id][2], false, l.quest end
function GetLootSlotLink(s) return LOOT[s] and link(LOOT[s].id) end
function GetNumLootItems() local n = 0 for k in pairs(LOOT) do if k > n then n = k end end return n end
LOOTED = {}
function LootSlot(s) local f = C_Container.GetContainerNumFreeSlots(0) if f > 0 and LOOT[s] then for _, b in ipairs(BAG) do if not b.id then b.id, b.n = LOOT[s].id, LOOT[s].n break end end LOOTED[#LOOTED + 1] = ITEMS[LOOT[s].id][1]; LOOT[s] = nil end end
CB = {}
EventRegistry = { RegisterCallback = function(self, e, f, owner) CB[e] = f end }
ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("Bags.lua"); load_("Loot.lua"); load_("LootRoom.lua")
ns.Gear = { verdict = function(l) local id = idOf(l) if id == 203 then return { kind = "upgrade", diff = "" } end return { kind = "worse", diff = "" } end,
            worthKeeping = function(l) return idOf(l) == 203 end }
SidekickDB = {}
EVF._scripts.OnEvent(EVF, "PLAYER_LOGIN")

-- 和游戏里一样点拾取窗口：先 LootSlot（经过钩子），再发事件
local function click(slot) T = T + 1; LootFrame.selectedSlot = slot; LootSlot(slot); CB["LootFrame.ItemLooted"](ns); runT() end
local function show(tag)
  local items = {} for i, b in ipairs(BAG) do items[i] = b.id and (ITEMS[b.id][1] .. "×" .. b.n) or "空" end
  io.write("== ", tag, "\n   背包：", table.concat(items, " "), "\n   扔掉：", table.concat(DELETED, ","), "   捡到：", table.concat(LOOTED, ","), "\n")
  for _, l in ipairs(LOG) do io.write("   说：", (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|Hitem:%d+|h", ""):gsub("|h", "")), "\n") end
  LOG = {}; LOOTED = {}; DELETED = {}
end
local function fullBag() BAG = { { id = 101, n = 1 }, { id = 102, n = 3 }, { id = 103, n = 4 }, { id = 104, n = 1 }, { id = 105, n = 8 }, { id = 106, n = 10 }, { id = 107, n = 1 }, { id = 108, n = 1 } } end

fullBag()
LOOT = { [1] = { id = 201, n = 1 }, [2] = { id = 202, n = 1 } }
T = T + 1; EVF._scripts.OnEvent(EVF, "LOOT_READY"); runT()
show("1. 打开尸体，背包满了（自动捡不了）→ 告诉你点哪件、会扔什么")
click(1); show("2. 点了 破损的长棍（灰色，37 铜）→ 扔掉最便宜的材料 亚麻布×1（13 铜）")
click(2); show("3. 点了 破烂的毛皮（灰色，5 铜）→ 比包里最便宜的还便宜，不换")
fullBag(); LOOT = { [1] = { id = 205, n = 1 } }
click(1); show("4. 点了 脆蜘蛛肉（只值 1 铜，但赤脊山炖肉要）→ 换")
BAG = { { id = 102, n = 3 }, { id = 103, n = 4 }, { id = 104, n = 1 }, { id = 106, n = 10 } }; LOOT = { [1] = { id = 203, n = 1 } }
click(1); show("5. 包里只有任务要的獠牙、肉干、炉石、一整组毛料（3 银多）→ 没有能扔的")
fullBag(); LOOT = { [1] = { id = 203, n = 1 } }
SHIFT = true; click(1); show("6. 按住 Shift 点 → 这次不扔"); SHIFT = false
-- 背包还有空：插件自动捡（钩子不该动手）
BAG = { { id = 101, n = 1 }, {} }; LOOT = { [1] = { id = 201, n = 1 } }
EVF._scripts.OnEvent(EVF, "LOOT_CLOSED"); T = T + 1; EVF._scripts.OnEvent(EVF, "LOOT_READY"); runT()
show("7. 背包有 1 格空，插件自动捡 → 什么都不扔")
-- 只有事件、没有钩子（万一 LootSlot 钩不上）
fullBag(); LOOT = { [1] = { id = 203, n = 1 } }
T = T + 1; LootFrame.selectedSlot = 1; CB["LootFrame.ItemLooted"](ns); runT()
show("8. 只收到拾取窗口的事件 → 也能腾格子")
-- 出错要说出来
local orig = ns.Bags.cheapestToDrop
ns.Bags.cheapestToDrop = function() error("模拟出错") end
fullBag(); LOOT = { [1] = { id = 203, n = 1 } }
click(1); show("9. 出错了 → 在聊天框里说出来")
ns.Bags.cheapestToDrop = orig
-- 背包满了的报错（服务器回的）：刚处理过就不再叫你手动扔
fullBag(); LOOT = { [1] = { id = 201, n = 1 } }
click(1); EVF._scripts.OnEvent(EVF, "UI_ERROR_MESSAGE", 0, ERR_INV_FULL); show("10. 腾完格子后游戏还报“背包已满” → 不再叫你手动扔")
io.write("lastError: ", tostring(SidekickDB.lastError), "\n")
