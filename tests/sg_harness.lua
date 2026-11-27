-- StepGuide 模拟环境（重建版）。用法：lua sg_harness.lua <StepGuide 目录> <场景文件>
-- 场景文件里可以用：setPos(map, x, y, zoneText)、tick(n)、dump(tag)、click(key)、clickBtn(text)、showFS(pat)、fire(event)
-- 以及全局 POS、LOG（任务）、NPCS、TAXI_ON_MAP、print_orig
local AD, SCEN = arg[1], arg[2]
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local printed = {}
frames, ALLFS = {}, {}

local function widget(kind)
  local w = { _kind = kind, _shown = true, _scripts = {}, _text = "" }
  local mt = {}
  mt.__index = function(t, k)
    if k == "CreateTexture" or k == "CreateFontString" then
      return function(self, ...) local c = widget(k) if k == "CreateFontString" then ALLFS[#ALLFS + 1] = c end return c end
    elseif k == "SetScript" then return function(self, n, f) self._scripts[n] = f end
    elseif k == "HookScript" then return function(self, n, f) self._scripts[n] = f end
    elseif k == "GetScript" then return function(self, n) return self._scripts[n] end
    elseif k == "Show" then return function(self) local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
    elseif k == "Hide" then return function(self) self._shown = false end
    elseif k == "IsShown" or k == "IsVisible" then return function(self) return self._shown end
    elseif k == "SetText" then return function(self, s) assert(type(s) == "string" or type(s) == "number", "SetText arg") self._text = s end
    elseif k == "GetText" then return function(self) return self._text end
    elseif k == "GetStringHeight" then return function(self) local n = 1 for _ in tostring(self._text):gmatch("\n") do n = n + 1 end return n * 12 end
    elseif k == "GetLeft" then return function() return 100 end
    elseif k == "GetTop" then return function() return 500 end
    elseif k == "SetWidth" then return function(self, w) self._w = w end
    elseif k == "GetWidth" then return function(self) return self._w or 100 end
    elseif k == "GetHeight" then return function() return 100 end
    elseif k == "RegisterEvent" then return function(self, e) if e == "TRAIT_TREE_CURRENCY_INFO_UPDATED" then error("unknown event") end rawset(self, "_ev", rawget(self, "_ev") or {}); self._ev[e] = true end
    else return function() end end
  end
  setmetatable(w, mt)
  return w
end
function CreateFrame(kind, name, parent) local f = widget(kind) frames[#frames + 1] = f if name then _G[name] = f end return f end
UIParent = widget("UIParent")
WorldMapFrame = widget("WorldMapFrame")
print_orig = print
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t, " ") end
function debugstack() return "stack" end
SlashCmdList = {}
LEVEL = 18
function UnitLevel() return LEVEL end
function UnitClass() return "圣骑士", "PALADIN" end
function UnitFactionGroup() return "Alliance" end
function UnitPowerType() return 0 end
function UnitIsDeadOrGhost() return false end
function UnitOnTaxi() return false end
function GetBuildInfo() return "1.60.1", "70862", "x", 16001 end
ZONE_TEXT = "艾尔文森林"
function GetRealZoneText() return ZONE_TEXT end
function GetSubZoneText() return "" end
function GetPlayerFacing() return 0 end
function GetInventoryItemDurability() return 50, 50 end
function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
function InCombatLockdown() return false end
function UnitPosition() return 0, 0, 0, 0 end
function hooksecurefunc(a, b, c)
  local t, k, fn = a, b, c
  if type(a) == "string" then t, k, fn = _G, a, b end
  local orig = t[k]
  t[k] = function(...) local r = { orig(...) } fn(...) return table.unpack(r) end
end
function IsShiftKeyDown() return false end
function date() return "11-19 18:00" end

-- 假世界：每张地图是一块长方形。world = (north, west)
R = {
  [1429] = { 0, 0, 3000, 4500, "艾尔文森林" },
  [1436] = { -1720, 1225, 3500, 3500, "西部荒野" },
  [1453] = { -135, -390, 1500, 1500, "暴风城" },
  [1431] = { -2535, -180, 3000, 4500, "暮色森林" },
  [1433] = { -300, -2700, 2500, 2500, "赤脊山" },
  [1455] = { 5000, -3000, 800, 800, "铁炉堡" },
  [1426] = { 5600, -1500, 3000, 4500, "丹莫罗" },
  [1432] = { 5300, -4700, 2500, 2500, "洛克莫丹" },
  [1437] = { 8000, -3000, 3000, 3000, "湿地" },
}
local function rect(id) return R[id] or { 90000 + id * 10, 0, 1000, 1000, "地图" .. id } end
POS = { 1429, 0.42, 0.65 }
CITY = { [1453] = true, [1455] = true }
C_Map = {
  GetBestMapForUnit = function() return POS[1] end,
  GetPlayerMapPosition = function() if not POS[2] then return nil end return CreateVector2D(POS[2], POS[3]) end,
  GetMapInfo = function(id)
    if id == 1415 then return { mapID = 1415, name = "东部王国", mapType = 2, parentMapID = 947 } end
    if id == 499 then return { mapID = 499, name = "矿道地铁", mapType = 4, parentMapID = 1453 } end
    return { mapID = id, name = rect(id)[5], mapType = 3, parentMapID = 1415 }
  end,
  IsCityMap = function(id) return CITY[id] or false end,
  GetWorldPosFromMapPos = function(id, v) local r = rect(id) return 0, CreateVector2D(r[1] - v.y * r[3], r[2] - v.x * r[4]) end,
  GetMapPosFromWorldPos = function(cont, v, id) local r = rect(id) return id, CreateVector2D((r[2] - v.y) / r[4], (r[1] - v.x) / r[3]) end,
  GetMapInfoAtPosition = function() return nil end,
  CanSetUserWaypointOnMap = function() return true end,
  GetMapLinksForMap = function(id) if id == 1453 then return { { name = "矿道地铁", position = CreateVector2D(0.664, 0.348), linkedUiMapID = 499 } } end return {} end,
  SetUserWaypoint = function(p) PIN = p end,
  ClearUserWaypoint = function() PIN = nil end,
}
UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m = m, x = x, y = y } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
-- 每张地图上能看到的飞行点（游戏的 isUndiscovered 不准，全给 false）
TAXI_ON_MAP = {
  [1453] = { { 2, "暴风城，艾尔文森林", 0.66, 0.62 } },
  [1429] = { { 2, "暴风城，艾尔文森林", 0.15, 0.10 } },
  [1436] = { { 4, "哨兵岭，西部荒野", 0.566, 0.526 } },
  [1455] = { { 6, "铁炉堡，丹莫罗", 0.555, 0.477 } },
  [1426] = { { 6, "铁炉堡，丹莫罗", 0.432, 0.327 } },   -- 铁炉堡城在丹莫罗地图里面，所以丹莫罗地图也列出它
  [1432] = { { 8, "塞尔萨玛，洛克莫丹", 0.339, 0.509 } },
  [1433] = { { 5, "湖畔镇，赤脊山", 0.306, 0.594 } },
}
C_TaxiMap = { GetTaxiNodesForMap = function(id)
  local out = {}
  for _, n in ipairs(TAXI_ON_MAP[id] or {}) do
    out[#out + 1] = { nodeID = n[1], name = n[2], faction = 2, isUndiscovered = false, position = CreateVector2D(n[3], n[4]) }
  end
  return out
end }
BIND, HEARTH_CD = "哨兵岭", 0
function GetBindLocation() return BIND end
C_Item = { GetItemCount = function() return 1 end, GetItemSpell = function(id) if id == 159 then return "喝水" end if id == 4540 then return "进食" end end }
C_Container = {
  GetContainerNumFreeSlots = function() return 10 end,
  GetItemCooldown = function() if HEARTH_CD > 0 then return 100, HEARTH_CD, 1 end return 0, 0, 1 end,
  GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
  GetContainerItemInfo = function(b, s) if s == 1 then return { itemID = 159, stackCount = 2 } end return { itemID = 4540, stackCount = 10 } end,
}
T0 = 100
function GetTime() return T0 end

-- 任务：LOG 是任务日志；NPCS[id] = { name, areaId, x, y }；QUESTS[id] = { finisher = npcId, done = true/false }
LOG = {}
QUESTS = {}
NPCS = {}
C_QuestLog = {
  GetNumQuestLogEntries = function() return #LOG end,
  GetInfo = function(i) return LOG[i] end,
  IsComplete = function(id) return QUESTS[id] and QUESTS[id].done or false end,
  IsFailed = function() return false end,
  GetQuestObjectives = function(id) return QUESTS[id] and QUESTS[id].obj or {} end,
}
function GetQuestLogSpecialItemInfo() end
AREA = { [12] = 1429, [40] = 1436, [38] = 1432, [44] = 1433, [1] = 1426, [1537] = 1455, [1519] = 1453 }
local QDB = {
  npcFlags = { VENDOR = 128, REPAIR = 4096, INNKEEPER = 65536 },
  NPCPointers = { [500] = true },
  QueryNPCSingle = function(id, f)
    if f == "npcFlags" then return 65536 + 128 end
    if f == "spawns" then return { [12] = { { 43.7, 65.9 } } } end
    if f == "name" then return "旅店老板法雷" end
    if f == "friendlyToFaction" then return "A" end
  end,
  IsFriendlyToPlayer = function() return true end,
  GetQuest = function(id) local q = QUESTS[id] return { Finisher = { NPC = { q and q.finisher or 0 } }, ObjectiveData = {} } end,
  GetNPC = function(self, id) local n = NPCS[id] if not n then return nil end return { name = n[1], spawns = { [n[2]] = { { n[3], n[4] } } } } end,
  GetObject = function() return nil end,
  GetItem = function() return nil end,
}
local ZDB = {
  GetUiMapIdByAreaId = function(self, a) return AREA[a] end,
  GetAreaIdByUiMapId = function(self, m) for a, mm in pairs(AREA) do if mm == m then return a end end end,
}
QuestieLoader = { ImportModule = function(self, n) if n == "QuestieDB" then return QDB end if n == "ZoneDB" then return ZDB end return {} end }
Questie = { API = { isReady = true, RegisterOnReady = function(f) f() end } }
bit = { band = function(a, b) local r, p = 0, 1 while a > 0 and b > 0 do if a % 2 == 1 and b % 2 == 1 then r = r + p end a, b, p = a // 2, b // 2, p * 2 end return r end,
        bor = function(...) local r = 0 for _, v in ipairs({ ... }) do local a, b, p, o = r, v, 1, 0 while a > 0 or b > 0 do if a % 2 == 1 or b % 2 == 1 then o = o + p end a, b, p = a // 2, b // 2, p * 2 end r = o end return r end }
C_Timer = { After = function(_, f) TIMERS = TIMERS or {} TIMERS[#TIMERS + 1] = f end, NewTicker = function() return { Cancel = function() end } end }
function RUNT() for _ = 1, 50 do local t = TIMERS or {} TIMERS = {} if #t == 0 then return end for _, f in ipairs(t) do f() end end end

ns = {}
local function load_(file) local f = assert(loadfile(AD .. "/" .. file)) f("StepGuide", ns) end
function time() return 1795080000 end
function ReloadUI() RELOADED = (RELOADED or 0) + 1 end
function UnitXP() return 3608 end
function UnitXPMax() return 19400 end
function GetMoney() return 1234 end
load_("Data.lua"); load_("Travel.lua"); load_("Paths.lua"); load_("Core.lua"); load_("Answer.lua"); load_("Ask.lua")
local evFrame
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.PLAYER_LOGIN then evFrame = f end end
if not evFrame then for _, f in ipairs(frames) do if f._scripts.OnEvent then evFrame = f end end end
function fire(e, ...) evFrame._scripts.OnEvent(evFrame, e, ...) end
fire("ADDON_LOADED", "StepGuide")
fire("PLAYER_LOGIN")
SG = StepGuideFrame
function tick(n) for _ = 1, n do T0 = T0 + 2; SG._scripts.OnUpdate(SG, 0.5); RUNT() end end
local function strip(s) return (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
function dump(tag, all)
  print_orig("==== " .. tag)
  for _, f in ipairs(frames) do
    if rawget(f, "step") and f._shown then
      print_orig(strip(f.num._text) .. " " .. strip(f.title._text))
      if f.detail._shown then print_orig("    " .. strip(f.detail._text):gsub("\n", "\n    ")) end
    end
  end
  local A = ns._arrow
  print_orig(("ARROW: [%s] %s | %s"):format(A.tex._shown and "→" or "·", strip(A.name._text), strip(A.info._text)))
  print_orig("lastError:", StepGuideDB.lastError)
  if all then for _, l in ipairs(printed) do print_orig("  PRINT " .. l) end end
  printed = {}
end
function click(key) for _, f in ipairs(frames) do if rawget(f, "step") and f._shown and f.step.key == key then f._scripts.OnClick(f) end end end
function clickBtn(text) for _, f in ipairs(frames) do if f._scripts.OnClick and rawget(f, "fs") and f.fs._text == text then f._scripts.OnClick(f) end end end
function showFS(pat) for _, f in ipairs(ALLFS) do if f._shown and tostring(f._text):find(pat, 1, true) then print_orig(strip(f._text)) end end end
function setPos(m, x, y, zt) POS[1], POS[2], POS[3] = m, x, y; ZONE_TEXT = zt or ZONE_TEXT; fire("ZONE_CHANGED_NEW_AREA") end
function setQuests(list)
  LOG = {}
  for _, q in ipairs(list) do LOG[#LOG + 1] = { title = q.title, questID = q.id, level = q.level } ; QUESTS[q.id] = q end
  fire("QUEST_LOG_UPDATE")
end

dofile(SCEN)
