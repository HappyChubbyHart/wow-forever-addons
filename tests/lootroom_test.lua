-- Sidekick LootRoom.lua 模拟测试：背包满了点拾取窗口里的东西
local AD = arg[1]
local function widget() local w = { _scripts = {} } return setmetatable(w, { __index = function(t, k) if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end return function() end end }) end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget()
TIMERS = {}
C_Timer = { After = function(_, f) TIMERS[#TIMERS + 1] = f end }
local function runT() for _ = 1, 20 do local t = TIMERS; TIMERS = {}; if #t == 0 then return end for _, f in ipairs(t) do f() end end end
LOG = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end LOG[#LOG + 1] = table.concat(t, " ") end
SlashCmdList = {}
function hooksecurefunc() end
SHIFT = false
function IsShiftKeyDown() return SHIFT end
Enum = { LootSlotType = { Item = 1, Money = 2 } }
NUM_BAG_SLOTS = 0
-- 物品：价格（铜）
PRICE = { [1] = 30, [2] = 5, [3] = 200, [10] = 400, [11] = 2, [12] = 1000 }
QUAL = { [1] = 0, [2] = 0, [3] = 1, [10] = 2, [11] = 0, [12] = 0 }
local function link(id) return "|Hitem:" .. id .. "|h[物品" .. id .. "]|h" end
C_Item = { GetItemInfo = function(l) local id = tonumber(tostring(l):match("item:(%d+)")) return "物品" .. id, l, QUAL[id], 1, 1, "", "", 1, "", 0, PRICE[id] end,
           GetItemCount = function() return 0 end }
-- 背包（满的，3 格）：两件灰色、一件白色
BAG = { { id = 1, n = 1 }, { id = 2, n = 3 }, { id = 3, n = 1 } }
C_Container = {
  GetContainerNumSlots = function() return #BAG end,
  GetContainerNumFreeSlots = function() local f = 0 for _, b in ipairs(BAG) do if not b.id then f = f + 1 end end return f, 0 end,
  GetContainerItemInfo = function(bag, s) local b = BAG[s] if not b or not b.id then return nil end return { itemID = b.id, quality = QUAL[b.id], hyperlink = link(b.id), stackCount = b.n, isLocked = false } end,
  PickupContainerItem = function(bag, s) CURSOR = { s = s, id = BAG[s].id } end,
}
CURSOR = nil
function GetCursorInfo() if CURSOR then return "item", CURSOR.id end end
function ClearCursor() CURSOR = nil end
BLOCK_DELETE = false
function DeleteCursorItem() if BLOCK_DELETE then return end BAG[CURSOR.s] = {}; CURSOR = nil end
-- 拾取窗口
LOOT = {}
LootFrame = { IsShown = function() return true end }
function LootSlotHasItem(s) return LOOT[s] ~= nil end
function GetLootSlotType(s) return LOOT[s] and 1 or 0 end
function GetLootSlotInfo(s) local l = LOOT[s] if not l then return nil end return nil, "物品" .. l.id, l.n, nil, QUAL[l.id], false, l.quest end
function GetLootSlotLink(s) return LOOT[s] and link(LOOT[s].id) end
LOOTED = {}
function LootSlot(s) local f = C_Container.GetContainerNumFreeSlots() if f > 0 and LOOT[s] then for _, b in ipairs(BAG) do if not b.id then b.id, b.n = LOOT[s].id, LOOT[s].n break end end LOOTED[#LOOTED + 1] = LOOT[s].id; LOOT[s] = nil end end
CB = {}
EventRegistry = { RegisterCallback = function(self, e, f, owner) CB[e] = f end }
ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("Loot.lua"); load_("LootRoom.lua")
SidekickDB = {}
EVF._scripts.OnEvent(EVF, "PLAYER_LOGIN")
local function click(slot) LootFrame.selectedSlot = slot; LootSlot(slot); CB["LootFrame.ItemLooted"](ns); runT() end
local function show(tag) local items = {} for i, b in ipairs(BAG) do items[i] = b.id and ("物品" .. b.id .. "×" .. b.n) or "空" end
  io.write("== ", tag, "\n   背包：", table.concat(items, "  "), "   捡到：", table.concat(LOOTED, ","), "\n"); for _, l in ipairs(LOG) do io.write("   说：", l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "\n") end LOG = {} LOOTED = {} end
LOOT = { [1] = { id = 10, n = 1 } }; click(1); show("1. 背包满了，点一件绿色装备")
LOOT = { [1] = { id = 11, n = 1 } }; BAG[1] = { id = 1, n = 1 }; click(1); show("2. 背包满了，点一件只值 2 铜的灰色垃圾（不换）")
LOOT = { [1] = { id = 12, n = 1 } }; click(1); show("3. 点一件值 10 银的灰色东西（换）")
BAG = { { id = 3, n = 1 }, { id = 3, n = 1 }, { id = 3, n = 1 } }; LOOT = { [1] = { id = 10, n = 1 } }; click(1); show("4. 背包里没有灰色垃圾")
BAG = { { id = 1, n = 1 }, { id = 3, n = 1 }, { id = 3, n = 1 } }; SHIFT = true; click(1); show("5. 按住 Shift 点"); SHIFT = false
BLOCK_DELETE = true; click(1); show("6. 游戏不让扔（拦下了）")
io.write("lastError: ", tostring(SidekickDB.lastError), "\n")
